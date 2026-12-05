#!/usr/bin/env bash
# update-base-image.sh —— BASE_IMAGE digest 自动跟进（M21 补落 M20/T20.2）
# 查 ubuntu:24.04 最新 manifest digest；与 Dockerfile ARG 不同则 sed 更新 + commit + push origin main。
# v8 沿用项：git 身份从仓库 config 读取（不再硬编码邮箱），推送分支改 main。
set -eu
cd "$(dirname "$0")/.."
NEW=$(docker manifest inspect ubuntu:24.04 2>/dev/null | python3 -c "
import json,sys
d=json.load(sys.stdin)
print(d.get('config',{}).get('digest') or next(m['digest'] for m in d.get('manifests',[]) if m['platform']['architecture']=='amd64' and m['platform']['os']=='linux'))")
CUR=$(grep -oE 'ARG BASE_IMAGE=ubuntu@sha256:[0-9a-f]+' Dockerfile | grep -oE '[0-9a-f]{64}')
[ -z "$NEW" ] && { echo "[update-base] 获取上游 digest 失败"; exit 0; }
if [ "$NEW" = "$CUR" ]; then echo "[update-base] digest 无变化（$CUR）"; exit 0; fi
sed -i "s|ARG BASE_IMAGE=ubuntu@sha256:[0-9a-f]*|ARG BASE_IMAGE=ubuntu@sha256:$NEW|" Dockerfile
# git 身份从仓库/全局 config 读取；缺失时才用中性默认值（不硬编码个人邮箱）
_GN="$(git config user.name 2>/dev/null || echo devbox-bot)"
_GE="$(git config user.email 2>/dev/null || echo devbox-bot@localhost)"
git add Dockerfile && git -c user.name="$_GN" -c user.email="$_GE" \
  commit -m "chore(devbox): BASE_IMAGE digest 自动跟进 $NEW" && git push origin main
echo "[update-base] 已更新并推送 main（CI 将自动构建验证）"
