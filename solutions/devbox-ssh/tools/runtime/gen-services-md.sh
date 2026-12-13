#!/usr/bin/env bash
# =============================================================================
# gen-services-md.sh —— v21 SERVICES.md 凭据视图生成（纯化版：无 Magpie/Tailscale/DSH）
# 输入：RUN_DIR / WEB_PORT / DEV_USER / DEV_PASSWORD / ROOT_PASSWORD / PORTAL_PASSWORD
#       CADDY_HOSTS / ENABLE_PORTAL_AUTH / ENABLE_VPN / SCHEME
# 输出：$RUN_DIR/SERVICES.md（唯一凭据视图；80-services 追加磁盘/源策略段）
# 文档编号：IMG-V21-GSM · 版本：v1.0 · 2026-12-13 · 维护人：zeek.zhao
# =============================================================================
set -uo pipefail
RUN_DIR="${RUN_DIR:-/run/devbox}"
WEB_PORT="${WEB_PORT:-8443}"
DEV_USER="${DEV_USER:-dev}"
DEV_PASSWORD="${DEV_PASSWORD:-}"
ROOT_PASSWORD="${ROOT_PASSWORD:-}"
PORTAL_PASSWORD="${PORTAL_PASSWORD:-}"
SCHEME="${SCHEME:-https}"
ENABLE_PORTAL_AUTH="${ENABLE_PORTAL_AUTH:-1}"
ENABLE_VPN="${ENABLE_VPN:-0}"
mkdir -p "$RUN_DIR"

_first_host() { # 列表首项（展示主入口）；空回落 127.0.0.1
  local h="${CADDY_HOSTS%%,*}"; [ -n "$h" ] || h="127.0.0.1"; printf '%s' "$h"
}
BASE="${SCHEME}://$(_first_host):${WEB_PORT}"

cat > "${RUN_DIR}/SERVICES.md" <<MD
# DevBox 服务一览（v21）

> 唯一凭据视图：本文件由启动流程生成；凭据唯一来源为 /etc/devbox/config.yaml。

## 入口

- 面板入口：${BASE}（登录页；auth 门${ENABLE_PORTAL_AUTH:+已启}${ENABLE_PORTAL_AUTH:-未启（直通）}）
- 站点地址：${CADDY_HOSTS:-<端口通配>}，端口 ${WEB_PORT}（${SCHEME} 自签，浏览器首次访问需信任）

## 凭据

| 账号 | 密码 | 用途 |
|---|---|---|
| dev | ${DEV_PASSWORD:+（见 config.yaml）}${DEV_PASSWORD:-（见 config.yaml）} | 面板登录 / FileBrowser / SSH 密码登录 |
| root | （见 config.yaml） | 容器 root（su/sudo） |
| portal | （见 config.yaml） | 面板访问门（auth-gate） |

> 安全口径：凭据明文仅存于唯一配置源（本地 600 / 私有备份仓）；本视图只提示位置不回显明文。

## 服务

| 服务 | 容器内端口 | 说明 |
|---|---|---|
| Caddy 面板 | ${WEB_PORT} | 统一入口（hosts 多站点） |
| FileBrowser | 8081（经面板 /file-share/） | 文件共享（dev 登录） |
| HomePage | 3000（面板首页） | 服务卡片 |
| Web 终端（ttyd） | 7681（经面板 /term） | dev 登录后直开 |
| auth-gate | 9090（仅回环） | 会话门 |
| sshd | 22（宿主发布见 config network.ssh_bind） | SSH（给了 ssh_pubkey 则关闭密码登录） |
MD

if [ "${ENABLE_VPN}" = "1" ]; then
cat >> "${RUN_DIR}/SERVICES.md" <<MD

## VPN（VLESS-WS）

- 入口：${BASE}（路径与 UUID 见 config.yaml services.vpn；本地订阅：面板内「VPN 订阅」卡）
MD
fi
echo "SERVICES.md 已生成：${RUN_DIR}/SERVICES.md"
