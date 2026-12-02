#!/usr/bin/env bash
# ts-cleanup —— Tailscale 防重名启动（TD-012/T17.1 + M18 密文化）
# 用法：ts-cleanup <hostname> [--loop]
#   --loop：常驻模式——首轮立即清理，之后每 6 小时重复（M19/T19.8 周期化）
# 凭证来源（按优先级）：
#   1) 环境变量 TAILSCALE_API_KEY（.env 直接注入）
#   2) 明文文件 TS_API_KEY_FILE（默认 ~/.config/devbox/tailscale-api-key，
#      由 render-config 从 values.yaml 渲染落位）
#   两者皆无 → 跳过清理（警告，不阻塞启动）
# 行为：调 Tailscale 管理 API，删除 tailnet 内与 <hostname> 同名（含 -N 后缀变体）的旧设备。
set -u
HOST="${1:-devbox}"
LOOP=0
[ "${2:-}" = "--loop" ] && LOOP=1
KEY="${TAILSCALE_API_KEY:-}"
KEY_FILE="${TS_API_KEY_FILE:-$HOME/.config/devbox/tailscale-api-key}"

# 凭证解析：env > 渲染产物文件
if [ -z "$KEY" ] && [ -n "$KEY_FILE" ] && [ -f "$KEY_FILE" ]; then
  KEY=$(tr -d '[:space:]' < "$KEY_FILE" 2>/dev/null)
  [ -n "$KEY" ] && echo "[ts-cleanup] 已从 $KEY_FILE 读取 API Key"
fi
if [ -z "$KEY" ]; then
  echo "[ts-cleanup] 无可用 API Key（env TAILSCALE_API_KEY 或 $KEY_FILE 均缺失），跳过同名设备清理"
  # 仅在 --loop 常驻模式空转（unless-stopped 下 exit 会导致 Restarting 循环刷日志）；
  # 一次性调用直接返回，便于测试与手工排查
  [ "$LOOP" = "1" ] && exec sleep 2147483647
  exit 0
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
