#!/usr/bin/env bats
# common/ts 离线测试（W0-4 / TS-05 共享测试桩）
# 全离线运行：mock tailscale / mock curl / sudo / docker 垫片，无网络、无真实 tailscale 依赖。
# 运行入口: tests/run-tests.sh（注入 TS_TS_ROOT + mock PATH + TS_API_ENDPOINT 桩基址）。
# §7.4 红线：不依赖 BATS_TEST_FILENAME；TS_TS_ROOT 由入口注入，$0 兜底。
# 签名基线说明：004 用例中的函数签名取自迁移前 git HEAD（afdbb28）的
# solutions/magpie-gw/tools/tailscale/scripts/lib.sh，迁移后必须保持一致。

# bats 1.2.1 会把测试文件复制到临时目录（/tmp/bats-run-XXXX）再 source，
# BASH_SOURCE 指向副本、路径失真——tests 目录禁止从 BASH_SOURCE 推导（§7.4 红线）。
# 优先级：run-tests.sh 注入的 TS_TS_ROOT > BASH_SOURCE 推导（仅直跑脚本时有效）
#         > git 仓库根推导（bats 直跑兜底）。
TS_TS_ROOT="${TS_TS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)}"
if [ ! -f "$TS_TS_ROOT/ts-cli" ]; then
  _repo_root="$(git rev-parse --show-toplevel 2>/dev/null)" && TS_TS_ROOT="$_repo_root/common/ts"
fi
TS_TESTS_DIR="$TS_TS_ROOT/tests"
GW_SHELLS="$TS_TS_ROOT/../../solutions/magpie-gw/tools/tailscale/scripts"

ts_cli() { bash "$TS_TS_ROOT/ts-cli" "$@"; }

setup() {
  MOCK_LOG="$(mktemp)"
  MOCK_STATE="$(mktemp)"
  export MOCK_CURL_LOG="$MOCK_LOG" MOCK_CURL_STATE="$MOCK_STATE"
  export TS_API_ENDPOINT="http://mock.invalid/api/v2"
  export TS_API_KEY="mock-key"
  export PATH="$TS_TESTS_DIR/bin:$TS_TESTS_DIR:$PATH"
}

teardown() {
  rm -f "$MOCK_LOG" "$MOCK_STATE"
}

# ---------- W0-3：ts-cli 统一入口 ----------

@test "001 ts-cli --help 列出全部子命令" {
  run ts_cli --help
  [ "$status" -eq 0 ]
  for c in up down status list-devices expire authorize rename routes create-node find-device remove-node; do
    [[ "$output" == *"$c"* ]]
  done
}

@test "002 十一子命令各自 --help 退出 0 且有用法输出" {
  local c
  for c in up down status list-devices expire authorize rename routes create-node find-device remove-node; do
    run ts_cli "$c" --help
    [ "$status" -eq 0 ]
    [ -n "$output" ]
  done
}

@test "003 未知子命令退出码 2 且提示用法" {
  run ts_cli bogus-cmd
  [ "$status" -eq 2 ]
  [[ "$output" == *"未知子命令"* ]]
}

