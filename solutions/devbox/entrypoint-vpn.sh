#!/usr/bin/env bash
# 代码目录：solutions/devbox/
# 分支：deploy/workbuddy
# 用途：devbox 镜像入口（含 VPN），渲染配置后转交 entrypoint.sh 并启动 Xray
# =============================================================================
# entrypoint-vpn.sh —— DevBox 镜像入口（含 VPN）
# 所属：solutions/devbox
#
# 启动序列：
#   1) 配置渲染门禁：按 config/manifest.yaml 把 values 渲染到各目标位置
#        values 优先级：/run/wb-config/values.yaml（挂载） > /opt/devbox/config/values.default.yaml（镜像内置）
#      校验失败不阻断容器启动（Caddy 仍可用），仅 VPN/家目录配置降级。
#   2) 起 Xray（VLESS-WS :10001 主 / VLESS-XHTTP :10000 回退），写 status.json
#   3) exec /usr/local/bin/entrypoint.sh（devbox 六步序列 + Caddy 前台守护）
#
# 环境变量：
#   ENABLE_VPN=1|0        是否启用 Xray
#   WB_CONFIG_DIR         挂载的配置目录（默认 /run/wb-config）
#   DEVBOX_CONFIG_DIR     镜像内配置目录（默认 /opt/devbox/config）
#   WB_STRICT_RENDER=1    渲染失败即退出（默认 0：降级继续）
#   VLESS_UUID / VLESS_PORT / VLESS_WS_PORT  对渲染结果做最终覆盖（可选）
# =============================================================================
set -uo pipefail

RUN_DIR=/run/devbox
CFG_DIR="${WB_CONFIG_DIR:-/run/wb-config}"
IMG_CFG="${DEVBOX_CONFIG_DIR:-/opt/devbox/config}"
STRICT="${WB_STRICT_RENDER:-0}"
mkdir -p "$RUN_DIR/xray"

ENABLE_VPN="${ENABLE_VPN:-0}"   # W2-5：默认关；local/workbuddy profile 显式置 1（本地保留 VPN）
VLESS_UUID="${VLESS_UUID:-}"
VLESS_PORT="${VLESS_PORT:-10000}"
VLESS_WS_PORT="${VLESS_WS_PORT:-10001}"
XRAY_CFG=/etc/devbox/xray/config.json
RENDER=/usr/local/bin/render-config

log() { echo "[entrypoint-vpn] $*"; }

# ---------------------------------------------------------------------------
# 1) 配置渲染
# ---------------------------------------------------------------------------
VALUES=""
if [ -f "$CFG_DIR/values.yaml" ]; then
  VALUES="$CFG_DIR/values.yaml"
elif [ -f "$IMG_CFG/values.default.yaml" ]; then
  VALUES="$IMG_CFG/values.default.yaml"
fi

RENDER_OK=0
if [ -x "$RENDER" ] && [ -f "$IMG_CFG/manifest.yaml" ] && [ -n "$VALUES" ]; then
  log "渲染配置：manifest=$IMG_CFG/manifest.yaml values=$VALUES"
  if "$RENDER" --manifest "$IMG_CFG/manifest.yaml" --values "$VALUES" \
        --config-root "$IMG_CFG" --mode check; then
    if "$RENDER" --manifest "$IMG_CFG/manifest.yaml" --values "$VALUES" \
          --config-root "$IMG_CFG" --mode apply; then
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
  log "警告：渲染器或清单缺失（$RENDER / $IMG_CFG/manifest.yaml），跳过渲染"
fi

# ---------------------------------------------------------------------------
# 2) Xray
# ---------------------------------------------------------------------------
if [ "$ENABLE_VPN" = "1" ] && [ -x /usr/local/bin/xray ]; then
  if [ ! -f "$XRAY_CFG" ]; then
    log "警告：未找到 $XRAY_CFG（渲染失败且无内置默认），VPN 不可用"
    echo '{"enabled":true,"running":false,"error":"config missing"}' > "$RUN_DIR/xray/status.json"
  else
    # 环境变量最终覆盖（未设置则完全以渲染结果为准）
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
{"enabled":true,"running":true,"port":${VLESS_PORT},"wsPort":${VLESS_WS_PORT},"path":"/vless","uuid":"${UUID_NOW}","protocol":"VLESS-WS / VLESS-XHTTP"}
EOF
      log "Xray 已启动（VLESS-WS :${VLESS_WS_PORT} 主 / VLESS-XHTTP :${VLESS_PORT} 回退）"
      # W4-4：生成本地订阅三格式（tls=0、port=$WEB_PORT），失败只 warn 不影响启动
      WEB_PORT="${WEB_PORT:-8080}" bash /usr/local/share/devbox/tools/vpn-sub.sh --port "$WEB_PORT" --tls 0 >/dev/null 2>&1 \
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

# ---------------------------------------------------------------------------
# 3) 交给 devbox 原 entrypoint
# ---------------------------------------------------------------------------
exec /usr/local/bin/entrypoint.sh "$@"
