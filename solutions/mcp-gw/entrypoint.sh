#!/usr/bin/env bash
# mcp-gw 容器主入口（唯一初始化路径）：配置加载（挂载/备份仓）→ 校验 → 渲染 → supervisor 常驻
# 每次容器重建都以配置文件为唯一输入全量重初始化；凭证只存在于 YAML 与渲染产物（/run tmpfs）。
set -euo pipefail
TAG="[mcp-gw]"
YAML_FILE="${MCP_GW_CONFIG_FILE:-/run/config/mcp-gw.yaml}"
OUT_DIR="${MCP_GW_RENDER_DIR:-/run/mcp-gw/rendered}"
BACKUP_REPO="${BACKUP_REPO:-}"            # 通道 B：无挂载配置时从备份仓拉取（GH_TOKEN 或 MCP_GW_TOKEN_FILE）
TOKEN_FILE="${MCP_GW_TOKEN_FILE:-$HOME/.config/mcp-gw/backup.token}"
HERE=/opt/mcp-gw

# 0) 一次性命令模式：docker run <image> <cmd…> 直接执行用户命令（CI 摸底/调试），跳过初始化
if [[ "$#" -gt 0 ]]; then
  echo "$TAG 一次性命令模式：exec $*"
  exec "$@"
fi

echo "$TAG ── mcp-gw 启动初始化 ──"

# 1) 配置定位：挂载文件 > 备份仓拉取（容器内 fetch-legacy 迁移或 fetch 本方案快照）
if [[ ! -f "$YAML_FILE" ]]; then
  echo "$TAG 未发现挂载配置 $YAML_FILE，尝试备份仓通道（BACKUP_REPO=${BACKUP_REPO:-<默认>}）"
  mkdir -p "$(dirname "$YAML_FILE")"
  if [[ -n "${MCP_GW_MODE:-}" && "${MCP_GW_MODE}" == "legacy" ]]; then
    # 数据继承模式：从备份仓 mcp/ 拉旧 RSZ 快照 → 迁移为 v3
    bash "$HERE/tools/ops/fetch-legacy.sh" --out "$YAML_FILE.tmp" \
      && python3 "$HERE/tools/ops/init-config.py" --from-legacy --out "$YAML_FILE" "$YAML_FILE.tmp" \
      && rm -f "$YAML_FILE.tmp"
  else
    BACKUP_REPO="$BACKUP_REPO" bash "$HERE/tools/ops/fetch-config.sh" --yaml /dev/null --out "$YAML_FILE"
  fi
fi
[[ -f "$YAML_FILE" ]] || { echo "$TAG FATAL: 无可用配置（挂载 $YAML_FILE 或 BACKUP_REPO+token）" >&2; exit 2; }

# 2) 校验（唯一输入合法性门禁）
echo "$TAG 校验配置：$YAML_FILE"
bash "$HERE/tools/build/validate-config.sh" "$YAML_FILE"

# 3) 渲染（实例配置 / supervisor 编排 / Caddy 路由，全部由配置生成）
mkdir -p "$OUT_DIR"
echo "$TAG 渲染配置 → $OUT_DIR"
python3 "$HERE/tools/runtime/render-config.py" "$YAML_FILE" "$OUT_DIR"

# 4) supervisor 常驻（Caddy + N×supergateway 实例，全部按配置拉起）
echo "$TAG 启动服务（配置驱动，逐服务拉起）"
exec /usr/bin/supervisord -n -c "$HERE/tools/runtime/supervisord.conf"
