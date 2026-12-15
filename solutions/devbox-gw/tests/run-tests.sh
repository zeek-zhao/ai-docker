#!/usr/bin/env bash
# =============================================================================
# devbox-gw tests 入口（G-06 · TS-04 三件套 · 全离线）
# mock 垫片（tests/bin）前置 PATH 遮蔽真实 tailscale/tailscaled：无网络、无真实密钥。
# 运行前强制清除宿主环境凭证变量（真实密钥零出现，防泄漏进用例输出）。
# 用例注入 TS_SOL_ROOT（§7.4 红线——用例不依赖 BATS_TEST_FILENAME）。
# 用法: ./run-tests.sh （单文件直跑 bats tests/<x>.bats 时部分用例自动降级，建议走本入口）
# =============================================================================
set -uo pipefail
TS_SOL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export TS_SOL_ROOT
tests_dir="$TS_SOL_ROOT/tests"
export PATH="$tests_dir/bin:$TS_SOL_ROOT/tools/runtime:$PATH"   # mock 垫片 + 薄壳/入口按名可达
unset TS_AUTHKEY TS_AUTHKEY_FILE TAILSCALE_API_KEY TS_API_KEY TS_API_KEY_FILE TS_API_ENDPOINT DEVBOX_CRED_LIB 2>/dev/null || true

rc=0
out="$(bats --tap "$tests_dir/ts-common.bats" "$tests_dir/ts-entry.bats" "$tests_dir/ts-credentials.bats" "$tests_dir/ts-lan.bats" 2>&1)" || rc=$?
printf '%s\n' "$out"
p="$(printf '%s\n' "$out" | grep -c '^ok' || true)"
f="$(printf '%s\n' "$out" | grep -c '^not ok' || true)"
echo "========== devbox-gw 离线汇总: pass=$p fail=$f =========="
if [ "$rc" -eq 0 ] && [ "$f" -eq 0 ]; then
  exit 0
fi
exit 1
