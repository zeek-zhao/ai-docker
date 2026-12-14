#!/usr/bin/env bash
# =============================================================================
# run-tests.sh —— magpie-gw BATS 测试入口（M3 · 2026-12-10）
# 跑 tests/*.bats；离线用例可在 CI 跑（跳过需真实服务的用例时设 SKIP_LIVE=1）
# 报告输出 tests/out/report-<时间戳>.txt
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
# bats 版本无关：ROOT/FIX 由入口注入（1.2.1 无 BATS_TEST_FILENAME，1.11 有；测试内 ${ROOT:-…} 兜底，docs/16 §7.4）
export ROOT="$PWD"
export FIX="$PWD/tests/fixtures"
mkdir -p tests/out
TS=$(date +%Y%m%d-%H%M%S)
OUT="tests/out/report-$TS.txt"
{
  echo "# magpie-gw BATS 测试报告"
  echo "- 时间：$(date '+%F %T %z')"
  echo "- 主机：$(hostname)  SKIP_LIVE=${SKIP_LIVE:-0}"
  echo
  if command -v bats >/dev/null 2>&1; then
    bats tests/*.bats 2>&1 | tee /dev/stderr | sed 's/^/  /'
    RC=${PIPESTATUS[0]}
  else
    echo "未安装 bats（apt install bats）"; RC=97
  fi
  echo
  echo "退出码：$RC"
} > "$OUT"
# 保留最近 3 份报告（v6 优化 #5）
ls -1t tests/out/report-*.txt 2>/dev/null | tail -n +4 | xargs -r rm -f
echo "报告：$OUT"
exit "$RC"
