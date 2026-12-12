#!/usr/bin/env bash
# =============================================================================
# gen-homepage-yaml.sh —— 启动时动态生成 HomePage services.yaml（v14 RF · D9）
#
# 首页只渲染 4 张链路卡（每张卡内含全部服务入口链接 + 明文凭据，可点击跳转/复制）：
#   v15：三卡统一 https://<host>:8000（Caddy TLS 全站 https；对外端口单一 WEB_PORT=8000，SSH 2222 不变）
#   卡 1 · 主机局域网（LAN IPv4）—— https://<LAN IP>:8000
#   卡 2 · Tailscale IPv4 —— https://100.x:8000（sidecar 共享 netns，Caddy 端口直连）
#   卡 3 · Tailscale 域名 —— https://<MagicDNS FQDN>:8000
#   卡 4 · Workbuddy 发布域名 —— SCHEME://PUBLIC_HOST + sharecode（仅 A 类 host 可用时渲染；
#          local profile 无发布域名时自动省略该卡）
#
# 卡内服务（全部链路一致）：
#   登录门 / · Web 终端 /term/ · 文件共享 /file-share/ · 系统视图 /sys-share/
#   · DSH /dsh/?token=（读 dsh/url.txt）· Magpie /magpie/?k=（读 magpie-web-key）
#
# 凭据按服务独立（动态值写进各卡片条目描述，可复制；只写运行时产物，不入库、不打印）。
# 输出：/opt/homepage/config/services.yaml（可用 HOMEPAGE_CONFIG_DIR 覆盖，便于宿主测试）。
# =============================================================================
set -uo pipefail

RUN_DIR="${RUN_DIR:-/run/devbox}"
CFG_DIR="${HOMEPAGE_CONFIG_DIR:-/opt/homepage/config}"
OUT="$CFG_DIR/services.yaml"
PERSIST="${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}"
SCHEME="${SCHEME:-https}"
WEB_PORT="${WEB_PORT:-8000}"
CADDY_PORT="${WEB_PORT:-8000}"   # v15：对外端口统一 8000（与 Caddy 监听一致）

# ---------- 四类 host ----------
# 卡 4 · 分享域名（PUBLIC_URL / PUBLIC_HOST）
A_BASE=""
if [ -n "${PUBLIC_URL:-}" ]; then
  A_BASE="${PUBLIC_URL%/}"
elif [ -n "${PUBLIC_HOST:-}" ]; then
  A_BASE="${SCHEME}://${PUBLIC_HOST}"
fi
# 卡 2 · TS IPv4（只取 100. 开头行）
# P2：deploy-up.sh v18 起 PUBLIC_URL 恒被推导为 LAN 地址（https://<LAN_IP>:<WEB_PORT>），
#     下方 A_BASE 因此恒非空，卡 4「Workbuddy 发布域名」误以 LAN IP 渲染。
#     卡 4 仅在真实发布域名时渲染：显式 PUBLIC_HOST，或 PUBLIC_URL ≠ LAN 基址且 host 非裸 IP。
A_PUB=0
case "${PUBLIC_HOST:-}" in ?*) A_PUB=1 ;; esac
if [ "$A_PUB" = 0 ] && [ -n "${A_BASE:-}" ]; then
  _ahost="$(printf '%s' "$A_BASE" | sed -E 's|^[a-z]+://||; s|[:/].*||')"
  case "$_ahost" in *[!.0-9]*) A_PUB=1 ;; esac   # 含字母/连字符 → 视为域名
fi
B_HOST=""
for f in "$RUN_DIR/dsh/ts-hosts" "$PERSIST/ts-hosts.cache"; do
  [ -s "$f" ] || continue
  B_HOST="$(grep -oE '100\.[0-9]+\.[0-9]+\.[0-9]+' "$f" 2>/dev/null | head -1)"
  [ -n "$B_HOST" ] && break
done
[ -z "$B_HOST" ] && B_HOST="$(ip -4 addr show tailscale0 2>/dev/null | grep -oE '100\.[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
# 卡 3 · TS MagicDNS 域名（ts-hosts 非 100. 行）
B_DNS=""
for f in "$RUN_DIR/dsh/ts-hosts" "$PERSIST/ts-hosts.cache"; do
  [ -s "$f" ] || continue
  B_DNS="$(grep -vE '^100\.' "$f" 2>/dev/null | head -n1)"
  [ -n "$B_DNS" ] && break
done
# v15：全站 https，端口统一 WEB_PORT
B_BASE=""; [ -n "$B_HOST" ] && B_BASE="https://${B_HOST}:${CADDY_PORT}"
D_BASE=""; [ -n "$B_DNS" ] && D_BASE="https://${B_DNS}:${CADDY_PORT}"
# 卡 1 · LAN IPv4（v15 重写）：默认路由出口 src 优先；排除 lo/tailscale(100.64/10)/docker bridge(172.16-31)；
# 保留 192.168/10、172.16-31 之外的真实内网段；LAN_IP env 手动覆盖优先；禁止 docker 段入对外链接
detect_lan_ip() {
  [ -n "${LAN_IP:-}" ] && { printf '%s' "$LAN_IP"; return 0; }
  _ip="$(ip route get 1.1.1.1 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}' | head -1)"
  if [ -z "$_ip" ]; then
    _ip="$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 \
      | grep -vE '^(127\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|172\.(1[6-9]|2[0-9]|3[01])\.)' | head -1)"
  fi
  case "$_ip" in 172.1[6-9].*|172.2[0-9].*|172.3[01].*) _ip="";; esac   # 兜底：docker 段不外泄
  printf '%s' "$_ip"
}
C_HOST="$(detect_lan_ip)"
C_BASE=""; [ -n "$C_HOST" ] && C_BASE="https://${C_HOST}:${CADDY_PORT}"

