#!/usr/bin/env bash
# =============================================================================
# gen-homepage-yaml.sh —— 启动时动态生成 HomePage services.yaml（v8 R4 + v8 迭代修正）
#
# 三类 host（每服务三张子卡片：分享 / TS(100.x) / 局域网 IP）：
#   A · 分享链接：PUBLIC_URL / PUBLIC_HOST（workbuddy 对外域名）——走 https，附 sharecode 直达
#   B · TS IPv4：100.x + 容器内 Caddy 端口（8080，netstack 同端口转发，免 DNS）
#   B2 · TS 域名：MagicDNS FQDN:9999（tailscale serve --http=9999 → 127.0.0.1:8080；裸 IP 走 serve 会 404）
#   C · 本机局域网：hostname -I 探测到的首个 IPv4；探测不到标"未探测"
#
# 入口形态与 scheme（v8 迭代 I6）：
#   A 类公网域名 —— 用 SCHEME（默认 https），并附 ?sharecode=<code> 让新会话直达不被 L1 网关拦回登录（I7）
#   B/C 类 IP 直连 —— 固定 http://（自签 TLS 下 IP 直连会告警/握手失败），不带 sharecode
#
# 凭据按服务独立（不共用一套口令），动态值写进各自卡片描述（方案 5.3）：
#   数据视图 / 文件共享：账号 DEV_USER / 口令 dev-password（数据视图 DB）
#   系统视图：账号 DEV_USER / 口令 system-view-password（只读 DB，独立持久化；不得回落数据视图口令，I5）
#   ttyd：经网关统一登录，无独立终端口令（Caddy auth-gate 统一鉴权，I4）
#   DSH：链接 ?token=（读 dsh/url.txt）；Magpie：链接 ?k=（读 magpie-web-key）
#
# 卡片归属（v8 迭代 I3/H7）：
#   监控(/monitor)、VPN 订阅(/vpn/sub/*) 属 portal 宿主侧路由，容器内 3000 是 HomePage 静态应用、
#   Caddy 亦无对应反代；容器 HomePage 形态下不得渲染这两张死链卡片，仅在 portal 导航页渲染。
#
# 输出：/opt/homepage/config/services.yaml（可用 HOMEPAGE_CONFIG_DIR 覆盖，便于宿主测试）。
# 约束：token/key/口令只写进运行时 services.yaml（运行时产物，不入库），日志只记"已生成"，不打印值。
# =============================================================================
set -uo pipefail

RUN_DIR="${RUN_DIR:-/run/devbox}"
CFG_DIR="${HOMEPAGE_CONFIG_DIR:-/opt/homepage/config}"
OUT="$CFG_DIR/services.yaml"
PERSIST="${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}"
SCHEME="${SCHEME:-https}"
WEB_PORT="${WEB_PORT:-8080}"

# ---------- 三类 host ----------
A_BASE=""
if [ -n "${PUBLIC_URL:-}" ]; then
  A_BASE="${PUBLIC_URL%/}"
elif [ -n "${PUBLIC_HOST:-}" ]; then
  A_BASE="${SCHEME}://${PUBLIC_HOST}"
fi
# B Tailscale 100.x IPv4（只取 100. 开头行，不取域名）
B_HOST=""
for f in "$RUN_DIR/dsh/ts-hosts" "$PERSIST/ts-hosts.cache"; do
  [ -s "$f" ] || continue
  B_HOST="$(grep -oE '100\.[0-9]+\.[0-9]+\.[0-9]+' "$f" 2>/dev/null | head -1)"
  [ -n "$B_HOST" ] && break
done
[ -z "$B_HOST" ] && B_HOST="$(ip -4 addr show tailscale0 2>/dev/null | grep -oE '100\.[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
# DL-008：MagicDNS 域名走 https（serve --https=443，tailnet 内自动签发 LE 证书）；IP/局域网仍 http
TS_SERVE_PORT="${TS_SERVE_PORT:-9999}"
B_DNS=""
for f in "$RUN_DIR/dsh/ts-hosts" "$PERSIST/ts-hosts.cache"; do
  [ -s "$f" ] || continue
  B_DNS="$(grep -vE '^100\.' "$f" 2>/dev/null | head -n1)"
  [ -n "$B_DNS" ] && break
