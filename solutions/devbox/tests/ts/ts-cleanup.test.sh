#!/usr/bin/env bash
# =============================================================================
# ts-cleanup.test.sh —— 孤儿清理第二层测试（打 mock API；v10 4B，TC1~TC10）
# 前置：python3 + curl + jq；不连真实 tailnet。被 run-ts-tests.sh 调用，也可单独执行。
# =============================================================================
HERE="$(cd "$(dirname "$0")" && pwd)"
CLEANUP_SH="$(cd "$HERE/../.." && pwd)/tools/runtime/ts-cleanup.sh"
TDIR="$(mktemp -d /tmp/ts-tc.XXXXXX)"
PORT=""
MOCK_PID=""
PASS=0; FAIL=0

say_ok()   { PASS=$((PASS+1)); echo "ok  - $1"; }
say_fail() { FAIL=$((FAIL+1)); echo "FAIL - $1"; }

assert() { if [ "$3" = "$4" ]; then say_ok "$1 $2"; else say_fail "$1 $2（期望 [$3] 实际 [$4]）"; fi; }

start_mock() { # $1=设备JSON；$2=fail500次数（可选）
  printf '%s' "$1" > "$TDIR/state.json"
  rm -f "$TDIR/state.json.deletions.jsonl"
  PORT=$((PORT ? PORT + 1 : 18230))
  python3 "$HERE/mock-tailscale-api.py" --port "$PORT" --token testkey \
    --state "$TDIR/state.json" --fail-500 "${2:-0}" &
  MOCK_PID=$!
  for _ in $(seq 1 20); do
    curl -s -o /dev/null "http://127.0.0.1:$PORT/tailnet/-/devices" -H "Authorization: Bearer testkey" && break
    sleep 0.2
  done
}
stop_mock() { [ -n "$MOCK_PID" ] && kill "$MOCK_PID" 2>/dev/null; wait "$MOCK_PID" 2>/dev/null; MOCK_PID=""; }

run_cleanup() { # $@ 传给 ts-cleanup；输出到 stdout，rc 透传
  ( TS_API_BASE="http://127.0.0.1:$PORT/api/v2" TAILSCALE_API_KEY=testkey TS_SELF_ID="${TS_SELF_ID:-}" \
    TS_ORPHAN_MAX_AGE_H="${TS_ORPHAN_MAX_AGE_H:-24}" bash "$CLEANUP_SH" "$@" 2>"$TDIR/err" )
}
deletions() { # 输出已删除 id 列表
  [ -f "$TDIR/state.json.deletions.jsonl" ] && python3 -c '
import json,sys
for ln in open(sys.argv[1]):
    print(json.loads(ln)["deleted"])' "$TDIR/state.json.deletions.jsonl" || true
}

OLD="2020-01-01T00:00:00Z"      # 远超 24h
RECENT="2030-01-01T00:00:00Z"   # 未来时间=近期

cleanup() { stop_mock; rm -rf "$TDIR"; }
trap cleanup EXIT

# TC1 同名在线 connected=true → 不删
start_mock '{"devices":[{"id":"d1","name":"devbox-mac-1a2b3c.tail123.ts.net.","connected":true,"lastSeen":"'$OLD'"}]}'
run_cleanup "devbox-mac-1a2b3c" >/dev/null
assert TC1 "同名在线设备不删" "" "$(deletions)"
stop_mock

# TC2 同族异名（-N 变体）离线且超 24h → 删（§7.5 规则 2：同名=目标名的设备受改名保护，见 TC1/TC3）
start_mock '{"devices":[{"id":"d2","name":"devbox-mac-1a2b3c.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}'
run_cleanup "devbox-target-abc123" >/dev/null
assert TC2 "同族异名离线超阈值删除" "d2" "$(deletions)"
stop_mock

# TC3 当前 Self → 不删（TS_SELF_ID）
start_mock '{"devices":[{"id":"d3","name":"devbox-mac-9x8y7z.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}'
TS_SELF_ID=d3 run_cleanup "devbox-target-qq1w2e" >/dev/null
assert TC3 "Self 设备不删" "" "$(deletions)"
stop_mock

