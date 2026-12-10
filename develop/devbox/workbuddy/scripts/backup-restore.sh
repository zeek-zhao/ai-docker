#!/usr/bin/env bash
# =============================================================================
# backup-restore.sh —— 按分享码从私有仓还原 values.yaml
# 分支：deploy/workbuddy · 方案 E（分享码命名备份配套还原）
#
# 用法：./scripts/backup-restore.sh <SHARECODE> [--check]
#   <SHARECODE>  要还原的实例分享码（对应 backup 仓 devbox-workbuddy/<SHARECODE>.yaml）
#   --check      只比对，不落盘
#
# 还原流程：拉 <SHARECODE>.yaml → 写回 solutions/devbox/config/values.yaml (600) →
#           重新渲染门户凭证 → 重启容器/服务。后两步由本脚本提示，不自动执行（避免误重启）。
# 认证：优先 GH_TOKEN / GITHUB_TOKEN；否则读 portal/credentials.json 的 devbox token。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../../.. && pwd)"
VALUES="${WB_VALUES:-$REPO_ROOT/solutions/devbox/config/values.yaml}"
BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"
BACKUP_DIR_NAME="devbox-workbuddy"
WORK="$(mktemp -d)"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

SC="${1:-}"
CHECK_ONLY=0
[ "${2:-}" = "--check" ] && CHECK_ONLY=1
[ -n "$SC" ] || { echo "用法：$0 <SHARECODE> [--check]" >&2; exit 2; }
case "$SC" in *[!A-Za-z0-9_-]*) echo "SHARECODE 含非法字符，拒绝" >&2; exit 2;; esac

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

echo "[restore] clone $BACKUP_REPO"
git clone -q "https://x-access-token:${TOKEN}@github.com/${BACKUP_REPO}.git" "$WORK/repo"
SRC="$WORK/repo/$BACKUP_DIR_NAME/${SC}.yaml"
[ -f "$SRC" ] || { echo "备份不存在：$BACKUP_DIR_NAME/${SC}.yaml（检查分享码或 index.yaml）" >&2; exit 1; }

if [ "$CHECK_ONLY" = "1" ]; then
  echo "[restore] --check：备份文件存在，内容摘要："
  sha256sum "$SRC"
  echo "（未写回 $VALUES）"
  exit 0
fi

# 原子写回：同目录临时文件 + mv，保证 600
TMP="$(mktemp "$REPO_ROOT/solutions/devbox/config/.values.restore.XXXXXX")"
install -m 600 "$SRC" "$TMP"
mv -f "$TMP" "$VALUES"
echo "[restore] 已还原 → $VALUES (0600, sharecode=$SC)"
echo "[restore] 下一步（手动）："
echo "  1) ./scripts/render-portal-credentials.sh   # 重新渲染门户凭证"
echo "  2) 重启 devbox 容器 / portal 使凭证生效"
echo "  3) 客户端按新分享码重新导入订阅（若分享码变化）"
