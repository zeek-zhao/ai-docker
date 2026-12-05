#!/usr/bin/env bash
# =============================================================================
# gen-homepage-yaml.sh —— 启动时动态生成 HomePage services.yaml（v8 R4）
#
# 三类 host（每服务三张子卡片：分享 / TS(100.x) / 局域网 IP）：
#   A · 分享链接：PUBLIC_URL / PUBLIC_HOST（workbuddy 对外域名）
#   B · TS 局域网：ts-hosts 内 Tailscale IPv4（100.x），不用 MagicDNS 域名；缺失标"未接入 TS"
#   C · 本机局域网：hostname -I 探测到的首个 IPv4；探测不到标"未探测"
#
# 凭据按服务独立（不共用一套口令），动态值写进各自卡片描述（方案 5.3）：
#   ttyd / 数据视图：账号 DEV_USER / 口令 dev-password（各自 DB，来源独立标注）
#   系统视图：账号 DEV_USER / 口令 system-view-password（只读 download，独立于数据视图）
#   DSH：链接 ?token=（读 dsh/url.txt）；Magpie：链接 ?k=（读 magpie-web-key）
#   VPN 订阅：/vpn/sub/clash.yaml?sub=<派生token>&sharecode=<分享码>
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
B_BASE=""; [ -n "$B_HOST" ] && B_BASE="${SCHEME}://${B_HOST}:${WEB_PORT}"
# C 本机 LAN IPv4（首个非 127 的 IPv4）
C_HOST="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -vE '^(127\.|$)' | head -1)"
C_BASE=""; [ -n "$C_HOST" ] && C_BASE="${SCHEME}://${C_HOST}:${WEB_PORT}"

# ---------- 凭据（按服务独立，从状态文件读；只写产物，不打印） ----------
DEV_USER="${DEV_USER:-dev}"
DEV_PW="$(cat "$PERSIST/dev-password" 2>/dev/null || true)"; [ -z "$DEV_PW" ] && DEV_PW="${DEV_PASSWORD:-}"
SYS_PW="$(cat "$PERSIST/system-view-password" 2>/dev/null || true)"; [ -z "$SYS_PW" ] && SYS_PW="$DEV_PW"
DSH_TOKEN_URL="$(tail -n1 "$RUN_DIR/dsh/url.txt" 2>/dev/null || true)"
DSH_TOKEN="$(printf '%s' "$DSH_TOKEN_URL" | grep -oE 'token=[A-Za-z0-9._~-]+' | head -1 | cut -d= -f2 || true)"
MAGPIE_KEY="$(cat "$PERSIST/magpie-web-key" 2>/dev/null || true)"; [ -z "$MAGPIE_KEY" ] && MAGPIE_KEY="${MAGPIE_WEB_KEY:-}"
SHARECODE="$(cat "$PERSIST/sharecode" 2>/dev/null || true)"; [ -z "$SHARECODE" ] && SHARECODE="${SHARECODE:-}"
# 订阅 token：与 portal/server.js 同源派生（HMAC-SHA256(secret, 'wb-vpn-sub-v1') 前 24 位）
SUB_TOKEN="${VPN_SUB_TOKEN:-}"
if [ -z "$SUB_TOKEN" ] && [ -s "$PERSIST/secret" ]; then
  SUB_TOKEN="$(openssl dgst -sha256 -hmac "$(cat "$PERSIST/secret")" 2>/dev/null <<<'wb-vpn-sub-v1' | awk '{print $2}' | cut -c1-24)"
fi

# yaml 双引号转义（凭据只含 [A-Za-z0-9._~=-]，仍统一转义 \ 与 "）
_esc() { printf '%s' "$1" | sed -E 's/\\/\\\\/g; s/"/\\"/g'; }

# ---------- 渲染辅助 ----------
_url() { # base suffix；base 空则返回 1
  local base="$1" suffix="$2"
  [ -z "$base" ] && return 1
  printf '%s%s' "$base" "$suffix"
}
_emit_triplet() { # $1 服务名 $2 path+query $3 凭据描述(已转义)
  local name="$1" suffix="$2" cred="$3" a b
  a="$(_url "$A_BASE" "$suffix" 2>/dev/null || echo '#')"
  printf '    - %s（分享）:\n        icon: mdi-launch\n        href: "%s"\n        description: "%s · 分享链接"\n' "$name" "$a" "$cred"
  if [ -n "$B_BASE" ]; then
    b="$(_url "$B_BASE" "$suffix")"
    printf '    - %s（TS 100.x）:\n        icon: mdi-lan-connect\n        href: "%s"\n        description: "%s · Tailscale 内网"\n' "$name" "$b" "$cred"
  else
    printf '    - %s（TS 100.x）:\n        icon: mdi-lan-connect\n        href: "#"\n        description: "%s · —（未接入 TS）"\n' "$name" "$cred"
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
  echo "# 凭据为本实例动态值（重启沿用）；三类 host：分享 / TS(100.x) / 局域网 IP。"
  echo "- 开发容器:"
  _emit_triplet "Web 终端"   "/term/"       "账号 ${DEV_USER} / 口令 $(_esc "$DEV_PW")"
  _emit_triplet "文件共享"   "/file-share/" "账号 ${DEV_USER} / 口令 $(_esc "$DEV_PW")（数据视图 DB）"
  _emit_triplet "系统视图"   "/sys-share/"  "账号 ${DEV_USER} / 口令 $(_esc "$SYS_PW")（只读）"
  if [ "${ENABLE_DSH:-0}" = "1" ]; then
    if [ -n "$DSH_TOKEN" ]; then
      _emit_triplet "DSH" "/dsh/?token=${DSH_TOKEN}" "token=${DSH_TOKEN}（动态）"
    else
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
  _emit_triplet "监控" "/monitor" "无凭据"
  if [ -n "$SHARECODE" ] && [ -n "$SUB_TOKEN" ]; then
    _emit_triplet "VPN 订阅" "/vpn/sub/clash.yaml?sub=${SUB_TOKEN}&sharecode=${SHARECODE}" "sharecode=${SHARECODE}（动态）"
  else
    _emit_triplet "VPN 订阅" "/vpn/" "—（sharecode/sub token 未就绪）"
  fi
} > "$OUT"
chmod 644 "$OUT" 2>/dev/null || true
echo "[gen-homepage] 已生成 $OUT（服务 × 三类 host；凭据按服务独立、动态注入，未打印任何值）"
