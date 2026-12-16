#!/usr/bin/env bash
# =============================================================================
# entrypoint.sh —— devbox-gw 双模式容器入口（GW-2 · 决议 D1/D7/D8）
# 见 docs/tasks/网关化设计决议-20261215.md §5（进程模型）/§7（双模式）。
# 模式判定：
#   INSTALLER_MODE=1 或容器命令=install → 安装器模式：exec /opt/installer/install.sh
#     （installer 实装与接线属 GW-4；本轮契约占位——文件缺席时打印提示并以 1 退出）
#   其余 → 网关模式（单容器网关，决议 D1）：
#     ① 9 问 env 归一（契约=solutions/devbox-gw/deploy/questions.yaml，缺省同问卷 default）
#     ② 渲染 supervisord 编排：/opt/devbox/gw/supervisord.conf.tmpl → /run/devbox-gw/supervisord.conf
#        （容器内消费的 ${DEPLOY_*} 经 envsubst 定向展开；GW-1 模板若用 %(ENV_X)s 口径
#         则该占位原样透传，由 supervisord 解析期原生展开——两条模板口径均兼容）
#     ③ gw-render --once 首渲染 Caddyfile（GW-1 契约产物 /run/devbox-gw/Caddyfile；
#        失败不阻断启动——决议 §6 失败语义：保留旧配置，gw-reload 守护补渲染）
#     ④ exec supervisord -n -c /run/devbox-gw/supervisord.conf（前台托管，mcp-gw 同款口径）
# env 契约（9 问；容器内消费 7 件，DEPLOY_DIR/DEPLOY_IMAGE_TAG 属宿主/构建侧不消费）：
#   DEPLOY_ENABLE_TAILSCALE(1) DEPLOY_WEB_PORT(8000) DEPLOY_TS_NODE_NAME(devbox-gw)
#   DEPLOY_ENABLE_TS_SERVE(1) DEPLOY_MODE(sidecar) DEPLOY_UPSTREAM_CONTAINER(devbox)
#   DEPLOY_TS_AUTHKEY（TS=1 必填 secret，无缺省）
# 兼容别名：TS_AUTHKEY←DEPLOY_TS_AUTHKEY、TS_NODE_NAME←DEPLOY_TS_NODE_NAME
#   （上游 ts 层工具链 common/ts 与 credentials.sh 通道沿用 TS_* 注入名）
# =============================================================================
set -uo pipefail

GW_ROOT="/opt/devbox/gw"
RUN_DIR="/run/devbox-gw"
TS_AUTHKEY="${TS_AUTHKEY:-}"   # set -u 预声明；真实取值见「兼容别名」段

log() { echo "[gw-entrypoint] $*"; }

installer_mode() {
  log "安装器模式触发（install 通道）"
  if [ -f /opt/installer/install.sh ]; then
    exec bash /opt/installer/install.sh "${@:-}"
  fi
  # GW-4 占位：契约位先到，installer 本体合入后此分支自然消失
  log "占位：/opt/installer/install.sh 未挂接（installer 实装属 GW-4，本轮仅契约位）"
  exit 1
}

# ---- ① 模式判定 ----
case "${1:-}" in
  install) installer_mode "${@}" ;;
esac
[ "${INSTALLER_MODE:-0}" = "1" ] && installer_mode

# ---- ② 网关模式：9 问 env 归一（缺省对齐 questions.yaml）----
export DEPLOY_WEB_PORT="${DEPLOY_WEB_PORT:-8000}"
export DEPLOY_ENABLE_TAILSCALE="${DEPLOY_ENABLE_TAILSCALE:-1}"
export DEPLOY_TS_NODE_NAME="${DEPLOY_TS_NODE_NAME:-devbox-gw}"
export DEPLOY_ENABLE_TS_SERVE="${DEPLOY_ENABLE_TS_SERVE:-1}"
export DEPLOY_MODE="${DEPLOY_MODE:-sidecar}"
export DEPLOY_UPSTREAM_CONTAINER="${DEPLOY_UPSTREAM_CONTAINER:-devbox}"
# TS 层兼容别名（上游 common/ts 工具链与 credentials.sh 通道沿用 TS_* 注入名）
TS_AUTHKEY="${TS_AUTHKEY:-${DEPLOY_TS_AUTHKEY:-}}"
export TS_AUTHKEY
export TS_NODE_NAME="${TS_NODE_NAME:-${DEPLOY_TS_NODE_NAME}}"

