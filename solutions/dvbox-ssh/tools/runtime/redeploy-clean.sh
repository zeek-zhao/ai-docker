#!/usr/bin/env bash
# =============================================================================
# redeploy-clean.sh —— 干净重部署（v6.5，ISO 验收：docs/重部署.md）
# 流程：down -v → 清悬空镜像层与旧 devbox 镜像 → 重置运行时缓存目录（保留凭证）
#   → pull（按 deploy-state digest）→ up -d → 健康等待。
# 用法：redeploy-clean.sh [--dry-run]
#   --dry-run 只打印将执行的动作清单，不落任何删除。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/../.."   # → solutions/devbox
DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
run(){ if [ "$DRY" = "1" ]; then echo "[dry-run] $*"; else echo "[exec] $*"; "$@"; fi; }

echo "== 1/6 停止并删除容器与卷 =="
run docker compose -p devbox --env-file deploy-state.yaml down -v --remove-orphans

echo "== 2/6 清理悬空镜像层与旧 devbox/magpie 镜像 =="
run docker image prune -f
# 保留 deploy-state 引用的 digest 对应层；其余 devbox/magpie/tag 均删（digest 镜像以 ID 呈现为 <none>）
CUR="$(awk '/^  devbox:/{print $2}' deploy-state.yaml | tr -d '"')"
CUR_ID="$(docker images --no-trunc --format '{{.ID}} {{.Repository}}@{{.Digest}}' 2>/dev/null | grep -F "${CUR#*@}" | awk '{print $1}' | head -1 || true)"
for img in $(docker images --format '{{.Repository}}:{{.Tag}}' | grep -E 'devbox|magpie' | grep -v 'devbox:latest'); do
  run docker rmi "$img" 2>/dev/null || true
done
echo "    （当前 deploy-state digest：${CUR#sha256:} 保留）"

echo "== 3/6 重置运行时缓存目录（保留 credentials/.credentials.yaml 等凭证）=="
KEEP="data/.dsh/.credentials.yaml data/.dsh/.env data/.dsh/.anonymous-user-id data/.dsh/.dsh-remote-install-id"
TMPK="$(mktemp -d)"
for k in $KEEP; do [ -f "$k" ] && { mkdir -p "$TMPK/$(dirname "$k")"; cp -a "$k" "$TMPK/$k"; }; done
if [ "$DRY" = "1" ]; then echo "[dry-run] rm -rf data/.dsh data/filebrowser data/homepage && 恢复凭证 $KEEP"; else
  rm -rf data/.dsh data/filebrowser data/homepage
  for k in $KEEP; do [ -f "$TMPK/$k" ] && { mkdir -p "$(dirname "$k")"; cp -a "$TMPK/$k" "$k"; }; done
  mkdir -p data/media; chown -R 1000:1000 data/media 2>/dev/null || true
fi
rm -rf "$TMPK"

echo "== 4/6 magpie-data 卷若新建则属主归一 1000:1000 =="
if docker volume ls -q | grep -q '^devbox_magpie-data$'; then
  run docker run --rm -u 0 -v devbox_magpie-data:/data ghcr.io/zeek-zhao/magpie:stable sh -c 'chown -R 1000:1000 /data'
else
  echo "    （卷已随 down -v 删除，up 后以 1000 身份全新创建）"
fi

echo "== 5/6 按镜像哈希（digest）拉取并启动 =="
run docker compose -p devbox --env-file deploy-state.yaml pull
run docker compose -p devbox --env-file deploy-state.yaml up -d

echo "== 6/6 健康等待（最多 5 分钟）=="
if [ "$DRY" = "1" ]; then echo "[dry-run] 等待 healthy"; exit 0; fi
for i in $(seq 1 30); do
  s="$(docker inspect -f '{{.State.Health.Status}}' devbox 2>/dev/null || echo missing)"
  [ "$s" = "healthy" ] && { echo "[ok] devbox healthy"; exit 0; }
  sleep 10
done
echo "[错误] 5 分钟未 healthy" >&2; exit 1
