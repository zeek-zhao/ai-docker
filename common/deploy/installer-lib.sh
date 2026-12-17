#!/usr/bin/env bash
# =============================================================================
# installer-lib.sh —— v22 一键部署公共框架（阶段二，方案五 形态 A）
#
# 定位：五方案共用的一键部署引擎。kit 镜像内由 installer-entry.sh 调起，
#       零仓库依赖完成：问卷 → 生成 .env/compose.yml → 拉起服务栈 → verify → 部署报告 → 摘要。
#
# 能力：
#   1. 问卷引擎：TTY 检测（交互/非交互双模式）；questions.yaml（schema v1|v2）定义项
#      （提示语/默认值/校验规则/凭证生成）；DEPLOY_* 环境变量覆盖交互输入（契约）；
#      答案落 <DEPLOY_DIR>/.env（0600）；凭证自动生成（openssl rand 口径，uuid 回落）。
#      v24 SV-1（决议 A）：v2 新增 multi-instance 三步问卷（类型多选→每类型实例数→
#      每实例端口[9101 起跨类型连续递增]+每实例凭证[必填无默认]），动态实例循环渲染。
#   2. compose 渲染：templates/compose.yml.tmpl + 严格 ${VAR} 替换（envsubst 口径，
#      实现走 python3 以支持：值内 $ 转义 $$ 进 compose、排除名单、未定义变量即失败）。
#      变量清单唯一来源 = templates/env.tmpl。
#   3. 幂等控制：检测既有部署（compose.yml 存在且容器在）→ 交互菜单 [U]升级/[R]重置/
#      [V]查看/[Q]退出；升级=拉新镜像重组栈（数据卷/配置不动）；--rollback 用部署快照
#      （installer-snapshots/<ts>/{digest,env.hash}）回上一版镜像。
#   4. verify 钩子：部署完成后自动执行 <方案deploy目录>/verify.sh（有则跑，失败仅告警）。
#   5. 互斥与方案配置生成（v24 SV-1）：安装 mcp-gw/devbox-gw 前检测 devbox-ssh/
#      devbox-dsh 在役容器（决议 C 网关二选一；devbox-gw 上游默认值取检测态，
#      ins_default_override 钩子）；方案 deploy/gen-config.py 存在时以 python3 执行
#      （services.<类型>.instances[] 动态 yaml 结构不适合 envsubst，口径注明）。
#   6. 部署报告（v26 T-D3，拍板 d）：成功收尾自动写 <DEPLOY_DIR>/reports/
#      部署报告-<YYYYMMDD-HHMMSS>.md（ins_write_report：模板渲染 reports/deploy-report.md.tmpl
#      方案级可覆盖；问卷摘要凭证 [REDACTED] 脱敏；失败不阻断部署完成态）。
#
# questions.yaml 约定（schema v1|v2）：
#   schema: v1
#   solution: devbox-ssh          # 方案 ID（会话/快照标识）
#   project: devbox-ssh           # compose 项目名（= 容器名族前缀，固定契约）
#   image_repo: ghcr.io/xxx/devbox-ssh
#   questions:
#     - var: DEPLOY_WEB_PORT      # ^[A-Z][A-Z0-9_]*$（输出源白名单）
#       prompt: "Web 端口"
#       default: "8000"           # 字符串；"auto" = 自动生成（gen 指定口径）
#       validate: port            # port|port0|bool|nonempty|path|url|tag|min16|any
#       secret: false             # true 时交互输入不回显、摘要打码
#       gen: password             # password(base64 18 清洗)|hex16|hex24|hex12
#       required: false
#
# 渲染派生变量（公共框架提供，方案可在 <solution>/deploy/derive.sh 钩子覆盖补充）：
#   DEPLOY_HOST_DIR / DEPLOY_IMAGE / PULL_POLICY / DEPLOY_CONFIG_FILE / DEPLOY_GEN_DIR
#   DEPLOY_UPSTREAM_CONTAINER / DEPLOY_CADDY_GATEWAY_KEYS / DEPLOY_HELP_HASH_BCRYPT
#   DEPLOY_GLUE_MOUNT / DEPLOY_CADDYFILE / DEPLOY_HELP_MOUNT / DEPLOY_HELP_REPORT_MOUNT
#
# 约束：本库只被 source，不独立执行；不 set -e/-u（避免污染宿主会话），关键错误走 ins_die。
# =============================================================================
INS_LIB_VERSION="v28 1.5.0（v27-ts1 1.4.0 基线 + P0-2 HOST_WORK 四档探测（显式/自动探测/dind/失败）与报告宿主 WORK 行/P0-3 端口占用检测叠加宿主 docker 发布端口视角）"
INS_QUIET="${INS_QUIET:-0}"
INS_NONINTERACTIVE="${INS_NONINTERACTIVE:-0}"
INS_WARN_LOG="" # 告警收集（ins_warn 登记；installer_main 每轮复位 → 部署报告「告警与遗留」节，v26 T-D3）
INS_KIT_ROOT="${INS_KIT_ROOT:-/kit}"          # 套件镜像内安装根（Dockerfile.suite COPY 目标，v27 T-S1）
INS_SUITE_IMAGE="${INS_SUITE_IMAGE:-ghcr.io/zeek-zhao/deploy-suite:kit}"
INS_FORCE_PORT="${INS_FORCE_PORT:-0}"         # --force-port / env INS_FORCE_PORT=1：跳过端口占用检测（用户显式豁免）

# -----------------------------------------------------------------------------
# 基础工具
# -----------------------------------------------------------------------------
ins_log() { [ "$INS_QUIET" = "1" ] || printf '[ins] %s\n' "$*"; }
ins_warn() { # 告警：stderr 即时输出 + 收集登记（INS_WARN_LOG，部署报告「告警与遗留」节消费）
    printf '[ins][警告] %s\n' "$*" >&2
    INS_WARN_LOG+="[ins][警告] $*"$'\n'
    return 0
}
ins_die() {
    printf '[ins][错误] %s\n' "$*" >&2
    exit 1
}
ins_cmd() { command -v "$1" >/dev/null 2>&1; }

# 交互判定：stdin 为 TTY 且未被 DEPLOY_NONINTERACTIVE/--non-interactive 关闭
ins_is_interactive() {
    [ "$INS_NONINTERACTIVE" = "1" ] && return 1
    [ -t 0 ] && return 0
    return 1
}

# -----------------------------------------------------------------------------
# 套件容器自适配（v27 T-S1：原 magpie kit_autowire 实证逻辑下沉泛化，五方案共用）
# -----------------------------------------------------------------------------
ins_in_suite_kit() { # 套件容器判定：本库位于 INS_KIT_ROOT/common/deploy（宿主仓内布局不命中）
    local self_dir
    self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || return 1
    [ "$self_dir" = "$INS_KIT_ROOT/common/deploy" ] && return 0
    return 1
}

ins_suite_run_hint() { # 标准调用命令示例（契约 §2 锚点；<部署根>/<宿主> 由用户替换为实际路径）
    cat <<EOF
docker run -it --rm \\
  -v /var/run/docker.sock:/var/run/docker.sock \\
  -v <部署根>:/work \\
  -e HOST_WORK=<部署根> \\
  -v <宿主>/.secrets/ts_token:/run/secrets/ts_token:ro \\
  ${INS_SUITE_IMAGE} [--scheme <方案ID>]
EOF
}

ins_detect_host_work() { # HOST_WORK 三级探测（config-lib detect_host_work 同源口径）；stdout=宿主绝对路径，非 0=失败
    local _hw
    # ① 显式 env：HOST_WORK（v27 套件口径）→ MAGPIE_HOST_WORK（旧口径）
    for _hw in "${HOST_WORK:-}" "${MAGPIE_HOST_WORK:-}"; do
        if [ -n "$_hw" ]; then printf '%s\n' "$_hw"; return 0; fi
    done
    # ② docker.sock 按 ancestor 反查本容器 /work 挂载源（唯一实例时可靠）
    if [ -S /var/run/docker.sock ] && ins_cmd docker; then
        _hw="$(docker ps -q --filter ancestor="$INS_SUITE_IMAGE" 2>/dev/null | head -1 \
              | xargs -r docker inspect --format '{{range .Mounts}}{{if eq .Destination "/work"}}{{.Source}}{{end}}{{end}}' 2>/dev/null | head -1)" || _hw=""
        if [ -n "$_hw" ]; then printf '%s\n' "$_hw"; return 0; fi
    fi
    # ③ mountinfo root 字段兜底（跨挂载点时可能缺前缀）
    if [ -r /proc/self/mountinfo ]; then
        _hw="$(grep ' /work ' /proc/self/mountinfo | awk '{print $4}' | grep '^/' | head -1)"
        if [ -n "$_hw" ]; then printf '%s\n' "$_hw"; return 0; fi
    fi
    return 1
}

ins_suite_boot() { # install.sh 入口统一调用：/work 强制 → HOST_WORK 探测 export → 宿主属主记录
    ins_in_suite_kit || return 0
    # ── /work 强制（契约 §2 锚点：打「未检测到 /work 挂载」+命令示例，非 0 退出）──
    if ! mountpoint -q /work 2>/dev/null && ! grep -q ' /work ' /proc/self/mountinfo 2>/dev/null; then
        echo "未检测到 /work 挂载"
        echo "请以标准命令启动套件镜像（<部署根> 为宿主上已存在的绝对路径）："
        ins_suite_run_hint
        exit 1
    fi
    # ── HOST_WORK 三级探测（env > ancestor > mountinfo），产物属主归属/报告/compose bind 源消费 ──
    # v28 P0-2：探测结果四档打标，消解 bind 源容器视图告警（原 ins_derive_common 恒告警）——
    #   · 显式 env（HOST_WORK/MAGPIE_HOST_WORK）→ INS_HOST_WORK_EXPLICIT=1（最可信档）
    #   · 探测值=宿主绝对路径≠/work → INS_HOST_WORK_AUTODETECT=1：真机套件形态
    #     （部署根挂容器 /work 时，mountinfo root 字段/ancestor 源=宿主侧路径），
    #     /work→宿主 映射口径同显式档；
    #   · 探测值=/work（同路径挂载）→ INS_HOST_WORK_DIND=1：dind 矩阵/1:1 形态，
    #     「宿主」=dind 根（或与容器同视图），bind 源维持 /work 视图即正确，报告如实标注；
    #   · 全部失败 → 保留显式提示（真机须 -e HOST_WORK=<部署根>）。
    #   注：docker.sock 绑定源（/var/run/docker.sock）在 dind 与真机两形态下取值相同，
    #   不能作判别器；判别依据是 /work 挂载项的探测值（套件锚点强制 /work，两形态必异）。
    local _hw _explicit=0
    for _hw in "${HOST_WORK:-}" "${MAGPIE_HOST_WORK:-}"; do
        [ -n "$_hw" ] && { _explicit=1; break; }
    done
    _hw=""
    if [ "$_explicit" = 1 ]; then
        export HOST_WORK INS_HOST_WORK_EXPLICIT=1 INS_HOST_WORK_AUTODETECT=0 INS_HOST_WORK_DIND=0
        ins_log "宿主 WORK=$HOST_WORK（来源：显式 env）"
    elif _hw="$(ins_detect_host_work)" && [ "$_hw" != "/work" ]; then
        export HOST_WORK="$_hw" INS_HOST_WORK_EXPLICIT=0 INS_HOST_WORK_AUTODETECT=1 INS_HOST_WORK_DIND=0
        ins_log "宿主 WORK=$_hw（来源：mountinfo 自动探测）"
    elif [ "$_hw" = "/work" ]; then
        export HOST_WORK=/work INS_HOST_WORK_EXPLICIT=0 INS_HOST_WORK_AUTODETECT=0 INS_HOST_WORK_DIND=1
        ins_log "宿主 WORK=/work（来源：mountinfo 同路径挂载——dind/1:1 形态，宿主视图=dind 根；bind 源维持 /work 视图）"
    else
        export INS_HOST_WORK_EXPLICIT=0 INS_HOST_WORK_AUTODETECT=0 INS_HOST_WORK_DIND=0
        ins_warn "无法定位宿主 WORK（ancestor 反查/mountinfo 均失败）；如需宿主路径归属请显式 -e HOST_WORK=<绝对路径>"
    fi
    # ── 宿主 UID/GID 记录：bind 挂载下 stat /work 即宿主属主（验收 D4 实证口径）──
    export INS_HOST_UID="$(stat -c %u /work 2>/dev/null || echo 0)"
    export INS_HOST_GID="$(stat -c %g /work 2>/dev/null || echo 0)"
    return 0
}

ins_fix_ownership() { # <dir>：部署产物归还宿主属主（v27 T-S1 b；仅 root 且属主非 root 时执行，失败不阻断）
    local d="$1"
    [ -d "$d" ] || return 0
    [ "$(id -u)" = "0" ] || return 0
    [ "${INS_HOST_UID:-0}" != "0" ] || return 0
    chown -R "${INS_HOST_UID}:${INS_HOST_GID:-${INS_HOST_UID}}" "$d" 2>/dev/null \
        || ins_warn "产物属主归还失败（$d → ${INS_HOST_UID}:${INS_HOST_GID}）；宿主侧如遇权限问题请手动 chown -R"
    return 0
}

