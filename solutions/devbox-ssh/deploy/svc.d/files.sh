#!/usr/bin/env bash
# =============================================================================
# svc.d/files.sh —— devbox-ssh 插件：filebrowser 文件管理能力服务（v24 SV-3）
# 定位：filebrowser 是容器内 supervisor 程序（两视图：/file-share 读写 8081、
#   /sys-share 只读 8082），Caddy 反代；插件专属服务：status/test 真实探针。
# =============================================================================
svc_help_text() {
    cat <<'EOF'
  插件正文（files）:
    文件管理（filebrowser，supervisor 程序，双视图）：
      /file-share → 容器内 127.0.0.1:8081（数据视图，读写）
      /sys-share  → 容器内 127.0.0.1:8082（系统视图，只读快照/只读 bind）
    浏览器经 https://<host>:<WEB_PORT>/{file-share,sys-share} 访问。
    探针：svc status files = 两视图端口均 HTTP 可达。
EOF
}

svc_status() {
    command -v docker >/dev/null 2>&1 || { slog_err "docker 不可用"; return 1; }
    docker inspect -f '{{.State.Status}}' devbox-ssh >/dev/null 2>&1 \
        || { slog_err "容器未运行：devbox-ssh（先 svc deploy devbox-ssh）"; return 1; }
    local rc=0 p code
    for p in 8081 8082; do
        code="$(docker exec devbox-ssh sh -c "curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:${p}/ 2>/dev/null" || true)"
        case "$code" in
            200|30[12]) slog_info "filebrowser 视图 :${p} 在服（HTTP $code）" ;;
            000)        slog_err "filebrowser 视图 :${p} 无响应"; rc=1 ;;
            *)          slog_warn "filebrowser 视图 :${p} 异常响应码 $code"; rc=1 ;;
        esac
    done
    return "$rc"
}

svc_test() { # 差异动作示例：只读视图鉴权面探测（未登录应 30x 跳登录，不允许 500）
    svc_status "$1" || return 1
    local code
    code="$(docker exec devbox-ssh sh -c "curl -s -o /dev/null -w '%{http_code}' --max-time 8 http://127.0.0.1:8082/ 2>/dev/null" || true)"
    case "$code" in
        200|30[12]) slog_info "sys-share 鉴权面正常（HTTP $code）"; return 0 ;;
        *)          slog_warn "sys-share 响应码 $code（期望 200/30x；查 filebrowser 日志）"; return 1 ;;
    esac
}
