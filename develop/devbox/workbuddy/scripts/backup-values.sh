#!/usr/bin/env bash
# =============================================================================
# backup-values.sh —— 按分享码把 values.yaml 备份到私有仓 zeek-zhao/backup
# 分支：deploy/workbuddy · 方案 E（分享码命名 + index）
#
# 目的：values.yaml 是唯一事实源且不入库，必须有异地备份；多实例按分享码区分，互不覆盖。
# 目标：https://github.com/zeek-zhao/backup  →  devbox-workbuddy/<SHARECODE>.yaml
#   同时维护 devbox-workbuddy/index.yaml（sharecode/host/deployed_at/image_digest/profile）
#   兼容保留 devbox-workbuddy/values.yaml（单实例旧读法，便于回滚）。
#
# 用法：
#   ./scripts/backup-values.sh            # 有变化才提交推送
#   ./scripts/backup-values.sh --check    # 只比对，不写不推
#
# 认证：优先环境变量 GH_TOKEN / GITHUB_TOKEN；否则读 portal/credentials.json 的 devbox token。
# 分享码来源（优先级）：SHARECODE 环境变量 > values.yaml 的 gateway.sharecode > portal 持久化文件。
# 风险：文件名即分享码（等于凭据），备份仓必须私有；见 docs/认证与凭证管理方案.md §2。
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

# ---- 分享码（文件名即凭据，取不到则拒绝，避免落到占位名）----
SHARECODE="${SHARECODE:-}"
if [ -z "$SHARECODE" ]; then
  SHARECODE="$(python3 - "$VALUES" <<'PY'
import sys,yaml
try:
    d=yaml.safe_load(open(sys.argv[1])) or {}
    print((d.get('gateway') or {}).get('sharecode') or '')
except Exception:
    print('')
PY
)"
fi
if [ -z "$SHARECODE" ] && [ -s /var/lib/devbox/sharecode ]; then
  SHARECODE="$(tr -d '[:space:]' < /var/lib/devbox/sharecode)"
fi
[ -n "$SHARECODE" ] || { echo "未找到 SHARECODE（env / values.yaml / /var/lib/devbox/sharecode）" >&2; exit 1; }
# 文件名安全：仅允许字母数字与下划线横线
case "$SHARECODE" in *[!A-Za-z0-9_-]*) echo "SHARECODE 含非法文件名字符，拒绝" >&2; exit 1;; esac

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
DST="$WORK/repo/$BACKUP_DIR_NAME"
mkdir -p "$DST"
SC_FILE="$DST/${SHARECODE}.yaml"
IDX_FILE="$DST/index.yaml"
install -m 600 "$VALUES" "$SC_FILE"
# 兼容旧读法
install -m 600 "$VALUES" "$DST/values.yaml"

# ---- 维护 index.yaml（按 sharecode upsert 一条）----
HOST_VAL="${PUBLIC_HOST:-${PUBLIC_URL:-}}"
DIGEST_VAL="${IMAGE_DIGEST:-}"
[ -n "$DIGEST_VAL" ] || DIGEST_VAL="$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' workbuddy-devbox 2>/dev/null || true)"
PROFILE_VAL="${DEVBOX_PROFILE:-workbuddy}"
DEPLOYED_AT="$(date '+%Y-%m-%dT%H:%M:%S%:z')"
# v10 C4（§7.4）：index.yaml 增加 ts_hostname 列（对账「哪台机器对应哪个 tailnet 设备」）
TS_HOSTNAME_VAL="$(python3 - "$VALUES" <<'PY'
import sys
try:
    import yaml
    d = yaml.safe_load(open(sys.argv[1])) or {}
    print((d.get('devbox', {}) or {}).get('tailscale', {}) or {}.get('hostname', '') or '')
except Exception:
    print('')
PY
)"
python3 - "$IDX_FILE" "$SHARECODE" "$HOST_VAL" "$DEPLOYED_AT" "$DIGEST_VAL" "$PROFILE_VAL" "$TS_HOSTNAME_VAL" <<'PY'
import sys, yaml, os
idx, sc, host, ts, digest, profile, ts_hostname = sys.argv[1:8]
rows = []
if os.path.exists(idx):
    try:
        rows = yaml.safe_load(open(idx)) or []
    except Exception:
        rows = []
rows = [r for r in rows if isinstance(r, dict) and r.get('sharecode') != sc]
rows.append({'sharecode': sc, 'host': host, 'deployed_at': ts,
             'image_digest': digest, 'profile': profile, 'ts_hostname': ts_hostname})
with open(idx, 'w') as f:
    yaml.safe_dump(rows, f, allow_unicode=True, sort_keys=False, default_flow_style=False)
PY

if git -C "$WORK/repo" diff --quiet -- "$BACKUP_DIR_NAME"; then
  echo "[backup] 内容无变化，跳过提交（sharecode=$SHARECODE）"
  exit 0
fi

if [ "$CHECK_ONLY" = "1" ]; then
  echo "[backup] 检测到变化（--check 模式，不推送）："
  git -C "$WORK/repo" diff --stat -- "$BACKUP_DIR_NAME"
  exit 0
fi

git -C "$WORK/repo" add "$BACKUP_DIR_NAME"
git -C "$WORK/repo" -c user.name="${GIT_NAME:-zeek.zhao}" -c user.email="${GIT_EMAIL:-zeek.zhao@foxmail.com}" \
  commit -q -m "chore(devbox-workbuddy): 备份 values ($SHARECODE, $(date '+%F %T'))"
git -C "$WORK/repo" push -q origin HEAD:main
echo "[backup] 已推送 → $BACKUP_REPO/$BACKUP_DIR_NAME/${SHARECODE}.yaml（并更新 index.yaml）"
