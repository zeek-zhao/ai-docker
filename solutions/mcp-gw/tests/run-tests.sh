#!/usr/bin/env bash
# =============================================================================
# run-tests.sh —— mcp-gw 测试入口（AGENTS.md：测试随方案目录，入口固定 run-tests.sh）
# 纯本地：配置治理 bats（不触网、不依赖容器/镜像）
# =============================================================================
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$HERE"

python3 -m py_compile tools/render-config.py tools/init-config.py tools/verify.py \
  || { echo "[run-tests] python 语法失败"; exit 1; }

bats tests/config-gov.bats
