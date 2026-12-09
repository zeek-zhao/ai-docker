#!/usr/bin/env bash
# 05-vpn.sh —— 渲染配置 + Xray（原 entrypoint-vpn.sh，合并入口）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

RUN_DIR=/run/devbox
CFG_DIR="${WB_CONFIG_DIR:-/run/wb-config}"
IMG_CFG="${DEVBOX_CONFIG_DIR:-/opt/devbox/config}"
STRICT="${WB_STRICT_RENDER:-0}"
mkdir -p "$RUN_DIR/xray"

ENABLE_VPN="${ENABLE_VPN:-0}"   # W2-5：默认关；local/workbuddy profile 显式置 1（本地保留 VPN）
# v8 R1：UUID 走凭证库按场景确保（values.yaml/render 优先，缺则持久化复用或按场景生成）。
# 注意：仅当 VPN 启用且渲染出的 config.json 也缺 id 时才需要兜底生成，避免覆盖渲染值。
# set -u 下必须先安全初始化（否则下方 [ -n "$VLESS_UUID" ] 会 unbound 退出）
VLESS_UUID="${VLESS_UUID:-}"
VLESS_PORT="${VLESS_PORT:-10000}"
VLESS_WS_PORT="${VLESS_WS_PORT:-10001}"
XRAY_CFG=/etc/devbox/xray/config.json
RENDER=/usr/local/bin/render-config

start_vpn() {
  render_config
# ---------------------------------------------------------------------------
# 2) Xray
# ---------------------------------------------------------------------------
if [ "$ENABLE_VPN" = "1" ] && [ -x /usr/local/bin/xray ]; then
  if [ ! -f "$XRAY_CFG" ]; then
    log "警告：未找到 $XRAY_CFG（渲染失败且无内置默认），VPN 不可用"
    echo '{"enabled":true,"running":false,"error":"config missing"}' > "$RUN_DIR/xray/status.json"
  else
    # 环境变量最终覆盖（未设置则完全以渲染结果为准）
    # v8 R1：从渲染结果取 id 作为显式值交给凭证库；workbuddy 缺则自动生成+持久化，
    # local 询问/随机；已持久化则复用（幂等，重启不变）。再以凭证库最终值覆盖 config.json。
    _rendered_uuid="$(grep -o '"id": *"[^"]*"' "$XRAY_CFG" | head -1 | sed 's/.*"\([^"]*\)"$/\1/' || true)"
    case "$_rendered_uuid" in
      ''|'<VLESS_UUID>'|'00000000-0000-0000-0000-000000000000') _rendered_uuid="" ;;
    esac
    [ -n "$VLESS_UUID" ] && _rendered_uuid="$VLESS_UUID"
    VLESS_UUID="$(ensure_credential 'vless-uuid' uuid "$_rendered_uuid" 'vpn.uuid（VLESS 身份）')"
    sed -i "s|\"id\": \"[^\"]*\"|\"id\": \"${VLESS_UUID}\"|g" "$XRAY_CFG"
    sed -i "s|\"port\": 10000|\"port\": ${VLESS_PORT}|g; s|\"port\": 10001|\"port\": ${VLESS_WS_PORT}|g" "$XRAY_CFG"

    cp -f "$XRAY_CFG" "$RUN_DIR/xray/config.json" 2>/dev/null || true

    if /usr/local/bin/xray run -config "$XRAY_CFG" -test >/dev/null 2>&1; then
      /usr/local/bin/xray run -config "$XRAY_CFG" >>"$RUN_DIR/xray/xray.log" 2>&1 &
      echo $! > "$RUN_DIR/xray/xray.pid"
      UUID_NOW="$(grep -o '"id": *"[^"]*"' "$XRAY_CFG" | head -1 | sed 's/.*"\([^"]*\)"$/\1/' || true)"
      cat > "$RUN_DIR/xray/status.json" <<EOF
{"enabled":true,"running":true,"port":${VLESS_PORT},"wsPort":${VLESS_WS_PORT},"path":"/vless","uuid":"${UUID_NOW}","protocol":"VLESS-WS / VLESS-XHTTP"}
EOF
      log "Xray 已启动（VLESS-WS :${VLESS_WS_PORT} 主 / VLESS-XHTTP :${VLESS_PORT} 回退）"
      # W4-4：生成本地订阅三格式（tls=0、port=$WEB_PORT），失败只 warn 不影响启动
      WEB_PORT="${WEB_PORT:-8000}" bash /usr/local/share/devbox/tools/runtime/vpn-sub.sh --port "$WEB_PORT" --tls 0 >/dev/null 2>&1 \
        || log "警告：本地 VPN 订阅生成失败（vpn-sub.sh），不影响 Xray 运行"
    else
      log "错误：Xray 配置校验失败，VPN 不可用"
      echo '{"enabled":true,"running":false,"error":"config invalid"}' > "$RUN_DIR/xray/status.json"
    fi
  fi
else
  log "VPN 未启用（ENABLE_VPN=${ENABLE_VPN}）"
  echo '{"enabled":false,"running":false}' > "$RUN_DIR/xray/status.json"
fi
}
