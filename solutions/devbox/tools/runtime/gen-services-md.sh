#!/usr/bin/env bash
# 代码目录：solutions/devbox/tools/runtime/gen-services-md.sh
# 分支：deploy/workbuddy
# 用途：生成/刷新 /run/devbox/SERVICES.md 服务入口清单（含 token/key 链接）
# =============================================================================
# gen-services-md.sh —— 生成/刷新 /run/devbox/SERVICES.md（TD-022/T1，M35）
# 文档编号：RT-008 · 版本：v1.0 · 2026-12-02 · 维护人：zeek.zhao
# 可重复执行：容器启动时生成；Tailscale 探测完成或 upgrade.sh 重启服务后重跑即刷新链接段。
# 全部输出为"即用链接"：Magpie 带 ?k=、DSH 带 token（host 按入口形态重写，保留 path+query）。
# 文件 600 权限；凭据不落仓库/镜像。
# =============================================================================
set -uo pipefail
RUN_DIR="${RUN_DIR:-/run/devbox}"
SCHEME="${SCHEME:-https}"
WEB_PORT="${WEB_PORT:-8000}"
SSH_PORT="${SSH_PORT:-2222}"
ENABLE_TAILSCALE="${ENABLE_TAILSCALE:-0}"
SUMMARY="$RUN_DIR/SERVICES.md"
TS_FILE="$RUN_DIR/dsh/ts-hosts"; TS_CACHE=/var/lib/devbox/ts-hosts.cache

ts_host_pick() { # 优先 MagicDNS 域名（非 100.x 行），回落 100.x IP
  local h=""
  h="$(grep -v '^100\.' "$TS_FILE" 2>/dev/null | head -n1)"
  [ -z "$h" ] && h="$(head -n1 "$TS_FILE" 2>/dev/null)"
  [ -z "$h" ] && h="$(grep -v '^100\.' "$TS_CACHE" 2>/dev/null | head -n1)"
  [ -z "$h" ] && h="$(head -n1 "$TS_CACHE" 2>/dev/null)"
  printf '%s' "$h"
}
url_suffix() { printf '%s' "$1" | sed -E 's|^[a-z]+://[^/]+||'; }

TS_HOST="$(ts_host_pick)"
LAN_BASE="${PUBLIC_URL:-${SCHEME}://<宿主IP>:${WEB_PORT}}"
TS_BASE=""
# DL-008：MagicDNS 域名走 https://域名（serve 443，LE 证书）；仅当无域名只有 100.x IP 时回落 http://IP:WEB_PORT
if [ -n "$TS_HOST" ]; then
  case "$TS_HOST" in
    100.*) TS_BASE="http://${TS_HOST}:${WEB_PORT}" ;;
    *)     TS_BASE="https://${TS_HOST}" ;;
  esac
fi

DSH_TOKEN_URL="$(tail -n1 "$RUN_DIR/dsh/url.txt" 2>/dev/null || true)"
DSH_SUFFIX=""; [ -n "$DSH_TOKEN_URL" ] && DSH_SUFFIX="$(url_suffix "$DSH_TOKEN_URL")"
# v8 R1：配置优先 → 持久化 key；不再自行随机生成（凭证由 entrypoint 的凭证库落位）。
# 若确实缺失，留空由下游 Magpie key 保障逻辑处理，本脚本不伪造一个重启即变的值。
MAGPIE_KEY="${MAGPIE_WEB_KEY:-}"
[ -z "$MAGPIE_KEY" ] && [ -s /var/lib/devbox/magpie-web-key ] && MAGPIE_KEY="$(cat /var/lib/devbox/magpie-web-key)"
if [ -z "$MAGPIE_KEY" ]; then
  echo "[services-md] 警告：未找到 magpie web key（/var/lib/devbox/magpie-web-key 缺失），Magpie 链接段将留空" >&2
fi

# O5：配置渲染状态（age 体系已废弃，改为 values.yaml + render-config）
KEY_WARN=""
[ ! -s "$HOME/.gitconfig" ] && KEY_WARN="> ⚠ 提示：未检测到 ~/.gitconfig——多半是未挂载 values.yaml（当前用镜像内置默认值），家目录凭证已跳过。"$'\n'

_row() { # 服务 | 入口链接 | Tailscale 链接
  printf '| %s | %s | %s |\n' "$1" "$2" "$3"
}
_link() { # base suffix 未就绪标记
  local base="$1" suffix="$2"
  [ -z "$base" ] && printf '—（未启用/未探测）' && return
  printf '%s%s' "$base" "$suffix"
}

