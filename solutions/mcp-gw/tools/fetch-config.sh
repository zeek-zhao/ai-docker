#!/usr/bin/env bash
# =============================================================================
# fetch-config.sh —— 从备份仓拉取本方案最新快照（通道 B：远端配置）
# 用法: fetch-config.sh [--yaml <mcp-gw.yaml 读取 backup 参数>] [--out <文件>] [--host <短名>] [--file <本地yaml>]
#   仓/目录/前缀优先读 yaml 的 config.backup.*（单一来源）；无 yaml 时回落 env BACKUP_REPO/BACKUP_DIR/BACKUP_PREFIX
#   快照名：<dir>/<prefix>-<host>-<YYYYMMDD-HHMM>.yaml，取最新
# 依赖: common/backup-lib.sh（BK-05 收敛：三级候选链，禁方案侧分叉副本）；Token: GH_TOKEN/GITHUB_TOKEN env > BK_TOKEN_FILE
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# 备份库正源（BK-05 单仓迁移收敛）：common/backup-lib.sh 三级候选（方案局部 common → 仓库根 common → /kit/common 镜像）
LIB_CAND="${HERE}/tools/../common/backup-lib.sh"
[ -f "$LIB_CAND" ] || LIB_CAND="${HERE}/../../common/backup-lib.sh"
[ -f "$LIB_CAND" ] || LIB_CAND="/kit/common/backup-lib.sh"
[ -f "$LIB_CAND" ] || { echo "[FATAL] 未找到 common/backup-lib.sh（方案局部/仓库根//kit/common）" >&2; exit 1; }
# shellcheck source=/dev/null
source "$LIB_CAND"
YAML_SRC="${HERE}/deploy/mcp-gw.yaml"
OUT="${HERE}/deploy/config-from-backup.yaml"
HOST_FILTER=""
while [ $# -gt 0 ]; do case "$1" in
  --yaml) YAML_SRC="$2"; shift 2;;
  --out) OUT="$2"; shift 2;;
  --host) HOST_FILTER="$2"; shift 2;;
  --file) [ -n "${2:-}" ] && [ -f "$2" ] || { echo "用法: fetch-config.sh --file <本地yaml>" >&2; exit 1; }
          mkdir -p "$(dirname "$OUT")"; cp "$2" "$OUT"; chmod 600 "$OUT"
          echo "[fetch] 已使用本地文件 → $OUT"; exit 0;;
  *) echo "未知参数 $1" >&2; exit 1;;
esac; done

# 备份参数：yaml config.backup.* > env > 默认
if [ -f "$YAML_SRC" ]; then
  read -r REPO BDIR BPREFIX <<< "$(python3 - "$YAML_SRC" <<'PY'
import sys, yaml
b = (yaml.safe_load(open(sys.argv[1])).get("config", {}).get("backup") or {})
print(b.get("repo", ""), b.get("dir", "mcp-gw"), b.get("prefix", "MCPGW"))
PY
)"
fi
REPO="${REPO:-${BACKUP_REPO:-zeek-zhao/backup}}"
BDIR="${BDIR:-${BACKUP_DIR:-mcp-gw}}"
BPREFIX="${BPREFIX:-${BACKUP_PREFIX:-MCPGW}}"

[ -n "$(bk_token)" ] || { echo "[FATAL] 缺少备份仓 token（GH_TOKEN/GITHUB_TOKEN/BK_TOKEN_FILE）" >&2; exit 1; }
LIST=$(bk_list_dir "$REPO" "" "$BDIR") || { echo "[FATAL] 备份仓目录读取失败（${REPO}/${BDIR}）" >&2; exit 1; }
PREFIX="$BPREFIX-"
[ -n "$HOST_FILTER" ] && PREFIX="${BPREFIX}-${HOST_FILTER}-"
LATEST=$(bk_pick_latest "$LIST" "$PREFIX" ".yaml") || true
[ -n "$LATEST" ] || { echo "[FATAL] 备份仓 ${BDIR}/ 下未找到 ${PREFIX}*.yaml 快照" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
bk_download_file "$REPO" "" "${BDIR}/${LATEST}" "$OUT"
chmod 600 "$OUT"
echo "[fetch] 最新快照 ${BDIR}/${LATEST} → $OUT（$(wc -l < "$OUT") 行；使用前须 validate-config.sh 校验通过）"
