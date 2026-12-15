#!/usr/bin/env bash
# =============================================================================
# svc-lib.sh —— svc 统一服务管理公共库（v24 SV-3 · 决议 D，改造方案 §2#3）
# 仓内源文件：common/deploy/svc-lib.sh；安装器落位：<部署目录>/bin/lib.sh（0755）。
# 被入口 bin/svc 与方案插件 bin/svc.d/<服务名>.sh source。职责：
#   1) 部署目录定位：SVC_DEPLOY_DIR 环境覆盖 > bin/ 上级目录推导（部署自含）
#   2) 分级日志 slog_info/slog_warn/slog_err（INFO/WARN/ERROR 前缀 + 时间戳 + 颜色；
#      非 TTY 或 SVC_NO_COLOR=1 自动去色）
#   3) sdie（报错即退 1）/ sconfirm（危险动作确认：--yes 或 SVC_YES=1 放行；
#      非交互且未放行一律拒绝——CI 语义安全）
#   4) scompose：docker compose 包装（自动 cd 部署目录 + -p 项目 + --env-file .env，
#      不改动调用方 PWD；项目名取 services.yaml meta.project，缺省回退目录名）
#   5) services.yaml 读取助手：svc_services_list / svc_field / svc_instances /
#      svc_yamlget / svc_env_val（.env 不 source 直读，防注入）
#   6) 服务全集与插件分发：svc_all_services（services.yaml ∪ bin/svc.d/*.sh 基名）；
#      svc_run_action（插件定义 svc_<动作> 则覆盖，否则走 svc_default_<动作> 兜底）
# 默认实现（插件缺失动作时兜底）：
#   deploy   = docker compose up -d <compose 名>（all=整栈 up -d）
#   undeploy = docker compose rm -sf <compose 名>（数据卷不动；需 --yes 确认）
#   status   = docker compose ps + 容器健康（.State.Health.Status，无 healthcheck
#              回退 .State.Status）
#   test     = source bin/selftest-lib.sh 后 st_run_all --service <服务名>
#              （--level/--project 透传；selftest-lib 定位：SVC_SELFTEST_LIB >
#              bin/selftest-lib.sh > <部署目录>/selftest-lib.sh）
#   logs     = docker compose logs --tail=<N> [-f]（默认跟随；--no-follow 关闭）
#   upgrade  = 框架占位（走 install.sh --action upgrade；深度接线 SV-4），rc=3
#   rollback = 能定位 installer-lib（SVC_INSTALLER_LIB）时委托 ins_rollback 既有
#              实现，否则给指引占位（深度接线 SV-4），rc=3
#   help     = services.yaml 条目 + svc.d 插件 svc_help_text 正文渲染；无参 = 总览
# 插件专属服务（仅在 svc.d 有插件、不在 services.yaml）：默认 compose 类实现一律
#   拒绝并提示（svc_yaml_managed 守护），由插件自行实现差异动作。
# 退出码约定：0 成功；1 动作失败；2 用法/未知服务或动作；3 占位动作未接线。
# 依赖：bash；docker + docker compose（运行期）；python3 + PyYAML（清单读取）。
# =============================================================================

set -u

SVC_C_INFO=""; SVC_C_WARN=""; SVC_C_ERR=""; SVC_C_OFF=""
if [ -t 2 ] && [ -z "${SVC_NO_COLOR:-}" ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != "dumb" ]; then
    SVC_C_INFO=$'\033[32m'; SVC_C_WARN=$'\033[33m'; SVC_C_ERR=$'\033[31m'; SVC_C_OFF=$'\033[0m'
fi

slog_info() { printf '%s[%s] [INFO]%s %s\n' "$SVC_C_INFO" "$(date '+%Y-%m-%d %H:%M:%S')" "$SVC_C_OFF" "$*" >&2; }
slog_warn() { printf '%s[%s] [WARN]%s %s\n' "$SVC_C_WARN" "$(date '+%Y-%m-%d %H:%M:%S')" "$SVC_C_OFF" "$*" >&2; }
slog_err()  { printf '%s[%s] [ERROR]%s %s\n' "$SVC_C_ERR" "$(date '+%Y-%m-%d %H:%M:%S')" "$SVC_C_OFF" "$*" >&2; }

