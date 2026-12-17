# =============================================================================
# derive.sh —— devbox-gw 方案级问卷钩子（GW-4；v28-P0″ 增补渲染前校验）
# installer-lib.sh 于问卷前 source 本文件，可提供三个钩子（均可省）：
#   ins_ask_skip <var>    → 返回 0 表示跳过该问项（env 已给值仍按契约采纳）
#   ins_pre_render_check  → 渲染 .env/compose 前方案级强校验（不过即 ins_die）
#   ins_derive_solution   → 问卷收敛后的方案级派生（写入 DEPLOY_*，ins_write_env 前执行）
# 依据：questions.yaml 条件问项（DEPLOY_ENABLE_TAILSCALE=0 时 TS 三件无意义；
#       DEPLOY_MODE≠sidecar 时上游容器名无意义）。
# =============================================================================
ins_ask_skip() {
    case "$1" in
        DEPLOY_TS_AUTHKEY|DEPLOY_TS_NODE_NAME|DEPLOY_ENABLE_TS_SERVE)
            [ "${DEPLOY_ENABLE_TAILSCALE:-1}" = "0" ] ;;
        # v28-P0″：standalone（默认）下无上游容器语义——取消幻影默认值后整问跳过
        DEPLOY_UPSTREAM_CONTAINER)
            [ "${DEPLOY_MODE:-standalone}" != "sidecar" ] ;;
        *) return 1 ;;
    esac
}

ins_pre_render_check() {
    # v28-P0″（拓扑决议 T-D1）：sidecar 为显式高级选项——上游容器必须在役。
    # docker ps 精确名匹配（^名字$），不存在即拦截并列出在役容器清单。
    [ "${DEPLOY_MODE:-standalone}" = "sidecar" ] || return 0
    [ "${INS_ACTION:-}" = "dryrun" ] && return 0   # 渲染自检为文件级，不做 docker 实测
    ins_cmd docker || ins_die "sidecar 模式需 docker 校验上游容器（本机无 docker CLI）；建议改用 standalone 模式（默认，独立栈自持发布）"
    local up="${DEPLOY_UPSTREAM_CONTAINER:-}"
    if [ -z "$up" ]; then
        ins_die "DEPLOY_MODE=sidecar 需指定上游主容器名（DEPLOY_UPSTREAM_CONTAINER 为空）；standalone 模式（默认）无需上游。当前在役容器：$(docker ps --format '{{.Names}}' | tr '\n' ' ')"
    fi
    if ! docker ps --format '{{.Names}}' | grep -qx "$up"; then
        ins_die "上游容器「$up」不在役（sidecar 需挂接运行中的容器，docker ps 精确名匹配）：$(docker ps --format '{{.Names}}' | tr '\n' ' ')。可改 standalone 模式（默认，独立栈自持发布），或改答在役容器名后重跑"
    fi
    ins_log "sidecar 上游校验通过：$up 在役（docker ps 精确名匹配）"
}

ins_derive_solution() {
    if [ "${DEPLOY_ENABLE_TAILSCALE:-1}" = "0" ]; then
        # TS=0：TS 相关值归零（env 模板已有默认 0/空，此处兜底导出保证幂等）
        export DEPLOY_ENABLE_TS_SERVE="0"
        export DEPLOY_TS_AUTHKEY="${DEPLOY_TS_AUTHKEY:-}"
        export DEPLOY_TS_NODE_NAME="${DEPLOY_TS_NODE_NAME:-}"
    else
        # TS=1：宿主侧通常无 TS 身份（容器内入网属正常形态，值留空由容器侧 gw-render 门控）
        [ -n "${DEPLOY_TS_IP:-}" ] || ins_warn "宿主侧无 Tailscale IP（TS=1 且容器内入网属正常）；如需预置请 export DEPLOY_TS_IP 后重跑"
    fi
    return 0
}