ins_map_host_path() { # <容器内绝对路径> → 宿主视图路径（v27.1 W3 引入；v28 P0-2 档位放宽）
    # 仅当：路径在 /work/* 下 且 HOST_WORK≠/work 且档位为 显式env 或 mountinfo自动探测
    # （INS_HOST_WORK_EXPLICIT=1 / INS_HOST_WORK_AUTODETECT=1）时映射为「HOST_WORK/去 /work 前缀」；
    # 其余场景原样返回：
    #   · dind/同路径档（INS_HOST_WORK_DIND=1）→ 维持 /work 视图，dind 守护进程可见，行为不变；
    #   · 1:1 同路径挂载（如 /tmp/v271-verify）→ 路径不在 /work 下，原样即宿主路径。
    # 自动探测档语义（v28 P0-2）：kit 容器 /work 挂载项由拉起它的守护进程（真机 docker 或
    # dind 内层 docker）以自身命名空间解析 bind 源——mountinfo root 字段即该守护进程可见的
    # 绝对路径，与后续 compose 服务所用守护进程同视角，故映射安全；探测值=/work 判 dind/1:1。
    local p="$1"
    case "$p" in
        /work|/work/*)
            if [ -n "${HOST_WORK:-}" ] && [ "$HOST_WORK" != "/work" ] \
                && { [ "${INS_HOST_WORK_EXPLICIT:-0}" = "1" ] || [ "${INS_HOST_WORK_AUTODETECT:-0}" = "1" ]; }; then
                # v28-P0‴ F5b：剥前缀用 ${p#/work}（不带尾斜杠）——裸 /work 剥成空串
                # （原 ${p#/work/} 对裸 /work 不剥，HOST_WORK 拼出 DIRP//work 非法宿主路径：
                #   bash -x 实证 printf '%s/%s' DIRP /work → DIRP//work，2026-12-18 隔离区复现）
                printf '%s%s\n' "${HOST_WORK%/}" "${p#/work}"
            else
                printf '%s\n' "$p"
            fi ;;
        *) printf '%s\n' "$p" ;;
    esac
}

ins_exit_guard() { # v27.1 W4/W8：EXIT 兜底（T-S5 截断翻车点——提前退出时报告缺失/产物 root 属主）
    # 正常收尾（报告→属主→摘要全走完）时 INS_REPORT_DONE=1，本守卫直接返回不重复动作；
    # 中途 ins_die/异常退出时：恒归还产物属主，并补生成部署报告（模板同口径，时间戳命名）。
    local rc=$?
    trap - EXIT
    [ "${INS_REPORT_DONE:-0}" = "1" ] && return 0
    if [ -n "${INS_EXIT_GUARD_DIR:-}" ] && [ -d "$INS_EXIT_GUARD_DIR" ]; then
        ins_warn "安装器未走完常规收尾（提前退出 rc=$rc）——EXIT 兜底：产物属主归还 + 补生成部署报告"
        ins_fix_ownership "$INS_EXIT_GUARD_DIR"
        ins_write_report "$INS_EXIT_GUARD_DIR" "${INS_EXIT_GUARD_SDIR:-}" "${INS_EXIT_GUARD_QYAML:-}"
    fi
    return 0
}

# -----------------------------------------------------------------------------
# 端口占用检测（v27 T-S1 d 新功能：validate:port 问项渲染前探测，占用即重新提问）
# v28 P0-3：叠加宿主守护进程视角——kit 容器 bridge netns 内 ss -tln/dev/tcp 只见自身命名
# 空间，宿主 docker 已发布端口不可见（2026-12-17 真机复现：devbox-gw 现役占宿主 8000，
# 问卷默认 DEPLOY_WEB_PORT=8000 被误判空闲 → compose bind "port is already allocated"
# → 容器停在 Created、容器不全 running、L1 tcp-listen@8000 FAIL）。经挂载的 docker.sock
# 解析 docker ps 已发布端口集合（:HOST-> 形式，含 0.0.0.0/127.0.0.1/[::] 前缀）作第三
# 口径并集；结果整轮缓存（INS_DOCKER_PORTS_CACHE），docker/sock 不可用时静默跳过该口径。
# 已知残余盲区：宿主非容器进程占用且 kit 为 bridge 网络时两口径均不可见（--net=host 部署
# 套件时 ss 口径自然覆盖）；发布端口范围段（如 127.0.0.1:7000-7005->）不解析，属罕见形态。
INS_DOCKER_PORTS_CACHE=""
ins_docker_published_ports() { # → stdout：宿主 docker 已发布宿主端口（去重、每行一个）
    if [ -z "${INS_DOCKER_PORTS_CACHE:-}" ]; then
        if ins_cmd docker; then
            INS_DOCKER_PORTS_CACHE="$(docker ps --format '{{.Ports}}' 2>/dev/null \
                | grep -oE ':[0-9]+->' | sed -E 's/[^0-9]//g' | sort -u)"
        fi
        export INS_DOCKER_PORTS_CACHE
    fi
    printf '%s' "$INS_DOCKER_PORTS_CACHE"
}
ins_port_in_use() { # <port> → 0=占用 1=空闲；三口径并集：ss -tln + /dev/tcp 试探 + 宿主 docker 发布端口
    local p="$1"
    case "$p" in ''|*[!0-9]*) return 1 ;; esac
    [ "$p" -ge 1 ] && [ "$p" -le 65535 ] || return 1
    if ins_cmd ss; then
        ss -tlnH 2>/dev/null | awk '{print $4}' | grep -E "[:.]${p}\$" >/dev/null 2>&1 && return 0
    fi
    if (exec 3<>"/dev/tcp/127.0.0.1/${p}") 2>/dev/null; then
        exec 3>&- 3<&- 2>/dev/null || true
        return 0
    fi
    if printf '%s\n' "$(ins_docker_published_ports)" | grep -qx -- "$p" 2>/dev/null; then
        return 0
    fi
    return 1
}

ins_port_conflict() { # <rule> <value> <var>：仅 port 类且未 --force-port 时检测；占用 → 锚点告警 + return 1（调用方重新提问）
    [ "$INS_FORCE_PORT" = "1" ] && return 0
    case "$1" in port|port0) ;; *) return 0 ;; esac
    local p="$2"
    case "$p" in ''|*[!0-9]*) return 0 ;; esac
    [ "$p" -ge 1 ] || return 0
    if ins_port_in_use "$p"; then
        echo "端口 ${p} 已被占用"   # 契约 §2 锚点（stdout）
        ins_warn "端口 ${p} 已被占用（$3）：请更换端口；确需跳过占用检测请加 --force-port"
        return 1
    fi
    return 0
}


# -----------------------------------------------------------------------------
# 凭证生成（口径：openssl rand；无 openssl 回落内核 uuid 截断）
# -----------------------------------------------------------------------------
ins_rand_bytes() { # <n_bytes> → stdout：hex 随机串
    local n="$1"
    if ins_cmd openssl; then
        openssl rand -hex "$n" 2>/dev/null | tr -d '\n'
    else
        # 回落：uuid 拼接去连字符（仅兜底，长度近似够用）
        cat /proc/sys/kernel/random/uuid /proc/sys/kernel/random/uuid 2>/dev/null \
            | tr -d -- '-\n' | cut -c1-$((n * 2))
    fi
}
ins_gen() { # <kind: password|hex16|hex24|hex12> → stdout
    case "$1" in
        password) # devbox credentials-lib 同款：base64 清洗，仅字母数字，20 位
            if ins_cmd openssl; then
                openssl rand -base64 18 2>/dev/null | tr -d '/+=' | cut -c1-20
            else
                ins_rand_bytes 12
            fi
            ;;
        hex16) ins_rand_bytes 16 ;;
        hex24) ins_rand_bytes 24 ;;
        hex12) ins_rand_bytes 12 ;;
        *) ins_die "未知凭证口径: $1" ;;
    esac
}

# bcrypt（$2a$14，magpie HELP_HASH 口径）；无 py3-bcrypt 时 return 9 由调用方告警
ins_gen_bcrypt() { # <plain>
    [ -n "${1:-}" ] || return 9
    ins_cmd python3 || return 9
    python3 - "$1" <<'PY' || return 9
import sys
try:
    import bcrypt
    h = bcrypt.hashpw(sys.argv[1].encode("utf-8"), bcrypt.gensalt(rounds=14, prefix=b"2a"))
    sys.stdout.write(h.decode())
except Exception:
    sys.exit(9)
PY
}

# -----------------------------------------------------------------------------
# 校验规则（questions.yaml validate 字段）
# -----------------------------------------------------------------------------
ins_validate() { # <rule> <value> → 0=通过
    local rule="$1" val="$2"
    case "$rule" in
        port) echo "$val" | grep -Eq '^[0-9]+$' && [ "$val" -ge 1 ] && [ "$val" -le 65535 ] ;;
        port0) echo "$val" | grep -Eq '^[0-9]+$' && [ "$val" -ge 0 ] && [ "$val" -le 65535 ] ;;
        bool) [ "$val" = "0" ] || [ "$val" = "1" ] ;;
        nonempty) [ -n "$val" ] ;;
        path) [ -n "$val" ] ;;
        url) echo "$val" | grep -Eq '^https?://' ;;
        tag) echo "$val" | grep -Eq '^[A-Za-z0-9_][A-Za-z0-9._-]*$' ;;
        min16) [ "${#val}" -ge 16 ] ;;
        # v24 SV-1（决议 A）：multi-instance 步骤② 实例数（上限 INS_MI_COUNT_MAX 由问卷收紧）
        count) echo "$val" | grep -Eq '^[0-9]+$' && [ "$val" -ge 1 ] && [ "$val" -le "${INS_MI_COUNT_MAX:-99}" ] ;;
        # v24 SV-1：类型清单 token 形态（子集校验/声明序归一由 ins_mitypes_normalize 负责）
        mitypes) echo "$val" | grep -Eq '^[a-z][a-z0-9_]*(,[a-z][a-z0-9_]*)*$' ;;
        any) return 0 ;;
        *) ins_die "questions.yaml 未知校验规则: $rule" ;;
    esac
}

# -----------------------------------------------------------------------------
# questions.yaml 加载（python3+yaml 严格校验，输出 | 分隔行）
# 静态行格式：var|prompt|default|validate|secret|gen|required
# v24 SV-1（决议 A）：v2 multi-instance 项额外输出
#   @cred|type|field|var_suffix|prompt|validate|secret            （每实例凭证规格）
#   @multi|var|types_csv|count_prefix|count_default|count_max|
#         port_prefix|port_base|cred_prefix|prompt                （三步问卷定义）
# -----------------------------------------------------------------------------
ins_load_questions() { # <questions.yaml> → stdout（每行一个定义项）
    local yaml="$1"
    [ -f "$yaml" ] || ins_die "缺问卷定义: $yaml"
    python3 - "$yaml" <<'PY' || ins_die "questions.yaml 校验失败"
import re
import sys
import yaml

path = sys.argv[1]
try:
    doc = yaml.safe_load(open(path, encoding="utf-8"))
except Exception as e:
    sys.stderr.write("[ins] questions.yaml 解析失败: %s\n" % e)
    sys.exit(3)
if not isinstance(doc, dict) or doc.get("schema") not in ("v1", "v2"):
    sys.stderr.write("[ins] questions.yaml schema 必须为 v1|v2\n")
    sys.exit(3)
qs = doc.get("questions") or []
if not isinstance(qs, list) or not qs:
    sys.stderr.write("[ins] questions.yaml 缺 questions 列表\n")
    sys.exit(3)
seen = set()


def check_field(var, val):
    s = str(val)
    if "|" in s or "\t" in s or "\n" in s:
        sys.stderr.write("[ins] 字段含非法字符(|/tab/换行): %s\n" % var)
        sys.exit(3)
    return s


for q in qs:
    var = q.get("var", "")
    if not re.match(r"^[A-Z][A-Z0-9_]*$", var):
        sys.stderr.write("[ins] 非法变量名: %r\n" % var)
        sys.exit(3)
    if var in seen:
        sys.stderr.write("[ins] 重复变量: %s\n" % var)
        sys.exit(3)
    seen.add(var)
    if q.get("type") == "multi-instance":
        # v24 SV-1（决议 A）：multi-instance 三步问卷项校验 + @cred/@multi 行发射
        if doc.get("schema") != "v2":
            sys.stderr.write("[ins] multi-instance 问项需 schema v2: %s\n" % var)
            sys.exit(3)
        types = [str(t) for t in (q.get("types") or [])]
        if not types or len(set(types)) != len(types) \
                or not all(re.match(r"^[a-z][a-z0-9_]*$", t) for t in types):
            sys.stderr.write("[ins] %s types 需非空/唯一（^[a-z][a-z0-9_]*$）\n" % var)
            sys.exit(3)
        imax = q.get("instances_max")
        if not isinstance(imax, int) or not (1 <= imax <= 16):
            sys.stderr.write("[ins] %s instances_max 需 int 1..16\n" % var)
            sys.exit(3)
        cnt = q.get("count") or {}
        port = q.get("port") or {}
        cprefix = cnt.get("var_prefix", "")
        pprefix = port.get("var_prefix", "")
        if not re.match(r"^[A-Z][A-Z0-9_]*$", cprefix) \
                or not re.match(r"^[A-Z][A-Z0-9_]*$", pprefix):
            sys.stderr.write("[ins] %s count/port var_prefix 非法\n" % var)
            sys.exit(3)
        cdef = str(cnt.get("default", ""))
        cmax = cnt.get("max")
        pbase = port.get("base")
        if not cdef or not isinstance(cmax, int) or not (1 <= cmax <= imax):
            sys.stderr.write("[ins] %s count.default/max 非法（1..instances_max）\n" % var)
            sys.exit(3)
        if not isinstance(pbase, int) or not (1 <= pbase <= 65535):
            sys.stderr.write("[ins] %s port.base 非法（1..65535）\n" % var)
            sys.exit(3)
        cred_prefix = q.get("cred_var_prefix", "")
        if not re.match(r"^[A-Z][A-Z0-9_]*$", cred_prefix):
            sys.stderr.write("[ins] %s cred_var_prefix 非法\n" % var)
            sys.exit(3)
        per_type = q.get("per_type_credentials") or {}
        if set(str(k) for k in per_type.keys()) != set(types):
            sys.stderr.write("[ins] %s per_type_credentials 键须与 types 一致\n" % var)
            sys.exit(3)
        for t in types:
            fields = per_type.get(t) or []
            if not fields:
                sys.stderr.write("[ins] %s 类型 %s 凭证字段为空\n" % (var, t))
                sys.exit(3)
            sufs = set()
            for f in fields:
                fld = f.get("field", "")
                suf = f.get("var_suffix", "")
                if not re.match(r"^[a-z][a-z0-9_]*$", fld):
                    sys.stderr.write("[ins] %s.%s field 非法: %r\n" % (var, t, fld))
                    sys.exit(3)
                if not re.match(r"^[A-Z][A-Z0-9_]*$", suf) or suf in sufs:
                    sys.stderr.write("[ins] %s.%s var_suffix 非法/重复: %r\n" % (var, t, suf))
                    sys.exit(3)
                sufs.add(suf)
                row = ["@cred", t, fld, suf,
                       check_field(var, f.get("prompt", "")),
                       f.get("validate", "nonempty"),
                       "1" if f.get("secret") else ""]
                sys.stdout.write("|".join(row) + "\n")
        multi_row = ["@multi", var, ",".join(types),
                     cprefix, cdef, str(cmax), pprefix, str(pbase), cred_prefix,
                     check_field(var, q.get("prompt", ""))]
        sys.stdout.write("|".join(multi_row) + "\n")
        continue
    default = q.get("default", "")
    row = [
        var,
        check_field(var, q.get("prompt", "")),
        "" if default is None else str(default),
        q.get("validate", "any"),
        "1" if q.get("secret") else "",
        q.get("gen", "hex16") or "hex16",
        "1" if q.get("required") else "",
    ]
    for f in row:
        check_field(var, f)
    sys.stdout.write("|".join(row) + "\n")
PY
}

ins_read_meta() { # <questions.yaml> <key: solution|project|image_repo> → stdout
    ins_cmd python3 || ins_die "需要 python3（读取 questions.yaml 元数据）"
    python3 - "$1" "$2" <<'PY'
import sys
import yaml
doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
v = doc.get(sys.argv[2], "") if isinstance(doc, dict) else ""
sys.stdout.write(str(v if v is not None else ""))
PY
}

# -----------------------------------------------------------------------------
# 问卷单项：环境变量覆盖 > 交互输入 > 自动生成 > 默认值
# -----------------------------------------------------------------------------
ins_ask() { # <var> <prompt> <default> <rule> <secret> <gen> <required>
    local var="$1" prompt="$2" def="$3" rule="$4" secret="$5" gen="$6" req="$7"
    local cur="${!var:-}" inp
    # ① 环境变量覆盖交互输入（契约口径：非空即覆盖，校验失败即终止；port 类先过占用检测，非交互不可重问）
    if [ -n "$cur" ]; then
        if ins_validate "$rule" "$cur"; then
            if ! ins_port_conflict "$rule" "$cur" "$var"; then
                ins_die "$var=$cur 端口已被占用：请更换端口后重试，或加 --force-port 跳过占用检测"
            fi
            ins_log "  $var ← 环境变量覆盖"
            return 0
        fi
        ins_die "$var 环境变量值未通过校验（$rule），拒绝继续"
    fi
    # ② auto 默认 → 自动生成
    if [ "$def" = "auto" ]; then
        local g
        g="$(ins_gen "$gen")" || ins_die "凭证生成失败（$gen）"
        if ins_is_interactive; then
            printf '%s [回车=自动生成]: ' "$prompt" >&2
            IFS= read -r inp || inp=""
            if [ -n "$inp" ]; then
                ins_validate "$rule" "$inp" || ins_die "$prompt：输入未通过校验（$rule）"
                export "$var=$inp"
                return 0
            fi
        else
            ins_log "  $var ← 自动生成（不回显，见摘要）"
        fi
        export "$var=$g"
        return 0
    fi
    # ③ 必填无默认：交互循环询问；非交互缺环境变量 → 终止
    if [ -z "$def" ] && [ "$req" = "1" ]; then
        if ins_is_interactive; then
            while :; do
                if [ "$secret" = "1" ]; then
                    printf '%s（必填，输入不回显）: ' "$prompt" >&2
                    IFS= read -rs inp || inp=""
                    printf '\n' >&2
                else
                    printf '%s（必填）: ' "$prompt" >&2
                    IFS= read -r inp || inp=""
                fi
                [ -n "$inp" ] || continue
                if ! ins_validate "$rule" "$inp"; then
                    printf '  校验未通过（%s），请重试\n' "$rule" >&2
                    continue
                fi
                if ! ins_port_conflict "$rule" "$inp" "$var"; then
                    printf '  请更换端口后重试（退出后可加 --force-port 跳过占用检测）\n' >&2
                    continue   # 契约锚点：占用即重新提问（原 prompt 重新渲染）
                fi
                export "$var=$inp"
                return 0
            done
        fi
        ins_die "$var 为必填项：非交互模式请用环境变量 $var 提供"
    fi
    # ④ 带默认：交互询问回车取默认；非交互直接取默认
    if ins_is_interactive; then
        while :; do
            printf '%s [%s]: ' "$prompt" "${def:-空}" >&2
            IFS= read -r inp || inp=""
            inp="${inp:-$def}"
            if ! ins_validate "$rule" "$inp"; then
                printf '  校验未通过（%s），请重试\n' "$rule" >&2
                continue
            fi
            if ! ins_port_conflict "$rule" "$inp" "$var"; then
                printf '  请更换端口后重试（退出后可加 --force-port 跳过占用检测）\n' >&2
                continue   # 契约锚点：占用即重新提问（原 prompt 重新渲染）
            fi
            export "$var=$inp"
            return 0
        done
    fi
    # 非交互默认值也过占用检测：port 类占用且未 --force-port 即终止（锚点 stderr 同步告警）
    if ! ins_port_conflict "$rule" "$def" "$var"; then
        ins_die "$var 默认端口 $def 已被占用：请用环境变量 $var 指定空闲端口，或加 --force-port 跳过占用检测"
    fi
    ins_log "  $var ← 默认值 ${def:-（空）}"
    export "$var=$def"
}

# 方案条件问项钩子（GW-4，决议 D8）：默认不跳过；方案 deploy/derive.sh 可覆盖定义。
# ins_ask_skip <var> → 0=跳过该问项（如 devbox-gw TS=0 时跳过 TS_AUTHKEY/节点名/serve）。
# 注意：DEPLOY_* 环境变量已提供时仍按契约采纳（跳过仅作用于「未给值」场景）。
ins_ask_skip() { return 1; }

# 方案渲染前校验钩子（v28-P0″）：默认无操作；方案 deploy/derive.sh 可覆盖定义。
# ins_pre_render_check <无参签名> → 渲染 .env/compose 前的方案级强校验（不通过 ins_die 终止）。
# 例：devbox-gw DEPLOY_MODE=sidecar 时校验上游容器在役（docker ps 精确名匹配）。
# dry-run（INS_ACTION=dryrun）为文件级渲染自检，跳过 docker 校验。
ins_pre_render_check() { return 0; }

# -----------------------------------------------------------------------------
# 在役互斥检测（v24 SV-1，决议 C：SSH/DSH 网关二选一）
# -----------------------------------------------------------------------------
INS_DEVBOX_RUNNING=""   # 在役 devbox 家族主容器（检测结果缓存；空=无在役/未检测）
INS_MULTI_ROWS=""       # multi-instance 动态变量行（var|prompt|def|rule|secret|gen|req）
INS_MI_COUNT_MAX=99     # 实例数校验上限（ins_ask_multi_instance 按问卷 spec 收紧）

ins_devbox_family_running() { # → stdout：在役主容器名（每行一个），空=无
    ins_cmd docker || return 0
    docker ps --format '{{.Names}}' 2>/dev/null \
        | grep -Ex '(devbox-ssh|devbox-dsh)' | sort -u || true
}

ins_precheck_devbox_family() { # <solution_id>：网关方案安装前在役互斥检测
    local sid="$1" found n      # （信息面 + ins_default_override 数据源；不阻断安装）
    if ! ins_cmd docker; then
        ins_log "docker 不可用，跳过在役互斥检测（$sid）"
        INS_DEVBOX_RUNNING=""
        return 0
    fi
    found="$(ins_devbox_family_running)"
    INS_DEVBOX_RUNNING="$found"
    n="$(printf '%s\n' "$found" | grep -c . || true)"
    if [ "$n" -eq 0 ]; then
        ins_log "在役检测：无 devbox-ssh/devbox-dsh 在役容器"
    else
        ins_log "在役检测（决议 C，网关二选一）：$(printf '%s' "$found" | tr '\n' ' ')"
        if [ "$n" -ge 2 ]; then
            ins_warn "devbox-ssh 与 devbox-dsh 同时在役（互斥冲突）：devbox-gw 上游需二选一"
        fi
    fi
    return 0
}

# 动态默认值钩子（v24 SV-1）：返回 0 时 stdout=问卷默认值覆盖（env 未给值时生效）。
# devbox-gw DEPLOY_UPSTREAM_CONTAINER 默认值取在役检测态（决议 C）；双在役时交互
# 确认二选一，非交互要求显式 DEPLOY_UPSTREAM_CONTAINER 后重跑。
ins_default_override() { # <var> → stdout 覆盖值；return 1=无覆盖（用问卷 default）
    local var="$1" found pick first second
    case "$var" in
        DEPLOY_DIR)
            # v27 T-S1：套件容器内缺省部署目录（install.sh 注入 INS_DEPLOY_DIR_DEFAULT=/work/<方案ID>，
            # -v 宿主落盘；问卷默认值一致，回车即纳。env DEPLOY_DIR 显式给值时本钩子不会触发）
            if [ -n "${INS_DEPLOY_DIR_DEFAULT:-}" ]; then
                printf '%s\n' "$INS_DEPLOY_DIR_DEFAULT"
                return 0
            fi
            return 1 ;;
        DEPLOY_UPSTREAM_CONTAINER)
            found="${INS_DEVBOX_RUNNING:-}"
            [ -n "$found" ] || return 1
            if [ "$(printf '%s\n' "$found" | grep -c .)" -eq 1 ]; then
                printf '%s\n' "$found"
                return 0
            fi
            first="$(printf '%s\n' "$found" | sed -n 1p)"
            second="$(printf '%s\n' "$found" | sed -n 2p)"
            if ins_is_interactive; then
                while :; do
                    printf 'devbox-ssh 与 devbox-dsh 同时在役，网关上游二选一 [%s/%s]: ' \
                        "$first" "$second" >&2
                    IFS= read -r pick || pick=""
                    if [ -n "$pick" ] && printf '%s\n' "$found" | grep -qx "$pick"; then
                        printf '%s\n' "$pick"
                        return 0
                    fi
                    printf '  无效选择（可选 %s/%s）\n' "$first" "$second" >&2
                done
            fi
            ins_die "devbox-ssh/devbox-dsh 双在役且非交互：请显式指定 DEPLOY_UPSTREAM_CONTAINER（$first 或 $second）后重跑"
            ;;
    esac
    return 1
}

# -----------------------------------------------------------------------------
# multi-instance 三步问卷（v24 SV-1，决议 A）：类型多选 → 每类型实例数 →
# 每实例端口（9101 起跨选中类型连续递增，同类型多实例继续递增）+ 每实例凭证
# （必填无默认）。动态变量契约（env 覆盖同样经 ins_ask 契约生效）：
#   <types_var>                        类型清单（逗号分隔，声明序归一）
#   <count_prefix><TYPE>               每类型实例数（1..count_max）
#   <port_prefix><TYPE>_<N>            每实例端口（env 可覆盖）
#   <cred_prefix><TYPE>_<SUFFIX>_<N>   每实例凭证（per_type_credentials 声明字段）
# -----------------------------------------------------------------------------
ins_mitypes_normalize() { # <input> <declared_csv> → stdout 归一清单（声明序）；非法 return 1
    local input="$1" declared="$2" t d out="" found
    input="$(printf '%s' "$input" | tr -d ' \t' | tr '[:upper:]' '[:lower:]')"
    [ -n "$input" ] || return 1
    local -a toks=() decl=()
    IFS=',' read -ra toks <<<"$input"
    IFS=',' read -ra decl <<<"$declared"
    for t in "${toks[@]}"; do
        found=0
        for d in "${decl[@]}"; do
            [ "$t" = "$d" ] && { found=1; break; }
        done
        [ "$found" = "1" ] || return 1
    done
    for d in "${decl[@]}"; do
        found=0
        for t in "${toks[@]}"; do
            [ "$t" = "$d" ] && { found=1; break; }
        done
        [ "$found" = "1" ] && out="${out:+$out,}$d"
    done
    [ -n "$out" ] || return 1
    printf '%s\n' "$out"
}

ins_ask_multi_instance() { # <@multi行> <@cred行...>：三步问卷动态实例循环
    local row="$1"; shift
    local _ var types_csv count_prefix count_def count_max port_prefix port_base \
        cred_prefix mi_prompt
    IFS='|' read -r _ var types_csv count_prefix count_def count_max \
        port_prefix port_base cred_prefix mi_prompt <<<"$row"
    local -a cred_rows=("$@") decl=() sel_arr=()
    local t tu n cnt cvar pvar cr ctype csuffix cprompt cvalidate csecret \
        crv counter=0 port_def inp sel="" cur="${!var:-}"
    IFS=',' read -ra decl <<<"$types_csv"
    # —— 步骤①：类型多选（env 覆盖 > 交互 > 默认全选；输出按声明序归一）——
    if [ -n "$cur" ]; then
        sel="$(ins_mitypes_normalize "$cur" "$types_csv")" \
            || ins_die "$var 环境变量值非法（需为逗号分隔的声明类型子集）: $cur"
        ins_log "  $var ← 环境变量覆盖：$sel"
    elif ins_is_interactive; then
        while :; do
            printf '%s [%s]: ' "${mi_prompt:-启用服务类型（逗号分隔多选）}" "$types_csv" >&2
            IFS= read -r inp || inp=""
            inp="${inp:-$types_csv}"
            sel="$(ins_mitypes_normalize "$inp" "$types_csv")" \
                || { printf '  类型非法（可选：%s），请重试\n' "$types_csv" >&2; continue; }
            break
        done
        ins_log "  $var ← 交互输入：$sel"
    else
        sel="$types_csv"
        ins_log "  $var ← 默认值 $sel"
    fi
    export "$var=$sel"
    INS_MULTI_ROWS+="$var|启用服务类型清单||mitypes|||"$'\n'
    INS_MI_COUNT_MAX="$count_max"
    # —— 步骤②：每类型实例数（env 覆盖经 ins_ask 契约生效）——
    IFS=',' read -ra sel_arr <<<"$sel"
    for t in "${sel_arr[@]}"; do
        tu="$(printf '%s' "$t" | tr '[:lower:]' '[:upper:]')"
        cvar="${count_prefix}${tu}"
        ins_ask "$cvar" "第二步·${t} 实例数（1-${count_max}）" "$count_def" count "" hex16 ""
        cnt="${!cvar}"
        # —— 步骤③：每实例端口（跨选中类型连续递增）+ 凭证（必填无默认）——
        for n in $(seq 1 "$cnt"); do
            counter=$((counter + 1))
            port_def=$((port_base + counter - 1))
            pvar="${port_prefix}${tu}_${n}"
            ins_ask "$pvar" "第三步·${t} 实例${n} 端口（跨类型连续递增）" "$port_def" port "" hex16 ""
            INS_MULTI_ROWS+="$pvar|${t} 实例${n} 端口|${port_def}|port|||"$'\n'
            for cr in "${cred_rows[@]}"; do
                IFS='|' read -r _ ctype cfield csuffix cprompt cvalidate csecret <<<"$cr"
                [ "$ctype" = "$t" ] || continue
                crv="${cred_prefix}${tu}_${csuffix}_${n}"
                ins_ask "$crv" "第三步·${t} 实例${n} ${cprompt:-${csuffix}}（必填无默认）" \
                    "" "$cvalidate" "$csecret" hex16 1
                INS_MULTI_ROWS+="$crv|${t} 实例${n} ${cprompt:-${csuffix}}||${cvalidate}|${csecret}||1"$'\n'
            done
        done
    done
}

ins_ask_all() { # <questions.yaml>：全部问项入环境（静态问项 + multi-instance 三步动态展开）
    local line var prompt def rule secret gen req odef
    local -a rows=() cred_rows=()
    mapfile -t rows < <(ins_load_questions "$1")
    # 预收集 @cred 行（multi-instance 凭证规格；与 @multi 行顺序无关，两遍扫描）
    for line in "${rows[@]}"; do
        [ -n "$line" ] || continue
        case "$line" in '@cred|'*) cred_rows+=("$line") ;; esac
    done
    ins_log "—— 问卷开始（回车取 [默认值]；DEPLOY_* 环境变量可覆盖交互输入）——"
    for line in "${rows[@]}"; do
        [ -n "$line" ] || continue
        case "$line" in
            '@cred|'*) continue ;;
            '@multi|'*)
                ins_ask_multi_instance "$line" "${cred_rows[@]}"
                continue
                ;;
        esac
        IFS='|' read -r var prompt def rule secret gen req <<<"$line"
        # 动态默认值令牌（v28）：default 精确为 $PWD → 运行时当前目录
        # （问卷默认挂载目录=运行目录；kit 形态即宿主挂载根，宿主探测随 ins_map_host_path 联动）
        [ "$def" = '$PWD' ] && def="$(pwd)"
        # 动态默认值（v24 SV-1）：env 未给值时允许检测态覆盖问卷 default
        # （如 devbox-gw DEPLOY_UPSTREAM_CONTAINER 取在役检测态，决议 C）
        if [ -z "${!var:-}" ] && odef="$(ins_default_override "$var")"; then
            ins_log "  $var 默认值取在役检测态：$odef"
            def="$odef"
        fi
        # 条件问项：钩子命中且无环境变量覆盖 → 跳过作答。v28-P0″ 修正：本迭代若已解析出
        # 检测态动态默认值（ins_default_override 命中，如决议 C 双在役二选一），跳过时必须
        # 采纳该值而非写空串——否则所选上游被丢弃，derive 回退固定网络名、网关不接入
        # 上游网络（真机首装复现：healthz 不通）。无检测态覆盖时维持原语义（.env 写空串）。
        if declare -F ins_ask_skip >/dev/null 2>&1 && ins_ask_skip "$var" && [ -z "${!var:-}" ]; then
            if [ -n "${odef:-}" ]; then
                ins_log "  $var ← 条件跳过（ins_ask_skip 命中）→ 取检测态默认：$odef"
                export "$var=$odef"
            else
                ins_log "  $var ← 条件跳过（ins_ask_skip 命中）"
                export "$var="
            fi
            continue
        fi
        ins_ask "$var" "$prompt" "$def" "$rule" "$secret" "$gen" "$req"
    done
    ins_log "—— 问卷完成 ——"
}

# -----------------------------------------------------------------------------
# 镜像拉取源加速（v28 问卷改造）：DEPLOY_IMAGE_MIRROR 仅替换 ghcr.io 拉取前缀，
# 镜像路径与 tag 不变。内置源以 2026-12-17 docker manifest inspect 实测为准
# （ghcr.io/zeek-zhao/devbox-ssh:latest 口径，13 候选仅 2 通过）；
# 加速源仅在 ghcr.io 直连不畅时需要，可用性与部署机本地网络有关。
# -----------------------------------------------------------------------------
ins_image_mirror_normalize() { # <raw> → stdout：内置菜单号→域名；去协议头/尾斜杠；非法值终止（空值=官方直连放行）
    local v="$1"
    [ -z "$v" ] && return 0   # 回车=ghcr.io 官方直连
    case "$v" in
        1) printf '%s\n' "ghcr.1ms.run"; return 0 ;;
        2) printf '%s\n' "ghcr.dockerproxy.net"; return 0 ;;
    esac
    v="${v#http://}"; v="${v#https://}"; v="${v%/}"
    case "$v" in
        *.*) printf '%s\n' "$v"; return 0 ;;
        *) ins_die "DEPLOY_IMAGE_MIRROR=$v 不是合法加速源（内置：1=ghcr.1ms.run 2=ghcr.dockerproxy.net；或直接输入 ghcr 代理域名）" ;;
    esac
}
ins_image_mirror_apply() { # <image-ref> → stdout：MIRROR 非空且 ref 以 ghcr.io/ 开头时替换前缀（否则原样）
    local ref="$1"
    if [ -n "${DEPLOY_IMAGE_MIRROR:-}" ]; then
        case "$ref" in
            ghcr.io/*) printf '%s\n' "${DEPLOY_IMAGE_MIRROR%/}/${ref#ghcr.io/}"; return 0 ;;
        esac
    fi
    printf '%s\n' "$ref"
}
ins_image_preflight() { # <image-ref>：ghcr 直连 ref 拉取前 manifest 预检（v28-P0' 防呆）。
    # 仅对 ghcr.io/ 开头的 ref 生效（加速源前缀/本地覆盖/CI 覆盖直接放行）；
    # 网络类失败（dial/timeout/denied）只告警不阻断（离线安装不受影响）；
    # 确认 manifest unknown → ins_die 给出该仓可用 tag 与自愈口径，替代裸 compose 失败。
    local ref="$1" err
    case "$ref" in ghcr.io/*) ;; *) return 0 ;; esac
    if err="$(DOCKER_CLI_EXPERIMENTAL=enabled docker manifest inspect "$ref" 2>&1)"; then
        return 0
    fi
    case "$err" in
        *denied*|*unauthorized*|*authentication*|*dial*|*timeout*|*unreachable*|*refused*)
            ins_warn "镜像预检未定论（网络/权限？）：${ref}——交由 compose 拉取验证"
            return 0 ;;
    esac
    local repo token json tags=""
    case "$ref" in
        *@*) repo="${ref%%@*}" ;;   # digest 引用：去掉 @sha256:…
        *)   repo="${ref%:*}"  ;;   # tag 引用：去掉 ：tag
    esac
    repo="${repo#ghcr.io/}"
    token="$(curl -fsSL --max-time 20 --retry 2 --retry-delay 1 "https://ghcr.io/token?scope=repository:${repo}:pull" 2>/dev/null \
        | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')" || token=""
    if [ -n "$token" ] && command -v python3 >/dev/null 2>&1; then
        json="$(curl -fsSL --max-time 20 --retry 2 --retry-delay 1 -H "Authorization: Bearer ${token}" \
            "https://ghcr.io/v2/${repo}/tags/list" 2>/dev/null)" || json=""
        [ -n "$json" ] && tags="$(printf '%s' "$json" | python3 -c '
import json, sys
try:
    t = sorted(json.load(sys.stdin).get("tags") or [], reverse=True)
except Exception:
    t = []
shown = t[:12]
print(" ".join(shown) + (" …" if len(t) > len(shown) else ""))' 2>/dev/null)" || tags=""
    fi
    ins_die "镜像不存在（manifest unknown）：${ref}
  该仓可用 tag（示例）：${tags:-<tags 查询失败，请检查网络后重试>}
  自愈：重跑安装器，把镜像 tag 问项改答上方已验证 tag（如 latest / 方案滚动别名）；等价框架变量 DEPLOY_IMAGE_TAG=<tag>"
}

# -----------------------------------------------------------------------------
# 公共派生变量（问卷后、渲染前调用；方案钩子 derive.sh 可再补充/覆盖）
# -----------------------------------------------------------------------------
ins_derive_common() { # <deploy_dir> <solution_dir>
    local dir="$1" sdir="$2"
    # 宿主绝对目录（v27.1 W3：经 ins_map_host_path 映射为宿主视图路径——真机部署根挂
    # 容器 /work 时，.env 里的 bind 源必须是宿主绝对路径；dind/无显式 HOST_WORK 时原样）
    DEPLOY_HOST_DIR="${DEPLOY_HOST_DIR:-$(ins_map_host_path "$dir")}"
    if [ "$DEPLOY_HOST_DIR" != "$dir" ]; then
        ins_log "DEPLOY_HOST_DIR 映射为宿主视图（compose bind 源）: $dir → $DEPLOY_HOST_DIR"
    elif ins_in_suite_kit && [ "${INS_HOST_WORK_EXPLICIT:-0}" != "1" ] \
        && [ "${INS_HOST_WORK_AUTODETECT:-0}" != "1" ] && [ "${INS_HOST_WORK_DIND:-0}" != "1" ]; then
        # v28 P0-2：仅探测三档全非（env/自动探测/dind 均未成立）时才告警——
        # 真机形态已由 mountinfo 自动探测消解；dind 形态 /work 视图即正确，无需提示。
        ins_warn "宿主 WORK 探测失败（非显式 env，mountinfo 无宿主路径）：/work 下 bind 源保持容器视图；真机部署请按标准命令加 -e HOST_WORK=<部署根>（见套件启动提示）"
    fi
    export DEPLOY_HOST_DIR
    # v28-P0‴ F5c：DEPLOY_SSH_PORT 段三内部变量兜底默认（env.tmpl 注释声称「提供默认
    # 2222」但写值链路无默认——empty 拼进 compose 渲染成 ":22" 非法发布段，
    # 2026-12-18 隔离区 envtest 复现）。仅 devbox-gw standalone 块消费，:- 默认对
    # 显式作答/其他方案零影响。
    export DEPLOY_SSH_PORT="${DEPLOY_SSH_PORT:-2222}"
    # v28 问卷改造：镜像拉取源归一（内置菜单号/协议头/尾斜杠）——必须在写 .env 前完成，
    # .env 持久化归一后的域名（升级/重渲染沿用）
    if [ -n "${DEPLOY_IMAGE_MIRROR:-}" ]; then
        DEPLOY_IMAGE_MIRROR="$(ins_image_mirror_normalize "$DEPLOY_IMAGE_MIRROR")"
        export DEPLOY_IMAGE_MIRROR
    fi
    # 镜像引用：image_repo:<tag>；DEPLOY_IMAGE 可整体覆盖（e2e/离线场景，不加速源替换）
    local repo tag
    if [ -z "${DEPLOY_IMAGE:-}" ]; then
        repo="$(ins_read_meta "$sdir/questions.yaml" image_repo)"
        [ -n "$repo" ] || ins_die "questions.yaml 缺 image_repo，且未提供 DEPLOY_IMAGE 覆盖"
        tag="${DEPLOY_IMAGE_TAG:-latest}"
        # 拉取策略：ghcr.io 源=always（保新；加速源前缀同口径，按原始 ghcr repo 判定）；
        # 本地/CI 覆盖=missing（devbox install.sh 口径）
        if [ -z "${PULL_POLICY:-}" ]; then
            case "$repo" in
                ghcr.io/*) export PULL_POLICY="always" ;;
                *) export PULL_POLICY="missing" ;;
            esac
        fi
        export DEPLOY_IMAGE="$(ins_image_mirror_apply "${repo}:${tag}")"
    else
        # 拉取策略：ghcr.io 镜像=always；本地/CI 覆盖=missing（devbox install.sh 口径）
        if [ -z "${PULL_POLICY:-}" ]; then
            case "$DEPLOY_IMAGE" in
                ghcr.io/*) export PULL_POLICY="always" ;;
                *) export PULL_POLICY="missing" ;;
            esac
        fi
    fi
    # magpie-gw 网关镜像（问卷答案为完整 ref）同样吃加速源前缀（二次 derive 幂等）
    if [ "$INS_SOLUTION_ID" = "magpie-gw" ] && [ -n "${DEPLOY_GW_IMAGE:-}" ]; then
        export DEPLOY_GW_IMAGE="$(ins_image_mirror_apply "$DEPLOY_GW_IMAGE")"
    fi
    # 配置文件 / 生成物目录（v27.1 W5/W3：DEPLOY_CONFIG_FILE=gen 输出+安装器容器视图
    # 路径（各方案 gen-config.py 写入点，必可写）；DEPLOY_CONFIG_HOST_FILE=compose bind
    # 源的宿主视图（devbox-ssh/mcp-gw compose 模板消费）。无显式 HOST_WORK 时两者同值。）
    export DEPLOY_CONFIG_FILE="${DEPLOY_CONFIG_FILE:-$dir/config.yaml}"
    export DEPLOY_CONFIG_HOST_FILE="${DEPLOY_CONFIG_HOST_FILE:-$(ins_map_host_path "$DEPLOY_CONFIG_FILE")}"
    # v27.1 D8：/selftest 状态页静态源（devbox-dsh 门 file_server root）。框架级派生：
    # 部署目录 selftest/ 的宿主视图绝对路径（compose 只读 bind 源）；derive 时预建目录，
    # 避免首装 compose up 时 daemon 以 root 兜底创建（产物属主走 jenkins）。
    export DEPLOY_SELFTEST_DIR="${DEPLOY_SELFTEST_DIR:-$(ins_map_host_path "$dir/selftest")}"
    mkdir -p "$dir/selftest"
    export DEPLOY_GEN_DIR="${DEPLOY_GEN_DIR:-$dir/generated}"
    mkdir -p "$DEPLOY_GEN_DIR" 2>/dev/null || true
    # 内部模板变量默认值（方案 derive.sh 可覆盖；部分方案不使用则无害）
    # v28-P0″：devbox-gw 不注入幻影上游默认——DEPLOY_UPSTREAM_CONTAINER 仅 sidecar
    # 模式消费（standalone 无上游语义）；sidecar 由渲染前校验钩子强制在役精确名。
    if [ "$INS_SOLUTION_ID" != "devbox-gw" ]; then
        export DEPLOY_UPSTREAM_CONTAINER="${DEPLOY_UPSTREAM_CONTAINER:-devbox-ssh}"
    fi
    export DEPLOY_GLUE_MOUNT="${DEPLOY_GLUE_MOUNT:-./magpie}"       # kit 形态挂接点待镜像批次
    export DEPLOY_CADDYFILE="${DEPLOY_CADDYFILE:-./caddy/Caddyfile}" # 同上
    export DEPLOY_HELP_MOUNT="${DEPLOY_HELP_MOUNT:-$DEPLOY_GEN_DIR/quality-help}"
    export DEPLOY_HELP_REPORT_MOUNT="${DEPLOY_HELP_REPORT_MOUNT:-$DEPLOY_GEN_DIR/quality-report.html}"
    # magpie 网关三把 key 的默认组合：未显式提供时用部署用 gateway key 兜底（正式三把分离待镜像批次）
    export DEPLOY_CADDY_GATEWAY_KEYS="${DEPLOY_CADDY_GATEWAY_KEYS:-${DEPLOY_MAGPIE_GATEWAY_KEY:-}}"
    # compose 插值排除名单：值含 $ 的变量（bcrypt 教训：$2a$14$ 写 env-file、由 compose 插值，防截断）
    # GW-4 增补 DEPLOY_TS_AUTHKEY：secret 不落 compose 渲染产物（模板保留 ${VAR} 原样，
    # 由 compose 从 --env-file .env 插值；.env 0600 保护面）。
    INS_COMPOSE_VARS="${INS_COMPOSE_VARS:-DEPLOY_HELP_HASH_BCRYPT DEPLOY_TS_AUTHKEY}"
    export INS_COMPOSE_VARS
    # HELP_HASH bcrypt：有 py3-bcrypt 则生成，否则留空（compose 侧由 env-file 插值，防止 $ 截断）
    if [ -z "${DEPLOY_HELP_HASH_BCRYPT:-}" ] && [ -n "${DEPLOY_HELP_PASSWORD:-}" ]; then
        local bh
        bh="$(ins_gen_bcrypt "$DEPLOY_HELP_PASSWORD")"
        rc=$?
        if [ "$rc" -eq 0 ] && [ -n "$bh" ]; then
            export DEPLOY_HELP_HASH_BCRYPT="$bh"
        else
            ins_warn "py3-bcrypt 不可用，HELP_HASH 留空（kit 镜像需预装 py3-bcrypt，待镜像批次接线）"
            export DEPLOY_HELP_HASH_BCRYPT=""
        fi
    fi
    # 网关 derive 三件（GW-4：gw-render 消费面 LAN_IP/TS_IP/TS_NAME 的宿主侧派生）。
    # LAN_IP：出口路由源地址 → hostname -I 首址 → 127.0.0.1 兜底；DEPLOY_LAN_IP env 优先。
    # TS_IP / TS_NAME：宿主 tailscale 现值尽力派生（无 tailscale / 未入网 → 留空）。
    # TS=1 而容器侧才入网（devbox-gw/magpie-gw 形态）时宿主通常无值：derive.sh 钩子告警，
    #   可 export DEPLOY_TS_IP=<100.x.y.z> 后重跑补值（gw-render 契约：TS=1 必填 TS_IP）。
    if [ -z "${DEPLOY_LAN_IP:-}" ]; then
        local lan=""
        if ins_cmd ip; then
            lan="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')"
        fi
        [ -n "$lan" ] || lan="$(hostname -I 2>/dev/null | awk '{print $1}')"
        [ -n "$lan" ] || lan="127.0.0.1"
        export DEPLOY_LAN_IP="$lan"
    fi
    if [ -z "${DEPLOY_TS_IP:-}" ] && ins_cmd tailscale; then
        DEPLOY_TS_IP="$(tailscale ip -4 2>/dev/null | head -n1)"
        export DEPLOY_TS_IP
    fi
    export DEPLOY_TS_IP="${DEPLOY_TS_IP:-}"
    if [ -z "${DEPLOY_TS_NAME:-}" ] && ins_cmd tailscale; then
        DEPLOY_TS_NAME="$(tailscale status --json 2>/dev/null \
            | python3 -c 'import json,sys
try: print((json.load(sys.stdin).get("MagicDNSSuffix") or "").strip())
except Exception: print("")' 2>/dev/null || true)"
        export DEPLOY_TS_NAME
    fi
    export DEPLOY_TS_NAME="${DEPLOY_TS_NAME:-}"
    # 方案专属派生钩子（可选：<solution>/deploy/derive.sh）
    if [ -f "$sdir/derive.sh" ]; then
        # shellcheck disable=SC1090
        source "$sdir/derive.sh"
        if declare -F ins_derive_solution >/dev/null 2>&1; then
            ins_derive_solution
        fi
    fi
    # 渲染前方案级强校验（v28-P0″：sidecar 上游在役校验挂点；默认钩子为 no-op）
    ins_pre_render_check
}

# -----------------------------------------------------------------------------
# .env 渲染：env.tmpl（变量清单唯一来源）→ <deploy_dir>/.env（0600）
# 未在环境中的 ${VAR} 预导出为空串（模板内部变量缺省），随后严格替换。
# -----------------------------------------------------------------------------
ins_envsubst_strict() { # <tmpl> [escape:0|1] [exclude:"V1 V2"] → stdout
    local tmpl="$1" esc="${2:-0}" excl="${3:-}" miss
    ins_cmd python3 || ins_die "需要 python3（严格 envsubst）"
    miss="$(EXCLUDE="$excl" python3 - "$tmpl" <<'PY'
import os
import re
import sys
txt = open(sys.argv[1], encoding="utf-8").read()
excl = set((os.environ.get("EXCLUDE") or "").split())
miss = sorted({m for m in re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}", txt)
               if m not in os.environ and m not in excl})
if miss:
    sys.stderr.write("\n".join(miss) + "\n")
    sys.exit(4)
PY
)" || ins_die "模板存在未定义变量：$miss"
    ESC="$esc" EXCLUDE="$excl" python3 - "$tmpl" <<'PY'
import os
import re
import sys
txt = open(sys.argv[1], encoding="utf-8").read()
excl = set((os.environ.get("EXCLUDE") or "").split())
esc = os.environ.get("ESC") == "1"

def rep(m):
    name = m.group(1)
    if name in excl:
        return m.group(0)  # 排除名单：留给 compose 从 --env-file 插值
    val = os.environ.get(name, "")
    return val.replace("$", "$$") if esc else val  # 组合值 $ 转义，防 compose 插值截断

sys.stdout.write(re.sub(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}", rep, txt))
PY
}

ins_write_env() { # <deploy_dir> <env_tmpl>
    local dir="$1" tmpl="$2"
    local out="$dir/.env"
    # 预导出 env.tmpl 中尚未定义的变量为空（模板内部变量缺省）
    local names
    names="$(python3 - "$tmpl" <<'PY'
import re
import sys
txt = open(sys.argv[1], encoding="utf-8").read()
for n in sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}", txt))):
    print(n)
PY
)"
    local n
    for n in $names; do
        [ -n "${!n:-}" ] || export "$n="
    done
    ins_envsubst_strict "$tmpl" 0 > "$out"
    chmod 600 "$out"
    ins_log ".env 已生成：$out（0600，不入库不入镜像）"
}

# 从既有 .env 回灌环境（升级/回滚路径）；仅放行框架命名空间键
ins_load_env() { # <env_file>
    local f="$1" k v
    [ -f "$f" ] || return 0
    while IFS='=' read -r k v || [ -n "${k:-}" ]; do
        case "$k" in ''|\#*) continue ;; esac
        case "$k" in DEPLOY_*|PULL_POLICY) export "$k=$v" ;; esac
    done < "$f"
}

ins_expand_tilde() { # <path> → stdout：前缀波浪号展开（~/x 与 ~；其余原样）
    case "$1" in
        "~") printf '%s\n' "$HOME" ;;
        "~"/*) printf '%s\n' "$HOME${1#'~'}" ;;
        *) printf '%s\n' "$1" ;;
    esac
}

ins_render_mode_blocks() { # <body_file> <mode> → stdout：MODE_* 分支二选一（步骤②）
    # 契约（solutions/devbox-gw/deploy/templates/compose.yml.tmpl 头注）：
    #   保留 <mode> 对应 MODE_* 块（块内每行剥行首 "# "，保留缩进）；剔除另一块整块；
    #   删除全部 "# >>> MODE_X" / "# <<< MODE_X" 标记行；无标记模板原样通过。
    #   标记行允许前导缩进（GW-4 实测修正：services 内分支块标记带缩进）。
    # 退出码：5=模板标记损坏 / mode 缺失或无对应块。
    local body="$1" mode="$2"
    ins_cmd python3 || ins_die "需要 python3（MODE_* 分支渲染）"
    MODE_VALUE="$mode" python3 - "$body" <<'PY'
import os
import re
import sys

mode = (os.environ.get("MODE_VALUE") or "").strip()
body = open(sys.argv[1], encoding="utf-8").read()
if not re.search(r"^[ \t]*# >>> MODE_", body, flags=re.M):
    sys.stdout.write(body)  # 无 MODE 标记：原样通过（其余方案模板不受影响）
    sys.exit(0)
tag = mode.strip().upper()
if not tag:
    sys.stderr.write("[ins] 模板含 MODE_* 分支但 DEPLOY_MODE 为空\n")
    sys.exit(5)
opened, buf, seen_tag = None, [], False
for ln in body.splitlines(keepends=True):
    stripped = ln.rstrip("\n")
    m_open = re.match(r"^[ \t]*# >>> MODE_([A-Z0-9_]+)$", stripped)
    m_close = re.match(r"^[ \t]*# <<< MODE_([A-Z0-9_]+)$", stripped)
    if opened is None:
        if m_open:
            opened, buf = m_open.group(1), []
        elif m_close:
            sys.stderr.write("[ins] MODE 标记不配对（多余 <<<）：%s\n" % stripped)
            sys.exit(5)
        else:
            sys.stdout.write(ln)
    elif m_open:
        sys.stderr.write("[ins] MODE 块不允许嵌套：%s\n" % stripped)
        sys.exit(5)
    elif m_close:
        if m_close.group(1) != opened:
            sys.stderr.write("[ins] MODE 标记不配对：>>> %s / <<< %s\n" % (opened, m_close.group(1)))
            sys.exit(5)
        if opened == tag:
            seen_tag = True
            for blk in buf:  # 就位输出（GW-4 实测修正：同名多块须在各自原位渲染，
                if blk.strip() == "":  # 顺序写出会把 services 内块挪到文件尾）
                    sys.stdout.write(blk)
                else:
                    # 剥行内首个 "# "（保留缩进；"# # " 双井号说明行剥后仍为注释）
                    sys.stdout.write(re.sub(r"^(\s*)# ", lambda m: m.group(1), blk, count=1))
        opened = None
    else:
        buf.append(ln)
if opened is not None:
    sys.stderr.write("[ins] MODE 块未闭合：%s\n" % opened)
    sys.exit(5)
if not seen_tag:
    sys.stderr.write("[ins] DEPLOY_MODE=%s 无对应 MODE_* 块\n" % tag)
    sys.exit(5)
PY
}

ins_render_compose() { # <deploy_dir> <compose_tmpl>：两步渲染（严格替换 → MODE_* 分支）
    local dir="$1" tmpl="$2"
    local out="$dir/compose.yml" body
    # 步骤①：严格 ${VAR} 替换（排除名单变量保留原样，由 compose 从 --env-file 插值）
    body="$(ins_envsubst_strict "$tmpl" 1 "${INS_COMPOSE_VARS:-}")" \
        || ins_die "compose 模板严格替换失败: $tmpl"
    local tmpf
    tmpf="$(mktemp "${dir}/.compose-step1.XXXXXX")"
    printf '%s' "$body" > "$tmpf"
    # 步骤②：MODE_* 分支二选一（无标记模板原样通过）
    if ! ins_render_mode_blocks "$tmpf" "${DEPLOY_MODE:-}" > "$out"; then
        rm -f "$tmpf"
        ins_die "compose MODE_* 分支渲染失败（DEPLOY_MODE=${DEPLOY_MODE:-空}）：$tmpl"
    fi
    rm -f "$tmpf"
    chmod 644 "$out"
    ins_log "compose.yml 已渲染：$out${DEPLOY_MODE:+（DEPLOY_MODE=$DEPLOY_MODE）}"
}

ins_render_proxies() { # <deploy_dir> <solution_dir>：proxies.yaml 落位渲染（无模板则跳过）
    # 决议 D3：网关集中路由表按方案模板渲染部署目录副本（头注附 derive 值），只读挂载
    # 给 gw-render 消费；条目体为静态 schema（值引用 ${VAR} 时严格替换，未定义即失败）。
    local dir="$1" sdir="$2"
    local src="$sdir/proxies.yaml"
    [ -f "$src" ] || { ins_log "方案无 proxies.yaml 模板，跳过落位渲染"; return 0; }
    local out="$dir/proxies.yaml"
    {
        echo "# ============================================================================="
        echo "# proxies.yaml —— 部署目录副本（installer ins_render_proxies 渲染生成，GW-4）"
        echo "# 源模板：$src"
        echo "# 渲染落位：$(date '+%Y-%m-%d %H:%M:%S')  方案：${INS_SOLUTION_ID:-?}"
        echo "# derive 值：LAN_IP=${DEPLOY_LAN_IP:-} TS_IP=${DEPLOY_TS_IP:-} TS_NAME=${DEPLOY_TS_NAME:-}"
        echo "#   WEB_PORT=${DEPLOY_WEB_PORT:-}${DEPLOY_GW_PORT:+ GW_PORT=$DEPLOY_GW_PORT} ENABLE_TAILSCALE=${DEPLOY_ENABLE_TAILSCALE:-}"
        echo "# ============================================================================="
        ins_envsubst_strict "$src" 0 ""
    } > "$out" || ins_die "proxies.yaml 渲染失败: $src"
    chmod 644 "$out"
    ins_log "proxies.yaml 已落位渲染：$out"
    return 0
}

# -----------------------------------------------------------------------------
# 方案配置生成钩子（v24 SV-1）：方案 deploy/gen-config.py 存在即以 python3 执行。
# 口径注明：services.<类型>.instances[] 为随问卷变化的动态嵌套 yaml 结构，不适合
# envsubst 模板；mcp-gw 配置由脚本按问卷答案环境变量生成（输入 DEPLOY_MCPGW_*，
# 输出 DEPLOY_CONFIG_FILE，0600），compose/.env 渲染管线不变。
# -----------------------------------------------------------------------------
ins_render_solution_config() { # <deploy_dir> <solution_dir>
    local dir="$1" sdir="$2"
    local gen="$sdir/gen-config.py"
    [ -f "$gen" ] || { ins_log "方案无 gen-config.py，跳过配置生成"; return 0; }
    ins_cmd python3 || ins_die "需要 python3（gen-config.py 配置生成）"
    DEPLOY_DIR="$dir" python3 "$gen" || ins_die "方案配置生成失败: $gen"
    local cfg="${DEPLOY_CONFIG_FILE:-$dir/config.yaml}"
    if [ -f "$cfg" ]; then
        chmod 600 "$cfg" 2>/dev/null || true
        ins_log "方案配置已生成：$cfg（0600，挂载 /run/config/<方案>.yaml:ro）"
    fi
    return 0
}

# -----------------------------------------------------------------------------
# 幂等控制：既有部署检测 / 菜单 / 查看 / 快照 / 回滚
# -----------------------------------------------------------------------------
ins_stack_running() { # <project> → 0=栈内有 running 容器
    docker compose -p "$1" ps -q 2>/dev/null | grep -q . || return 1
    local c
    for c in $(docker compose -p "$1" ps -q 2>/dev/null); do
        [ "$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null)" = "running" ] && return 0
    done
    return 1
}

ins_detect_existing() { # <deploy_dir> <project> → 0=既有部署
    [ -f "$1/compose.yml" ] || return 1
    ins_cmd docker || return 1
    ins_stack_running "$2"
}

ins_snapshot_save() { # <deploy_dir> <project>：升级/重置前留快照
    local dir="$1" proj="$2" ts sd digest cur
    ts="$(date +%Y%m%d-%H%M%S)"
    sd="$dir/installer-snapshots/$ts"
    mkdir -p "$sd"
    digest=""
    cur="$(docker compose -p "$proj" ps -q 2>/dev/null | head -n1)"
    if [ -n "$cur" ]; then
        digest="$(docker inspect -f '{{.Image}}' "$cur" 2>/dev/null || true)"
    fi
    [ -n "$digest" ] || digest="$(grep -E '^\s*image:' "$dir/compose.yml" 2>/dev/null | head -n1 | awk '{print $2}' | tr -d '"')"
    printf '%s\n' "$digest" > "$sd/digest"
    [ -f "$dir/.env" ] && { cp "$dir/.env" "$sd/env.bak"; chmod 600 "$sd/env.bak"; }
    [ -f "$dir/.env" ] && sha256sum "$dir/.env" | awk '{print $1}' > "$sd/env.hash"
    [ -f "$dir/compose.yml" ] && cp "$dir/compose.yml" "$sd/compose.yml"
    ins_log "部署快照已留存：$sd（digest=$(printf '%s' "$digest" | cut -c1-24)…）"
}

ins_snapshot_latest() { # <deploy_dir> → stdout：最新快照目录；无则 return 1
    local base="$1/installer-snapshots" latest
    [ -d "$base" ] || return 1
    latest="$(ls -1d "$base"/*/ 2>/dev/null | sort | tail -n1)" || return 1
    [ -n "$latest" ] || return 1
    printf '%s' "${latest%/}"
}

