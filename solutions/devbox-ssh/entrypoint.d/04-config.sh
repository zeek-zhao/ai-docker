#!/usr/bin/env bash
# =============================================================================
# 04-config.sh —— v21 唯一配置源加载（IMG-V21 · 单一配置源设计）
# 由 entrypoint.sh 顺序 source；只定义函数。
# 唯一输入：/etc/devbox/config.yaml（DEVBOX_CONFIG 可覆盖）。
# 本模块只把配置读入环境并派生运行变量；不写任何文件（写文件归 gen-all）。
# 文档编号：IMG-V21-04 · 版本：v1.0 · 2026-12-13 · 维护人：zeek.zhao
# =============================================================================
CONFIG_FILE="${DEVBOX_CONFIG:-/etc/devbox/config.yaml}"

cfg_yq() { # cfg_yq <expr> [default] —— 读标量；空/null 落 default
  local v
  v=$(yq eval "$1" "$CONFIG_FILE" 2>/dev/null || true)
  case "$v" in ""|"null") printf '%s\n' "${2-}";; *) printf '%s\n' "$v";; esac
}
cfg_hosts() { # 站点地址列表 → 逗号串
  yq eval '.network.hosts // [] | .[]' "$CONFIG_FILE" 2>/dev/null | sed '/^--$/d' | paste -sd, - || true
}

load_config() {
  if [ ! -f "$CONFIG_FILE" ]; then
    log "错误：唯一配置源 $CONFIG_FILE 不存在。"
    log "  初始化：docker run --rm -it <image> init   （本地生成交互 / 备份仓 -e CONFIG_FROM_BACKUP=repo GH_TOKEN=…）"
    exit 1
  fi
  command -v yq >/dev/null 2>&1 || { log "错误：缺 yq，无法读取配置"; exit 1; }

  # ---- 身份 ----
  CFG_NAME="$(cfg_yq '.identity.name' 'devbox')"
  # ---- 网络 ----
  WEB_PORT="$(cfg_yq '.network.web_port' '8443')"
  SSH_BIND="$(cfg_yq '.network.ssh_bind' '')"          # 空=不发布 sshd 监听口（仅容器内必要端口仍由端口面决定）
  CADDY_HOSTS="$(cfg_hosts)"                            # Caddy 多站点地址列表（空=回落 :PORT 通配）
  TLS_MODE="$(cfg_yq '.network.tls.mode' 'self-signed')"
  LAN_IP="$(cfg_yq '.network.hosts[0]' '')"                # 首个站点地址作为卡片/证书 SAN 的宿主 IP（m25715）
  # ---- 凭证（明文，备份仓为私有仓；hash 仅容器内派生） ----
  DEV_PASSWORD="$(cfg_yq '.auth.users[0].password' '')"
  DEV_SSH_PUBKEY="$(cfg_yq '.auth.users[0].ssh_pubkey' '')"
  ROOT_PASSWORD="$(cfg_yq '.auth.users[1].password' '')"
  PORTAL_PASSWORD="$(cfg_yq '.auth.portal_password' '')"
  # ---- 服务开关 ----
  SVC_FILEBROWSER="$(cfg_yq '.services.filebrowser' 'true')"
  SVC_HOMEPAGE="$(cfg_yq '.services.homepage' 'true')"
  SVC_TERMINAL="$(cfg_yq '.services.terminal' 'true')"
  SVC_PORTAL_AUTH="$(cfg_yq '.services.portal_auth' 'true')"
  VPN_ENABLED="$(cfg_yq '.services.vpn.enabled' 'false')"
  VPN_UUID="$(cfg_yq '.services.vpn.uuid' '')"
  VPN_SHARECODE="$(cfg_yq '.services.vpn.sharecode' '')"
  # ---- 备份仓（fetch/push 用；镜像内 lib/backup-lib.sh 消费） ----
  BK_REPO="$(cfg_yq '.backup.repo' '')"
  BK_BRANCH="$(cfg_yq '.backup.branch' 'main')"
  BK_PATH="$(cfg_yq '.backup.path' '')"

  # ---- 派生运行变量（与既有模块约定对齐） ----
  export DEV_PASSWORD ROOT_PASSWORD PORTAL_PASSWORD WEB_PORT CONFIG_FILE
  export ENABLE_TLS=$([ "$TLS_MODE" = "none" ] && echo 0 || echo 1)
  export ENABLE_PORTAL_AUTH=$([ "$SVC_PORTAL_AUTH" = "true" ] && echo 1 || echo 0)
  export ENABLE_VPN=$([ "$VPN_ENABLED" = "true" ] && echo 1 || echo 0)
  export VPN_UUID VPN_SHARECODE SSH_BIND CADDY_HOSTS
  log "配置已加载：$CONFIG_FILE（name=$CFG_NAME port=$WEB_PORT tls=$TLS_MODE hosts=${CADDY_HOSTS:-<通配>} vpn=$ENABLE_VPN）"
}
