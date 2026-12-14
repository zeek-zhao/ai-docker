#!/usr/bin/env bash
# 反复运行 bats 集成测试：./run-tests.sh [轮数]
set -uo pipefail
cd "$(dirname "$0")"
# bats 版本兼容（docs/16 §7.4）：ROOT 注入（1.2.1 无 BATS_TEST_FILENAME；tailscale.bats 内 ${ROOT:-…} 兜底）
export ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# 在役联调套件（真环境直跑）：无 .dev.vars（TS_TEST_CONTAINER 等）与在役 ts 容器的离线环境整体 skip，
# 不计入 fail（与 magpie-gw tests/ 主套 SKIP_LIVE 口径对齐）
if [ ! -f ".dev.vars" ] || ! grep -q 'TS_TEST_CONTAINER' .dev.vars 2>/dev/null; then
  echo "SKIP: 在役联调套件需 .dev.vars（TS_TEST_CONTAINER/TS_TEST_PEER_NAME/TS_API_KEY）+ 在役 ts 容器；离线环境 15 例整体跳过"
  echo "========== 汇总: pass=0 fail=0 (skip 全套) =========="
  exit 0
fi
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
