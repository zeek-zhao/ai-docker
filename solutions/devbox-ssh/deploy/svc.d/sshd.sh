#!/usr/bin/env bash
# =============================================================================
# svc.d/sshd.sh —— devbox-ssh 插件：sshd 能力服务（v24 SV-3 · 决议 D 插件覆盖）
# 定位：sshd 是容器 devbox-ssh 内的 supervisor 程序（非独立 compose 服务）——
#   插件专属服务：deploy/undeploy/logs 走默认守护拒绝（提示插件专属），
#   status/test 由本插件提供真实探针；svc help sshd 输出差异说明。
# 探针口径：容器内 sshd 进程存活 + 22 端口监听（DEPLOY_SSH_PORT=0 未发布时仍容器内探测）。
# =============================================================================
svc_help_text() { # svc help sshd：能力说明（差异正文）
    cat <<'EOF'
  插件正文（sshd）:
    容器内 SSH 服务（supervisor 程序，随 devbox-ssh 容器启停，非独立 compose 服务）。
    宿主发布由问卷 DEPLOY_SSH_PORT 控制（0=不发布；发布即 <宿主端口>:22）。
    连接：ssh <user>@<host> -p <DEPLOY_SSH_PORT>（未发布时经 `docker exec devbox-ssh` 进入）。
    探针：svc status sshd = 进程存活 + 容器内 22 端口监听双检。
    重置密码走 devbox-ssh 问卷（ADMIN_PASSWORD），本插件不做写操作。
EOF
}

svc_status() { # 真实探针：进程 + 端口
    local ctr="devbox-ssh"
    command -v docker >/dev/null 2>&1 || { slog_err "docker 不可用"; return 1; }
    docker inspect -f '{{.State.Status}}' "$ctr" >/dev/null 2>&1 \
        || { slog_err "容器未运行：$ctr（先 svc deploy devbox-ssh）"; return 1; }
    if docker exec "$ctr" pgrep -x sshd >/dev/null 2>&1; then
        slog_info "sshd 进程存活（$ctr）"
    else
        slog_err "sshd 进程不存在（$ctr；查 supervisor：docker exec $ctr supervisorctl status）"
        return 1
    fi
    if docker exec "$ctr" sh -c 'command -v ss >/dev/null 2>&1 && ss -ltn | grep -q ":22 " || netstat -ltn 2>/dev/null | grep -q ":22 "'; then
        slog_info "22 端口监听中（$ctr 容器内）"
    else
        slog_warn "22 端口未见监听（sshd 启动中或配置异常）"
        return 1
    fi
    return 0
}

svc_test() { # 差异动作示例：能力级握手测试（非 selftest 用例——插件专属服务无用例库）
    svc_status "$1" || return 1
    if docker exec devbox-ssh sh -c 'command -v ssh >/dev/null 2>&1 && ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o ConnectTimeout=5 -p 22 127.0.0.1 exit 2>/dev/null; [ $? -le 5 ]'; then
        slog_info "sshd 握手可达（127.0.0.1:22；BatchMode 拒绝属预期——鉴权链路通）"
        return 0
    fi
    slog_warn "sshd 握手未确认（端口在听但无 SSH banner？）"
    return 1
}
