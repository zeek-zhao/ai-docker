#!/usr/bin/env bash
# =============================================================================
# install.sh —— magpie-gw 交互式一键部署（v6 · 2026-12-13 · v20-P2 配置一份化+P3 体验）
# 变更（v6）：
#   ① 配置一份化：不再生成 gw-state.yaml（STATE 退役）——唯一源 deploy/config.yaml（软链入口）。
#      物理两份：remote-config.yaml（备份仓拉取）/ local-config.yaml（全新生成，快照 v5 同 schema）。
#   ② 模式菜单：1) 使用备份数据（默认，token 可用） 2) 全新生成；MODE=backup|fresh 可预置；
#      stdin 关闭时自动选择（有 token→backup，无→fresh）。
#   ③ 全新生成填写项精简：web_key/keys 回车即自动生成；LAN IP 自动推断；TS 节点名默认 magpie-ts。
#   ④ token 落盘部署工作区（deploy/backup.env + gw-deploy.env），容器销毁不丢（.214 根因④）。
#   ⑤ 成功判定收紧：逐容器 healthy 才算完成；横幅从 config.yaml 渲染实际值（.214 根因②③）。
#   ⑥ TS 就绪后证书刷新：删除旧 cert 重生成（SAN 带真实 TS IP/FQDN）+ recreate caddy（根因⑦）。
# 运行环境：magpie-gw-deploy-kit 镜像内（挂载 docker.sock 与目标目录 /work）
# =============================================================================
set -euo pipefail
KIT=/kit; WORK=${WORK_DIR:-/work}
[ -d "$KIT" ] || KIT="$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd)"   # 宿主直跑：方案根
[ -d "$KIT" ] || KIT="$(dirname "$0")/.."
mkdir -p "$WORK"

ask(){ local p="$1" d="${2:-}" a=""; read -r -p "$p${d:+ [$d]}: " a || a="$d"; echo "${a:-$d}"; }
genkey(){ local pfx="$1"; echo "${pfx}-$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)"; }
genpw(){ openssl rand -hex 8 2>/dev/null || (cat /proc/sys/kernel/random/uuid | tr -d '-' | cut -c1-16); }

# ── 升级模式：已有配置 → 跳过全部交互，物料刷新+直接部署（不变语义，判定改一份化入口）──
if [ -e "$WORK/deploy/config.yaml" ] || [ -f "$WORK/deploy/local-config.yaml" ] || [ -f "$WORK/deploy/remote-config.yaml" ]; then
  echo "==== magpie-gw 升级模式：检测到既有配置，跳过交互 ===="
  cp "$KIT/deploy/deploy-up.sh" "$WORK/deploy/" 2>/dev/null || true
  cp -a "$KIT/tools/." "$WORK/tools/" 2>/dev/null || true
  mkdir -p "$WORK/common" && cp -a "$KIT/common/." "$WORK/common/" 2>/dev/null || true
  cp -a "$KIT/magpie/." "$WORK/magpie/" 2>/dev/null || true
  cp -a "$KIT/caddy/." "$WORK/caddy/" 2>/dev/null || true
  cp "$KIT/docker-compose.yml" "$WORK/docker-compose.yml" 2>/dev/null || true
  chmod +x "$WORK/deploy/"*.sh "$WORK/tools/"*.sh "$WORK/common/"*.sh 2>/dev/null || true
  chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true
  cd "$WORK"
  if [ -n "${DRYRUN:-}" ]; then echo "[DRYRUN] 升级模式：物料已刷新，跳过启动"; exit 0; fi
  MAGPIE_HOST_WORK="${HOST_WORK:-$WORK}" MAGPIE_UID="${MAGPIE_UID:-1000}" MAGPIE_GID="${MAGPIE_GID:-1000}" \
    ./deploy/deploy-up.sh up -d || { echo "[提示] 容器内启动失败，请在宿主运行: bash $WORK/deploy/deploy-up.sh up -d" >&2; exit 1; }
  echo "==== 升级完成（deploy/config.yaml 未改动）===="
  exit 0
fi