sdie() { slog_err "$*"; exit 1; }

sconfirm() { # <提示>：危险动作确认（--yes/SVC_YES=1 放行；非交互未放行 → 拒绝）
    [ "${SVC_YES:-0}" = "1" ] && return 0
    if [ ! -t 0 ]; then
        slog_warn "$1（非交互环境且未给 --yes，拒绝执行）"
        return 1
    fi
    local a
    printf '%s%s [y/N]%s ' "$SVC_C_WARN" "$1" "$SVC_C_OFF" >&2
    read -r a
    case "$a" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

# ---- 部署目录定位与项目名 ----
SVC_DIR="${SVC_DEPLOY_DIR:-}"
if [ -z "$SVC_DIR" ]; then
    SVC_DIR="$(cd "$(dirname "$(dirname "${BASH_SOURCE[0]}")")" && pwd)"
fi

svc_project() { # 项目名：SVC_PROJECT > services.yaml meta.project > 部署目录名
    [ -n "${SVC_PROJECT:-}" ] && { printf '%s' "$SVC_PROJECT"; return 0; }
    SVC_PROJECT_CACHE="${SVC_PROJECT_CACHE:-$(svc_yamlget meta.project 2>/dev/null || true)}"
    [ -n "$SVC_PROJECT_CACHE" ] || SVC_PROJECT_CACHE="$(basename "$SVC_DIR")"
    printf '%s' "$SVC_PROJECT_CACHE"
}

scompose() { # docker compose 包装：自动 cd 部署目录 + 项目名 + .env（不改调用方 PWD）
    local proj envargs=()
    proj="$(svc_project)"
    [ -f "$SVC_DIR/.env" ] && envargs=(--env-file "$SVC_DIR/.env")
    ( cd "$SVC_DIR" && docker compose -p "$proj" ${envargs[@]+"${envargs[@]}"} "$@" )
}

# ---- services.yaml / .env 读取助手 ----
svc_yamlget() { # <点路径>：读取 services.yaml 标量（list/dict 以 JSON 输出；缺失 rc=1）
    [ -f "$SVC_DIR/services.yaml" ] || return 1
    python3 - "$SVC_DIR/services.yaml" "$1" <<'PY'
import sys, json
try:
    import yaml
except ImportError:
    sys.exit(1)
try:
    doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
except Exception:
    sys.exit(1)
cur = doc
for part in sys.argv[2].split("."):
    if not isinstance(cur, dict) or part not in cur:
        sys.exit(1)
    cur = cur[part]
if isinstance(cur, (dict, list)):
    print(json.dumps(cur, ensure_ascii=False))
elif cur is None:
    print("")
else:
    print(cur)
PY
}

svc_services_list() { # services.yaml 服务名清单（每行一个；无文件/无条目 → 空）
    [ -f "$SVC_DIR/services.yaml" ] || return 0
    python3 - "$SVC_DIR/services.yaml" <<'PY'
import sys
try:
    import yaml
except ImportError:
    sys.exit(0)
try:
    doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
except Exception:
    sys.exit(0)
svcs = doc.get("services") if isinstance(doc, dict) else None
if isinstance(svcs, dict):
    for k in svcs:
        print(k)
PY
    return 0
}

svc_field() { # <服务名> <字段>：services.yaml services.<名>.<字段>
    svc_yamlget "services.$1.$2"
}

svc_instances() { # <服务名>：实例清单 TSV（id\tcontainer\tport\troute；无 instances → 空）
    [ -f "$SVC_DIR/services.yaml" ] || return 0
    python3 - "$SVC_DIR/services.yaml" "$1" <<'PY'
import sys
try:
    import yaml
except ImportError:
    sys.exit(0)
try:
    doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
except Exception:
    sys.exit(0)
s = (doc.get("services") or {}).get(sys.argv[2]) if isinstance(doc, dict) else None
if isinstance(s, dict) and isinstance(s.get("instances"), list):
    for i in s["instances"]:
        if isinstance(i, dict):
            print("\t".join(str(i.get(k) if i.get(k) is not None else "") for k in
                            ("id", "container", "port", "route")))
PY
    return 0
}

svc_env_val() { # <KEY>：部署 .env 直读（不 source 防注入；缺失 → 空）
    [ -f "$SVC_DIR/.env" ] || return 0
    local line k v
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in ''|\#*) continue ;; esac
        case "$line" in *=*) ;; *) continue ;; esac
        k="${line%%=*}"
        [ "$k" = "$1" ] || continue
        v="${line#*=}"
        case "$v" in
            \"*\") v="${v#\"}"; v="${v%\"}" ;;
            \'*\') v="${v#\'}"; v="${v%\'}" ;;
        esac
        printf '%s' "$v"
        return 0
    done < "$SVC_DIR/.env"
    return 0
}

