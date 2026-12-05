#!/usr/bin/env bash
# 70-tailscale.sh —— Tailscale 用户态模式 + ts-hosts 探测
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

start_tailscale() {
# 5.6 Tailscale（用户态模式；state 卷持久化免重登录）
# 首启链路：state 缺失时取 auth key —— 优先 TS_AUTHKEY 环境变量，
# 其次读渲染产物 ~/.config/devbox/tailscale-authkey（由 render-config 从 values.yaml 落位）。
# 一旦 /var/lib/tailscale/tailscaled.state 由 named volume 持久化，
# 后续重启走免登录路径（机器身份已在 state 内，仅 up 保持连接）。
if [ "$ENABLE_TAILSCALE" = "1" ]; then
  mkdir -p /var/lib/tailscale
  TS_SOCK=/run/devbox/tailscaled.sock
  # D29 修正：state 存在性判断必须在 tailscaled 启动之前——daemon 启动 ~1s 内即写入空 state，
  # 启动后再判断会恒为「已持久化」而跳过首启解密登录链（首启实机踩坑，见 R19）
  TS_NEEDS_LOGIN=0
  [ ! -f /var/lib/tailscale/tailscaled.state ] && TS_NEEDS_LOGIN=1
  tailscaled --tun=userspace-networking --statedir=/var/lib/tailscale --socket="$TS_SOCK" &
  sleep 2
  TS_UP_ARGS="--hostname=${TS_HOSTNAME:-devbox}"
  # W5-1：移除 ENABLE_TS_EXIT_NODE 出口节点广播——userspace 模式不支持 exit node 服务端，
  # 保留 --advertise-exit-node 只会产生无意义且需管理台 approve 的节点。
  # R21：up 统一后台化+限时探测——authkey 型节点重启后 state 可能失效（Logged out），
  # 前台 up 会无限阻塞拖死整个启动序列；失败只警告，绝不阻塞核心服务
  # TD-021 T3：authkey 解密链提炼成函数（首启与 state 失效回退复用）
  ts_resolve_authkey() {
    TS_AUTHKEY_RESOLVED="${TS_AUTHKEY:-}"
    if [ -z "$TS_AUTHKEY_RESOLVED" ]; then
      # 渲染产物（values.yaml → ~/.config/devbox/tailscale-authkey）
      for f in "/home/$DEV_USER/.config/devbox/tailscale-authkey" /run/devbox/tailscale-authkey; do
        if [ -s "$f" ]; then
          TS_AUTHKEY_RESOLVED="$(tr -d '[:space:]' < "$f")" && [ -n "$TS_AUTHKEY_RESOLVED" ] && break
        fi
      done
    fi
    printf '%s' "$TS_AUTHKEY_RESOLVED"
  }
  ts_up_bg() {
    # $@ = up 参数；返回 0=已连接
    tailscale --socket="$TS_SOCK" up "$@" &
    local UP_PID=$! _i=0
    while [ "$_i" -lt 15 ]; do
      sleep 1; _i=$((_i + 1))
      if tailscale --socket="$TS_SOCK" status >/dev/null 2>&1; then
        return 0
      fi
    done
    kill "$UP_PID" 2>/dev/null
    return 1
  }
  if [ "$TS_NEEDS_LOGIN" = "1" ]; then
    TS_AUTHKEY_RESOLVED="$(ts_resolve_authkey)"
    if [ -n "$TS_AUTHKEY_RESOLVED" ]; then
      log "Tailscale 首启：使用解密 auth key 登录（hostname=${TS_HOSTNAME:-devbox}，advertise-exit-node）"
      if ts_up_bg --authkey="$TS_AUTHKEY_RESOLVED" $TS_UP_ARGS; then
        log "Tailscale 已连接（首次登录）"
      else
        log "警告：tailscale 首启登录未在 15s 内完成（authkey 失效/网络受限），后台重试中；核心服务不受影响"
      fi
    else
      log "提示：state 缺失且未提供 TS_AUTHKEY/tailscale-authkey 文件，tailscaled 已就绪待登录（免重登录需挂载 values.yaml 或命名卷）"
    fi
  else
    log "Tailscale：检测到持久化 state，尝试免登录保持连接"
    if ts_up_bg $TS_UP_ARGS; then
      log "Tailscale 已连接（免登录）"
    else
      # state 失效（authkey ephemeral/节点过期）：回退解密链重登一次
      log "state 失效或登录超时，回退 authkey 重登"
      TS_AUTHKEY_RESOLVED="$(ts_resolve_authkey)"
      if [ -n "$TS_AUTHKEY_RESOLVED" ]; then
        if ts_up_bg --authkey="$TS_AUTHKEY_RESOLVED" $TS_UP_ARGS; then
          log "Tailscale 已重新连接（authkey 重登）"
        else
          log "警告：Tailscale 重登失败（不阻塞核心服务；检查 authkey 有效期/网络）"
        fi
      else
        log "警告：无可用 authkey（TS_AUTHKEY/tailscale-authkey），Tailscale 保持未登录；核心服务不受影响"
      fi
    fi
  fi
  unset TS_AUTHKEY TS_AUTHKEY_RESOLVED
  log "tailscale 已启动（用户态模式；状态卷 /var/lib/tailscale）"
  # M33 T2 / TD-021：探测 Tailscale IP + MagicDNS 写 ts-hosts（上限 30s；结束写 .done 标记）；
  # 结果持久化 ts-hosts.cache；探测为空回落上次缓存（重启首启窗口可用）
  (
    _ts_wait=0
    while [ "$_ts_wait" -lt 15 ]; do
      tailscale --socket="$TS_SOCK" status >/dev/null 2>&1 && break
      _ts_wait=$((_ts_wait+1)); sleep 2
    done
    _ts_out=""
    if tailscale --socket="$TS_SOCK" status >/dev/null 2>&1; then
      _ts_out="$(tailscale --socket="$TS_SOCK" status --json 2>/dev/null | ts-extract-hosts.sh)" || _ts_out=""
    fi
    if [ -z "$_ts_out" ] && [ -s /var/lib/devbox/ts-hosts.cache ]; then
      _ts_out="$(cat /var/lib/devbox/ts-hosts.cache 2>/dev/null)"
      log "Tailscale 探测为空，使用上次缓存：$(echo $_ts_out | tr '\n' ' ')"
    fi
    mkdir -p /run/devbox/dsh 2>/dev/null
    printf '%s\n' $_ts_out > /run/devbox/dsh/ts-hosts 2>/dev/null || true
    : > /run/devbox/dsh/ts-hosts.done 2>/dev/null || true
    if [ -n "$_ts_out" ]; then
      printf '%s\n' "$_ts_out" > /var/lib/devbox/ts-hosts.cache 2>/dev/null || true
      log "Tailscale 信任探测：$(echo $_ts_out | tr '\n' ' ')"
    else
      log "Tailscale 探测无结果（未登录/超时），信任收集走回落路径"
    fi
  ) &
else
  log "tailscale 未启用（ENABLE_TAILSCALE=0）"
fi

}
