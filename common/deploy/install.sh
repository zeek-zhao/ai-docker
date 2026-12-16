#!/usr/bin/env bash
# =============================================================================
# install.sh —— 一键部署统一入口（GW-4，五方案共用）
#
# 用法：
#   install.sh --scheme <id> [installer_main 其余参数]
#   install.sh --list
#   install.sh                       # 交互选单（TTY）；非交互需 --scheme 或 DEPLOY_SOLUTION_ID
#
# 套件容器形态（v27 T-S1）：ghcr.io/zeek-zhao/deploy-suite:kit 入口即本脚本（tini 直启）；
#   启动即 ins_suite_boot：/work 强制（缺挂载打「未检测到 /work 挂载」+标准命令示例后非 0 退出）
#   → HOST_WORK 三级探测 export（env > docker.sock ancestor 反查 > mountinfo）；
#   部署目录缺省 /work/<方案ID>（宿主落盘），产物落盘后归还宿主属主；--force-port 跳过端口占用检测。
#
# 参数透传 installer_main：--deploy-dir/--project/--non-interactive|--yes/
#   --upgrade|--reset|--rollback|--view|--dry-run|--show-secrets|--force-port
# 问卷契约：全部 DEPLOY_* 环境变量可覆盖交互输入；部署目录缺省 DEPLOY_DIR env，
#   未给时套件内 /work/<方案ID>、仓内 $HOME/<方案ID>（与 questions.yaml default ~/ <方案ID> 同址；
#   问卷改答 DEPLOY_DIR 时 installer_main 自动迁移落位）。
#
# 布局探测（按序）：
#   ① 仓内   <本脚本>/../../solutions/<id>/deploy/questions.yaml
#   ② kit 多方案   ${INS_KIT_ROOT:-/kit}/solutions/<id>/deploy/questions.yaml
#   ③ kit 单方案兜底 ${INS_KIT_ROOT:-/kit}/deploy/questions.yaml（solution 元数据匹配）
#      ——与 installer-entry.sh 探测口径一致；installer_main --solution-dir 接方案 deploy 目录。
# =============================================================================
set -u
INS_ROOT_HINT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=installer-lib.sh disable=SC1091
. "$INS_ROOT_HINT/installer-lib.sh"

ins_install_candidates() { # → stdout："方案ID:deploy目录" 行（布局探测按序，ID 去重）
    local base d sid seen=""
    for base in "$INS_ROOT_HINT/../../solutions" "${INS_KIT_ROOT:-/kit}/solutions"; do
        [ -d "$base" ] || continue
        for d in "$base"/*/deploy/questions.yaml; do
            [ -f "$d" ] || continue
            sid="$(basename "$(dirname "$(dirname "$d")")")"
            case " $seen " in *" $sid "*) continue ;; esac
            seen="$seen $sid"
            printf '%s:%s\n' "$sid" "$(dirname "$d")"
        done
    done
    # kit 单方案兜底（/kit/deploy 布局；installer-entry.sh 同款）
    local single="${INS_KIT_ROOT:-/kit}/deploy/questions.yaml"
    if [ -f "$single" ]; then
        sid="$(ins_read_meta "$single" solution)"
        [ -n "$sid" ] || sid="kit"
        case " $seen " in *" $sid "*) ;; *) printf '%s:%s\n' "$sid" "$(dirname "$single")" ;; esac
    fi
    return 0
}

ins_install_resolve() { # <scheme> → stdout：方案 deploy 目录；未找到 return 1
    local scheme="$1" line
    while IFS= read -r line; do
        [ "${line%%:*}" = "$scheme" ] && { printf '%s\n' "${line#*:}"; return 0; }
    done < <(ins_install_candidates)
    return 1
}

ins_install_menu() { # 交互选单 → stdout：选中 "方案ID:deploy目录"
    local cands line i=0
    local ids=() dirs=()
    cands="$(ins_install_candidates)"
    [ -n "$cands" ] || ins_die "未发现可部署方案（仓内 solutions/ 或 \$INS_KIT_ROOT/solutions 均为空）"
    echo "==== 一键部署 · 请选择方案 ===="
    while IFS= read -r line; do
        i=$((i + 1))
        ids+=("${line%%:*}")
        dirs+=("${line#*:}")
        printf '  %d) %s\n' "$i" "${line%%:*}"
    done <<<"$cands"
    local pick
    while :; do
        printf '输入编号 [1-%d]: ' "$i"
        IFS= read -r pick || ins_die "已取消（未做任何改动）"
        case "$pick" in *[!0-9]*|"") echo "  无效输入" >&2; continue ;; esac
        if [ "$pick" -ge 1 ] && [ "$pick" -le "$i" ]; then break; fi
        echo "  无效输入" >&2
    done
    printf '%s:%s\n' "${ids[$((pick - 1))]}" "${dirs[$((pick - 1))]}"
}

ins_install_main() {
    local scheme="${DEPLOY_SOLUTION_ID:-}" list=0
    local pass=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --scheme) scheme="$2"; shift 2 ;;
            --list) list=1; shift ;;
            --help|-h)
                sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
                return 0 ;;
            *) pass+=("$1"); shift ;;
        esac
    done

    if [ "$list" = "1" ]; then
        ins_install_candidates | cut -d: -f1
        return 0
    fi

    ins_suite_boot   # v27 套件容器自适配：/work 强制 + HOST_WORK 探测 export（仓内宿主跑 no-op）；--list 不受限

    # 方案定位：--scheme / DEPLOY_SOLUTION_ID → 探测；缺省交互选单（非交互即报错）
    local sdir=""
    if [ -n "$scheme" ]; then
        sdir="$(ins_install_resolve "$scheme")" \
            || ins_die "未知方案: $scheme（可用：$(ins_install_candidates | cut -d: -f1 | tr '\n' ' ')）"
    elif ins_is_interactive; then
        local picked
        picked="$(ins_install_menu)" || return $?
        scheme="${picked%%:*}"
        sdir="${picked#*:}"
    else
        ins_die "非交互模式需 --scheme <id>（或 DEPLOY_SOLUTION_ID）。可用：$(ins_install_candidates | cut -d: -f1 | tr '\n' ' ')"
    fi
    [ -f "$sdir/questions.yaml" ] || ins_die "方案 deploy 目录缺问卷定义: $sdir/questions.yaml"

    # 部署目录缺省：DEPLOY_DIR env > $HOME/<方案ID>（问卷改答时 installer_main 迁移落位）
    if [ -z "${DEPLOY_DIR:-}" ]; then
        local has_dd=0 a
        for a in ${pass[@]+"${pass[@]}"}; do
            [ "$a" = "--deploy-dir" ] && has_dd=1
        done
        if [ "$has_dd" = "1" ]; then
            :
        elif ins_in_suite_kit; then
            export INS_DEPLOY_DIR_DEFAULT="/work/$scheme"   # v27：套件缺省 /work/<方案ID>（宿主落盘；问卷默认同址，回车即纳）
            pass+=("--deploy-dir" "$INS_DEPLOY_DIR_DEFAULT")
        else
            pass+=("--deploy-dir" "$HOME/$scheme")
        fi
    fi

    ins_log "统一入口：方案=$scheme 目录=$sdir"
    installer_main --solution-dir "$sdir" ${pass[@]+"${pass[@]}"}
}

ins_install_main "$@"
