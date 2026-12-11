#!/usr/bin/env bash
# =============================================================================
# 90-smoke.sh —— 前台守护（Caddy 主进程）+ 入口自检（devbox-dsh 全量探测）
#   规范：只定义函数，全局状态由主入口初始化（v20 修复：禁止顶层探测——
#   顶层 curl 在服务未就绪时因 set -e 直接 exit 7，曾致容器 crash 循环）。
#   探测：3000 HomePage / 8081 FileShare / 8082 SysView / 3081 DSH；
#   Magpie：兼容模式探测内嵌 3430；gw 模式探测 MAGPIE_PANEL_BASE/magpie/（v20 D2）
# =============================================================================
# shellcheck source=/dev/null

_probe() { # _probe <端口:名称>
  local spec="$1" port="${1%%:*}" name="${1#*:}" code
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "http://127.0.0.1:${port}/" 2>/dev/null || true)"   # 后端端口为明文 HTTP，SCHEME 只作用于入口
  if [ -n "${code}" ] && [ "${code}" != "000" ]; then
    log "[smoke] ✓ ${name}(${port}) -> HTTP ${code}"
  else
    log "[smoke] ✗ ${name}(${port}) 无响应（服务面异常，查 docker logs）"
  fi
}

_smoke_gw() { # v20 D2：magpie-gw 模式探测（enabled 标记由 45-gw 置位）
  [ "${ENABLE_MAGPIE:-0}" = "1" ] || return 0
  case "${MAGPIE_GW_URL:-http://127.0.0.1:3425}" in
    ""|http://127.0.0.1:3425|http://localhost:3425) _probe "3430:Magpie" ;;
    *)
      if [ -e "/run/devbox/magpie/enabled" ]; then
        local code
        code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 3 "${MAGPIE_PANEL_BASE:-https://127.0.0.1:8000}/magpie/" 2>/dev/null || true)"
        if [ -n "${code}" ] && [ "${code}" != "000" ]; then
          log "[smoke] ✓ magpie-gw(/magpie) -> HTTP ${code}"
        else
          log "[smoke] ✗ magpie-gw 不可达（${MAGPIE_PANEL_BASE:-https://127.0.0.1:8000}）"
        fi
      else
        log "  [skip] magpie-gw 未就绪（enabled 标记未置位）"
      fi ;;
  esac
}

smoke_run() {
  log "[smoke] 入口自检（devbox-dsh 全量）…"
  local spec
  for spec in "3000:HomePage" "8081:FileShare" "8082:SysView" "3081:DSH"; do _probe "${spec}"; done
  _smoke_gw
  log "[smoke] 完成"
}

wait_forever() { # entrypoint.sh main() 末段：先冒烟再前台守护 Caddy
  smoke_run
  wait "${CADDY_PID:-}" 2>/dev/null || sleep infinity
}