# ── 备份仓 token 解析（提前：菜单默认值依赖 token 有无）────────────────────────
BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"
BACKUP_DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-magpie-gw}"
TOKEN_FILE="${GH_TOKEN_FILE:-$HOME/.config/magpie-gw/backup.token}"
if [ -n "${GH_TOKEN:-}" ]; then BACKUP_TOKEN="$GH_TOKEN";
elif [ -n "${GITHUB_TOKEN:-}" ]; then BACKUP_TOKEN="$GITHUB_TOKEN";
elif [ -f "$TOKEN_FILE" ] && [ -s "$TOKEN_FILE" ]; then BACKUP_TOKEN="$(cat "$TOKEN_FILE")";
else BACKUP_TOKEN="${BACKUP_TOKEN:-}"; fi
HAVE_TOKEN=0; [ -n "$BACKUP_TOKEN" ] && HAVE_TOKEN=1

# ── ② 模式菜单 ──────────────────────────────────────────────────────────────
MODE="${MODE:-}"
if [ -z "$MODE" ]; then
  echo "==== magpie-gw 部署 · 选择配置来源 ===="
  [ "$HAVE_TOKEN" = 1 ] && echo "  1) 使用备份数据（拉取备份仓快照 → deploy/remote-config.yaml）  ← 推荐（换机/重装）"
  echo "  2) 全新生成（逐项填写 → deploy/local-config.yaml）"
  _def=2; [ "$HAVE_TOKEN" = 1 ] && _def=1
  if [ -t 0 ]; then
    MODE="$(ask "选择 [${_def}]" "$_def")"
  else
    MODE="$_def"; echo "  （stdin 非交互 → 自动选择 $MODE）"
  fi
fi
case "$MODE" in 1|backup) MODE=backup ;; 2|fresh) MODE=fresh ;; *) echo "[FATAL] MODE 只支持 backup|fresh（输入：$MODE）" >&2; exit 1 ;; esac

# ── 全程执行日志（v20-P3 用户批示：部署每个环节失败可见可回查）──────────────
mkdir -p "$WORK/deploy"
LOGF="$WORK/deploy/install-$(date '+%Y%m%d-%H%M%S').log"
exec > >(tee "$LOGF") 2>&1
echo "[log] 本次安装日志：$LOGF（部署结束后可整档回查）"

# 物料先落位（两路共用：fetch/生成都要 tools/deploy-up）
mkdir -p "$WORK/deploy" "$WORK/caddy" "$WORK/tools" "$WORK/common" "$WORK/magpie"
cp -a "$KIT/tools/." "$WORK/tools/" 2>/dev/null || true
mkdir -p "$WORK/common"   # common 拷贝前必须 mkdir（缺则静默失败，e2e 实证）
# v20-P3：common/ 在仓根（跨方案共享）；宿主直跑时 KIT=方案根 → 向上探一级
for _cdir in "$KIT/common" "$KIT/../../common" /kit/common; do
  [ -f "$_cdir/backup-lib.sh" ] && cp -a "$_cdir/." "$WORK/common/" && break
done
[ -f "$WORK/common/backup-lib.sh" ] || echo "[WARN] common/backup-lib.sh 未随物料落位（fetch/make-backup 将不可用）" >&2
cp -a "$KIT/deploy/." "$WORK/deploy/" 2>/dev/null || true
cp -a "$KIT/caddy/." "$WORK/caddy/" 2>/dev/null || true
cp -a "$KIT/magpie/." "$WORK/magpie/" 2>/dev/null || true
cp "$KIT/docker-compose.yml" "$WORK/docker-compose.yml"
chmod +x "$WORK/deploy/"*.sh "$WORK/tools/"*.sh "$WORK/tools/tailscale/"*.sh "$WORK/common/"*.sh 2>/dev/null || true

LAN_IP="${LAN_IP:-}"; TS_HOSTNAME="${TS_HOSTNAME:-magpie-ts}"; MAGPIE_VER="${MAGPIE_VER:-stable}"; PROXY="${PROXY:-}"
TS_API_KEY_IN="${TS_API_KEY:-}"
WEB_KEY="${WEB_KEY:-}"; GK_DEPLOY="${GK_DEPLOY:-}"; GK_USAGE="${GK_USAGE:-}"; GK_DEV="${GK_DEV:-}"
HELP_PW="${HELP_PW:-}"; HELP_USER="${HELP_USER:-help}"
TS_AUTHKEY="${TS_AUTHKEY:-}"

