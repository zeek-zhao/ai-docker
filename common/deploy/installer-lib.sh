#!/usr/bin/env bash
# =============================================================================
# installer-lib.sh —— v22 一键部署公共框架（阶段二，方案五 形态 A）
#
# 定位：五方案共用的一键部署引擎。kit 镜像内由 installer-entry.sh 调起，
#       零仓库依赖完成：问卷 → 生成 .env/compose.yml → 拉起服务栈 → verify → 摘要。
#
# 能力：
#   1. 问卷引擎：TTY 检测（交互/非交互双模式）；questions.yaml（schema v1）定义项
#      （提示语/默认值/校验规则/凭证生成）；DEPLOY_* 环境变量覆盖交互输入（契约）；
#      答案落 <DEPLOY_DIR>/.env（0600）；凭证自动生成（openssl rand 口径，uuid 回落）。
#   2. compose 渲染：templates/compose.yml.tmpl + 严格 ${VAR} 替换（envsubst 口径，
#      实现走 python3 以支持：值内 $ 转义 $$ 进 compose、排除名单、未定义变量即失败）。
#      变量清单唯一来源 = templates/env.tmpl。
#   3. 幂等控制：检测既有部署（compose.yml 存在且容器在）→ 交互菜单 [U]升级/[R]重置/
#      [V]查看/[Q]退出；升级=拉新镜像重组栈（数据卷/配置不动）；--rollback 用部署快照
#      （installer-snapshots/<ts>/{digest,env.hash}）回上一版镜像。
#   4. verify 钩子：部署完成后自动执行 <方案deploy目录>/verify.sh（有则跑，失败仅告警）。
#
# questions.yaml 约定（schema v1）：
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
INS_LIB_VERSION="v23-gw4 1.1.0（GW-4：MODE_* 分支渲染 / proxies 落位渲染 / 条件问项 / 网关 derive）"
INS_QUIET="${INS_QUIET:-0}"
INS_NONINTERACTIVE="${INS_NONINTERACTIVE:-0}"

# -----------------------------------------------------------------------------
# 基础工具
# -----------------------------------------------------------------------------
ins_log() { [ "$INS_QUIET" = "1" ] || printf '[ins] %s\n' "$*"; }
ins_warn() { printf '[ins][警告] %s\n' "$*" >&2; }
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
        any) return 0 ;;
        *) ins_die "questions.yaml 未知校验规则: $rule" ;;
    esac
}

# -----------------------------------------------------------------------------
# questions.yaml 加载（python3+yaml 严格校验，输出 | 分隔行）
# 行格式：var|prompt|default|validate|secret|gen|required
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
if not isinstance(doc, dict) or doc.get("schema") != "v1":
    sys.stderr.write("[ins] questions.yaml schema 必须为 v1\n")
    sys.exit(3)
qs = doc.get("questions") or []
if not isinstance(qs, list) or not qs:
    sys.stderr.write("[ins] questions.yaml 缺 questions 列表\n")
    sys.exit(3)
seen = set()
for q in qs:
    var = q.get("var", "")
    if not re.match(r"^[A-Z][A-Z0-9_]*$", var):
        sys.stderr.write("[ins] 非法变量名: %r\n" % var)
        sys.exit(3)
    if var in seen:
        sys.stderr.write("[ins] 重复变量: %s\n" % var)
        sys.exit(3)
    seen.add(var)
    default = q.get("default", "")
    row = [
        var,
        str(q.get("prompt", "")),
        "" if default is None else str(default),
        q.get("validate", "any"),
        "1" if q.get("secret") else "",
        q.get("gen", "hex16") or "hex16",
        "1" if q.get("required") else "",
    ]
    for f in row:
        if "|" in str(f) or "\t" in str(f) or "\n" in str(f):
            sys.stderr.write("[ins] 字段含非法字符(|/tab/换行): %s\n" % var)
            sys.exit(3)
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
    # ① 环境变量覆盖交互输入（契约口径：非空即覆盖，校验失败即终止）
    if [ -n "$cur" ]; then
        if ins_validate "$rule" "$cur"; then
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
                if ins_validate "$rule" "$inp"; then
                    export "$var=$inp"
                    return 0
                fi
                printf '  校验未通过（%s），请重试\n' "$rule" >&2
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
            if ins_validate "$rule" "$inp"; then
                export "$var=$inp"
                return 0
            fi
            printf '  校验未通过（%s），请重试\n' "$rule" >&2
        done
    fi
    ins_log "  $var ← 默认值 ${def:-（空）}"
    export "$var=$def"
}

# 方案条件问项钩子（GW-4，决议 D8）：默认不跳过；方案 deploy/derive.sh 可覆盖定义。
# ins_ask_skip <var> → 0=跳过该问项（如 devbox-gw TS=0 时跳过 TS_AUTHKEY/节点名/serve）。
# 注意：DEPLOY_* 环境变量已提供时仍按契约采纳（跳过仅作用于「未给值」场景）。
ins_ask_skip() { return 1; }

