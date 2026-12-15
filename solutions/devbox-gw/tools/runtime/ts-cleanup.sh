#!/usr/bin/env bash
# =============================================================================
# ts-cleanup —— Tailscale 孤儿设备清理（TD-012/T17.1 起源；v10 A5 全面重写 §7.5/§7.6）
# 文档编号：RT-004 · 版本：v2.0 · 2026-12-06
#
# 用法：ts-cleanup <目标主机名> [--loop]
#   --loop：常驻模式——首轮立即清理，之后每 6 小时重复（loop 内含错误处理，不再静默继续）
#
# 删除判定（§7.5 四条同时满足才删；每次删除必须打日志：设备名/id/lastSeen/命中规则）：
#   1) 名字以 devbox 开头（含 devbox 本身、devbox-N、旧 devbox-<host> 形态）；
#   2) 名字 ≠ 当前目标名；
#   3) 不是当前 Self（TS_SELF_ID 显式指定，或与本机容器 hostname 同名）；
#   4) connected=false 且 lastSeen 超过阈值（TS_ORPHAN_MAX_AGE_H，默认 24 小时）。
#   connected=true 的设备即使同名也不删，只告警（S3）。
# 不再使用"目标名+数字后缀"正则匹配（S8 脆弱正则已移除）——旧孤儿按前缀规则统一清理。
#
# 凭证来源（KEY-03 · 2026-12-15 通道对齐 common/config/credentials.sh，env 优先三级通道）：
#   1) 环境变量 TAILSCALE_API_KEY（docs/19 登记注入名；compose -e 注入同属此级）
#   2) TS_API_KEY（credentials.sh 归一名）→ TS_API_KEY_FILE（env 可覆盖路径）→ 默认
#      ~/.config/devbox/tailscale-api-key（渲染产物/手工放置）——cred_ts_api_key 三级通道语义
#   3) credentials.sh 镜像内副本缺席时保留 TS_API_KEY_FILE 直读兜底（向后兼容）
#   两者皆无 → 跳过清理（警告，不阻塞启动）
# API 地址：TS_API_BASE 覆盖（默认 https://api.tailscale.com/api/v2；隔离测试注入 mock）
# =============================================================================
set -u

HOST="${1:-}"
LOOP=0
[ "${2:-}" = "--loop" ] && LOOP=1
KEY="${TAILSCALE_API_KEY:-}"
KEY_FILE="${TS_API_KEY_FILE:-${HOME:-}/.config/devbox/tailscale-api-key}"
CRED_LIB="${DEVBOX_CRED_LIB:-/opt/devbox/common/config/credentials.sh}"
API="${TS_API_BASE:-https://api.tailscale.com/api/v2}"
MAX_AGE_H="${TS_ORPHAN_MAX_AGE_H:-24}"
SELF_ID="${TS_SELF_ID:-}"
# v10 修复：TS_SELF_HOSTNAME 可注入（CI 隔离测试用——runner 容器无权 hostname 改名，环境注入代替）
LOCAL_HOSTNAME="${TS_SELF_HOSTNAME:-$(hostname -s 2>/dev/null || echo '')}"

log() { printf '[ts-cleanup] %s\n' "$*"; }
warn() { printf '[ts-cleanup][warn] %s\n' "$*" >&2; }

# 凭证解析（KEY-03 · 2026-12-15）：TAILSCALE_API_KEY（登记注入名）优先 →
# credentials.sh 三级通道（TS_API_KEY env → TS_API_KEY_FILE → 默认渲染路径）→ 文件直读兜底
if [ -z "$KEY" ] && [ -f "$CRED_LIB" ]; then
  # shellcheck source=/dev/null
  . "$CRED_LIB"
  KEY=$(cred_ts_api_key 2>/dev/null || true)
  [ -n "$KEY" ] && log "已经 credentials.sh 三级通道取得 API Key（TS_API_KEY/TS_API_KEY_FILE）"
fi
if [ -z "$KEY" ] && [ -n "$KEY_FILE" ] && [ -f "$KEY_FILE" ]; then
  KEY=$(tr -d '[:space:]' < "$KEY_FILE" 2>/dev/null)
  [ -n "$KEY" ] && log "已从 $KEY_FILE 读取 API Key"
fi
if [ -z "$KEY" ]; then
  warn "无可用 API Key（TAILSCALE_API_KEY / TS_API_KEY / $KEY_FILE 均缺失），跳过孤儿设备清理"
  # 常驻模式空转（unless-stopped 下 exit 会导致 Restarting 循环刷日志）；一次性调用直接返回
  [ "$LOOP" = "1" ] && exec sleep 2147483647
  exit 0
fi
AUTH="Authorization: Bearer ${KEY}"

