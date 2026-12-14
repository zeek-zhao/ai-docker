#!/usr/bin/env bash
# 薄壳（W0-2 / TS-01）：实现已迁移 common/ts/find-device.sh，本文件仅参数透传执行
set -euo pipefail
_ts_common="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../../common/ts" && pwd)" || exit 1
[ -f "$_ts_common/find-device.sh" ] || { echo "薄壳：未找到 $_ts_common/find-device.sh" >&2; exit 1; }
exec bash "$_ts_common/find-device.sh" "$@"