check_authkey(){ case "$1" in
  tskey-auth-*|"") : ;;
  tskey-api-*) echo "[FATAL] 你填的是 API key（tskey-api-…），节点登录需要 Auth key（tskey-auth-）；admin → Settings → Keys → Generate auth key（勾 Reusable）" >&2; exit 1 ;;
  *) echo "[警告] authkey 前缀不是 tskey-auth-，请确认来源" >&2 ;; esac; }

# LAN IP 自动推断（v20-P3② 公共化：路径 A/B 共用；docker-in-docker 下容器 IP ≠ 宿主 LAN IP）
detect_host_lan_ip() {
  local img ip
  for img in "${KIT_IMAGE:-ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest}" "alpine:3.19"; do
    ip="$(docker run --rm --network host --entrypoint "$img" -c 'ip -4 route get 1.1.1.1 2>/dev/null' 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}' | head -1)"
    [ -n "$ip" ] && { echo "$ip"; return 0; }
  done
  for img in "${KIT_IMAGE:-ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest}" "alpine:3.19"; do
    ip="$(docker run --rm --network host --entrypoint "$img" -c 'hostname -I' 2>/dev/null | tr ' ' '\n' | grep -vE '^(172\.(1[6-9]|2[0-9]|3[01])\.|127\.)' | grep -E '^[0-9]+\.' | head -1)"
    [ -n "$ip" ] && { echo "$ip"; return 0; }
  done
  echo "[WARN] LAN IP 三级推断失败（docker run --network host 均不可用）——横幅将以占位符提示，请手动编辑 deploy/config.yaml 的 meta.lan_ip" >&2
  echo ""
}

