#!/usr/bin/env bash
# =============================================================================
# entrypoint-vpn.sh —— WorkBuddy 镜像入口
# 分支：deploy/workbuddy
#
# 启动序列：
#   1) 配置渲染门禁：/run/wb-config 存在时，render-config --mode check 校验，
#      通过后 --mode apply 按 manifest 落位（目标路径/权限/归属全部来自清单）。
#      渲染失败不阻断容器启动（Caddy 仍可用），仅 VPN/门户相关配置降级。
#   2) 起 Xray（VLESS-WS :10001 主 / VLESS-XHTTP :10000 回退），写 status.json。
#   3) exec /usr/local/bin/entrypoint.sh（devbox 六步序列 + Caddy 前台守护）。
#
# 环境变量：
#   ENABLE_VPN=1|0        是否启用 Xray
#   WB_CONFIG_DIR         配置挂载目录（默认 /run/wb-config）
#   WB_STRICT_RENDER=1    渲染失败即退出（默认 0：降级继续）
#   VLESS_UUID/_PATH/_PORT/_WS_PORT  对渲染结果做最终覆盖（可选）
# =============================================================================
set -uo pipefail

RUN_DIR=/run/devbox
CFG_DIR="${WB_CONFIG_DIR:-/run/wb-config}"
STRICT="${WB_STRICT_RENDER:-0}"
mkdir -p "$RUN_DIR/xray"

ENABLE_VPN="${ENABLE_VPN:-1}"
VLESS_UUID="${VLESS_UUID:-}"
VLESS_PATH="${VLESS_PATH:-/vless}"
VLESS_PORT="${VLESS_PORT:-10000}"
VLESS_WS_PORT="${VLESS_WS_PORT:-10001}"
XRAY_CFG=/etc/devbox/xray/config.json

log() { echo "[entrypoint-vpn] $*"; }

# ---------------------------------------------------------------------------
# 1) 配置渲染
# ---------------------------------------------------------------------------
RENDER_OK=0
if [ -x /usr/local/bin/render-config ] && [ -f "$CFG_DIR/manifest.yaml" ] && [ -f "$CFG_DIR/values.yaml" ]; then
  log "检测到配置目录 $CFG_DIR，开始校验与渲染"
  if /usr/local/bin/render-config \
        --manifest "$CFG_DIR/manifest.yaml" \
        --values   "$CFG_DIR/values.yaml" \
        --config-root "$CFG_DIR" \
        --mode check; then
    if /usr/local/bin/render-config \
          --manifest "$CFG_DIR/manifest.yaml" \
          --values   "$CFG_DIR/values.yaml" \
          --config-root "$CFG_DIR" \
          --mode apply; then
      RENDER_OK=1
      log "配置渲染完成"
    else
      log "错误：配置渲染失败（apply）"
    fi
  else
    log "错误：配置校验未通过（check）"
  fi
  if [ "$RENDER_OK" != "1" ] && [ "$STRICT" = "1" ]; then
    log "WB_STRICT_RENDER=1，渲染失败即退出"
    exit 1
  fi
else
  log "未挂载配置目录（$CFG_DIR 缺少 manifest.yaml/values.yaml），跳过渲染，沿用镜像内配置"
fi

# ---------------------------------------------------------------------------
# 2) Xray
# ---------------------------------------------------------------------------
if [ "$ENABLE_VPN" = "1" ] && [ -x /usr/local/bin/xray ]; then
  if [ ! -f "$XRAY_CFG" ]; then
    log "警告：未找到 $XRAY_CFG（未挂载配置且镜像无内置模板），VPN 不可用"
    echo '{"enabled":true,"running":false,"error":"config missing"}' > "$RUN_DIR/xray/status.json"
  else
    # 环境变量最终覆盖（可选，未设置则完全以渲染结果为准）
    # 说明：传输路径以 values.yaml 为准（vpn.path）；此处只允许覆盖 UUID 与端口。
    if [ -n "$VLESS_UUID" ]; then
      sed -i "s|\"id\": \"[^\"]*\"|\"id\": \"${VLESS_UUID}\"|g" "$XRAY_CFG"
    fi
    sed -i "s|\"port\": 10000|\"port\": ${VLESS_PORT}|g; s|\"port\": 10001|\"port\": ${VLESS_WS_PORT}|g" "$XRAY_CFG"

    cp -f "$XRAY_CFG" "$RUN_DIR/xray/config.json" 2>/dev/null || true

    if /usr/local/bin/xray run -config "$XRAY_CFG" -test >/dev/null 2>&1; then
      /usr/local/bin/xray run -config "$XRAY_CFG" >>"$RUN_DIR/xray/xray.log" 2>&1 &
      echo $! > "$RUN_DIR/xray/xray.pid"
      UUID_NOW="$(grep -o '"id": *"[^"]*"' "$XRAY_CFG" | head -1 | sed 's/.*"\([^"]*\)"$/\1/')"
      cat > "$RUN_DIR/xray/status.json" <<EOF
{"enabled":true,"running":true,"port":${VLESS_PORT},"wsPort":${VLESS_WS_PORT},"path":"${VLESS_PATH}","uuid":"${UUID_NOW}","protocol":"VLESS-WS / VLESS-XHTTP"}
EOF
      log "Xray 已启动（VLESS-WS :${VLESS_WS_PORT} 主 / VLESS-XHTTP :${VLESS_PORT} 回退）"
    else
      log "错误：Xray 配置校验失败，VPN 不可用"
      echo '{"enabled":true,"running":false,"error":"config invalid"}' > "$RUN_DIR/xray/status.json"
    fi
  fi
else
  log "VPN 未启用（ENABLE_VPN=${ENABLE_VPN}）"
  echo '{"enabled":false,"running":false}' > "$RUN_DIR/xray/status.json"
fi

# ---------------------------------------------------------------------------
# 3) 交给 devbox 原 entrypoint
# ---------------------------------------------------------------------------
exec /usr/local/bin/entrypoint.sh "$@"
