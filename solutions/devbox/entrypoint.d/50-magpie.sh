#!/usr/bin/env bash
# 50-magpie.sh —— Magpie key 保障 + 独立容器就绪探测（v14 sidecar 架构 · RF D5/D6/D8）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null
#
# v14 变更：devbox 不再内置/启动 magpie 进程（二进制已剥离）——Magpie 运行在
# magpie 容器（bridge devbox-net，服务名 magpie:3430/3425）。本模块职责：
#   · key 保障不变（web/gateway 拆分，配置优先/持久化/随机生成）——key 经 compose
#     env 透传给 magpie 容器，DSH 供给链（60-dsh）继续使用 MAGPIE_GATEWAY_KEY；
#   · start_magpie() → 探测 magpie:3430 可达（≤60s）后置 enabled 标记放行 Caddy
#     /magpie 路由；不可达则不放行（Caddy 503 兜底），只告警不阻塞。

# v8 R1：Magpie key 分场景生成，共用凭证库（web/gateway 拆分，绝不共用字面量）。
# 配置优先 → 持久化复用 → 按场景生成；workbuddy 生成后落 /var/lib/devbox/*-key（库自动持久化，纳入备份）。
# Magpie 硬约束：key ≥16 字符且仅 [A-Za-z0-9._~-]，24 位十六进制满足之。
_ensure_magpie_key() {
  _name="$1"          # magpie-web-key / magpie-gateway-key
  _varname="$2"       # 环境变量名（MAGPIE_WEB_KEY / MAGPIE_GATEWAY_KEY）
  eval "_val=\"\${${_varname}:-}\""   # 取环境变量值（set -u 安全）
  _val="$(ensure_credential "$_name" gatewaykey "$_val" "$_name（Magpie key）")"
  eval "${_varname}=\"$_val\""
}

MAGPIE_SVC="${MAGPIE_SVC:-magpie}"   # bridge 服务名（compose devbox-net）

start_magpie() {
  if [ "$ENABLE_MAGPIE" = "1" ]; then
    mkdir -p "$RUN_DIR/magpie"
    log "Magpie：独立容器模式——等待 ${MAGPIE_SVC}:3430 就绪（≤60s）"
    _ok=0
    for _i in $(seq 1 30); do
      _code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "http://${MAGPIE_SVC}:3430/" 2>/dev/null || true)"
      [ -n "$_code" ] && [ "$_code" != "000" ] && { _ok=1; break; }
      sleep 2
    done
    if [ "$_ok" = "1" ]; then
      touch "$RUN_DIR/magpie/enabled"
      log "Magpie 容器就绪（面板 ${MAGPIE_SVC}:3430 + 网关 3425；入口 /magpie/?k=，key 见 SERVICES.md）"
    else
      rm -f "$RUN_DIR/magpie/enabled"
      log "警告：60s 内 Magpie 容器不可达（${MAGPIE_SVC}:3430），/magpie 保持 503；DSH 供给链路可能失败"
    fi
  else
    rm -f "$RUN_DIR/magpie/enabled"
    log "Magpie 路由未启用（ENABLE_MAGPIE=0）；magpie 容器仍随编排运行"
  fi
}

ensure_magpie_keys() {
_ensure_magpie_key magpie-web-key MAGPIE_WEB_KEY
_ensure_magpie_key magpie-gateway-key MAGPIE_GATEWAY_KEY
}
