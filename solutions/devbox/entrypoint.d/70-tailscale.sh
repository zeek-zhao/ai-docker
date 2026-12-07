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
  # v10 C1（§7.3）：机器名解析顺序 env > 渲染文件 > 持久化 > 按场景生成；不再回落字面量 devbox。
  # 生成走 credentials-lib hostname 类型（devbox-<宿主≤20>-<6位随机>），生成即持久化 /var/lib/devbox/tailscale-hostname（0600）。
  ts_resolve_hostname() {
    TS_HOSTNAME_RESOLVED="${TS_HOSTNAME:-}"
    if [ -z "$TS_HOSTNAME_RESOLVED" ]; then
      # 渲染产物（values.yaml → ~/.config/devbox/tailscale-hostname）
      for f in "/home/$DEV_USER/.config/devbox/tailscale-hostname" /run/devbox/tailscale-hostname; do
        if [ -s "$f" ]; then
          _ts_h="$(tr -d '[:space:]' < "$f" 2>/dev/null)"
          if [ -n "$_ts_h" ]; then TS_HOSTNAME_RESOLVED="$_ts_h" && break; fi
        fi
      done
    fi
    if [ -z "$TS_HOSTNAME_RESOLVED" ]; then
      TS_HOSTNAME_RESOLVED="$(cred_persist_read tailscale-hostname 2>/dev/null)"
    fi
    if [ -z "$TS_HOSTNAME_RESOLVED" ]; then
      TS_HOSTNAME_RESOLVED="$(ensure_credential tailscale-hostname hostname '' 'Tailscale 机器名' 2>/dev/null)" || TS_HOSTNAME_RESOLVED=""
    fi
    # 极端兜底：生成器整体失败也不落字面量 devbox（§7.1 根因），用清洗后的宿主名
    if [ -z "$TS_HOSTNAME_RESOLVED" ]; then
      TS_HOSTNAME_RESOLVED="devbox-$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z' | sed -E 's/[^a-z0-9-]+/-/g; s/-+/-/g' | cut -c1-20)"
      [ "$TS_HOSTNAME_RESOLVED" = "devbox-" ] && TS_HOSTNAME_RESOLVED="devbox-host"
      log "警告：机器名生成链失败，临时使用宿主名派生 $TS_HOSTNAME_RESOLVED（重启将重新解析）"
    fi
    printf '%s' "$TS_HOSTNAME_RESOLVED"
  }
  TS_NAME="$(ts_resolve_hostname)"
  TS_UP_ARGS="--hostname=$TS_NAME"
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
  # v10 C1（S1）：上线判定改为 BackendState=="Running" 且 Self.TailscaleIPs 非空
  # ——tailscale status 退出码 0 不能证明已上线（离线也可能返回 0）
  ts_wait_online() { # $1=等待秒数
    local _i=0 _st _bs _ip
    while [ "$_i" -lt "$1" ]; do
      _st="$(tailscale --socket="$TS_SOCK" status --json 2>/dev/null || true)"
      _bs="$(printf '%s' "$_st" | jq -r '.BackendState // empty' 2>/dev/null)"
      _ip="$(printf '%s' "$_st" | jq -r '.Self.TailscaleIPs[0] // empty' 2>/dev/null)"
      if [ "$_bs" = "Running" ] && [ -n "$_ip" ]; then
        return 0
      fi
      sleep 1; _i=$((_i + 1))
    done
    return 1
  }
  # v10 C1（S6）：up 失败指数退避重试最多 3 次（5s/10s/20s），超时杀进程；全部失败只告警不阻塞
  ts_up_retry() { # $@ = up 参数
    local _attempt=1 _wait=5
    while [ "$_attempt" -le 3 ]; do
      tailscale --socket="$TS_SOCK" up "$@" >/dev/null 2>&1 &
      local UP_PID=$!
      if ts_wait_online 20; then
        kill "$UP_PID" 2>/dev/null
        return 0
      fi
      kill "$UP_PID" 2>/dev/null
      log "Tailscale 上线探测未通过（第 $_attempt/3 次，BackendState 非 Running 或无 100.x），${_wait}s 后重试"
      sleep "$_wait"; _wait=$((_wait * 2)); _attempt=$((_attempt + 1))
    done
    return 1
  }
  if [ "$TS_NEEDS_LOGIN" = "1" ]; then
    TS_AUTHKEY_RESOLVED="$(ts_resolve_authkey)"
    if [ -n "$TS_AUTHKEY_RESOLVED" ]; then
      log "Tailscale 首启：使用解密 auth key 登录（hostname=$TS_NAME，advertise-exit-node）"
      if ts_up_retry --authkey="$TS_AUTHKEY_RESOLVED" $TS_UP_ARGS; then
        log "Tailscale 已连接（首次登录；机器名 $TS_NAME）"
      else
        log "警告：Tailscale 首启 3 次重试后仍未上线（authkey 失效/网络受限），仅告警不阻塞核心服务"
      fi
    else
      log "提示：state 缺失且未提供 TS_AUTHKEY/tailscale-authkey 文件，tailscaled 已就绪待登录（免重登录需挂载 values.yaml 或命名卷）"
    fi
  else
    log "Tailscale：检测到持久化 state，尝试免登录保持连接（hostname=$TS_NAME）"
    if ts_up_retry $TS_UP_ARGS; then
      log "Tailscale 已连接（免登录）"
    else
      # state 失效（authkey ephemeral/节点过期）：回退解密链重登一次
      log "state 失效或上线探测未通过，回退 authkey 重登"
      TS_AUTHKEY_RESOLVED="$(ts_resolve_authkey)"
      if [ -n "$TS_AUTHKEY_RESOLVED" ]; then
        if ts_up_retry --authkey="$TS_AUTHKEY_RESOLVED" $TS_UP_ARGS; then
          log "Tailscale 已重新连接（authkey 重登）"
        else
          log "警告：Tailscale 重登失败（不阻塞核心服务；检查 authkey 有效期/网络）"
        fi
      else
        log "警告：无可用 authkey（TS_AUTHKEY/tailscale-authkey），Tailscale 保持未登录；核心服务不受影响"
      fi
    fi
  fi
  unset TS_AUTHKEY TS_AUTHKEY_RESOLVED TS_HOSTNAME_RESOLVED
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
      # DL-007/008：配置 tailscale serve（https 443 + http 9999 → 容器内 8080），homepage TS 卡依赖此链路
      bash /usr/local/share/devbox/tools/runtime/ts-serve.sh 2>/dev/null || true
      # serve 就绪后重跑 gen-services-md 与 gen-homepage-yaml，刷新 TS 链接（含 https 域名卡）
      ( sleep 3
        bash /usr/local/share/devbox/tools/runtime/gen-services-md.sh >/dev/null 2>&1 || true
        bash /usr/local/share/devbox/tools/runtime/gen-homepage-yaml.sh >/dev/null 2>&1 || true ) &
    else
      log "Tailscale 探测无结果（未登录/超时），信任收集走回落路径"
    fi
  ) &
else
  log "tailscale 未启用（ENABLE_TAILSCALE=0）"
fi

}