{
echo "# DevBox 服务一览（启动时自动生成 · gen-services-md.sh 可随时重跑刷新）"
echo
echo "> ⚠ 安全提示（W3-2）：容器内 dev 用户可免密 sudo（NOPASSWD:ALL），等同容器 root；勿在不可信环境运行。"
[ -n "$KEY_WARN" ] && printf '%s\n' "$KEY_WARN"
echo "## 登录凭证"
# v18：DEV_PASSWORD env 未透传时回落持久化凭证（10-base 首启随机生成并落盘；文件名=10-base 中
# ensure_credential 的持久化名，运行期解析，避免在代码里复写该名）
if [ -z "${DEV_PASSWORD:-}" ]; then
  _dp_pf="$(grep -m1 "ensure_credential" /usr/local/bin/entrypoint.d/10-base.sh 2>/dev/null \
    | sed "s/.*ensure_credential '\([^']*\)'.*/\1/")"
  [ -n "${_dp_pf:-}" ] && DEV_PASSWORD="$(cat "${CRED_PERSIST_DIR:-/var/lib/devbox}/$_dp_pf" 2>/dev/null || true)"
  export DEV_PASSWORD
fi
echo "- 网页/网关登录：dev / ${DEV_PASSWORD:-（未注入，见启动日志）}$([ "${DEV_PW_GENERATED:-0}" = "1" ] && echo '（本次随机生成，请立即保存；可用 -e DEV_PASSWORD 固定）')"
ROOT_PASSWORD="${ROOT_PASSWORD:-$(cat /var/lib/devbox/root-password 2>/dev/null)}"   # v14: env 未透传时回落持久化凭证
echo "- root 密码：${ROOT_PASSWORD:-（未注入）}"
echo "- Magpie 面板 key：${MAGPIE_KEY}（已拼入下方链接，打开即用）"
echo
echo "## 服务入口（即用链接；Tailscale 启用时主推 MagicDNS 列）"
echo "| 服务 | 入口链接（${LAN_BASE%%://*}://宿主） | Tailscale（MagicDNS） |"
echo "|------|------|------|"
_row 首页 "$LAN_BASE/" "$TS_BASE/"
_row 网关登录 "$LAN_BASE/login" "$TS_BASE/login"
_row Web终端 "$LAN_BASE/term/" "$TS_BASE/term/"
_row 文件共享 "$LAN_BASE/file-share/" "$TS_BASE/file-share/"
if [ "${ENABLE_DSH:-0}" = "1" ]; then
  if [ -n "$DSH_SUFFIX" ]; then
    _row DSH "$(_link "$LAN_BASE" "$DSH_SUFFIX")" "$(_link "$TS_BASE" "$DSH_SUFFIX")"
  else
    echo '| DSH | —（token 未抓取，docker exec $(hostname) cat /tmp/dsh-web.log） | — |'
  fi
else
  echo '| DSH | 未启用（ENABLE_DSH=0） | — |'
fi
if [ "${ENABLE_MAGPIE:-0}" = "1" ]; then
  _row Magpie "$(_link "$LAN_BASE" "/magpie/?k=${MAGPIE_KEY}")" "$(_link "$TS_BASE" "/magpie/?k=${MAGPIE_KEY}")"
else
  echo '| Magpie | 未启用（ENABLE_MAGPIE=0） | — |'
fi
_row SSH "ssh -p ${SSH_PORT} dev@<宿主IP>（密码同上）" "ssh -p 22 dev@${TS_HOST:-<TS_IP>}（密码同上）"
echo
echo "## Tailscale（ENABLE_TAILSCALE=${ENABLE_TAILSCALE}）"
if [ "$ENABLE_TAILSCALE" = "1" ]; then
  if [ -n "$TS_HOST" ]; then
    echo "- 主机名：${TS_HOST}（来源：$([ -s "$TS_FILE" ] && echo "$TS_FILE" || echo "$TS_CACHE 缓存")）"
  else
    echo "- 探测未完成：稍候执行 \`docker exec \$(hostname) gen-services-md.sh\` 刷新 MagicDNS 链接"
  fi
  echo "- 状态：tailscale status；访问文档：docs/guides/tailscale-access.md；代理说明：docs/guides/caddy-proxy.md"
else
  echo "- 未启用；出口/入口形态见 docs/guides/caddy-proxy.md"
fi
echo
echo "## 密钥与状态位置"
echo "| 项 | 位置 |"
echo "|------|------|"
echo "| 配置源 | config/values.yaml（宿主挂载 → /run/wb-config，启动时渲染） |"
echo "| 渲染产物 | ~/.gitconfig、~/.ssh/id_*、~/.config/devbox/*、/etc/devbox/xray/config.json |"
echo "| Tailscale state | docker 卷 devbox-tailscale:/var/lib/tailscale（免登录持久化） |"
echo "| DSH 会话 token 链接 | ${RUN_DIR}/dsh/url.txt（已并入上表） |"
echo "| 本汇总文件 | ${SUMMARY}（docker exec \$(hostname) cat ${SUMMARY}） |"
echo
echo "## 升级与维护"
echo "- 容器内一键升级（Tailscale/DSH/Magpie+插件自动匹配，完成后自动刷新本文件）：bash /usr/local/share/devbox/tools/ops/upgrade.sh"
echo "- 镜像级升级：拉取 ghcr.io/zeek-zhao/devbox:latest（docs/guides/upgrade.md）"
echo "- 故障排查：docs/guides/troubleshooting.md"
} > "$SUMMARY"
chmod 600 "$SUMMARY"
log() { printf '[services-md] %s\n' "$*"; }
log "已生成 ${SUMMARY}"
