#!/usr/bin/env bash
# 代码目录：solutions/devbox/
# 分支：deploy/workbuddy
# 用途：devbox 分层镜像构建（含 N10 订阅模块一致性校验）
# =============================================================================
# build.sh —— devbox 分层构建脚本
# 文档编号：SC-001 · 版本：v1.0 · 2026-11-27 · 维护人：zeek.zhao
# 用法: TARGET=final TAG=devbox:latest ./scripts/build.sh [--no-cache ...]
#   TARGET=final   —— 从源码全量构建（含 VPN，CI 用这个，耗时长）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

TARGET="${TARGET:-final}"          # F1 可选: base / toolchain-build / config / services / final
TAG="${TAG:-devbox:latest}"

# ---- 企业网私有 CA 注入（Dockerfile base 阶段 1.5 步）-------------------------
# 宿主机出网被企业 TLS 网关重签时，容器内缺企业根 CA 会导致 apt/git/下载全链握手失败。
# 构建前把宿主机私有根证书复制进构建上下文 .buildctx/ca/（不入库、构建后即删）。
mkdir -p .buildctx/ca
if ls /usr/local/share/ca-certificates/*.crt >/dev/null 2>&1; then
  cp /usr/local/share/ca-certificates/*.crt .buildctx/ca/
  echo "[build] 注入宿主机私有 CA: $(ls .buildctx/ca/ | tr '\n' ' ')"
else
  : > .buildctx/ca/.gitkeep
  echo "[build] 未发现宿主机私有 CA，标准公网信任库"
fi
cleanup() { rm -rf .buildctx; }
trap cleanup EXIT

# ---- 渲染器二进制（Dockerfile 的 VPN 叠加段 COPY scripts/render-config/bin/render-config）----
if [ ! -x scripts/render-config/bin/render-config ] || [ "${REBUILD_RENDER:-0}" = "1" ]; then
  echo "[build] 编译 render-config"
  ./scripts/build-render.sh
fi

# ---- N10：订阅模块两副本一致性校验（不同则构建失败，避免长期漂移）-------------------
# 权威源 develop/devbox/workbuddy/portal/lib/subscription.js，镜像副本 solutions/devbox/tools/runtime/subscription.js
# （Dockerfile `COPY tools/ /usr/local/share/devbox/tools/` 把后者打进镜像供 vpn-sub.sh 使用）。
# I10（v8 迭代）：本轮不删除镜像侧副本（不动 portal 部署流程，控制变更面），以本校验作为唯一收敛点。
# 漂移风险：若将来删除镜像副本，需同步改 vpn-sub.sh 的 SUBMOD 指向与 Dockerfile COPY；在此之前，
# 任何一副本变更都会触发本校验失败，不允许带漂移发布。
_AUTH_SUB="$(cd "$(dirname "$0")/../../../" && pwd)/develop/devbox/workbuddy/portal/lib/subscription.js"
_MIRROR_SUB="tools/runtime/subscription.js"
if [ -f "$_AUTH_SUB" ] && [ -f "$_MIRROR_SUB" ]; then
  if ! diff -q "$_AUTH_SUB" "$_MIRROR_SUB" >/dev/null 2>&1; then
    echo "[build][FATAL] subscription.js 两副本不一致（N10）：$_AUTH_SUB 与 $_MIRROR_SUB" >&2
    diff "$_AUTH_SUB" "$_MIRROR_SUB" >&2 || true
    exit 1
  fi
  echo "[build] subscription.js 两副本一致（N10 PASS）"
else
  echo "[build][WARN] 无法校验 subscription.js 两副本（缺文件），跳过 N10" >&2
fi

# ---- portal 模板两副本一致性校验（manifest 合并后容器内 check 需 devbox 副本）--------
# 权威源 develop/devbox/workbuddy/config/templates/portal/credentials.json.tpl（宿主渲染用）；
# 镜像副本 solutions/devbox/config/templates/portal/credentials.json.tpl（仅让容器内 check 通过，
# disabled 项 apply 不落位）。不同则构建失败，避免长期漂移。
_AUTH_TPL="$(cd "$(dirname "$0")/../../../" && pwd)/develop/devbox/workbuddy/config/templates/portal/credentials.json.tpl"
_MIRROR_TPL="config/templates/portal/credentials.json.tpl"
if [ -f "$_AUTH_TPL" ] && [ -f "$_MIRROR_TPL" ]; then
  if ! diff -q "$_AUTH_TPL" "$_MIRROR_TPL" >/dev/null 2>&1; then
    echo "[build][FATAL] credentials.json.tpl 两副本不一致：$_AUTH_TPL 与 $_MIRROR_TPL" >&2
    diff "$_AUTH_TPL" "$_MIRROR_TPL" >&2 || true
    exit 1
  fi
  echo "[build] credentials.json.tpl 两副本一致（PASS）"
else
  echo "[build][WARN] 无法校验 credentials.json.tpl 两副本（缺文件），跳过" >&2
fi

echo "[build] target=${TARGET} tag=${TAG}"
# 镜像源类构建参数经 --build-arg 覆盖，示例:
#   --build-arg APT_MIRROR=mirrors.tuna.tsinghua.edu.cn \
#   --build-arg GH_PROXY=https://ghproxy.net/ \
#   --build-arg BASE_IMAGE=docker.m.daocloud.io/library/ubuntu:24.04
docker build --target "${TARGET}" -t "${TAG}" "$@" .
echo "[build] done: ${TAG}"
