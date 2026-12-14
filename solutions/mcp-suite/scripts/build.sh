#!/usr/bin/env bash
# mcp-suite 构建入口薄壳：准备 ai-mcp 上下文（launcher 源）→ 引擎 build-layer.sh
# 用法：scripts/build.sh [层|all]（默认 all）；AI_MCP_REF 可指定 ai-mcp 分支/tag（默认 main）
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"          # solutions/mcp-suite
REPO_ROOT="$(cd "${HERE}/../.." && pwd)"
CTX_AI_MCP="${HERE}/layered/context/ai-mcp"
REF="${AI_MCP_REF:-main}"
mkdir -p "${HERE}/layered/context"
if [ -d "${CTX_AI_MCP}/.git" ]; then
  git -C "${CTX_AI_MCP}" fetch --all --quiet
  git -C "${CTX_AI_MCP}" checkout "${REF}" --quiet
  git -C "${CTX_AI_MCP}" pull --ff-only --quiet || true
else
  rm -rf "${CTX_AI_MCP}"
  git clone --depth 1 --branch "${REF}" https://github.com/zeek-zhao/ai-mcp.git "${CTX_AI_MCP}"
fi
[ -f "${CTX_AI_MCP}/mcp-gerrit/launcher.py" ] || { echo "[build] ai-mcp 上下文缺 launcher（ref=${REF}）" >&2; exit 1; }
echo "[build] ai-mcp 上下文就绪 @${REF}"
exec bash "${REPO_ROOT}/solutions/layered-image-build/scripts/build-layer.sh" mcp-suite "${1:-all}"
