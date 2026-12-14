#!/usr/bin/env bats
# =============================================================================
# render-lib.bats —— common/render-lib.sh（W0-6 / KEY-04 渲染时间戳公共件）测试
#
# 覆盖（实施计划 v1.3 W0-6 验收口径）：
#   ① 新渲染头部含 generated+updated 且时间格式 ^YYYY-MM-DD HH:MM$
#   ② HOSTNAME env 覆写主机名生效（来源可溯）
#   ③ render_mark_updated 只刷新 updated 行、不动 generated 行
#   ④ 无输出文件时 render_header 输出到 stdout（用例1合并断言）
#   + 更新场景保留原 generated 行刷新 updated；无头部文件前置追加；负例
#
# 运行：仓根执行 `bats common/tests/render-lib.bats`，退出码 0 = 全部通过。
# 主机名覆写口径：HOSTNAME env（render-lib.sh 唯一主机名来源，可覆写可溯源）。
# =============================================================================

setup() {
  LIB="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)/render-lib.sh"
  # shellcheck source=/dev/null
  source "$LIB"
  RLT="$(mktemp -d)"
}

teardown() {
  rm -rf "$RLT"
}

# 时间戳格式断言：^YYYY-MM-DD HH:MM$
ts_ok() {
  [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}$ ]]
}

@test "①④ 新渲染：无输出文件时输出到 stdout，含 generated+updated 且时间格式合规" {
  HOSTNAME="abc" run render_header "devbox"
  [ "$status" -eq 0 ]
  # stdout 恰好两行：generated + updated
  [ "$(printf '%s\n' "$output" | wc -l)" -eq 2 ]
  grep -q '^# generated: devbox@abc ' <<< "$output"
  grep -q '^# updated: ' <<< "$output"
  local gen upd
  gen="$(sed -n 's/^# generated: devbox@abc //p' <<< "$output")"
  upd="$(sed -n 's/^# updated: //p' <<< "$output")"
  ts_ok "$gen"
  ts_ok "$upd"
}

@test "② HOSTNAME env 覆写主机名生效（来源可溯）" {
  local out1 out2
  out1="$(HOSTNAME="abc" render_header "devbox")"
  out2="$(HOSTNAME="zzz-9" render_header "devbox")"
  grep -q '^# generated: devbox@abc ' <<< "$out1"
  grep -q '^# generated: devbox@zzz-9 ' <<< "$out2"
  # 来源随 HOSTNAME 变化 → 输出确由 HOSTNAME 驱动而非机器真名
  [ "$out1" != "$out2" ]
}

@test "③ render_mark_updated 只刷新 updated 行，不动 generated 行与其余内容" {
  local f="$RLT/cfg.conf"
  printf '# generated: devbox@abc 2020-01-01 00:00\n# updated: 2020-01-01 00:00\nbody line\n' > "$f"
  run render_mark_updated "$f"
  [ "$status" -eq 0 ]
  # generated 行保持原值（旧时间戳不动）
  grep -q '^# generated: devbox@abc 2020-01-01 00:00$' "$f"
  grep -q '^body line$' "$f"
  local upd
  upd="$(sed -n 's/^# updated: //p' "$f")"
  # updated 行已刷新（不再等于旧值）且格式合规
  [ "$upd" != "2020-01-01 00:00" ]
  ts_ok "$upd"
}

@test "render_header 更新场景：保留原 generated 行，刷新/补 updated 行" {
  local f="$RLT/cfg2.conf"
  printf '# generated: devbox@oldhost 2020-01-01 00:00\nbody\n' > "$f"
  HOSTNAME="abc" run render_header "devbox" "$f"
  [ "$status" -eq 0 ]
  # 原 generated 行保留（旧主机名+旧时间戳不动）
  grep -q '^# generated: devbox@oldhost 2020-01-01 00:00$' "$f"
  grep -q '^body$' "$f"
  local upd
  upd="$(sed -n 's/^# updated: //p' "$f")"
  ts_ok "$upd"
}

@test "render_header 前置追加：无头部文件在首部插入两行，原内容保留" {
  local f="$RLT/cfg3.conf"
  printf 'key=value\n' > "$f"
  HOSTNAME="abc" run render_header "devbox" "$f"
  [ "$status" -eq 0 ]
  sed -n '1p' "$f" | grep -q '^# generated: devbox@abc '
  sed -n '2p' "$f" | grep -q '^# updated: '
  grep -q '^key=value$' "$f"
  [ "$(wc -l < "$f")" -ge 3 ]
}

@test "render_mark_updated 负例：文件不存在或无 updated 行 return 1" {
  run render_mark_updated "$RLT/none.conf"
  [ "$status" -eq 1 ]
  printf 'body\n' > "$RLT/nohdr.conf"
  run render_mark_updated "$RLT/nohdr.conf"
  [ "$status" -eq 1 ]
}