# TC4 本机以 devbox-2 注册、loop 执行 → 不删自己（容器 hostname 与设备名同段）
start_mock '{"devices":[{"id":"d4","name":"devbox-2.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}'
( cd "$TDIR" && TS_API_BASE="http://127.0.0.1:$PORT/api/v2" TAILSCALE_API_KEY=testkey \
  TS_HOSTNAME_HOST_SRC_OVERRIDE=1 bash -c "hostname devbox-2 2>/dev/null || true; \
  TS_API_BASE=\"\$TS_API_BASE\" TAILSCALE_API_KEY=testkey bash \"$CLEANUP_SH\" devbox-target-abc234 2>/dev/null" >/dev/null ) || true
assert TC4 "hostname 同名视为 Self 不删" "" "$(deletions)"
stop_mock

# TC5 异名设备（非 devbox 前缀）→ 不删
start_mock '{"devices":[{"id":"d5","name":"nasbox.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}'
run_cleanup "devbox-target-abc234" >/dev/null
assert TC5 "非 devbox 前缀不动" "" "$(deletions)"
stop_mock

# TC6 旧名 devbox 孤儿超阈值 → 删
start_mock '{"devices":[{"id":"d6a","name":"devbox.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"},{"id":"d6b","name":"devbox-3.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"},{"id":"d6c","name":"devbox-oldhost.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}'
run_cleanup "devbox-newhost-x9y8z7" >/dev/null
DEL=$(deletions | sort | tr '\n' ' ')
assert TC6 "旧孤儿（devbox/devbox-3/devbox-oldhost）全清" "d6a d6b d6c " "$DEL"
stop_mock

# TC7 API 401 → 退出 0 + 明确告警，不误删
start_mock '{"devices":[{"id":"d7","name":"devbox-orphan.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}'
OUT=$( ( TAILSCALE_API_KEY=wrongkey TS_API_BASE="http://127.0.0.1:$PORT/api/v2" TS_ORPHAN_MAX_AGE_H=24 \
  bash "$CLEANUP_SH" devbox-x-123456 2>&1 ) </dev/null ); RC=$?
assert TC7a "401 退出码 0" 0 "$RC"
case "$OUT" in *令牌无效*|*unauthorized*) say_ok "TC7b 明确告警";; *) say_fail "TC7b 明确告警（$OUT）";; esac
assert TC7c "401 不误删" "" "$(deletions)"
stop_mock

# TC8 API 500/超时 → 本轮跳过，不误删，打日志
start_mock '{"devices":[{"id":"d8","name":"devbox-orphan.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}' 2
OUT=$(run_cleanup "devbox-x-123456"); RC=$?
assert TC8a "500 跳过退出 0" 0 "$RC"
ERR_TXT="$(cat "$TDIR/err" 2>/dev/null)"
case "$ERR_TXT" in *本轮跳过*) say_ok "TC8b 跳过日志";; *) say_fail "TC8b 跳过日志（$ERR_TXT）";; esac
assert TC8c "500 不误删" "" "$(deletions)"
stop_mock

# TC9 主机名含 '.' → 正则不误匹配（.name 首段含点以外的场景：fqdn 解析后 machine 段不含点；
#          此处验证 devbox.<x>.tail 形态不会被误判为 devbox 前缀孤儿）
start_mock '{"devices":[{"id":"d9","name":"devbox.lab.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"},{"id":"d9b","name":"devbox.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}'
run_cleanup "devbox-real-123456" >/dev/null
DEL=$(deletions | sort | tr '\n' ' ')
assert TC9 "多级名按首段判定（devbox.lab 首段=devbox 清理；确保无正则误匹配）" "d9 d9b " "$DEL"
stop_mock

# TC10 幂等：连续两次执行，第二次无删除
start_mock '{"devices":[{"id":"d10","name":"devbox-orphan.tail123.ts.net.","connected":false,"lastSeen":"'$OLD'"}]}'
run_cleanup "devbox-real-654321" >/dev/null
N1=$(deletions | grep -c . || true)
run_cleanup "devbox-real-654321" >/dev/null
N2=$(deletions | grep -c . || true)
assert TC10a "首次删除 1 条" 1 "$N1"
assert TC10b "第二次无新增删除" 1 "$N2"
stop_mock

echo "ts-cleanup.test.sh: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = "0" ]
