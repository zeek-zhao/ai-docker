#!/usr/bin/env bats
# KEY-03 断言套件：TS 凭证注入链对齐 common/config/credentials.sh（env 优先三级通道）
# 全离线：curl/tailscale 走 tests/bin 垫片；凭证均为非真实占位串（mock-key-*）。
# 验收口径：①方案内无裸凭证变量默认值（009 secret-scan）；②注入链文档注记（代码头注+执行记录）。
TS_SOL_ROOT="${TS_SOL_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null)/solutions/devbox-gw}"
DF="$TS_SOL_ROOT/dockerfiles/Dockerfile.gw"
ENTRY="$TS_SOL_ROOT/dockerfiles/ts-entrypoint.sh"
CLEANUP="$TS_SOL_ROOT/tools/runtime/ts-cleanup.sh"
BSH="$TS_SOL_ROOT/scripts/build.sh"
LAYERS="$TS_SOL_ROOT/layered/config/layers.yaml"
REPO_ROOT="$(cd "$TS_SOL_ROOT/../.." && pwd)"
CRED_LIB="$REPO_ROOT/common/config/credentials.sh"

setup() {
  TMPD="$(mktemp -d)"
}

teardown() {
  rm -rf "$TMPD"
}

@test "001 KEY-03 staging 链：credentials.sh 进镜像（build.sh 镜像+layers 条目+Dockerfile COPY）" {
  grep -q 'common/config/credentials.sh' "$BSH"
  grep -q 'context/credentials/' "$LAYERS"
  grep -q 'COPY context/credentials/credentials.sh /opt/devbox/common/config/credentials.sh' "$DF"
}

@test "002 cleanup env 优先（登记名 TAILSCALE_API_KEY 赢过 credentials.sh 归一名）" {
  REC="$TMPD/curl-rec"; touch "$REC"
  run bash -c "PATH='$TS_SOL_ROOT/tests/bin:$PATH' MOCK_CURL_REC='$REC' TAILSCALE_API_KEY=mock-key-a TS_API_KEY=mock-key-b \
    DEVBOX_CRED_LIB='$CRED_LIB' TS_API_BASE=http://127.0.0.1:9 \
    bash '$CLEANUP' mock-target"
  [ "$status" -eq 0 ]
  grep -q 'Authorization: Bearer mock-key-a' "$REC"
}

@test "003 cleanup 归一名通道：TS_API_KEY 经 credentials.sh cred_ts_api_key 取值" {
  REC="$TMPD/curl-rec"; touch "$REC"
  run bash -c "PATH='$TS_SOL_ROOT/tests/bin:$PATH' MOCK_CURL_REC='$REC' TS_API_KEY=mock-key-b \
    DEVBOX_CRED_LIB='$CRED_LIB' TS_API_BASE=http://127.0.0.1:9 \
    bash '$CLEANUP' mock-target"
  [ "$status" -eq 0 ]
  grep -q 'Authorization: Bearer mock-key-b' "$REC"
}

@test "004 cleanup 文件兜底：credentials.sh 缺席时 TS_API_KEY_FILE 直读仍在（向后兼容）" {
  REC="$TMPD/curl-rec"; touch "$REC"
  printf 'mock-key-c\n' > "$TMPD/apikey"
  run bash -c "PATH='$TS_SOL_ROOT/tests/bin:$PATH' MOCK_CURL_REC='$REC' \
    DEVBOX_CRED_LIB=$TMPD/nonexistent TS_API_KEY_FILE=$TMPD/apikey TS_API_BASE=http://127.0.0.1:9 \
    bash '$CLEANUP' mock-target"
  [ "$status" -eq 0 ]
  grep -q 'Authorization: Bearer mock-key-c' "$REC"
}

@test "005 cleanup 全空：跳过语义不变（warn 均缺失 + 一次性调用退出 0）" {
  run bash -c "PATH='$TS_SOL_ROOT/tests/bin:$PATH' \
    DEVBOX_CRED_LIB=$TMPD/nonexistent TS_API_KEY_FILE=$TMPD/nonexistent2 TS_API_BASE=http://127.0.0.1:9 \
    bash '$CLEANUP' mock-target"
  [ "$status" -eq 0 ]
  [[ "$output" == *"均缺失"* ]]
  [[ "$output" == *"跳过孤儿设备清理"* ]]
}

