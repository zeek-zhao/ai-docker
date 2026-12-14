# =============================================================================
# compose.bats —— M3 离线用例：compose 语法与必备键（CI 可跑；compose 全 env 驱动无密钥）
# =============================================================================
setup() {
  # bats 版本兼容（docs/16 §7.4）：不依赖 BATS_TEST_FILENAME；ROOT 由 run-tests.sh 注入，兜底按 $0 推导
  ROOT="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
  ROOT="${ROOT%/solutions/magpie-gw}/solutions/magpie-gw"   # 兜底 $0 指向 bats 内部时回正
  [ -d "$ROOT" ] || ROOT="$PWD"
  cd "$ROOT"
  # 渲染所需 env 全部给占位值（离线可跑）
  export TS_IMAGE=ghcr/test/ts:latest
  export MAGPIE_IMAGE=ghcr/test/magpie:latest
  export CADDY_IMAGE=ghcr/test/caddy:2
  export NPM_REGISTRY=https://registry.npmjs.org
  export TS_NODE_NAME=magpie-ts
  export TS_AUTHKEY=dummy
  export MAGPIE_GATEWAY_KEY=dummy
  export MAGPIE_WEB_KEY=dummy
  # help 页挂载点为 compose 必填变量（v20-P2，deploy-up 注入；测试给占位值即可通过 config 校验）
  export HELP_MOUNT=/tmp/magpie-gw-bats-help/index.html
}

@test "compose 语法有效（docker compose config）" {
  run docker compose -f docker-compose.yml --project-name magpie-gw-test config -q
  [ "$status" -eq 0 ]
}

@test "compose 包含 magpie-ts / magpie-gw / caddy 三服务" {
  run docker compose -f docker-compose.yml --project-name magpie-gw-test config --services
  [ "$status" -eq 0 ]
  echo "$output" | grep -qx 'magpie-ts'
  echo "$output" | grep -qx 'magpie'
  echo "$output" | grep -qx 'caddy'
}

@test "deploy-state.yaml.example 必填键齐全" {
  local f="deploy/deploy-state.yaml.example"
  [ -f "$f" ]
  grep -q 'node_name: magpie-ts' "$f"
  grep -q 'authkey:' "$f"
  for k in gateway_key_deploy gateway_key_usage gateway_key_dev; do grep -q "$k:" "$f" || return 1; done
  grep -q 'web_key:' "$f"
  grep -q 'ts_ipv4:' "$f"
}

@test "Caddyfile 入口口径：default_sni + :8000/:8080 双站 + :80 提示页下线" {
  local f="caddy/Caddyfile"
  grep -q 'default_sni' "$f"
  grep -q '^:8000 {' "$f"
  grep -q '^http://:8080 {' "$f"
  grep -q 'tls-ask' "$f"
  [ "$(grep -c 'import help_page' "$f")" -ge 2 ]
  grep -q '^# ── HTTP :80 提示页已下线' "$f"
  ! grep -qE '^(http://)?:80 \{' "$f"
}

@test "三服务均定义 healthcheck（v6 优化 #3）" {
  local y="docker-compose.yml"
  grep -q 'tailscale status' "$y"
  grep -q '3430' "$y"
  grep -q '127.0.0.1:8000' "$y"
  N=$(grep -c 'healthcheck:' "$y")
  [ "$N" = "3" ]
}
