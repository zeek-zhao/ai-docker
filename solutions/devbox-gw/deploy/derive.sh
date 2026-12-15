# =============================================================================
# derive.sh —— devbox-gw 方案级问卷钩子（GW-4）
# installer-lib.sh 于问卷前 source 本文件，可提供两个钩子（均可省）：
#   ins_ask_skip <var>    → 返回 0 表示跳过该问项（env 已给值仍按契约采纳）
#   ins_derive_solution   → 问卷收敛后的方案级派生（写入 DEPLOY_*，ins_write_env 前执行）
# 依据：questions.yaml 条件问项（DEPLOY_ENABLE_TAILSCALE=0 时 TS 三件无意义）。
# =============================================================================
ins_ask_skip() {
    case "$1" in
        DEPLOY_TS_AUTHKEY|DEPLOY_TS_NODE_NAME|DEPLOY_ENABLE_TS_SERVE)
            [ "${DEPLOY_ENABLE_TAILSCALE:-1}" = "0" ] ;;
        *) return 1 ;;
    esac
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
