#!/usr/bin/env bash
# =============================================================================
# test-mcp.sh —— MCP 端点连通性测试（R7 CLI 等价 · 2026-12-10 批示④）
# 用法：./test-mcp.sh [URL]（缺省 = deploy/deploy-state.yaml 的 ts_ipv4，主口径）
#   URL 可自行填入：TS IPv4 / TS 域名 / 本地出网 IP（:8000 端口可选）
# 检查：/mcp/magpie/hub 鉴权 + 工具清单 + on-demand 模式；/mcp/magpie/sse 握手
# =============================================================================
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE="$SCRIPT_DIR/../../deploy/deploy-state.yaml"
sv(){ [ -f "$STATE" ] && grep -E "^[[:space:]]*$1:" "$STATE" | head -1 | sed -E "s/^[[:space:]]*$1:[[:space:]]*//; s/[\"']//g; s/[[:space:]]*#.*//"; }
GW_URL="${1:-${GW_URL:-}}"; [ -n "$GW_URL" ] || GW_URL="https://$(sv ts_ipv4)"
[ -n "$GW_URL" ] && [ "$GW_URL" != "https://" ] || { echo "用法：$0 <URL>"; exit 1; }
GW_KEY="${GW_KEY:-$(sv gateway_key_usage)}"; [ -n "$GW_KEY" ] || { echo "缺 GW_KEY"; exit 1; }
curlw(){ curl -sk --noproxy '*' --max-time 30 "$@"; }
echo "目标：$GW_URL"
echo "== 1. 无鉴权（应 401）=="
curlw -o /dev/null -w '  %{http_code}\n' "$GW_URL/mcp/magpie/hub"
echo "== 2. Bearer 鉴权 hub（应 200，列工具）=="
R=$(curlw -H "Authorization: Bearer $GW_KEY" "$GW_URL/mcp/magpie/hub")
echo "$R" | python3 -c "import json,sys;d=json.load(sys.stdin);ts=d.get('tools',d);print('  tools:',len(ts) if isinstance(ts,list) else list(ts)[:5])" 2>/dev/null || echo "  ${R:0:120}"
echo "== 3. on-demand 模式 =="
curlw -o /dev/null -w '  %{http_code}\n' -H "Authorization: Bearer $GW_KEY" "$GW_URL/mcp/magpie/hub?tools=on-demand"
echo "== 4. SSE 握手 =="
curlw -N --max-time 6 -H "Authorization: Bearer $GW_KEY" "$GW_URL/mcp/magpie/sse" 2>/dev/null | head -c 200; echo
echo "== 5. 面板 MCP 页（web_key 拼接直达）=="
WEBK=$(sv web_key); [ -n "$WEBK" ] && echo "  $GW_URL/?k=$WEBK&view=mcp" || echo "  （面板：浏览器打开 $GW_URL 输入 web_key）"