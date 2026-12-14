#!/usr/bin/env bats
# solutions/mcp-gw/tests/restore.bats —— tools/ops/restore.sh 验收用例（docs/15 §4.10 必测面）
# 约束：离线可跑（零真实容器变更，仅只读 docker 探测）；配置一律本地 fixture 注入；
#       禁止污染生产备份仓（备份链用例以探测失败路径覆盖）。
# 运行：cd solutions/mcp-gw && bats tests/restore.bats

SOL="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
CREATED=0

setup() {
  cd "$SOL" || return 1
  export RESTORE_LOCK="$SOL/out/restore.test.lock"
  mkdir -p out deploy
  if [ ! -e deploy/mcp-gw.yaml ]; then
    cat > deploy/mcp-gw.yaml <<'EOF'
meta:
  schema_version: "3.0"
  host: fixture
config:
  listen: 8400
  scheme: https
  backup:
    repo: https://github.com/example/fixture-backup
    dir: mcp-gw
    prefix: mcp
  services:
    github:
      tests: []
      instances:
        - id: github-main
          endpoint: {port: 3000, route: "/github", transport: "streamable-http"}
          tests: []
          base_url: https://github.example.com
          pat: fixture-pat-0000000000000001
EOF
    CREATED=1
  fi
}

teardown() {
  if [ "$CREATED" = 1 ]; then
    rm -f "$SOL/deploy/mcp-gw.yaml"
  fi
  rm -f "$SOL/out/restore.test.lock"
}

@test "dry-run 零变更：退出 0 且配置 sha256 不变" {
  before_sha=$(sha256sum deploy/mcp-gw.yaml | cut -d' ' -f1)
  run bash tools/ops/restore.sh L2 --dry-run --yes
  [ "$status" -eq 0 ]
  after_sha=$(sha256sum deploy/mcp-gw.yaml | cut -d' ' -f1)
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
  echo "$output" | python3 -c '
import json, sys
r = json.load(sys.stdin)
assert r["schema"] == "restore-report/1", r["schema"]
assert r["result"] == "dry-run-ok", r["result"]
assert r["exit_code"] == 0, r["exit_code"]
'
}

@test "幂等（dry-run 口径）：重复执行同等级均退出 0" {
  run bash tools/ops/restore.sh L2 --dry-run --yes
  [ "$status" -eq 0 ]
  run bash tools/ops/restore.sh L2 --dry-run --yes
  [ "$status" -eq 0 ]
}

@test "落位配置先过 validate-config（空凭据/占位符拒绝）" {
  cp deploy/mcp-gw.yaml /tmp/restore-test-bad-$$.yaml
  sed -i 's/pat: fixture-pat.*/pat: "<占位符>"/' /tmp/restore-test-bad-$$.yaml
  run bash tools/ops/restore.sh L2 --dry-run --yes --config "/tmp/restore-test-bad-$$.yaml"
  rm -f /tmp/restore-test-bad-$$.yaml
  [ "$status" -ne 0 ]
}

# —— 以下必测面需真实容器环境，列为待在役验证（§4.10 全量口径）——
@test "L1/L2/L3 compose 重建链与卷语义" {
  skip "待在役验证：需容器在役环境"
}
@test "verify all 全绿为 L3 唯一完成判据；失败 → 回滚 → 4；回滚失败 → 5" {
  skip "待在役验证：需容器在役环境"
}
@test "幂等（真实执行）：verify 全绿重复执行 no-op" {
  skip "待在役验证：需容器在役环境"
}