svc_yaml_managed() { # <服务名>：是否 services.yaml 条目（compose 可管理单元）
    svc_services_list | grep -qx -- "$1"
}

svc_compose_name() { # <服务名>：compose 侧服务名（services.yaml compose 字段映射，缺省同名）
    local c
    c="$(svc_field "$1" compose 2>/dev/null || true)"
    printf '%s' "${c:-$1}"
}

svc_compose_container() { # <服务名>：docker compose ps -q 解析容器 ID（无 docker/未拉起 → 空）
    command -v docker >/dev/null 2>&1 || return 0
    scompose ps -q "$(svc_compose_name "$1")" 2>/dev/null | head -1
}

# ---- 服务全集与插件分发 ----
svc_plugin_path() { # <服务名>：bin/svc.d/<名>.sh 存在则输出路径
    local p="$SVC_DIR/bin/svc.d/$1.sh"
    [ -f "$p" ] && { printf '%s' "$p"; return 0; }
    return 1
}

svc_load_plugin() { # <服务名>：source 插件（幂等；服务名中划线映射下划线防变量名非法）
    local p f
    p="$(svc_plugin_path "$1")" || return 1
    f="_svc_loaded_${1//-/_}"
    [ "${!f:-}" = "1" ] && return 0
    # shellcheck disable=SC1090
    . "$p"
    printf -v "$f" '%s' "1"
    return 0
}