if [ "$MODE" = backup ]; then
  # ── 路径 A：使用备份数据 ────────────────────────────────────────────────
  echo "---- 路径 A：拉取备份仓快照 ----"
  # v20-P3④：仓与路径显式确认（回车=默认），避免静默写默认仓
  BACKUP_REPO="${BACKUP_REPO:-$(ask "备份仓 owner/repo（回车=默认）" "zeek-zhao/backup")}" || BACKUP_REPO="zeek-zhao/backup"
  BACKUP_DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-$(ask "仓内目录（回车=默认 magpie-gw）" "magpie-gw")}" || BACKUP_DIR_IN_REPO="magpie-gw"
  [ -n "$BACKUP_DIR_IN_REPO" ] || { echo "[FATAL] 仓内目录必填（防误推仓根）" >&2; exit 1; }
  echo "      拉取目标：${BACKUP_REPO}@main:${BACKUP_DIR_IN_REPO}/"
  RESTORE_ARGS=()
  [ -n "${RESTORE_FILE:-}" ] && RESTORE_ARGS=(--file "$RESTORE_FILE")
  if ! (cd "$WORK" && GH_TOKEN="${BACKUP_TOKEN:-}" BACKUP_REPO="$BACKUP_REPO" BACKUP_DIR_IN_REPO="$BACKUP_DIR_IN_REPO" bash tools/fetch-config.sh "${RESTORE_ARGS[@]}"); then
    echo "[FATAL] 快照拉取失败。常见原因：" >&2
    echo "  1) kit 容器内无法探测宿主短名 → 加 -e HOST_SHORT_NAME=<宿主短名>（如 RSZ-ED-SVR146）" >&2
    echo "  2) 指定本地快照 → 加 -e RESTORE_FILE=/data/<快照>.yaml（挂载进容器）" >&2
    echo "  3) token 缺失 → -e GH_TOKEN=<PAT>（或改 MODE=fresh 全新生成）" >&2
    exit 1
  fi
  CFG="$WORK/deploy/config.yaml"
  # 快照→本地变量（供横幅/回填；以 config.yaml 为准，不再生成第二份 STATE）
  _get(){ python3 - "$CFG" "$1" "$2" <<'PY'
import sys, re
txt = open(sys.argv[1], encoding='utf-8').read()
sec, key = sys.argv[2], sys.argv[3]
m = re.search(r'^' + sec + r':\n((?:[ \t]+.*\n?)+)', txt, re.M)
body = m.group(1) if m else ''
k = re.search(r'^[ \t]+' + re.escape(key) + r':[ \t]*["\']?([^"\'#\n]*)', body, re.M)
print((k.group(1) if k else '').strip())
PY
}
  WEB_KEY="${WEB_KEY:-$(_get credentials web_key)}"
  GK_USAGE="${GK_USAGE:-$(_get credentials gateway_key_usage)}"
  GK_DEPLOY="${GK_DEPLOY:-$(_get credentials gateway_key_deploy)}"
  GK_DEV="${GK_DEV:-$(_get credentials gateway_key_dev)}"
  HELP_USER="$(_get credentials help_user)"; HELP_USER="${HELP_USER:-help}"
  [ -n "$WEB_KEY" ] && [ -n "$GK_USAGE" ] || { echo "[FATAL] 快照缺 web_key/gateway_key_usage（还原中止；可用 RESTORE_FILE 指定完整快照或 MODE=fresh）" >&2; exit 1; }
  LAN_IP="${LAN_IP:-$(_get meta lan_ip)}"; LAN_IP="${LAN_IP:-$(_get access lan)}"; LAN_IP="${LAN_IP#https://}"; LAN_IP="${LAN_IP%%:*}"
  TS_HOSTNAME="$(_get tailscale node_name)"; TS_HOSTNAME="${TS_HOSTNAME:-magpie-ts}"
  TS_AUTHKEY="${TS_AUTHKEY:-$(_get deploy authkey)}"
  TS_API_KEY_IN="${TS_API_KEY_IN:-$(_get deploy ts_api_key)}"
  PROXY="${PROXY:-$(_get deploy http_proxy)}"
  LAN_IP="${LAN_IP:-$(detect_host_lan_ip 2>/dev/null || true)}"   # v20-P3②：快照 lan_ip 缺失时按宿主探测回填
  check_authkey "$TS_AUTHKEY"
  [ -n "$TS_AUTHKEY" ] || TS_AUTHKEY="$(ask "Tailscale authkey（快照未带；回车=跳过 TS 容器仅面板/网关）" "")"
  check_authkey "$TS_AUTHKEY"
  echo "---- 路径 A 就绪：凭据已自快照回填（web_key=${WEB_KEY:0:8}…）----"
else
  # ── 路径 B：全新生成（填写项精简：回车=默认/自动生成）──────────────────
  echo "---- 路径 B：全新生成 deploy/local-config.yaml ----"
  TS_AUTHKEY="${TS_AUTHKEY:-$(ask "Tailscale 预授权密钥 authkey（tskey-auth-…；回车=跳过 TS 容器）" "")}"
  check_authkey "$TS_AUTHKEY"
  [ -n "$WEB_KEY" ]    || WEB_KEY="$(genkey web)"
  [ -n "$GK_DEPLOY" ]  || GK_DEPLOY="$(genkey deploy)"
  [ -n "$GK_USAGE" ]   || GK_USAGE="$(genkey usage)"
  [ -n "$GK_DEV" ]     || GK_DEV="$(genkey dev)"
  [ -n "$HELP_PW" ]    || HELP_PW="$(genpw)"
  LAN_IP="${LAN_IP:-$(ask "局域网入口 IP（回车=自动推断宿主）" "$(detect_host_lan_ip)")}"
  TS_HOSTNAME="$(ask "Tailscale 节点名" "$TS_HOSTNAME")"
  TS_API_KEY_IN="$(ask "Tailscale Admin API key（可选；回车=不做固定名保障）" "${TS_API_KEY_IN:-${TS_API_KEY:-}}")" || TS_API_KEY_IN=""
  MAGPIE_VER="$(ask "magpie 镜像 tag" "stable")"
  PROXY="$(ask "HTTP 代理（可选，回车跳过）" "")" || PROXY=""
  [ -t 0 ] || true
  WEB_KEY="$(ask "面板登录 web_key" "$WEB_KEY")" || true
  GK_USAGE="$(ask "网关 Key·正常使用主 Key" "$GK_USAGE")" || true
  GK_DEPLOY="$(ask "网关 Key·部署测试" "$GK_DEPLOY")" || true
  GK_DEV="$(ask "网关 Key·开发" "$GK_DEV")" || true
