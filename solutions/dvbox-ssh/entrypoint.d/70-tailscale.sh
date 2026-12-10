#!/usr/bin/env bash
# 70-tailscale.sh —— Tailscale 状态探测（v14 sidecar 架构 · RF D1/D4）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
#
# v14 变更：devbox 不再运行 tailscaled（二进制已剥离）——Tailscale 由 sidecar 容器
# devbox-ts 持有（共享网络栈 network_mode: "service:devbox-ts"）。本容器职责降级为：
#   1) 等待 sidecar 的 tailscale0 接口出现在共享 netns；
#   2) 取 100.x IP，经 MagicDNS（100.100.100.100）PTR 反查 MagicDNS FQDN；
#   3) 写 /run/devbox/dsh/ts-hosts（兼容旧格式：100.x 行 + FQDN 行）→ 下游
#      gen-services-md.sh / gen-homepage-yaml.sh / 60-dsh.sh 无需改动；
#   4) serve（443 证书）由 sidecar 的 TS_SERVE_CONFIG 负责，本容器不再配置。
# 机器名/节点命名归 sidecar（compose env TS_NODE_NAME，detect-env 首启生成持久化）。

detect_tailscale() {
if [ "$ENABLE_TAILSCALE" = "1" ]; then
  log "Tailscale：sidecar 模式——等待 devbox-ts 网络栈就绪（共享 netns）"
  (
    _ts_wait=0
    while [ "$_ts_wait" -lt 60 ]; do
      ip link show tailscale0 >/dev/null 2>&1 && break
      _ts_wait=$((_ts_wait + 1)); sleep 2
    done
    _ts_ip=""
    _ts_fqdn=""
    if ip link show tailscale0 >/dev/null 2>&1; then
      _ts_ip="$(ip -4 addr show tailscale0 2>/dev/null | grep -oE '100\.[0-9]+\.[0-9]+\.[0-9]+' | head -1)" || _ts_ip=""
      if [ -n "$_ts_ip" ] && command -v nslookup >/dev/null 2>&1; then
        # MagicDNS PTR 反查 FQDN（tailscale0 up 后 Resolver 才监听 100.100.100.100；限时退避）
        for _i in 1 2 3 4 5; do
          _ts_fqdn="$(nslookup "$_ts_ip" 100.100.100.100 2>/dev/null | awk '/name =/{print $NF}' | head -1 | sed 's/\.$//')" || _ts_fqdn=""
          [ -n "$_ts_fqdn" ] && break
          sleep 3
        done
      fi
      # 回退：镜像无 nslookup 时由 TS_HOSTNAME + MAGICDNS_SUFFIX 拼装（compose 渲染，D4/D9）
      if [ -z "$_ts_fqdn" ] && [ -n "${TS_HOSTNAME:-}" ] && [ -n "${MAGICDNS_SUFFIX:-}" ]; then
        _ts_fqdn="${TS_HOSTNAME}.${MAGICDNS_SUFFIX}"
      fi
    fi
    _ts_out=""
    [ -n "$_ts_ip" ] && _ts_out="$_ts_ip"
    [ -n "$_ts_fqdn" ] && _ts_out="$_ts_out
$_ts_fqdn"
    # 探测为空回落上次缓存（重启首启窗口可用）
    if [ -z "$_ts_out" ] && [ -s /var/lib/devbox/ts-hosts.cache ]; then
      _ts_out="$(cat /var/lib/devbox/ts-hosts.cache 2>/dev/null)"
      log "Tailscale 探测为空，使用上次缓存：$(echo $_ts_out | tr '\n' ' ')"
    fi
    mkdir -p /run/devbox/dsh 2>/dev/null
    printf '%s\n' "$_ts_out" > /run/devbox/dsh/ts-hosts 2>/dev/null || true
    : > /run/devbox/dsh/ts-hosts.done 2>/dev/null || true
    if [ -n "$_ts_out" ]; then
      printf '%s\n' "$_ts_out" > /var/lib/devbox/ts-hosts.cache 2>/dev/null || true
      log "Tailscale 探测成功：$(echo $_ts_out | tr '\n' ' ')（serve 443 由 sidecar 承担）"
      # serve 由 sidecar 负责；此处仅刷新链接生成（稍等 serve 就绪）
      ( sleep 5
        bash /usr/local/share/devbox/tools/runtime/gen-services-md.sh >/dev/null 2>&1 || true
        bash /usr/local/share/devbox/tools/runtime/gen-homepage-yaml.sh >/dev/null 2>&1 || true ) &
    else
      log "警告：60s 内未见 tailscale0（sidecar 未上线/未登录），信任收集走回落路径；不影响核心服务"
    fi
  ) &
else
  log "tailscale 未启用（ENABLE_TAILSCALE=0）"
fi
}
