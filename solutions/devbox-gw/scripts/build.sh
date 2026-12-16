#!/usr/bin/env bash
# =============================================================================
# build.sh —— devbox-gw 分层构建入口（薄壳 · IMG-LAYER-002）
# 用法: LAYER=ts bash scripts/build.sh   （默认 ts）
# 委托共享引擎 common/layered-image-build/scripts/build-layer.sh
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${HERE}/../.." && pwd)"
ENGINE="${REPO_ROOT}/common/layered-image-build/scripts"

# 企业私有 CA 注入（宿主侧组织根证书 → 构建上下文；引擎 assemble 自动挂载）
mkdir -p "${HERE}/layered/context/ca"
for ca in /usr/local/share/ca-certificates/*.crt; do
  [ -e "${ca}" ] || continue
  cp -f "${ca}" "${HERE}/layered/context/ca/" && echo "[build] 注入宿主机私有 CA: $(basename "${ca}")"
done

# TS-04（2026-12-15 拍板 构建期 COPY）：common/ts 技术库 → layered/context/common-ts/
# 引擎 resolve_entry 无仓根级 common/* 形态，按 context/ 语义在构建前做宿主侧镜像
# （先清后拷，保证 common/ts 上游变更如实进入内容哈希；本目录已 gitignore，不入库）
rm -rf "${HERE}/layered/context/common-ts"
mkdir -p "${HERE}/layered/context/common-ts"
cp -a "${REPO_ROOT}/common/ts/." "${HERE}/layered/context/common-ts/"
echo "[build] 已镜像 common/ts → layered/context/common-ts/（$(find "${HERE}/layered/context/common-ts" -type f | wc -l) 个文件，参与内容寻址）"

# KEY-03（2026-12-15）：凭证通道库 common/config/credentials.sh → layered/context/credentials/
# （同 context/ 语义进镜像；入口/ts-cleanup 运行期 source /opt/devbox/common/config/credentials.sh）
rm -rf "${HERE}/layered/context/credentials"
mkdir -p "${HERE}/layered/context/credentials"
cp -a "${REPO_ROOT}/common/config/credentials.sh" "${HERE}/layered/context/credentials/credentials.sh"
echo "[build] 已镜像 common/config/credentials.sh → layered/context/credentials/（参与内容寻址）"

# GW-2（2026-12-15 网关化批次）：GW-1 契约三件 common/deploy/{gw-render.sh,gw-reload.sh,
# supervisord.conf.tmpl} → layered/context/gw-deploy/（同 context/ 语义：参与内容寻址且
# 真实 COPY 进镜像；Dockerfile.gw COPY 至 /opt/devbox/gw/{bin/,supervisord.conf.tmpl}，
# 契约见 docs/tasks/网关化设计决议-20261215.md §5；GW-1 分支 feat/v23-gw-render 合入后此步自然就绪）
for _g in gw-render.sh gw-reload.sh gw-caddy.sh gw-certgen.sh supervisord.conf.tmpl; do
  [ -f "${REPO_ROOT}/common/deploy/${_g}" ] || {
    echo "[build][FATAL] GW-1 契约文件缺失: common/deploy/${_g}" >&2
    echo "[build][FATAL] 网关契约三件随 feat/v23-gw-render 交付；请先合入/检出该分支后重试" >&2
    exit 1
  }
done
rm -rf "${HERE}/layered/context/gw-deploy"
mkdir -p "${HERE}/layered/context/gw-deploy"
cp -a "${REPO_ROOT}/common/deploy/gw-render.sh" \
      "${REPO_ROOT}/common/deploy/gw-reload.sh" \
      "${REPO_ROOT}/common/deploy/gw-caddy.sh" \
      "${REPO_ROOT}/common/deploy/gw-certgen.sh" \
      "${REPO_ROOT}/common/deploy/supervisord.conf.tmpl" \
      "${HERE}/layered/context/gw-deploy/"
echo "[build] 已镜像 common/deploy 网关五件 → layered/context/gw-deploy/（参与内容寻址；gw-caddy.sh/gw-certgen.sh 为 GW-6 真机批次补齐）"

LAYER="${LAYER:-${1:-ts}}"
exec bash "${ENGINE}/build-layer.sh" devbox-gw "${LAYER}"
