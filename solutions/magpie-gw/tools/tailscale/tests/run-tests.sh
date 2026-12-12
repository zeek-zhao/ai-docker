#!/usr/bin/env bash
# 反复运行 bats 集成测试：./run-tests.sh [轮数]
set -uo pipefail
cd "$(dirname "$0")"
ROUNDS="${1:-1}"
pass_total=0; fail_total=0
for r in $(seq 1 "$ROUNDS"); do
  echo "========== 第 $r/$ROUNDS 轮 =========="
  out=$(bats --tap tailscale.bats 2>&1) || true
  echo "$out"
  p=$(echo "$out" | grep -c '^ok'); f=$(echo "$out" | grep -c '^not ok')
  pass_total=$((pass_total+p)); fail_total=$((fail_total+f))
  echo "--- 本轮: pass=$p fail=$f ---"
  [ "$r" -lt "$ROUNDS" ] && sleep 10
done
echo "========== 汇总: pass=$pass_total fail=$fail_total =========="
[ "$fail_total" -eq 0 ]
