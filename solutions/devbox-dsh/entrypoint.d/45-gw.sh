#!/usr/bin/env bash
# 45-gw.sh —— Magpie 网关（magpie-gw 栈）接入保障（v20 · E4 D2）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# 函数名保持 ensure_magpie_keys/start_magpie（基线 entrypoint.sh main() 固定调用点，
# 基线桩 50-magpie.sh 为 no-op；devbox-dsh 层以本文件覆盖提供真身）。
# shellcheck source=/dev/null
#
# v20 变更（D2）：内嵌 magpie 容器移除，面板/网关改走 magpie-gw 独立栈——
#   · 远端模式（MAGPIE_GW_URL 非 127.0.0.1:3425）：
#       网关 usage key 来自 kit values（MAGPIE_GW_USAGE_KEY → MAGPIE_GATEWAY_KEY），
#       本地凭证库不再铸造（远端 key 不归本栈管辖）；
#       start_magpie 探测 ${MAGPIE_PANEL_BASE}/magpie/（https，-k 跳过自签校验）。
#   · 兼容模式（MAGPIE_GW_URL 为空/回环）：维持共享 netns 内嵌 magpie 旧路径
#       （凭证库 key 保障 + 127.0.0.1:3430 探测），供存量部署平滑过渡。
#   · enabled 标记语义不变：探测成功放行 Caddy /magpie 路由；失败 503 兜底只告警。

# v8 R1：兼容模式 key 保障（web/gateway 拆分，绝不共用字面量）——远端模式跳过铸造。
_ensure_magpie_key() {
  _name="$1"          # magpie-web-key / magpie-gateway-key
  _varname="$2"       # 环境变量名（MAGPIE_WEB_KEY / MAGPIE_GATEWAY_KEY）
  eval "_val=\"\${${_varname}:-}\""   # 取环境变量值（set -u 安全）
  _val="$(ensure_credential "$_name" gatewaykey "$_val" "$_name（Magpie key）")"
  eval "${_varname}=\"$_val\""
}

MAGPIE_GW_URL="${MAGPIE_GW_URL:-http://127.0.0.1:3425}"       # DSH provider 网关 API 基址
MAGPIE_PANEL_BASE="${MAGPIE_PANEL_BASE:-https://127.0.0.1:8000}" # Caddy /magpie、/console 上游

_is_gw_mode() {
  case "$MAGPIE_GW_URL" in
    ""|http://127.0.0.1:3425|http://localhost:3425) return 1 ;;
    *) return 0 ;;
  esac
}

ensure_magpie_keys() {
  if _is_gw_mode; then
    if [ -z "${MAGPIE_GATEWAY_KEY:-}" ]; then
      log "警告：网关 usage key（MAGPIE_GW_USAGE_KEY）未配置——DSH provider 将无法通过网关鉴权（待 kit values 补齐）"
    else
      log "网关模式：usage key 由 kit values 提供（不落本地凭证库）"
    fi
    return 0
  fi
  # 兼容模式：web/gateway 拆分 key（配置优先 → 持久化复用 → 按场景生成）
  _ensure_magpie_key magpie-web-key MAGPIE_WEB_KEY
  _ensure_magpie_key magpie-gateway-key MAGPIE_GATEWAY_KEY
}

start_magpie() {
  if [ "${ENABLE_MAGPIE:-1}" != "1" ]; then
    rm -f "$RUN_DIR/magpie/enabled"
    log "Magpie 面板路由已关闭（ENABLE_MAGPIE=0）"
    return 0
  fi
  mkdir -p "$RUN_DIR/magpie"
  if _is_gw_mode; then
    log "网关模式（v20 D2）：探测 magpie-gw 面板 ${MAGPIE_PANEL_BASE}/magpie/（≤60s）"
    _probe_url="${MAGPIE_PANEL_BASE%/}/magpie/"
    _ok=0
    for _i in $(seq 1 30); do
      _code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 3 "$_probe_url" 2>/dev/null || true)"
      [ -n "$_code" ] && [ "$_code" != "000" ] && { _ok=1; break; }
      sleep 2
    done
    if [ "$_ok" = "1" ]; then
      touch "$RUN_DIR/magpie/enabled"
      log "magpie-gw 就绪（面板 $_probe_url · 网关 API $MAGPIE_GW_URL/v1 · 入口 /magpie/）"
    else
      rm -f "$RUN_DIR/magpie/enabled"
      log "警告：magpie-gw 不可达（$_probe_url HTTP=${_code:-000}）——/magpie 保持 503，DSH 网关对话不可用（不阻塞核心服务）"
    fi
    return 0
  fi
  # 兼容模式：共享 netns 内嵌 magpie（127.0.0.1:3430）
  log "兼容模式：等待内嵌 magpie 127.0.0.1:3430 就绪（≤60s）"
  _ok=0
  for _i in $(seq 1 30); do
    _code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "http://127.0.0.1:3430/" 2>/dev/null || true)"
    [ -n "$_code" ] && [ "$_code" != "000" ] && { _ok=1; break; }
    sleep 2
  done
  if [ "$_ok" = "1" ]; then
    touch "$RUN_DIR/magpie/enabled"
    log "Magpie 容器就绪（面板 127.0.0.1:3430 + 网关 3425；入口 /magpie/?k=，key 见 SERVICES.md）"
  else
    rm -f "$RUN_DIR/magpie/enabled"
    log "警告：内嵌 magpie 不可达——/magpie 保持 503（不阻塞核心服务）"
  fi
}
