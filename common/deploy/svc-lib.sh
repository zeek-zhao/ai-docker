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
#   upgrade  = available-upgrade 标记驱动的滚动升级（改 .env → pull → up → L1
#              验证 → 绿摘要/红自动回滚）；无标记时提示已是最新并做远端 digest
#              比对兜底；--check 自备份仓拉最新标记比对落部署目录
#   rollback = 自含委托既有快照机制（installer-snapshots/<ts>/，布局与
#              installer-lib ins_snapshot_save 一致）：定位最新快照 → digest 回滚
#              → 重组容器 → L1 验证
#   help     = services.yaml 条目 + svc.d 插件 svc_help_text 正文渲染；无参 = 总览
# 插件专属服务（仅在 svc.d 有插件、不在 services.yaml）：默认 compose 类实现一律
#   拒绝并提示（svc_yaml_managed 守护），由插件自行实现差异动作。
# 退出码约定：0 成功；1 动作失败；2 用法/未知服务或动作；3 标记通道/快照缺失
#   （upgrade --check 无备份链路凭证、rollback 无部署快照时的指引性退出）。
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

svc_guard_project() { # <proj>：破坏性 compose 动作前校验容器归属项目（v27.1 W2② 防误删现役）
    # 背景：services.yaml 曾硬编码项目名（不随 --project 派生），svc undeploy --yes
    # 曾以错误项目名命中现役栈容器（破坏性）。
    # 口径一（v27.1 W2① 加固）：凡 compose 出生标签 com.docker.compose.project.config_files
    #   指向本目录 compose.yml 的现役容器，其项目标签必须 == 目标项目——container_name
    #   参数化（${DEPLOY_CONTAINER_NAME:-…}）后按名字反查不可靠，出生标签不受名字形态影响。
    # 口径二（原有）：services.yaml 声明 container 具体名且现役 → 项目标签比对。
    local proj="$1" s cname lbl mism=0
    command -v docker >/dev/null 2>&1 || return 0
    local _cf _lp _n
    while IFS='|' read -r _cf _lp _n; do
        [ "${_cf:-}" = "$SVC_DIR/compose.yml" ] || continue
        [ -n "${_lp:-}" ] || continue
        if [ "$_lp" != "$proj" ]; then
            printf '  ✗ 容器 %s 现役项目 [%s] ≠ svc 目标项目 [%s]（compose 出生目录=%s）\n' \
                "${_n#/}" "$_lp" "$proj" "$SVC_DIR" >&2
            mism=1
        fi
    done < <(docker ps -a --format '{{.ID}}' 2>/dev/null | while IFS= read -r _id; do
        docker inspect --format '{{index .Config.Labels "com.docker.compose.project.config_files"}}|{{index .Config.Labels "com.docker.compose.project"}}|{{.Name}}' "$_id" 2>/dev/null
    done)
    while IFS= read -r s; do
        [ -n "$s" ] || continue
        cname="$(svc_field "$s" container 2>/dev/null)"
        [ -n "$cname" ] || continue
        lbl="$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project"}}' "$cname" 2>/dev/null | head -n1)"
        [ -n "$lbl" ] || continue   # 容器不存在/非 compose 管理 → 无误删对象，放行
        if [ "$lbl" != "$proj" ]; then
            printf '  ✗ 容器 %s 现役项目 [%s] ≠ svc 目标项目 [%s]\n' "$cname" "$lbl" "$proj" >&2
            mism=1
        fi
    done < <(svc_services_list)
    if [ "$mism" = 1 ]; then
        printf '%s\n' "svc 中止：目标项目与现役容器归属不一致（v27.1 W2② 防误删现役栈）。" >&2
        printf '%s\n' "  请在正确部署目录内执行 svc，或显式 -e SVC_PROJECT=<实际项目名> 后重试。" >&2
        return 1
    fi
    return 0
}

