#!/usr/bin/env bats
# =============================================================================
# gw-render.bats —— common/deploy/gw-render.sh 渲染契约断言（v23 GW-1 · 决议 D3/D4）
# 覆盖：
#   ① 全开渲染：LAN/TS IP/TS 短域名三组站点块，六条目×3=18 个 handle_path
#   ② 关 ENABLE_MCPGW：mcp-gw 条目消失（feature 门控过滤）
#   ③ files 条目端口=8081（reverse_proxy 127.0.0.1:8081，需求方拍板口径）
#   ④ dsh scheme=https：上游 TLS 终结段（tls_insecure_skip_verify transport）
#   ⑤ skip 注记条目恒不渲染；gated 夹具开 ENABLE_FILES 只渲染 files
#   ⑥ ENABLE_TAILSCALE=0：TS IP 与短域名两组整组不渲染，仅 LAN 组（决议 D6）
#   ⑦ 退出码语义：2=LAN_IP 缺失 / 2=proxies 缺失 / 2=TS=1 无 TS_IP；
#      3=全条目被开关关闭（告警但写最小 Caddyfile）
#   ⑧ bash -n 全部 gw 脚本 + 夹具 YAML python3 可解析
#   ⑨ /selftest 自检状态页路由（v24 SV-2 · 决议 B）：三站点块各一处
#     （redir 308 + handle file_server root 挂载点）；TS=0 最小配置保留该路由
# 运行：仓根 `bats common/tests/gw-render.bats`（host 213 Bats 1.2.1）；
#   bats 缺失环境兜底：python3 common/tests/gw-render-test.py（等价断言，用例一一对应）。
# 离线：无网络/docker 依赖；GW_VALIDATE=0 跳过 caddy validate（离线主机无 caddy）。
# =============================================================================

setup() {
  COMMON="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  RENDER="$COMMON/deploy/gw-render.sh"
  FIX="$COMMON/tests/fixtures/gw-render"
  T="$(mktemp -d)"
}

teardown() {
  rm -rf "$T"
}

# 全开基准 env（fixture 六条目全渲染）
full_env() {
  echo "LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
ENABLE_TAILSCALE=1 ENABLE_FILES=1 ENABLE_DSH=1 ENABLE_MAGPIE=1 ENABLE_MCPGW=1 GW_VALIDATE=0"
}

@test "① 全开渲染：三组站点块（LAN/TS IP/TS 短域名），六条目×3=18 个 handle_path" {
  run env LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
    ENABLE_TAILSCALE=1 ENABLE_FILES=1 ENABLE_DSH=1 ENABLE_MAGPIE=1 ENABLE_MCPGW=1 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies.yaml" --out "$T/out"
  [ "$status" -eq 0 ]
  grep -q '^https://192.168.1.10:8000 {$' "$T/out"    # LAN 组
  grep -q '^https://100.100.2.5:8000 {$' "$T/out"     # TS IP 组
  grep -q '^https://devbox-gw:8000 {$' "$T/out"       # TS 短域名组
  [ "$(grep -c '^https://' "$T/out")" -eq 3 ]
  [ "$(grep -c 'handle_path /proxies/' "$T/out")" -eq 18 ]
  [ "$(grep -c 'reverse_proxy 127.0.0.1:7681' "$T/out")" -eq 3 ]   # ttyd 每组一处
  grep -q 'admin localhost:2019' "$T/out"                          # reload 生效链依赖
}

@test "② 关 ENABLE_MCPGW：mcp-gw 条目消失，其余条目保留" {
  run env LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
    ENABLE_TAILSCALE=1 ENABLE_FILES=1 ENABLE_DSH=1 ENABLE_MAGPIE=1 ENABLE_MCPGW=0 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies.yaml" --out "$T/out"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'mcp-gw' "$T/out")" -eq 0 ]
  [ "$(grep -c 'handle_path /proxies/' "$T/out")" -eq 15 ]   # 5 条目×3 组
  [ "$(grep -c 'reverse_proxy 127.0.0.1:3430' "$T/out")" -eq 3 ]  # magpie 未受影响
}

