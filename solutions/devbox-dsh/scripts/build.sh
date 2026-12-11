#!/usr/bin/env bash
# =============================================================================
# build.sh —— devbox-dsh 分层构建入口（薄壳 · IMG-LAYER-002 共享引擎）
# 用法: LAYER=dsh bash scripts/build.sh   （默认 dsh）
# 委托共享引擎 solutions/layered-image-build/scripts/build-layer.sh
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${HERE}/../.." && pwd)"
ENGINE="${REPO_ROOT}/solutions/layered-image-build/scripts"

# 企业私有 CA 注入（宿主侧组织根证书 → 构建上下文；引擎 assemble 自动挂载）
mkdir -p "${HERE}/layered/context/ca"
for ca in /usr/local/share/ca-certificates/*.crt; do
  [ -e "${ca}" ] || continue
  cp -f "${ca}" "${HERE}/layered/context/ca/" && echo "[build] 注入宿主机私有 CA: $(basename "${ca}")"
done

LAYER="${LAYER:-${1:-all}}"
# all = 按 layers.yaml chain 全链构建（tools→dsh）；单层构建传 LAYER=tools / LAYER=dsh
if [ "$LAYER" = "all" ]; then
  exec bash "${ENGINE}/build-layer.sh" devbox-dsh tools
fi
exec bash "${ENGINE}/build-layer.sh" devbox-dsh "${LAYER}"