@test "004 迁移保真：lib.sh 函数签名与迁移前基线一致（diff 断言）" {
  local expected new
  expected='load_dev_vars() {
ts_api() {
find_device_id() {
retry_until() {'
  new="$(grep -E '^[a-zA-Z_]+\(\)' "$TS_TS_ROOT/lib.sh")"
  [ "$new" = "$expected" ]
}

@test "005 load_dev_vars：.dev.vars 可选 + env 优先" {
  local tmp; tmp="$(mktemp -d)"
  printf 'TS_API_KEY=from-file\nTS_EXTRA=vv\n' > "$tmp/.dev.vars"
  run env TS_API_KEY=from-env bash -c '. "$1/lib.sh"; TS_DIR="$2"; load_dev_vars; printf "%s|%s" "$TS_API_KEY" "${TS_EXTRA:-unset}"' _ "$TS_TS_ROOT" "$tmp"
  [ "$status" -eq 0 ]
  [ "$output" = "from-env|vv" ]
  run env -u TS_API_KEY bash -c '. "$1/lib.sh"; TS_DIR="$2"; load_dev_vars; printf "%s|%s" "$TS_API_KEY" "${TS_EXTRA:-unset}"' _ "$TS_TS_ROOT" "$tmp"
  [ "$status" -eq 0 ]
  [ "$output" = "from-file|vv" ]
  rm -rf "$tmp"
}

# ---------- W0-3：API 类命令在桩下的请求路径/方法断言 ----------

@test "006 list-devices：GET /tailnet/-/devices + 表格输出" {
  run ts_cli list-devices
  [ "$status" -eq 0 ]
  grep -q '^GET /tailnet/-/devices' "$MOCK_LOG"
  [[ "$output" == *"NAME"* ]]
  [[ "$output" == *"mockhost.example.ts.net"* ]]
  [[ "$output" == *"2222"* ]]
  [[ "$output" == *"100.64.0.11"* ]]
}

@test "007 expire <id>：POST /device/1111/expire" {
  run ts_cli expire 1111
  [ "$status" -eq 0 ]
  grep -q '^POST /device/1111/expire' "$MOCK_LOG"
  [[ "$output" == *"已请求密钥过期"* ]]
}

@test "008 expire <节点名>：解析 ID 后 POST /device/2222/expire" {
  run ts_cli expire mockpeer
  [ "$status" -eq 0 ]
  grep -q '^GET /tailnet/-/devices' "$MOCK_LOG"
  grep -q '^POST /device/2222/expire' "$MOCK_LOG"
}

@test "009 authorize：POST /device/3333/authorize" {
  run ts_cli authorize 3333
  [ "$status" -eq 0 ]
  grep -q '^POST /device/3333/authorize' "$MOCK_LOG"
  [[ "$output" == *"已请求授权"* ]]
}

@test "010 rename：POST /device/3333/rename body name=<新名>" {
  run ts_cli rename 3333 newname
  [ "$status" -eq 0 ]
  grep -q '^POST /device/3333/rename body={"name":"newname"}' "$MOCK_LOG"
  [[ "$output" == *"已请求改名"* ]]
}

@test "010b rename 参数不足退出码 2" {
  run ts_cli rename 3333
  [ "$status" -eq 2 ]
}

@test "011 routes：GET /tailnet/-/routes + 列表输出" {
  run ts_cli routes
  [ "$status" -eq 0 ]
  grep -q '^GET /tailnet/-/routes' "$MOCK_LOG"
  [[ "$output" == *"10.66.0.0/24"* ]]
  [[ "$output" == *"10.77.0.0/24"* ]]
  [[ "$output" == *"PREFIX"* ]]
}

# ---------- W0-3：CLI 类命令在 mock tailscale 下透传 ----------

@test "012 status：透传 tailscale status --json" {
  run ts_cli status --json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"HostName":"mockhost"'* ]]
}

@test "013 down：透传 tailscale down（无参裸跑）" {
  run ts_cli down
  [ "$status" -eq 0 ]
  [[ "$output" == *"[mock-tailscale] down"* ]]
  [[ "$output" == *"已下线"* ]]
}

@test "020 status --container：docker 垫片透传" {
  run ts_cli status --container c1 --json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"HostName":"mockhost"'* ]]
}

@test "021 find-device 透传输出设备 ID" {
  run ts_cli find-device mockpeer
  [ "$status" -eq 0 ]
  [ "$output" = "2222" ]
}

# ---------- 端到端（mock 桩下完整业务流） ----------

@test "014 create-node 端到端：本机已同名 → 复用不重建" {
  run ts_cli create-node --name mockhost
  [ "$status" -eq 0 ]
  [[ "$output" == *"本机已是节点 mockhost"* ]]
  [[ "$output" == *"100.64.0.10"* ]]
  ! grep -q '^DELETE' "$MOCK_LOG"
}

@test "015 remove-node 端到端：DELETE + 名称释放闭环" {
  run ts_cli remove-node mockpeer
  [ "$status" -eq 0 ]
  grep -q '^DELETE /device/2222' "$MOCK_LOG"
  [[ "$output" == *"已请求删除 mockpeer (2222)"* ]]
  [[ "$output" == *"名称 mockpeer 已释放"* ]]
}

# ---------- W0-2：magpie-gw 薄壳断言 ----------

@test "016 薄壳透传：magpie-gw find-device.sh 经 common/ts 输出 ID" {
  run bash "$GW_SHELLS/find-device.sh" mockpeer
  [ "$status" -eq 0 ]
  [ "$output" = "2222" ]
}

@test "017 薄壳透传：magpie-gw up.sh --container 端到端（docker 垫片）" {
  run bash "$GW_SHELLS/up.sh" --container c1 --hostname mockhost
  [ "$status" -eq 0 ]
  [[ "$output" == *"[mock-tailscale] up --hostname=mockhost"* ]]
  [[ "$output" == *"mockhost"* ]]
}

@test "018 薄壳静态断言：六件仅转发无业务逻辑（grep + 行数上限）" {
  local f p
  for f in lib up down create-node find-device remove-node; do
    p="$GW_SHELLS/$f.sh"
    [ -f "$p" ]
    grep -q 'common/ts' "$p"
    if grep -Eq 'ts_api\(|find_device_id|retry_until|load_dev_vars|jq |curl ' "$p"; then
      echo "薄壳含业务逻辑残留: $p" >&2
      return 1
    fi
    [ "$(wc -l < "$p")" -le 14 ]
  done
}

@test "019 语法检查：bash -n 全部新改脚本退出码 0" {
  local f
  for f in "$TS_TS_ROOT/lib.sh" "$TS_TS_ROOT/ts-cli" \
           "$TS_TS_ROOT/up.sh" "$TS_TS_ROOT/down.sh" "$TS_TS_ROOT/create-node.sh" \
           "$TS_TS_ROOT/find-device.sh" "$TS_TS_ROOT/remove-node.sh" \
           "$GW_SHELLS/lib.sh" "$GW_SHELLS/up.sh" "$GW_SHELLS/down.sh" \
           "$GW_SHELLS/create-node.sh" "$GW_SHELLS/find-device.sh" "$GW_SHELLS/remove-node.sh" \
           "$TS_TESTS_DIR/mock-tailscale" "$TS_TESTS_DIR/mock-curl" "$TS_TESTS_DIR/docker" \
           "$TS_TESTS_DIR/sudo" "$TS_TESTS_DIR/run-tests.sh"; do
    bash -n "$f" || { echo "语法错误: $f" >&2; return 1; }
  done
}
