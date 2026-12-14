#!/usr/bin/env bash
# common/ts 离线测试入口（W0-4 / TS-05 共享测试桩接线）
# 注入：TS_TS_ROOT（§7.4 红线——用例不依赖 BATS_TEST_FILENAME）、mock PATH
# （tests 目录优先：mock-curl/mock-tailscale/sudo/docker 垫片）、TS_API_ENDPOINT
# 桩基址与 mock 凭证名。全离线：无网络、无真实 tailscale 二进制、无真实密钥。
# 用法: ./run-tests.sh
set -uo pipefail
TS_TS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export TS_TS_ROOT
tests_dir="$TS_TS_ROOT/tests"
export PATH="$tests_dir/bin:$tests_dir:$PATH"   # bin/ 内同名符号链接遮蔽真实 curl/tailscale
export TS_API_ENDPOINT="${TS_API_ENDPOINT:-http://mock.invalid/api/v2}"
export TS_API_KEY="${TS_API_KEY:-mock-key}"

rc=0
out="$(bats --tap "$tests_dir/mock.bats" 2>&1)" || rc=$?
printf '%s\n' "$out"
p="$(printf '%s\n' "$out" | grep -c '^ok' || true)"
f="$(printf '%s\n' "$out" | grep -c '^not ok' || true)"
echo "========== common/ts 离线桩汇总: pass=$p fail=$f =========="
if [ "$rc" -eq 0 ] && [ "$f" -eq 0 ]; then
  exit 0
fi
exit 1