scompose() { # docker compose 包装：自动 cd 部署目录 + 项目名 + .env（不改调用方 PWD）
    local proj envargs=() sub="${1:-}"
    proj="$(svc_project)"
    # v27.1 W2②：破坏性/状态变更动作先过项目归属守卫（只读命令不受限）
    case "$sub" in
        up|down|stop|start|restart|rm|kill|create|pull|build)
            svc_guard_project "$proj" || return 64 ;;
    esac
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

# ---- 升级/回滚（available-upgrade 标记链路，SV-4）----

svc_upgrade_markers() { # [服务名过滤] → TSV 行：service\tcurrent_digest\tnew_digest\tnew_tag\tdiscovered_at
    # 标记文件 yaml/json 均支持（json 优先，yaml 回退），单对象/数组皆可。
    local mk="$SVC_DIR/available-upgrade.json"
    [ -f "$mk" ] || return 1
    python3 - "$mk" "${1:-}" <<'PY'
import sys, json
p, flt = sys.argv[1], (sys.argv[2] if len(sys.argv) > 2 else "")
doc = None
try:
    with open(p, encoding="utf-8") as f:
        doc = json.load(f)
except Exception:
    try:
        import yaml
        with open(p, encoding="utf-8") as f:
            doc = yaml.safe_load(f)
    except Exception:
        sys.exit(1)
items = doc if isinstance(doc, list) else [doc]
n = 0
for it in items:
    if not isinstance(it, dict) or not it.get("service"):
        continue
    if flt and str(it.get("service")) != flt:
        continue
    print("\t".join(str(it.get(k) or "") for k in
                    ("service", "current_digest", "new_digest", "new_tag", "discovered_at")))
    n += 1
sys.exit(0 if (n or not flt) else 1)
PY
}

svc_marker_consume() { # <服务名>：从 available-upgrade.json 移除该服务条目（空则删文件）
    local mk="$SVC_DIR/available-upgrade.json"
    [ -f "$mk" ] || return 0
    python3 - "$mk" "$1" <<'PY'
import sys, json, os
p, svc = sys.argv[1], sys.argv[2]
try:
    with open(p, encoding="utf-8") as f:
        doc = json.load(f)
except Exception:
    sys.exit(0)
items = doc if isinstance(doc, list) else [doc]
rest = [i for i in items if isinstance(i, dict) and i.get("service") != svc]
if len(rest) == len(items):
    sys.exit(0)
if not rest:
    os.remove(p); sys.exit(0)
tmp = p + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(rest, f, ensure_ascii=False, indent=2)
    f.write("\n")
os.replace(tmp, p)
PY
}

svc_image_repo() { # <镜像引用>：去 @digest 与 :tag 得 repo 基座（registry.example/web@sha256:x → registry.example/web）
    local r="$1"
    case "$r" in *@*) r="${r%%@*}" ;; esac
    case "$r" in *:*) r="${r%:*}" ;; esac
    printf '%s' "$r"
}

svc_image_tag() { # <镜像引用>：取 :tag（无 tag → 空）
    local r="$1" t=""
    case "$r" in *@*) r="${r%%@*}" ;; esac
    case "$r" in *:*) t="${r##*:}" ;; esac
    printf '%s' "$t"
}

svc_env_set() { # <KEY> <VALUE>：重写部署 .env 中该键（保留其余行与文件权限；不 source）
    local k="$1" v="$2" f="$SVC_DIR/.env" tmp line found=0
    [ -f "$f" ] || { slog_err ".env 缺失：$f"; return 1; }
    tmp="$f.svc-upgrade.tmp"
    : > "$tmp"
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in
            "$k="*) printf '%s=%s\n' "$k" "$v"; found=1 ;;
            *) printf '%s\n' "$line" ;;
        esac
    done < "$f" > "$tmp"
    [ "$found" = "0" ] && printf '%s=%s\n' "$k" "$v" >> "$tmp"
    chmod 600 "$tmp" 2>/dev/null || true
    mv "$tmp" "$f"
}

