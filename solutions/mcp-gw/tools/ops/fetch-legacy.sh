#!/usr/bin/env bash
# =============================================================================
# fetch-legacy.sh —— 从备份仓 mcp/ 目录拉取旧 mcp-suite RSZ 快照（数据继承源）
# 用法: fetch-legacy.sh [--out <文件>] [--host <短名>]
# 依赖: common/backup-lib.sh（bk_token/bk_list_dir/bk_pick_latest/bk_download_file）
# Token: GH_TOKEN/GITHUB_TOKEN env > BK_TOKEN_FILE（默认 ~/.config/mcp-gw/backup.token）
# 仓/目录固定：zeek-zhao/backup 的 mcp/（旧 mcp-suite 快照链；可用 BACKUP_REPO/LEGACY_DIR 覆盖）
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
_lib=""
for _c in "${HERE}/common/backup-lib.sh" "${HERE}/../common/backup-lib.sh" "${HERE}/../../common/backup-lib.sh" /kit/common/backup-lib.sh; do
  [ -f "$_c" ] && { _lib="$_c"; break; }
done
[ -n "$_lib" ] || { echo "[FATAL] 未找到 common/backup-lib.sh（探测链：HERE/common、HERE/../common、HERE/../../common、/kit/common）" >&2; exit 1; }
# shellcheck source=/dev/null
source "$_lib"
type bk_token >/dev/null 2>&1 || { echo "[FATAL] backup-lib.sh 加载异常（$_lib）" >&2; exit 1; }
OUT="${HERE}/deploy/.legacy-snapshot.yaml"
HOST_FILTER=""
while [ $# -gt 0 ]; do case "$1" in
  --out) OUT="$2"; shift 2;;
  --host) HOST_FILTER="$2"; shift 2;;
  *) echo "未知参数 $1" >&2; exit 1;;
esac; done
REPO="${BACKUP_REPO:-zeek-zhao/backup}"
DIR_IN_REPO="${LEGACY_DIR:-mcp}"
[ -n "$(bk_token)" ] || { echo "[FATAL] 缺少备份仓 token（GH_TOKEN/GITHUB_TOKEN/BK_TOKEN_FILE）" >&2; exit 1; }

LIST=$(bk_list_dir "$REPO" "" "$DIR_IN_REPO") || { echo "[FATAL] 备份仓目录读取失败（${REPO}/${DIR_IN_REPO}）" >&2; exit 1; }
PREFIX="RSZ-"
[ -n "$HOST_FILTER" ] && PREFIX="RSZ-${HOST_FILTER}-"
LATEST=$(bk_pick_latest "$LIST" "$PREFIX" ".yaml") || true
[ -n "$LATEST" ] || { echo "[FATAL] 备份仓 ${DIR_IN_REPO}/ 下未找到 ${PREFIX}*.yaml 快照" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
bk_download_file "$REPO" "" "${DIR_IN_REPO}/${LATEST}" "$OUT"
chmod 600 "$OUT"
echo "[legacy] 最新旧快照 ${DIR_IN_REPO}/${LATEST} → $OUT（$(wc -l < "$OUT") 行）"
