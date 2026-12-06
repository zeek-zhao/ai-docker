#!/usr/bin/env bash
# =============================================================================
# start.sh —— 本地部署外壳：等 dockerd → 拉固定 digest 镜像 → compose up（v8 迭代 I1）
#
# 用法：
#   ./scripts/start.sh                    # 先 detect-env，再拉镜像并 up
#   DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox@sha256:... ./scripts/start.sh
#   SKIP_PULL=1 ./scripts/start.sh        # 跳过拉取（已本地构建/离线）
# 固定 digest 由 DEVBOX_IMAGE 指定（默认 latest，生产建议锁 digest）。
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
LOCAL_DIR="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$LOCAL_DIR/../../.." && pwd)"
BASE_DIR="$REPO_ROOT/solutions/devbox"
OVERLAY="$LOCAL_DIR/compose.local.yml"
DOTENV="$LOCAL_DIR/.env"
DEVBOX_IMAGE="${DEVBOX_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}"

echo "[local-start] 等待 dockerd 就绪..."
_i=0
until docker info >/dev/null 2>&1; do
  _i=$((_i + 1))
  [ "$_i" -ge 30 ] && { echo "[local-start] dockerd 30s 内未就绪" >&2; exit 1; }
  sleep 1
done

if [ ! -f "$DOTENV" ]; then
  echo "[local-start] 未发现 .env，先运行 detect-env.sh"
  bash "$LOCAL_DIR/scripts/detect-env.sh"
fi

if [ "${SKIP_PULL:-0}" != "1" ]; then
  echo "[local-start] 拉取镜像 $DEVBOX_IMAGE"
  docker pull "$DEVBOX_IMAGE" || echo "[local-start] 拉取失败（离线？），尝试使用本地已有镜像" >&2
fi

cd "$BASE_DIR"
echo "[local-start] docker compose up -d（base + local 叠加）"
set -a; . "$DOTENV"; set +a
docker compose -f docker-compose.yml -f "$OVERLAY" up -d
echo "[local-start] 完成：http://$(grep -E '^PUBLIC_URL=' "$DOTENV" | cut -d= -f2- | sed 's|http://||' | cut -d: -f1):8080"