@test "③ files 条目端口=8081（handle_path 块内反代 127.0.0.1:8081）" {
  run env LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
    ENABLE_TAILSCALE=1 ENABLE_FILES=1 ENABLE_DSH=1 ENABLE_MAGPIE=1 ENABLE_MCPGW=1 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies.yaml" --out "$T/out"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'reverse_proxy 127.0.0.1:8081' "$T/out")" -eq 3 ]
  # handle_path 块与反代行相邻（同一块内）
  grep -A1 'handle_path /proxies/files/\*' "$T/out" | grep -q 'reverse_proxy 127.0.0.1:8081'
}

@test "④ dsh scheme=https：上游 TLS 终结段（transport http + tls_insecure_skip_verify）" {
  run env LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
    ENABLE_TAILSCALE=1 ENABLE_FILES=1 ENABLE_DSH=1 ENABLE_MAGPIE=1 ENABLE_MCPGW=1 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies.yaml" --out "$T/out"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'tls_insecure_skip_verify' "$T/out")" -eq 3 ]
  grep -A2 'handle_path /proxies/dsh/\*' "$T/out" | grep -q 'reverse_proxy https://127.0.0.1:8000'
}

@test "⑤ skip 注记条目恒不渲染；gated 夹具开 ENABLE_FILES 只渲染 files" {
  run env LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
    ENABLE_TAILSCALE=0 ENABLE_FILES=1 ENABLE_DSH=0 ENABLE_MAGPIE=0 ENABLE_MCPGW=0 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies-gated.yaml" --out "$T/out"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'handle_path /proxies/files/' "$T/out")" -eq 1 ]   # 仅 LAN 组（TS=0）
  [ "$(grep -c 'skipme' "$T/out")" -eq 0 ]                        # skip 恒剔除
  [ "$(grep -c 'handle_path /proxies/' "$T/out")" -eq 1 ]
}

@test "⑥ ENABLE_TAILSCALE=0：TS IP 与短域名两组整组不渲染，仅 LAN 组" {
  run env LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
    ENABLE_TAILSCALE=0 ENABLE_FILES=1 ENABLE_DSH=1 ENABLE_MAGPIE=1 ENABLE_MCPGW=1 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies.yaml" --out "$T/out"
  [ "$status" -eq 0 ]
  grep -q '^https://192.168.1.10:8000 {$' "$T/out"
  [ "$(grep -c '^https://' "$T/out")" -eq 1 ]          # 仅 LAN 站点
  [ "$(grep -c '100.100.2.5' "$T/out")" -eq 0 ]        # TS IP 未出现
  # GW-6（a25a104）起 default_sni 恒渲染（IP 字面量 URL 不发 SNI，需固定兜底名命中
  # 证书池；取值回退序 GW_DEFAULT_SNI→TS_NAME→LAN_IP），TS=0 时短域名仅存在于
  # default_sni 兜底行，不得出现 TS 站点组（ts-serve/短域名路由）。
  [ "$(grep -c 'devbox-gw' "$T/out")" -eq 1 ]          # 仅 default_sni 兜底行一处
  grep -q 'default_sni devbox-gw' "$T/out"
  [ "$(grep -c 'ts-serve\|100.100' "$T/out")" -eq 0 ]  # TS 站点组整组不渲染
}

@test "⑦a 退出码 2：LAN_IP 缺失" {
  run env TS_IP=100.100.2.5 GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies.yaml" --out "$T/out"
  [ "$status" -eq 2 ]
  [ ! -f "$T/out" ]
}

@test "⑦b 退出码 2：proxies 清单缺失" {
  run env LAN_IP=192.168.1.10 GW_VALIDATE=0 bash "$RENDER" --proxies "$T/nope.yaml" --out "$T/out"
  [ "$status" -eq 2 ]
  [ ! -f "$T/out" ]
}

@test "⑦c 退出码 2：ENABLE_TAILSCALE=1 而 TS_IP 缺失" {
  run env LAN_IP=192.168.1.10 ENABLE_TAILSCALE=1 GW_VALIDATE=0 \
    bash "$RENDER" --proxies "$FIX/proxies.yaml" --out "$T/out"
  [ "$status" -eq 2 ]
  [ ! -f "$T/out" ]
}