svc_current_digest() { # <服务名>：现役容器镜像 digest（docker inspect .Image；失败回退 .env DEPLOY_IMAGE 原值）
    local ctr dg
    ctr="$(svc_compose_container "$1")"
    if [ -n "$ctr" ]; then
        dg="$(docker inspect -f '{{.Image}}' "$ctr" 2>/dev/null || true)"
        [ -n "$dg" ] && { printf '%s' "$dg"; return 0; }
    fi
    svc_env_val DEPLOY_IMAGE
}

svc_remote_digest() { # <镜像引用>：远端 manifest digest（docker manifest inspect -v；失败 → 空，rc1）
    command -v docker >/dev/null 2>&1 || return 1
    docker manifest inspect -v "$1" 2>/dev/null | python3 -c 'import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
if isinstance(d, list):
    d = d[0] if d else {}
print(((d.get("Descriptor") or {}).get("digest")) or "")' || return 1
}

svc_snapshot_latest() { # → 最新快照目录（$SVC_DIR/installer-snapshots/<ts>，与 installer-lib 口径一致；无 → rc1）
    local base="$SVC_DIR/installer-snapshots" latest
    [ -d "$base" ] || return 1
    latest="$(ls -1d "$base"/*/ 2>/dev/null | sort | tail -n 1)"
    [ -n "$latest" ] || return 1
    printf '%s' "${latest%/}"
}

svc_snapshot_save() { # 升级前快照（布局与 installer-lib ins_snapshot_save 一致：digest/env.bak/env.hash/compose.yml）。
    # 说明：svc 部署目录不强制携带 installer-lib，故此处自含实现；混合版本栈
    # 的全量回滚以最新快照 digest 为基线（与 installer 口径一致），单服务升级
    # 场景快照即时留存该服务旧版。
    command -v docker >/dev/null 2>&1 || { slog_warn "无 docker——无法留存升级前快照（中止升级）"; return 1; }
    local ts sd cur dg
    ts="$(date +%Y%m%d-%H%M%S)"
    sd="$SVC_DIR/installer-snapshots/$ts"
    mkdir -p "$sd" || { slog_err "快照目录创建失败：$sd"; return 1; }
    dg=""
    cur="$(scompose ps -q 2>/dev/null | head -n 1)"
    [ -n "$cur" ] && dg="$(docker inspect -f '{{.Image}}' "$cur" 2>/dev/null || true)"
    [ -n "$dg" ] || dg="$(svc_env_val DEPLOY_IMAGE)"
    [ -n "$dg" ] || dg="$(grep -E '^[[:space:]]*image:' "$SVC_DIR/compose.yml" 2>/dev/null | head -n 1 | awk '{print $2}' | tr -d '"')"
    printf '%s\n' "$dg" > "$sd/digest"
    [ -f "$SVC_DIR/.env" ] && { cp "$SVC_DIR/.env" "$sd/env.bak" && chmod 600 "$sd/env.bak"; }
    [ -f "$SVC_DIR/.env" ] && { sha256sum "$SVC_DIR/.env" 2>/dev/null | awk '{print $1}' > "$sd/env.hash"; }
    [ -f "$SVC_DIR/compose.yml" ] && cp "$SVC_DIR/compose.yml" "$sd/compose.yml"
    slog_info "升级前快照已留存：$sd（digest=$(printf '%s' "$dg" | cut -c1-24)…）"
}

