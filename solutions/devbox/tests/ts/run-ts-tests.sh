#!/usr/bin/env bash
# =============================================================================
# run-ts-tests.sh —— TS 机制隔离测试入口（v10 4B）
# 用法：
#   run-ts-tests.sh                # 默认 --offline：三层离线测试（零真实 tailnet 副作用）
#   run-ts-tests.sh --offline      # 同上
#   run-ts-tests.sh --real         # 真机验收（需 TAILSCALE_API_KEY，可牺牲设备；默认 SKIP）
# 分层：
#   第一层 ts-hostname.test.sh  —— 零网络，HN1~HN8（生成/清洗/幂等/优先级/并发）
#   第二层 ts-cleanup.test.sh   —— 打 mock API，TC1~TC10（四条删除判定/401/500/幂等）
#   第三层 容器离线验证        —— 一次性容器起 userspace tailscaled，断言未上线判定（S1）
# ⚠ offline 未全绿时禁止进入真实环境集成（§9.10）；--real 默认 SKIP 并提示所需 env。
# =============================================================================
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
MODE="--offline"
[ "${1:-}" = "--real" ] && MODE="--real"
[ "${1:-}" = "--offline" ] && MODE="--offline"

FAIL=0

echo "===== TS 隔离测试（$MODE） ====="

if [ "$MODE" = "--real" ]; then
  if [ -z "${TAILSCALE_API_KEY:-}" ]; then
    echo "SKIP  --real 需要 TAILSCALE_API_KEY（真机 tailnet，会产生设备变更副作用）"
    echo "      所需 env 与逐项清单见 tests/REAL-HOST.md；真机验收前 --offline 必须全绿。"
    exit 0
  fi
  echo "[real] 真机用例（TL6/TL7 等）随 solutions/devbox/tests/ts-lan.bats 在真实 tailnet 环境执行："
  echo "       RUN_SKIP_CASES=1 bats solutions/devbox/tests/ts-lan.bats"
  exit 0
fi

echo "----- 第一层：ts-hostname（零网络） -----"
if bash "$HERE/ts-hostname.test.sh"; then :; else FAIL=1; fi

echo "----- 第二层：ts-cleanup（mock API） -----"
if bash "$HERE/ts-cleanup.test.sh"; then :; else FAIL=1; fi

echo "----- 第三层：容器离线验证（userspace tailscaled 未上线判定，S1） -----"
TS_IMG="${TS_TEST_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}"
if command -v docker >/dev/null 2>&1 && docker image inspect "$TS_IMG" >/dev/null 2>&1; then
  if docker run --rm --entrypoint bash "$TS_IMG" -c '
    tailscaled --tun=userspace-networking --statedir=/tmp/ts --socket=/tmp/ts.sock >/dev/null 2>&1 &
    sleep 3
    ST="$(tailscale --socket=/tmp/ts.sock status --json 2>/dev/null || true)"
    BS="$(printf "%s" "$ST" | jq -r ".BackendState // empty" 2>/dev/null)"
    IPS="$(printf "%s" "$ST" | jq -r ".Self.TailscaleIPs[0] // empty" 2>/dev/null)"
    echo "BackendState=$BS SelfIP=$IPS"
    # S1 断言：未登录状态 BackendState != Running 且无 100.x —— 新逻辑必须判「未上线」
    [ "$BS" != "Running" ] && [ -z "$IPS" ]
  ' ; then
    echo "ok  - L3 未上线判定（BackendState != Running 且 Self 无 100.x，不注册设备）"
  else
    echo "FAIL - L3 未上线判定"
    FAIL=1
  fi
else
  echo "SKIP  L3 容器离线验证：无 docker 或本地无镜像 $TS_IMG（构建镜像后重跑可得完整三层证据）"
fi

echo "===== 结果：$([ "$FAIL" = "0" ] && echo 全绿 || echo 存在失败) ====="
if [ "$FAIL" != "0" ]; then
  echo "⚠ offline 未全绿：禁止进入真实环境集成（§9.10）；先修复再重跑。"
fi
exit "$FAIL"
