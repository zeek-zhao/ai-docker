#!/usr/bin/env bash
# =============================================================================
# svc.d/ttyd.sh —— devbox-ssh 插件：ttyd Web 终端能力服务（v24 SV-3）
# 定位：ttyd 是容器内 supervisor 程序，Caddy 以 /term 路由反代 127.0.0.1:7681；
#   插件专属服务：status/test 提供真实探针，其余动作走默认守护。
# =============================================================================
svc_help_text() {
    cat <<'EOF'
  插件正文（ttyd）:
    Web 终端（ttyd，supervisor 程序）：浏览器经 https://<host>:<WEB_PORT>/term 访问；
    Caddy 反代容器内 127.0.0.1:7681。OSC52 剪贴板透传已启用（tmux 配置）。
    探针：svc status ttyd = 容器内 7681 HTTP 可达（200/302 均视为在服）。
EOF
}

svc_status() {
    command -v docker >/dev/null 2>&1 || { slog_err "docker 不可用"; return 1; }
    docker inspect -f '{{.State.Status}}' devbox-ssh >/dev/null 2>&1 \
        || { slog_err "容器未运行：devbox-ssh（先 svc deploy devbox-ssh）"; return 1; }
    local code
    # GW-6 修复：v21 ttyd 以 /term 为基路径（/ 返 404），探针先打 /term/ 再回退 /
    code="$(docker exec devbox-ssh sh -c "curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:7681/term/ 2>/dev/null" || true)"
    [ "${code}" = "000" ] || [ "${code}" = "404" ] && code="$(docker exec devbox-ssh sh -c "curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:7681/ 2>/dev/null" || true)"
    case "$code" in
        200|30[12]) slog_info "ttyd 在服（127.0.0.1:7681 → HTTP $code）"; return 0 ;;
        000)        slog_err "ttyd 无响应（7681；查 docker exec devbox-ssh supervisorctl status ttyd）"; return 1 ;;
        *)          slog_warn "ttyd 异常响应码 $code（在听但非正常页）"; return 1 ;;
    esac
}

svc_test() { # 差异动作示例：/term 路由经 Caddy 端到端验证
    svc_status "$1" || return 1
    local web port
    web="$(svc_field devbox-ssh port 2>/dev/null || true)"
    [ -n "$web" ] || web=8443
    port="$(docker exec devbox-ssh sh -c 'printf %s "${WEB_PORT:-8443}"' 2>/dev/null || true)"
    [ -n "$port" ] || port="$web"
    local code
    code="$(docker exec devbox-ssh sh -c "curl -sk -o /dev/null -w '%{http_code}' --max-time 8 https://127.0.0.1:${port}/term 2>/dev/null" || true)"
    case "$code" in
        200) slog_info "Caddy /term 路由 200（端到端：Caddy→ttyd 通）"; return 0 ;;
        *)   slog_warn "Caddy /term 路由响应码 $code（期望 200；查 Caddyfile /term 段）"; return 1 ;;
    esac
}
