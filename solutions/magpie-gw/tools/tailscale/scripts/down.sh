#!/usr/bin/env bash
# 节点下线（保留身份，可随时 up 恢复）：./down.sh [--container <容器名>]
set -euo pipefail
. "$(dirname "$0")/lib.sh"

TARGET=""
[ "$1" = "--container" ] 2>/dev/null && { TARGET="$2"; shift 2; } || true

TS_CLI=(tailscale)
[ -n "$TARGET" ] && TS_CLI=(docker exec "$TARGET" tailscale)
${TS_SUDO} "${TS_CLI[@]}" down
echo "已下线（管理后台节点仍保留，scripts/up.sh 可恢复）"
