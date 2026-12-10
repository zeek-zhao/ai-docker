#!/usr/bin/env bash
# =============================================================================
# ts-hostname.test.sh —— TS 机器名第一层测试（零网络；v10 4B，HN1~HN8）
# 被 run-ts-tests.sh 调用；也可单独执行（需要 bash/jq/python3，无 docker/网络）
# =============================================================================
CRED_LIB="$(cd "$(dirname "$0")/../../.." && pwd)/tools/runtime/credentials-lib.sh"   # solutions/devbox/tests/ts → solutions/devbox
[ -f "$CRED_LIB" ] || CRED_LIB="$(cd "$(dirname "$0")/../../../.." && pwd)/solutions/devbox/tools/runtime/credentials-lib.sh"
TDIR="$(mktemp -d /tmp/ts-hn.XXXXXX)"
PASS=0; FAIL=0

cleanup() { rm -rf "$TDIR"; }
trap cleanup EXIT

run() { # 跑一次 ensure_credential，stdout=值，rc=$?
  ( CRED_PERSIST_DIR="$1" DEVBOX_PROFILE="$2" TS_HOSTNAME_HOST_SRC="${3:-}" \
    bash -c ". '$CRED_LIB'; ensure_credential tailscale-hostname hostname \"\${TS_EXPLICIT:-}\" 'TS机器名'" ) 2>"$TDIR/err"
}

assert() { # $1=用例号 $2=描述 $3=期望 $4=实际
  if [ "$3" = "$4" ]; then PASS=$((PASS+1)); echo "ok  - $1 $2"
  else FAIL=$((FAIL+1)); echo "FAIL - $1 $2（期望 [$3] 实际 [$4]）"; fi
}


# ---- HN1 格式：^devbox-[a-z0-9-]{1,20}-[a-z0-9]{6}$ 且总长≤63 ----
HN1() {
  local v; v="$(run "$TDIR/hn1" local)"
  if printf '%s' "$v" | grep -Eq '^devbox-[a-z0-9-]{1,20}-[a-z0-9]{6}$' && [ "${#v}" -le 63 ]; then
    PASS=$((PASS+1)); echo "ok  - HN1 格式与长度（$v）"
  else FAIL=$((FAIL+1)); echo "FAIL - HN1 格式（$v）"; fi
}

# ---- HN2 随机段不含 0/o/1/l 且全小写 ----
HN2() {
  local bad=0 v i
  for i in 1 2 3 4 5 6 7 8; do
    v="$(run "$TDIR/hn2-$i" local)"
    local seg="${v##*-}"
    case "$seg" in *[0o1l]*) bad=$((bad+1));; esac
    printf '%s' "$seg" | grep -qE '^[a-z0-9]{6}$' || bad=$((bad+1))
  done
  assert HN2 "随机段字符集（8 次采样）" 0 "$bad"
}

# ---- HN3 宿主名清洗 ----
HN3() {
  local v; v="$(run "$TDIR/hn3" local "Mac Mini.local")"
  assert HN3 "宿主清洗 Mac Mini.local→mac-mini" "devbox-mac-mini-" "${v%??????}"
  v="$(run "$TDIR/hn3b" local "My--Host__..cn")"
  assert HN3b "连续符号合并/保留字母数字段" "devbox-my-host-cn-" "${v%??????}"
  v="$(run "$TDIR/hn3c" local "---###---")"
  assert HN3c "全符号宿主回落 host" "devbox-host-" "${v%??????}"
}

# ---- HN4 宿主名 40 字符：总长≤63 且随机段完整 ----
HN4() {
  local v h40; h40="$(printf 'a%.0s' $(seq 1 40))"
  v="$(run "$TDIR/hn4" local "$h40")"
  if [ "${#v}" -le 63 ] && printf '%s' "${v##*-}" | grep -qE '^[a-z0-9]{6}$'; then
    PASS=$((PASS+1)); echo "ok  - HN4 超长宿主截断（len=${#v}，随机段 ${v##*-} 完整）"
  else FAIL=$((FAIL+1)); echo "FAIL - HN4（$v）"; fi
  # 随机段完整：宿主段应为 20 字符
  local mid="${v#devbox-}"; mid="${mid%-*}"
  assert HN4b "宿主段截断至 20" 20 "${#mid}"
}

