#!/usr/bin/env bash
# =============================================================================
# backup-values.sh —— 把 values.yaml 同步到私有备份仓库 zeek-zhao/backup
# 分支：deploy/workbuddy
#
# 目的：values.yaml 是唯一事实源且不入库，必须有异地备份。
# 目标：https://github.com/zeek-zhao/backup  →  devbox-workbuddy/values.yaml
#
# 用法：
#   ./scripts/backup-values.sh            # 有变化才提交推送
#   ./scripts/backup-values.sh --check    # 只比对，不写不推
#
# 认证：优先环境变量 GH_TOKEN / GITHUB_TOKEN；否则读 portal/credentials.json 的 devbox token。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../../.. && pwd)"
VALUES="${WB_VALUES:-$REPO_ROOT/solutions/devbox/config/values.yaml}"
BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"
BACKUP_DIR_NAME="devbox-workbuddy"
WORK="$(mktemp -d)"
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

[ -f "$VALUES" ] || { echo "缺少 $VALUES" >&2; exit 1; }

# ---- token ----
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [ -z "$TOKEN" ] && [ -f portal/credentials.json ]; then
  TOKEN="$(python3 - <<'PY'
import json
c=json.load(open('portal/credentials.json'))
t=c['devbox']['tokens']
print(t.get('_GH_TOKEN_prefix','ghp_')+t['GH_TOKEN'])
PY
)"
fi
[ -n "$TOKEN" ] || { echo "未找到 GitHub token（GH_TOKEN 或 portal/credentials.json）" >&2; exit 1; }

echo "[backup] clone $BACKUP_REPO"
git clone -q "https://x-access-token:${TOKEN}@github.com/${BACKUP_REPO}.git" "$WORK/repo"
mkdir -p "$WORK/repo/$BACKUP_DIR_NAME"
install -m 600 "$VALUES" "$WORK/repo/$BACKUP_DIR_NAME/values.yaml"

if git -C "$WORK/repo" diff --quiet -- "$BACKUP_DIR_NAME/values.yaml"; then
  echo "[backup] 内容无变化，跳过提交"
  exit 0
fi

if [ "$CHECK_ONLY" = "1" ]; then
  echo "[backup] 检测到变化（--check 模式，不推送）："
  git -C "$WORK/repo" diff --stat -- "$BACKUP_DIR_NAME/values.yaml"
  exit 0
fi

git -C "$WORK/repo" add "$BACKUP_DIR_NAME/values.yaml"
git -C "$WORK/repo" -c user.name="${GIT_NAME:-zeek.zhao}" -c user.email="${GIT_EMAIL:-zeek.zhao@foxmail.com}" \
  commit -q -m "chore(devbox-workbuddy): 同步 values.yaml ($(date '+%F %T'))"
git -C "$WORK/repo" push -q origin HEAD:main
echo "[backup] 已推送 → $BACKUP_REPO/$BACKUP_DIR_NAME/values.yaml"
