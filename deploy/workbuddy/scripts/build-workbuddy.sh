#!/usr/bin/env bash
# =============================================================================
# build-workbuddy.sh —— 构建 WorkBuddy 部署镜像（devbox + VPN）并管理 DSH 版本 tag
# 分支：deploy/workbuddy
#
# 说明：镜像定义已合并到 solutions/devbox/Dockerfile（唯一 Dockerfile）。
#       本脚本用 --target deploy 基于已发布基座叠加 VPN，秒级出镜像。
#       若要连基座一起从源码构建（含 DSH/工具链），用：
#         (cd ../../solutions/devbox && TARGET=final TAG=workbuddy:latest ./scripts/build.sh)
#
# M33 tag 规则（DSH 版本可追溯）：
#   1) 构建期解析 DSH latest → 具体版本 V（如 0.2.2-rc.5），作为 --build-arg DSH_VERSION=V
#   2) 每次构建打三个 tag：workbuddy:dsh-V-YYYYMMDD-HHMM + workbuddy:dsh-V + workbuddy:latest
#      · dsh-V-时间戳：区分同一 DSH 版本的多次构建
#      · dsh-V       ：该 DSH 版本的最新构建（滚动）
#      · latest      ：全局最新
#   3) 按 DSH 版本分组，每个 dsh-V 只保留最近 KEEP(默认3) 个「时间戳 tag」，更早的删除
#   4) 构建清单写入 /run/devbox/workbuddy-builds.log（tag / 时间 / digest / DSH 版本）
# 用法：./scripts/build-workbuddy.sh [--no-cache ...]  （额外参数透传 docker build）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
WORKBUDDY_DIR="$(pwd)"
DEVBOX_DIR="$WORKBUDDY_DIR/../../solutions/devbox"

IMAGE="${WB_IMAGE:-workbuddy}"
KEEP="${WB_KEEP:-3}"
STAMP="$(date +%Y%m%d-%H%M)"
LATEST_TAG="${IMAGE}:latest"
DOCKERFILE="$DEVBOX_DIR/Dockerfile"
CONTEXT="$DEVBOX_DIR"
TARGET="${WB_TARGET:-deploy}"
LOG_FILE="${WB_BUILD_LOG:-/run/devbox/workbuddy-builds.log}"
NPM_REGISTRY="${NPM_REGISTRY:-https://registry.npmmirror.com}"

# 0) 解析 DSH latest → 具体版本（可用 DSH_VERSION 覆盖，如 pinned 构建）
if [ -n "${DSH_VERSION:-}" ] && [ "${DSH_VERSION}" != "latest" ]; then
  DSH_RESOLVED="${DSH_VERSION}"
else
  DSH_RESOLVED="$(docker run --rm "node:lts-bookworm-slim" \
    sh -c "npm view '@deepseek-ai/dsh@latest' version --registry=${NPM_REGISTRY}" 2>/dev/null | tail -1 | tr -d '\"')"
  [ -n "$DSH_RESOLVED" ] || { echo "[build] 无法解析 DSH latest 版本" >&2; exit 1; }
fi
# sanitize：版本号中的 / 等字符替换为 -，避免非法 tag
DSH_SLUG="$(printf '%s' "$DSH_RESOLVED" | tr '/ ' '--')"
STAMP_TAG="${IMAGE}:dsh-${DSH_SLUG}-${STAMP}"
VERSION_TAG="${IMAGE}:dsh-${DSH_SLUG}"

echo "[build] stamp=${STAMP} dsh=${DSH_RESOLVED} tags=${STAMP_TAG}, ${VERSION_TAG}, ${LATEST_TAG} keep=${KEEP} target=${TARGET}"

# 1) 先产出 render-config 静态二进制（Dockerfile 的 VPN 叠加段会 COPY 它）
if [ ! -x "$DEVBOX_DIR/scripts/render-config/bin/render-config" ] || [ "${WB_REBUILD_RENDER:-0}" = "1" ]; then
  echo "[build] 构建 render-config"
  ( cd "$DEVBOX_DIR" && ./scripts/build-render.sh )
fi

# 2) 构建（dsh 版本 tag + 版本滚动 tag + latest），并写入 LABEL + 版本 build-arg
docker build -f "$DOCKERFILE" --target "$TARGET" \
  --build-arg DSH_VERSION="${DSH_RESOLVED}" \
  --label dsh.version="${DSH_RESOLVED}" \
  --label org.opencontainers.image.title="workbuddy devbox" \
  -t "$STAMP_TAG" -t "$VERSION_TAG" -t "$LATEST_TAG" "$@" "$CONTEXT"

# 3) 记录构建清单
DIGEST="$(docker image inspect "$STAMP_TAG" --format '{{.Id}}' 2>/dev/null | cut -c1-19 || true)"
mkdir -p "$(dirname "$LOG_FILE")"
printf '%s  %s  dsh=%s  %s\n' "$(date '+%F %T %Z')" "$STAMP_TAG" "$DSH_RESOLVED" "$DIGEST" >> "$LOG_FILE"

# 4) 同一 DSH 版本分组，只保留最近 KEEP 个时间戳 tag
mapfile -t dsh_stamps < <(docker images "$IMAGE" --format '{{.Tag}}' \
  | grep -E "^dsh-${DSH_SLUG}-[0-9]{8}-[0-9]{4}$" | sort -r)
if [ "${#dsh_stamps[@]}" -gt "$KEEP" ]; then
  for old in "${dsh_stamps[@]:$KEEP}"; do
    echo "[build] 删除过期 tag: ${IMAGE}:${old}"
    docker rmi "${IMAGE}:${old}" >/dev/null 2>&1 || true
  done
fi

echo "[build] 完成。当前 DSH=${DSH_RESOLVED} 的时间戳 tag:"
docker images "$IMAGE" --format '{{.Tag}}\t{{.ID}}\t{{.CreatedSince}}' \
  | grep -E "^dsh-${DSH_SLUG}-[0-9]{8}-[0-9]{4}|^dsh-${DSH_SLUG}$|^latest" | sort -r || true
echo "[build] latest -> $(docker image inspect "$LATEST_TAG" --format '{{.Id}}' 2>/dev/null | cut -c1-19)"
echo "[build] 镜像 versions.json -> $(docker run --rm "$LATEST_TAG" cat /opt/devbox/versions.json 2>/dev/null || echo '（deploy 阶段继承基座，见基座镜像）')"
