#!/usr/bin/env bash
# =============================================================================
# stop.sh —— 本地部署外壳：compose down（v8 迭代 I1）
# 用法：
#   ./scripts/stop.sh            # 停止但不删数据卷（默认）
#   REMOVE_VOLUMES=1 ./scripts/stop.sh   # 连同命名卷一并删除（谨慎：Tailstate 会丢）
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
LOCAL_DIR="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$LOCAL_DIR/../../.." && pwd)"
BASE_DIR="$REPO_ROOT/solutions/devbox"
OVERLAY="$LOCAL_DIR/compose.local.yml"
DOTENV="$LOCAL_DIR/.env"

cd "$BASE_DIR"
if [ "${REMOVE_VOLUMES:-0}" = "1" ]; then
  echo "[local-stop] compose down --volumes"
  docker compose -f docker-compose.yml -f "$OVERLAY" down --volumes
else
  echo "[local-stop] compose down（保留数据卷）"
  docker compose -f docker-compose.yml -f "$OVERLAY" down
fi
echo "[local-stop] 完成"