svc_upgrade_check() { # svc upgrade --check：自备份仓拉最新 available-upgrade 标记与部署目录比对并落位。
    # 中转口径：runner 无宿主，部署目录直写不可达——nightly 巡检把标记写入备份仓，
    # 部署侧经本命令拉取落位（备份仓中转，见 mirror-sync.yml upgrade-marker 作业注释）。
    local mk="$SVC_DIR/available-upgrade.json" fetched="$SVC_DIR/.available-upgrade.fetched"
    rm -f "$fetched"
    if [ -n "${SVC_UPGRADE_MARKER:-}" ] && [ -f "$SVC_UPGRADE_MARKER" ]; then
        cp "$SVC_UPGRADE_MARKER" "$fetched"   # 本地直供口径（离线/测试）
    else
        local blib repo branch path url work
        blib="${SVC_BACKUP_LIB:-}"
        [ -n "$blib" ] && [ -f "$blib" ] || blib="$SVC_DIR/bin/backup-lib.sh"
        [ -f "$blib" ] || blib="$SVC_DIR/backup-lib.sh"
        [ -f "$blib" ] || blib="/kit/common/backup-lib.sh"
        repo="${SVC_BK_REPO:-zeek-zhao/backup}"
        branch="${SVC_BK_BRANCH:-main}"
        path="${SVC_BK_PATH:-devbox/available-upgrade.json}"
        if [ -f "$blib" ]; then
            # shellcheck disable=SC1090
            . "$blib"
            bk_set_mode "${SVC_BK_MODE:---git}"
            bk_download_file "$repo" "$branch" "$path" "$fetched" \
                || { slog_warn "备份仓标记拉取失败（${repo}@${branch}:${path}）"; rm -f "$fetched"; return 1; }
        else
            # 裸部署目录（无 backup-lib）：git 通道自含兜底，与 backup-lib git 模式同链路
            [ -n "${GIT_PUSH_CRED:-}" ] || { slog_err "--check 需备份仓凭证：设 GIT_PUSH_CRED=user:token，或 SVC_BACKUP_LIB 指向 backup-lib.sh，或 SVC_UPGRADE_MARKER 直供本地标记"; return 3; }
            url="https://${GIT_PUSH_CRED}@github.com/${repo}.git"
            work="$(mktemp -d)"
            if git clone -q --depth 1 --branch "$branch" "$url" "$work/r" 2>/dev/null && [ -f "$work/r/$path" ]; then
                cp "$work/r/$path" "$fetched"
            else
                slog_warn "备份仓标记拉取失败（${repo}@${branch}:${path}）"; rm -rf "$work"; rm -f "$fetched"; return 1
            fi
            rm -rf "$work"
        fi
    fi
    # 比对与落位：与部署目录既有标记逐字节相同则不覆盖（保留首次发现时间口径）
    if [ -f "$mk" ] && cmp -s "$fetched" "$mk"; then
        slog_info "备份仓标记与部署目录一致（无变化）"
        rm -f "$fetched"
        svc_upgrade_markers | while IFS=$'\t' read -r s _c n _t at; do
            [ -n "$s" ] && slog_info "$s：新版本可用 ${n:-未知}（发现于 ${at:-未知}）——可执行 svc $s upgrade"
        done
        return 0
    fi
    mv "$fetched" "$mk" && chmod 644 "$mk" 2>/dev/null || true
    slog_info "已自备份仓拉取最新标记并落位：$mk"
    svc_upgrade_markers | while IFS=$'\t' read -r s _c n _t at; do
        [ -n "$s" ] && slog_info "$s：新版本可用 ${n:-未知}（发现于 ${at:-未知}）——可执行 svc $s upgrade"
    done
    return 0
}

