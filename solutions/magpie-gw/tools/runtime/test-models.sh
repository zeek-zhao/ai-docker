#!/usr/bin/env bash
# =============================================================================
# test-models.sh —— 网关可用模型逐个探测（R7 的 CLI 等价实现）
# 背景：gateway 模式无 GUI，插件「测试模型」按钮不可用；本脚本提供同能力：
#       列出 our-free-model 通道全部 free 模型并逐个发 1 条 max_tokens=8 测试消息。
# 用法：./test-models.sh [URL]（或 GW_URL=… GW_KEY=… 环境变量）
#   URL 可自行填入：TS IPv4 / TS 域名 / 本地出网 IP（含 :8000 端口可选，默认 443）
#   缺省顺序：位置参数 → GW_URL → deploy/deploy-state.yaml 的 ts_ipv4（主口径）
# 退出码：0 至少一个模型可用；1 全部不可用/参数缺失。
# =============================================================================
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE="$SCRIPT_DIR/../../deploy/deploy-state.yaml"
sv(){ [ -f "$STATE" ] && grep -E "^[[:space:]]*$1:" "$STATE" | head -1 | sed -E "s/^[[:space:]]*$1:[[:space:]]*//; s/[\"']//g; s/[[:space:]]*#.*//"; }
GW_URL="${1:-${GW_URL:-}}"
[ -n "$GW_URL" ] || GW_URL="https://$(sv ts_ipv4)"
[ -n "$GW_URL" ] && [ "$GW_URL" != "https://" ] || { echo "用法：$0 <URL>（如 https://<TS_IP> 或 https://<LAN_IP>:8000）"; exit 1; }
GW_KEY="${GW_KEY:-$(sv gateway_key_usage)}"; [ -n "$GW_KEY" ] || { echo "缺 GW_KEY（state magpie.gateway_key_usage 或环境变量）"; exit 1; }
echo "目标：$GW_URL（Key：${GW_KEY:0:8}…）"
curlw(){ curl -sk --noproxy '*' --max-time 200 "$@"; }

models=$(curlw -H "Authorization: Bearer $GW_KEY" "$GW_URL/v1/models" \
  | grep -oE '"id": *"[^"]+"' | cut -d'"' -f4 | grep '^our-free-model/' | sort) || { echo "无法获取模型列表"; exit 1; }
[ -n "$models" ] || { echo "模型列表为空（网关未同步目录？稍候 15 分钟探针自动刷新）"; exit 1; }

ok=0; total=0
JSON_OUT=""
while IFS= read -r m; do
  total=$((total+1))
  t0=$(date +%s)
  r=$(curlw -X POST "$GW_URL/v1/chat/completions" \
      -H "Authorization: Bearer $GW_KEY" -H "Content-Type: application/json" \
      -d "{\"model\":\"$m\",\"messages\":[{\"role\":\"user\",\"content\":\"reply with exactly OK\"}],\"max_tokens\":8}" \
      )
  dt=$(( $(date +%s) - t0 ))
  if echo "$r" | grep -q "finish_reason"; then
    echo "✅ $m"; ok=$((ok+1)); st="ok"; msg=""
  else
    echo "❌ $m :: $(echo "$r" | grep -oE '"message":"[^"]{0,60}' | cut -d'"' -f4)"; st="fail"
    msg=$(echo "$r" | grep -oE '"message":"[^"]{0,60}' | cut -d'"' -f4)
  fi
  # v6 优化 #13：JSON 行输出（供 CI/看板消费；--json 时只输出此格式）
  line=$(printf '{"model":"%s","status":"%s","latency_s":%d,"message":"%s"}' "$m" "$st" "$dt" "$msg")
  if [ "${JSON_ONLY:-0}" = "1" ]; then echo "$line"; else JSON_OUT="$JSON_OUT$line
"; fi
done <<< "$models"
if [ "${JSON_ONLY:-0}" = "1" ]; then exit $(( ok > 0 ? 0 : 1 )); fi
echo "—— $ok/$total 可用"
[ -n "$JSON_OUT" ] && printf '%s' "$JSON_OUT" > tests/out/model-probe.jsonl 2>/dev/null || true
exit $(( ok > 0 ? 0 : 1 ))
