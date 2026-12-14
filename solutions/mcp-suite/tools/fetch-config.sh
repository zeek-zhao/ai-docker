#!/usr/bin/env bash
# =============================================================================
# fetch-config.sh —— 从备份仓拉取 mcp-suite 三层配置最新快照（薄壳 · BK-05 收敛）
# 快照链 = backup 仓 mcp/RSZ-<主机短名>-<YYYYMMDD-HHMM>.yaml（backup-config.sh 生成）
# 用法：
#   fetch-config.sh                     # 取备份仓 mcp/ 下最新 RSZ-*.yaml
#   fetch-config.sh --host <短名>       # 只在该主机短名的快照里取最新
#   fetch-config.sh --file <本地yaml>   # 使用本地既有文件（离线/演练）
#   DRY_RUN=1                           # 只打印将执行动作，不触远端
# 产出：deploy/config-from-backup.yaml（本地私有 600；仅是候选，须 validate 通过才可部署）
# 正源：common/backup-lib.sh bk_list_dir/bk_pick_latest/bk_download_file（不再内联 GitHub API 直写）
# Token 来源：GH_TOKEN/GITHUB_TOKEN env > .mcp-suite.local 的 GH_TOKEN_FILE；仓库 = BACKUP_REPO
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${HERE}/deploy/config-from-backup.yaml"
HOST_FILTER=""
if [ "${1:-}" = "--file" ]; then
  [ -n "${2:-}" ] && [ -f "$2" ] || { echo "用法: fetch-config.sh --file <本地yaml>" >&2; exit 1; }
  mkdir -p "$(dirname "$OUT")" && cp "$2" "$OUT" && chmod 600 "$OUT"
  echo "[fetch] 已使用本地文件 → $OUT"; exit 0
fi
while [ $# -gt 0 ]; do case "$1" in
  --host) HOST_FILTER="$2"; shift 2;;
  *) echo "未知参数 $1" >&2; exit 1;;
esac; done

LOCALS="${HERE}/.mcp-suite.local"
GH_TOKEN_FILE="$(grep -E '^GH_TOKEN_FILE=' "$LOCALS" 2>/dev/null | cut -d= -f2- || true)"
REPO=$(grep -E '^BACKUP_REPO=' "$LOCALS" 2>/dev/null | cut -d= -f2- || true)
REPO="${REPO:-zeek-zhao/backup}"
DIR_IN_REPO="mcp"
PAT='RSZ-'
[ -n "$HOST_FILTER" ] && PAT="RSZ-${HOST_FILTER}-"

# 备份库正源（BK-05）：三级候选（方案局部 common → 仓库根 common → /kit/common 镜像）
LIB_CAND="${HERE}/tools/../common/backup-lib.sh"
[ -f "$LIB_CAND" ] || LIB_CAND="${HERE}/../../common/backup-lib.sh"
[ -f "$LIB_CAND" ] || LIB_CAND="/kit/common/backup-lib.sh"
[ -f "$LIB_CAND" ] || { echo "[FATAL] 未找到 common/backup-lib.sh（方案局部/仓库根//kit/common）" >&2; exit 1; }
BK_TOKEN_FILE="${GH_TOKEN_FILE:-${BK_TOKEN_FILE:-$HOME/.config/mcp-suite/backup.token}}"
# shellcheck source=/dev/null
source "$LIB_CAND"

if [ "${DRY_RUN:-0}" = "1" ]; then
  echo "[fetch][dry-run] 将从 ${REPO} 拉取 ${DIR_IN_REPO}/ 下最新 ${PAT}*.yaml → $OUT；未触远端"
  exit 0
fi
[ -n "$(bk_token)" ] || { echo "[FATAL] 缺少备份仓 token（GH_TOKEN / .mcp-suite.local:GH_TOKEN_FILE）" >&2; exit 1; }

LIST=$(bk_list_dir "$REPO" "" "$DIR_IN_REPO") || { echo "[FATAL] 备份仓目录读取失败（${REPO}/${DIR_IN_REPO}）" >&2; exit 1; }
LATEST=$(bk_pick_latest "$LIST" "$PAT" ".yaml") || true
[ -n "$LATEST" ] || { echo "[FATAL] 备份仓中未找到 ${PAT}*.yaml 快照" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
bk_download_file "$REPO" "" "${DIR_IN_REPO}/${LATEST}" "$OUT.tmp" \
  || { echo "[FATAL] 快照内容下载失败（$LATEST）" >&2; exit 1; }
mv "$OUT.tmp" "$OUT" && chmod 600 "$OUT"
echo "[fetch] 最新快照 $LATEST → $OUT（$(wc -l < "$OUT") 行；使用前须 validate-config.sh 校验通过）"
