#!/usr/bin/env bash
# =============================================================================
# start.sh —— local 部署启动脚本（local-N 任务，分支 local）
# 文档编号：DL-003 · 版本：v1.0 · 2026-12-07 · 维护人：zeek.zhao
# 流程：source .env → 拉 GHCR 镜像（失败回落本地已有镜像并记录）→ compose up -d
#       （base + local 叠加）→ 完成提示用 ${PUBLIC_URL}（不再硬编码 :8080）
# 用法：./scripts/start.sh   （.env 缺失时自动由 detect-env.sh 从 deploy-state.yaml 渲染）
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${HERE}/../../.." && pwd)"
ENV_FILE="${HERE}/.env"

[ -f "$ENV_FILE" ] || { echo "[start] 未发现 .env，从 deploy-state.yaml 渲染 …"; bash "$HERE/scripts/detect-env.sh"; }
# shellcheck disable=SC1090
source "$ENV_FILE"

# v18：镜像唯一来源 = .env 的 DEVBOX_IMAGE（由 detect-env.sh 从 deploy-state.yaml 渲染；留空 = GHCR latest）
[ -n "${LOCAL_IMAGE_OVERRIDE:-}" ] && echo "[start] LOCAL_IMAGE_OVERRIDE 覆盖生效"

# 等待 dockerd 就绪
for i in $(seq 1 30); do
  docker info >/dev/null 2>&1 && break
  [ "$i" = 30 ] && { echo "FATAL: dockerd 未就绪" >&2; exit 1; }
  sleep 2
done

IMAGE="${DEVBOX_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}"

echo "[start] 拉取镜像 ${IMAGE} …"
if ! docker pull "$IMAGE"; then
  if docker image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "[start][WARN] GHCR 拉取失败，回落本地已有镜像（已记录，属降级行为）" >&2
  else
    echo "FATAL: 镜像拉取失败且本地无该镜像" >&2
    exit 1
  fi
fi
docker image inspect "$IMAGE" --format '[start] 镜像 digest {{index .RepoDigests 0}}' 2>/dev/null || true

echo "[start] compose up -d（base + local 叠加）"
docker compose -p devbox \
  -f "${REPO_ROOT}/solutions/devbox-dsh/docker-compose.yml" \
  -f "${HERE}/compose.local.yml" \
  --project-directory "${REPO_ROOT}/solutions/devbox-dsh" \
  --env-file "$ENV_FILE" \
  up -d

echo
echo "[start] 完成。访问入口：${PUBLIC_URL:-http://<LAN_IP>:${WEB_PORT:-8000}}/"
echo "[start] 自检：docker port devbox   # 期望 8080/tcp -> 0.0.0.0:${WEB_PORT:-8000}"

# DL-009 P2：启动成功后自动备份凭证到本地 backup/ 并推送 backup 私有仓（失败不阻断）
( sleep 20   # 等健康检查/凭证生成
  SECRETS_DIR="${SECRETS_DIR:-$(dirname "$REPO_ROOT")/.secrets}" \
    "$HERE/backup-credentials.sh" --push >/dev/null 2>&1 \
    && echo "[start] 凭证已自动备份并推送 backup 仓" \
    || echo "[start] 凭证自动备份失败（可手动重跑 develop/devbox/local/scripts/backup-credentials.sh --push）" ) &
