#!/usr/bin/env bash
# =============================================================================
# run-tests.sh —— 引擎测试唯一入口（docs/16 §7.1；G-12，2026-12-14 迁移批补齐）
# 用法: bash tests/run-tests.sh（等价 exec bats tests/engine.bats tests/gc-report.bats）
# 2026-12-15 W0-7：纳入 gc-report.bats（gc-tags.sh --report 报表模式，IMG-05 公共部分）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
exec bats tests/engine.bats tests/gc-report.bats
