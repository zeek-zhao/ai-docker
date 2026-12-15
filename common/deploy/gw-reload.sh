#!/usr/bin/env bash
# =============================================================================
# gw-reload.sh —— proxies.yaml 变更守护 → gw-render + caddy reload（v23 GW-1 · 决议 D1/D4）
# 职责（决议 D1 进程模型）：守护轮询集中代理清单变更；变更即调用同目录 gw-render.sh，
#   渲染成功后执行 caddy reload 无中断生效（决议 D4 生效链）。
# 用法：gw-reload.sh [--proxies <yaml>] [--out <caddyfile>] [--interval <秒>] [--once]
#   --proxies   透传 gw-render（缺省由 gw-render 自取 /opt/devbox/gw/proxies.yaml；
#               本脚本快照路径取 ${GW_PROXIES:-/opt/devbox/gw/proxies.yaml}）
#   --out       透传 gw-render（快照同取 ${GW_OUT:-/run/devbox-gw/Caddyfile} 作为 reload 配置）
#   --interval  轮询间隔秒，默认 ${GW_RELOAD_INTERVAL:-5}
#   --once      单次模式：无条件执行一轮「渲染 → reload」后退出，退出码 = 渲染退出码
#               （首启渲染 / 离线测试用；守护态首启渲染由 supervisord gw-render 一次性进程承担）
# 行为：每 interval 对 proxies.yaml 做 mtime+sha256 快照，变更即触发 pass：
#   渲染 rc=0/3（3=渲染空告警态，产物已更新）→ caddy reload --config <产物>；
#   caddy 命令缺失 → 告警降级（产物已更新，待 caddy 可用时下轮变更重试），pass 仍算完成；
#   渲染 rc=1/2（validate 失败/配置缺失）→ 保留旧配置不 reload，仅记日志（决议 D6 失败语义）。
#   快照无论成败均刷新，避免坏配置反复触发；手动修复清单后下一次快照变更即重试。
# 退出码：守护模式常驻至信号（SIGINT/SIGTERM → 0）；--once = 渲染退出码（0/1/2/3）。
# 依赖：bash、stat、sha256sum（缺 sha256sum 时降级 md5sum，均缺降级 mtime-only）。
# =============================================================================
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RENDER="$HERE/gw-render.sh"
PROXIES=""
OUT=""
INTERVAL="${GW_RELOAD_INTERVAL:-5}"
ONCE=0

log() { printf '[gw-reload] %s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*"; }

usage() { sed -n '3,13p' "$0" | sed 's/^# //; s/^#//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --proxies)  [ $# -ge 2 ] || { echo "[gw-reload] --proxies 缺参数" >&2; exit 2; }
                PROXIES="$2"; shift 2 ;;
    --out)      [ $# -ge 2 ] || { echo "[gw-reload] --out 缺参数" >&2; exit 2; }
                OUT="$2"; shift 2 ;;
    --interval) [ $# -ge 2 ] || { echo "[gw-reload] --interval 缺参数" >&2; exit 2; }
                INTERVAL="$2"; shift 2 ;;
    --once)     ONCE=1; shift ;;
    -h|--help)  usage; exit 0 ;;
    *)          echo "[gw-reload] 未知参数：$1（--help 看用法）" >&2; exit 2 ;;
  esac
done

case "$INTERVAL" in ''|*[!0-9]*) echo "[gw-reload] --interval 非法（正整数秒）：$INTERVAL" >&2; exit 2 ;; esac
[ "$INTERVAL" -ge 1 ] || { echo "[gw-reload] --interval 须 >=1 秒" >&2; exit 2; }
[ -x "$RENDER" ] || { echo "[gw-reload] 缺少渲染器 $RENDER（须与 gw-reload.sh 同目录）" >&2; exit 1; }

SRC="${PROXIES:-${GW_PROXIES:-/opt/devbox/gw/proxies.yaml}}"
CFG="${OUT:-${GW_OUT:-/run/devbox-gw/Caddyfile}}"

# proxies.yaml 指纹：mtime + 内容 hash（hash 工具缺失时降级）
snapshot() {
  if [ -f "$1" ]; then
    local m h
    m="$(stat -c %Y "$1" 2>/dev/null || echo 0)"
    h="$( (sha256sum "$1" 2>/dev/null || md5sum "$1" 2>/dev/null) | cut -d' ' -f1 )"
    printf '%s:%s' "${m:-0}" "${h:-nohash}"
  else
    printf 'missing'
  fi
}

# 一轮：渲染 → 按渲染退出码决定 reload；返回渲染退出码
pass() {
  local rc=0 args=()
  log "触发渲染（proxies=${SRC}）"
  [ -n "$PROXIES" ] && args+=(--proxies "$PROXIES")
  [ -n "$OUT" ] && args+=(--out "$OUT")
  "$RENDER" "${args[@]}"
  rc=$?
  if [ "$rc" -eq 0 ] || [ "$rc" -eq 3 ]; then
    if command -v caddy >/dev/null 2>&1; then
      if caddy reload --config "$CFG"; then
        log "caddy reload 完成（config=${CFG}，渲染 rc=${rc}）"
      else
        log "警告：caddy reload 失败（rc=$?），旧配置继续服务，待下轮变更重试"
      fi
    else
      log "警告：caddy 命令缺失，降级跳过 reload（渲染产物 ${CFG} 已更新，决议 D6 失败语义：旧配置不中断）"
    fi
  else
    log "渲染失败（rc=${rc}，1=validate 不通过 / 2=配置缺失）——保留旧配置不 reload"
  fi
  return "$rc"
}

if [ "$ONCE" = "1" ]; then
  pass
  exit $?
fi

# 守护模式
trap 'log "收到退出信号，守护结束"; exit 0' INT TERM
prev="$(snapshot "$SRC")"
log "守护启动（interval=${INTERVAL}s，proxies=${SRC}，快照=${prev}）"
while :; do
  sleep "$INTERVAL"
  cur="$(snapshot "$SRC")"
  if [ "$cur" != "$prev" ]; then
    log "检测到清单变更（${prev} → ${cur}）"
    pass || true
    prev="$(snapshot "$SRC")"
  fi
done
