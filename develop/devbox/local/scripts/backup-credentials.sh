#!/usr/bin/env bash
# v6.4：凭证/配置一键备份（单文件制，yaml-only，无 ENV 手工流程）
# 用法：backup-credentials.sh [--push]
#   1. 从运行中的 devbox 容器收集全部账号口令、令牌与服务一览（SERVICES.md）；
#   2. 生成 develop/devbox/local/backup/<host>.yaml（600，本地留存；host=deploy-state meta.host）；
#      一台机器的全部信息（服务链接/账密/令牌/部署态）集中在这一个文件，五节结构：
#      meta / services / credentials / tokens / deploy_state
#   3. --push 时同步到 backup 私有仓 devbox-local/ 并推送（复用 .secrets/gh_token），
#      同时移除仓内旧的双文件制产物（values.local.yaml / deploy-state.yaml）。
# 部署新环境：把 <host>.yaml 的 credentials/tokens/deploy_state 段内容回填
# deploy-state.yaml 与 config/values.yaml 即可；链接/DSH token 为动态项由启动时自动生成。
set -euo pipefail
cd "$(dirname "$0")/../../../.."   # → ai-docker 仓库根
ROOT="$(pwd -P)"
LOCAL_DIR="$ROOT/develop/devbox/local"
OUT_DIR="$LOCAL_DIR/backup"; mkdir -p "$OUT_DIR"
SECRETS="${SECRETS_DIR:-$(dirname "$ROOT")/.secrets}/gh_token"
PUSH=0; [ "${1:-}" = "--push" ] && PUSH=1

CT="$(docker ps --format '{{.Names}}' | grep -m1 '^devbox$' || true)"
[ -n "$CT" ] || { echo "错误：未找到运行中的 devbox 容器" >&2; exit 1; }

DEPLOY_STATE="$ROOT/solutions/devbox-ssh/deploy-state.yaml"
# 主机短名：优先 deploy-state.yaml meta.host，回落宿主 hostname -s
HOST_NAME="$(awk '/^  host:/{print $2; exit}' "$DEPLOY_STATE" 2>/dev/null | tr -d '"')"
[ -n "${HOST_NAME:-}" ] || HOST_NAME="$(hostname -s)"
OUT="$OUT_DIR/$HOST_NAME.yaml"

# 容器内收集：每行 "KEY <base64>"，避免口令中的特殊字符破坏 shell 解析。
# v18+ 口令/密钥统一走容器环境变量（/var/lib/devbox 旧口令文件已废弃），从 PID1 environ 读取。
read -r -d '' REMOTE <<'EOS' || true
b64(){ printf '%s' "$1" | base64 -w0 2>/dev/null; echo; }
envof(){ tr "\0" "\n" < /proc/1/environ 2>/dev/null | grep "^$1=" | cut -d= -f2-; }
gw_pid=$(pgrep -f auth-gate | head -1)
gw_pw=$(tr "\0" "\n" < /proc/$gw_pid/environ 2>/dev/null | grep "^AUTH_PASSWORD=" | cut -d= -f2-)
cookie=$(tr "\0" "\n" < /proc/$gw_pid/environ 2>/dev/null | grep "^COOKIE_SECRET=" | cut -d= -f2-)
echo "PORTAL_PW $(b64 "$gw_pw")"; echo "PORTAL_COOKIE $(b64 "$cookie")"
echo "DEV_PW $(b64 "$(envof DEV_PASSWORD)")"
echo "ROOT_PW $(b64 "$(envof ROOT_PASSWORD)")"
echo "SYS_PW $(b64 "$(envof SYSTEM_VIEW_PASSWORD)")"
echo "MAGPIE_WEB $(b64 "$(envof MAGPIE_WEB_KEY)")"
echo "MAGPIE_GW $(b64 "$(envof MAGPIE_GATEWAY_KEY)")"
echo "GH_TOKEN $(b64 "$(envof GH_TOKEN)")"
echo "TS_API $(b64 "$(envof TAILSCALE_API_KEY)")"
echo "TS_AUTH $(b64 "$(envof TAILSCALE_AUTHKEY)")"
echo "TS_HOST $(b64 "$(grep -v '^100\.' /var/lib/devbox/ts-hosts.cache 2>/dev/null | head -1)")"
echo "TS_IP $(b64 "$(grep -E '^100\.' /var/lib/devbox/ts-hosts.cache 2>/dev/null | head -1)")"
echo "DSH_URL $(b64 "$(cat /run/devbox/dsh/url.txt 2>/dev/null | tr -d "\n")")"
echo "SERVICES_MD $(b64 "$(cat /run/devbox/SERVICES.md 2>/dev/null)")"
EOS
declare -A V=()
while read -r k b; do [ -n "${k:-}" ] && V[$k]="$(echo "$b" | base64 -d 2>/dev/null)"; done \
  < <(docker exec "$CT" bash -c "$REMOTE" | sed 's/\r$//')