ins_ask_all() { # <questions.yaml>：全部问项入环境
    local line var prompt def rule secret gen req
    ins_log "—— 问卷开始（回车取 [默认值]；DEPLOY_* 环境变量可覆盖交互输入）——"
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        IFS='|' read -r var prompt def rule secret gen req <<<"$line"
        # 条件问项：钩子命中且无环境变量覆盖 → 跳过作答（.env 写空串，容器侧缺省语义）
        if declare -F ins_ask_skip >/dev/null 2>&1 && ins_ask_skip "$var" && [ -z "${!var:-}" ]; then
            ins_log "  $var ← 条件跳过（ins_ask_skip 命中）"
            export "$var="
            continue
        fi
        ins_ask "$var" "$prompt" "$def" "$rule" "$secret" "$gen" "$req"
    done < <(ins_load_questions "$1")
    ins_log "—— 问卷完成 ——"
}

# -----------------------------------------------------------------------------
# 公共派生变量（问卷后、渲染前调用；方案钩子 derive.sh 可再补充/覆盖）
# -----------------------------------------------------------------------------
ins_derive_common() { # <deploy_dir> <solution_dir>
    local dir="$1" sdir="$2"
    # 宿主绝对目录（波浪号展开；compose 卷挂载用绝对路径）
    DEPLOY_HOST_DIR="${DEPLOY_HOST_DIR:-$dir}"
    export DEPLOY_HOST_DIR
    # 镜像引用：image_repo:<tag>；DEPLOY_IMAGE 可整体覆盖（e2e/离线场景）
    if [ -z "${DEPLOY_IMAGE:-}" ]; then
        local repo tag
        repo="$(ins_read_meta "$sdir/questions.yaml" image_repo)"
        [ -n "$repo" ] || ins_die "questions.yaml 缺 image_repo，且未提供 DEPLOY_IMAGE 覆盖"
        tag="${DEPLOY_IMAGE_TAG:-latest}"
        export DEPLOY_IMAGE="${repo}:${tag}"
    fi
    # 拉取策略：ghcr.io 镜像=always（保新）；本地/CI 覆盖=missing（devbox install.sh 口径）
    if [ -z "${PULL_POLICY:-}" ]; then
        case "$DEPLOY_IMAGE" in
            ghcr.io/*) export PULL_POLICY="always" ;;
            *) export PULL_POLICY="missing" ;;
        esac
    fi
    # 配置文件 / 生成物目录
    export DEPLOY_CONFIG_FILE="${DEPLOY_CONFIG_FILE:-$dir/config.yaml}"
    export DEPLOY_GEN_DIR="${DEPLOY_GEN_DIR:-$dir/generated}"
    mkdir -p "$DEPLOY_GEN_DIR" 2>/dev/null || true
    # 内部模板变量默认值（方案 derive.sh 可覆盖；部分方案不使用则无害）
    export DEPLOY_UPSTREAM_CONTAINER="${DEPLOY_UPSTREAM_CONTAINER:-devbox-ssh}"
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
    if [ -f "$vf" ]; then
        ins_log "运行方案 verify 钩子：$vf"
        if bash "$vf" >/dev/null 2>&1; then
            ins_log "verify 通过"
        else
            ins_warn "verify 未通过（服务栈已拉起；可手动 bash $vf 复查）"
        fi
    else
        ins_log "方案无 verify.sh，跳过 verify 钩子"
    fi
    return 0
}

# -----------------------------------------------------------------------------
# 摘要：地址与凭证
# -----------------------------------------------------------------------------
ins_summary() { # <deploy_dir> <questions.yaml> [show_secrets:0|1]
    local dir="$1" yaml="$2" show="${3:-0}" line var secret
    echo ""
    echo "==================== 部署完成摘要（$INS_SOLUTION_ID）===================="
    echo "部署目录：$dir（compose.yml + .env[0600]）"
    echo "访问入口与凭证（.env 同步落盘；secret 打码显示，--show-secrets 查看）："
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        IFS='|' read -r var _ _ _ secret _ _ <<<"$line"
        [ -n "${!var:-}" ] || continue
        if [ "$secret" = "1" ] && [ "$show" != "1" ]; then
            local v="${!var}"
            printf '  %-26s = %s****%s\n' "$var" "$(printf '%s' "$v" | cut -c1-2)" "$(printf '%s' "$v" | awk '{print substr($0, length($0)-1)}')"
        else
            printf '  %-26s = %s\n' "$var" "${!var}"
        fi
    done < <(ins_load_questions "$yaml")
    # 部署产物清单（GW-4）：落位文件一览（proxies.yaml 仅网关方案生成）
    echo "---- 部署产物清单（$dir）----"
    local af perm snaps
    for af in compose.yml .env proxies.yaml; do
        if [ -f "$dir/$af" ]; then
            perm="$(stat -c '%a' "$dir/$af" 2>/dev/null || stat -f '%Lp' "$dir/$af" 2>/dev/null || echo '?')"
            printf '  %-14s %8s 字节  权限 %s\n' "$af" "$(wc -c < "$dir/$af" | tr -d ' ')" "$perm"
        else
            printf '  %-14s （本方案不生成）\n' "$af"
        fi
    done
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
            --help|-h)
                cat <<'EOF'
用法：installer_main --solution-dir <方案deploy目录> [--deploy-dir <目录>] [--project <名>]
      [--non-interactive] [--upgrade|--reset|--rollback|--view|--dry-run] [--show-secrets]
说明：问卷答案可全部用 DEPLOY_* 环境变量提供（覆盖交互输入）；.env 落 <deploy-dir>/.env（0600）。
EOF
                return 0 ;;
            *) ins_die "未知参数: $1" ;;
        esac
    done
    [ -n "$solution_dir" ] || ins_die "缺 --solution-dir（方案 deploy 目录）"
    local qyaml="$solution_dir/questions.yaml"
    [ -f "$qyaml" ] || ins_die "缺问卷定义: $qyaml"
    INS_SOLUTION_ID="${DEPLOY_SOLUTION_ID:-$(ins_read_meta "$qyaml" solution)}"
    INS_PROJECT="${project:-$(ins_read_meta "$qyaml" project)}"
    [ -n "$INS_PROJECT" ] || INS_PROJECT="$INS_SOLUTION_ID"
    [ -n "$INS_SOLUTION_ID" ] || INS_SOLUTION_ID="$INS_PROJECT"

    echo "==== 一键部署（installer 公共框架 $INS_LIB_VERSION）===="
    echo "方案：$INS_SOLUTION_ID（compose 项目：$INS_PROJECT）"

    [ -n "$deploy_dir" ] || deploy_dir="${DEPLOY_DIR:-}"
    [ -n "$deploy_dir" ] || ins_die "缺部署目录：--deploy-dir 或 DEPLOY_DIR"
    deploy_dir="$(ins_expand_tilde "$deploy_dir")"

    # 方案钩子预载（GW-4）：条件问项 ins_ask_skip 需在问卷前就位；先复位防同进程串味
    unset -f ins_ask_skip 2>/dev/null || true
    ins_ask_skip() { return 1; }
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

    # 问卷：升级/回滚沿用既有 .env；其余全新作答（DEPLOY_* 覆盖交互）
    if [ "$INS_ACTION" = "upgrade" ]; then
        [ -f "$deploy_dir/.env" ] || ins_die "升级目标无既有 .env（非本框架部署？）: $deploy_dir/.env"
        ins_load_env "$deploy_dir/.env"
        ins_log "升级模式：沿用既有 .env 答案（如需改配置请用 --reset）"
    else
        ins_ask_all "$qyaml"
        # 落位目录以问卷答案为准（GW-4）：问卷改答 DEPLOY_DIR 时迁移落位（~ 同步展开）
        if [ -n "${DEPLOY_DIR:-}" ] && [ "$DEPLOY_DIR" != "$deploy_dir" ]; then
            deploy_dir="$(ins_expand_tilde "$DEPLOY_DIR")"
            ins_log "落位目录按问卷答案调整：$deploy_dir"
        fi
    fi
    mkdir -p "$deploy_dir" || ins_die "部署目录不可创建: $deploy_dir"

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
    ins_render_compose "$deploy_dir" "$solution_dir/templates/compose.yml.tmpl"
    ins_render_proxies "$deploy_dir" "$solution_dir" # GW-4：网关路由表落位渲染（无模板跳过）

    # GW-4：verify 薄壳随部署产物落位（手册契约：宿主侧自检薄壳在部署目录内）
    if [ -f "$solution_dir/verify.sh" ]; then
        cp "$solution_dir/verify.sh" "$deploy_dir/verify.sh"
        chmod 755 "$deploy_dir/verify.sh"
    fi

    if [ "$INS_ACTION" = "dryrun" ]; then
        ins_log "dry-run 完成：compose.yml/.env 已生成于 $deploy_dir（未拉起服务栈）"
        ins_summary "$deploy_dir" "$qyaml" "$show_secrets"
        return 0
    fi

    ins_up "$deploy_dir" "$INS_PROJECT"
    if ins_wait_running "$INS_PROJECT" 45; then
        ins_log "服务栈全部容器运行中"
    else
        ins_warn "容器未全部进入 running（可 docker compose -p $INS_PROJECT logs 排查）"
    fi
    ins_run_verify "$deploy_dir" "$solution_dir"
    ins_summary "$deploy_dir" "$qyaml" "$show_secrets"
    return 0
}