# ---------- 凭据（按服务独立，从状态文件读；只写产物，不打印） ----------
DEV_USER="${DEV_USER:-dev}"
DEV_PW="$(cat "$PERSIST/dev-password" 2>/dev/null || true)"; [ -z "$DEV_PW" ] && DEV_PW="${DEV_PASSWORD:-}"
SYS_PW="$(cat "$PERSIST/system-view-password" 2>/dev/null || true)"
DSH_TOKEN_URL="$(tail -n1 "$RUN_DIR/dsh/url.txt" 2>/dev/null || true)"
DSH_TOKEN="$(printf '%s' "$DSH_TOKEN_URL" | grep -oE 'token=[A-Za-z0-9._~-]+' | head -1 | cut -d= -f2 || true)"
MAGPIE_KEY="$(cat "$PERSIST/magpie-web-key" 2>/dev/null || true)"; [ -z "$MAGPIE_KEY" ] && MAGPIE_KEY="${MAGPIE_WEB_KEY:-}"
SC_ENV="${SHARECODE:-}"
SHARECODE="$(cat "$PERSIST/sharecode" 2>/dev/null || true)"
[ -z "$SHARECODE" ] && SHARECODE="$SC_ENV"

# yaml 双引号转义（凭据只含 [A-Za-z0-9._~=-]，仍统一转义 \ 与 "）
_esc() { printf '%s' "$1" | sed -E 's/\\/\\\\/g; s/"/\\"/g'; }

# ---------- 渲染辅助 ----------
_url() { local base="$1" suffix="$2"; [ -z "$base" ] && return 1; printf '%s%s' "$base" "$suffix"; }
_a_url() { # 分享域名附加 sharecode（suffix 可能已带 ?query）
  local suffix="$1" u
  u="$(_url "$A_BASE" "$suffix" 2>/dev/null)" || { printf '#'; return 0; }
  if [ -n "$SHARECODE" ]; then
    case "$u" in *\?*) printf '%s&sharecode=%s' "$u" "$SHARECODE" ;; *) printf '%s?sharecode=%s' "$u" "$SHARECODE" ;; esac
  else
    printf '%s' "$u"
  fi
}
# $1=卡名（组显示名） $2=基础 URL $3=可选 "share"=用分享链接（附 sharecode）
_emit_card() {
  local card="$1" base="$2" mode="${3:-}" u
  echo "- ${card}:"
  _item() { # $1 服务名 $2 suffix $3 cred
    if [ "$mode" = "share" ]; then u="$(_a_url "$2")"; else u="$(_url "$base" "$2" 2>/dev/null)" || u="#"; fi
    printf '    - %s:\n        icon: mdi-launch\n        href: "%s"\n        description: "%s · %s"\n' "$1" "$u" "$3" "$card"
  }
  _item "登录门"     "/"           "账号 ${DEV_USER}"
  _item "Web 终端"   "/term/"      "经网关统一登录，无独立终端口令"
  _item "文件共享"   "/file-share/" "账号 ${DEV_USER} / 口令 $(_esc "$DEV_PW")（聚合视图：data/workspace 可写）"
  if [ -n "$SYS_PW" ]; then
    _item "系统视图"   "/sys-share/" "账号 ${DEV_USER} / 口令 $(_esc "$SYS_PW")（只读视图 DB）"
  else
    _item "系统视图"   "/sys-share/" "账号 ${DEV_USER} / 口令 —（独立口令未就绪，见系统视图初始化日志）"
  fi
  if [ "${ENABLE_DSH:-0}" = "1" ]; then
    if [ -n "$DSH_TOKEN" ]; then
      _item "DSH" "/dsh/?token=${DSH_TOKEN}" "token=${DSH_TOKEN}（动态）"
    else
      _item "DSH" "/dsh/" "—（token 未就绪）"
    fi
  fi
  if [ "${ENABLE_MAGPIE:-0}" = "1" ]; then
    if [ -n "$MAGPIE_KEY" ]; then
      _item "Magpie" "/magpie/?k=${MAGPIE_KEY}" "key=${MAGPIE_KEY}（动态）"
    else
      _item "Magpie" "/magpie/" "—（key 未就绪）"
    fi
  fi
}

mkdir -p "$CFG_DIR"
{
  echo "# 本文件由 tools/runtime/gen-homepage-yaml.sh 在启动时生成，请勿手工编辑。"
  echo "# v14 RF（D9）：4 张链路卡 × 卡内全部服务入口 + 明文凭据（可复制）。凭据为本实例动态值（重启沿用）。"
  [ -n "$C_BASE" ] && _emit_card "主机局域网 (LAN)" "$C_BASE"
  [ -n "$B_BASE" ] && _emit_card "Tailscale IPv4" "$B_BASE"
  [ -n "$D_BASE" ] && _emit_card "Tailscale 域名 (HTTPS)" "$D_BASE"
  # 卡 4 · 分享域名（https + sharecode 直达）；仅真实发布域名渲染（见上方 P2 判定）
  [ "$A_PUB" = 1 ] && _emit_card "Workbuddy 发布域名" "" "share"
} > "$OUT"
chmod 644 "$OUT" 2>/dev/null || true
echo "[gen-homepage] 已生成 $OUT（4 张链路卡 × 服务入口；凭据动态注入，未打印任何值）"
