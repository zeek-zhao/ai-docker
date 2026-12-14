#!/usr/bin/env bash
# =============================================================================
# build.sh —— magpie-gw 分层构建入口（IMG-02 薄壳 · 委托共享引擎，勿复制引擎逻辑）
# 用法: LAYER=plugins|final|all ./scripts/build.sh [LAYER]
#   LAYER=all（默认）按 chain 顺序 plugins → final
#   实际构建逻辑在共享引擎 common/layered-image-build/scripts/build-layer.sh
#   透传变量：FORCE=1 强制重建；REG_FULL/IMAGE 覆盖仓库目标；ALIAS_PUSH=0 只落内容标签
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
LAYER="${LAYER:-${1:-all}}"

# ---- 企业网私有 CA 注入（存在才参与哈希与上下文 .buildctx/ca/）----
mkdir -p layered/context/ca
if ls /usr/local/share/ca-certificates/*.crt >/dev/null 2>&1; then
  cp /usr/local/share/ca-certificates/*.crt layered/context/ca/
  echo "[build] 注入宿主机私有 CA: $(ls layered/context/ca/*.crt | xargs -n1 basename | tr '\n' ' ')"
else
  : > layered/context/ca/.gitkeep
  echo "[build] 未发现宿主机私有 CA，标准公网信任库"
fi

echo "[build] layer=${LAYER}（委托共享引擎 layered-image-build）"
exec bash "${REPO_ROOT}/common/layered-image-build/scripts/build-layer.sh" magpie-gw "${LAYER}"