# 单轮清理。退出码：0=正常（含无可删/跳过）；1=本轮 API 异常（loop 下静默进入下一轮，一次性调用告警退出 0）
cleanup_once() {
  HTTP=$(curl -s --max-time 20 -w '\n%{http_code}' -H "$AUTH" "$API/tailnet/-/devices" 2>/dev/null) || HTTP=""
  BODY="$(printf '%s' "$HTTP" | sed '$d')"
  CODE="$(printf '%s' "$HTTP" | tail -1)"
  # S7：API 异常（超时/网络）→ 本轮跳过不误删
  if [ -z "$HTTP" ] || [ -z "$BODY" ]; then
    warn "API 请求失败/超时（HTTP=${CODE:-无}），本轮跳过，不删除任何设备"
    return 1
  fi
  case "$CODE" in
    401|403)
      warn "API 令牌无效或无权限（HTTP $CODE）——密钥过期请到 Tailscale 管理台更换；本轮跳过，不删除任何设备"
      return 0 ;;
    5*)
      warn "API 服务端异常（HTTP $CODE），本轮跳过，不删除任何设备"
      return 1 ;;
  esac
  case "$BODY" in
    *'"unauthorized"'*|*'"message"'*) : ;; esac
  if printf '%s' "$BODY" | grep -q '"message":".*unauthorized'; then
    warn "API 令牌无效（unauthorized）——本轮跳过，不删除任何设备"
    return 0
  fi

  # 逐台判定（jq 输出：id|machine|connected|lastSeen|verdict）；正则不再用于名字匹配（S8）
  if ! printf '%s' "$BODY" | jq -r --argjson maxh "$MAX_AGE_H" --arg self "$SELF_ID" \
        --arg localh "$LOCAL_HOSTNAME" --arg host "$HOST" '
    (now) as $now
    | .devices[]?
    | ( (.name // "") | split(".")[0] ) as $machine
    | (.id // "") as $id
    | (.connected // false) as $conn
    | (.lastSeen // "") as $last
    | select($machine != "")
    | [ $id, $machine, ($conn|tostring), $last,
        ( if $id == $self or ($localh != "" and $machine == $localh) then "self"
          elif $machine == $host then "target"
          elif $conn then "connected"
          elif ($machine | startswith("devbox")) then
            ( (($last | fromdateiso8601? // 0) > 0) and
              (($now - ($last | fromdateiso8601? // 0)) > $maxh * 3600) ) as $stale
            | if $stale then "orphan-stale" else "orphan-fresh" end
          else "other" end ) ]
    | @tsv' > /tmp/.ts-cleanup-rows.$$ 2>/dev/null || [ ! -s /tmp/.ts-cleanup-rows.$$ ]; then
    : # jq 失败时 rows 可能为空，下方统一判空
  fi
  if [ ! -s /tmp/.ts-cleanup-rows.$$ ]; then
    warn "设备清单解析失败（jq 异常/响应异常），本轮跳过，不删除任何设备"
    rm -f /tmp/.ts-cleanup-rows.$$; return 1
  fi

  FOUND_ANY=0
  while IFS="$(printf '\t')" read -r id machine conn last verdict; do
    [ -n "$id" ] || continue
    case "$verdict" in
      self)
        log "跳过 Self/本机（$machine / $id）"; FOUND_ANY=1 ;;
      target)
        log "跳过目标名设备（$machine / $id）" ;;
      connected)
        if [ "$machine" != "$HOST" ]; then
          warn "在线设备 connected=true（$machine / $id / lastSeen=$last）——不删，仅告警"
          FOUND_ANY=1
        fi ;;
      orphan-stale)
        if [ -z "$HOST" ]; then
          warn "目标名未定（首次安装，容器内自动生成中）：仅按孤儿规则清理 $machine / $id"
        fi
        DEL_CODE=$(curl -s --max-time 20 -o /dev/null -w "%{http_code}" -X DELETE -H "$AUTH" "$API/device/$id" 2>/dev/null || echo ERR)
        log "删除孤儿设备 $machine / $id（规则：devbox 前缀 + ≠目标名 + ≠Self + connected=false 且 lastSeen=$last 超过 ${MAX_AGE_H}h）→ HTTP $DEL_CODE" ;;
      orphan-fresh)
        log "跳过近期离线设备（$machine / $id / lastSeen=$last，未超 ${MAX_AGE_H}h——避免误删刚重启的机器）" ;;
      *)
        : ;;  # 非 devbox 前缀（other）不动
    esac
  done < /tmp/.ts-cleanup-rows.$$
  rm -f /tmp/.ts-cleanup-rows.$$
  [ "${FOUND_ANY:-0}" = "0" ] && log "无同名/孤儿设备需处理（目标=$HOST）"
  return 0
}

# ---------- 首轮 ----------
cleanup_once
RC=$?

# ---------- 常驻周期模式（每 6 小时；S7：单轮异常不中断循环，日志可见） ----------
if [ "$LOOP" = "1" ]; then
  log "进入常驻模式（每 6 小时清理一次孤儿设备；单轮 API 异常仅告警跳过）"
  while true; do
    sleep 21600
    if ! cleanup_once; then
      warn "[loop] 本轮清理异常（API 不可达/解析失败），等待下一轮"
    fi
  done
fi
exit 0
