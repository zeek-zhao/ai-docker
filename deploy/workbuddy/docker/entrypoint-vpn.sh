#!/usr/bin/env bash
# =============================================================================
# entrypoint-vpn.sh —— workbuddy 增量镜像入口：先起 Xray，再交给原 devbox entrypoint
# 分支：deploy/workbuddy
# 职责：
#   1) 按环境变量渲染 Xray 配置（VLESS_UUID / VLESS_PATH / VLESS_PORT 可覆盖）
#   2) 后台拉起 Xray（VLESS-XHTTP），写状态文件供导航页/监控读取
#   3) exec 原 /usr/local/bin/entrypoint.sh（devbox 六步序列 + Caddy 前台守护）
# =============================================================================
set -euo pipefail

RUN_DIR=/run/devbox
mkdir -p "$RUN_DIR/xray"

ENABLE_VPN="${ENABLE_VPN:-1}"
VLESS_UUID="${VLESS_UUID:-447097c3-f570-4477-a5d9-04a9e2efc1fe}"
VLESS_PATH="${VLESS_PATH:-/vless}"
VLESS_PORT="${VLESS_PORT:-10000}"
VLESS_WS_PORT="${VLESS_WS_PORT:-10001}"
XRAY_CFG="$RUN_DIR/xray/config.json"

if [ "$ENABLE_VPN" = "1" ] && [ -x /usr/local/bin/xray ]; then
  # 从镜像内模板渲染：用 env 覆盖 UUID/path/port（无 jq 依赖，用 sed）
  # 模板含两个 inbound：WS(:10001, 主) 与 XHTTP(:10000, 兼容回退)。
  sed -e "s|447097c3-f570-4477-a5d9-04a9e2efc1fe|${VLESS_UUID}|g" \
      -e "s|\"path\": \"/vless\"|\"path\": \"${VLESS_PATH}\"|g" \
      -e "s|\"port\": 10000|\"port\": ${VLESS_PORT}|g" \
      -e "s|\"port\": 10001|\"port\": ${VLESS_WS_PORT}|g" \
      /etc/devbox/xray/config.json > "$XRAY_CFG"

  # 校验配置（xray 支持 -test）
  if /usr/local/bin/xray run -config "$XRAY_CFG" -test >/dev/null 2>&1; then
    /usr/local/bin/xray run -config "$XRAY_CFG" >>"$RUN_DIR/xray/xray.log" 2>&1 &
    echo $! > "$RUN_DIR/xray/xray.pid"
    cat > "$RUN_DIR/xray/status.json" <<EOF
{"enabled":true,"running":true,"port":${VLESS_PORT},"wsPort":${VLESS_WS_PORT},"path":"${VLESS_PATH}","uuid":"${VLESS_UUID}","protocol":"VLESS-WS / VLESS-XHTTP"}
EOF
    echo "[entrypoint-vpn] Xray 已启动 (VLESS-WS :${VLESS_WS_PORT} 主 / VLESS-XHTTP :${VLESS_PORT} 兼容, path=${VLESS_PATH}, uuid=${VLESS_UUID})"
  else
    echo "[entrypoint-vpn] 警告：Xray 配置校验失败，VPN 不可用" >&2
    cat > "$RUN_DIR/xray/status.json" <<EOF
{"enabled":true,"running":false,"port":${VLESS_PORT},"wsPort":${VLESS_WS_PORT},"path":"${VLESS_PATH}","error":"config invalid"}
EOF
  fi
else
  echo "[entrypoint-vpn] VPN 未启用 (ENABLE_VPN=${ENABLE_VPN})"
  echo '{"enabled":false,"running":false}' > "$RUN_DIR/xray/status.json"
fi

# 交给原 devbox entrypoint（Caddy 前台守护，Xray 随容器生命周期）
exec /usr/local/bin/entrypoint.sh "$@"
