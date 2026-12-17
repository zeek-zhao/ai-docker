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
    if [ "${DEPLOY_MODE:-standalone}" = "sidecar" ]; then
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
        return 0
    fi
    # v28-P0″ GW-4 网络自动编排（standalone 分支）：网关网络 <上游||gw>-gw-net 若缺失
    # 则创建；决议 C 动态答出的上游容器自动 docker network connect 接入（原先为运维侧
    # 手工步骤——真机首装复现 network -gw-net not found（上游空名渲染出非法网络名），
    # 收敛为安装器自动确保，一键语义不变）。dry-run 为文件级渲染自检，跳过 docker 实操。
    [ "${INS_ACTION:-}" = "dryrun" ] && return 0
    local net="${DEPLOY_NET_NAME:-}"
    [ -n "$net" ] || return 0
    ins_cmd docker || { ins_warn "无 docker CLI，跳过 GW-4 网络自动编排（compose up 时自行建网）"; return 0; }
    if ! docker network inspect "$net" >/dev/null 2>&1; then
        docker network create "$net" >/dev/null || ins_die "GW-4 网络创建失败：$net"
        ins_log "GW-4 网络已创建：$net"
    fi
    local up2="${DEPLOY_UPSTREAM_CONTAINER:-}" conn alias_args attach_root nm par par_name i
    if [ -z "$up2" ] || ! docker ps --format '{{.Names}}' | grep -qx "$up2"; then
        return 0   # 无上游或上游不在役：standalone 容忍（sidecar 在役前置校验已拦）
    fi
    alias_args=""
    case "$up2" in
        # 路由主机名别名（v28-F7）：proxies.yaml 路由名按上游家族映射——
        # devbox-dsh 家族路由主机名 dsh；devbox-ssh 家族路由主机名 ssh/ttyd/files。
        devbox-dsh*) alias_args="--alias dsh" ;;
        devbox-ssh*) alias_args="--alias ssh --alias ttyd --alias files" ;;
    esac
    # netns 共享链上溯（v28-F7）：network_mode=container:X/service:N 视为共享 netns，
    # 该容器物理上无法直接加入其他网络——沿属主链上溯到首个自持 netns 的容器再接入
    # （携带原上游名 alias，保证 compose 重建前路由主机名可解析）；链上任一节点已在
    # 目标网即视为接通。属主缺失（孤儿 netns，如上游栈整体重建中）降级为告警指引：
    # 跨栈持久接法以手册跨栈网络章节声明式配置为准（上游栈 compose networks 外部网络）。
    attach_root="$up2"
    par="$up2"
    for i in 1 2 3 4 5; do
        nm="$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$par" 2>/dev/null || true)"
        case "$nm" in
            container:*|service:*)
                par="${nm#*:}"; par="${par#container:}"
                par_name="$(docker ps --filter "id=$par" --format '{{.Names}}' | head -1)"
                [ -n "$par_name" ] || par_name="$(docker ps --format '{{.Names}}' | grep -Ex "$par" | head -1)"
                if [ -z "$par_name" ]; then
                    attach_root=""
                    ins_warn "GW-4 网络接入：$up2 为 netns 共享且属主链指向已不存在容器（$par，孤儿 netns）；跨栈路由请按手册「跨方案网络」章节声明式接法（上游栈 compose networks 外部网络）配置后重启网关栈"
                    break
                fi
                par="$par_name" ;;
            *) break ;;   # $par 自持 netns → 即挂接点
        esac
        attach_root="$par"
    done
    [ -n "$attach_root" ] || return 0
    conn="$(docker inspect -f '{{range $k,$_ := .NetworkSettings.Networks}}{{$k}} {{end}}' "$attach_root" 2>/dev/null || true)"
    case " $conn " in
        *" $net "*|*" ${net} "*)
            if [ "$attach_root" = "$up2" ]; then
                ins_log "GW-4 网络接入：$up2 已在 $net"
            else
                ins_log "GW-4 网络接入：属主 $attach_root 已在 $net（$up2 经 netns 共享可达）"
            fi ;;
        *)
            if [ "$attach_root" = "$up2" ]; then
                if docker network connect $alias_args "$net" "$up2" 2>/dev/null; then
                    ins_log "GW-4 网络接入：$up2 ← $net${alias_args:+（路由别名 $(printf '%s' "$alias_args" | sed 's/--alias //g')）}"
                else
                    ins_warn "GW-4 网络接入失败：$up2 ← $net；请按手册跨栈网络章节核对"
                fi
            else
                if docker network connect --alias "$up2" $alias_args "$net" "$attach_root" 2>/dev/null; then
                    ins_log "GW-4 网络接入：$attach_root（$up2 的 netns 属主，别名 $up2${alias_args:+/$(printf '%s' "$alias_args" | sed 's/--alias //g')}）← $net"
                else
                    ins_warn "GW-4 网络接入失败：$up2 为 netns 共享且属主 $attach_root 接入失败；请按手册「跨方案网络」章节声明式接法（上游栈 compose networks 外部网络）配置"
                fi
            fi ;;
    esac
    return 0
}

ins_derive_solution() {
    # GW-4 网络名派生（v28-P0″）：standalone 无上游时回退固定稳定名 devbox-gw-net
    # （幻影默认取消后 <上游>-gw-net 会渲染成非法空名网络）；决议 C 动态答出上游时 =
    # <上游容器名>-gw-net（与手册登记口径一致）。
    if [ -n "${DEPLOY_UPSTREAM_CONTAINER:-}" ]; then
        export DEPLOY_NET_NAME="${DEPLOY_UPSTREAM_CONTAINER}-gw-net"
    else
        export DEPLOY_NET_NAME="devbox-gw-net"
    fi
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