svc_all_services() { # 服务全集 = services.yaml 服务 ∪ bin/svc.d/*.sh 基名（去重排序）
    {
        svc_services_list
        local f
        for f in "$SVC_DIR"/bin/svc.d/*.sh; do
            [ -f "$f" ] || continue
            basename "$f" .sh
        done
    } | sort -u
}

svc_run_action() { # <服务名> <动作>：插件 svc_<动作> 覆盖默认，否则 svc_default_<动作> 兜底
    local svc="$1" action="$2" fn
    svc_load_plugin "$svc" || true
    fn="svc_$action"
    if declare -f "$fn" >/dev/null 2>&1; then
        "$fn" "$svc"
        return $?
    fi
    fn="svc_default_$action"
    if declare -f "$fn" >/dev/null 2>&1; then
        "$fn" "$svc"
        return $?
    fi
    sdie "未知动作：$action（支持 deploy|undeploy|status|test|upgrade|rollback|logs|help）"
}

svc_selftest_lib() { # 定位 selftest-lib.sh（SVC_SELFTEST_LIB > bin/ > 部署目录根）
    local c
    for c in "${SVC_SELFTEST_LIB:-}" "$SVC_DIR/bin/selftest-lib.sh" "$SVC_DIR/selftest-lib.sh"; do
        [ -n "$c" ] && [ -f "$c" ] && { printf '%s' "$c"; return 0; }
    done
    return 1
}

# ---- 默认实现（svc_default_<动作>）----

svc_default_deploy() { # <服务名|all>：docker compose up -d
    local svc="${1:-all}"
    if [ "$svc" = "all" ]; then
        slog_info "部署整个服务栈（docker compose up -d，compose 服务名映射见 services.yaml）"
        scompose up -d || sdie "服务栈部署失败"
        return 0
    fi
    svc_yaml_managed "$svc" || { slog_warn "$svc 为插件专属服务（不在 services.yaml）且插件未实现 svc_deploy——无默认部署对象"; return 1; }
    local cn
    cn="$(svc_compose_name "$svc")"
    slog_info "部署服务 $svc（compose 服务：$cn）"
    scompose up -d "$cn" || sdie "服务部署失败：$cn"
}

svc_default_undeploy() { # <服务名|all>：docker compose rm -sf（数据卷不动；需 --yes）
    local svc="$1"
    sconfirm "确认下线 $svc？（容器停止并移除；数据卷保留）" || { slog_warn "已取消下线（未做任何变更）"; return 1; }
    if [ "$svc" = "all" ]; then
        local args=() s
        while IFS= read -r s; do
            [ -n "$s" ] || continue
            args+=("$(svc_compose_name "$s")")
        done < <(svc_services_list)
        [ "${#args[@]}" -gt 0 ] || { slog_warn "services.yaml 无服务条目，无可下线对象"; return 1; }
        slog_info "下线服务栈成员：${args[*]}（数据卷保留）"
        scompose rm -sf "${args[@]}" || sdie "服务栈下线失败"
        return 0
    fi
    svc_yaml_managed "$svc" || { slog_warn "$svc 为插件专属服务（不在 services.yaml）且插件未实现 svc_undeploy——无默认下线对象"; return 1; }
    local cn
    cn="$(svc_compose_name "$svc")"
    slog_info "下线服务 $svc（compose rm -sf $cn；数据卷保留）"
    scompose rm -sf "$cn" || sdie "服务下线失败：$cn"
}

svc_default_status() { # <服务名>：docker compose ps + 容器健康
    local svc="$1"
    svc_yaml_managed "$svc" || { slog_warn "$svc 为插件专属服务（不在 services.yaml）且插件未实现 svc_status——无默认状态探针"; return 1; }
    local cn
    cn="$(svc_compose_name "$svc")"
    scompose ps "$cn" || slog_warn "compose ps 失败（服务栈未拉起？）"
    local ctr st
    ctr="$(svc_field "$svc" container 2>/dev/null || true)"
    [ -n "$ctr" ] || return 0
    if command -v docker >/dev/null 2>&1 \
        && st="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$ctr" 2>/dev/null)"; then
        slog_info "容器健康：$ctr = $st"
    else
        slog_warn "容器不可查：$ctr（未运行？）"
        return 1
    fi
    return 0
}

svc_default_test() { # <服务名>：selftest-lib st_run_all --service 过滤
    local svc="$1"
    svc_yaml_managed "$svc" || { slog_warn "$svc 为插件专属服务（不在 services.yaml）且插件未实现 svc_test——无默认用例"; return 1; }
    local stl
    stl="$(svc_selftest_lib)" || sdie "selftest-lib 缺失（svc test 默认实现依赖 bin/selftest-lib.sh，请重跑 install.sh）"
    # shellcheck disable=SC1090
    . "$stl"
    slog_info "自检服务 $svc（st_run_all --service $svc --level ${SVC_LEVEL:-all}）"
    st_run_all "$SVC_DIR" --service "$svc" --project "$(svc_project)" --level "${SVC_LEVEL:-all}"
}

svc_default_logs() { # <服务名|all>：docker compose logs --tail=N [-f]
    local svc="$1" args=(--tail "${SVC_TAIL:-100}")
    [ "${SVC_FOLLOW:-1}" = "1" ] && args+=(-f)
    if [ "$svc" = "all" ]; then
        scompose logs "${args[@]}"
        return 0
    fi
    svc_yaml_managed "$svc" || { slog_warn "$svc 为插件专属服务（不在 services.yaml）且插件未实现 svc_logs——无默认日志源"; return 1; }
    scompose logs "${args[@]}" "$(svc_compose_name "$svc")"
}

svc_default_upgrade() { # 框架占位（深度接线 SV-4）：指引走安装器升级入口
    cat >&2 <<'EOF'
[WARN] svc upgrade 为框架占位（SV-3 未深度接线，见任务纪律）：
       升级请走仓内安装器入口 install.sh --action upgrade（沿用既有 .env 问卷答案，
       自动快照留证；svc 侧深度接线属 SV-4）。
EOF
    return 3
}

svc_default_rollback() { # 占位：能定位 installer-lib 时委托 ins_rollback 既有实现
    local ilib="${SVC_INSTALLER_LIB:-}"
    if [ -n "$ilib" ] && [ -f "$ilib" ]; then
        # shellcheck disable=SC1090
        . "$ilib"
        slog_info "委托 ins_rollback（快照回滚既有实现）：$SVC_DIR / $(svc_project)"
        ins_rollback "$SVC_DIR" "$(svc_project)"
        return $?
    fi
    cat >&2 <<'EOF'
[WARN] svc rollback 框架占位：未定位 installer-lib（可设 SVC_INSTALLER_LIB 指向
       仓内 common/deploy/installer-lib.sh 启用 ins_rollback 委托），深度接线属 SV-4；
       当前回滚请走 install.sh --action rollback。
EOF
    return 3
}

svc_help_entry() { # <服务名>：渲染 services.yaml 条目段（无该条目 → 静默）
    [ -f "$SVC_DIR/services.yaml" ] || return 0
    python3 - "$SVC_DIR/services.yaml" "$1" <<'PY'
import sys
try:
    import yaml
except ImportError:
    sys.exit(0)
try:
    doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
except Exception:
    sys.exit(0)
s = (doc.get("services") or {}).get(sys.argv[2]) if isinstance(doc, dict) else None
if not isinstance(s, dict):
    sys.exit(0)
print("  说明    : %s" % (s.get("help") or "-"))
print("  容器    : %s" % (s.get("container") or "-"))
print("  端口    : %s" % (s.get("port") if s.get("port") is not None else "-"))
print("  compose : %s" % (s.get("compose") or sys.argv[2]))
print("  分级    : %s" % (s.get("level") or "-"))
insts = s.get("instances") if isinstance(s.get("instances"), list) else []
if insts:
    print("  实例    : %d 个" % len(insts))
    for i in insts:
        if isinstance(i, dict):
            print("    - %-14s 端点 :%-6s 路由 %s" %
                  (str(i.get("id", "")), str(i.get("port", "")), str(i.get("route", "") or "-")))
tests = s.get("tests") if isinstance(s.get("tests"), list) else []
if tests:
    print("  用例    : %d 条（svc test %s 执行；明细见 services.yaml）" % (len(tests), sys.argv[2]))
PY
    return 0
}

svc_usage_main() { # svc 无参 help：用法 + 服务全集表
    cat <<EOF
svc —— 统一服务管理入口（v24 SV-3 · 决议 D）

用法：svc <服务名|all> <动作> [选项]
动作：deploy | undeploy | status | test | upgrade | rollback | logs | help
选项：--yes          危险动作（undeploy）免交互确认
      --level <级>   test 分级过滤 L1|L2|all（透传 selftest-lib，默认 all）
      --tail <N>     logs 回看行数（默认 100）
      --no-follow    logs 不跟随（默认 -f 跟随）
退出码：0 成功；1 动作失败；2 用法/未知服务或动作；3 占位动作未接线。
说明：插件覆盖——bin/svc.d/<服务名>.sh 存在则其 svc_<动作> 函数覆盖默认实现。

服务全集（services.yaml ∪ bin/svc.d 插件）：
EOF
    svc_services_list | while IFS= read -r s; do
        [ -n "$s" ] || continue
        printf '  %-16s %-4s %-16s %s\n' "$s" \
            "$(svc_field "$s" level 2>/dev/null || printf '-')" \
            "$(svc_compose_name "$s")" \
            "$(svc_field "$s" help 2>/dev/null | cut -c1-56 || true)"
    done
    local f
    for f in "$SVC_DIR"/bin/svc.d/*.sh; do
        [ -f "$f" ] || continue
        f="$(basename "$f" .sh)"
        svc_yaml_managed "$f" && continue
        printf '  %-16s %-4s %-16s %s\n' "$f" "插件" "-" "（插件专属服务：svc help $f 看差异说明）"
    done
    printf '更多：svc help <服务名>（services.yaml 条目 + 插件正文）\n'
}

svc_default_help() { # [<服务名>]：无参 = 总览；有参 = services.yaml 条目 + 插件正文
    local svc="${1:-}"
    if [ -z "$svc" ]; then
        svc_usage_main
        return 0
    fi
    echo "服务：$svc"
    if svc_yaml_managed "$svc"; then
        svc_help_entry "$svc"
    else
        echo "  （插件专属服务：不在 services.yaml——由 svc.d 插件管理）"
    fi
    if svc_load_plugin "$svc" && declare -f svc_help_text >/dev/null 2>&1; then
        echo "  ---- svc.d 插件说明 ----"
        svc_help_text "$svc"
    else
        echo "  （无 svc.d 插件差异说明——动作走默认实现）"
    fi
    return 0
}
