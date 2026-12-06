#!/usr/bin/env bash
# 40-homepage.sh —— HomePage 导航首页
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

start_homepage() {
# 5.5 HomePage 导航首页（聚合全部对外服务入口，PLAN §6.1）
chown -R "$DEV_USER:$DEV_USER" /opt/homepage
NODE_BIN="$(bash -c '. /opt/nvm/nvm.sh >/dev/null 2>&1; command -v node')"
if [ -n "$NODE_BIN" ] && [ -f /opt/homepage/server.js ]; then
  # 线上事故（2026-12-06）：homepage 开机启动成功（Next Ready）后进程静默退出，
  # :3000 无人监听 → Caddy 对 / 与 /devbox-home 返回 502（线上实测复现）。
  # 根因无法追溯（进程无日志落盘即消失），改为守护循环：进程退出 2 秒后自动重启，
  # 输出持久化到 /var/log/homepage.log（entrypoint 以 root 提前创建并 chown，dev 可追加），
  # 再次发生可从日志定位死因，服务不再裸奔。
  HOMEPAGE_LOG=/var/log/homepage.log
  : > "$HOMEPAGE_LOG" && chown "$DEV_USER:$DEV_USER" "$HOMEPAGE_LOG"
  runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
    PATH="$(dirname "$NODE_BIN"):/usr/local/bin:/usr/bin:/bin" \
    PORT=3000 HOSTNAME=0.0.0.0 \
    sh -c 'while :; do node /opt/homepage/server.js >> /var/log/homepage.log 2>&1; sleep 2; done' &
  log "HomePage 守护启动 (127.0.0.1:3000, 退出自动重启, 日志 /var/log/homepage.log)"
else
  log "警告：node 或 /opt/homepage/server.js 缺失，HomePage 未启动"
fi

}
