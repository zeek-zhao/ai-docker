#!/usr/bin/env bash
# 90-smoke.sh —— 前台守护（Caddy 主进程）+ v13 端口存活冒烟
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

# v4（SP-DVBOX-004）：服务存活探测（HomePage 3000 / filebrowser 数据 8081 / sys 8082 / VPN 订阅），结果写日志 + SERVICES.md
_smoke_ports() {
  local summary="${RUN_DIR:-/run/devbox}/SERVICES.md" line out="" all_up=1
  for spec in "3000:HomePage" "8081:FileShare" "8082:SysView"; do
    local port="${spec%%:*}" name="${spec##*:}" code
    code="$(curl -s -o /dev/null -w '%{http_code}' -m 2 "http://127.0.0.1:${port}/" 2>/dev/null || true)"
    if [ -n "$code" ] && [ "$code" != "000" ]; then
      line="- ${name} (127.0.0.1:${port})：UP（HTTP ${code}）"
    else
      line="- ${name} (127.0.0.1:${port})：DOWN ← 上游未监听，访问将返回 503"
      all_up=0
    fi
    out="${out}${line}"$'\n'
    log "v13 端口探测：${line}"
  done
  if [ -f "$summary" ]; then
    {
      printf '\n## 服务存活探测（v13 启动冒烟）\n\n'
      printf '%s' "$out"
      [ "$all_up" = "1" ] && printf '\n全部上游 UP。\n' || printf '\n⚠ 存在 DOWN 上游，见启动日志与 /var/log/homepage.log、/var/log/devbox-start.log。\n'
    } >> "$summary" 2>/dev/null || log "警告：存活探测段写 SERVICES.md 失败（不影响启动）"
  fi
}

wait_forever() {
  _smoke_ports          # v13 §5.4.1：前台守护前先做一次端口冒烟
  wait "$CADDY_PID"
}
