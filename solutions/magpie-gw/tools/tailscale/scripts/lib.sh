#!/usr/bin/env bash
# tailscale 工具公共函数库：被 scripts/ 下各脚本 source
# shellcheck shell=bash

TS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# 加载 .dev.vars（KEY=VALUE），不覆盖已有环境变量；v20-P3：文件可选——
# magpie-gw 部署形态下 TS_API_KEY/TS_AUTHKEY 由 deploy-up 从备份 state 渲染注入 env，
# 仅独立调试时才需要本目录 .dev.vars（参考 README）
load_dev_vars() {
  local f="$TS_DIR/.dev.vars"
  [ -f "$f" ] || return 0
  while IFS='=' read -r k v; do
    [[ "$k" =~ ^[[:space:]]*# ]] && continue
    [ -z "$k" ] && continue
    export "$k=${v//[$'\r']}"
  done < "$f"
}

# Admin API：ghp_api <method> <path>，输出响应体
ts_api() {
  local method="$1" path="$2" body="${3:-}"
  : "${TS_API_KEY:?需在 .dev.vars 配置 TS_API_KEY}"
  if [ -n "$body" ]; then
    curl -s -X "$method" -u "${TS_API_KEY}:" -H 'Content-Type: application/json' -d "$body" \
      "https://api.tailscale.com/api/v2${path}"
  else
    curl -s -X "$method" -u "${TS_API_KEY}:" \
      "https://api.tailscale.com/api/v2${path}"
  fi
}

# 按名称查设备（小写 DNS 匹配 + 控制面延迟重试），输出 id；等待秒数为第 2 参数（默认 120）
find_device_id() {
  local name="$1" total="${2:-120}" waited=0 id
  while true; do
    id=$(ts_api GET /tailnet/-/devices | jq -r --arg n "$name" \
      '.devices[]? | select(.name | startswith(($n | ascii_downcase))) | .id' | head -1)
    [ -n "$id" ] && { echo "$id"; return 0; }
    [ "$waited" -ge "$total" ] && return 1
    sleep 10; waited=$((waited + 10))
  done
}

# 重试直到命令成功：retry_until <次数> <间隔秒> <命令...>
retry_until() {
  local n="$1" iv="$2"; shift 2
  local i
  for i in $(seq 1 "$n"); do
    if "$@" >/dev/null 2>&1; then return 0; fi
    sleep "$iv"
  done
  return 1
}

# 需要时加 sudo：目标为 tailscale CLI
TS_SUDO=""
if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then TS_SUDO="sudo"; fi
