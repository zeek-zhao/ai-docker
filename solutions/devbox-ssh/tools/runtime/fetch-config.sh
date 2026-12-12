#!/usr/bin/env bash
# fetch-config.sh —— 从备份仓拉取 devbox-ssh 配置（v20-AC）
# 流程：列出远端快照 → 选最新（或 --file 指定）→ 下载到临时 → **强制校验** → 校验通过才落 deploy-state/
# 用法：fetch-config.sh [--file <远端文件名>] [--repo <owner/repo>] [--force]
# 口径（v20-AC 批示）：备份文件**校验通过才允许使用**。
set -euo pipefail
cd "$(dirname "$0")/../.."
CFG_DIR=deploy-state
REPO="zeek-zhao/backup"
REMOTE_NAME=""
FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) FILE="$2"; shift 2;;
    --repo) REPO="$2"; shift 2;;
    *) echo "未知参数 $1"; exit 1;;
  esac
done
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
TOKEN_FILE="${HOME}/.config/magpie-gw/backup.token"
if [ -z "$TOKEN" ] && [ -f "$TOKEN_FILE" ]; then TOKEN="$(cat "$TOKEN_FILE")"; fi
[ -n "$TOKEN" ] || { echo "[FATAL] 备份仓 token 缺失（GH_TOKEN 或 $TOKEN_FILE）" >&2; exit 1; }
AUTH="Authorization: Bearer $TOKEN"

if [ -z "$FILE" ]; then
  LIST=$(curl -fsSL -H "$AUTH" "https://api.github.com/repos/${REPO}/contents/${CFG_DIR#*/}" 2>/dev/null \
       || curl -fsSL -H "$AUTH" "https://api.github.com/repos/${REPO}/contents/devbox-ssh") || { echo "[FATAL] 列目录失败"; exit 1; }
  FILE=$(echo "$LIST" | python3 -c "import json,sys; names=[e['name'] for e in json.load(sys.stdin) if e['name'].endswith('.yaml')]; print(names[-1] if names else '')")
  [ -n "$FILE" ] || { echo "[FATAL] 备份仓无 yaml 快照"; exit 1; }
fi
TMP=$(mktemp /tmp/devbox-cfg.XXXXXX.yaml); trap 'rm -f "$TMP"' EXIT
echo "[fetch] 拉取 ${REPO} → devbox-ssh/${FILE}"
BRANCH=$(curl -fsSL -H "$AUTH" "https://api.github.com/repos/${REPO}" | python3 -c "import json,sys;print(json.load(sys.stdin).get('default_branch','main'))")
curl -fsSL -H "$AUTH" "https://raw.githubusercontent.com/${REPO}/${BRANCH}/devbox-ssh/${FILE}" -o "$TMP" \
  || { echo "[FATAL] 下载失败"; exit 1; }
[ -s "$TMP" ] || { echo "[FATAL] 下载内容为空"; exit 1; }

echo "[validate] 强制校验（不通过即拒用）"
bash "$(dirname "$0")/validate-config.sh" "$TMP"

mkdir -p "$CFG_DIR"
TARGET="$CFG_DIR/devbox-ssh-config.yaml"
if [ -f "$TARGET" ] && [ "${FORCE:-0}" != "1" ]; then
  cp "$TARGET" "$CFG_DIR/devbox-ssh-config.yaml.local-bak"
  echo "[fetch] 本地已有配置 → 备份为 devbox-ssh-config.yaml.local-bak"
fi
mv "$TMP" "$TARGET"
chmod 600 "$TARGET"
trap - EXIT
echo "[fetch] 已落位 $TARGET（源：${REPO}/devbox-ssh/${FILE}）"
echo "[fetch] 后续：./deploy-up.sh up -d  # 使用拉取配置启动"