done
# I6：IP 直连固定 http。IPv4 走容器内 Caddy 端口（userspace-networking 同端口转发），不经 serve
CADDY_PORT="${CADDY_PORT:-8080}"
B_BASE=""; [ -n "$B_HOST" ] && B_BASE="http://${B_HOST}:${CADDY_PORT}"
D_BASE=""; [ -n "$B_DNS" ] && D_BASE="https://${B_DNS}"
# C 本机 LAN IPv4（首个非 127 的 IPv4）
C_HOST="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -vE '^(127\.|$)' | head -1)"
C_BASE=""; [ -n "$C_HOST" ] && C_BASE="http://${C_HOST}:${WEB_PORT}"

# ---------- 凭据（按服务独立，从状态文件读；只写产物，不打印） ----------
DEV_USER="${DEV_USER:-dev}"
DEV_PW="$(cat "$PERSIST/dev-password" 2>/dev/null || true)"; [ -z "$DEV_PW" ] && DEV_PW="${DEV_PASSWORD:-}"
# I5：系统视图口令独立持久化文件；缺失时留空（占位，不回落 DEV_PW，避免"声称独立实则同值"）
SYS_PW="$(cat "$PERSIST/system-view-password" 2>/dev/null || true)"
DSH_TOKEN_URL="$(tail -n1 "$RUN_DIR/dsh/url.txt" 2>/dev/null || true)"
DSH_TOKEN="$(printf '%s' "$DSH_TOKEN_URL" | grep -oE 'token=[A-Za-z0-9._~-]+' | head -1 | cut -d= -f2 || true)"
MAGPIE_KEY="$(cat "$PERSIST/magpie-web-key" 2>/dev/null || true)"; [ -z "$MAGPIE_KEY" ] && MAGPIE_KEY="${MAGPIE_WEB_KEY:-}"
# 兜底顺序：持久化文件优先，其次启动注入的 env——先存 SC_ENV，避免 cat 覆盖后兜底失效
SC_ENV="${SHARECODE:-}"
SHARECODE="$(cat "$PERSIST/sharecode" 2>/dev/null || true)"
[ -z "$SHARECODE" ] && SHARECODE="$SC_ENV"

# yaml 双引号转义（凭据只含 [A-Za-z0-9._~=-]，仍统一转义 \ 与 "）
_esc() { printf '%s' "$1" | sed -E 's/\\/\\\\/g; s/"/\\"/g'; }

# ---------- 渲染辅助 ----------
_url() { # base suffix；base 空则返回 1
  local base="$1" suffix="$2"
  [ -z "$base" ] && return 1
  printf '%s%s' "$base" "$suffix"
}
# A 类分享链接附加 sharecode（I7）：suffix 可能已带 ?query，故用 & 拼接
_a_url() {
  local suffix="$1" u
  u="$(_url "$A_BASE" "$suffix" 2>/dev/null)" || { printf '#'; return 0; }
  if [ -n "$SHARECODE" ]; then
    case "$u" in *\?*) printf '%s&sharecode=%s' "$u" "$SHARECODE" ;; *) printf '%s?sharecode=%s' "$u" "$SHARECODE" ;; esac
  else
    printf '%s' "$u"
  fi
}
_emit_triplet() { # $1 服务名 $2 path+query $3 凭据描述(已转义)
  local name="$1" suffix="$2" cred="$3" a b
  a="$(_a_url "$suffix")"
  printf '    - %s（分享）:\n        icon: mdi-launch\n        href: "%s"\n        description: "%s · 分享链接"\n' "$name" "$a" "$cred"
  if [ -n "$D_BASE" ]; then
    d="$(_url "$D_BASE" "$suffix")"
    printf '    - %s（TS 域名）:\n        icon: mdi-lan-connect\n        href: "%s"\n        description: "%s · Tailscale 域名（HTTPS serve 代理）"\n' "$name" "$d" "$cred"
  else
    printf '    - %s（TS 域名）:\n        icon: mdi-lan-connect\n        href: "#"\n        description: "%s · —（未接入 TS）"\n' "$name" "$cred"
  fi
  if [ -n "$B_BASE" ]; then
    b="$(_url "$B_BASE" "$suffix")"
    printf '    - %s（TS IPv4）:\n        icon: mdi-ip-network\n        href: "%s"\n        description: "%s · Tailscale 直连 IP:%s（免 DNS）"\n' "$name" "$b" "$cred" "$CADDY_PORT"
  else
    printf '    - %s（TS IPv4）:\n        icon: mdi-ip-network\n        href: "#"\n        description: "%s · —（未接入 TS）"\n' "$name" "$cred"
  fi
  if [ -n "$C_BASE" ]; then
    printf '    - %s（局域网）:\n        icon: mdi-ip-network\n        href: "%s"\n        description: "%s · 本机 LAN IP"\n' "$name" "$(_url "$C_BASE" "$suffix")" "$cred"
  else
    printf '    - %s（局域网）:\n        icon: mdi-ip-network\n        href: "#"\n        description: "%s · —（未探测）"\n' "$name" "$cred"
  fi
}

