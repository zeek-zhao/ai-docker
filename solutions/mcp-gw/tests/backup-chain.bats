#!/usr/bin/env bats
# =============================================================================
# backup-chain.bats —— BK-01 网关域备份链接 common/backup-lib.sh 离线验收
# 链路：假数据快照（bk_snapshot_push）→ sha256sums.txt 校验（bk_verify_sha256）
#       → 目标篡改 → bk_snapshot_restore 回读校验和一致（pre-restore 钩子位）
#       → 接线静态断言（分叉副本已删 / 三脚本探测链 / restore.sh 钩子位与开关）
# 离线运行：BK_SNAPSHOT_DIR 指向临时目录；HOSTNAME env 隔离快照主机名
# =============================================================================
d="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
d="${d%/solutions/mcp-gw}/solutions/mcp-gw"
[ -d "$d" ] || d="$PWD"

setup() {
  SNAP=$(mktemp -d); WORK=$(mktemp -d)
  cd "$d"
  export BK_SNAPSHOT_DIR="$SNAP"
  export HOSTNAME="bats-fixture"
  # 探测备份仓公共库（与 tools/ops 三脚本探测链同源）
  LIB=""
  for c in "$d/common/backup-lib.sh" "$d/../common/backup-lib.sh" \
           "$d/../../common/backup-lib.sh" /kit/common/backup-lib.sh; do
    [ -f "$c" ] && { LIB="$c"; break; }
  done
  [ -n "$LIB" ] || skip "common/backup-lib.sh 不可达"
  # shellcheck source=/dev/null
  source "$LIB"
}

teardown() { rm -rf "$SNAP" "$WORK"; }

@test "bk: 假数据快照产出 <子域>/<host>/<stamp> 目录与 sha256sums.txt" {
  printf 'demo: v1\n' > "$WORK/mcp-gw.yaml"
  dir="$(bk_snapshot_push mcp-gw "$WORK/mcp-gw.yaml")" || fail "bk_snapshot_push 失败"
  [ -f "$dir/mcp-gw.yaml" ]
  [ -f "$dir/sha256sums.txt" ]
  [[ "$dir" == *"/mcp-gw/bats-fixture/"* ]]
}

@test "bk: bk_verify_sha256 快照校验全绿；篡改快照即 rc=3" {
  printf 'demo: v1\n' > "$WORK/mcp-gw.yaml"
  dir="$(bk_snapshot_push mcp-gw "$WORK/mcp-gw.yaml")"
  run bk_verify_sha256 "$dir"
  [ "$status" -eq 0 ]
  printf 'tamper\n' >> "$dir/mcp-gw.yaml"
  run bk_verify_sha256 "$dir"
  [ "$status" -eq 3 ]
}

@test "bk: restore 链——目标篡改后回读校验和一致并留 pre-restore 快照" {
  printf 'good: 1\n' > "$WORK/mcp-gw.yaml"
  dir="$(bk_snapshot_push mcp-gw "$WORK/mcp-gw.yaml")"
  printf 'bad: broken\n' > "$WORK/target.yaml"
  out="$(bk_snapshot_restore mcp-gw mcp-gw.yaml "$WORK/target.yaml" "$dir")" \
    || fail "bk_snapshot_restore 失败"
  [ "$(cat "$WORK/target.yaml")" = "good: 1" ]
  # 目标被覆盖前已推送 pre-restore 快照，且同目录带 .pre-restore 标记
  n=$(find "$SNAP/mcp-gw/bats-fixture" -name target.yaml | wc -l)
  [ "$n" -ge 1 ]
  p="$(find "$SNAP/mcp-gw/bats-fixture" -name target.yaml | head -1)"
  [ -f "$(dirname "$p")/.pre-restore" ]
}

@test "bk: 接线断言——分叉副本已删、三脚本探测链、restore.sh 钩子位" {
  [ ! -f "$d/tools/lib/backup-lib.sh" ]   # 方案侧分叉副本已删除（薄壳/直引 common）
  grep -q 'common/backup-lib.sh' "$d/tools/ops/make-backup.sh"
  grep -q 'common/backup-lib.sh' "$d/tools/ops/fetch-config.sh"
  grep -q 'common/backup-lib.sh' "$d/tools/ops/fetch-legacy.sh"
  grep -q 'bk_pre_restore_hook "$CONFIG_MAIN" mcp-gw' "$d/tools/ops/restore.sh"
  grep -q 'BK_DISABLE_PRE_RESTORE_HOOK' "$d/tools/ops/restore.sh"
}