ins_rollback() { # <deploy_dir> <project>：回上一版镜像（digest 固定）重组栈
    local dir="$1" proj="$2" sd
    sd="$(ins_snapshot_latest "$dir")" || ins_die "无部署快照可回滚（$dir/installer-snapshots/ 为空）"
    local digest
    digest="$(tr -d '\n' < "$sd/digest")"
    [ -n "$digest" ] || ins_die "快照 $sd 缺 digest，无法回滚"
    ins_log "回滚目标镜像：$digest（快照 $sd）"
    export DEPLOY_IMAGE="$digest"
    export PULL_POLICY="missing" # digest 本地必在
    [ -f "$sd/env.bak" ] && cp "$sd/env.bak" "$dir/.env" && chmod 600 "$dir/.env"
    ins_load_env "$dir/.env"
    ins_up "$dir" "$proj"
}

ins_view_deployment() { # <deploy_dir> <project>
    echo "==== 既有部署概览（project=$2）===="
    echo "部署目录：$1"
    echo "compose 项目：$2"
    echo "--- 容器状态 ---"
    docker compose -p "$2" ps 2>/dev/null || ins_warn "docker compose 查询失败（docker 不可用？）"
    echo "--- .env（凭证打码）---"
    if [ -f "$1/.env" ]; then
        local k v
        while IFS='=' read -r k v || [ -n "${k:-}" ]; do
            case "$k" in ''|\#*) continue ;; esac
            case "$k" in
                *PASSWORD*|*TOKEN*|*KEY*|*AUTHKEY*|*SECRET*)
                    if [ -n "$v" ]; then v="$(printf '%s' "$v" | cut -c1-2)****$(printf '%s' "$v" | awk '{print substr($0, length($0)-1)}')"; fi
                    ;;
            esac
            printf '%s=%s\n' "$k" "$v"
        done < "$1/.env"
    else
        echo "（无 .env）"
    fi
    echo "--- 快照 ---"
    ls -1 "$1/installer-snapshots" 2>/dev/null || echo "（无快照）"
    return 0
}