fi

# ── ④ token 落盘部署工作区（容器销毁不丢；deploy-up 读 backup.env，fetch 读 gw-deploy.env）──
mkdir -p "$WORK/deploy"
[ -n "$BACKUP_TOKEN" ] && printf 'GH_TOKEN=%s\n' "$BACKUP_TOKEN" > "$WORK/deploy/backup.env" && chmod 600 "$WORK/deploy/backup.env"
[ -n "$BACKUP_TOKEN" ] && printf 'GH_TOKEN=%s\n' "$BACKUP_TOKEN" > "$WORK/deploy/gw-deploy.env" && chmod 600 "$WORK/deploy/gw-deploy.env"
[ -n "$BACKUP_TOKEN" ] && printf '%s' "$BACKUP_TOKEN" > "$TOKEN_FILE" && chmod 600 "$TOKEN_FILE" || true

# ── ③ 全新生成：写 deploy/local-config.yaml（快照 v5 同 schema；一份化）────────
if [ "$MODE" = fresh ]; then
  STAMP="$(date '+%F')"
  cat > "$WORK/deploy/local-config.yaml" <<YEOF
# =============================================================================
# magpie-gw 唯一配置源（本地生成：install.sh v6 · ${STAMP}）
# schema = 备份快照 v5 服务清单式（meta/access/services/ports/credentials/tailscale/usage + deploy 部署段）
# 部署完成后跑 tools/make-backup.sh 可把本文件推回备份仓（生成完整 services 清单）
# =============================================================================
meta:
  host: "$(hostname -s)"
  generated: "${STAMP}"
  generator: install.sh v6 fresh
  lan_ip: "${LAN_IP}"
  web_port: 8000
access:
  ts_ipv4: ""
  ts_name:  https://${TS_HOSTNAME}
  lan:      https://${LAN_IP}:8000
  scheme: https-only
  cert: caddy-internal-ca
services:
  - id: panel
    desc: "magpie 控制台面板（web_key 登录）"
    url_ts_name: "https://${TS_HOSTNAME}/?k=${WEB_KEY}"
    url_ts_ipv4: "https://<TS_IP>/?k=${WEB_KEY}"
    url_lan:     "https://${LAN_IP}:8000/?k=${WEB_KEY}"
    docker: "docker exec magpie-gw printenv MAGPIE_WEB_KEY"
    credentials:
    test: "curl -sk -o /dev/null -w '%{http_code}' https://${TS_HOSTNAME}/  # 200/303 即在线"
  - id: gateway
    desc: "OpenAI 兼容网关 /v1（Bearer gateway_key）"
    url_ts_name: "https://${TS_HOSTNAME}/v1/models"
    url_ts_ipv4: "https://<TS_IP>/v1/models"
    url_lan:     "https://${LAN_IP}:8000/v1/models"
    raw_port: 3425
    docker: "docker exec magpie-gw printenv MAGPIE_GATEWAY_KEY"
    credentials:
      - 网关Key: "${GK_USAGE}"   # DSH 侧 MAGPIE_GATEWAY_KEY 同值
    test: "curl -sk -H 'Authorization: Bearer ${GK_USAGE}' https://${TS_HOSTNAME}/v1/models"
  - id: mcp-hub
    desc: "MCP Hub 端点（Bearer gateway_key，可加 ?tools=on-demand）"
    url_ts_name: "https://${TS_HOSTNAME}/mcp/magpie/hub"
    url_ts_ipv4: "https://<TS_IP>/mcp/magpie/hub"
    url_lan:     "https://${LAN_IP}:8000/mcp/magpie/hub"
    raw_port: 3425
    docker: "docker exec magpie-gw printenv MAGPIE_GATEWAY_KEY"
    credentials:
      - 网关Key: "${GK_USAGE}"   # 同网关
    test: "curl -sk -H 'Authorization: Bearer ${GK_USAGE}' https://${TS_HOSTNAME}/mcp/magpie/hub"
  - id: help
    desc: "本帮助页（help_password Basic 门）"
    url_ts_name: "https://${TS_HOSTNAME}/help/"
    url_ts_ipv4: "https://<TS_IP>/help/"
    url_lan:     "https://${LAN_IP}:8000/help/"
    docker: "-"
    credentials:
      - 帮助密码: "${HELP_PW}"   # 备份仓与 deploy/config.yaml credentials.help_password 同值
    test: "无凭据 401；带凭据 200"
