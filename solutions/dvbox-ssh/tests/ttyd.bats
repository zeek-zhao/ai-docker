#!/usr/bin/env bats
# =============================================================================
# ttyd.bats —— 组件：ttyd Web 终端（SP-DVBOX-004 §5）
# 覆盖：:7681 HTTP 200；websocket 升级头；-b /term 路由生效
# =============================================================================
setup() {
  HOST="${SMOKE_HOST:-127.0.0.1}"
}

@test "ttyd: process running with -b /term" {
  pgrep -f '[t]tyd' >/dev/null
}

@test "ttyd: :7681 /term/ HTTP 200" {
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://${HOST}:7681/term/")"
  [ "$code" = "200" ]
}

@test "ttyd: websocket upgrade handshake on /term/ws" {
  out="$(curl -si --max-time 5 \
    -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
    -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H 'Sec-WebSocket-Version: 13' \
    "http://${HOST}:7681/term/ws" | head -1)"
  [[ "$out" == *101* ]]
}