ins_existing_menu() { # <deploy_dir> <project> → stdout：U|R|V|Q
    local dir="$1" proj="$2" choice
    if ins_is_interactive; then
        while :; do
            printf '检测到既有部署（%s）。请选择：[U]升级（拉新镜像，数据/配置不动） [R]重置（重新问卷，数据卷保留） [V]查看 [Q]退出: ' "$dir" >&2
            IFS= read -rsn1 choice || choice="Q"
            printf '\n' >&2
            case "$choice" in
                U|R|V|Q) printf '%s' "$choice"; return 0 ;;
                *) echo "  无效选择" >&2 ;;
            esac
        done
    fi
    ins_die "检测到既有部署且为非交互模式：请显式指定 --upgrade / --reset / --rollback / --view"
}

# -----------------------------------------------------------------------------
# 栈操作
# -----------------------------------------------------------------------------
ins_up() { # <deploy_dir> <project>：拉新镜像（尽力）+ 重组栈
    local dir="$1" proj="$2"
    ins_cmd docker || ins_die "docker 不可用：无法拉起服务栈"
    # v28-P0' 防呆：ghcr 直连 ref 拉取前 manifest 预检（404 → 可行动错误替代裸 compose 失败）
    ins_image_preflight "$DEPLOY_IMAGE"
    if [ "$INS_SOLUTION_ID" = "magpie-gw" ] && [ -n "${DEPLOY_GW_IMAGE:-}" ]; then
        ins_image_preflight "$DEPLOY_GW_IMAGE"
    fi
    ins_log "拉取/校验镜像：$DEPLOY_IMAGE（pull_policy=$PULL_POLICY）"
    docker pull "$DEPLOY_IMAGE" >/dev/null 2>&1 \
        || ins_warn "镜像预拉取失败（离线/无权限？），继续尝试由 compose 处理"
    docker compose -p "$proj" -f "$dir/compose.yml" --env-file "$dir/.env" up -d --force-recreate \
        || ins_die "docker compose up 失败（详见上方输出）"
    return 0
}

