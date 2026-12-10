#!/usr/bin/env bash
# =============================================================================
# backup-deploy-values.sh —— 部署态 values 通用备份（v6.5 从 workbuddy 泛化）
# 用法：backup-deploy-values.sh [--check] [--env <env-name>] [--values <values.yaml>]
#   任意部署环境的 values.yaml 按分享码备份到私有仓 zeek-zhao/backup/<env>/<sharecode>.yaml，
#   并维护 <env>/index.yaml（sharecode/host/deployed_at/image_digest/profile/ts_hostname）。
#   workbuddy/scripts/backup-values.sh 即本脚本的 env=devbox-workbuddy 薄封装。
# 依赖：backup-lib.sh（backup_git_push）；认证 GH_TOKEN / portal/credentials.json。
# =============================================================================
set -euo pipefail
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=backup-lib.sh
source "$SELF_DIR/backup-lib.sh"

CHECK_ONLY=0; ENV_NAME="devbox-workbuddy"; VALUES=""
while [ $# -gt 0 ]; do case "$1" in
  --check) CHECK_ONLY=1;;
  --env) ENV_NAME="$2"; shift;;
  --values) VALUES="$2"; shift;;
  *) echo "未知参数：$1" >&2; exit 1;;
esac; shift; done
[ -n "$VALUES" ] || VALUES="${WB_VALUES:-}"
BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"

# ---- 分享码（env > values.yaml gateway.sharecode > /var/lib/devbox/sharecode）----
SHARECODE="${SHARECODE:-}"
if [ -z "$SHARECODE" ] && [ -n "$VALUES" ]; then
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
[ -n "$SHARECODE" ] && { case "$SHARECODE" in *[!A-Za-z0-9_-]*) echo "SHARECODE 含非法字符" >&2; exit 1;; esac; } || true
[ -n "$SHARECODE" ] || { [ -s /var/lib/devbox/sharecode ] && SHARECODE="$(tr -d '[:space:]' </var/lib/devbox/sharecode)"; }
[ -n "$SHARECODE" ] || { echo "未找到 SHARECODE" >&2; exit 1; }
[ -f "$VALUES" ] || { echo "缺少 $VALUES" >&2; exit 1; }

# ---- token ----
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [ -z "$TOKEN" ]; then
  for C in portal/credentials.json "$(dirname "$SELF_DIR")/portal/credentials.json"; do
    [ -f "$C" ] && TOKEN="$(python3 -c "
import json;c=json.load(open('$C'));t=c['devbox']['tokens']
print(t.get('_GH_TOKEN_prefix','ghp_')+t['GH_TOKEN'])" 2>/dev/null)" && break
  done
fi
[ -n "$TOKEN" ] || { echo "未找到 GitHub token" >&2; exit 1; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
git clone -q "https://x-access-token:${TOKEN}@github.com/${BACKUP_REPO}.git" "$WORK/repo"
DST="$WORK/repo/$ENV_NAME"; mkdir -p "$DST"
install -m 600 "$VALUES" "$DST/${SHARECODE}.yaml"
[ "$ENV_NAME" = "devbox-workbuddy" ] && install -m 600 "$VALUES" "$DST/values.yaml"   # 兼容旧单实例读法

# ---- index upsert ----
HOST_VAL="${PUBLIC_HOST:-${PUBLIC_URL:-}}"
DIGEST_VAL="${IMAGE_DIGEST:-$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "${CONTAINER_NAME:-workbuddy-devbox}" 2>/dev/null || true)}"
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
python3 - "$DST/index.yaml" "$SHARECODE" "$HOST_VAL" "$(date '+%Y-%m-%dT%H:%M:%S%:z')" \
         "$DIGEST_VAL" "${DEVBOX_PROFILE:-$ENV_NAME}" "$TS_HOSTNAME_VAL" <<'PY'
import sys, yaml, os
idx, sc, host, ts, digest, profile, ts_hostname = sys.argv[1:8]
rows = []
if os.path.exists(idx):
    try: rows = yaml.safe_load(open(idx)) or []
    except Exception: rows = []
rows = [r for r in rows if isinstance(r, dict) and r.get('sharecode') != sc]
rows.append({'sharecode': sc, 'host': host, 'deployed_at': ts,
             'image_digest': digest, 'profile': profile, 'ts_hostname': ts_hostname})
with open(idx, 'w') as f:
    yaml.safe_dump(rows, f, allow_unicode=True, sort_keys=False, default_flow_style=False)
PY

if git -C "$WORK/repo" diff --quiet -- "$ENV_NAME"; then
  echo "[backup] 内容无变化，跳过提交（env=$ENV_NAME sharecode=$SHARECODE）"; exit 0
fi
if [ "$CHECK_ONLY" = "1" ]; then
  echo "[backup] 检测到变化（--check 不推送）："; git -C "$WORK/repo" diff --stat -- "$ENV_NAME"; exit 0
fi
git -C "$WORK/repo" add "$ENV_NAME"
git -C "$WORK/repo" -c user.name=zeek.zhao -c user.email=zeek.zhao@foxmail.com \
  commit -q -m "chore($ENV_NAME): 备份 values ($SHARECODE, $(date '+%F %T'))"
git -C "$WORK/repo" push -q origin HEAD:main
echo "[backup] 已推送 → $BACKUP_REPO/$ENV_NAME/${SHARECODE}.yaml（并更新 index.yaml）"
