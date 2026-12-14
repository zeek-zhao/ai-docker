#!/usr/bin/env bash
# =============================================================================
# build.sh —— mcp-gw 分层构建入口（IMG-02 薄壳 · 委托共享引擎，勿复制引擎逻辑）
# 用法: LAYER=base|runtime|gerrit|atlassian|github|jenkins|final|all ./scripts/build.sh [LAYER]
#   LAYER=all（默认）按 chain 顺序 base → runtime → 四站 → final
#   实际构建逻辑在共享引擎 common/layered-image-build/scripts/build-layer.sh
#   （哈希判定/远程命中 SKIP/verify/内容标签+滚动别名推送/谱系记录）
#   透传变量：FORCE=1 强制重建；REG_FULL/IMAGE 覆盖仓库目标；GH_TOKEN 供 --secret；
#            ALIAS_PUSH=0 只落内容标签（feature 分支不抢占滚动别名）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
LAYER="${LAYER:-${1:-all}}"

# ---- 企业网私有 CA 注入（存在才参与哈希与上下文 .buildctx/ca/）----
# 宿主机出网被企业 TLS 网关重签时，缺企业根 CA 会导致 apt/git/下载全链握手失败。
mkdir -p layered/context/ca
if ls /usr/local/share/ca-certificates/*.crt >/dev/null 2>&1; then
  cp /usr/local/share/ca-certificates/*.crt layered/context/ca/
  echo "[build] 注入宿主机私有 CA: $(ls layered/context/ca/*.crt | xargs -n1 basename | tr '\n' ' ')"
else
  : > layered/context/ca/.gitkeep
  echo "[build] 未发现宿主机私有 CA，标准公网信任库"
fi

echo "[build] layer=${LAYER}（委托共享引擎 layered-image-build）"
exec bash "${REPO_ROOT}/common/layered-image-build/scripts/build-layer.sh" mcp-gw "${LAYER}"
