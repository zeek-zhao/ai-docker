#!/usr/bin/env bash
# =============================================================================
# gen-homepage-yaml.sh —— v21 HomePage services.yaml 生成（纯化版）
# 输入：RUN_DIR / WEB_PORT / CADDY_HOSTS / ENABLE_PORTAL_AUTH / ENABLE_VPN
#       SVC_FILEBROWSER / SVC_HOMEPAGE / SVC_TERMINAL / SCHEME / DEV_USER
# 输出：/opt/homepage/config/services.yaml（homepage 容器配置）
# 文档编号：IMG-V21-GHP · 版本：v1.0 · 2026-12-13 · 维护人：zeek.zhao
# =============================================================================
set -uo pipefail
RUN_DIR="${RUN_DIR:-/run/devbox}"
WEB_PORT="${WEB_PORT:-8443}"
SCHEME="${SCHEME:-https}"
DEV_USER="${DEV_USER:-dev}"
ENABLE_PORTAL_AUTH="${ENABLE_PORTAL_AUTH:-1}"
ENABLE_VPN="${ENABLE_VPN:-0}"
SVC_FILEBROWSER="${SVC_FILEBROWSER:-true}"
SVC_TERMINAL="${SVC_TERMINAL:-true}"

_first_host() { local h="${CADDY_HOSTS%%,*}"; [ -n "$h" ] || h="127.0.0.1"; printf '%s' "$h"; }
BASE="${SCHEME}://$(_first_host):${WEB_PORT}"

OUT_DIR="/opt/homepage/config"
mkdir -p "$OUT_DIR" 2>/dev/null || OUT_DIR="$(dirname "$(readlink -f "$0")")/generated"
cat > "${OUT_DIR}/services.yaml" <<YAML
- DevBox:
    icon: sh-server.png
    href: ${BASE}
    description: 面板入口（统一会话门${ENABLE_PORTAL_AUTH:+已启}${ENABLE_PORTAL_AUTH:-未启}）
YAML
if [ "$SVC_FILEBROWSER" = "true" ]; then
cat >> "${OUT_DIR}/services.yaml" <<YAML
- 文件共享:
    icon: sh-filebrowser.png
    href: ${BASE}/file-share/
    description: FileBrowser（dev 登录）
YAML
fi
if [ "$SVC_TERMINAL" = "true" ]; then
cat >> "${OUT_DIR}/services.yaml" <<YAML
- Web 终端:
    icon: sh-terminal.png
    href: ${BASE}/term
    description: ttyd（dev 登录后直开）
YAML
fi
if [ "$ENABLE_VPN" = "1" ]; then
cat >> "${OUT_DIR}/services.yaml" <<YAML
- VPN 订阅:
    icon: sh-vpn.png
    href: ${BASE}/vpn-sub/
    description: VLESS-WS 本地订阅（uuid 见 config.yaml）
YAML
fi
echo "HomePage services.yaml 已生成：${OUT_DIR}/services.yaml"
