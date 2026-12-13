#!/usr/bin/env bash
# =============================================================================
# gen-homepage-yaml.sh —— v21 HomePage services.yaml 生成（v2）
# 修复（m25715）：①两层结构（组→服务，gethomepage 规范）②icon 改 mdi-*（内置）
#                ③href host 取值链 CADDY_HOSTS 首项 → LAN_IP → 127.0.0.1+警告
# 输入 env：WEB_PORT / SCHEME / CADDY_HOSTS / LAN_IP / ENABLE_PORTAL_AUTH /
#           ENABLE_VPN / SVC_FILEBROWSER / SVC_TERMINAL / HOMEPAGE_CONFIG_DIR
# 输出：/opt/homepage/config/services.yaml
# 文档编号：IMG-V21-GHP · 版本：v2.0 · 2026-12-13 · 维护人：zeek.zhao
# =============================================================================
set -uo pipefail
WEB_PORT="${WEB_PORT:-8443}"
SCHEME="${SCHEME:-https}"
CADDY_HOSTS="${CADDY_HOSTS:-}"
LAN_IP="${LAN_IP:-}"
ENABLE_PORTAL_AUTH="${ENABLE_PORTAL_AUTH:-0}"
ENABLE_VPN="${ENABLE_VPN:-0}"
SVC_FILEBROWSER="${SVC_FILEBROWSER:-true}"
SVC_TERMINAL="${SVC_TERMINAL:-true}"

HOST_FIRST="${CADDY_HOSTS%%,*}"
HOST_FIRST="${HOST_FIRST#*://}"; HOST_FIRST="${HOST_FIRST%%:*}"; HOST_FIRST="${HOST_FIRST%% /*}"
[ -n "$HOST_FIRST" ] || HOST_FIRST="$LAN_IP"
if [ -z "$HOST_FIRST" ]; then
  echo "[gen-homepage] 警告：CADDY_HOSTS/LAN_IP 均为空（config network.hosts 未配），卡片链接将不可点" >&2
  HOST_FIRST="127.0.0.1"
fi
BASE="${SCHEME}://${HOST_FIRST}:${WEB_PORT}"

OUT_DIR="${HOMEPAGE_CONFIG_DIR:-/opt/homepage/config}"
mkdir -p "$OUT_DIR"
{
  echo "# 本文件由 gen-homepage-yaml.sh 启动时生成，请勿手工编辑（v2 两层结构）"
  echo "- DevBox 服务:"
  echo "    - 面板入口:"
  echo "        icon: mdi-server"
  echo "        href: ${BASE}"
  echo "        description: "统一会话门（portal_auth $([ "$ENABLE_PORTAL_AUTH" = 1 ] && echo 已启 || echo 未启)）""
  if [ "$SVC_FILEBROWSER" = "true" ]; then
    echo "    - 文件共享:"
    echo "        icon: mdi-folder-open"
    echo "        href: ${BASE}/file-share/"
    echo "        description: "FileBrowser（dev 登录）""
  fi
  if [ "$SVC_TERMINAL" = "true" ]; then
    echo "    - Web 终端:"
    echo "        icon: mdi-console"
    echo "        href: ${BASE}/term/"
    echo "        description: "ttyd（dev 登录后直开）""
  fi
  if [ "$ENABLE_VPN" = "1" ]; then
    echo "    - VPN 订阅:"
    echo "        icon: mdi-shield-lock"
    echo "        href: ${BASE}/vpn-sub/"
    echo "        description: "VLESS-WS 本地订阅（uuid 见 config.yaml）""
  fi
} > "$OUT_DIR/services.yaml"
chmod 644 "$OUT_DIR/services.yaml" 2>/dev/null || true
echo "[gen-homepage] 已生成 $OUT_DIR/services.yaml（host=${HOST_FIRST}，两层结构 v2）"
