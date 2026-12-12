#!/usr/bin/env bash
# devbox-ssh Bats 测试入口（BTS-001 v4.0 · SP-DVBOX-004）：把用例拷进容器执行（bats 为镜像内置，位于 nvm node bin）
# 用法：./tests/run-tests.sh [容器名] [用例...]
#   不带用例：默认跑全部 v4 用例（smoke/components/vpn/mounts/entry-matrix/policy）
#   指定用例：./tests/run-tests.sh devbox-ssh vpn.bats   # 只跑 VPN 专项
# 环境变量：WEB_PORT（缺省 8000）、SMOKE_HOST、DEVBOX_BURL、VPN_EXIT_IP（VP4 可选）
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
C="${1:-devbox-ssh}"; shift || true
PORT=${WEB_PORT:-8000}
command -v docker >/dev/null || { echo "需要 docker"; exit 1; }
docker ps --format '{{.Names}}' | grep -qx "$C" || { echo "容器 $C 未运行"; exit 1; }

# 待执行用例（v4 全集；ts-lan/magpie/dsh/v13/v17 已随剥离移除，归 devbox-ts/仓主仓回归）
CASES=("$@")
if [ "${#CASES[@]}" -eq 0 ]; then CASES=(config-schema.bats smoke.bats sshd.bats ttyd.bats caddy.bats filebrowser.bats homepage.bats xray.bats mounts.bats entry-matrix.bats san.bats policy.bats base-image.bats layer-config.bats vpn.bats); fi   # v20-AC：+config-schema（唯一配置源）
for f in "${CASES[@]}"; do
  [ -f "$HERE/$f" ] || { echo "用例不存在: $HERE/$f"; exit 1; }
done

# /tests 可能残留为同名文件（早期误拷），先清理再建目录
docker exec "$C" sh -c 'rm -rf /tests && mkdir -p /tests'
for f in "${CASES[@]}"; do docker cp "$HERE/$f" "$C:/tests/$f"; done

# bats 在 nvm node bin 下，exec 非登录 shell 需显式补 PATH
# docker exec 默认不透传宿主环境变量，DEVBOX_BURL/VPN_EXIT_IP/RUN_SKIP_CASES 等
# 一律 -e 显式透传；-e WEB_PORT：容器内 bats 读 PORT="${WEB_PORT:-8000}"，避免宿主发布端口污染
docker exec \
  -e SMOKE_HOST="${SMOKE_HOST:-127.0.0.1}" \
  -e SMOKE_WEB_PORT="$PORT" \
  -e WEB_PORT="$PORT" \
  -e DEVBOX_BURL="${DEVBOX_BURL:-}" \
  -e VPN_EXIT_IP="${VPN_EXIT_IP:-}" \
  -e RUN_SKIP_CASES="${RUN_SKIP_CASES:-0}" \
  -e LAN_PING_HOST="${LAN_PING_HOST:-}" \
  -e TS_PEER_100X="${TS_PEER_100X:-}" \
  -e TS_PEER_BURL="${TS_PEER_BURL:-}" \
  -e WB_LAN_IP="${WB_LAN_IP:-}" \
  -e WB_TS_IP="${WB_TS_IP:-}" \
  "$C" sh -c 'export PATH="$(ls -d /opt/nvm/versions/node/*/bin | head -1)":$PATH; export SMOKE_HOST="${SMOKE_HOST:-127.0.0.1}" SMOKE_WEB_PORT='"$PORT"'; bats --tap '"$(printf '%s ' "${CASES[@]/#//tests/}")"
