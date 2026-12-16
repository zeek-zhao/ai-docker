#!/usr/bin/env bash
# 创建节点（指定名称），含同名冲突处理：
#   本机已同名 → 复用；非本机同名 → API 删除后重建
# 用法: ./create-node.sh --name <节点名> [--authkey <KEY>] [--host] [--container <容器名>]
#   --host            操作宿主机 tailscale（默认；容器内运行时自动识别）
#   --container NAME  通过 docker exec 在指定容器内操作
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_dev_vars
ts_load_token_file || true   # v27：TS_TOKEN_FILE（默认 /run/secrets/ts_token）导入 TS_AUTHKEY/TS_API_KEY（env 优先不覆盖）

NAME="" AUTHKEY="${TS_AUTHKEY:-}" TARGET=""
while [ $# -gt 0 ]; do
  case "$1" in
    --name) NAME="$2"; shift 2 ;;
    --authkey) AUTHKEY="$2"; shift 2 ;;
    --container) TARGET="$2"; shift 2 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done
[ -n "$NAME" ] || { echo "用法: $0 --name <节点名> [--authkey <KEY>] [--container <容器名>]" >&2; exit 2; }
[[ "$NAME" =~ ^[A-Za-z0-9]([A-Za-z0-9-])*$ ]] || { echo "错误：节点名只能包含字母、数字、连字符" >&2; exit 2; }

TS_CLI=(tailscale)
[ -n "$TARGET" ] && TS_CLI=(docker exec "$TARGET" tailscale); TS_SUDO="${TS_SUDO:-}"   # 显式默认空：容器内 root 无需 sudo（213 实证 sudo 挂死）

# 1) 本机识别：以 TS IP 匹配 API addresses（v20-P3：status 的 Self.ID 与 API id 不同源，
#    用它对比会永远不匹配 → 把自己当占用者删掉——2026-12-12 实测踩坑）
SELF_IP=$("${TS_CLI[@]}" ip -4 | head -1)
SELF_NAME=$("${TS_CLI[@]}" status --json 2>/dev/null | jq -r '.Self.HostName // empty') || SELF_NAME=""
DEVS=$(ts_api GET /tailnet/-/devices)
SELF_DID=$(printf '%s' "$DEVS" | jq -r --arg ip "$SELF_IP" \
  '.devices[]? | select((.addresses // []) | index($ip)) | .id' | head -1)
SELF_API_NAME=$(printf '%s' "$DEVS" | jq -r --arg ip "$SELF_IP" \
  '.devices[]? | select((.addresses // []) | index($ip)) | .name' | head -1)

# 1a) 服务端名漂移修复：本地自称 NAME 但服务端 FQDN 是 <NAME>-N（注册时同名被服务端改名）
#     → 先删除 tailnet 同名僵尸节点（否则 rename API 409 名字冲突），再 rename 回目标名
#     （v20-P4.2 顺序修正：rename→delete 顺序曾导致 rename 被旧节点占名拒绝）
SELF_SUFFIX="${SELF_API_NAME#*.}"   # tail0b7621.ts.net
_needs_rename=0
if [ -n "$SELF_DID" ] && [ "$SELF_NAME" = "$NAME" ] && [ "${SELF_API_NAME%%.*}" != "$NAME" ]; then _needs_rename=1; fi
if [ "$_needs_rename" = "1" ]; then
  OLD_IDS0="$(printf '%s' "$DEVS" | jq -r --arg n "${NAME}." --arg ip "$SELF_IP" \
    '.devices[]? | select((.name | ascii_downcase | startswith($n)) and ((.addresses // []) | index($ip) | not)) | .id')"
  for id in $OLD_IDS0; do
    echo "删除同名旧节点（rename 前置）: $id"
    ts_api DELETE "/device/$id" >/dev/null
  done
  [ -n "$OLD_IDS0" ] && sleep 15
  echo "服务端名漂移：$SELF_API_NAME → 改名回 ${NAME}.${SELF_SUFFIX}"
  ts_api POST "/device/$SELF_DID/name" "{\"name\":\"${NAME}.${SELF_SUFFIX}\"}" >/dev/null
  sleep 8   # 等 DNS 传播
  # rename 成功即完成目标（节点已在 tailnet、名字已归位）——继续走 up 会因本地已有 state
  # 触发 "requires mentioning all non-default flags" 报错（up 仅适用于全新 state 注册）
  echo "节点 ${NAME} 改名完成"
  "${TS_CLI[@]}" ip -4
  exit 0
fi

# 1b) 本机服务端名已就位：复用
if [ "${SELF_API_NAME%%.*}" = "$NAME" ] && [ "$SELF_NAME" = "$NAME" ]; then
  echo "本机已是节点 ${NAME}（${SELF_IP}），无需重建"
  "${TS_CLI[@]}" ip -4
  exit 0
fi

# 2) 清理 tailnet 中同名旧节点：精确 FQDN 前缀 <name>. 匹配（旧版 startswith($n) 会把
#    <name>-2 也算进来误删）+ 排除本机（IP 匹配）
OLD_IDS=$(printf '%s' "$DEVS" | jq -r --arg n "${NAME}." --arg ip "$SELF_IP" \
  '.devices[]? | select((.name | ascii_downcase | startswith($n)) and ((.addresses // []) | index($ip) | not)) | .id')
for id in $OLD_IDS; do
  echo "删除同名旧节点: $id"
  ts_api DELETE "/device/$id" >/dev/null
done
[ -n "$OLD_IDS" ] && sleep 15   # 等待删除传播，避免重建时同名残留

# 3) 注册
if [ -n "$AUTHKEY" ]; then
  ${TS_SUDO} "${TS_CLI[@]}" up --hostname="$NAME" --authkey="$AUTHKEY"
else
  # 已注册节点改名：tailscale set 增量修改（up 会要求 mention all non-default flags 而被拒，验收 D6 实证）
  ${TS_SUDO} "${TS_CLI[@]}" set --hostname="$NAME" || ${TS_SUDO} "${TS_CLI[@]}" up --hostname="$NAME" --reset
fi
echo "节点 ${NAME} 注册完成"
"${TS_CLI[@]}" ip -4
