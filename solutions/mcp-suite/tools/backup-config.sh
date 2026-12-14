#!/usr/bin/env bash
# =============================================================================
# backup-config.sh —— mcp-suite 三层配置快照推送备份仓（薄壳 · BK-05 收敛）
# 用法: backup-config.sh [yaml 路径]
#   yaml 缺省探测顺序：.mcp-suite.local LOCAL_CONFIG > deploy/config-from-backup.yaml
# 命名：mcp/RSZ-<主机短名>-<YYYYMMDD-HHMM>.yaml（主机短名取 YAML meta.host 实际值，防双 RSZ- 前缀）
# 前置：先跑 validate-config.sh，校验通过才允许推送
# 正源：common/backup-lib.sh bk_push_file（blob→tree→commit→ref 契约，见 docs/13.1 §6.3.1；
#       不再内联 GitHub Contents API 直写——2026-12-15 拍板：统一 <owner>/backup 单仓走公共库）
# Token：GH_TOKEN/GITHUB_TOKEN env > .mcp-suite.local GH_TOKEN_FILE（→ BK_TOKEN_FILE）
# 仓库 = .mcp-suite.local BACKUP_REPO（默认 zeek-zhao/backup）；DRY_RUN=1 干跑不触网
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "${HERE}/.mcp-suite.local" ] && # shellcheck disable=SC1091
  source "${HERE}/.mcp-suite.local" || true
YAML="${1:-${LOCAL_CONFIG:-${HERE}/deploy/config-from-backup.yaml}}"
[ -n "$YAML" ] && [ -f "$YAML" ] || { echo "[FATAL] 未找到配置文件（$YAML）；先 init-config.sh 生成或 fetch-config.sh 拉取" >&2; exit 1; }

echo "[backup] 校验 $YAML …"
bash "${HERE}/tools/validate-config.sh" "$YAML" || { echo "[FATAL] 校验未通过，拒绝推送" >&2; exit 1; }

HOST=$(python3 -c "import sys,yaml;print(yaml.safe_load(open(sys.argv[1])).get('meta',{}).get('host','host'))" "$YAML")
STAMP=$(date +%Y%m%d-%H%M)
case "$HOST" in RSZ-*) ;; *) HOST="RSZ-${HOST}";; esac   # 防双前缀（meta.host 已带 RSZ- 时不重复加）
NAME="${HOST}-${STAMP}.yaml"
REPO="${BACKUP_REPO:-zeek-zhao/backup}"
DIR_IN_REPO="mcp"

# 备份库正源（BK-05）：三级候选（方案局部 common → 仓库根 common → /kit/common 镜像）
LIB_CAND="${HERE}/tools/../common/backup-lib.sh"
[ -f "$LIB_CAND" ] || LIB_CAND="${HERE}/../../common/backup-lib.sh"
[ -f "$LIB_CAND" ] || LIB_CAND="/kit/common/backup-lib.sh"
[ -f "$LIB_CAND" ] || { echo "[FATAL] 未找到 common/backup-lib.sh（方案局部/仓库根//kit/common）" >&2; exit 1; }
BK_TOKEN_FILE="${GH_TOKEN_FILE:-${BK_TOKEN_FILE:-$HOME/.config/mcp-suite/backup.token}}"
# shellcheck source=/dev/null
source "$LIB_CAND"

if [ "${DRY_RUN:-0}" = "1" ]; then
  echo "[backup][dry-run] 将推送 ${REPO}/main:${DIR_IN_REPO}/${NAME}（源=$YAML，$(wc -l < "$YAML") 行）；未触远端"
  exit 0
fi
[ -n "$(bk_token)" ] || { echo "[FATAL] 缺少备份仓 token（GH_TOKEN / .mcp-suite.local:GH_TOKEN_FILE）" >&2; exit 1; }

bk_push_file "$REPO" "main" "${DIR_IN_REPO}/${NAME}" "$YAML" "backup: mcp-suite 三层配置快照 ${NAME}"
echo "[backup] 已推送 ${REPO}/${DIR_IN_REPO}/${NAME}"
