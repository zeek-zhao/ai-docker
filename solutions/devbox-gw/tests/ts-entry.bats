#!/usr/bin/env bats
# 入口冒烟（G-06：up / 身份 / 出口探针）——本文件覆盖 up 与身份门控（离线桩）；
# 真实网络身份/出口探针随 ts-lan.bats 既有 SKIP 口径（无容器挂载/无真机即跳过）。
# 全离线：tests/bin 垫片遮蔽 tailscale/tailscaled；入口以 wait 收尾，
# 用 timeout 终止属预期（退出码 124 = 入口常驻语义正常，非失败）。
TS_SOL_ROOT="${TS_SOL_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null)/solutions/devbox-gw}"
ENTRY="$TS_SOL_ROOT/dockerfiles/ts-entrypoint.sh"
BIN="$TS_SOL_ROOT/tests/bin"

setup() {
  MOCK_TS_LOG="$(mktemp)"
  FAILS="$(mktemp)"
  export MOCK_TS_LOG
  STATE_DIR="$(mktemp -d)"
}
teardown() {
  rm -f "$MOCK_TS_LOG" "$FAILS"
  rm -rf "$STATE_DIR"
}

launch() { # launch <超时秒> [VAR=值...] —— mock PATH 下运行入口
  local t="$1"; shift
  timeout "$t" env PATH="$BIN:$PATH" MOCK_TS_LOG="$MOCK_TS_LOG" \
    TS_STATE_DIR="$STATE_DIR" TS_SERVE_CONFIG="$STATE_DIR/ts-serve.json" \
    TS_UP_RETRY_SLEEP=1 TS_SERVE_DELAY=1 "$@" bash "$ENTRY"
}

@test "001 无 TS_AUTHKEY：仅启动 tailscaled 等待外部登录（身份门控）" {
  run launch 3
  [ "$status" -eq 124 ]
  [[ "$output" == *"启动 tailscaled"* ]]
  [[ "$output" == *"未设置 TS_AUTHKEY"* ]]
}

@test "002 authkey 模式：up 成功；无 serve 配置文件则不声明 serve 生效" {
  run launch 6 env TS_AUTHKEY=mock-auth-key
  [ "$status" -eq 124 ]
  [[ "$output" == *"tailscale up 完成"* ]]
  [[ "$output" != *"serve 已生效"* ]]
}

@test "003 up 重试缝：前 2 次失败后成功（TS_UP_RETRY_SLEEP=1 加速）" {
  printf '2' > "$FAILS"
  run launch 8 env TS_AUTHKEY=mock-auth-key MOCK_TS_UP_FAILS_FILE="$FAILS"
  [ "$status" -eq 124 ]
  [[ "$output" == *"up 失败（1/30）"* ]]
  [[ "$output" == *"tailscale up 完成"* ]]
}

@test "004 authkey+serve 配置存在：serve 已生效（443→127.0.0.1:8000 门控）" {
  : > "$STATE_DIR/ts-serve.json"
  run launch 6 env TS_AUTHKEY=mock-auth-key
  [ "$status" -eq 124 ]
  [[ "$output" == *"serve 已生效"* ]]
}
