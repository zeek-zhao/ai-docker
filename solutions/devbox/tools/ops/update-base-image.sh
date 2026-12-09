#!/usr/bin/env bash
# update-base-image.sh —— BASE_IMAGE / XRAY_IMAGE digest 自动跟进（M21 补落 M20/T20.2 + v10 IMG3）
# 查 ubuntu:24.04 / xray-core:latest 最新 manifest digest；与 Dockerfile ARG 不同则 sed 更新 + commit + push origin main。
# v8 沿用项：git 身份从仓库 config 读取（不再硬编码邮箱），推送分支改 main。
# IMG-LAYER-001：Dockerfile 迁至 layered/dockerfiles/Dockerfile.base，路径同步。
set -eu
cd "$(dirname "$0")/../.."
DOCKERFILE=layered/dockerfiles/Dockerfile.base
NEW=$(docker manifest inspect ubuntu:24.04 2>/dev/null | python3 -c "
import json,sys
d=json.load(sys.stdin)
print(d.get('config',{}).get('digest') or next(m['digest'] for m in d.get('manifests',[]) if m['platform']['architecture']=='amd64' and m['platform']['os']=='linux'))")
CUR=$(grep -oE 'ARG BASE_IMAGE=ubuntu@sha256:[0-9a-f]+' "$DOCKERFILE" | grep -oE '[0-9a-f]{64}')
[ -z "$NEW" ] && { echo "[update-base] 获取上游 digest 失败"; exit 0; }
if [ "$NEW" = "$CUR" ]; then echo "[update-base] digest 无变化（$CUR）"; else
sed -i "s|ARG BASE_IMAGE=ubuntu@sha256:[0-9a-f]*|ARG BASE_IMAGE=ubuntu@sha256:$NEW|" "$DOCKERFILE"
# git 身份从仓库/全局 config 读取；缺失时才用中性默认值（不硬编码个人邮箱）
_GN="$(git config user.name 2>/dev/null || echo devbox-bot)"
_GE="$(git config user.email 2>/dev/null || echo devbox-bot@localhost)"
git add "$DOCKERFILE" && git -c user.name="$_GN" -c user.email="$_GE" \
  commit -m "chore(devbox): BASE_IMAGE digest 自动跟进 $NEW"
echo "[update-base] BASE_IMAGE 已更新（$CUR → $NEW）"
fi

# v10 IMG3：xray-core digest 自动跟进（GHCR 仅 latest tag，锁 index digest 保可复现）
XNEW=$(docker buildx imagetools inspect ghcr.io/xtls/xray-core:latest 2>/dev/null | awk '/^Digest:/ {print $2; exit}')
XCUR=$(grep -oE 'ARG XRAY_IMAGE=ghcr.io/xtls/xray-core@sha256:[0-9a-f]+' "$DOCKERFILE" | grep -oE '[0-9a-f]{64}')
if [ -z "$XNEW" ]; then echo "[update-base] xray digest 探测失败（buildx 不可用？），跳过"; elif [ "$XNEW" = "$XCUR" ]; then
  echo "[update-base] xray digest 无变化（$XCUR）"
else
  sed -i "s|ARG XRAY_IMAGE=ghcr.io/xtls/xray-core@sha256:[0-9a-f]*|ARG XRAY_IMAGE=ghcr.io/xtls/xray-core@sha256:$XNEW|" "$DOCKERFILE"
  _GN="$(git config user.name 2>/dev/null || echo devbox-bot)"
  _GE="$(git config user.email 2>/dev/null || echo devbox-bot@localhost)"
  git add "$DOCKERFILE" && git -c user.name="$_GN" -c user.email="$_GE" \
    commit -m "chore(devbox): XRAY_IMAGE digest 自动跟进 $XNEW"
  echo "[update-base] XRAY_IMAGE 已更新（${XCUR:-未锁} → $XNEW）"
fi

if git push origin main 2>/dev/null; then
  echo "[update-base] 已推送 main（CI 将自动构建验证）"
else
  echo "[update-base] 推送失败（无变更或权限），跳过"
fi
