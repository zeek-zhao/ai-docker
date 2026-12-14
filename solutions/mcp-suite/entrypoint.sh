#!/usr/bin/env bash
# mcp-suite 容器主入口：渲染（YAML 唯一数据源 → 实例配置/进程编排/路由）→ supervisor 常驻
# 契约：凭证只存在于 YAML 与渲染产物（tmpfs /run/mcp-suite/rendered），不落其他盘面。
set -euo pipefail
TAG="[mcp-suite]"
YAML_FILE="${MCP_SUITE_CONFIG_FILE:-/run/mcp-suite/mcp-suite.yaml}"
OUT_DIR="${MCP_SUITE_RENDER_DIR:-/run/mcp-suite/rendered}"

if [[ ! -f "$YAML_FILE" ]]; then
  echo "$TAG 缺少统一配置 $YAML_FILE（compose 挂载或 MCP_SUITE_CONFIG_FILE 指定）" >&2
  exit 2
fi

echo "$TAG 渲染配置：$YAML_FILE → $OUT_DIR"
python3 /opt/mcp-suite/tools/render-config.py "$YAML_FILE" "$OUT_DIR"

echo "$TAG 启动 supervisor（Caddy + N×supergateway 实例）"
exec /usr/bin/supervisord -n -c /opt/mcp-suite/tools/supervisord.conf