svc_upgrade_one() { # <服务名>：单服务升级状态机（标记→快照→改 .env→pull→up→L1→绿摘要/红自动回滚）
    local svc="$1" mark mk new_digest new_tag found_at repo old_ref new_ref stl
    svc_yaml_managed "$svc" || { slog_warn "$svc 为插件专属服务（services.yaml 无条目）——由插件自行实现 svc_upgrade，框架不代升级"; return 1; }
    mk="$SVC_DIR/available-upgrade.json"
    mark=""
    [ -f "$mk" ] && mark="$(svc_upgrade_markers "$svc" | head -n 1)"
    if [ -z "$mark" ]; then
        # 无标记：提示已是最新，远端 digest 比对兜底（口径见 svc_remote_digest）
        slog_info "$svc：无 available-upgrade 标记——已是最新；远端 digest 比对兜底……"
        local ref cur_d rem_d
        ref="$(svc_env_val DEPLOY_IMAGE)"
        [ -n "$ref" ] || { slog_warn "无法兜底：.env 无 DEPLOY_IMAGE（可 svc upgrade --check 自备份仓拉取标记）"; return 1; }
        if [ -z "$(svc_image_tag "$ref")" ]; then
            slog_info "DEPLOY_IMAGE 已 digest 锁定（无 tag 基线）——以标记为准（svc upgrade --check 自备份仓拉取）"
            return 0
        fi
        cur_d="$(svc_current_digest "$svc")"
        rem_d="$(svc_remote_digest "$(svc_image_repo "$ref"):$(svc_image_tag "$ref")")"
        if [ -z "$rem_d" ]; then
            slog_warn "远端 digest 不可得（docker manifest inspect 失败）——兜底跳过；如需升级走 svc upgrade --check 拉标记"
            return 0
        fi
        if [ "$rem_d" = "$cur_d" ]; then
            slog_info "远端 digest 一致——$svc 已是最新"
            return 0
        fi
        slog_warn "$svc 存在更新（当前 ${cur_d:0:24}… ≠ 远端 ${rem_d:0:24}…）但无可用标记；执行 svc upgrade --check 自备份仓拉取最新标记后重试"
        return 1
    fi
    # ---- 标记驱动升级 ----
    IFS=$'\t' read -r _svc _cur new_digest new_tag found_at <<< "$mark"
    repo="$(svc_image_repo "$(svc_env_val DEPLOY_IMAGE)")"
    [ -n "$repo" ] || { slog_err "无法推导镜像仓库（.env DEPLOY_IMAGE 缺失）"; return 1; }
    if [ -n "$new_digest" ]; then
        new_ref="${repo}@${new_digest}"
    elif [ -n "$new_tag" ]; then
        new_ref="${repo}:${new_tag}"
    else
        slog_err "标记缺 new_digest/new_tag（$svc）"; return 1
    fi
    old_ref="$(svc_env_val DEPLOY_IMAGE)"
    slog_info "$svc 升级：$old_ref → $new_ref（标记发现于 ${found_at:-未知}）"
    svc_snapshot_save || { slog_err "升级前快照失败（中止升级，未做任何变更）"; return 1; }
    svc_env_set DEPLOY_IMAGE "$new_ref" || return 1
    if ! scompose pull "$(svc_compose_name "$svc")"; then
        slog_err "镜像拉取失败——还原 .env 并保持现役容器（未重组）"
        svc_env_set DEPLOY_IMAGE "$old_ref"
        return 1
    fi
    if ! scompose up -d "$(svc_compose_name "$svc")"; then
        slog_err "容器重组失败——还原 .env 并重组回旧版"
        svc_env_set DEPLOY_IMAGE "$old_ref"
        scompose up -d "$(svc_compose_name "$svc")" || true
        return 1
    fi
    slog_info "L1 自检验证（st_run_all --service $(svc_compose_name "$svc") --level L1）……"
    stl="$(svc_selftest_lib)" || { slog_err "selftest-lib 缺失——视为验证失败，自动回滚"; svc_rollback_inner "$svc"; return 1; }
    # shellcheck disable=SC1090
    . "$stl"
    if st_run_all "$SVC_DIR" --service "$svc" --project "$(svc_project)" --level L1; then
        slog_info "升级完成：$svc → $new_ref（旧：$old_ref）——标记已消费"
        svc_marker_consume "$svc"
        return 0
    fi
    slog_err "L1 验证未通过——自动回滚 $svc（委托 svc rollback 既有快照链路）"
    svc_rollback_inner "$svc"
    return 1
}