ins_wait_running() { # <project> [tries=45]：等待全部容器 running
    local proj="$1" tries="${2:-45}" i n total running c
    total="$(docker compose -p "$proj" ps -q 2>/dev/null | wc -l)"
    for i in $(seq 1 "$tries"); do
        running=0
        for c in $(docker compose -p "$proj" ps -q 2>/dev/null); do
            [ "$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null)" = "running" ] && running=$((running + 1))
        done
        [ "$total" -gt 0 ] && [ "$running" -eq "$total" ] && return 0
        sleep 2
    done
    return 1
}

ins_run_verify() { # <deploy_dir> <solution_deploy_dir>：verify 钩子（有则跑，失败仅告警）
    local ddir="$1" sdir="$2"
    local vf="$ddir/verify.sh" # 优先部署产物内薄壳；仓内布局回退方案 deploy 目录
    [ -f "$vf" ] || vf="$sdir/verify.sh"
    INS_VERIFY_RC="" # 复位（v26 T-D3：rc 供部署报告「各步执行结果/验证清单」节消费）
    if [ -f "$vf" ]; then
        ins_log "运行方案 verify 钩子：$vf"
        if bash "$vf" >/dev/null 2>&1; then
            INS_VERIFY_RC=0
            ins_log "verify 通过"
        else
            INS_VERIFY_RC=1
            ins_warn "verify 未通过（服务栈已拉起；可手动 bash $vf 复查）"
        fi
    else
        ins_log "方案无 verify.sh，跳过 verify 钩子"
    fi
    return 0
}

