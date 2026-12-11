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

# go 定位：PATH 优先，回落 /usr/local/go/bin（213 宿主 go 不在 jenkins 默认 PATH）
command -v go >/dev/null 2>&1 || export PATH="/usr/local/go/bin:$PATH"
command -v go >/dev/null 2>&1 || { echo "[build-render] 未找到 go（已尝试 PATH 与 /usr/local/go/bin）"; exit 1; }

echo "[build-render] 编译 render-config → $OUT"
cd "$SRC"
mkdir -p bin
export CGO_ENABLED=0
go build -trimpath -ldflags "-s -w" -o "$OUT" .
echo "[build-render] 完成：$($OUT --version)，大小 $(du -h "$OUT" | cut -f1)"
