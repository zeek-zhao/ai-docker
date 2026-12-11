# =============================================================================
# compose.bats —— M3 离线用例：compose 语法与必备键（CI 可跑；compose 全 env 驱动无密钥）
# =============================================================================
setup() {
  cd "$(dirname "$BATS_TEST_FILENAME")/.."
  # 渲染所需 env 全部给占位值（离线可跑）
  export TS_IMAGE=ghcr/test/ts:latest
  export MAGPIE_IMAGE=ghcr/test/magpie:latest
  export CADDY_IMAGE=ghcr/test/caddy:2
  export NPM_REGISTRY=https://registry.npmjs.org
  export TS_NODE_NAME=magpie-ts
  export TS_AUTHKEY=dummy
  export MAGPIE_GATEWAY_KEY=dummy
  export MAGPIE_WEB_KEY=dummy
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

@test "Caddyfile 含 default_sni 与三个入口站点" {
  local f="caddy/Caddyfile"
  grep -q 'default_sni' "$f"
  grep -q 'https://{{LAN_IP}}:8000' "$f"
  grep -q 'https://{{TS_IPV4}}' "$f"
  grep -q 'https://{{TS_HOST}}' "$f"
  grep -q ':8000' "$f"
  grep -q ':80 {' "$f"
}

@test "三服务均定义 healthcheck（v6 优化 #3）" {
  local y="docker-compose.yml"
  grep -q 'tailscale status' "$y"
  grep -q '3430' "$y"
  grep -q '127.0.0.1:8000' "$y"
  N=$(grep -c 'healthcheck:' "$y")
  [ "$N" = "3" ]
}
