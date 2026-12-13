#!/usr/bin/env bash
# =============================================================================
# build.sh —— devbox-ssh 分层构建入口（v5 薄壳 · IMG-LAYER-002）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 用法: LAYER=core|toolchain|base|ssh|all ./scripts/build.sh
#   LAYER=all（默认）按 chain 顺序 core → toolchain → base → ssh
#   实际构建逻辑在共享引擎 solutions/layered-image-build/scripts/build-layer.sh
#   （哈希判定/远程命中 SKIP/verify/内容标签+滚动别名推送/谱系记录）
#   透传变量：FORCE=1 强制重建；REG_FULL/IMAGE 覆盖仓库目标；GH_TOKEN 供 --secret
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
LAYER="${LAYER:-${1:-all}}"   # 兼容位置参数（CI 旧调用 `build.sh all`）

# ---- 企业网私有 CA 注入（core 层 Dockerfile COPY .buildctx/ca/）----
# 宿主机出网被企业 TLS 网关重签时，缺企业根 CA 会导致 apt/git/下载全链握手失败。
# CA 统一放 layered/context/ca/（引擎注入构建上下文并计入 core 哈希）。
mkdir -p layered/context/ca
if ls /usr/local/share/ca-certificates/*.crt >/dev/null 2>&1; then
  cp /usr/local/share/ca-certificates/*.crt layered/context/ca/
  echo "[build] 注入宿主机私有 CA: $(ls layered/context/ca/*.crt | xargs -n1 basename | tr '\n' ' ')"
else
  : > layered/context/ca/.gitkeep
  echo "[build] 未发现宿主机私有 CA，标准公网信任库"
fi

# ---- 渲染器二进制（配置层 COPY scripts/render-config/bin/render-config）----
# ssh 层构建上下文需要该二进制，缺失即失败，这里提前编译给出行内提示。
if [ ! -x scripts/render-config/bin/render-config ] || [ "${REBUILD_RENDER:-0}" = "1" ]; then
  echo "[build] 编译 render-config"
  ./scripts/build-render.sh
fi

echo "[build] layer=${LAYER}（委托共享引擎 layered-image-build）"
exec bash "${REPO_ROOT}/solutions/layered-image-build/scripts/build-layer.sh" devbox-ssh "${LAYER}"
