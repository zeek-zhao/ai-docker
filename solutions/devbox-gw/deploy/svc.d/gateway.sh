#!/usr/bin/env bash
# =============================================================================
# svc.d/gw.sh —— devbox-gw 插件：网关 gw 差异实现（v24 SV-3 · 决议 D）
# 差异点：
#   1) help 正文：网关健康面 /healthz 与路由表（proxies.yaml）说明；
#   2) test 后自动 gw-reload 提示（决议：test 校验渲染一致性——通过后提示可
#      svc reload-ify：以 gw-reload --once 无条件渲染+reload 使配置收敛）；
#   3) status 差异：容器健康 + 容器内 /healthz 双检（compose ps 归默认口径）。
# =============================================================================
svc_help_text() { # svc help gateway：网关差异正文
    cat <<'EOF'
  插件正文（gateway）:
    网关容器（caddy + gw-render + gw-reload 三进程，supervisor 托管）。
    健康面：/healthz（本机与 TS 侧均应 200）——svc status gw 自动探测。
    路由表：部署目录 proxies.yaml 只读挂载 /opt/devbox/gw/proxies.yaml，
      gw-render 渲染 Caddyfile，gw-reload 守护轮询变更→caddy reload 无中断生效。
    变更路由后：svc test gw 通过即配置渲染一致；如需立即收敛可执行
      docker exec <gw容器> /usr/local/bin/gw-reload.sh --once
    自检状态页：/selftest（SV-2 决议 B，30s 自动刷新读 selftest/results.json）。
    模式：sidecar（默认，共享上游 netns）/ standalone（独立发布，D7 决议）。
EOF
}

_svc_gw_healthz() { # 容器内 /healthz 探针 → 输出 HTTP 码（容器未运行输出空）
    local ctr
    ctr="$(svc_compose_container gateway 2>/dev/null || true)"
    [ -n "$ctr" ] || return 0
    docker exec "$ctr" sh -c "curl -sk -o /dev/null -w '%{http_code}' --max-time 5 https://127.0.0.1:\${WEB_PORT:-8000}/healthz 2>/dev/null || curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:\${WEB_PORT:-8000}/healthz 2>/dev/null" 2>/dev/null || true
}

svc_status() { # 差异：compose ps（默认口径）+ /healthz 双检
    svc_default_status "$1" || return 1
    local code
    code="$(_svc_gw_healthz)"
    case "$code" in
        200)      slog_info "网关健康面 /healthz = 200"; return 0 ;;
        ""|000)   slog_warn "/healthz 无响应（gw-render 未完成首渲？看容器日志）"; return 1 ;;
        *)        slog_warn "/healthz 响应码 $code（期望 200）"; return 1 ;;
    esac
}

svc_test() { # 默认 selftest + reload 联动提示（决议：test 后提示 gw-reload 收敛）
    local rc=0
    svc_default_test "$1" || rc=$?
    local ctr
    ctr="$(svc_compose_container gateway 2>/dev/null || true)"
    if [ -n "$ctr" ]; then
        if docker exec "$ctr" sh -c 'test -x /usr/local/bin/gw-reload.sh' 2>/dev/null; then
            if [ "$rc" -eq 0 ]; then
                slog_info "reload 联动：配置一致性通过；如刚改过 proxies.yaml，执行 docker exec $ctr /usr/local/bin/gw-reload.sh --once 立即生效"
            else
                slog_warn "reload 联动：自检未全过——先修复再用 gw-reload.sh --once 收敛（勿带病 reload）"
            fi
        fi
    fi
    return "$rc"
}