mkdir -p "$CFG_DIR"
{
  echo "# 本文件由 tools/runtime/gen-homepage-yaml.sh 在启动时生成，请勿手工编辑。"
  echo "# 凭据为本实例动态值（重启沿用）；三类 host：分享(https+sharecode) / TS 100.x(http) / 局域网 IP(http)。"
  echo "- 开发容器:"
  # I4：ttyd 无独立口令，统一经 Caddy auth-gate 登录，不再标注 dev/口令
  _emit_triplet "Web 终端"   "/term/"       "经网关统一登录，无独立终端口令"
  # DL-009 P1：workbuddy 字样仅在 workbuddy profile 出现；本地部署文案只提 data/workspace
  if [ "${DEVBOX_PROFILE:-local}" = "workbuddy" ]; then
    _emit_triplet "文件共享"   "/file-share/" "账号 ${DEV_USER} / 口令 $(_esc "$DEV_PW")（v9 聚合视图：data/workspace 可写、workbuddy 只读）"
  else
    _emit_triplet "文件共享"   "/file-share/" "账号 ${DEV_USER} / 口令 $(_esc "$DEV_PW")（聚合视图：data/workspace 可写）"
  fi
  if [ -n "$SYS_PW" ]; then
    _emit_triplet "系统视图"   "/sys-share/"  "账号 ${DEV_USER} / 口令 $(_esc "$SYS_PW")（只读视图 DB）"
  else
    _emit_triplet "系统视图"   "/sys-share/"  "账号 ${DEV_USER} / 口令 —（独立口令未就绪，见系统视图初始化日志）"
  fi
  if [ "${ENABLE_DSH:-0}" = "1" ]; then
    if [ -n "$DSH_TOKEN" ]; then
      _emit_triplet "DSH" "/dsh/?token=${DSH_TOKEN}" "token=${DSH_TOKEN}（动态）"
    else
      # I6：未就绪时占位卡片不带空 query
      _emit_triplet "DSH" "/dsh/" "—（token 未就绪）"
    fi
  fi
  if [ "${ENABLE_MAGPIE:-0}" = "1" ]; then
    if [ -n "$MAGPIE_KEY" ]; then
      _emit_triplet "Magpie 面板" "/magpie/?k=${MAGPIE_KEY}" "key=${MAGPIE_KEY}（动态）"
    else
      _emit_triplet "Magpie 面板" "/magpie/" "—（key 未就绪）"
    fi
  fi
  # I3/H7：监控与 VPN 订阅是 portal 宿主侧路由（portal/server.js:690,741），
  # 容器内 Caddy 无 /monitor、/vpn/sub/* 反代，Static HomePage 渲染即死链。
  # 仅在 DEVBOX_PROFILE=workbuddy 且由 portal 导航页渲染；容器 HomePage 不渲染这两张卡片。
} > "$OUT"
chmod 644 "$OUT" 2>/dev/null || true
echo "[gen-homepage] 已生成 $OUT（服务 × 三类 host；凭据按服务独立、动态注入，未打印任何值）"
