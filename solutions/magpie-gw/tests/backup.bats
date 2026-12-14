#!/usr/bin/env bats
# =============================================================================
# backup.bats —— 备份配置工具链离线用例（v20-P3 备份优化方案一/二）
# 覆盖：v4 服务清单渲染 / validate 正负例 / gen-help 帮助页（账号进唯一源）
# 环境：MAGPIE_GW_STATE 指向 fixture（入库占位值）；DRY_RUN 跳过推送；隔离 LOCALDIR
# =============================================================================
# bats 版本兼容（docs/16 §7.4）：不依赖 BATS_TEST_DIRNAME/FILENAME；ROOT 由 run-tests.sh 注入，兜底按 $0 推导
d="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
d="${d%/solutions/magpie-gw}/solutions/magpie-gw"   # 兜底 $0 指向 bats 内部时回正
[ -d "$d" ] || d="$PWD"

setup() {
  LOCALDIR=$(mktemp -d)
  cd "$d"
  MAGPIE_GW_STATE="$d/tests/fixtures/deploy-state.fixture.yaml" \
  MAGPIE_GW_LOCALDIR="$LOCALDIR" DRY_RUN=1 GH_TOKEN=dummy \
    bash tools/ops/make-backup.sh >/dev/null
}

teardown() { rm -rf "$LOCALDIR"; }

@test "backup: v4 渲染产出服务清单且 validate 合规" {
  [ -f "$LOCALDIR/backup-latest-local.yaml" ]
  run bash tools/ops/validate-backup-config.sh "$LOCALDIR/backup-latest-local.yaml"
  [ "$status" -eq 0 ]
  [[ "$output" == *"合规"* ]]
  [[ "$output" == *"服务条目=5"* ]]
}

@test "backup: panel 条目三入口 url 均拼 key" {
  n=$(grep -c '\?k=fixture-web-key' "$LOCALDIR/backup-latest-local.yaml")
  [ "$n" -ge 4 ]   # url_ts_name/ts_ipv4/lan + usage.panel_full
}

@test "backup: 每条目带 test 与凭证 where 注释" {
  t=$(grep -c '^[[:space:]]*test:' "$LOCALDIR/backup-latest-local.yaml")
  [ "$t" -eq 5 ]
  w=$(grep -c '# 同 panel\|# 面板登录 Key\|# Authorization: Bearer\|# /help Basic' "$LOCALDIR/backup-latest-local.yaml")
  [ "$w" -ge 5 ]
}

@test "backup: help_user 进唯一源（账号=help）" {
  grep -qE '^  help_user: "?help"?' "$LOCALDIR/backup-latest-local.yaml"
}

@test "backup: validate 负例——删 help_user 不合规" {
  grep -v 'help_user' "$LOCALDIR/backup-latest-local.yaml" > "$LOCALDIR/bad.yaml"
  run bash tools/ops/validate-backup-config.sh "$LOCALDIR/bad.yaml"
  [ "$status" -eq 1 ]
  [[ "$output" == *"help_user"* ]]
}

@test "backup: gen-help 帮助页含 5 服务/账号/凭证段" {
  bash tools/runtime/gen-help.sh --config "$LOCALDIR/backup-latest-local.yaml" >/dev/null
  H="$d/deploy/generated/help.html"
  [ -f "$H" ]
  grep -q '2. 服务清单（5 个服务）' "$H"
  grep -q '账号 <code>help</code>' "$H"
  grep -q '4. 服务自检速查' "$H"
  grep -q 'fixture-web-key' "$H"
}
