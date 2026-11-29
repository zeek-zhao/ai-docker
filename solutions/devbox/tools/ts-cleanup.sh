#!/usr/bin/env bash
# ts-cleanup —— Tailscale 防重名启动（TD-012/T17.1）
# 用法：ts-cleanup <hostname>   （环境变量 TAILSCALE_API_KEY 必须；缺失则警告跳过）
# 行为：调 Tailscale 管理 API，删除 tailnet 内与 <hostname> 同名（含 -N 后缀变体）的旧设备，保证容器以干净名字上线。
set -u
HOST="${1:-devbox}"
KEY="${TAILSCALE_API_KEY:-}"
if [ -z "$KEY" ]; then
  echo "[ts-cleanup] 未设置 TAILSCALE_API_KEY，跳过同名设备清理（如需自动清理请在 .env 配置）"
  exit 0
fi
API="https://api.tailscale.com/api/v2"
AUTH="Authorization: Bearer ${KEY}"
# 1) 列出设备
DEVS=$(curl -s --max-time 20 -H "$AUTH" "$API/tailnet/-/devices" || echo "")
[ -n "$DEVS" ] || { echo "[ts-cleanup] API 不可达，跳过清理"; exit 0; }
# 2) 找同名（name 形如 devbox.tailXXXX.ts.net. 或 devbox-2.tailXXXX.ts.net.）——精确匹配主机段
IDS=$(printf '%s' "$DEVS" | jq -r --arg h "$HOST" \
  '.devices[] | select(.name | split(".")[0] == $h or (startswith($h + "-") and (.name | split(".")[0] | test("^" + $h + "-[0-9]+$")))) | .id' 2>/dev/null)
if [ -z "$IDS" ]; then
  echo "[ts-cleanup] 无同名设备（$HOST）"
  exit 0
fi
# 3) 逐个删除（旧设备其 machine 身份即失效）
for id in $IDS; do
  CODE=$(curl -s --max-time 20 -o /dev/null -w "%{http_code}" -X DELETE -H "$AUTH" "$API/device/$id")
  echo "[ts-cleanup] 删除设备 $id → HTTP $CODE"
done
echo "[ts-cleanup] 同名设备清理完成，可安全启动"
