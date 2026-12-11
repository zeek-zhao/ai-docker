#!/usr/bin/env bash
# 20-render.sh —— 配置渲染（render-config check/apply，来自 entrypoint-vpn.sh）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

render_config() {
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
}
