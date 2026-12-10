#!/usr/bin/env bash
# =============================================================================
# build.sh —— dvbox-ssh 分层构建入口（v4 薄壳 · SP-DVBOX-004 / IMG-LAYER-001）
# 维护人：zeek.zhao · 2026-12-10
# 用法: LAYER=base|ssh|all ./scripts/build.sh [--no-cache ...]
#   LAYER=all（默认）先 base 后 ssh；LAYER=base/ssh 单层构建
#   实际构建逻辑在 layered/scripts/build-layer.sh（哈希判定/远程命中跳过/verify/推别名）
#   透传变量：FORCE=1 强制重建；REG_FULL/IMAGE 覆盖仓库目标
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

LAYER="${LAYER:-all}"

# ---- 企业网私有 CA 注入（Dockerfile.base 阶段 base 第 1.5 步 COPY .buildctx/ca/）----
# 宿主机出网被企业 TLS 网关重签时，缺企业根 CA 会导致 apt/git/下载全链握手失败。
# layered 构建上下文固定为 layered/context/<层>/，CA 统一放 layered/context/ca/（存在则计入 base 哈希）。
mkdir -p layered/context/ca
if ls /usr/local/share/ca-certificates/*.crt >/dev/null 2>&1; then
  cp /usr/local/share/ca-certificates/*.crt layered/context/ca/
  echo "[build] 注入宿主机私有 CA: $(ls layered/context/ca/*.crt | xargs -n1 basename | tr '\n' ' ')"
else
  : > layered/context/ca/.gitkeep
  echo "[build] 未发现宿主机私有 CA，标准公网信任库"
fi

# ---- 渲染器二进制（配置层 COPY scripts/render-config/bin/render-config）----
# build-layer.sh ssh 段对缺失即 FATAL，这里提前编译给出行内提示。
if [ ! -x scripts/render-config/bin/render-config ] || [ "${REBUILD_RENDER:-0}" = "1" ]; then
  echo "[build] 编译 render-config"
  ./scripts/build-render.sh
fi

echo "[build] layer=${LAYER}（委托 layered/scripts/build-layer.sh）"
exec bash layered/scripts/build-layer.sh "${LAYER}"
