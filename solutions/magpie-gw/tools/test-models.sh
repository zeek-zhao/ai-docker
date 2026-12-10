#!/usr/bin/env bash
# =============================================================================
# test-models.sh —— 网关可用模型逐个探测（R7 的 CLI 等价实现）
# 背景：gateway 模式无 GUI，插件「测试模型」按钮不可用；本脚本提供同能力：
#       列出 our-free-model 通道全部 free 模型并逐个发 1 条 max_tokens=8 测试消息。
# 用法：GW_URL=https://100.91.201.123 GW_KEY=<gateway_key> ./test-models.sh
#       （本机亦可 GW_URL=http://127.0.0.1:8000；自签证书自动 -k 跳过）
# 退出码：0 至少一个模型可用；1 全部不可用/参数缺失。
# =============================================================================
set -uo pipefail
GW_URL="${GW_URL:-https://100.91.201.123}"
GW_KEY="${GW_KEY:?need GW_KEY (deploy-state.yaml → magpie.gateway_key)}"
CURL="curl -sk --noproxy * --max-time 200"

models=$($CURL -H "Authorization: Bearer $GW_KEY" "$GW_URL/v1/models" \
  | grep -oE '"id": *"[^"]+"' | cut -d'"' -f4 | grep '^our-free-model/' | sort) || { echo "无法获取模型列表"; exit 1; }
[ -n "$models" ] || { echo "模型列表为空（网关未同步目录？稍候 15 分钟探针自动刷新）"; exit 1; }

ok=0; total=0
while IFS= read -r m; do
  total=$((total+1))
  r=$($CURL -X POST "$GW_URL/v1/chat/completions" \
      -H "Authorization: Bearer $GW_KEY" -H "Content-Type: application/json" \
      -d "{\"model\":\"$m\",\"messages\":[{\"role\":\"user\",\"content\":\"reply with exactly OK\"}],\"max_tokens\":8}" \
      )
  if echo "$r" | grep -q "finish_reason"; then
    echo "✅ $m"; ok=$((ok+1))
  else
    echo "❌ $m :: $(echo "$r" | grep -oE '"message":"[^"]{0,60}' | cut -d'"' -f4)"
  fi
done <<< "$models"
echo "—— $ok/$total 可用"
exit $(( ok > 0 ? 0 : 1 ))