@test "⑦d 退出码 3：全条目被开关关闭——告警但写最小 Caddyfile（respond 404）" {
  run env LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
    ENABLE_TAILSCALE=0 ENABLE_FILES=0 ENABLE_DSH=0 ENABLE_MAGPIE=0 ENABLE_MCPGW=0 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies-gated.yaml" --out "$T/out"
  [ "$status" -eq 3 ]
  [ -f "$T/out" ]
  grep -q 'respond 404' "$T/out"
  grep -q '^https://192.168.1.10:8000 {$' "$T/out"
  [ "$(grep -c 'handle_path' "$T/out")" -eq 0 ]
  [[ "$output" == *"警告"* ]]    # 渲染空 stderr 告警
}

@test "⑦e 读取失败兜底（v28-F6）：proxies.yaml 为目录——exit 3 写最小 Caddyfile 不再硬失败" {
  mkdir -p "$T/bad-dir"
  run env LAN_IP=192.168.1.10 WEB_PORT=8000 ENABLE_TAILSCALE=0 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$T/bad-dir" --out "$T/out"
  [ "$status" -eq 3 ]
  [ -f "$T/out" ]
  grep -q 'handle /healthz' "$T/out"
  grep -q 'respond "ok" 200' "$T/out"
  grep -q 'respond 404' "$T/out"
  [[ "$output" == *"读取失败"* ]]   # stderr 注明读取失败与兜底语义
}

@test "⑧a bash -n 全部 gw 脚本通过" {
  bash -n "$COMMON/deploy/gw-render.sh"
  bash -n "$COMMON/deploy/gw-reload.sh"
  bash -n "$COMMON/deploy/gw-caddy.sh"
}

@test "⑧b 夹具 YAML python3 可解析（六条目 + gated 条目数合规）" {
  command -v python3 >/dev/null 2>&1
  python3 -c "import yaml" 2>/dev/null
  python3 - "$FIX/proxies.yaml" "$FIX/proxies-gated.yaml" <<'PY'
import sys, yaml
a = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))["proxies"]
g = yaml.safe_load(open(sys.argv[2], encoding="utf-8"))["proxies"]
assert len(a) == 6 and len(g) == 5, (len(a), len(g))
assert a[2]["port"] == 8081 and a[2]["feature"] == "ENABLE_FILES"
assert a[3]["scheme"] == "https" and g[-1].get("skip") is True
PY
}

@test "⑨ /selftest 自检状态页路由（v24 SV-2）：三站点块各一处 + 最小配置保留" {
  run env LAN_IP=192.168.1.10 TS_IP=100.100.2.5 TS_NAME=devbox-gw WEB_PORT=8000 \
    ENABLE_TAILSCALE=1 ENABLE_FILES=1 ENABLE_DSH=1 ENABLE_MAGPIE=1 ENABLE_MCPGW=1 \
    GW_VALIDATE=0 bash "$RENDER" --proxies "$FIX/proxies.yaml" --out "$T/out"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'handle /selftest/\*' "$T/out")" -eq 3 ]
  [ "$(grep -c 'redir /selftest /selftest/ 308' "$T/out")" -eq 3 ]
  grep -q 'root /opt/devbox/gw/selftest' "$T/out"
  grep -q 'index index.html' "$T/out"
  # proxies 之前接线（状态页路由优先于反代条目）：首个 handle /selftest 行号 < 首个 handle_path 行号
  [ "$(grep -n 'handle /selftest/\*' "$T/out" | head -1 | cut -d: -f1)" \
    -lt "$(grep -n 'handle_path /proxies/' "$T/out" | head -1 | cut -d: -f1)" ]
  # TS=0 全关场景（exit 3 最小配置）仍保留 /selftest 路由
  run env LAN_IP=192.168.1.10 WEB_PORT=8000 ENABLE_TAILSCALE=0 ENABLE_FILES=0 \
    ENABLE_DSH=0 ENABLE_MAGPIE=0 ENABLE_MCPGW=0 GW_VALIDATE=0 \
    bash "$RENDER" --proxies "$FIX/proxies-gated.yaml" --out "$T/min"
  [ "$status" -eq 3 ]
  grep -q 'handle /selftest/\*' "$T/min"
  [ "$(grep -c 'handle_path' "$T/min")" -eq 0 ]
}
