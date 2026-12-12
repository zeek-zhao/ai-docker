#!/usr/bin/env bash
# =============================================================================
# backup-config.sh —— mcp-suite 三层配置快照推送备份仓（v1.0 · 2026-12-12）
# 用法: backup-config.sh [yaml 路径]
#   yaml 缺省探测顺序：.mcp-suite.local LOCAL_CONFIG > deploy/config-from-backup.yaml
# 命名：mcp/RSZ-<主机短名>-<YYYYMMDD-HHMM>.yaml（主机短名取 YAML meta.host 实际值）
# 前置：先跑 validate-config.sh，校验通过才允许推送
# Token：GH_TOKEN > .mcp-suite.local GH_TOKEN_FILE；仓库 = .mcp-suite.local BACKUP_REPO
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
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [ -z "$TOKEN" ] && [ -n "${GH_TOKEN_FILE:-}" ] && [ -f "$GH_TOKEN_FILE" ]; then TOKEN=$(cat "$GH_TOKEN_FILE"); fi
[ -n "$TOKEN" ] || { echo "[FATAL] 缺少备份仓 token（GH_TOKEN / GH_TOKEN_FILE）" >&2; exit 1; }
REPO="${BACKUP_REPO:-zeek-zhao/backup}"
DIR_IN_REPO="mcp"

RESP=$(mktemp); trap 'rm -f "$RESP"' EXIT
SHA=$(curl -s -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/${REPO}/contents/${DIR_IN_REPO}/${NAME}" \
  | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("sha",""))
except Exception: print("")')
PAYLOAD=$(NAME="$NAME" SHA="$SHA" python3 -c '
import base64, json, os, sys
c = open(sys.argv[1], "rb").read()
name = os.environ["NAME"]
doc = {"message": "backup: mcp-suite 三层配置快照 " + name,
       "content": base64.b64encode(c).decode()}
sha = os.environ.get("SHA", "")
if sha:
    doc["sha"] = sha   # 更新已存在文件必须带 sha
print(json.dumps(doc))
' "$YAML")
CODE=$(curl -s -o "$RESP" -w '%{http_code}' -X PUT \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/${REPO}/contents/${DIR_IN_REPO}/${NAME}" -d "$PAYLOAD")
case "$CODE" in
  200|201) echo "[backup] 已推送 ${REPO}/${DIR_IN_REPO}/${NAME}";;
  *) echo "[FATAL] 推送失败（HTTP $CODE）：$(head -c 300 "$RESP")" >&2; exit 1;;
esac
