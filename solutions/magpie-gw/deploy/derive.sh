# =============================================================================
# derive.sh —— magpie-gw 方案级问卷钩子（GW-4）
# installer-lib.sh 于问卷前 source 本文件，可提供两个钩子（均可省）：
#   ins_ask_skip <var>    → 返回 0 表示跳过该问项（env 已给值仍按契约采纳）
#   ins_derive_solution <solution_dir>
#                         → 问卷收敛后的方案级派生（写入 DEPLOY_*，ins_write_env 前执行；
#                           本方案：TS=0 归零 TS_AUTHKEY + glue 入口落位 DEPLOY_GLUE_MOUNT）
# 依据：questions.yaml 条件问项（DEPLOY_ENABLE_TAILSCALE=0 时 DEPLOY_TS_AUTHKEY 无意义；
#   TS 节点名固定 magpie-gw（compose 固定值，问卷外），无 TS_NODE_NAME/TS_SERVE 问项）。
# =============================================================================
ins_ask_skip() {
    case "$1" in
        DEPLOY_TS_AUTHKEY) [ "${DEPLOY_ENABLE_TAILSCALE:-1}" = "0" ] ;;
        *) return 1 ;;
    esac
}

ins_derive_solution() { # <solution_dir>；INS_SOLUTION_DIR 环境变量兜底（ins_derive_common 无参调用）
    local sdir="${1:-${INS_SOLUTION_DIR:-}}" glue_src="" glue_dst="${DEPLOY_DIR}/glue"
    if [ "${DEPLOY_ENABLE_TAILSCALE:-1}" = "0" ]; then
        export DEPLOY_TS_AUTHKEY="${DEPLOY_TS_AUTHKEY:-}"
    else
        # TS=1：宿主侧通常无 TS 身份（容器内入网属正常形态，值留空由容器侧 gw-render 门控）
        [ -n "${DEPLOY_TS_IP:-}" ] || ins_warn "宿主侧无 Tailscale IP（TS=1 且容器内入网属正常）；如需预置请 export DEPLOY_TS_IP 后重跑"
    fi
    # glue 入口落位（GW-4）：方案 magpie/docker-entrypoint.sh 复制进部署目录 glue/，
    # DEPLOY_GLUE_MOUNT 指向该处（compose.tmpl 挂 /opt/magpie-glue:ro 消费）
    for c in "$sdir/../magpie" "${INS_KIT_ROOT:-/kit}/magpie"; do
        [ -n "$c" ] && [ -f "$c/docker-entrypoint.sh" ] && { glue_src="$c"; break; }
    done
    [ -n "$glue_src" ] || ins_die "glue 入口缺失（magpie/docker-entrypoint.sh），无法落位 DEPLOY_GLUE_MOUNT"
    mkdir -p "$glue_dst" || ins_die "glue 目录不可创建: $glue_dst"
    cp -f "$glue_src/docker-entrypoint.sh" "$glue_dst/docker-entrypoint.sh" \
        || ins_die "glue 入口复制失败: $glue_src → $glue_dst"
    chmod 755 "$glue_dst/docker-entrypoint.sh"
    export DEPLOY_GLUE_MOUNT="$glue_dst"
    ins_log "glue 入口已落位：$glue_dst/docker-entrypoint.sh"
    return 0
}
