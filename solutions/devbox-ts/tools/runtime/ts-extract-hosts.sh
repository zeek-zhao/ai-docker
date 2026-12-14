#!/bin/sh
# TS-3 薄壳（T-11 批次一 2026-12-14）：本体已下沉 common/ts/extract-hosts.sh（docs/13.4 §6）。
# 本壳仅做仓库相对定位转发：参数透传、退出码透传（exec）；无 source 引用点（已勘查），仅命令行调用。
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd) || exit 1
exec sh "$SCRIPT_DIR/../../../../common/ts/extract-hosts.sh" "$@"
