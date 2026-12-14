#!/bin/sh
# TS-3 薄壳（T-11 批次一 2026-12-14；TS-04 2026-12-15 镜像内副本优先）：
# 本体唯一：common/ts/extract-hosts.sh（docs/13.4 §6）。本壳无业务逻辑，仅路径定位转发。
# 解析顺序：①镜像内固定副本 /opt/devbox/common/ts（TS-04 构建期 COPY + PATH 注入；
# 镜像内 tools/runtime 同名项为指向该副本的符号链接，本分支在仓库形态命中）
# ②仓库相对路径（宿主侧调用）。
if [ -f /opt/devbox/common/ts/extract-hosts.sh ]; then
  exec sh /opt/devbox/common/ts/extract-hosts.sh "$@"
fi
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd) || exit 1
exec sh "$SCRIPT_DIR/../../../../common/ts/extract-hosts.sh" "$@"
