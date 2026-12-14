#!/usr/bin/env bash
# tailscale 工具公共函数库（common/ts）：被本目录各脚本与 ts-cli source
# W0-2/TS-01 自 solutions/magpie-gw/tools/tailscale/scripts/ 迁移，函数签名与原版一致
# shellcheck shell=bash

# TS_DIR 解析适配 common/ts 新路径：库目录自身即 common/ts（.dev.vars 置于本目录，可选）
TS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 加载 .dev.vars（KEY=VALUE）；W0-2 语义升级：可选文件 + env 优先——
# 仅当环境变量尚未设置时才从文件导入，已有 env（如 deploy-up 渲染注入的
# TS_API_KEY/TS_AUTHKEY）永不被文件覆盖；文件不存在时静默跳过。
# 文件位置：common/ts/.dev.vars（参考 README）
load_dev_vars() {
  local f="$TS_DIR/.dev.vars"
  [ -f "$f" ] || return 0
  local k v
  while IFS='=' read -r k v; do
    [[ "$k" =~ ^[[:space:]]*# ]] && continue
    [ -z "$k" ] && continue
    [ "${!k+set}" = "set" ] && continue   # env 优先
    export "$k=${v//[$'\r']}"
  done < "$f"
}

# Admin API：ts_api <method> <path>，输出响应体
# 基址默认官方 API；离线测试经 env TS_API_ENDPOINT 覆写指向本地桩（W0-4）
ts_api() {
  local method="$1" path="$2" body="${3:-}"
  local ep="${TS_API_ENDPOINT:-https://api.tailscale.com/api/v2}"
  : "${TS_API_KEY:?需配置 TS_API_KEY（env 或 common/ts/.dev.vars，登记名见 docs/19）}"
  if [ -n "$body" ]; then
    curl -s -X "$method" -u "${TS_API_KEY}:" -H 'Content-Type: application/json' -d "$body" \
      "${ep}${path}"
  else
    curl -s -X "$method" -u "${TS_API_KEY}:" \
      "${ep}${path}"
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