ports:
  https_lan: 8000
  https_ts: 443
  gateway_raw: 3425
  panel_raw: 3430
credentials:
  web_key: "${WEB_KEY}"
  gateway_key_deploy: "${GK_DEPLOY}"
  gateway_key_usage: "${GK_USAGE}"
  gateway_key_dev: "${GK_DEV}"
  help_user: "${HELP_USER}"
  help_password: "${HELP_PW}"
  mcp_key: 见面板-设置-MCP
  providers: 见面板-供应商
tailscale:
  node_name: ${TS_HOSTNAME}
  ts_ipv4: ""
usage:
  panel: "浏览器打开任一 access 地址 → 输入 web_key"
  models_list: "curl -sk -H 'Authorization: Bearer <gateway_key_usage>' https://<TS_IP>/v1/models"
  backup: "tools/make-backup.sh（部署完成后跑一次，生成完整服务清单并推备份仓）"
deploy:
  authkey: "${TS_AUTHKEY}"
  ts_api_key: "${TS_API_KEY_IN}"
  http_proxy: "${PROXY}"
  https_proxy: "${PROXY}"
  images:
    magpie: "ghcr.io/zeek-zhao/magpie:${MAGPIE_VER}"
    caddy: "${CADDY_IMAGE:-ghcr.io/zeek-zhao/caddy:2}"
    npm_registry: ""
  magpie:
    providers: ""
    console: "1"
    redact: "1"
YEOF
  ln -sfn local-config.yaml "$WORK/deploy/config.yaml"
  echo "[install] 已生成 deploy/local-config.yaml（软链 config.yaml 就位）"
fi

# ── 落位收尾 + 归权 ─────────────────────────────────────────────────────────
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true
chmod -R a+rwX "$WORK" 2>/dev/null || chmod -R 777 "$WORK" || true
cd "$WORK"
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true   # DRYRUN 也回写属主（容器 root 生成 → 宿主可管理；e2e 实证 chmod 失败根因）
if [ -n "${DRYRUN:-}" ]; then
  echo "[DRYRUN] 配置就绪（MODE=$MODE），跳过启动 —— deploy/config.yaml 摘要："
  grep -E '^(meta:|  host:|  generator:|  lan_ip:|  web_port:|credentials:|  web_key:|deploy:|  authkey:)' deploy/config.yaml | head -12
  exit 0
fi
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true

# ── ⑦ Tailscale API 固定名保障（v20-P3 用户批示）：同名旧节点先删再启动 ────────
if [ -n "${TS_API_KEY_IN:-}" ] && [ -n "${TS_HOSTNAME:-}" ]; then
  echo "[ts-api] 检查同名节点（hostname=${TS_HOSTNAME}）…"
  if python3 - "$TS_API_KEY_IN" "$TS_HOSTNAME" <<'PYTS'
import sys, json, base64, urllib.request
key, host = sys.argv[1], sys.argv[2]
auth = 'Basic ' + base64.b64encode((key + ':').encode()).decode()
def api(url, method='GET'):
    r = urllib.request.Request(url, method=method)
    r.add_header('Authorization', auth)
    return urllib.request.urlopen(r, timeout=20)
doc = json.load(api('https://api.tailscale.com/api/v2/tailnet/-/devices'))
def _same(d):
    h = (d.get('hostname') or '').lower()
    dns = ((d.get('dnsName') or '').split('.')[0] or '').lower()
    return host.lower() in (h, dns)
