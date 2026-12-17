#!/usr/bin/env bash
# =============================================================================
# make-backup.sh —— 校验通过后把当前配置推送备份仓（快照链 <dir>/<prefix>-<host>-<stamp>.yaml）
# 用法: make-backup.sh [yaml 路径]（缺省 deploy/mcp-gw.yaml > deploy/config-from-backup.yaml > deploy/.legacy-snapshot.yaml）
# 仓/目录/前缀读 yaml config.backup.*；主机短名取 yaml meta.host；同名覆盖需 sha（backup-lib 已处理）
# 依赖: common/backup-lib.sh（bk_push_file）；Token: GH_TOKEN/GITHUB_TOKEN env > BK_TOKEN_FILE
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
YAML="${1:-}"
[ -n "$YAML" ] || for c in "${HERE}/deploy/mcp-gw.yaml" "${HERE}/deploy/config-from-backup.yaml"; do
  [ -f "$c" ] && { YAML="$c"; break; }
done
[ -n "$YAML" ] && [ -f "$YAML" ] || { echo "[FATAL] 未找到配置文件；先 init-config 生成或 fetch-config 拉取" >&2; exit 1; }

echo "[backup] 校验 $YAML …"
bash "${HERE}/tools/build/validate-config.sh" "$YAML" || { echo "[FATAL] 校验未通过，拒绝推送" >&2; exit 1; }

read -r REPO BDIR BPREFIX HOST <<< "$(python3 - "$YAML" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
cfg = doc.get("config", {}); b = cfg.get("backup") or {}
host = (doc.get("meta", {}) or {}).get("host") or "host"
if not str(host).startswith(str(b.get("prefix", "MCPGW")) + "-") and not str(host).startswith("RSZ-"):
    pass
print(b.get("repo", ""), b.get("dir", "mcp-gw"), b.get("prefix", "MCPGW"), host)
PY
)"
REPO="${REPO:-${BACKUP_REPO:-zeek-zhao/backup}}"
BDIR="${BDIR:-${BACKUP_DIR:-mcp-gw}}"
BPREFIX="${BPREFIX:-${BACKUP_PREFIX:-MCPGW}}"
STAMP=$(date +%Y%m%d-%H%M)
NAME="${BPREFIX}-${HOST}-${STAMP}.yaml"
[ -n "$(bk_token)" ] || { echo "[FATAL] 缺少备份仓 token（GH_TOKEN/GITHUB_TOKEN/BK_TOKEN_FILE）" >&2; exit 1; }

# 分支显式 main（空串会 404 致 JSONDecodeError）
bk_push_file "$REPO" "main" "${BDIR}/${NAME}" "$YAML" "backup: mcp-gw v3 配置快照 ${NAME}"
echo "[backup] 已推送 ${REPO}/${BDIR}/${NAME}"
