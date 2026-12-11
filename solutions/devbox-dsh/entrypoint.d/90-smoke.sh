#!/usr/bin/env bash
# =============================================================================
# 90-smoke.sh —— 入口自检（devbox-dsh 覆盖版：全服务探测）
#   3000 HomePage / 8081 FileShare / 8082 SysView / 3081 DSH；
#   3430 Magpie 按 ENABLE_MAGPIE 开关（独立容器可能缺席）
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
[ "${ENABLE_MAGPIE:-0}" = "1" ] && _probe "3430:Magpie"
log "[smoke] 完成"
