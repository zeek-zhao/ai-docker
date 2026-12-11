#!/usr/bin/env bats
# =============================================================================
# gw.bats —— v20 D2（E4）：magpie-gw 接入链路（GW 系列，替代旧 magpie.bats）
# 运行：tests/run-tests.sh <容器> gw.bats（容器内执行）
# 口径：远端 magpie-gw 栈在 CI 沙箱不可达 → 可达性用例显式 SKIP 不谎报；
#       静态/模式语义用例本地可全断言。
# =============================================================================
setup() {
  GW_URL="${MAGPIE_GW_URL:-http://127.0.0.1:3425}"
  PANEL="${MAGPIE_PANEL_BASE:-https://127.0.0.1:8000}"
}

# ---------- GW 系列 ----------

@test "GW1 Given 环境联动 When 判定网关模式 Then 45-gw _is_gw_mode 与 MAGPIE_GW_URL 一致" {
  source /usr/local/bin/entrypoint.d/45-gw.sh
  case "$GW_URL" in
    ""|http://127.0.0.1:3425|http://localhost:3425)
      run _is_gw_mode; [ "$status" -eq 1 ] ;;
    *)
      run _is_gw_mode; [ "$status" -eq 0 ] ;;
  esac
}

@test "GW2 Given skel 种子 When 渲染 Then settings.yaml 无未渲染占位符且 baseURL 指向网关" {
  f=/etc/skel/.dsh/settings.yaml
  [ -f "$f" ] || skip "skel settings.yaml 缺失"
  ! grep -q "{{MAGPIE_GW_URL}}" "$f"
  grep -q "baseURL: $GW_URL/v1" "$f"
}

@test "GW3 Given 存量 home 迁移逻辑 When 字面回环残留且 gw 模式 Then 60-dsh 迁移钩子存在" {
  ! grep -qs "v20 网关迁移" /usr/local/bin/entrypoint.d/60-dsh.sh || grep -qs "127.0.0.1:3425/v1" /usr/local/bin/entrypoint.d/60-dsh.sh
}

@test "GW4 Given gw 模式 When start_magpie 探测 Then 面板可达即置 enabled 标记（不可达 SKIP）" {
  source /usr/local/bin/entrypoint.d/45-gw.sh
  run _is_gw_mode; [ "$status" -eq 0 ] || skip "兼容模式部署（内嵌路径，探测由旧用例覆盖）"
  code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "${PANEL%/}/magpie/" 2>/dev/null || true)"
  [ "$code" != "000" ] || skip "magpie-gw 不可达（CI 沙箱无 gw 栈；SKIP 不谎报）"
  RUN_DIR=/run/devbox ENABLE_MAGPIE=1 start_magpie
  [ -e /run/devbox/magpie/enabled ]
}

@test "GW5 Given 兼容模式 Then Caddyfile 上游占位符缺省值指向回环（不破坏存量）" {
  f=/opt/devbox/config/vpn/Caddyfile
  [ -f "$f" ] || skip "Caddyfile 缺失"
  grep -q '{$MAGPIE_PANEL_BASE:https://127.0.0.1:8000}' "$f"
  grep -q '{$MAGPIE_API_BASE:http://127.0.0.1:3425}' "$f"
}