@test "006 credentials.sh 库级：TS_AUTHKEY 文件通道取值 + env 优先于文件" {
  printf 'mock-key-f\n' > "$TMPD/authkey"
  # 注意：`VAR=x . file && cmd` 前缀赋值在 bash 默认模式不延续到 cmd，故用 export 形式
  # （生产场景容器 env 本就导出可见，此为测试构造差异，非产品缺陷）
  v1="$(bash -c "export TS_AUTHKEY_FILE='$TMPD/authkey'; unset TS_AUTHKEY; . '$CRED_LIB'; cred_channel_get TS_AUTHKEY TS_AUTHKEY_FILE '${HOME:-}/.config/devbox/tailscale-authkey' 2>/dev/null")"
  [ "$v1" = "mock-key-f" ]
  v2="$(bash -c "export TS_AUTHKEY_FILE='$TMPD/authkey' TS_AUTHKEY=mock-key-env; . '$CRED_LIB'; cred_channel_get TS_AUTHKEY TS_AUTHKEY_FILE '${HOME:-}/.config/devbox/tailscale-authkey' 2>/dev/null")"
  [ "$v2" = "mock-key-env" ]
}

@test "007 entry 文件通道端到端：TS_AUTHKEY_FILE 经 cred_channel_get 喂 up（mock tailscale 记录 argv）" {
  printf 'mock-key-f\n' > "$TMPD/authkey"
  LOG="$TMPD/ts-log"
  run bash -c "timeout 6 env PATH='$TS_SOL_ROOT/tests/bin:$PATH' \
    TS_SOL_DUMMY=1 MOCK_TS_LOG='$LOG' TS_STATE_DIR='$TMPD/state' TS_SERVE_CONFIG='$TMPD/none.json' \
    TS_UP_RETRY_SLEEP=1 TS_SERVE_DELAY=1 DEVBOX_CRED_LIB='$CRED_LIB' TS_AUTHKEY_FILE='$TMPD/authkey' \
    bash '$ENTRY'"
  grep -q -- '--authkey=mock-key-f' "$LOG"
}

@test "008 entry env 优先回归：env 直值赢过 TS_AUTHKEY_FILE" {
  printf 'mock-key-f\n' > "$TMPD/authkey"
  LOG="$TMPD/ts-log"
  run bash -c "timeout 6 env PATH='$TS_SOL_ROOT/tests/bin:$PATH' \
    MOCK_TS_LOG='$LOG' TS_STATE_DIR='$TMPD/state2' TS_SERVE_CONFIG='$TMPD/none2.json' \
    TS_UP_RETRY_SLEEP=1 TS_SERVE_DELAY=1 DEVBOX_CRED_LIB='$CRED_LIB' \
    TS_AUTHKEY=mock-auth-key TS_AUTHKEY_FILE='$TMPD/authkey' \
    bash '$ENTRY'"
  grep -q -- '--authkey=mock-auth-key' "$LOG"
  ! grep -q -- '--authkey=mock-key-f' "$LOG"
}

@test "009 secret-scan（验收①）：方案内无裸凭证变量默认值/真实密钥形态" {
  # a) Tailscale 真实密钥前缀零出现
  ! grep -rInE 'tskey-[a-z0-9]' "$TS_SOL_ROOT" --exclude-dir=layered
  # b) 裸默认值：VAR= 后跟非空非引用非 ${…} 字面量（≥8 位可打印）零出现
  ! grep -rInE '(TS_AUTHKEY|TAILSCALE_API_KEY|TS_API_KEY|GH_TOKEN|TS_AUTHKEY_FILE)="?[A-Za-z0-9+/_-]{8,}' \
      "$TS_SOL_ROOT" --include='*.sh' --include='*.yaml' --include='*.json' \
    | grep -v tests/bin/
}
