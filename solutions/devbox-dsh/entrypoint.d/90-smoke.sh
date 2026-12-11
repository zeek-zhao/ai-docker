#!/usr/bin/env bash
# =============================================================================
# 90-smoke.sh —— 入口自检（devbox-dsh 覆盖版：全服务探测）
#   3000 HomePage / 8081 FileShare / 8082 SysView / 3081 DSH；
#   Magpie：兼容模式探测内嵌 3430；gw 模式探测 MAGPIE_PANEL_BASE/magpie/（v20 D2）
# =============================================================================
log "[smoke] 入口自检（devbox-dsh 全量）…"
_probe() { # _probe <端口:名称>
  local spec="$1" port="${1%%:*}" name="${1#*:}" code
  code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 3 "${SCHEME:-http}://127.0.0.1:${port}/" 2>/dev/null)"
  if [ "${code}" != "000" ]; then
    log "[smoke] ✓ ${name}(${port}) -> HTTP ${code}"
  else
    log "[smoke] ✗ ${name}(${port}) 无响应（服务面异常，查 docker logs）"
  fi
}
for spec in "3000:HomePage" "8081:FileShare" "8082:SysView" "3081:DSH"; do _probe "${spec}"; done
# v20 D2：仅兼容模式（非 gw）探测内嵌 3430；gw 模式由 45-gw 探测并落 enabled 标记
if [ "${ENABLE_MAGPIE:-0}" = "1" ]; then
  case "${MAGPIE_GW_URL:-http://127.0.0.1:3425}" in
    ""|http://127.0.0.1:3425|http://localhost:3425) _probe "3430:Magpie" ;;
    *)
      if [ -e "/run/devbox/magpie/enabled" ]; then
        code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 3 "${MAGPIE_PANEL_BASE:-https://127.0.0.1:8000}/magpie/" 2>/dev/null)"
        if [ "$code" != "000" ]; then log "[smoke] ✓ magpie-gw(/magpie) -> HTTP ${code}"; else log "[smoke] ✗ magpie-gw 不可达（${MAGPIE_PANEL_BASE:-https://127.0.0.1:8000}）"; fi
      else
        log "  [skip] magpie-gw 未就绪（enabled 标记未置位）"
      fi ;;
  esac
fi
log "[smoke] 完成"
