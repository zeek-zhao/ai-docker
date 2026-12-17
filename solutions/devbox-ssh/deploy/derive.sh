# =============================================================================
# derive.sh —— devbox-ssh 安装器方案专属派生钩子（installer-lib ins_derive_common 调用）
# 输入：问卷答案（DEPLOY_*）与公共派生变量；输出：导出模板所需方案内部变量
# =============================================================================
ins_derive_solution() {
    case "${DEPLOY_SSH_PORT:-0}" in
        0) export DEPLOY_SSH_PORT_BLOCK='  # SSH 未发布（DEPLOY_SSH_PORT=0）' ;;
        *) export DEPLOY_SSH_PORT_BLOCK="      - \"${DEPLOY_SSH_PORT}:22\"   # SSH（可选）" ;;
    esac
    # v27.1 W2①：容器名随 compose 项目派生（--project/--project env 可覆盖；svc 动作
    # 依赖 container_name 与项目一致，防对现役栈误操作）。与 compose 模板
    # ${DEPLOY_CONTAINER_NAME:-devbox-ssh} 的 :- 形态互为兜底。
    export DEPLOY_CONTAINER_NAME="${DEPLOY_CONTAINER_NAME:-${INS_PROJECT:-devbox-ssh}}"
}
