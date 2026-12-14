#!/usr/bin/env bash
# 从 tailnet 删除节点（释放名称）：./remove-node.sh <节点名>
# 仅 API 删除网络侧条目；本机注销请另行 tailscale logout
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_dev_vars

NAME="${1:?用法: $0 <节点名>}"
IDS=$(ts_api GET /tailnet/-/devices | jq -r --arg n "$NAME" \
  '.devices[]? | select(.name | startswith(($n | ascii_downcase))) | .id')
[ -n "$IDS" ] || { echo "未找到节点 $NAME"; exit 1; }
for id in $IDS; do
  code=$(ts_api DELETE "/device/$id" >/dev/null; echo $?)
  echo "已请求删除 $NAME ($id)"
done
sleep 15   # 等待控制面传播
if find_device_id "$NAME" 0 >/dev/null 2>&1; then
  echo "警告：删除后仍能查到同名节点，请检查" >&2; exit 1
fi
echo "名称 $NAME 已释放"
