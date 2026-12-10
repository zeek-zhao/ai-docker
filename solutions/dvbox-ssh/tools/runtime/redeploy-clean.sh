#!/usr/bin/env bash
# =============================================================================
# redeploy-clean.sh —— 干净重部署（v6.5，ISO 验收：docs/重部署.md）
# 流程：down -v → 清悬空镜像层与旧 devbox 镜像 → 重置运行时缓存目录（保留凭证）
#   → pull（按 deploy-state digest）→ up -d → 健康等待。
# 用法：redeploy-clean.sh [--dry-run]
#   --dry-run 只打印将执行的动作清单，不落任何删除。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/../.."   # → solutions/dvbox-ssh
DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
run(){ if [ "$DRY" = "1" ]; then echo "[dry-run] $*"; else echo "[exec] $*"; "$@"; fi; }

echo "== 1/6 停止并删除容器与卷 =="
run docker compose -p dvbox-ssh --env-file deploy-state.yaml down -v --remove-orphans

echo "== 2/6 清理悬空镜像层与旧 dvbox-ssh 镜像 =="
run docker image prune -f
# 保留 deploy-state 引用的 digest 对应层；其余 dvbox-ssh/tag 均删（digest 镜像以 ID 呈现为 <none>）
CUR="$(awk '/^  dvbox-ssh:/{print $2}' deploy-state.yaml | tr -d '"')"
CUR_ID="$(docker images --no-trunc --format '{{.ID}} {{.Repository}}@{{.Digest}}' 2>/dev/null | grep -F "${CUR#*@}" | awk '{print $1}' | head -1 || true)"
for img in $(docker images --format '{{.Repository}}:{{.Tag}}' | grep -E 'dvbox-ssh' | grep -v 'dvbox-ssh:latest'); do
  run docker rmi "$img" 2>/dev/null || true
done
echo "    （当前 deploy-state digest：${CUR#sha256:} 保留）"

echo "== 3/6 重置运行时缓存目录（保留凭证与工作区）=="
KEEP="data/media"
TMPK="$(mktemp -d)"
for k in $KEEP; do [ -d "$k" ] && { mkdir -p "$TMPK/$(dirname "$k")"; cp -a "$k" "$TMPK/$k"; }; done
if [ "$DRY" = "1" ]; then echo "[dry-run] rm -rf data/filebrowser data/homepage && 恢复 $KEEP"; else
  rm -rf data/filebrowser data/homepage
  for k in $KEEP; do [ -d "$TMPK/$k" ] && { mkdir -p "$(dirname "$k")"; cp -a "$TMPK/$k" "$k"; }; done
  chown -R 1000:1000 data/media 2>/dev/null || true
fi
rm -rf "$TMPK"

echo "== 5/6 按镜像哈希（digest）拉取并启动 =="
run docker compose -p dvbox-ssh --env-file deploy-state.yaml pull
run docker compose -p dvbox-ssh --env-file deploy-state.yaml up -d

echo "== 6/6 健康等待（最多 5 分钟）=="
if [ "$DRY" = "1" ]; then echo "[dry-run] 等待 healthy"; exit 0; fi
for i in $(seq 1 30); do
  s="$(docker inspect -f '{{.State.Health.Status}}' dvbox-ssh 2>/dev/null || echo missing)"
  [ "$s" = "healthy" ] && { echo "[ok] dvbox-ssh healthy"; exit 0; }
  sleep 10
done
echo "[错误] 5 分钟未 healthy" >&2; exit 1
