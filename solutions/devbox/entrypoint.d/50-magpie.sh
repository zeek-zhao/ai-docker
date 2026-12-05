#!/usr/bin/env bash
# 50-magpie.sh —— Magpie key 保障 + 面板启动封装
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

# W3-4：Magpie key 配置优先，空则随机生成并持久化（重启不变）；web/gateway 拆分，绝不共用字面量。
# Magpie 硬约束：key ≥16 字符且仅 [A-Za-z0-9._~-]，随机串取 24 位十六进制满足之。
_ensure_magpie_key() {
  _name="$1"          # magpie-web-key / magpie-gateway-key
  _varname="$2"       # 环境变量名（MAGPIE_WEB_KEY / MAGPIE_GATEWAY_KEY）
  _persist="/var/lib/devbox/$_name"
  eval "_val=\"\${${_varname}:-}\""   # 取环境变量值（set -u 安全）
  if [ -z "$_val" ] && [ -s "$_persist" ]; then
    _val="$(cat "$_persist")"
  fi
  if [ -z "$_val" ]; then
    _val="$(openssl rand -hex 12 2>/dev/null || head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-24)"
    mkdir -p /var/lib/devbox && printf '%s' "$_val" > "$_persist" && chmod 600 "$_persist"
    log "已随机生成并持久化 $_name（/var/lib/devbox/，重启不变）"
  fi
  eval "${_varname}=\"$_val\""
}

start_magpie() {
  if [ "$ENABLE_MAGPIE" = "1" ]; then
    if command -v magpie >/dev/null 2>&1; then
      mkdir -p "$RUN_DIR/magpie"
      # TD-022/O3：对外地址回落链——MAGPIE_WEB_URL 显式 > PUBLIC_URL > ts-hosts(MagicDNS) > 容器 IP > 127.0.0.1
      if [ -z "${MAGPIE_WEB_URL:-}" ]; then
        if [ -n "${PUBLIC_URL:-}" ]; then
          MAGPIE_WEB_URL="${PUBLIC_URL%/}/magpie/"
        elif [ -s "$RUN_DIR/dsh/ts-hosts" ]; then
          _mhost="$(grep -v '^100\.' "$RUN_DIR/dsh/ts-hosts" 2>/dev/null | head -1)"; [ -z "$_mhost" ] && _mhost="$(head -1 "$RUN_DIR/dsh/ts-hosts")"
          MAGPIE_WEB_URL="${SCHEME}://${_mhost}:${WEB_PORT:-8080}/magpie/"
        else
          _CIP="$(hostname -I 2>/dev/null | awk '{print $1}')"
          [ -n "$_CIP" ] && MAGPIE_WEB_URL="${SCHEME}://${_CIP}:8080/magpie/" || MAGPIE_WEB_URL="${SCHEME}://127.0.0.1:8080/magpie/"
        fi
      fi
      # W3-4：面板 key 由 _ensure_magpie_key 保证（配置优先/空则随机持久化），链接见 SERVICES.md
      # M15：去掉 --gateway——gateway 模式会禁用面板的 Agents/Sessions/Library（用户「找不到 agent」根因）；
      # 实测无 --gateway 时网关 3425 照常监听，DSH 供给链路（M11）不受影响
      runuser -u "$DEV_USER" -- env \
        HOME="/home/$DEV_USER" MAGPIE_WEB_KEY="$MAGPIE_WEB_KEY" MAGPIE_GATEWAY_KEY="$MAGPIE_GATEWAY_KEY" MAGPIE_WEB_URL="$MAGPIE_WEB_URL" \
        MAGPIE_TRUST_PROXY=1 \
        sh -c 'cd "$HOME" && exec magpie web --addr 127.0.0.1:3430 --no-open >/tmp/magpie-web.log 2>&1' &
      touch "$RUN_DIR/magpie/enabled"
      log "Magpie 已启动（面板 127.0.0.1:3430 + 网关 3425；入口 /magpie/?k=，key 见 SERVICES.md；对外 URL $MAGPIE_WEB_URL）"
    else
      log "警告：ENABLE_MAGPIE=1 但镜像内未找到 magpie 可执行，/magpie 将返回 503"
    fi
  else
    log "Magpie 未启用（ENABLE_MAGPIE=0）"
  fi
}

ensure_magpie_keys() {
_ensure_magpie_key magpie-web-key MAGPIE_WEB_KEY
_ensure_magpie_key magpie-gateway-key MAGPIE_GATEWAY_KEY
}