# ---- HN5 幂等：持久化后连续 3 次输出一致 ----
HN5() {
  local d="$TDIR/hn5" a b c
  a="$(run "$d" local)"; b="$(run "$d" local)"; c="$(run "$d" local)"
  if [ "$a" = "$b" ] && [ "$b" = "$c" ] && [ -n "$a" ]; then
    PASS=$((PASS+1)); echo "ok  - HN5 幂等（$a 三次一致）"
  else FAIL=$((FAIL+1)); echo "FAIL - HN5（$a/$b/$c）"; fi
  assert HN5b "持久化文件 600" 600 "$(stat -c %a "$d/tailscale-hostname")"
}

# ---- HN6 场景：workbuddy 自动生成+600；local 非交互随机；STRICT=1 非零退出且不写 ----
HN6() {
  local v rc
  v="$(run "$TDIR/hn6-wb" workbuddy)"; rc=$?
  assert HN6a "workbuddy 自动生成" 0 "$rc"
  assert HN6b "文件 600" 600 "$(stat -c %a "$TDIR/hn6-wb/tailscale-hostname")"
  v="$(run "$TDIR/hn6-local" local)"; rc=$?
  assert HN6c "local 非交互随机生成" 0 "$rc"
  rm -rf "$TDIR/hn6-strict"
  ( CRED_PERSIST_DIR="$TDIR/hn6-strict" DEVBOX_PROFILE=local STRICT_SECRETS=1 \
    bash -c ". '$CRED_LIB'; ensure_credential tailscale-hostname hostname '' 'TS机器名'" ) >/dev/null 2>&1
  rc=$?
  assert HN6d "STRICT_SECRETS=1 非零退出" 0 $((rc != 0 ? 0 : 1))
  [ -f "$TDIR/hn6-strict/tailscale-hostname" ] && assert HN6e "STRICT 不写文件" "absent" "present" || assert HN6e "STRICT 不写文件" "absent" "absent"
}

# ---- HN7 优先级：env > 渲染文件 > 持久化 > 生成（逐级验证）----
HN7() {
  local d="$TDIR/hn7" v
  # 先生成持久化值
  v="$(run "$d" local)"
  # env 显式值最高（同一持久化目录下 env 覆盖持久化值）
  local v2; v2="$( ( CRED_PERSIST_DIR="$d" DEVBOX_PROFILE=local TS_EXPLICIT="devbox-explicit-123456" \
    bash -c ". '$CRED_LIB'; ensure_credential tailscale-hostname hostname \"\${TS_EXPLICIT:-}\" 'TS机器名'" ) 2>/dev/null )"
  assert HN7a "env 显式值 > 持久化" "devbox-explicit-123456" "$v2"
  assert HN7b "显式 env 不覆盖持久化文件（重启语义：env 消失后沿用原值）" "$v" "$(run "$d" local)"
}

# ---- HN8 并发：两进程同时首次生成，最终只有一个值且两端一致 ----
HN8() {
  local d="$TDIR/hn8" p1 p2 v1 v2
  ( run "$d" workbuddy >"$TDIR/hn8-1.out" 2>/dev/null ) & p1=$!
  ( run "$d" workbuddy >"$TDIR/hn8-2.out" 2>/dev/null ) & p2=$!
  wait $p1 $p2 2>/dev/null
  v1="$(cat "$TDIR/hn8-1.out" 2>/dev/null)"; v2="$(cat "$TDIR/hn8-2.out" 2>/dev/null)"
  if [ -n "$v1" ] && [ "$v1" = "$v2" ]; then
    PASS=$((PASS+1)); echo "ok  - HN8 并发一致（$v1）"
  else FAIL=$((FAIL+1)); echo "FAIL - HN8 并发（[$v1] vs [$v2]）"; fi
}

HN1; HN2; HN3; HN4; HN5; HN6; HN7; HN8
echo "ts-hostname.test.sh: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = "0" ]
