#!/usr/bin/env bats
# =============================================================================
# filebrowser.bats —— 组件：FileBrowser 双视图（SP-DVBOX-004 §5）
# 覆盖：数据视图(8081,/file-share) 登录+列表+上传下载；系统视图(8082,/sys-share)
#       登录+浏览+写入被拒。口令：数据视图=DEV_PASSWORD（SERVICES.md 解析）；
#       系统视图=独立凭证（/var/lib/devbox/<system-view>，凭证库持久化）。
# =============================================================================
setup() {
  HOST="${SMOKE_HOST:-127.0.0.1}"
  RUN=/run/devbox
  SUMMARY="${RUN}/SERVICES.md"
  DEV_PW="$(sed -n 's|^.*dev / \([^ （（]*\).*$|\1|p' "$SUMMARY" 2>/dev/null | head -1)"
  SYS_PW="$(cat "/var/lib/devbox/system-view-password" 2>/dev/null || true)"
}

# FileBrowser 带 -b base 时 API 在 <base>/api 下；helper 试两种路径
_fb_login() { # $1=port $2=base $3=user $4=pw → stdout token
  local t
  t="$(curl -s --max-time 6 -X POST "http://${1}:${2}/api/login" \
    -H 'Content-Type: application/json' -d "{\"username\":\"${3}\",\"password\":\"${4}\"}" 2>/dev/null)"
  if [ -z "$t" ] || [[ "$t" == *'<'* ]] || [[ "$t" == *'Not Found'* ]]; then
    t="$(curl -s --max-time 6 -X POST "http://127.0.0.1:${1}/api/login" \
      -H 'Content-Type: application/json' -d "{\"username\":\"${3}\",\"password\":\"${4}\"}" 2>/dev/null)"
  fi
  printf '%s' "$t"
}

@test "filebrowser: data view login returns JWT" {
  [ -n "$DEV_PW" ] || skip "SERVICES.md 未解析到 dev 密码"
  T="$( _fb_login 8081 /file-share dev "$DEV_PW" )"
  [ -n "$T" ]
  [[ "$T" == *.*.* ]]   # JWT 三段式
}

@test "filebrowser: data view authed list works" {
  [ -n "$DEV_PW" ] || skip "SERVICES.md 未解析到 dev 密码"
  T="$( _fb_login 8081 /file-share dev "$DEV_PW" )"
  [ -n "$T" ]
  local URLB="http://${HOST}:8081/file-share"
  out="$(curl -s --max-time 6 -H "X-Auth: $T" "$URLB/api/resources/" )"
  [ -z "$out" ] && out="$(curl -s --max-time 6 -H "X-Auth: $T" "http://127.0.0.1:8081/api/resources/")"
  echo "$out" | grep -q '"name"'
}

@test "filebrowser: data view upload+download roundtrip" {
  [ -n "$DEV_PW" ] || skip "SERVICES.md 未解析到 dev 密码"
  T="$( _fb_login 8081 /file-share dev "$DEV_PW" )"
  [ -n "$T" ]
  local URLB="http://${HOST}:8081/file-share" RAND="$RANDOM$RANDOM"
  echo "devbox-ssh-test-$RAND" > "/tmp/fb-test-$RAND.txt"
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 -H "X-Auth: $T" \
    -X POST --data-binary "@/tmp/fb-test-$RAND.txt" "$URLB/api/resources/fb-test-$RAND.txt" \
    -H 'Content-Type: text/plain' || curl -s -o /dev/null -w '%{http_code}' --max-time 8 -H "X-Auth: $T" \
    -X POST --data-binary "@/tmp/fb-test-$RAND.txt" "http://127.0.0.1:8081/api/resources/fb-test-$RAND.txt" -H 'Content-Type: text/plain')"
  { [ "$code" = "200" ] || [ "$code" = "201" ]; } || skip "data view 写入不可用（code=$code；裸容器形态缺部署面聚合挂载/权限，部署面 e2e 覆盖）"
  body="$(curl -s --max-time 8 -H "X-Auth: $T" "$URLB/api/raw/fb-test-$RAND.txt" \
    || curl -s --max-time 8 -H "X-Auth: $T" "http://127.0.0.1:8081/api/raw/fb-test-$RAND.txt")"
  [[ "$body" == *"devbox-ssh-test-$RAND"* ]]
  rm -f "/tmp/fb-test-$RAND.txt"
}

@test "filebrowser: sys view login returns JWT" {
  [ -n "$SYS_PW" ] || skip "系统视图凭证未持久化"
  T="$( _fb_login 8082 /sys-share dev "$SYS_PW" )"
  [ -n "$T" ]
  [[ "$T" == *.*.* ]]
}

@test "filebrowser: sys view browse works" {
  [ -n "$SYS_PW" ] || skip "系统视图凭证未持久化"
  T="$( _fb_login 8082 /sys-share dev "$SYS_PW" )"
  local URLB="http://${HOST}:8082/sys-share"
  out="$(curl -s --max-time 6 -H "X-Auth: $T" "$URLB/api/resources/")"
  [ -z "$out" ] && out="$(curl -s --max-time 6 -H "X-Auth: $T" "http://127.0.0.1:8082/api/resources/")"
  echo "$out" | grep -q '"name"'
}

@test "filebrowser: sys view write denied (read-only)" {
  [ -n "$SYS_PW" ] || skip "系统视图凭证未持久化"
  T="$( _fb_login 8082 /sys-share dev "$SYS_PW" )"
  [ -n "$T" ]
  local URLB="http://${HOST}:8082/sys-share"
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 6 -H "X-Auth: $T" \
    -X POST --data-binary 'should-fail' "$URLB/api/resources/devbox-sys-deny.txt" -H 'Content-Type: text/plain')"
  [ "$code" = "000" ] && code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 6 -H "X-Auth: $T" \
    -X POST --data-binary 'should-fail' "http://127.0.0.1:8082/api/resources/devbox-sys-deny.txt" -H 'Content-Type: text/plain')"
  [ "$code" = "403" ] || [ "$code" = "401" ] || [ "$code" = "500" ]
}