# YAML 块标量缩进工具：把多行文本整体缩进 4 格；awk 逐行输出保证行尾有 \n
#   （修复：SERVICES.md 末行无换行时 sed 方案会把下一个键粘到末行，v6.4 实测踩坑）
indent4(){ awk '{printf "    %s\n", $0}'; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=backup-lib.sh
source "$SCRIPT_DIR/backup-lib.sh"   # v6.5：通用函数库（缩进/路由解析/推送）

umask 077
# v6.5：站点清单（tsipv 为主，tsipv4 作补充）——解析 Caddyfile 全部 handle 路由×上游端口，
#   对 ts 域名（https，MagicDNS）与 ts ipv4（http://IP:8080）各生成完整 URL 列表
CADDYFILE="$ROOT/solutions/devbox-ssh/config/vpn/Caddyfile"
TS_DOMAIN="${V[TS_HOST]:-}"; TS_IPV4="${V[TS_IP]:-}"
ROUTES="$(backup_collect_routes "$CADDYFILE")"
SITES_IPV=""; SITES_IPV4=""; SITES_MAP=""
while read -r path port; do
  [ -n "$path" ] || continue
  name="${path#/}"; [ -n "$name" ] || name="root"
  SITES_MAP+="    \"${path}\": { upstream: \"127.0.0.1:${port}\" }"$'\n'
  if [ -n "$TS_DOMAIN" ]; then SITES_IPV+="      - \"https://${TS_DOMAIN}${path}\"   # → ${port}"$'\n'; fi
  if [ -n "$TS_IPV4" ];   then SITES_IPV4+="      - \"http://${TS_IPV4}:8080${path}\"   # → ${port}"$'\n'; fi
done <<< "$ROUTES"
{
  cat <<YAML
# =============================================================================
# devbox 单文件全量备份（v6.4）—— $HOST_NAME 全部信息归档
# 仅存 backup 私有仓 devbox-local/ 与本地 backup/（均不入 ai-docker 镜像/仓库）
# 五节结构：meta / services / credentials / tokens / deploy_state
# 动态项（runtime_links、services）由启动时生成；重建容器后重跑本脚本刷新即可。
# =============================================================================
YAML
  echo "meta:"
  echo "  host: \"$HOST_NAME\""
  echo "  generated: \"$(date -u +%FT%Z)\""
  echo "  container: \"$CT\""
  echo "  profile: \"${DEVBOX_PROFILE:-local}\""
  echo "services:"
  echo "  services_md: |"
  printf '%s' "${V[SERVICES_MD]:-}" | indent4
  echo "credentials:"
  echo "  portal: { user: dev, password: \"${V[PORTAL_PW]:-}\", session_secret: \"${V[PORTAL_COOKIE]:-}\" }"
  echo "  devbox: { user: dev, password: \"${V[DEV_PW]:-}\", root_password: \"${V[ROOT_PW]:-}\" }"
  echo "  views: { system_view_password: \"${V[SYS_PW]:-}\" }"
  echo "  magpie: { web_key: \"${V[MAGPIE_WEB]:-}\", gateway_key: \"${V[MAGPIE_GW]:-}\" }"
  echo "  git: { name: zeek.zhao, email: \"zeek.zhao@foxmail.com\" }"
  echo "tokens:"
  echo "  gh_token: \"${V[GH_TOKEN]:-}\""
  echo "  tailscale: { hostname: \"${V[TS_HOST]:-}\", api_key: \"${V[TS_API]:-}\", auth_key: \"${V[TS_AUTH]:-}\" }"
  echo "runtime_links:"
  echo "  ts_domain: \"https://${V[TS_HOST]:-}\""
  echo "  ts_ipv4: \"http://${V[TS_IP]:-}:8080\""
  echo "  dsh_login_url: \"${V[DSH_URL]:-}\""
  # v6.5：tsipv/tsipv4 站点逐条备份（原缺失项）
  echo "sites:"
  echo "  tsipv:"
  printf '%s' "$SITES_IPV"
  echo "  tsipv4:"
  printf '%s' "$SITES_IPV4"
  echo "  upstreams:"
  printf '%s' "$SITES_MAP"
  if [ -f "$DEPLOY_STATE" ]; then
    echo "deploy_state: |"
    indent4 < "$DEPLOY_STATE"
  fi
} > "$OUT"
chmod 600 "$OUT"
echo "[backup] 已生成 $OUT（单文件制 v6.4，host=$HOST_NAME）"

if [ "$PUSH" = "1" ]; then
  BK="${BACKUP_REPO:-$(dirname "$ROOT")/backup}"
  # v6.4：清理旧双文件制产物（信息已并入单文件）
  git -C "$BK" rm -q --cached devbox-local/values.local.yaml devbox-local/deploy-state.yaml 2>/dev/null || true
  rm -f "$BK/devbox-local/values.local.yaml" "$BK/devbox-local/deploy-state.yaml"
  # v6.5：统一推送走 backup-lib.backup_push_file
  backup_push_file "$BK" "devbox-local" "$HOST_NAME.yaml" "$OUT" "$SECRETS" \
    "backup: $HOST_NAME 单文件全量备份（v6.5 六节+sites）$(date +%F-%H%M)" \
    && echo "[backup] 已推送 backup 私有仓 devbox-local/$HOST_NAME.yaml"
fi
