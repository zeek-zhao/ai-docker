#!/usr/bin/env bash
# 按名称查询节点 ID（控制面延迟重试）：./find-device.sh <节点名>
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_dev_vars

NAME="${1:?用法: $0 <节点名>}"
if find_device_id "$NAME" 120; then
  exit 0
else
  echo "[find-device] ${total:-120}s 内未查到节点 $NAME" >&2
  exit 1
fi
