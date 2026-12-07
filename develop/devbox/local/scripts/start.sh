#!/usr/bin/env bash
# =============================================================================
# start.sh —— local 部署启动脚本（local-N 任务，分支 local）
# 文档编号：DL-003 · 版本：v1.0 · 2026-12-07 · 维护人：zeek.zhao
# 流程：source .env → 拉 GHCR 镜像（失败回落本地已有镜像并记录）→ compose up -d
#       （base + local 叠加）→ 完成提示用 ${PUBLIC_URL}（不再硬编码 :8080）
# 用法：./scripts/start.sh   （.env 缺失时自动由 detect-env.sh 从 config.yaml 渲染）
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${HERE}/../../.." && pwd)"
ENV_FILE="${HERE}/.env"

[ -f "$ENV_FILE" ] || { echo "[start] 未发现 .env，从 config.yaml 渲染 …"; bash "$HERE/scripts/detect-env.sh"; }
# shellcheck disable=SC1090
source "$ENV_FILE"

# DL-010：镜像可经 config.yaml deploy.image 覆盖（留空 = GHCR 默认）
CFG_IMAGE="$(awk '/^deploy:/{f=1;next} f && /^[^[:space:]#]/{f=0} f && /^[[:space:]]+image:/{sub(/^[[:space:]]+image:[[:space:]]*/,"");sub(/[[:space:]]*#.*$/,"");gsub(/["'\'']/,"");print;exit}' "$HERE/config.yaml" 2>/dev/null || true)"
[ -n "${LOCAL_IMAGE_OVERRIDE:-}" ] && CFG_IMAGE="$LOCAL_IMAGE_OVERRIDE"

# 等待 dockerd 就绪
for i in $(seq 1 30); do
  docker info >/dev/null 2>&1 && break
  [ "$i" = 30 ] && { echo "FATAL: dockerd 未就绪" >&2; exit 1; }
  sleep 2
done

IMAGE="${CFG_IMAGE:-${DEVBOX_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}}"
[ -z "$CFG_IMAGE" ] || echo "[start] 使用 config.yaml 指定镜像：${IMAGE}"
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
  -f "${REPO_ROOT}/solutions/devbox/docker-compose.yml" \
  -f "${HERE}/compose.local.yml" \
  --project-directory "${REPO_ROOT}/solutions/devbox" \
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
