#!/usr/bin/env bash
# =============================================================================
# 90-smoke.sh —— 入口自检（entrypoint 最后阶段）
#   服务面固定探测：3000 HomePage / 8081 FileShare / 8082 SysView；
#   DSH(3081)/Magpie(3430) 按 ENABLE_DSH / ENABLE_MAGPIE 开关探测
#   （devbox-ssh 基线默认 0；devbox-dsh 层同名文件覆盖本版后全量探测）
# =============================================================================
log "[smoke] 入口自检…"
_probe() { # _probe <端口:名称>
  local spec="$1" port="${1%%:*}" name="${1#*:}" code
  code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 3 "${SCHEME:-http}://127.0.0.1:${port}/" 2>/dev/null)"
  if [ "${code}" != "000" ]; then
    log "[smoke] ✓ ${name}(${port}) -> HTTP ${code}"
  else
    log "[smoke] ✗ ${name}(${port}) 无响应（服务面异常，查 docker logs）"
  fi
}
for spec in "3000:HomePage" "8081:FileShare" "8082:SysView"; do _probe "${spec}"; done
[ "${ENABLE_DSH:-0}" = "1" ] && _probe "3081:DSH"
[ "${ENABLE_MAGPIE:-0}" = "1" ] && _probe "3430:Magpie"
log "[smoke] 完成"