svc_rollback_inner() { # <服务名|all>：定位最新快照 → digest 回滚 → 重组容器 → L1 验证
    local tgt="$1" sd dg stl rc2=0
    sd="$(svc_snapshot_latest)" \
        || { slog_err "无部署快照可回滚（$SVC_DIR/installer-snapshots/ 为空）；回滚请走 install.sh --action rollback"; return 3; }
    dg="$(tr -d '\r\n' < "$sd/digest" 2>/dev/null)"
    [ -n "$dg" ] || { slog_err "快照 $sd 缺 digest，无法回滚"; return 1; }
    slog_info "回滚目标镜像：$dg（快照 $sd）"
    [ -f "$sd/env.bak" ] && { cp "$sd/env.bak" "$SVC_DIR/.env" && chmod 600 "$SVC_DIR/.env"; }
    # digest 已在本地（升级拉取过），PULL_POLICY=missing 免拉取；shell env 优先于 .env（compose 变量替换口径）
    export DEPLOY_IMAGE="$dg"
    export PULL_POLICY="missing"
    if [ "$tgt" = "all" ]; then
        scompose up -d --force-recreate || { slog_err "栈重组失败"; return 1; }
    else
        scompose up -d --force-recreate "$(svc_compose_name "$tgt")" \
            || { slog_err "容器重组失败：$(svc_compose_name "$tgt")"; return 1; }
    fi
    stl="$(svc_selftest_lib)" || { slog_warn "selftest-lib 缺失——回滚已重组但未验证"; return 0; }
    # shellcheck disable=SC1090
    . "$stl"
    if [ "$tgt" = "all" ]; then
        st_run_all "$SVC_DIR" --project "$(svc_project)" --level L1 || rc2=$?
    else
        st_run_all "$SVC_DIR" --service "$tgt" --project "$(svc_project)" --level L1 || rc2=$?
    fi
    if [ "$rc2" -eq 0 ]; then
        slog_info "回滚完成且 L1 通过（$tgt → $dg）"
    else
        slog_err "回滚已重组但 L1 仍有失败（rc=$rc2）——排查 docker compose logs"
    fi
    return "$rc2"
}

# ---- 默认实现（svc_default_<动作>）----

svc_default_upgrade() { # <服务名|all>：available-upgrade 标记驱动的滚动升级；SVC_CHECK=1 时走 --check 通道
    if [ "${SVC_CHECK:-0}" = "1" ]; then svc_upgrade_check; return $?; fi
    local tgt="$1" rc=0 marks s
    if [ "$tgt" = "all" ]; then
        if ! [ -f "$SVC_DIR/available-upgrade.json" ]; then
            slog_info "无 available-upgrade 标记——已是最新（svc upgrade --check 可自备份仓拉取最新标记）"
            return 0
        fi
        marks="$(svc_upgrade_markers)" || { slog_warn "标记文件解析失败：$SVC_DIR/available-upgrade.json"; return 1; }
        [ -n "$marks" ] || { slog_info "标记为空——已是最新"; return 0; }
        while IFS=$'\t' read -r s _rest; do
            [ -n "$s" ] || continue
            svc_upgrade_one "$s" || rc=1
        done <<< "$marks"
        return "$rc"
    fi
    svc_upgrade_one "$tgt"
}

svc_default_rollback() { # <服务名|all>：委托既有快照机制（installer-snapshots/<ts>/）回滚
    svc_rollback_inner "$1"
}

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
      --check        upgrade 专用：自备份仓拉最新 available-upgrade 标记比对落部署目录
      --tail <N>     logs 回看行数（默认 100）
      --no-follow    logs 不跟随（默认 -f 跟随）
退出码：0 成功；1 动作失败；2 用法/未知服务或动作；3 标记通道/快照缺失（指引性退出）。
说明：插件覆盖——bin/svc.d/<服务名>.sh 存在则其 svc_<动作> 函数覆盖默认实现；
      upgrade 读部署目录 available-upgrade.json 标记（nightly 巡检经备份仓中转写入，
      svc upgrade --check 拉取落位），绿=改 .env→pull→up→L1 验证，红=自动回滚；
      rollback 委托既有快照机制（installer-snapshots/<ts>/ 最新快照 digest 回滚）。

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