# -----------------------------------------------------------------------------
# 首轮自检（v24 SV-2 · 决议 B）：install 渲染完 + up 后自动跑 st_run_all --level all
#   状态页与 results.json 落位部署目录 selftest/（compose 只读挂载 → gw /selftest 路由）；
#   失败不影响部署完成态，仅显著告警并给出排查命令。
# -----------------------------------------------------------------------------
ins_render_services_yaml() { # <deploy_dir> <solution_dir>：v24 SV-3 services.yaml 派生（gen-services.py；失败不阻断）
    local ddir="$1" sdir="$2"
    local gen
    gen="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/gen-services.py"
    [ -f "$gen" ] || { ins_warn "gen-services.py 缺失，跳过 services.yaml 派生"; return 0; }
    ins_cmd python3 || { ins_warn "python3 不可用，跳过 services.yaml 派生（selftest 将退回 compose 推导）"; return 0; }
    local cfg="$sdir/config.yaml"
    [ -f "$cfg" ] || cfg=""
    # GW-6 真机批次补齐：优先消费已渲染 compose.yml（container_name/healthcheck 等
    #   MODE 渲染后才可见的字段）；部署产物缺席（首装时序在渲染前）时退回模板。
    local src_compose="$ddir/compose.yml"
    [ -f "$src_compose" ] || src_compose="$sdir/templates/compose.yml.tmpl"
    if python3 "$gen" "$src_compose" "$sdir/questions.yaml" \
        --solution "$INS_SOLUTION_ID" --env-file "$ddir/.env" ${cfg:+--config "$cfg"} \
        --project "${INS_PROJECT:-}" \
        --out "$ddir/services.yaml"; then
        ins_log "services.yaml 已派生（$ddir/services.yaml）"
    else
        ins_warn "services.yaml 派生失败（不阻断；selftest 退回既有输入层级）"
    fi
    return 0
}

ins_place_svc() { # <deploy_dir> <solution_dir>：v24 SV-3 svc 入口/公共库/自检引擎/svc.d 插件落位
    local ddir="$1" sdir="$2"
    mkdir -p "$ddir/bin/svc.d"
    local placed=0 f
    local common_dir
    common_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
    for f in "$common_dir/svc" "$common_dir/svc-lib.sh" "$common_dir/selftest-lib.sh"; do
        [ -f "$f" ] || continue
        local dst
        case "$(basename "$f")" in
            svc)        dst="$ddir/bin/svc" ;;
            svc-lib.sh) dst="$ddir/bin/lib.sh" ;;
            *)          dst="$ddir/bin/$(basename "$f")" ;;
        esac
        cp "$f" "$dst" && chmod 755 "$dst" && placed=$((placed + 1))
    done
    local plug=0
    if [ -d "$sdir/svc.d" ]; then
        for f in "$sdir"/svc.d/*.sh; do
            [ -f "$f" ] || continue
            cp "$f" "$ddir/bin/svc.d/$(basename "$f")" && chmod 755 "$ddir/bin/svc.d/$(basename "$f")" && plug=$((plug + 1))
        done
    fi
    ins_log "svc 框架落位：bin/ 文件 $placed 个，svc.d 插件 $plug 个"
    return 0
}

ins_run_selftest() { # <deploy_dir> <solution_deploy_dir>
    local ddir="$1" sdir="$2"
    command -v python3 >/dev/null 2>&1 || { ins_log "无 python3，跳过首轮自检"; return 0; }
    # selftest-lib.sh 与本库同目录（仓内布局 common/deploy/）；回退方案 deploy 目录
    local lib; lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/selftest-lib.sh"
    [ -f "$lib" ] || lib="$sdir/selftest-lib.sh"
    if [ ! -f "$lib" ]; then
        ins_log "无 selftest-lib.sh，跳过首轮自检"
        return 0
    fi
    # 状态页落位（方案带 selftest.html.tmpl 才复制；无模板则仅 results.json 原文路由可用）
    mkdir -p "$ddir/selftest"
    if [ -f "$sdir/templates/selftest.html.tmpl" ]; then
        cp "$sdir/templates/selftest.html.tmpl" "$ddir/selftest/index.html"
        chmod 644 "$ddir/selftest/index.html"
    fi
    # shellcheck disable=SC1090
    source "$lib"
    ins_log "首轮自检（st_run_all --level all）……"
    local rc=0
    st_run_all "$ddir" --level all --project "$INS_PROJECT" || rc=$?
    if [ "$rc" -eq 0 ]; then
        ins_log "首轮自检完成：结果见 $ddir/selftest/results.json（网关部署可访问 /selftest）"
    else
        ins_warn "首轮自检存在未通过项（不影响部署完成态）——排查："
        ins_warn "  1) 状态页 $ddir/selftest/index.html 或原文 $ddir/selftest/results.json"
        ins_warn "  2) 复跑：source $lib && st_run_all $ddir --level all --project $INS_PROJECT"
        ins_warn "  3) 容器侧：docker compose -p $INS_PROJECT ps / logs"
    fi
    return 0
}

# -----------------------------------------------------------------------------
# 部署报告（v26 T-D3，拍板 d）：install.sh 主流程成功收尾自动写
#   <DEPLOY_DIR>/reports/部署报告-<YYYYMMDD-HHMMSS>.md（模板渲染，方案级可覆盖）。
#   报告生成失败不阻断部署成功判定（告警即可）。归档入库由验收流程手工复制
#   （docs/部署方案集/<方案ID>/reports/，仓库不自动写）。
# -----------------------------------------------------------------------------
INS_STEP_RCROWS="" # 各步执行结果行（name|rc|note\n；ins_step_rc 登记 / ins_steps_reset 复位）
INS_VERIFY_RC=""   # 最近一次 verify 钩子 rc（0 通过 / 1 未通过 / 空=无 verify.sh 未执行）

ins_steps_reset() { # 每轮 installer_main 复位报告状态（防同进程多次 install 串味）
    INS_STEP_RCROWS=""
    INS_WARN_LOG=""
    INS_VERIFY_RC=""
    return 0
}

ins_step_rc() { # <步骤名> <rc> [说明]：登记一行各步执行结果（报告「各步执行结果」节）
    INS_STEP_RCROWS+="$1|$2|${3:-}"$'\n'
    return 0
}

ins_report_lib_dir() { # 库文件所在目录（仓内=common/deploy；kit=/kit/common/deploy）
    (cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)
}

ins_report_resolve_tmpl() { # <solution_dir> → stdout：模板路径；无则 return 1
    # 解析序：方案级覆盖（solutions/<ID>/deploy/templates/reports/，渲染逻辑与
    #   compose 模板同管线）> 库同目录公共模板 > kit 公共目录回落（entry 单方案布局）。
    local sdir="$1" cand lib_dir
    lib_dir="$(ins_report_lib_dir)"
    for cand in \
        "$sdir/templates/reports/deploy-report.md.tmpl" \
        "${lib_dir:+$lib_dir/}templates/reports/deploy-report.md.tmpl" \
        "${INS_KIT_ROOT:-/kit}/common/deploy/templates/reports/deploy-report.md.tmpl"; do
        [ -f "$cand" ] && { printf '%s\n' "$cand"; return 0; }
    done
    return 1
}

ins_report_redact() { # <var名> <值> [secret标志] → stdout：脱敏后的问卷摘要展示值
    # 拍板 d 规则：字段名含 KEY/PASSWORD/TOKEN/AUTHKEY/SECRET 即 [REDACTED]
    #   （大小写不敏感，如 PAT/PASSWORD_*/AUTHKEY 变体全命中）；问卷 secret:true 问项
    #   （含 multi-instance @cred 行）无论命名一律脱敏（凭证类兜底）。
    local name="$1" val="${2:-}"
    if printf '%s' "$name" | grep -qiE 'KEY|PASSWORD|TOKEN|AUTHKEY|SECRET' \
        || [ "${3:-0}" = "1" ]; then
        printf '%s\n' "[REDACTED]"
    elif [ -n "$val" ]; then
        printf '%s\n' "$val"
    else
        printf '%s\n' "（空）"
    fi
    return 0
}

ins_report_images_md() { # <deploy_dir> <project> → stdout：镜像 digest 节 md 表体
    # docker inspect 现役容器 .Image（sha256:…）；容器不在役/无 docker → compose config
    # 口径（compose.yml image: 行，与 ins_snapshot_save 快照同口径）。
    local dir="$1" proj="$2" out="" cid name img
    if ins_cmd docker; then
        for cid in $(docker compose -p "$proj" ps -q 2>/dev/null); do
            name="$(docker inspect -f '{{.Name}}' "$cid" 2>/dev/null || true)"; name="${name#/}"
            img="$(docker inspect -f '{{.Image}}' "$cid" 2>/dev/null || true)"
            [ -n "$img" ] || continue
            out+="| ${name:-?} | \`${img}\` | docker inspect 现役容器 .Image |"$'\n'
        done
    fi
    if [ -z "$out" ]; then
        local im
        while IFS= read -r im; do
            [ -n "$im" ] || continue
            out+="| - | \`${im}\` | compose config 口径（容器不在役） |"$'\n'
        done < <(grep -E '^[[:space:]]*image:' "$dir/compose.yml" 2>/dev/null \
            | awk '{print $2}' | tr -d '"' | sort -u)
    fi
    [ -n "$out" ] || out="| - | （不可得） | docker/compose 均不可用 |"$'\n'
    printf '%s' "$out"
}

ins_report_containers_md() { # <project> → stdout：容器状态表节（docker compose ps 输出转 md 表）
    local proj="$1"
    if ! ins_cmd docker; then
        printf '%s\n' "（docker 不可用，无容器状态）"
        return 0
    fi
    local js
    js="$(docker compose -p "$proj" ps --format json 2>/dev/null || true)"
    if [ -z "$js" ]; then
        printf '%s\n' "（无容器在役）"
        return 0
    fi
    if ins_cmd python3 && printf '%s\n' "$js" \
        | python3 -c '
import json, sys

def esc(x):
    return str(x).replace("|", "\\|")

raw = sys.stdin.read().strip()
rows = []
try:
    doc = json.loads(raw)
    if isinstance(doc, dict):
        doc = [doc]
    if isinstance(doc, list):
        rows = doc
except Exception:
    rows = []
if not rows:
    for ln in raw.splitlines():
        ln = ln.strip()
        if not ln:
            continue
        try:
            rows.append(json.loads(ln))
        except Exception:
            pass
if not rows:
    print("（无容器在役）")
else:
    print("| 容器 | 镜像 | 状态 | 详情 |")
    print("|---|---|---|---|")
    for d in rows:
        name = d.get("Name") or d.get("Service") or "?"
        image = d.get("Image") or "?"
        state = d.get("State") or d.get("Status") or "?"
        extra = " ".join(x for x in (d.get("Status"), d.get("Health"), d.get("Ports")) if x)
        print("| %s | %s | %s | %s |" % (esc(name), esc(image), esc(state), esc(extra)))
'; then
        return 0
    fi
    # 回落：compose ps 原文代码块（python3/NDJSON 不可得时）
    printf '```\n'
    docker compose -p "$proj" ps 2>/dev/null || printf '（compose ps 失败）\n'
    printf '```\n'
    return 0
}

