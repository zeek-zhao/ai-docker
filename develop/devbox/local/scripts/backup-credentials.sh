#!/usr/bin/env bash
# DL-009 P2：凭证/配置一键备份（yaml-only，无 ENV 手工流程）
# 用法：backup-credentials.sh [--push]
#   1. 从运行中的 devbox 容器收集全部账号口令与动态链接；
#   2. 生成 develop/devbox/local/backup/values.local.yaml（600，本地留存）；
#   3. --push 时同步到 backup 私有仓 devbox-local/ 并推送（复用 .secrets/gh_token）。
# 部署新环境：把 yaml 中 portal/devbox/tailscale/magpie 等段填入 config/values.yaml，
# 链接/DSH token 为动态项由启动时自动生成，无需手改。
set -euo pipefail
cd "$(dirname "$0")/../../../.."   # → ai-docker 仓库根
ROOT="$(pwd -P)"
LOCAL_DIR="$ROOT/develop/devbox/local"
OUT_DIR="$LOCAL_DIR/backup"; mkdir -p "$OUT_DIR"
OUT="$OUT_DIR/values.local.yaml"
SECRETS="${SECRETS_DIR:-$(dirname "$ROOT")/.secrets}/gh_token"
PUSH=0; [ "${1:-}" = "--push" ] && PUSH=1

CT="$(docker ps --format '{{.Names}}' | grep -m1 '^devbox$' || true)"
[ -n "$CT" ] || { echo "错误：未找到运行中的 devbox 容器" >&2; exit 1; }

# 容器内收集：每行 "KEY <base64>"，避免口令中的特殊字符破坏 shell 解析
read -r -d '' REMOTE <<'EOS' || true
b64(){ printf '%s' "$1" | base64 -w0 2>/dev/null; echo; }
gw_pid=$(pgrep -f auth-gate | head -1)
gw_pw=$(tr "\0" "\n" < /proc/$gw_pid/environ 2>/dev/null | grep "^AUTH_PASSWORD=" | cut -d= -f2-)
cookie=$(tr "\0" "\n" < /proc/$gw_pid/environ 2>/dev/null | grep "^COOKIE_SECRET=" | cut -d= -f2-)
echo "PORTAL_PW $(b64 "$gw_pw")"; echo "PORTAL_COOKIE $(b64 "$cookie")"
echo "GH_TOKEN $(b64 "$(grep "^GH_TOKEN=" /home/dev/.config/devbox/tokens.env 2>/dev/null | cut -d= -f2-)")"
echo "DEV_PW $(b64 "$(cat /var/lib/devbox/dev-password 2>/dev/null)")"
echo "ROOT_PW $(b64 "$(cat /var/lib/devbox/root-password 2>/dev/null)")"
echo "SYS_PW $(b64 "$(cat /var/lib/devbox/sys-view-password 2>/dev/null)")"
echo "MAGPIE_WEB $(b64 "$(cat /var/lib/devbox/magpie-web-key 2>/dev/null)")"
echo "MAGPIE_GW $(b64 "$(cat /var/lib/devbox/magpie-gateway-key 2>/dev/null)")"
echo "TS_HOST $(b64 "$(cat /var/lib/devbox/tailscale-hostname 2>/dev/null)")"
echo "TS_API $(b64 "$(cat /home/dev/.config/devbox/tailscale-api-key 2>/dev/null)")"
echo "TS_AUTH $(b64 "$(cat /home/dev/.config/devbox/tailscale-authkey 2>/dev/null)")"
echo "TS_DOMAIN $(b64 "$(grep -v '^100\.' /var/lib/devbox/ts-hosts.cache 2>/dev/null | head -1)")"
echo "TS_IP $(b64 "$(grep -E '^100\.' /var/lib/devbox/ts-hosts.cache 2>/dev/null | head -1)")"
echo "DSH_URL $(b64 "$(sed -n 's/^dsh web: //p' /tmp/dsh-web.log 2>/dev/null | tail -1)")"
EOS
declare -A V=()
while read -r k b; do [ -n "${k:-}" ] && V[$k]="$(echo "$b" | base64 -d 2>/dev/null)"; done \
  < <(docker exec "$CT" bash -c "$REMOTE" | sed 's/\r$//')

umask 077
cat > "$OUT" <<YAML
# devbox 全量凭证/配置备份（DL-009）——仅存 backup 私有仓与本地 backup/（均不入 ai-docker 镜像/仓库）
# 生成：$(date -u +%FT%Z) · 容器：$CT · profile：${DEVBOX_PROFILE:-local}
# 动态项：runtime_links 由启动时生成；重建容器后重跑本脚本刷新即可。
portal:
  user: dev
  password: "${V[PORTAL_PW]:-}"
  session_secret: "${V[PORTAL_COOKIE]:-}"
devbox:
  user: dev
  password: "${V[DEV_PW]:-}"          # 网页密码 = SSH 密码（ssh -p 2222 dev@127.0.0.1，仅宿主回环）
  root_password: "${V[ROOT_PW]:-}"
  git: { name: zeek.zhao, email: "zeek.zhao@foxmail.com" }
  tokens: { GH_TOKEN: "${V[GH_TOKEN]:-}" }
tailscale:
  hostname: "${V[TS_HOST]:-}"
  api_key: "${V[TS_API]:-}"
  auth_key: "${V[TS_AUTH]:-}"
magpie:
  web_key: "${V[MAGPIE_WEB]:-}"
  gateway_key: "${V[MAGPIE_GW]:-}"
views:
  system_view_password: "${V[SYS_PW]:-}"
runtime_links:
  ts_domain: "https://${V[TS_DOMAIN]:-}"
  ts_ipv4: "http://${V[TS_IP]:-}:8080"
  dsh_login_url: "${V[DSH_URL]:-}"
YAML
chmod 600 "$OUT"
echo "[backup] 已生成 $OUT"

# v17 P3：deploy-state.yaml（部署态/凭据汇总）一并纳入备份
DEPLOY_STATE="$ROOT/solutions/devbox/deploy-state.yaml"
if [ -f "$DEPLOY_STATE" ]; then
  cp "$DEPLOY_STATE" "$OUT_DIR/deploy-state.yaml"; chmod 600 "$OUT_DIR/deploy-state.yaml"
  echo "[backup] 已纳入 deploy-state.yaml"
fi

if [ "$PUSH" = "1" ]; then
  BK="${BACKUP_REPO:-$(dirname "$ROOT")/backup}"
  [ -d "$BK/.git" ] || { echo "错误：备份仓不存在：$BK" >&2; exit 1; }
  mkdir -p "$BK/devbox-local"
  cp "$OUT" "$BK/devbox-local/values.local.yaml"
  [ -f "$OUT_DIR/deploy-state.yaml" ] && cp "$OUT_DIR/deploy-state.yaml" "$BK/devbox-local/deploy-state.yaml"
  cd "$BK"
  if [ -f "$SECRETS" ]; then
    git remote set-url origin "https://x-access-token:$(cat "$SECRETS")@github.com/zeek-zhao/backup.git"
  fi
  git add devbox-local/values.local.yaml devbox-local/deploy-state.yaml 2>/dev/null || git add devbox-local/values.local.yaml
  git -c user.name=zeek.zhao -c user.email=zeek.zhao@foxmail.com \
    commit -m "backup: 凭证自动备份 $(date +%F-%H%M)" >/dev/null || echo "[backup] 无变化"
  git push 2>&1 | tail -1
  echo "[backup] 已推送 backup 私有仓 devbox-local/{values.local,deploy-state}.yaml"
fi
