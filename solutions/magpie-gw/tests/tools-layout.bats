# =============================================================================
# tools-layout.bats —— T-19 域 C：G-15 三分区 / G-16 编号化 / E 条目落地断言
# =============================================================================
setup() {
  # bats 版本兼容（docs/16 §7.4）：不依赖 BATS_TEST_FILENAME；ROOT 由 run-tests.sh 注入，兜底按 $0 推导
  ROOT="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
  ROOT="${ROOT%/solutions/magpie-gw}/solutions/magpie-gw"   # 兜底 $0 指向 bats 内部时回正
  [ -d "$ROOT" ] || ROOT="$PWD"
  cd "$ROOT"
}

@test "G-15: tools 根无平铺 .sh，runtime/ops/build 三分区在位" {
  [ -z "$(ls tools/*.sh 2>/dev/null)" ]
  [ -d tools/runtime ] && [ -d tools/ops ] && [ -d tools/build ]
  for f in gen-help.sh quality-check.sh redeploy-gw.sh verify.sh; do [ -f "tools/runtime/$f" ]; done
  for f in fetch-config.sh make-backup.sh restore.sh validate-backup-config.sh; do [ -f "tools/ops/$f" ]; done
}

@test "G-15: verify-gw.sh 旧名退役 + README 更名映射说明在位" {
  [ ! -e tools/verify-gw.sh ]
  grep -q 'tools/verify-gw.sh.*→.*tools/runtime/verify.sh' tools/README.md
  grep -q '禁止分区外平铺' tools/README.md
}

@test "G-16: docs 编号族 01/04 在位且含文档族索引与修订历史" {
  [ -f docs/01-方案总览.md ] && [ -f docs/04-变更记录.md ]
  grep -q '文档族索引' docs/01-方案总览.md
  grep -q '修订历史' docs/01-方案总览.md
  grep -q '里程碑回溯' docs/04-变更记录.md
}

@test "E-1: 模板对齐 cfg_resolve 新 schema（deploy 段优先 + credentials 唯一段 + channel 退役）" {
  local T; T=$(ls deploy/*.example | head -1)
  grep -q '^deploy:' "$T"
  grep -q '^credentials:' "$T"
  grep -q 'gateway_key_usage' "$T"
  grep -q 'help_user' "$T"
  grep -q 'gh_token' "$T"
  ! grep -qE '^[[:space:]]*channel:' "$T"
  grep -q '退役' "$T"
}

@test "E-9: token 回退链文案与 bk_token 实链一致（含 cfg_get deploy.gh_token）" {
  grep -q 'GH_TOKEN > GITHUB_TOKEN > cfg_get deploy.gh_token' tools/ops/fetch-config.sh
  grep -q 'deploy.gh_token' tools/ops/make-backup.sh
  grep -q 'deploy.gh_token' "$(cd "$ROOT/../.." && pwd)/common/backup-lib.sh"
}

@test "E-12: make-backup 头注与生成横幅版本标注一致（均 v5）" {
  grep -q '全量备份（v5' tools/ops/make-backup.sh
  grep -q 'v5 服务清单式' tools/ops/make-backup.sh
  ! grep -q '（v4' tools/ops/make-backup.sh
}

@test "E-10: 一份化口径全链一致（README 无物理两份表；verify/redeploy/restore 直落口径）" {
  ! grep -q '物理两份' README.md
  grep -q '直落.*config.yaml' README.md
  grep -q '一份化口径 v20-P2' tools/runtime/verify.sh
  grep -q '快照直落 config.yaml' tools/runtime/redeploy-gw.sh
  grep -q '直落 config.yaml' tools/ops/restore.sh
}

@test "E-2: compose 端口口径注释与 Caddyfile 一致（:80 提示页下线）" {
  ! grep -q '80 仅提示页' docker-compose.yml
  grep -q '提示页已下线' docker-compose.yml
  grep -q '提示页已下线' caddy/Caddyfile
}

@test "E-4: upgrade-strategy 旧口径失效边界标注在位" {
  grep -q '失效边界标注' docs/upgrade-strategy.md
  grep -q '已下线' docs/upgrade-strategy.md
}

@test "E-13: docs/19 magpie 行含在役核对括注（kit values 名 ≠ magpie env 名）" {
  grep -q 'T-19/E-13 在役核对' "$(cd "$ROOT/../.." && pwd)/docs/19-Key统一管理规范.md"
}
