#!/usr/bin/env bash
# =============================================================================
# svc.d/magpie.sh —— magpie-gw 插件：magpie 应用容器差异实现（v24 SV-3 · 决议 D）
# 差异点：
#   1) help 正文：面板 303 探针与 hub 说明；
#   2) status 差异：容器健康 + 容器内面板探针双检（未登录访问面板根 → 303 跳登录，
#      healthcheck 同端口 3430 同口径但只判非 000——本插件收紧为 303/200）；
#   3) test 差异：默认 selftest 后附 hub（magpie-hub 供应商池）提示。
# =============================================================================
svc_help_text() { # svc help magpie：magpie 差异正文
    cat <<'EOF'
  插件正文（magpie）:
    magpie 应用容器（hub+面板；容器名固定 magpie-gw；仅 expose 3425/3430，
      外部一律经网关 /v1 /mcp 路由，D6 决议——不直连）。
    面板探针：容器内 http://127.0.0.1:3430/ 未登录应 303 跳登录页——
      svc status magpie 收紧判 303/200（compose healthcheck 只判非 000）。
    hub 提示：供应商池由面板/CLI 配置（MAGPIE_PROVIDERS 仅本地种子）；
      调用方 key 在 /data caller-keys（卷 magpie-gw-data 持久化）。
    凭证：面板登录 key MAGPIE_WEB_KEY（问卷值，.env 0600）。
EOF
}

_svc_magpie_probe() { # 容器内面板探针（带 ?k 登录流）→ HTTP 码（空=容器未运行）
    local ctr key
    ctr="$(svc_compose_container magpie 2>/dev/null || true)"
    [ -n "$ctr" ] || return 0
    key="$(svc_env_val DEPLOY_MAGPIE_WEB_KEY || svc_env_val MAGPIE_WEB_KEY 2>/dev/null || true)"
    docker exec "$ctr" sh -c "curl -s -o /dev/null -w '%{http_code}' --max-time 5 'http://127.0.0.1:3430/?k=${key}' 2>/dev/null" 2>/dev/null || true
}

svc_status() { # 差异：默认 + 面板 303/200 收紧探针
    svc_default_status "$1" || return 1
    local code
    code="$(_svc_magpie_probe)"
    case "$code" in
        303|200)  slog_info "面板探针 127.0.0.1:3430/ = $code（303=跳登录，正常）"; return 0 ;;
        ""|000)   slog_warn "面板无响应（3430；查 docker logs magpie-gw）"; return 1 ;;
        *)        slog_warn "面板响应码 $code（期望 303/200）"; return 1 ;;
    esac
}

svc_test() { # 默认 selftest + hub 提示（差异动作示例）
    local rc=0
    svc_default_test "$1" || rc=$?
    slog_info "hub 提示：/v1 /mcp 调用需 caller key（/data caller-keys）；供应商池经面板配置后即生效"
    return "$rc"
}
