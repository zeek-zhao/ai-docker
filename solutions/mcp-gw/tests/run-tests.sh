#!/usr/bin/env bash
# =============================================================================
# run-tests.sh —— mcp-gw 测试入口（AGENTS.md：测试随方案目录，入口固定 run-tests.sh）
# 纯本地：配置治理 bats（不触网、不依赖容器/镜像）
# =============================================================================
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$HERE"
# bats 版本无关：ROOT/FIX 由入口注入（1.2.1 无 BATS_TEST_FILENAME，1.11 有；测试内 ${ROOT:-…} 兜底）
export ROOT="$HERE"
export FIX="$HERE/tests/fixtures"

python3 -m py_compile tools/runtime/render-config.py tools/ops/init-config.py tools/runtime/verify.py \
  || { echo "[run-tests] python 语法失败"; exit 1; }

bats tests/config-gov.bats tests/ts-thinshell.bats tests/layered-schema.bats tests/restore.bats tests/backup-chain.bats
