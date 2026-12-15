#!/usr/bin/env bash
# =============================================================================
# svc.d/devbox.sh —— devbox-dsh 插件：dsh 应用容器差异实现（v24 SV-3 · 决议 D）
# 差异点：
#   1) help 正文：dsh 上游探针与 profile 渲染说明；
#   2) status 差异：容器健康 + 容器内 /login 上游探针双检（容器共享 TS netns，
#      DEPLOY_DSH_PORT 由 compose healthcheck 同口径探测）；
#   3) test 提示：profile（cordis.yml 补丁树）渲染变更需重进容器生效。
# =============================================================================
svc_help_text() { # svc help dsh：dsh 差异正文
    cat <<'EOF'
  插件正文（dsh）:
    dsh 应用容器（DeepSeek Harness devbox；网络栈共享 devbox-gw TS 容器，D1 决议）。
    上游探针：容器内 https/http 127.0.0.1:${DEPLOY_DSH_PORT}/login（compose healthcheck
      同口径）——svc status dsh 自动执行；外部访问 https://<ts-name>.<tailnet>.ts.net。
    profile 渲染提示：配置树 config/dsh/cordis.yml（profile root，空条目表）由
      package.json dsh.profile.bundles + cordis.patch.yml 逐层补丁组合；改 profile 后
      需 docker exec devbox-dsh 重启 dsh 进程（或 svc undeploy devbox && svc deploy dsh）。
    凭证：问卷 DEPLOY_*（.env 0600）；勿在容器内落盘 secret。
EOF
}

_svc_dsh_login_probe() { # 容器内 /login 探针 → HTTP 码（空=容器未运行）
    local ctr
    ctr="$(svc_compose_container dsh 2>/dev/null || true)"
    [ -n "$ctr" ] || return 0
    docker exec "$ctr" sh -c "curl -sk -o /dev/null -w '%{http_code}' --max-time 5 https://127.0.0.1:\${DEPLOY_DSH_PORT:-8443}/login 2>/dev/null || curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:\${DEPLOY_DSH_PORT:-8443}/login 2>/dev/null" 2>/dev/null || true
}

svc_status() { # 差异：默认 compose ps/健康 + 上游 /login 双检
    svc_default_status "$1" || return 1
    local code
    code="$(_svc_dsh_login_probe)"
    case "$code" in
        200|30[12]) slog_info "dsh 上游 /login 探针 = $code"; return 0 ;;
        ""|000)     slog_warn "dsh 上游无响应（${DEPLOY_DSH_PORT:-8443}/login；dsh 进程未起？看 docker logs devbox-dsh）"; return 1 ;;
        *)          slog_warn "dsh 上游响应码 $code（期望 200/30x）"; return 1 ;;
    esac
}

svc_test() { # 默认 selftest + profile 渲染提示（差异动作示例）
    local rc=0
    svc_default_test "$1" || rc=$?
    slog_info "profile 提示：cordis.yml 补丁树变更不随 test 生效——需重启容器内 dsh 进程后复测"
    return "$rc"
}
