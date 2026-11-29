#!/usr/bin/env bash
# ts-cleanup —— Tailscale 防重名启动（TD-012/T17.1 + M18 密文化）
# 用法：ts-cleanup <hostname> [--loop]
#   --loop：常驻模式——首轮立即清理，之后每 6 小时重复（M19/T19.8 周期化）
# 凭证来源（按优先级）：
#   1) 环境变量 TAILSCALE_API_KEY（.env 直接注入）
#   2) 加密文件 TS_API_KEY_FILE（镜像内置 /usr/local/share/devbox/secrets/tailscale-api-key.age，
#      以 TS_AGE_KEY（部署 key.txt，compose 挂载 /run/devbox/key.txt:ro）解密——免 .env 配置）
#   两者皆无 → 跳过清理（警告，不阻塞启动）
# 行为：调 Tailscale 管理 API，删除 tailnet 内与 <hostname> 同名（含 -N 后缀变体）的旧设备。
set -u
HOST="${1:-devbox}"
LOOP=0
[ "${2:-}" = "--loop" ] && LOOP=1
KEY="${TAILSCALE_API_KEY:-}"
KEY_FILE="${TS_API_KEY_FILE:-}"
AGE_KEY="${TS_AGE_KEY:-}"

# 凭证解析：env > 加密文件
if [ -z "$KEY" ] && [ -n "$KEY_FILE" ] && [ -f "$KEY_FILE" ] && [ -n "$AGE_KEY" ] && [ -f "$AGE_KEY" ]; then
  KEY=$(age -d -i "$AGE_KEY" "$KEY_FILE" 2>/dev/null | tr -d '[:space:]')
  [ -n "$KEY" ] && echo "[ts-cleanup] 已从内置密文解密 API Key（$KEY_FILE）"
fi
if [ -z "$KEY" ]; then
  echo "[ts-cleanup] 无可用 API Key（env TAILSCALE_API_KEY 或密文+key.txt 均缺失），跳过同名设备清理"
# 常驻空转（unless-stopped 下 exit 会导致 Restarting 循环刷日志）
exec sleep 2147483647
fi
API="https://api.tailscale.com/api/v2"
AUTH="Authorization: Bearer ${KEY}"
# 1) 列出设备
DEVS=$(curl -s --max-time 20 -H "$AUTH" "$API/tailnet/-/devices" || echo "")
if [ -z "$DEVS" ] || printf '%s' "$DEVS" | grep -q '"message":".*unauthorized'; then
  echo "[ts-cleanup] API 不可达或令牌无效，跳过清理"; exit 0
fi
# 2) 找同名（name 形如 devbox.tailXXXX.ts.net. 或 devbox-2.…）——精确匹配主机段
IDS=$(printf '%s' "$DEVS" | jq -r --arg h "$HOST" \
  '.devices[] | select(.name | split(".")[0] == $h or (startswith($h + "-") and (.name | split(".")[0] | test("^" + $h + "-[0-9]+$")))) | .id' 2>/dev/null)
if [ -z "$IDS" ]; then
  echo "[ts-cleanup] 无同名设备（$HOST）"
else
  # 3) 逐个删除
  for id in $IDS; do
    CODE=$(curl -s --max-time 20 -o /dev/null -w "%{http_code}" -X DELETE -H "$AUTH" "$API/device/$id")
    echo "[ts-cleanup] 删除设备 $id → HTTP $CODE"
  done
  echo "[ts-cleanup] 同名设备清理完成"
fi
# 4) 常驻周期模式（M19/T19.8：每 6 小时）
if [ "$LOOP" = "1" ]; then
  echo "[ts-cleanup] 进入常驻模式（每 6 小时清理一次同名设备）"
  while true; do
    sleep 21600
    IDS=$(curl -s --max-time 20 -H "$AUTH" "$API/tailnet/-/devices" | jq -r --arg h "$HOST" '.devices[] | select(.name | split(".")[0] == $h or (startswith($h + "-") and (.name | split(".")[0] | test("^" + $h + "-[0-9]+$")))) | .id' 2>/dev/null)
    for id in $IDS; do
      curl -s --max-time 20 -o /dev/null -X DELETE -H "$AUTH" "$API/device/$id" && echo "[ts-cleanup] [loop] 删除 $id"
    done
  done
fi