# ---- TLS 自签对（GW-6 真机核销：网关不跑 devbox entrypoint.d 链，
# gw-render 固定指令 tls /var/lib/devbox/tls/{cert,key}.pem——文件指令对任意 host 生效，
# SAN 记录 LAN/TS 入口便于链路排查；已存在则不覆盖）----
TLS_DIR=/var/lib/devbox/tls
if [ ! -s "${TLS_DIR}/cert.pem" ] || [ ! -s "${TLS_DIR}/key.pem" ]; then
  mkdir -p "${TLS_DIR}"
  _san="IP:127.0.0.1,DNS:localhost"
  [ -n "${LAN_IP:-}" ] && _san="${_san},IP:${LAN_IP}"
  [ -n "${TS_IP:-}" ] && _san="${_san},IP:${TS_IP}"
  [ -n "${TS_NAME:-}" ] && _san="${_san},DNS:${TS_NAME}"
  if openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
      -keyout "${TLS_DIR}/key.pem" -out "${TLS_DIR}/cert.pem" \
      -subj "/CN=devbox" -addext "subjectAltName=${_san}" >/dev/null 2>&1; then
    chmod 600 "${TLS_DIR}/key.pem"
    log "TLS 自签对已生成：${TLS_DIR}/（SAN=${_san}）"
  else
    log "警告：TLS 自签对生成失败（openssl 缺席？）——caddy tls 指令将缺文件，按需挂载证书"
  fi
fi

# ---- ③ 渲染 supervisord 编排 ----
mkdir -p "${RUN_DIR}"
TMPL="${GW_ROOT}/supervisord.conf.tmpl"
CONF="${RUN_DIR}/supervisord.conf"
if [ ! -f "${TMPL}" ]; then
  log "FATAL：${TMPL} 缺失（镜像挂接不完整，属镜像批次缺陷）"
  exit 1
fi
if command -v envsubst >/dev/null 2>&1; then
  # 定向展开容器内消费的 7 件 DEPLOY_*（TS_AUTHKEY 属 /run 容器内临时区，随容器生命周期；
  # .env/compose 面的 secret 落盘防护属 installer 契约，见 env.tmpl 头注）
  envsubst '${DEPLOY_ENABLE_TAILSCALE} ${DEPLOY_WEB_PORT} ${DEPLOY_TS_AUTHKEY} ${DEPLOY_TS_NODE_NAME} ${DEPLOY_ENABLE_TS_SERVE} ${DEPLOY_MODE} ${DEPLOY_UPSTREAM_CONTAINER}' \
    < "${TMPL}" > "${CONF}"
else
  # gettext-base 缺席兜底：模板为 %(ENV_X)s 口径时无需展开（supervisord 原生展开）
  cp "${TMPL}" "${CONF}"
fi
log "supervisord 编排已渲染：${CONF}（mode=${DEPLOY_MODE} ts=${DEPLOY_ENABLE_TAILSCALE} port=${DEPLOY_WEB_PORT}）"

# ---- ④ Caddyfile 首渲染（GW-1 契约：产物 /run/devbox-gw/Caddyfile）----
if [ -x "${GW_ROOT}/bin/gw-render.sh" ]; then
  if "${GW_ROOT}/bin/gw-render.sh" --once; then
    log "Caddyfile 首渲染完成：${RUN_DIR}/Caddyfile"
  else
    log "警告：gw-render --once 失败（决议 §6 失败语义：不阻断启动，gw-reload 守护补渲染）"
  fi
else
  log "警告：gw-render 未随镜像就位（GW-1 契约 /opt/devbox/gw/bin/gw-render.sh），Caddyfile 留待守护补渲染"
fi

# ---- ⑤ 前台托管 ----
SUPERVISORD_BIN="/usr/bin/supervisord"
if [ ! -x "${SUPERVISORD_BIN}" ]; then
  log "FATAL：${SUPERVISORD_BIN} 缺失（镜像应安装 supervisor 包，属镜像批次缺陷）"
  exit 1
fi
log "进入 supervisord 托管（caddy + tailscaled〔ENABLE_TAILSCALE〕+ gw-render + gw-reload，决议 §5）"
exec "${SUPERVISORD_BIN}" -n -c "${CONF}"
