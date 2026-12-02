#!/usr/bin/env bash
# =============================================================================
# build-render.sh —— 静态编译 render-config 渲染器
# 用法：./scripts/build-render.sh
# 产物：scripts/render-config/bin/render-config（静态，CGO_ENABLED=0）
# 依赖：Go（宿主已装）；yaml.v3 从 module cache/proxy 拉取，编译期一次性。
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$HERE/scripts/render-config"
OUT="$SRC/bin/render-config"

echo "[build-render] 编译 render-config → $OUT"
cd "$SRC"
mkdir -p bin
export CGO_ENABLED=0
go build -trimpath -ldflags "-s -w" -o "$OUT" .
echo "[build-render] 完成：$($OUT --version)，大小 $(du -h "$OUT" | cut -f1)"
