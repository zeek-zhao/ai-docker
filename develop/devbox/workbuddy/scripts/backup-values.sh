#!/usr/bin/env bash
# =============================================================================
# backup-values.sh —— workbuddy 部署 values 备份（v6.5 起为通用脚本薄封装）
# 实现已泛化至 ../local/scripts/backup-deploy-values.sh（env=devbox-workbuddy）；
# 本文件保留兼容既有调用入口与 --check 用法。
# =============================================================================
set -euo pipefail
GEN="$(cd "$(dirname "$0")/../../local/scripts" && pwd)/backup-deploy-values.sh"
[ -f "$GEN" ] || { echo "缺少通用脚本：$GEN" >&2; exit 1; }
exec bash "$GEN" --env devbox-workbuddy "$@"
