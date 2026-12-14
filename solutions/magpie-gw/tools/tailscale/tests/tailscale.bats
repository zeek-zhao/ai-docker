#!/usr/bin/env bats
# tailscale 工具集成测试（真环境直跑）
# 前提：ts-docker-node 容器已部署在线、宿主机已加入 tailnet、.dev.vars 已配置
# 运行: ./run-tests.sh [轮数]

# bats 版本兼容（docs/16 §7.4）：不依赖 BATS_TEST_FILENAME；ROOT 由 run-tests.sh 注入，兜底按测试文件路径推导
BASE_DIR="${ROOT:-$(cd "$(dirname "${BATS_TEST_FILENAME:-$0}")/.." && pwd)}"
[ -f "$BASE_DIR/scripts/lib.sh" ] || BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/lib.sh
. "$BASE_DIR/scripts/lib.sh"
load_dev_vars

CONTAINER="${TS_TEST_CONTAINER:?需在 .dev.vars 配置 TS_TEST_CONTAINER}"
PEER_NAME="${TS_TEST_PEER_NAME:?需在 .dev.vars 配置 TS_TEST_PEER_NAME}"
THROWAWAY="ts-throwaway-bats"

ts()    { docker exec "$CONTAINER" tailscale "$@"; }
hostj() { tailscale status --json | jq -r "$1"; }
ctj()   { ts status --json | jq -r "$1"; }

setup() {
  export TS_API_KEY   # bats 子进程可见
}

@test "001 主机 tailscaled 在线且 Self.Online=true" {
  [ "$(hostj '.Self.Online')" = "true" ]
}

@test "002 容器节点在线且 Self.Online=true" {
  [ "$(ctj '.Self.Online')" = "true" ]
}

@test "003 主机 Tailscale IP 是 100.x 格式" {
  local ip; ip=$(tailscale ip -4)
  [[ "$ip" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "004 容器 Tailscale IP 是 100.x 格式" {
  local ip; ip=$(ts ip -4)
  [[ "$ip" =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "005 主机视角能看到容器节点且主机名正确" {
  local cname; cname=$(ctj '.Self.HostName')
  [ "$(tailscale status --json | jq -r --arg n "$cname" '.Peer[] | select(.HostName==$n) | .HostName')" = "$cname" ]
}

@test "006 容器视角能看到 peer 节点（peer 列表非空）" {
  [ "$(ctj '.Peer | length')" -ge 1 ]
}

@test "007 主机 -> 容器 tailscale ping 连通（含控制面延迟重试）" {
  local ip; ip=$(ts ip -4)
  retry_until 12 10 tailscale ping --c 1 "$ip"
  tailscale ping --c 2 "$ip" | grep -q pong
}

@test "008 容器 -> peer tailscale ping 连通" {
  local ip; ip=$(tailscale ip -4)
  retry_until 6 10 docker exec "$CONTAINER" tailscale ping --c 1 "$ip"
}

@test "009 find-device.sh 能查到容器节点 ID（重试机制生效）" {
  run "$BASE_DIR/scripts/find-device.sh" "$(ctj '.Self.HostName')"
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^[0-9]+$ ]]
}

@test "010 Admin API 设备列表包含容器与 peer 节点" {
  local body n1 n2
  body=$(ts_api GET /tailnet/-/devices)
  n1=$(echo "$body" | jq -r --arg n "$(ctj '.Self.HostName')"  '[.devices[] | select(.name|startswith(($n|ascii_downcase)))]|length')
  n2=$(echo "$body" | jq -r --arg n "$PEER_NAME" '[.devices[] | select(.name|startswith(($n|ascii_downcase)))]|length')
  [ "$n1" -ge 1 ] && [ "$n2" -ge 1 ]
}

@test "011 KeyExpiry 未过期（主机与容器）" {
  local now h e; now=$(date +%s)
  h=$(hostj '.Self.KeyExpiry | sub("\\.[0-9]+Z$"; "Z") | sub(" "; "T") | fromdateiso8601 // 0')
  [ "$h" -gt "$now" ]
  e=$(ctj '.Self.KeyExpiry | sub("\\.[0-9]+Z$"; "Z") | sub(" "; "T") | fromdateiso8601 // 0')
  [ "$e" -gt "$now" ]
}

@test "012 容器 down -> up 循环后身份与连通性恢复" {
  local id ip
  id=$(ctj '.Self.ID'); ip=$(ts ip -4)
  ts down; sleep 5; ts up
  retry_until 12 10 tailscale ping --c 1 "$ip"
  [ "$(ctj '.Self.ID')" = "$id" ]
  [ "$(ts ip -4)" = "$ip" ]
}

@test "013 容器重启持久化：节点 ID 与 IP 不变" {
  local id ip
  id=$(ctj '.Self.ID'); ip=$(ts ip -4)
  docker restart "$CONTAINER" >/dev/null
  # Online 状态受控制面延迟影响，需重试等待
  retry_until 12 10 bash -c "docker exec $CONTAINER tailscale status --json | jq -e '.Self.Online == true' >/dev/null"
  [ "$(docker exec "$CONTAINER" tailscale status --json | jq -r '.Self.Online')" = "true" ]
  [ "$(docker exec "$CONTAINER" tailscale status --json | jq -r '.Self.ID')" = "$id" ]
  [ "$(docker exec "$CONTAINER" tailscale ip -4)" = "$ip" ]
}

@test "014 临时节点创建 -> API 删除 -> 名称释放闭环" {
  docker run -d --rm --name "$THROWAWAY" --cap-add=NET_ADMIN \
    --device /dev/net/tun:/dev/net/tun \
    -e TS_HOSTNAME="$THROWAWAY" -e TS_AUTHKEY="$TS_AUTHKEY" \
    -e TS_STATE_DIR=/var/lib/tailscale \
    tailscale/tailscale:latest >/dev/null
  local dev_id=""
  dev_id=$(find_device_id "$THROWAWAY" 120) || { docker rm -f "$THROWAWAY" >/dev/null 2>&1 || true; fail "120s 内未查到临时节点"; }
  local code; code=$(ts_api DELETE "/device/${dev_id}" >/dev/null; echo $?)
  [ "$code" = "0" ]
  sleep 10
  [ -z "$(find_device_id "$THROWAWAY" 0 2>/dev/null || true)" ]
  docker rm -f "$THROWAWAY" >/dev/null 2>&1 || true
}

@test "015 同名冲突判断：本机名与容器名不重叠" {
  [ "$(hostj '.Self.HostName')" != "$(ctj '.Self.HostName')" ]
}

teardown() {
  docker rm -f "$THROWAWAY" >/dev/null 2>&1 || true
}
