#!/usr/bin/env bash
# =============================================================================
# init-config.sh —— mcp-suite 三层配置交互式生成 / 旧格式迁移入口（v1.0 · 2026-12-12）
# 用法:
#   init-config.sh [--out <yaml>]                      # 交互式生成（逐项提示，回车=默认）
#   init-config.sh --migrate [--out <yaml>] <旧yaml>   # 旧 schema 平移为三层
# 生成后自动校验；骨架占位凭证 FAIL 属预期，补全后可部署/推送。
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "${HERE}/tools/init-config.py" "$@"
