#!/usr/bin/env bash
# 40-homepage.sh —— HomePage 导航首页
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

start_homepage() {
  # v20-AC：启动时生成 HomePage services.yaml（4 链路卡；此前接线缺失）
  if [ -x /usr/local/share/devbox/tools/runtime/gen-homepage-yaml.sh ]; then
    bash /usr/local/share/devbox/tools/runtime/gen-homepage-yaml.sh >/dev/null 2>&1 \
      || _svlog "警告：services.yaml 生成失败（gen-homepage-yaml.sh）"
  fi
# 5.5 HomePage 导航首页（聚合全部对外服务入口，PLAN §6.1）
chown -R "$DEV_USER:$DEV_USER" /opt/homepage
NODE_BIN="$(bash -c '. /opt/nvm/nvm.sh >/dev/null 2>&1; command -v node')"
if [ -n "$NODE_BIN" ] && [ -f /opt/homepage/server.js ]; then
  # 线上事故（2026-12-06）：homepage 开机启动成功（Next Ready）后进程静默退出，
  # :3000 无人监听 → Caddy 对 / 与 /devbox-home 返回 502（线上实测复现）。
  # 根因无法追溯（进程无日志落盘即消失），改为守护循环：进程退出 2 秒后自动重启，
  # 输出持久化到 /var/log/homepage.log（entrypoint 以 root 提前创建并 chown，dev 可追加），
  # 再次发生可从日志定位死因，服务不再裸奔。
  # v13 §5.2：日志可追溯——不再每次启动清空，改追加 + 简易轮转（>2MB mv .1，保留 3 份）
  HOMEPAGE_LOG=/var/log/homepage.log
  if [ -f "$HOMEPAGE_LOG" ] && [ "$(wc -c < "$HOMEPAGE_LOG" 2>/dev/null || echo 0)" -gt 2097152 ]; then
    rm -f "${HOMEPAGE_LOG}.3" 2>/dev/null || true
    mv "${HOMEPAGE_LOG}.2" "${HOMEPAGE_LOG}.3" 2>/dev/null || true
    mv "${HOMEPAGE_LOG}.1" "${HOMEPAGE_LOG}.2" 2>/dev/null || true
    mv "$HOMEPAGE_LOG" "${HOMEPAGE_LOG}.1" 2>/dev/null || true
  fi
  : >> "$HOMEPAGE_LOG" && chown "$DEV_USER:$DEV_USER" "$HOMEPAGE_LOG" \
    "${HOMEPAGE_LOG}.1" "${HOMEPAGE_LOG}.2" "${HOMEPAGE_LOG}.3" 2>/dev/null || true
  # DL-009 P3（R1 固化）：custom.js 注入——镜像内 gethomepage 的 _document.js 未引用
  #   /api/config/custom.js（凭证一键复制脚本），此前靠运行时手工 patch，重建容器即丢。
  #   此处幂等 patch：_document.js 中 <Scripts /> 前插入 custom.js script 标签，已注入则跳过。
  _doc="$(find /opt/homepage/.next/server -name '_document.js' 2>/dev/null | head -1)"
  if [ -n "$_doc" ] && ! grep -q 'api/config/custom.js' "$_doc"; then
    # 编译产物形态：href:"/api/config/custom.css"})（含 jsx 收尾括号）——整段替换避免多出右括号（DL-010 修正）
    sed -i 's#href:"/api/config/custom.css"})#href:"/api/config/custom.css"}),(0,d.jsx)("script",{src:"/api/config/custom.js",defer:true})#g' "$_doc" 2>/dev/null || true
    grep -q 'api/config/custom.js' "$_doc" \
      && log "DL-009：homepage _document.js 已注入 custom.js（凭证复制脚本随启动固化）" \
      || log "警告：homepage _document.js 注入失败（凭证复制按钮本轮不可用，不影响其他功能）"
  fi
  # v13 §5.2.3：守护循环每轮重启写一行 [时间戳] homepage exited rc=N，崩溃循环有明确证据
  runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
    PATH="$(dirname "$NODE_BIN"):/usr/local/bin:/usr/bin:/bin" \
    PORT=3000 HOSTNAME=0.0.0.0 HOMEPAGE_LOG="$HOMEPAGE_LOG" \
    sh -c 'while :; do
      node /opt/homepage/server.js >> "$HOMEPAGE_LOG" 2>&1
      _rc=$?
      printf "[%s] homepage exited rc=%d (restart in 2s)\n" "$(date -u +%FT%TZ)" "$_rc" >> "$HOMEPAGE_LOG" 2>/dev/null
      sleep 2
    done' &
  log "HomePage 守护启动 (127.0.0.1:3000, 退出自动重启+崩溃留痕, 日志 /var/log/homepage.log 追加+轮转)"
else
  log "警告：node 或 /opt/homepage/server.js 缺失，HomePage 未启动"
fi

}