hits = [d for d in doc.get('devices', []) if _same(d)]
if not hits:
    print("[ts-api] 无同名节点，直接启动")
else:
    for d in hits:
        api('https://api.tailscale.com/api/v2/device/' + d['id'], 'DELETE')
        print("[ts-api] 已删除同名旧节点：", d.get('hostname'), d['id'])
PYTS
  then
    sleep 3   # 服务端删除生效窗口
  else
    echo "[ts-api][WARN] 同名清理未完成（key 无效/网络不通）——继续启动；如遇注册冲突请检查 api key" >&2
  fi
fi

echo "==== 配置完成，启动服务 ===="
if MAGPIE_HOST_WORK="${HOST_WORK:-$WORK}" MAGPIE_UID="${MAGPIE_UID:-1000}" MAGPIE_GID="${MAGPIE_GID:-1000}" \
  ./deploy/deploy-up.sh up -d; then
  _up_ok=1
else
  _up_ok=0
  echo "[HOOK] deploy-up 失败（exit 非 0）——完整日志：$LOGF" >&2
  grep -iE 'error|fatal|denied|not found|no such|failed' "$LOGF" 2>/dev/null | tail -8 >&2 || true
  echo "  常见原因：ghcr 未 login（docker login ghcr.io -u <user> -p <PAT>）；config.yaml 软链断；docker.sock 权限" >&2
fi
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true

# ── ⑤ 成功判定收紧：逐容器 healthy 才算完成 ─────────────────────────────────
_up_all_healthy=0
if [ "$_up_ok" = 1 ]; then
  _exp=(magpie-gw magpie-gw-caddy); [ -n "$TS_AUTHKEY" ] && _exp+=(magpie-gw-ts)
  _up_all_healthy=1
  for c in "${_exp[@]}"; do
    for i in $(seq 1 36); do   # v20-P3①：180s（magpie seed 启动实测 1-2 分钟）
      st="$(docker inspect -f '{{.State.Health.Status}}' "$c" 2>/dev/null || echo starting)"
      [ "$st" = healthy ] && break
      sleep 5
    done
    [ "$st" = healthy ] || { _up_all_healthy=0; echo "[WARN] $c 未达 healthy（当前：$st）——docker logs $c 查看详情" >&2; }
  done
fi

# ── ⑥ TS 就绪后：回填 config.yaml + 证书刷新（SAN 带真实 TS IP/FQDN）──────────
TSIP="$(docker exec magpie-gw-ts tailscale ip -4 2>/dev/null | head -1 || true)"
THOST="$(docker exec magpie-gw-ts hostname 2>/dev/null || echo "${TS_HOSTNAME}")"
TSFQDN="$(docker exec magpie-gw-ts tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*"\(.*\)"$/\1/' | sed 's/\.$//' || true)"
if [ -n "$TSIP" ]; then
  python3 - "$WORK/deploy/config.yaml" "$TSIP" "$THOST" "${TSFQDN:-}" <<'PY' 2>/dev/null || \
    sed -i -e "s|ts_ipv4: \"\"|ts_ipv4: \"${TSIP}\"|" "$WORK/deploy/config.yaml"
import sys, yaml
path, tsip, thost, tsfq = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
doc = yaml.safe_load(open(path))
doc.setdefault('tailscale', {})['ts_ipv4'] = tsip
doc.setdefault('access', {})['ts_ipv4'] = 'https://' + tsip
doc['access']['ts_name'] = 'https://' + (tsfq or thost)
doc['tailscale']['node_name'] = thost
yaml.safe_dump(doc, open(path, 'w'), allow_unicode=True, sort_keys=False, default_flow_style=False)
PY
  echo "[ts] 已回填 deploy/config.yaml：TS IPv4=${TSIP} 节点=${THOST} FQDN=${TSFQDN:-<unknown>}"
  # 证书刷新：旧 cert SAN 不含真实 TS 地址 → 删除重生成（SKIP_UP 只刷物料），再完整重跑触发 caddy recreate
  if [ "$_up_all_healthy" = 1 ] && [ -f deploy/generated/wildcard.crt ]; then
    rm -f deploy/generated/wildcard.crt deploy/generated/wildcard.key
    SKIP_UP=1 MAGPIE_HOST_WORK="${HOST_WORK:-$WORK}" ./deploy/deploy-up.sh >/dev/null 2>&1 || true
    MAGPIE_HOST_WORK="${HOST_WORK:-$WORK}" ./deploy/deploy-up.sh up -d --force-recreate magpie-gw-caddy >/dev/null 2>&1 || true
    echo "[cert] TLS 证书已按真实 TS 地址刷新（recreate caddy 生效）"
  fi
