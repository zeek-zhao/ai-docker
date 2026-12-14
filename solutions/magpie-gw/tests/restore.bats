#!/usr/bin/env bats
# solutions/magpie-gw/tests/restore.bats —— tools/ops/restore.sh 验收用例（docs/15 §4.10 必测面）
# 约束：离线可跑（零真实容器变更，仅只读 docker 探测）；配置一律本地 fixture 注入；
#       禁止污染生产备份仓（备份链用例以探测失败路径覆盖）。
# 运行：cd solutions/magpie-gw && bats tests/restore.bats

# bats 版本兼容（docs/16 §7.4）：不依赖 BATS_TEST_FILENAME；ROOT 由 run-tests.sh 注入，兜底按 $0 推导
SOL="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
SOL="${SOL%/solutions/magpie-gw}/solutions/magpie-gw"   # 兜底 $0 指向 bats 内部时回正
[ -d "$SOL" ] || SOL="$PWD"
CREATED=0

setup() {
  cd "$SOL" || return 1
  export RESTORE_LOCK="$SOL/out/restore.test.lock"
  mkdir -p out deploy
  if [ ! -e deploy/config.yaml ]; then
    cp tests/fixtures/restore-config.yaml deploy/local-config.yaml
    ln -sfn local-config.yaml deploy/config.yaml
    CREATED=1
  fi
}

teardown() {
  if [ "$CREATED" = 1 ]; then
    rm -f deploy/config.yaml deploy/local-config.yaml
  fi
  rm -f out/restore.test.lock
}

@test "dry-run 零变更：退出 0 且配置 sha256 不变" {
  before_sha=$(sha256sum deploy/config.yaml | cut -d' ' -f1)
  run bash tools/ops/restore.sh L2 --dry-run --yes
  [ "$status" -eq 0 ]
  after_sha=$(sha256sum deploy/config.yaml | cut -d' ' -f1)
  [ "$after_sha" = "$before_sha" ]
}

@test "非法等级 → 用法输出 + 退出码 1（§4.3 规则1）" {
  run bash tools/ops/restore.sh L9
  [ "$status" -eq 1 ]
}

@test "非交互 L3 未给 --yes → 退出码 64（§4.3）" {
  run bash tools/ops/restore.sh L3 2>/dev/null </dev/null
  [ "$status" -eq 64 ]
}

@test "来源链 --config backup 全落空 → 退出码 2（§4.3）" {
  run bash tools/ops/restore.sh L2 --dry-run --yes --config backup
  [ "$status" -eq 2 ]
}

@test "并发锁：持锁期间第二实例退出码 6（§4.3）" {
  ( exec 9>"$RESTORE_LOCK"; flock -n 9 && sleep 4 ) &
  hold=$!
  sleep 0.5
  run bash tools/ops/restore.sh L2 --dry-run --yes
  [ "$status" -eq 6 ]
  wait "$hold"
}

@test "--json：stdout 为合法 JSON 且 result/exit_code 一致" {
  run bash -c 'tools/ops/restore.sh L2 --dry-run --json 2>/dev/null'
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | python3 tests/fixtures/restore-json-check.py
}

@test "幂等（dry-run 口径）：重复执行同等级均退出 0" {
  run bash tools/ops/restore.sh L2 --dry-run --yes
  [ "$status" -eq 0 ]
  run bash tools/ops/restore.sh L2 --dry-run --yes
  [ "$status" -eq 0 ]
}

# —— 以下必测面需真实容器环境，列为待在役验证（§4.10 全量口径）——
@test "L1 restart 行为与卷语义" {
  skip "待在役验证：需容器在役环境"
}
@test "L2 重建保卷：卷清单执行前后一致" {
  skip "待在役验证：需容器在役环境"
}
@test "L3 全删重建：卷被删除并重建，配置回到快照" {
  skip "待在役验证：需容器在役环境"
}
@test "verify 失败 → 自动回滚 → 退出码 4；回滚失败 → 5" {
  skip "待在役验证：需容器在役环境"
}
@test "幂等（真实执行）：verify 全绿重复执行 no-op" {
  skip "待在役验证：需容器在役环境"
}
@test "L4 install 全流程（TTY 确认链）" {
  skip "待在役验证：需 deploy-kit 环境"
}
