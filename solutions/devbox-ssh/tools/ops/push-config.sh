#!/usr/bin/env bash
# push-config.sh —— 将唯一配置源推送备份仓（v20-AC）
# 流程：本地强制校验 → 推送 backup 仓 devbox-ssh/<host>-<YYYYMMDD-HHmm>.yaml → 输出结果
# 用法：tools/ops/push-config.sh（配置路径默认 deploy-state/devbox-ssh-config.yaml）
# 口径（v20-AC 批示）：服务运行稳定后推送；**推送前本地自校验**。
set -euo pipefail
cd "$(dirname "$0")/../.."
CFG="deploy-state/devbox-ssh-config.yaml"
REPO="zeek-zhao/backup"
REMOTE_DIR="devbox-ssh"
while [ $# -gt 0 ]; do
  case "$1" in
    --config) CFG="$2"; shift 2;;
    --repo) REPO="$2"; shift 2;;
    *) echo "未知参数 $1"; exit 1;;
  esac
done
[ -f "$CFG" ] || { echo "[FATAL] 配置不存在: $CFG"; exit 1; }

echo "[validate] 推送前本地强制校验"
bash tools/runtime/validate-config.sh "$CFG"

TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
TOKEN_FILE="${HOME}/.config/magpie-gw/backup.token"
if [ -z "$TOKEN" ] && [ -f "$TOKEN_FILE" ]; then TOKEN="$(cat "$TOKEN_FILE")"; fi
[ -n "$TOKEN" ] || { echo "[FATAL] 备份仓 token 缺失（GH_TOKEN 或 $TOKEN_FILE）" >&2; exit 1; }

HOST=$(awk '/^  host:/{print $2; exit}' "$CFG" | tr -d '"' | sed 's/#.*//')
STAMP=$(date '+%Y%m%d-%H%M')
NAME="${HOST:-devbox}-${STAMP}.yaml"
API="https://api.github.com/repos/${REPO}/contents/${REMOTE_DIR}/${NAME}"
BRANCH=$(curl -fsSL -H "Authorization: Bearer $TOKEN" "https://api.github.com/repos/${REPO}" | python3 -c "import json,sys;print(json.load(sys.stdin).get('default_branch','main'))")
B64=$(base64 -w0 "$CFG")
SHA=$(curl -fsSL -H "Authorization: Bearer $TOKEN" "$API" 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin).get('sha',''))" 2>/dev/null || echo "")
if [ -n "$SHA" ]; then
  echo "[push] 远端同名文件存在（$NAME）→ 改用带时间戳新名"
  STAMP=$(date '+%Y%m%d-%H%M%S'); NAME="${HOST:-devbox}-${STAMP}.yaml"
  API="https://api.github.com/repos/${REPO}/contents/${REMOTE_DIR}/${NAME}"
fi
PAYLOAD=$(python3 -c "import json,base64,sys; print(json.dumps({'message':'backup(devbox-ssh): %s（v20-AC 集中配置+备份）' % sys.argv[1], 'branch': sys.argv[2], 'content': base64.b64encode(open(sys.argv[3],'rb').read()).decode()}))" "$NAME" "$BRANCH" "$CFG")
RESP=$(curl -sS -X PUT -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" -d "$PAYLOAD" "$API")
if echo "$RESP" | grep -q '"sha"'; then
  echo "[push] 已推送：${REPO} → ${REMOTE_DIR}/${NAME}（branch ${BRANCH}）"
  cp "$CFG" "deploy-state/config-backup-latest.yaml"
else
  echo "[FATAL] 推送失败：$RESP" >&2
  exit 1
fi
