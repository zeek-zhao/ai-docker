#!/usr/bin/env bash
# =============================================================================
# 90-smoke.sh —— 前台守护（Caddy 主进程）+ 入口自检（devbox-ssh 基线版）
#   规范：只定义函数，全局状态由主入口初始化（v20 修复：禁止顶层探测——
#   顶层 curl 在服务未就绪时因 set -e 直接 exit 7，曾致容器 crash 循环）。
#   基线探测：3000 HomePage / 8081 FileShare / 8082 SysView；
#   DSH(3081)/Magpie(3430) 按 ENABLE_DSH / ENABLE_MAGPIE 开关探测
#   （devbox-ssh 基线默认 0；devbox-dsh 层同名文件覆盖本版后全量探测）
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

smoke_run() {
  log "[smoke] 入口自检…"
  local spec
  for spec in "3000:HomePage" "8081:FileShare" "8082:SysView"; do _probe "${spec}"; done
  [ "${ENABLE_DSH:-0}" = "1" ] && _probe "3081:DSH"
  [ "${ENABLE_MAGPIE:-0}" = "1" ] && _probe "3430:Magpie"
  log "[smoke] 完成"
}

wait_forever() { # entrypoint.sh main() 末段：先冒烟再前台守护 Caddy
  smoke_run
  wait "${CADDY_PID:-}" 2>/dev/null || sleep infinity
}
