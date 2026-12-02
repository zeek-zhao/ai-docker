#!/usr/bin/env bash
# =============================================================================
# build-workbuddy.sh —— 构建 WorkBuddy 部署镜像（devbox + VPN）并管理时间戳 tag
# 分支：deploy/workbuddy
#
# 说明：镜像定义已合并到 solutions/devbox/Dockerfile（唯一 Dockerfile）。
#       本脚本用 --target deploy 基于已发布基座叠加 VPN，秒级出镜像。
#       若要连基座一起从源码构建（含全部工具链），用：
#         (cd ../../solutions/devbox && TARGET=final TAG=workbuddy:latest ./scripts/build.sh)
#
# 规则：
#   1) 每次构建打两个 tag：workbuddy:YYYYMMDD-HHMM（精确到分）+ workbuddy:latest
#   2) 只保留最近 3 个时间戳 tag，更早的自动删除（latest 始终指向本次最新）
#   3) 构建清单写入 /run/devbox/workbuddy-builds.log（镜像 tag / 时间 / digest）
# 用法：./scripts/build-workbuddy.sh [--no-cache ...]  （额外参数透传 docker build）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
WORKBUDDY_DIR="$(pwd)"
DEVBOX_DIR="$WORKBUDDY_DIR/../../solutions/devbox"

IMAGE="${WB_IMAGE:-workbuddy}"
KEEP="${WB_KEEP:-3}"
STAMP="$(date +%Y%m%d-%H%M)"          # 年月日-时分，如 20261202-1745
STAMP_TAG="${IMAGE}:${STAMP}"
LATEST_TAG="${IMAGE}:latest"
DOCKERFILE="$DEVBOX_DIR/Dockerfile"
CONTEXT="$DEVBOX_DIR"
TARGET="${WB_TARGET:-deploy}"
LOG_FILE="${WB_BUILD_LOG:-/run/devbox/workbuddy-builds.log}"

echo "[build] stamp=${STAMP} tags=${STAMP_TAG}, ${LATEST_TAG} keep=${KEEP} target=${TARGET}"

# 0) 先产出 render-config 静态二进制（Dockerfile 的 VPN 叠加段会 COPY 它）
if [ ! -x "$DEVBOX_DIR/scripts/render-config/bin/render-config" ] || [ "${WB_REBUILD_RENDER:-0}" = "1" ]; then
  echo "[build] 构建 render-config"
  ( cd "$DEVBOX_DIR" && ./scripts/build-render.sh )
fi

# 1) 构建（时间戳 tag + latest 指向本次）
docker build -f "$DOCKERFILE" --target "$TARGET" -t "$STAMP_TAG" -t "$LATEST_TAG" "$@" "$CONTEXT"

# 2) 记录构建清单
DIGEST="$(docker image inspect "$STAMP_TAG" --format '{{.Id}}' 2>/dev/null | cut -c1-19 || true)"
mkdir -p "$(dirname "$LOG_FILE")"
printf '%s  %s  %s\n' "$(date '+%F %T %Z')" "$STAMP_TAG" "$DIGEST" >> "$LOG_FILE"

# 3) 保留最近 KEEP 个时间戳 tag（按 tag 名倒序=时间倒序），删除更早的
mapfile -t stamp_tags < <(docker images "$IMAGE" --format '{{.Tag}}' | grep -E '^[0-9]{8}-[0-9]{4}$' | sort -r)
if [ "${#stamp_tags[@]}" -gt "$KEEP" ]; then
  for old in "${stamp_tags[@]:$KEEP}"; do
    echo "[build] 删除过期 tag: ${IMAGE}:${old}"
    docker rmi "${IMAGE}:${old}" >/dev/null 2>&1 || true
  done
fi

echo "[build] 完成。当前时间戳 tag:"
docker images "$IMAGE" --format '{{.Tag}}\t{{.ID}}\t{{.CreatedSince}}' | grep -E '^[0-9]{8}-[0-9]{4}|^latest' | sort -r || true
echo "[build] latest -> $(docker image inspect "$LATEST_TAG" --format '{{.Id}}' 2>/dev/null | cut -c1-19)"