ins_report_questions_md() { # <questions.yaml> → stdout：问卷摘要节 md 表体（凭证脱敏）
    # 行源=ins_load_questions 七列行 + INS_MULTI_ROWS 动态行（multi-instance 同格式）；
    # 未作答变量（条件跳过/未启用类型）不出行；@cred/@multi 规格行不出行。
    local qyaml="$1" line var val secret
    { ins_load_questions "$qyaml"
      [ -n "${INS_MULTI_ROWS:-}" ] && printf '%s\n' "$INS_MULTI_ROWS"
      return 0; } \
        | while IFS= read -r line; do
            [ -n "$line" ] || continue
            case "$line" in @*) continue ;; esac
            IFS='|' read -r var _ _ _ secret _ _ <<<"$line"
            [ -n "$var" ] || continue
            [ -n "${!var:-}" ] || continue
            val="$(ins_report_redact "$var" "${!var}" "${secret:-0}")"
            val="${val//|/\\|}"
            printf '| `%s` | %s |\n' "$var" "$val"
        done
    return 0
}

ins_report_steps_md() { # → stdout：各步执行结果节 md 表体（INS_STEP_RCROWS：name|rc|note）
    local row name rc note
    printf '| 步骤 | rc | 说明 |\n|---|---|---|\n'
    while IFS='|' read -r name rc note; do
        [ -n "$name" ] || continue
        [ -n "$rc" ] || rc="-"
        printf '| %s | %s | %s |\n' "$name" "$rc" "${note:-}"
    done <<<"${INS_STEP_RCROWS:-}"
    return 0
}

ins_report_verify_md() { # <deploy_dir> → stdout：验证清单结果节（verify 钩子 + 首轮自检摘要）
    local ddir="$1" out="" rj sm
    case "${INS_VERIFY_RC:-}" in
        0) out+="verify 钩子：通过（rc=0）"$'\n' ;;
        1) out+="verify 钩子：**未通过**（rc=1，遗留项——可手动 bash $ddir/verify.sh 复查）"$'\n' ;;
        *) out+="verify 钩子：本方案无 verify.sh（跳过）"$'\n' ;;
    esac
    rj="$ddir/selftest/results.json"
    if [ -f "$rj" ] && ins_cmd python3; then
        sm="$(python3 - "$rj" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
    s = d.get("summary") or {}
    print("首轮自检 summary：total=%s pass=%s fail=%s skip=%s（明细：selftest/results.json，状态页 selftest/index.html）"
          % (s.get("total"), s.get("pass"), s.get("fail"), s.get("skip")))
except Exception as e:
    print("首轮自检 results.json 解析失败：%s" % e)
PY
)"
        out+="$sm"$'\n'
    else
        out+="首轮自检：无 selftest/results.json（方案未带自检或未执行）"$'\n'
    fi
    printf '%s' "$out"
}

ins_report_warnings_md() { # → stdout：告警与遗留节（ins_warn 收集 + 非 0 步骤 rc）
    local out="" l row name rc note
    if [ -n "${INS_WARN_LOG:-}" ]; then
        while IFS= read -r l; do
            [ -n "$l" ] || continue
            out+="- ${l#\"[ins][警告] \"}"$'\n'
        done <<<"$INS_WARN_LOG"
    fi
    while IFS='|' read -r name rc note; do
        [ -n "$name" ] || continue
        [ "$rc" = "0" ] || out+="- 遗留：步骤「$name」rc=$rc（${note:-}）"$'\n'
    done <<<"${INS_STEP_RCROWS:-}"
    [ -n "$out" ] || out="（无告警与遗留）"$'\n'
    printf '%s' "$out"
}

ins_report_usage_md() { # <solution_dir> <solution_id> → stdout：使用手册「日常使用」章 md 片段
    # v28：部署报告新增「各服务使用方式」章。数据源＝docs/使用手册/<ID>-使用手册.md 的
    # 「日常使用」章（单一事实源，渲染时提取，不复制不漂移）；查找序：
    # kit 形态 ${INS_KIT_ROOT}/docs/使用手册/ > 仓内形态 <repo>/docs/使用手册/。
    # 找不到手册或章时输出指引行（不阻断报告生成）。
    local sdir="$1" id="$2" f body lib_dir root
    lib_dir="$(ins_report_lib_dir)"
    for f in \
        "${INS_KIT_ROOT:+${INS_KIT_ROOT}/}docs/使用手册/${id}-使用手册.md" \
        "${lib_dir%/common/deploy}/docs/使用手册/${id}-使用手册.md" \
        "$sdir/../../../docs/使用手册/${id}-使用手册.md"; do
        [ -n "$f" ] && [ -f "$f" ] && break
        f=""
    done
    if [ -z "$f" ]; then
        printf '（使用手册不在当前交付形态内；请查阅仓库 docs/使用手册/%s-使用手册.md 的「日常使用」章）\n' "$id"
        return 0
    fi
    body="$(awk 'BEGIN{p=0} /^## [0-9]+[ \t]*日常使用/{p=1;next} /^## /{if(p)exit} p{print}' "$f")"
    if [ -z "$(printf '%s' "$body" | tr -d '[:space:]')" ]; then
        printf '（%s 内未见「日常使用」章；请查阅 %s）\n' "$f" "$f"
        return 0
    fi
    printf '> 摘自 %s「日常使用」章（单一事实源提取）。\n\n%s\n' "$f" "$body"
    return 0
}

ins_write_report_impl() { # <deploy_dir> <solution_dir> <questions.yaml> → 模板渲染落报告；失败 return 非 0
    local dir="$1" sdir="$2" qyaml="$3" tmpl out ts names n
    tmpl="$(ins_report_resolve_tmpl "$sdir")" || { ins_warn "未找到部署报告模板（方案级与公共模板均缺）"; return 1; }
    ts="$(date +%Y%m%d-%H%M%S)" || return 1
    mkdir -p "$dir/reports" || { ins_warn "报告目录不可创建：$dir/reports"; return 1; }
    out="$dir/reports/部署报告-$ts.md"
    # 报告变量装配（渲染前整块注入；全部 export 供模板 ${VAR} 严格替换消费）
    INS_REPORT_TS="$(date '+%Y-%m-%d %H:%M:%S %z')"
    INS_REPORT_SOLUTION="${INS_SOLUTION_ID:-?}"
    INS_REPORT_SCHEME_ARG="${INS_SOLUTION_ID:-?}"
    INS_REPORT_PROJECT="${INS_PROJECT:-?}"
    INS_REPORT_DEPLOY_DIR="$dir"
    INS_REPORT_ACTION="${INS_ACTION:-fresh}"
    INS_REPORT_INSTALLER="${INS_LIB_VERSION:-installer}"
    INS_REPORT_TMPL_SRC="$tmpl"
    # v28 P0-2：宿主 WORK 档位（探测四档如实标注；dind 形态明示宿主=dind 根）
    if [ "${INS_HOST_WORK_EXPLICIT:-0}" = "1" ]; then
        INS_REPORT_HOST_WORK="${HOST_WORK:-?}（来源：显式 env）"
    elif [ "${INS_HOST_WORK_AUTODETECT:-0}" = "1" ]; then
        INS_REPORT_HOST_WORK="${HOST_WORK:-?}（来源：mountinfo 自动探测）"
    elif [ "${INS_HOST_WORK_DIND:-0}" = "1" ]; then
        INS_REPORT_HOST_WORK="/work（dind/同路径挂载形态：宿主=dind 根，bind 源=容器视图）"
    else
        INS_REPORT_HOST_WORK="探测失败（bind 源=容器视图；真机部署须显式 -e HOST_WORK=<部署根>）"
    fi
    INS_REPORT_IMAGES_MD="$(ins_report_images_md "$dir" "${INS_PROJECT:-?}")" \
        || INS_REPORT_IMAGES_MD="| - | （不可得） | docker/compose 均不可用 |"$'\n'
    INS_REPORT_QUESTIONS_MD="$(ins_report_questions_md "$qyaml")" || INS_REPORT_QUESTIONS_MD=""
    INS_REPORT_STEPS_MD="$(ins_report_steps_md)" || INS_REPORT_STEPS_MD=""
    INS_REPORT_CONTAINERS_MD="$(ins_report_containers_md "${INS_PROJECT:-?}")" \
        || INS_REPORT_CONTAINERS_MD="（容器状态不可得）"$'\n'
    INS_REPORT_VERIFY_MD="$(ins_report_verify_md "$dir")" || INS_REPORT_VERIFY_MD=""
    INS_REPORT_WARNINGS_MD="$(ins_report_warnings_md)" || INS_REPORT_WARNINGS_MD=""
    INS_REPORT_USAGE_MD="$(ins_report_usage_md "$sdir" "${INS_SOLUTION_ID:-?}")" || INS_REPORT_USAGE_MD=""
    local v
    for v in TS SOLUTION SCHEME_ARG PROJECT DEPLOY_DIR ACTION INSTALLER TMPL_SRC HOST_WORK \
        IMAGES_MD QUESTIONS_MD STEPS_MD CONTAINERS_MD VERIFY_MD WARNINGS_MD USAGE_MD; do
        export "INS_REPORT_$v"
    done
    # 模板占位预导出（同 ins_write_env 口径：未定义占位导出空串，严格替换不失败）
    names="$(python3 - "$tmpl" <<'PY'
import re, sys
txt = open(sys.argv[1], encoding="utf-8").read()
for n in sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}", txt))):
    print(n)
PY
)" || { ins_warn "报告模板占位解析失败：$tmpl"; return 1; }
    for n in $names; do
        [ -n "${!n:-}" ] || export "$n="
    done
    ins_envsubst_strict "$tmpl" 0 "" > "$out" || { ins_warn "报告模板渲染失败：$tmpl"; return 1; }
    chmod 644 "$out" 2>/dev/null || true
    ins_log "部署报告已生成：$out"
    return 0
}

ins_write_report() { # <deploy_dir> <solution_dir> <questions.yaml>：成功收尾自动生成部署报告
    # 拍板 d：报告生成失败不阻断部署成功判定（告警即可），本函数恒 return 0。
    # v27.1 W8：成功置 INS_REPORT_DONE=1（EXIT 兜底守卫据此跳过，防重复报告/时间戳撞名）。
    if ins_write_report_impl "$1" "$2" "$3"; then
        export INS_REPORT_DONE=1
    else
        ins_warn "部署报告生成失败（不阻断部署完成态；检查模板/报告目录后重跑可补生成）"
    fi
    return 0
}

# -----------------------------------------------------------------------------
# 摘要：地址与凭证
# -----------------------------------------------------------------------------
# 摘要行打印（v24 SV-1 重构）：stdin=var|prompt|def|rule|secret|gen|req 行（@开头跳过）
ins_summary_rows() { # <show_secrets:0|1>
    local show="$1" line var secret v
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        IFS='|' read -r var _ _ _ secret _ _ <<<"$line"
        case "$var" in @*|"") continue ;; esac
        [ -n "${!var:-}" ] || continue
        if [ "$secret" = "1" ] && [ "$show" != "1" ]; then
            v="${!var}"
            printf '  %-26s = %s****%s\n' "$var" "$(printf '%s' "$v" | cut -c1-2)" "$(printf '%s' "$v" | awk '{print substr($0, length($0)-1)}')"
        else
            printf '  %-26s = %s\n' "$var" "${!var}"
        fi
    done
    return 0
}

ins_summary() { # <deploy_dir> <questions.yaml> [show_secrets:0|1]
    local dir="$1" yaml="$2" show="${3:-0}"
    echo ""
    echo "==================== 部署完成摘要（$INS_SOLUTION_ID）===================="
    echo "部署目录：$dir（compose.yml + .env[0600]）"
    echo "访问入口与凭证（.env 同步落盘；secret 打码显示，--show-secrets 查看）："
    ins_load_questions "$yaml" | ins_summary_rows "$show"
    # v24 SV-1：multi-instance 动态变量（类型×实例展开面；secret 打码同口径）
    [ -n "${INS_MULTI_ROWS:-}" ] && printf '%s\n' "$INS_MULTI_ROWS" | ins_summary_rows "$show"
    # 部署产物清单（GW-4）：落位文件一览（proxies.yaml/config.yaml 仅相应方案生成）
    echo "---- 部署产物清单（$dir）----"
    local af perm snaps
    for af in compose.yml .env proxies.yaml config.yaml; do
        if [ -f "$dir/$af" ]; then
            perm="$(stat -c '%a' "$dir/$af" 2>/dev/null || stat -f '%Lp' "$dir/$af" 2>/dev/null || echo '?')"
            printf '  %-14s %8s 字节  权限 %s\n' "$af" "$(wc -c < "$dir/$af" | tr -d ' ')" "$perm"
        else
            printf '  %-14s （本方案不生成）\n' "$af"
        fi
    done
    # v24 SV-2：首轮自检产物行（selftest/ 目录整体，含状态页与 results.json）
    if [ -d "$dir/selftest" ]; then
        printf '  %-14s %8s 字节（首轮自检；/selftest 状态页）\n' "selftest/" \
            "$(du -sb "$dir/selftest" 2>/dev/null | awk '{print $1}')"
    fi
    # v26 T-D3：部署报告产物行（reports/ 目录，成功收尾自动生成）
    if [ -d "$dir/reports" ] && [ -n "$(ls -1 "$dir/reports" 2>/dev/null)" ]; then
        printf '  %-14s %8s 字节（部署报告 %s 份）\n' "reports/" \
            "$(du -sb "$dir/reports" 2>/dev/null | awk '{print $1}')" \
            "$(ls -1 "$dir/reports" 2>/dev/null | wc -l | tr -d ' ')"
    fi
    snaps="$(ls -1 "$dir/installer-snapshots" 2>/dev/null | wc -l | tr -d ' ')"
    [ "$snaps" -gt 0 ] 2>/dev/null && printf '  %-14s %s 份（升级/重置时自动留存）\n' "快照" "$snaps"
    echo "======================================================================"
    return 0
}

# -----------------------------------------------------------------------------
# 主流程
# -----------------------------------------------------------------------------
INS_SOLUTION_ID=""
INS_PROJECT=""
INS_ACTION="fresh"

