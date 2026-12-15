#!/usr/bin/env bash
# =============================================================================
# installer-entry.sh —— 一键部署 kit 镜像公共入口（v22 阶段二，形态 A）
#
# 用法（kit 镜像内，docker run -it --rm -v /var/run/docker.sock:… ghcr.io/…/<方案>:kit）：
#   installer-entry.sh                          # 布局自动探测（见下）
#   installer-entry.sh --solution-id <ID>       # 指定方案（/kit/solutions/<ID>/deploy）
#   installer-entry.sh --solution-dir <dir>     # 直接指定 deploy 目录（CI/e2e）
#   其余参数透传 installer_main（--deploy-dir/--non-interactive/--upgrade/…）
#
# 布局探测顺序：
#   ① $INS_KIT_ROOT/solutions/<ID>/deploy/questions.yaml（多方案 kit）
#   ② $INS_KIT_ROOT/deploy/questions.yaml（单方案 kit，devbox-ssh 形态）
# 默认 INS_KIT_ROOT=/kit。kit 镜像构建链挂接方式（各方案 deploy-kit/Dockerfile 增 COPY）
# 属待镜像批次，本入口不改动现役镜像构建。
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # …/common/deploy
LIB="$HERE/installer-lib.sh"
[ -f "$LIB" ] || { echo "[entry][错误] 缺公共框架库: $LIB" >&2; exit 1; }
# shellcheck disable=SC1090
source "$LIB"

SOLUTION_DIR=""
SID="${DEPLOY_SOLUTION_ID:-}"
while [ $# -gt 0 ]; do
    case "$1" in
        --solution-dir) SOLUTION_DIR="$2"; shift 2 ;;
        --solution-id) SID="$2"; shift 2 ;;
        *) break ;;
    esac
done

if [ -z "$SOLUTION_DIR" ]; then
    KIT="${INS_KIT_ROOT:-/kit}"
    if [ -n "$SID" ] && [ -f "$KIT/solutions/$SID/deploy/questions.yaml" ]; then
        SOLUTION_DIR="$KIT/solutions/$SID/deploy"
    elif [ -f "$KIT/deploy/questions.yaml" ]; then
        SOLUTION_DIR="$KIT/deploy"
    else
        echo "[entry][错误] 未定位到 questions.yaml（--solution-dir / --solution-id / $KIT 布局均未命中）" >&2
        exit 1
    fi
fi

# 注：installer_main 是 shell 函数，不能用 exec（exec 只认外部命令，函数会报 not found）
installer_main --solution-dir "$SOLUTION_DIR" "$@"
exit $?
