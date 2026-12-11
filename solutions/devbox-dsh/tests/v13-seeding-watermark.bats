#!/usr/bin/env bats
# =============================================================================
# v13.bats —— v13 播种加固 / 水位 / 探测的可注入单元测试（V13 系列）
# 运行：容器内 bats v13-seeding-watermark.bats（source 60-dsh.sh 后注入 stub，不依赖真实 dsh 进程）
# 口径：覆盖 V13_PROFILES_BASE/V13_SEED_MARKER/_v13_avail_kb/_v13_dir_kb/log 验证分支。
# =============================================================================
setup() {
  TMPD="$(mktemp -d)"
  SP="/usr/local/bin/entrypoint.d/60-dsh.sh"
  [ -f "$SP" ] || SP="$(find / -path '*/entrypoint.d/60-dsh.sh' 2>/dev/null | head -1)"
  export V13_PROFILES_BASE="$TMPD/profiles" V13_SEED_MARKER="$TMPD/seed-failed"
  mkdir -p "$V13_PROFILES_BASE"
  export -f log 2>/dev/null || true
}
log() { :; }

teardown() { rm -rf "$TMPD"; }

load_funcs() { source "$SP"; }

mk_desktop() {
  mkdir -p "$V13_PROFILES_BASE/desktop/node_modules"
  printf '{"name":"stub"}\n' > "$V13_PROFILES_BASE/desktop/package.json"
  printf 'stub\n' > "$V13_PROFILES_BASE/desktop/node_modules/x"
}

@test "V13-1 Given 空间充足 When 播种 Then CoW 成功且 package.json 存在" {
  load_funcs; mk_desktop
  _v13_avail_kb() { echo 9999999; }
  export -f _v13_avail_kb 2>/dev/null || true
  run _seed_web_profile
  [ "$status" -eq 0 ]
  [ -f "$V13_PROFILES_BASE/web/package.json" ]
  [ ! -e "$V13_SEED_MARKER" ]
}

@test "V13-2 Given 磁盘不足 When 播种 Then 回落硬链接（零空间、inode 共享）" {
  load_funcs; mk_desktop
  _v13_avail_kb() { echo 1; }   # 远小于 1.2×desktop
  export -f _v13_avail_kb 2>/dev/null || true
  run _seed_web_profile
  [ "$status" -eq 0 ]
  [ -f "$V13_PROFILES_BASE/web/package.json" ]
  # 硬链接分支：web 与 desktop 的 package.json 同 inode（零空间）
  [ "$(stat -c %i "$V13_PROFILES_BASE/desktop/package.json")" = "$(stat -c %i "$V13_PROFILES_BASE/web/package.json")" ]
}

@test "V13-3 Given web/desktop 嵌套坏档案 When 再播种 Then 自动重建且无嵌套" {
  load_funcs; mk_desktop
  mkdir -p "$V13_PROFILES_BASE/web/desktop"
  printf 'stale\n' > "$V13_PROFILES_BASE/web/desktop/stale.txt"
  _v13_avail_kb() { echo 9999999; }
  export -f _v13_avail_kb 2>/dev/null || true
  run _seed_web_profile
  [ "$status" -eq 0 ]
  [ -f "$V13_PROFILES_BASE/web/package.json" ]
  [ ! -d "$V13_PROFILES_BASE/web/desktop" ]   # 嵌套坏档案已清除
}

@test "V13-4 Given 播种目标无法创建 When 失败 Then 写 seed-failed 标记（显式失败）" {
  load_funcs; mk_desktop
  _v13_avail_kb() { echo 1; }
  export -f _v13_avail_kb 2>/dev/null || true
  # 让 desktop 不可读（chmod 000）→ cp 失败 → package.json 缺失 → 标记
  chmod 000 "$V13_PROFILES_BASE/desktop/package.json"
  run _seed_web_profile
  chmod 644 "$V13_PROFILES_BASE/desktop/package.json"
  # 若 root 仍能读导致成功，跳过标记断言（root 忽略权限）
  if [ ! -f "$V13_PROFILES_BASE/web/package.json" ]; then
    [ -f "$V13_SEED_MARKER" ]
  else
    [ ! -e "$V13_SEED_MARKER" ]
  fi
}

@test "V13-5 Given 3081 未监听 When 写 enabled Then 不应写（静态守卫断言）" {
  run grep -n "touch \"\$RUN_DIR/dsh/enabled\"" "$SP"
  [ "$status" -eq 0 ]
  run grep -n "http://127.0.0.1:3081/" "$SP"
  [ "$status" -eq 0 ]
  run grep -n '_dsh_code' "$SP"
  [ "$status" -eq 0 ]
}

@test "V13-6 Given 首页日志 When 启动 Then 不清空且崩溃留痕与轮转" {
  local hp="/usr/local/bin/entrypoint.d/40-homepage.sh"
  [ -f "$hp" ] || hp="$(find / -path '*/entrypoint.d/40-homepage.sh' 2>/dev/null | head -1)"
  run grep -n ': >> "$HOMEPAGE_LOG"' "$hp"; [ "$status" -eq 0 ]
  run grep -n 'exited rc=' "$hp"; [ "$status" -eq 0 ]
  run grep -n 'HOMEPAGE_LOG}.1' "$hp"; [ "$status" -eq 0 ]
}

@test "V13-7 Given Caddyfile When 上游未起 Then lb_try_duration 503 而非 502" {
  local cf="/etc/devbox/caddy/Caddyfile"
  [ -f "$cf" ] || skip "Caddyfile 不在预期路径"
  run grep -c "lb_try_duration 2s" "$cf"
  [ "${output:-0}" -ge 4 ]
}

@test "V13-8 Given 磁盘水位检查 When start_base Then 有 df 水位逻辑" {
  local bp="/usr/local/bin/entrypoint.d/10-base.sh"
  [ -f "$bp" ] || bp="$(find / -path '*/entrypoint.d/10-base.sh' 2>/dev/null | head -1)"
  run grep -n 'DEVBOX_LOW_DISK' "$bp"; [ "$status" -eq 0 ]
  run grep -n 'df -Pk /home' "$bp"; [ "$status" -eq 0 ]
}