ins_guard_project_conflict() { # v28-P0‴（task-29）：compose 项目名撞车防护
    # 目标项目已被在役容器占用且其部署根与本次部署根（容器视图与宿主视图均）不同 → 拦截并列清单。
    # 同目录（或同一宿主根的 kit 映射视图）→ 放行（正常重装/升级路径）。
    local deploy_dir="$1" project="$2"
    [ -n "$project" ] || return 0
    command -v docker >/dev/null 2>&1 || return 0
    local rows host_dir name cur_wd dup lbl
    host_dir="$(ins_map_host_path "$deploy_dir" 2>/dev/null || printf '%s' "$deploy_dir")"
    rows="$(docker ps -a --filter "label=com.docker.compose.project=$project" \
        --format '{{.Names}}\t{{.Label "com.docker.compose.project.working_dir"}}' 2>/dev/null)" || rows=""
    if [ -n "$rows" ]; then
        while IFS=$'\t' read -r name cur_wd; do
            [ -n "$name" ] || continue
            if [ -n "$cur_wd" ] && [ "$cur_wd" != "$deploy_dir" ] && [ "$cur_wd" != "$host_dir" ]; then
                ins_die "项目名撞车防护（v28-P0‴）：compose 项目 $project 已被在役容器占用，且其部署根（$cur_wd）与本次部署根（$deploy_dir，宿主视图 $host_dir）不同。
  在役清单：
$(docker ps -a --filter "label=com.docker.compose.project=$project" --format '    - {{.Names}}（{{.Status}}；部署根 {{.Label "com.docker.compose.project.working_dir"}}）' 2>/dev/null)
  处置：①升级现役部署——直接在原部署根重跑安装器；②新部署——更换部署目录并显式指定不同项目名（DEPLOY_PROJECT=<新名>）。"
            fi
        done <<EOF_INS_GUARD
$rows
EOF_INS_GUARD
    fi
    # 非 compose 管理的同名容器（手动 docker run 等）：一律拦截（无法判定部署根归属）
    dup="$(docker ps -a --filter "name=^/${project}$" --format '{{.Names}}' 2>/dev/null | head -1)"
    if [ -n "$dup" ]; then
        lbl="$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$dup" 2>/dev/null)"
        [ "$lbl" = "$project" ] || ins_die "容器名撞车防护（v28-P0‴）：已存在同名容器 $dup 且非本项目（$project）compose 管理，请更换部署目录与项目名（DEPLOY_PROJECT=<新名>）。"
    fi
    return 0
}

ins_guard_container_names() { # v28-P0‴（task-29）：compose up 前 container_name 撞车防护
    # 渲染产物 compose.yml 中显式 container_name 的容器若已被在役（且非本项目 compose 管理）占用 → 拦截。
    # 固定名契约方案（gw standalone 决议 C / magpie 两件套 / mcp-gw）在同机既有在役时由此闸门拦截，
    # 避免 docker compose up 原生化冲突并残留卷/网络半成品（事故#2 同型）。
    local dir="$1" project="$2"
    [ -f "$dir/compose.yml" ] || return 0
    command -v docker >/dev/null 2>&1 || return 0
    local cname lbl owner_proj rows rname rproj
    while IFS= read -r cname; do
        [ -n "$cname" ] || continue
        rows="$(docker ps -a --filter "name=^/${cname}$" --format '{{.Names}}\t{{.Label "com.docker.compose.project"}}' 2>/dev/null)" || rows=""
        [ -n "$rows" ] || continue
        while IFS=$'\t' read -r rname rproj; do
            [ -n "$rname" ] || continue
            [ "$rproj" = "$project" ] && continue # 本项目 compose 管理 → 正常重建路径
            ins_die "容器名撞车防护（v28-P0‴）：compose.yml 声明的容器名 $cname 已被在役容器 $rname 占用（compose 项目：${rproj:-无，非 compose 管理}，与本次项目 $project 不同）。
  处置：①该容器名多为整机唯一契约（如 gw standalone 决议 C）——先下线在役部署再装，或换宿主机；②如属误占，核实后清理在役容器重试。"
        done <<EOF_INS_GUARD_CN
$rows
EOF_INS_GUARD_CN
    done < <(grep -E '^[[:space:]]*container_name:' "$dir/compose.yml" 2>/dev/null \
        | sed -E 's/^[[:space:]]*container_name:[[:space:]]*//' | tr -d '"' | awk 'NF')
    return 0
}

installer_main() { # 参数见 --help；--solution-dir 必填
    local solution_dir="" deploy_dir="" project="" show_secrets=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --solution-dir) solution_dir="$2"; shift 2 ;;
            --deploy-dir) deploy_dir="$2"; shift 2 ;;
            --project) project="$2"; shift 2 ;;
            --non-interactive|--batch) INS_NONINTERACTIVE=1; shift ;;
            --yes) INS_NONINTERACTIVE=1; shift ;;
            --upgrade) INS_ACTION="upgrade"; shift ;;
            --reset) INS_ACTION="reset"; shift ;;
            --rollback) INS_ACTION="rollback"; shift ;;
            --view) INS_ACTION="view"; shift ;;
            --dry-run) INS_ACTION="dryrun"; shift ;;
            --show-secrets) show_secrets=1; shift ;;
            --force-port) INS_FORCE_PORT=1; export INS_FORCE_PORT; shift ;;   # v27：跳过端口占用检测（用户显式豁免）
            --help|-h)
                cat <<'EOF'
用法：installer_main --solution-dir <方案deploy目录> [--deploy-dir <目录>] [--project <名>]
      [--non-interactive] [--upgrade|--reset|--rollback|--view|--dry-run] [--show-secrets]
      [--force-port]
说明：问卷答案可全部用 DEPLOY_* 环境变量提供（覆盖交互输入）；.env 落 <deploy-dir>/.env（0600）。
      --force-port：跳过端口占用检测（validate:port 问项渲染前默认探测，占用即重新提问）。
EOF
                return 0 ;;
            *) ins_die "未知参数: $1" ;;
        esac
    done
    [ -n "$solution_dir" ] || ins_die "缺 --solution-dir（方案 deploy 目录）"
    local qyaml="$solution_dir/questions.yaml"
    [ -f "$qyaml" ] || ins_die "缺问卷定义: $qyaml"
    INS_SOLUTION_ID="${DEPLOY_SOLUTION_ID:-$(ins_read_meta "$qyaml" solution)}"
    # v28-P0‴（task-29）：项目名可被 DEPLOY_PROJECT 环境变量覆盖（--project > env > questions.yaml > 方案ID）。
    # 框架内部覆盖机制：仅存在于代码与测试，不入用户文档（v28 文档收敛决议）。
    INS_PROJECT="${project:-${DEPLOY_PROJECT:-$(ins_read_meta "$qyaml" project)}}"
    [ -n "$INS_PROJECT" ] || INS_PROJECT="$INS_SOLUTION_ID"
    [ -n "$INS_SOLUTION_ID" ] || INS_SOLUTION_ID="$INS_PROJECT"
    # 报告状态复位（v26 T-D3）：各步 rc / 告警收集 / verify rc（防同进程多次 install 串味）
    ins_steps_reset
    unset INS_REPORT_DONE 2>/dev/null || true # v27.1 W8：EXIT 兜底守卫状态复位

    echo "==== 一键部署（installer 公共框架 $INS_LIB_VERSION）===="
    echo "方案：$INS_SOLUTION_ID（compose 项目：$INS_PROJECT）"

    [ -n "$deploy_dir" ] || deploy_dir="${DEPLOY_DIR:-}"
    [ -n "$deploy_dir" ] || ins_die "缺部署目录：--deploy-dir 或 DEPLOY_DIR"
    deploy_dir="$(ins_expand_tilde "$deploy_dir")"

    # v28-P0‴（task-29）：项目名/容器名撞车预检——同名在役项目部署根不同即拦截（防静默 RECREATE 生产）
    ins_guard_project_conflict "$deploy_dir" "$INS_PROJECT"

    # 方案钩子预载（GW-4）：条件问项 ins_ask_skip 需在问卷前就位；先复位防同进程串味
    unset -f ins_ask_skip 2>/dev/null || true
    ins_ask_skip() { return 1; }
    unset -f ins_pre_render_check 2>/dev/null || true   # v28-P0″：渲染前校验钩子同步复位
    ins_pre_render_check() { return 0; }
    if [ -f "$solution_dir/derive.sh" ]; then
        # shellcheck disable=SC1090
        source "$solution_dir/derive.sh"
    fi

    # 幂等控制：既有部署 → 动作路由
    if [ "$INS_ACTION" = "fresh" ] && ins_detect_existing "$deploy_dir" "$INS_PROJECT"; then
        local choice
        choice="$(ins_existing_menu "$deploy_dir" "$INS_PROJECT")"
        case "$choice" in
            U) INS_ACTION="upgrade" ;;
            R) INS_ACTION="reset" ;;
            V) INS_ACTION="view" ;;
            Q) ins_log "已退出（未做任何改动）"; return 0 ;;
        esac
    fi
    case "$INS_ACTION" in
        view) ins_view_deployment "$deploy_dir" "$INS_PROJECT"; return 0 ;;
        rollback) ins_rollback "$deploy_dir" "$INS_PROJECT"; ins_run_verify "$deploy_dir" "$solution_dir"; return 0 ;;
    esac

    # 在役互斥检测（v24 SV-1，决议 C）：网关方案安装前检测 devbox-ssh/devbox-dsh
    # （信息面 + devbox-gw 上游默认值数据源；检测态缓存 INS_DEVBOX_RUNNING）
    case "$INS_SOLUTION_ID" in
        mcp-gw|devbox-gw) ins_precheck_devbox_family "$INS_SOLUTION_ID" ;;
        *) INS_DEVBOX_RUNNING="" ;;
    esac

    # 问卷：升级/回滚沿用既有 .env；其余全新作答（DEPLOY_* 覆盖交互）
    if [ "$INS_ACTION" = "upgrade" ]; then
        [ -f "$deploy_dir/.env" ] || ins_die "升级目标无既有 .env（非本框架部署？）: $deploy_dir/.env"
        ins_load_env "$deploy_dir/.env"
        ins_log "升级模式：沿用既有 .env 答案（如需改配置请用 --reset）"
        ins_step_rc "问卷" 0 "升级模式沿用既有 .env（未重新作答）"
    else
        ins_ask_all "$qyaml"
        ins_step_rc "问卷" $? "DEPLOY_* env 覆盖/交互作答"
        # 落位目录以问卷答案为准（GW-4）：问卷改答 DEPLOY_DIR 时迁移落位（~ 同步展开）
        if [ -n "${DEPLOY_DIR:-}" ] && [ "$DEPLOY_DIR" != "$deploy_dir" ]; then
            deploy_dir="$(ins_expand_tilde "$DEPLOY_DIR")"
            ins_log "落位目录按问卷答案调整：$deploy_dir"
        fi
    fi
    mkdir -p "$deploy_dir" || ins_die "部署目录不可创建: $deploy_dir"

    # v27.1 W4/W8：EXIT 兜底守卫（T-S5 截断翻车点）。问卷落定/目录就绪后挂 trap——
    # view/rollback/菜单 Q 等提前 return 的路径不经过此处（不误触发）；此后任一环节
    # （derive/render/gen/up/verify/report）中断都会由守卫归还产物属主并补生成报告。
    INS_EXIT_GUARD_DIR="$deploy_dir"
    INS_EXIT_GUARD_SDIR="$solution_dir"
    INS_EXIT_GUARD_QYAML="$qyaml"
    trap 'ins_exit_guard' EXIT

    # 方案目录对 derive.sh 钩子可见（GW-4：ins_derive_solution <无参签名>，
    # 调用点=ins_derive_common 尾部既有钩子；INS_SOLUTION_DIR 供 glue 等源解析）
    export INS_SOLUTION_DIR="$solution_dir"

    # 快照：对既有部署的升级/重置，先留现场
    if [ "$INS_ACTION" = "upgrade" ] || [ "$INS_ACTION" = "reset" ]; then
        if ins_cmd docker; then ins_snapshot_save "$deploy_dir" "$INS_PROJECT"; fi
    fi

    # 派生 → .env → compose.yml（变量清单唯一来源 = templates/env.tmpl）
    ins_derive_common "$deploy_dir" "$solution_dir"
    ins_write_env "$deploy_dir" "$solution_dir/templates/env.tmpl"
    ins_load_env "$deploy_dir/.env"
    ins_derive_common "$deploy_dir" "$solution_dir" # derive 依赖问卷值，二次收敛
    ins_step_rc "derive" $? "DEPLOY_IMAGE/PULL_POLICY 等派生"
    ins_render_compose "$deploy_dir" "$solution_dir/templates/compose.yml.tmpl"
    ins_render_proxies "$deploy_dir" "$solution_dir" # GW-4：网关路由表落位渲染（无模板跳过）
    ins_render_solution_config "$deploy_dir" "$solution_dir" # v24 SV-1：方案配置生成钩子（gen-config.py，无则跳过）

    # GW-4：verify 薄壳随部署产物落位（手册契约：宿主侧自检薄壳在部署目录内）
    if [ -f "$solution_dir/verify.sh" ]; then
        cp "$solution_dir/verify.sh" "$deploy_dir/verify.sh"
        chmod 755 "$deploy_dir/verify.sh"
    fi

    # v24 SV-3：services.yaml 派生落位（gen-services.py，失败不阻断——selftest 退回既有输入层级）
    ins_render_services_yaml "$deploy_dir" "$solution_dir"
    # v24 SV-3：svc 统一服务管理入口落位（bin/{svc,lib.sh,selftest-lib.sh,svc.d/*}）
    ins_place_svc "$deploy_dir" "$solution_dir"
    ins_step_rc "渲染" $? "env/compose/proxies/config/services/svc 落位"

    if [ "$INS_ACTION" = "dryrun" ]; then
        ins_log "dry-run 完成：compose.yml/.env 已生成于 $deploy_dir（未拉起服务栈）"
        trap - EXIT # v27.1 W8：dry-run 无部署完成态，解除 EXIT 兜底（不产出部署报告）
        ins_fix_ownership "$deploy_dir"   # v27：产物归还宿主属主（dry-run 落盘文件同样生效）
        ins_summary "$deploy_dir" "$qyaml" "$show_secrets"
        return 0
    fi

    ins_guard_container_names "$deploy_dir" "$INS_PROJECT" # v28-P0‴：container_name 在役撞车防护（compose up 前最后闸门）
    ins_up "$deploy_dir" "$INS_PROJECT"
    if ins_wait_running "$INS_PROJECT" 45; then
        ins_log "服务栈全部容器运行中"
        ins_step_rc "拉栈" 0 "全部容器 running"
    else
        ins_warn "容器未全部进入 running（可 docker compose -p $INS_PROJECT logs 排查）"
        ins_step_rc "拉栈" 1 "容器未全部进入 running（遗留）"
    fi
    ins_run_verify "$deploy_dir" "$solution_dir"
    case "${INS_VERIFY_RC:-}" in
        0) ins_step_rc "verify钩子" 0 "verify 通过" ;;
        1) ins_step_rc "verify钩子" 1 "verify 未通过（告警，遗留）" ;;
        *) ins_step_rc "verify钩子" 0 "方案无 verify.sh（跳过）" ;;
    esac
    ins_run_selftest "$deploy_dir" "$solution_dir" # v24 SV-2：首轮自检（失败仅告警）
    if [ -f "$deploy_dir/selftest/results.json" ]; then
        ins_step_rc "首轮自检" 0 "results.json 已落位（selftest/）"
    else
        ins_step_rc "首轮自检" 0 "无 selftest 产物（方案未带自检或派生缺失）"
    fi
    # v26 T-D3（拍板 d）：部署报告——verify 钩子后、终端摘要前；失败不阻断部署完成态
    ins_write_report "$deploy_dir" "$solution_dir" "$qyaml"
    ins_fix_ownership "$deploy_dir"   # v27：部署产物归还宿主属主（compose.yml/.env/reports/snapshots/svc）
    ins_summary "$deploy_dir" "$qyaml" "$show_secrets"
    return 0
}