fi

# ── 运行指引 + 三入口横幅（从 config.yaml 渲染实际值，不留占位符）─────────────
WK_LINE="$(grep -E '^  web_key:' deploy/config.yaml | head -1 | sed -E 's/^.*web_key:[[:space:]]*"?//; s/".*$//')"
LAN_LINE="$(grep -E '^  lan_ip:' deploy/config.yaml | head -1 | sed -E 's/^.*lan_ip:[[:space:]]*"?//; s/".*$//')"
LAN_LINE="${LAN_LINE:-${LAN_IP:-<LAN_IP>}}"
cat <<EOF

==== 运行指引 ====
栈状态/日志：
  docker compose -p magpie-gw ps            # 三容器健康状态
  docker logs -f magpie-gw-caddy            # 网关日志
日常操作（宿主直接跑，依赖 docker/openssl）：
  bash ~/.magpie-gw/deploy/deploy-up.sh up -d      # 启动/重建
  bash ~/.magpie-gw/deploy/redeploy-gw.sh upgrade  # 改配置后仅重建 magpie
  bash ~/.magpie-gw/deploy/redeploy-gw.sh reset    # 推倒重来（保留数据卷）
  bash ~/.magpie-gw/tools/verify-gw.sh all         # 全量自检（应 PASS=18）
  bash ~/.magpie-gw/tools/make-backup.sh           # 生成完整服务清单并推备份仓
EOF
if [ "${_up_all_healthy:-0}" = 1 ]; then
  echo "==== 部署完成（三容器 healthy）· 完整可点击入口 ===="
  [ -n "$TSIP" ] && echo "[1] 面板·Tailscale IPv4： https://${TSIP}/?k=${WK_LINE}"
  [ -n "${TSFQDN:-}" ] && echo "[2] 面板·Tailscale 域名： https://${TSFQDN}/?k=${WK_LINE}"
  echo     "[3] 面板·局域网：        https://${LAN_LINE}:8000/?k=${WK_LINE}（自签证书需信任一次）"
  GW_BASE="https://${TSIP:-${TSFQDN:-<TS 入口>}}"
  echo "网关 /v1：   ${GW_BASE}/v1（Bearer gateway_key_usage；OpenAI 兼容）"
  echo "MCP hub：   ${GW_BASE}/mcp/magpie/hub"
  echo "帮助页：    ${GW_BASE}/help（账号 ${HELP_USER} / 密码见 deploy/config.yaml）"
  echo "模型测试：tools/test-models.sh；MCP 测试：tools/test-mcp.sh"
else
  echo "[提示] 部署未完全就绪（容器未全 healthy）——请在宿主查看并按需重跑: bash ~/.magpie-gw/deploy/deploy-up.sh up -d"
  echo "       （若报 Permission denied: docker run --rm -v ~/.magpie-gw:/work ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest sh -c \"chown -R 1000:1000 /work && chmod -R a+rwX /work\"）"
  [ -n "${WK_LINE:-}" ] && echo "       web_key（deploy/config.yaml）：${WK_LINE}"
fi
# our-free-model 插件 upstream 缺陷补丁（2026-12-11 实测：attach 模式 403/404）
if docker exec magpie-gw true 2>/dev/null; then
  /kit/installer/patch-ofm-plugin.sh magpie-gw && docker restart magpie-gw >/dev/null 2>&1 && echo "[patch] 容器已重启使补丁生效"
else
  echo "[patch] magpie-gw 容器未运行，跳过补丁"
fi
echo "备份推送：tools/make-backup.sh → ${BACKUP_REPO}/${BACKUP_DIR_IN_REPO}/"
