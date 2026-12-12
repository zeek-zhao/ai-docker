#!/usr/bin/env bash
# env-check.sh —— 容器环境自检（B5.3）：核心端口监听检查 + 服务形态输出，rc=0
set -u
fail=0
check_port() {  # $1=port $2=label
  if ss -tln 2>/dev/null | grep -q ":$1 "; then
    echo "[env-check] ok  :$1 $2"
  else
    echo "[env-check] MISS :$1 $2"
    fail=1
  fi
}
echo "[env-check] devbox 环境自检 @$(date '+%F %T')"
check_port 22    sshd
check_port "${WEB_PORT:-8000}" caddy 主门户
check_port 8081  filebrowser
check_port 8082  sysview
check_port 3000  homepage
check_port 7681  ttyd
if [ "$fail" -eq 0 ]; then
  echo "[env-check] 全部核心端口就绪"
else
  echo "[env-check] 存在未就绪端口（可能服务仍在启动，稍后重试）"
fi
exit 0   # B5.3 口径：输出检查结果即可，端口未就绪不视为失败（启动竞态由 healthcheck 兜底）
