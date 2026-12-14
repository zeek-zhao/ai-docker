#!/usr/bin/env bash
# 节点下线（保留身份，可随时 up 恢复）：./down.sh [--container <容器名>]
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

TARGET=""
[ "${1:-}" = "--container" ] && { TARGET="$2"; shift 2; } || true   # 迁移适配：${1:-} 防无参时 set -u 误伤（裸 down 须可用）

TS_CLI=(tailscale)
[ -n "$TARGET" ] && TS_CLI=(docker exec "$TARGET" tailscale)
${TS_SUDO} "${TS_CLI[@]}" down
echo "已下线（管理后台节点仍保留，common/ts/up.sh 或 ts-cli up 可恢复）"
