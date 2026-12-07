#!/usr/bin/env sh
# ts-serve.sh —— 幂等配置 tailscale serve：宿主/域名端口 TS_SERVE_PORT(默认9999) → 容器内 Caddy 127.0.0.1:8080
# 背景：容器 userspace-networking 下，TS IP 同端口直连仅 8080 可达；serve 只按 MagicDNS Host 路由，
#      裸 100.x IP:9999 经 serve 会 404。IPv4 免 DNS 场景请用 http://100.x:8080（homepage 已出卡）。
# 运行时状态：容器重建后需重跑（entrypoint 在 ENABLE_TAILSCALE=1 时自动调用）。
set -eu
TS_SERVE_PORT="${TS_SERVE_PORT:-9999}"
TS_SOCKET="${TS_SOCKET:-/run/devbox/tailscaled.sock}"
if [ ! -S "$TS_SOCKET" ]; then
  echo "[ts-serve] tailscaled socket 不存在，跳过（未启用 TS？）" >&2
  exit 0
fi
tailscale --socket="$TS_SOCKET" serve --bg --https=443 http://127.0.0.1:8080 >/dev/null 2>&1 || true
tailscale --socket="$TS_SOCKET" serve --bg --http="$TS_SERVE_PORT" http://127.0.0.1:8080 >/dev/null 2>&1 || true
echo "[ts-serve] serve 已就绪：https://<MagicDNS域名>/（443，LE 证书）与 http://<MagicDNS域名>:${TS_SERVE_PORT}/ → 127.0.0.1:8080"
