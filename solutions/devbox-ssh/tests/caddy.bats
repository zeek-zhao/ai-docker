#!/usr/bin/env bats
# =============================================================================
# caddy.bats —— 组件：Caddy 统一反代（SP-DVBOX-004 §5）
# 覆盖：caddy validate；主门户 200/302/308；8081/8082 上游健康；https 自签握手
# =============================================================================
setup() {
  HOST="${SMOKE_HOST:-127.0.0.1}"
  PORT="${WEB_PORT:-8000}"
  BASE="${DEVBOX_BURL:-https://${HOST}:${PORT}}"   # v20-AC：全站 https（自签，curl 带 -k）
  for C in /run/devbox/Caddyfile.gen /etc/devbox/caddy/Caddyfile /etc/caddy/Caddyfile; do
    [ -f "$C" ] && CADDY_CONF="$C" && break
  done
}

@test "caddy: validate passes on effective config" {
  [ -n "${CADDY_CONF:-}" ] || skip "未找到 Caddyfile"
  run caddy validate --config "$CADDY_CONF"
  [ "$status" -eq 0 ]
}

@test "caddy: main portal answers 200/302/308" {
  code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 8 "$BASE/")"
  [ "$code" = "200" ] || [ "$code" = "302" ] || [ "$code" = "308" ]
}

@test "caddy: fileshare upstream 8081 healthy" {
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://${HOST}:8081/file-share/")"
  [ "$code" != "000" ] && [ "$code" -lt 500 ]
}

@test "caddy: sysview upstream 8082 healthy" {
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://${HOST}:8082/sys-share/")"
  [ "$code" != "000" ] && [ "$code" -lt 500 ]
}

@test "caddy: self-signed https handshake (CN=devbox) when TLS enabled" {
  [ -f /var/lib/devbox/tls/cert.pem ] || skip "TLS 未启用（无自签证书）"
  out="$(timeout 8 openssl s_client -connect "${HOST}:${PORT}" -servername devbox </dev/null 2>/dev/null)"
  echo "$out" | grep -q 'BEGIN CERT'
  echo "$out" | grep -qE 'CN ?= ?devbox'   # v20-AC：openssl subject 输出含空格
}
