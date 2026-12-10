#!/usr/bin/env bash
# =============================================================================
# gateway.sh —— magpie-gw 纯网关功能自检（feat/magpie-gw v1.0 · 2026-12-10）
# 用法：./tests/gateway.sh          # 全部自动用例（需已 ./deploy-up.sh up -d 且 TS 在线）
#       GW_TS_IP=100.x.y.z ./tests/gateway.sh
# 覆盖：TS 上线/节点名、网关鉴权(401/200)、/v1/models、面板 401/带 k、redact=on、key 启用态
# 手动用例（浏览器真实场景）见 tests/MANUAL.md
# =============================================================================
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok(){ echo "PASS: $1"; PASS=$((PASS+1)); }
no(){ echo "FAIL: $1"; FAIL=$((FAIL+1)); }
state(){ python3 -c "import yaml;print(yaml.safe_load(open('deploy-state.yaml'))['$1'].get('$2',''))" 2>/dev/null; }

TS_IP="${GW_TS_IP:-$(state tailscale ts_ipv4)}"
GW_KEY="$(state magpie gateway_key)"
WEB_KEY="$(state magpie web_key)"
PROJ="${COMPOSE_PROJECT:-magpie-gw}"
B="http://$TS_IP"
c(){ curl -s --noproxy '*' --max-time 8 "$@"; }

# T1 TS 容器在线且节点名=magpie-ts
H="$(docker exec "$PROJ-ts" hostname 2>/dev/null)"
[ "$H" = "magpie-ts" ] && ok "T1 TS 节点名=magpie-ts" || no "T1 TS 节点名(实际:$H)"
# T2 TS IP 为 100.x CGNAT
case "$TS_IP" in 100.*) ok "T2 TS_IP=100.x($TS_IP)";; *) no "T2 TS_IP 非法($TS_IP)";; esac
# T3 网关鉴权：错 key 401
[ "$(c -o /dev/null -w '%{http_code}' "$B:3425/v1/models" -H 'Authorization: Bearer wrong-key')" = "401" ] \
  && ok "T3 错 key → 401" || no "T3 错 key 未 401"
# T4 网关鉴权：正确 key → 200
[ "$(c -o /dev/null -w '%{http_code}' "$B:3425/v1/models" -H "Authorization: Bearer $GW_KEY")" = "200" ] \
  && ok "T4 正确 key → 200" || no "T4 正确 key 未 200"
# T5 key 为启用态（gateway-key list 含 enabled deploy-seed）
docker exec "$PROJ" magpie gateway-key list 2>/dev/null | grep -q "deploy-seed.*enabled" \
  && ok "T5 deploy-seed key enabled" || no "T5 key 未启用"
# T6 面板：无 k → 401
[ "$(c -o /dev/null -w '%{http_code}' "$B:3430/")" = "401" ] && ok "T6 面板无 k → 401" || no "T6 面板未拒匿名"
# T7 面板：带 k → 非 401
[ "$(c -o /dev/null -w '%{http_code}' "$B:3430/?k=$WEB_KEY")" != "401" ] && ok "T7 面板带 k 可访问" || no "T7 面板带 k 被拒"
# T8 redact=on（内置默认脱敏规则）
[ "$(docker exec "$PROJ" magpie settings get redact 2>/dev/null | tail -1)" = "on" ] \
  && ok "T8 redact=on" || no "T8 redact 未开启"
# T9 ALLOW_IPS 仅 tailnet/回环（compose 渲染核对）
grep -q '100.64.0.0/10,127.0.0.0/8' docker-compose.yml && ok "T9 MAGPIE_ALLOW_IPS=tailnet+回环" || no "T9 ALLOW_IPS 口径漂移"
# T10 健康态
S="$(docker ps --format '{{.Names}} {{.Status}}' | grep "^$PROJ ")"
echo "$S" | grep -qE "healthy|health: starting" && ok "T10 容器健康($S)" || no "T10 容器状态异常($S)"

echo "----"
echo "自动用例：$PASS 通过 / $FAIL 失败"
[ "$FAIL" -eq 0 ]
