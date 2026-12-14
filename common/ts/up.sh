#!/usr/bin/env bash
# 节点上线：./up.sh [--hostname <名称>] [--container <容器名>]
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

HOSTNAME_ARG="" TARGET=""
while [ $# -gt 0 ]; do
  case "$1" in
    --hostname) HOSTNAME_ARG="--hostname=$2"; shift 2 ;;
    --container) TARGET="$2"; shift 2 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

TS_CLI=(tailscale)
[ -n "$TARGET" ] && TS_CLI=(docker exec "$TARGET" tailscale)
${TS_SUDO} "${TS_CLI[@]}" up ${HOSTNAME_ARG}
"${TS_CLI[@]}" status
