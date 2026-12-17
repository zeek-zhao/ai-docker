#!/usr/bin/env bash
# =============================================================================
# selftest-lib.sh —— 方案部署自检引擎（v24 SV-2 · 决议 B，改造方案 §2#2）
# 契约源：docs/tasks/改造方案-svc框架-20261216.md §2#2（B 分支决议：SV-2 自检引擎
#   与展示先行；services.yaml 为 SV-3 服务清单输入，本期两级输入兼容）
# 用法（被 install.sh 首轮自检与后续 svc 入口 source）：
#   . "${BASH_SOURCE%/*}/selftest-lib.sh"
#   st_run_all <部署目录> [--level L1|L2|all] [--config <yaml>] [--project <名>]
#              [--service <名>] [--timeout <秒>] [--no-color]
# 输入解析（按优先级取第一个命中，两级输入兼容）：
#   1) <部署目录>/services.yaml   SV-3 服务清单：
#        services.<名>.{container?, instances:[{id, container?, port?, tests:[…]}],
#                      tests:[服务级（对每实例执行）]}
#   2) <部署目录>/tests.yaml      方案 deploy 备选输入：tests:[{id?, service?,
#        instance?, container?, type, port?, path?, expect_status?, scheme?,
#        gw_port?, gw_scheme?, expect_contains?, level?}]
#   3) <部署目录>/config.yaml     mcp-gw v3 内嵌 tests（meta.schema_version 3.x）：
#        config.services.<类型>.{tests, instances[].{endpoint:{port,route}, tests}}
#        并派生内置 gateway-healthz 探针（L1 容器内直探 + L2 经网关）
#   三者皆缺：写空 results.json（summary 全 0）并 rc=0（不阻断安装）
# 探针类型：
#   http  path/expect_status（可选 expect_contains/scheme）
#         L1 = 容器内 127.0.0.1 口径直探（docker exec curl；容器不可解析→宿主回环直探）
#         L2 = 宿主经网关 <scheme>://<gw_host>:<gw_port><path>（scheme 缺省 https）
#   tcp   端口连通（L1 容器内 /dev/tcp/127.0.0.1；L2 宿主 /dev/tcp/<gw>/<port>）
#   mcp   语义探针——引擎侧桩实现：恒记 SKIP（真实语义探针由 SV-3 svc.d 插件
#         mcpgw.sh 覆盖 svc test 实现对每实例 route 发 initialize JSON-RPC）
# 服务过滤：--service <名> 只枚举该服务用例（svc <服务名> test 默认实现透传）
# 分级语义：--level all 默认；L1 全过（SKIP 不计）才跑 L2；L1 有失败 → L2 整级记
#   SKIP 且 rc=1；--level L1/L2 单级执行；任一已执行探针失败 rc=1；用法错误 rc=2
# L2 网关寻址：ST_GW_HOST > 部署 .env DEPLOY_LAN_IP > 127.0.0.1；
#   ST_GW_PORT > 探针 gw_port > .env DEPLOY_WEB_PORT > .env DEPLOY_LISTEN_PORT > 探针 port
# 容器解析（L1）：探针 container > 部署目录 compose.yml container_name >
#   docker compose ps 首个容器 ID（--project 或 compose 目录名推导）> 宿主回环直探
# 输出：<部署目录>/selftest/results.json
#   {timestamp, host, level, cases:[{id, service, instance, type, target, expect,
#    actual, pass, duration_ms}], summary:{total, pass, fail, skip}}
#   available-upgrade 标记注入（SV-4）：部署目录存在 available-upgrade.json 时，
#   results 追加 available_upgrade:{service, new_tag, discovered_at}（取首条目）；
#   /selftest 页据此点亮升级横幅（selftest.html.tmpl #available-upgrade）。
# 依赖：bash、python3 + PyYAML；curl（http 探针）；docker（容器内探针，缺省回退宿主）
# =============================================================================

set -u

st_log()  { printf '[st] %s\n' "$*" >&2; }
st_warn() { printf '[st] 警告：%s\n' "$*" >&2; }

st_usage() {
    cat <<'EOF'
用法：st_run_all <部署目录> [--level L1|L2|all] [--config <yaml>] [--project <名>]
                   [--service <名>] [--timeout <秒>] [--no-color]
说明：两级部署自检（L1=容器内 127.0.0.1 口径；L2=经网关域名/端口）。
      L1 全过才跑 L2（--level all 默认）；结果写 <部署目录>/selftest/results.json。
      --service <名>：只枚举该服务用例（服务过滤，svc test 默认实现透传）。
EOF
}

st_now_ms() { # 毫秒时间戳（GNU date 优先；%N 不支持时退化为秒×1000）
    local t
    t="$(date +%s%N 2>/dev/null || true)"
    case "$t" in
        ''|*[^0-9]*) printf '%s000' "$(date +%s)" ;;
        *) printf '%s' "$(( t / 1000000 ))" ;;
    esac
}

st_trunc() { # <串> <上限>：超长截断加省略号（表格列宽保护）
    local s="$1" m="$2"
    if [ "${#s}" -gt "$m" ]; then
        printf '%s' "${s:0:$((m - 1))}…"
    else
        printf '%s' "$s"
    fi
}

st_load_env_keys() { # <部署目录>：从部署 .env 提取 L2 网关寻址键（不 source，防注入）
    ENV_DEPLOY_LAN_IP=""; ENV_DEPLOY_WEB_PORT=""; ENV_DEPLOY_LISTEN_PORT=""
    [ -f "$1/.env" ] || return 0
    local line k v
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in ''|\#*) continue ;; esac
        case "$line" in *=*) ;; *) continue ;; esac
        k="${line%%=*}"; v="${line#*=}"
        case "$k" in
            DEPLOY_LAN_IP|DEPLOY_WEB_PORT|DEPLOY_LISTEN_PORT) ;;
            *) continue ;;
        esac
        case "$v" in
            \"*\") v="${v#\"}"; v="${v%\"}" ;;
            \'*\') v="${v#\'}"; v="${v%\'}" ;;
        esac
        case "$k" in
            DEPLOY_LAN_IP)      ENV_DEPLOY_LAN_IP="$v" ;;
            DEPLOY_WEB_PORT)    ENV_DEPLOY_WEB_PORT="$v" ;;
            DEPLOY_LISTEN_PORT) ENV_DEPLOY_LISTEN_PORT="$v" ;;
        esac
    done < "$1/.env"
    return 0
}

# v28-P0⁴：容器内 tcp 探测可移植实现——bash /dev/tcp 优先（devbox 系镜像）；
# 无 bash 容器（caddy/alpine、python-slim 等仅 busybox/dash）退回 /proc/net/tcp
# 与 /proc/net/tcp6 的 LISTEN（st=0A）解析，目标端口十六进制匹配，零外部工具依赖。
# v28-P0⁵ 修订：探测物化为独立脚本 selftest-tcp-probe.sh（shell 函数不可被
# timeout exec——初版以 `timeout st_tcp_probe_ctr` 调用致 exit 127 误报全部探针）；
# 调用点统一 TO_CMD bash <脚本>，bash 二进制可被 timeout 正常 exec，dind/宿主一致。
ST_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ST_TCP_PROBE_SH="${ST_LIB_DIR}/selftest-tcp-probe.sh"
if [ ! -f "$ST_TCP_PROBE_SH" ]; then # 独立拷贝 lib 的兜底：运行时物化同一逻辑
    ST_TCP_PROBE_SH="${TMPDIR:-/tmp}/st-tcp-probe.$$.sh"
    cat > "$ST_TCP_PROBE_SH" <<'STEOS'
#!/usr/bin/env bash
set -u; ctr="$1"; port="$2"; hexp="$(printf '%04X' "$port")"
if docker exec "$ctr" sh -c 'command -v bash >/dev/null 2>&1' >/dev/null 2>&1; then
    docker exec "$ctr" bash -c "exec 3<>/dev/tcp/127.0.0.1/$port" >/dev/null 2>&1
else
    docker exec "$ctr" sh -c "awk 'NR>1 && \$4==\"0A\" && \$2 ~ /:$hexp\$/' /proc/net/tcp /proc/net/tcp6 2>/dev/null | grep -q ."
fi
STEOS
    chmod +x "$ST_TCP_PROBE_SH" 2>/dev/null || true
fi
st_tcp_probe_ctr() { # <ctr> <port> → rc=0 可达（直调入口；TO_CMD 场景走脚本版）
    if [ -f "$ST_TCP_PROBE_SH" ]; then
        bash "$ST_TCP_PROBE_SH" "$1" "$2"
        return $?
    fi
    local ctr="$1" port="$2" hexp
    if "${TO_CMD[@]+"${TO_CMD[@]}"}" docker exec "$ctr" sh -c 'command -v bash >/dev/null 2>&1' >/dev/null 2>&1; then
        "${TO_CMD[@]+"${TO_CMD[@]}"}" docker exec "$ctr" bash -c "exec 3<>/dev/tcp/127.0.0.1/$port" >/dev/null 2>&1
    else
        hexp="$(printf '%04X' "$port")"
        "${TO_CMD[@]+"${TO_CMD[@]}"}" docker exec "$ctr" sh -c "awk 'NR>1 && \$4==\"0A\" && \$2 ~ /:$hexp\$/' /proc/net/tcp /proc/net/tcp6 2>/dev/null | grep -q ."
    fi
}
st_resolve_container() { # <声明容器名|空> <service>：解析可 docker exec 的容器（无则 rc=1 → 宿主回环）
    local want="$1" svc="$2" cn cid
    command -v docker >/dev/null 2>&1 || return 1
    if [ -n "$want" ] && docker inspect "$want" >/dev/null 2>&1; then
        printf '%s' "$want"; return 0
    fi
    if [ -f "$ST_DD/compose.yml" ]; then
        cn="$(sed -n 's/^[[:space:]]*container_name:[[:space:]]*//p' "$ST_DD/compose.yml" | head -1)"
        cn="${cn%%#*}"
        cn="$(printf '%s' "$cn" | tr -d '"' | tr -d "'" | tr -d '[:space:]')"
        if [ -n "$cn" ] && docker inspect "$cn" >/dev/null 2>&1; then
            printf '%s' "$cn"; return 0
        fi
        if [ -n "$ST_PROJ" ]; then
            cid="$(docker compose -p "$ST_PROJ" -f "$ST_DD/compose.yml" ps -q 2>/dev/null | head -1)"
        else
            cid="$(docker compose -f "$ST_DD/compose.yml" ps -q 2>/dev/null | head -1)"
        fi
        [ -n "$cid" ] && { printf '%s' "$cid"; return 0; }
    fi
    return 1
}

# st_run_row <mode:exec|blockskip> <id> <service> <instance> <container> <type>
#            <scheme> <port> <path> <expect_status> <expect_contains> <gw_port> <level>
# 执行单探针：打终端表格行 + 追加 ST_RES（结果 TSV）；经 ST_ROW_PASS 回传 1/0/S。
st_run_row() {
    local mode="$1"; shift
    local id="$1" service="$2" instance="$3" container="$4" ctype="$5"
    local scheme="$6" port="$7" path="$8" expect_status="$9" expect_contains="${10}"
    local gw_port="${11}" rowlevel="${12}"
    local t0 t1 dur target expect actual="" pass="0" do_probe=1
    t0="$(st_now_ms)"
    [ "$container" = "-" ] && container=""
    [ "$port" = "-" ] && port=""
    [ "$path" = "-" ] && path=""
    [ "$expect_status" = "-" ] && expect_status=""
    [ "$expect_contains" = "-" ] && expect_contains=""
    [ "$gw_port" = "-" ] && gw_port=""

    if [ "$mode" = "blockskip" ]; then
        pass="S"; do_probe=0
        actual="skip：L1 未全绿，L2 整级跳过"
        target="-"; expect="-"
    else
        # 配置校验：http/tcp 必须有整数端口（可见 FAIL，不静默吞掉）
        case "$ctype" in
            http|tcp)
                case "$port" in
                    ''|*[!0-9]*) pass="0"; do_probe=0
                        actual="配置错误：port 缺失或非整数"; target="-"; expect="-" ;;
                esac ;;
        esac
    fi

    if [ "$do_probe" = "1" ]; then
        local gwp="$gw_port"
        if [ "$rowlevel" = "L2" ]; then
            [ -n "$gwp" ] || gwp="${ENV_DEPLOY_WEB_PORT:-${ENV_DEPLOY_LISTEN_PORT:-$port}}"
        fi
        case "$ctype" in
            http) if [ "$rowlevel" = "L1" ]; then target="$scheme://127.0.0.1:$port$path"
                  else target="$scheme://$ST_GWH_URL:$gwp$path"; fi ;;
            tcp)  if [ "$rowlevel" = "L1" ]; then target="tcp://127.0.0.1:$port"
                  else
                      # v27.1 D7（拍板）：L2 tcp 展示目标随执行面——容器可解析时改栈内探测口径
                      local _l2ctr
                      _l2ctr="$(st_resolve_container "$container" "$service" 2>/dev/null || true)"
                      if [ -n "$_l2ctr" ]; then target="docker-exec://$_l2ctr:127.0.0.1:$port"
                      else target="tcp://$ST_GWH_RAW:$gwp"; fi
                  fi ;;
            mcp)  if [ "$rowlevel" = "L1" ]; then target="mcp://127.0.0.1${port:+:$port}$path"
                  else target="mcp://$ST_GWH_URL${gwp:+:$gwp}$path"; fi ;;
        esac
        case "$ctype" in
            http) expect="status=${expect_status:-200}"
                  [ -n "$expect_contains" ] && expect="$expect；contains" ;;
            tcp)  expect="端口可达" ;;
            mcp)  expect="语义探针（SV-3 接入）" ;;
        esac

        local raw rc code body want_s ctr
        case "$ctype" in
            mcp) # 本期桩：语义探针 SV-3 接入，恒 SKIP
                pass="S"; actual="stub（语义探针 SV-3 接入）" ;;
            http)
                if [ "$rowlevel" = "L1" ]; then
                    ctr="$(st_resolve_container "$container" "$service" 2>/dev/null || true)"
                    if [ -n "$ctr" ]; then
                        raw="$(docker exec "$ctr" curl -k -s -w $'\n%{http_code}' --max-time "$ST_TO" "$target" 2>/dev/null)"; rc=$?
                    else
                        raw="$(curl -k -s -w $'\n%{http_code}' --max-time "$ST_TO" "$target" 2>/dev/null)"; rc=$?
                    fi
                else
                    raw="$(curl -k -s -w $'\n%{http_code}' --max-time "$ST_TO" "$target" 2>/dev/null)"; rc=$?
                fi
                code="${raw##*$'\n'}"
                case "$code" in ''|*[!0-9]*) code="" ;; esac
                if [ "$rc" -ne 0 ] && [ -z "$code" ]; then
                    pass="0"; actual="连接失败（curl exit $rc）"
                else
                    want_s="${expect_status:-200}"
                    pass="1"; actual="status=${code:-?}"
                    [ "$code" = "$want_s" ] || pass="0"
                    if [ "$pass" = "1" ] && [ -n "$expect_contains" ]; then
                        body="${raw%$'\n'*}"
                        if printf '%s' "$body" | grep -qF -- "$expect_contains"; then
                            actual="$actual；contains 命中"
                        else
                            pass="0"; actual="$actual；contains 未命中"
                        fi
                    fi
                fi ;;
            tcp)
                if [ "$rowlevel" = "L1" ]; then
                    ctr="$(st_resolve_container "$container" "$service" 2>/dev/null || true)"
                    if [ -n "$ctr" ]; then
                        "${TO_CMD[@]+"${TO_CMD[@]}"}" bash "$ST_TCP_PROBE_SH" "$ctr" "$port"; rc=$?
                    else
                        "${TO_CMD[@]+"${TO_CMD[@]}"}" bash -c "exec 3<>/dev/tcp/127.0.0.1/$port" >/dev/null 2>&1; rc=$?
                    fi
                else
                    # v27.1 D7（拍板）：L2 tcp 改栈内探测——docker exec 服务容器内探自身端口
                    # （magpie hub 3425/3430 expose-only，宿主无监听，宿主 tcp://…:3425 恒失败）；
                    # 容器不可解析时退回宿主网关口探测（保留走 gw 发布面语义方案的兼容路径）。
                    ctr="$(st_resolve_container "$container" "$service" 2>/dev/null || true)"
                    if [ -n "$ctr" ]; then
                        "${TO_CMD[@]+"${TO_CMD[@]}"}" bash "$ST_TCP_PROBE_SH" "$ctr" "$port"; rc=$?
                    else
                        "${TO_CMD[@]+"${TO_CMD[@]}"}" bash -c "exec 3<>/dev/tcp/$ST_GWH_RAW/$gwp" >/dev/null 2>&1; rc=$?
                    fi
                fi
                [ "$rc" -eq 0 ] && { pass="1"; actual="tcp 握手成功"; } \
                    || { pass="0"; actual="tcp 连接失败（exit $rc）"; } ;;
        esac
    fi

    t1="$(st_now_ms)"
    dur=$(( t1 - t0 )); [ "$dur" -lt 0 ] && dur=0
    local label mark
    case "$pass" in
        1) label="PASS"; mark="$ST_C_PASS" ;;
        S) label="SKIP"; mark="$ST_C_SKIP" ;;
        *) label="FAIL"; mark="$ST_C_FAIL" ;;
    esac
    printf '%-38s %-5s %-3s %-44s %-14s %-30s %s%s%s\n' \
        "$(st_trunc "$id" 38)" "$ctype" "$rowlevel" \
        "$(st_trunc "$target" 44)" "$(st_trunc "$expect" 14)" \
        "$(st_trunc "${actual:-}" 30)" "$mark" "$label" "$ST_C_OFF"
    ST_RES="${ST_RES}${id}"$'\t'"${rowlevel}"$'\t'"${service}"$'\t'"${instance}"$'\t'"${ctype}"$'\t'"${target}"$'\t'"${expect}"$'\t'"${actual}"$'\t'"${pass}"$'\t'"${dur}"$'\n'
    ST_ROW_PASS="$pass"
    return 0
}

st_run_all() { # <部署目录> [--level L1|L2|all] [--config <yaml>] [--project <名>] [--service <名>] [--timeout <秒>] [--no-color]
    [ $# -ge 1 ] || { st_usage >&2; return 2; }
    local ddir="" level="all" cfg="" no_color=0
    ST_TO="${ST_TIMEOUT:-10}"
    ST_SVC_FILTER="${ST_SVC_FILTER:-}"
    while [ $# -gt 0 ]; do
        case "$1" in
            --level)   [ $# -ge 2 ] || { st_warn "--level 缺参数"; return 2; }; level="$2"; shift 2 ;;
            --config)  [ $# -ge 2 ] || { st_warn "--config 缺参数"; return 2; }; cfg="$2"; shift 2 ;;
            --project) [ $# -ge 2 ] || { st_warn "--project 缺参数"; return 2; }; ST_PROJ="$2"; shift 2 ;;
            --service) [ $# -ge 2 ] || { st_warn "--service 缺参数"; return 2; }; ST_SVC_FILTER="$2"; shift 2 ;;
            --timeout) [ $# -ge 2 ] || { st_warn "--timeout 缺参数"; return 2; }; ST_TO="$2"; shift 2 ;;
            --no-color) no_color=1; shift ;;
            -h|--help) st_usage; return 0 ;;
            -*) st_warn "未知参数：$1"; st_usage >&2; return 2 ;;
            *) ddir="$1"; shift ;;
        esac
    done
    [ -n "$ddir" ] || { st_warn "缺 <部署目录>"; st_usage >&2; return 2; }
    [ -d "$ddir" ] || { st_warn "部署目录不存在：$ddir"; return 2; }
    case "$level" in L1|L2|all) ;; *) st_warn "--level 仅 L1|L2|all：$level"; return 2 ;; esac
    command -v python3 >/dev/null 2>&1 || { st_warn "缺少 python3"; return 1; }
    ST_PROJ="${ST_PROJ:-}"
    ST_DD="$ddir"
    ST_RES=""
    ST_ROW_PASS="0"
    TO_CMD=()
    command -v timeout >/dev/null 2>&1 && TO_CMD=(timeout "$ST_TO")

    # 着色（stdout 为 TTY 且未 --no-color；NO_COLOR 约定与 dumb 终端不上色）
    ST_C_PASS=""; ST_C_FAIL=""; ST_C_SKIP=""; ST_C_OFF=""
    if [ "$no_color" != "1" ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != "dumb" ]; then
        ST_C_PASS=$'\033[32m'; ST_C_FAIL=$'\033[31m'; ST_C_SKIP=$'\033[33m'; ST_C_OFF=$'\033[0m'
    fi

    # 输入定位（services.yaml > tests.yaml > config.yaml；--config 显式指定优先）
    local input=""
    if [ -n "$cfg" ]; then
        [ -f "$cfg" ] || { st_warn "--config 指定文件不存在：$cfg"; return 2; }
        input="$cfg"
    elif [ -f "$ddir/services.yaml" ]; then input="$ddir/services.yaml"
    elif [ -f "$ddir/tests.yaml" ]; then input="$ddir/tests.yaml"
    elif [ -f "$ddir/config.yaml" ]; then input="$ddir/config.yaml"
    fi

    st_load_env_keys "$ddir"
    # L2 网关寻址（IPv6 字面量 URL 加方括号；/dev/tcp 用裸地址）
    local gwh="${ST_GW_HOST:-${ENV_DEPLOY_LAN_IP:-127.0.0.1}}"
    ST_GWH_RAW="$gwh"
    case "$gwh" in *:*) ST_GWH_URL="[$gwh]" ;; *) ST_GWH_URL="$gwh" ;; esac

    mkdir -p "$ddir/selftest"
    local out_json="$ddir/selftest/results.json"

    # ---- 探针清单解析（python3+PyYAML → TSV；空字段以 "-" 占位防 IFS 吞并）----
    local CASES="" load_rc=0
    if [ -n "$input" ]; then
        CASES="$(python3 - "$ddir" "$input" "${ST_SVC_FILTER:-}" <<'STPY'
import sys
try:
    import yaml
except ImportError:
    sys.stderr.write("[st] 缺少 PyYAML（python3-yaml）——自检输入解析依赖\n")
    sys.exit(1)

ddir, inp = sys.argv[1], sys.argv[2]
svc_filter = sys.argv[3] if len(sys.argv) > 3 else ""

def esc(v):
    s = "-" if v is None or str(v).strip() == "" else str(v)
    return s.replace("\t", " ").replace("\r", " ").replace("\n", " ").strip()

out = []
def emit(cid, service, instance, container, ctype, scheme, port, path,
         expect_status, expect_contains, gw_port, level):
    if svc_filter and service != svc_filter:
        return
    out.append("\t".join(esc(x) for x in
               (cid, service, instance, container, ctype, scheme, port, path,
                expect_status, expect_contains, gw_port, level)))

def emit_test(t, service, instance, container, base, idx):
    if not isinstance(t, dict):
        return
    ctype = str(t.get("type", "http")).strip().lower()
    if ctype not in ("http", "tcp", "mcp"):
        sys.stderr.write("[st] 未知探针类型 %r（忽略该条）\n" % (t.get("type"),))
        return
    tid = str(t.get("id", "")).strip()
    label = tid if tid else "%s.%s[%d]" % (base, ctype, idx)
    lvl = str(t.get("level", "")).strip().upper()
    if lvl not in ("L1", "L2", "BOTH"):
        lvl = "L1" if ctype == "mcp" else "BOTH"
    declared = str(t.get("scheme", "") or "").strip().lower()
    scheme1 = declared or "http"
    scheme2 = str(t.get("gw_scheme", "") or "").strip().lower() \
        or (declared if declared == "https" else "https")
    for lv in (("L1", "L2") if lvl == "BOTH" else (lvl,)):
        emit(label + "@" + lv, service, instance, container, ctype,
             scheme1 if lv == "L1" else scheme2,
             t.get("port", ""),
             t.get("path", "/") if ctype != "tcp" else "",
             t.get("expect_status", 200) if ctype == "http" else "",
             t.get("expect_contains", ""),
             t.get("gw_port", ""),
             lv)

def is_v3(doc):
    try:
        sv = str((doc.get("meta") or {}).get("schema_version", ""))
    except AttributeError:
        return False
    return sv.startswith("3")

try:
    with open(inp, "r", encoding="utf-8") as f:
        doc = yaml.safe_load(f)
except OSError as e:
    sys.stderr.write("[st] 输入读取失败：%s\n" % e); sys.exit(1)
except yaml.YAMLError as e:
    sys.stderr.write("[st] 输入 YAML 解析失败：%s\n" % e); sys.exit(1)

handled = False

# ---- ① services.yaml（SV-3 服务清单输入）----
if isinstance(doc, dict) and isinstance(doc.get("services"), dict):
    handled = True
    for sname in sorted(doc["services"]):
        sdef = doc["services"][sname]
        if not isinstance(sdef, dict):
            continue
        s_container = str(sdef.get("container", "") or "")
        s_tests = sdef.get("tests") if isinstance(sdef.get("tests"), list) else []
        insts = sdef.get("instances") if isinstance(sdef.get("instances"), list) else []
        if insts:
            for idef in insts:
                if not isinstance(idef, dict):
                    continue
                iid = str(idef.get("id", "")).strip() or "main"
                ictr = str(idef.get("container", "") or "") or s_container
                iport = idef.get("port")
                itests = idef.get("tests") if isinstance(idef.get("tests"), list) else []
                all_t = list(itests) + list(s_tests)
                for j, t in enumerate(all_t):
                    t = dict(t) if isinstance(t, dict) else {}
                    if t.get("port") in (None, "") and iport not in (None, ""):
                        t["port"] = iport
                    emit_test(t, str(sname), iid, ictr, "%s/%s" % (sname, iid), j)
        else:
            for j, t in enumerate(s_tests):
                emit_test(t, str(sname), "main", s_container, "%s/main" % sname, j)

# ---- ② tests.yaml（方案 deploy 备选输入）----
if not handled and isinstance(doc, dict) and isinstance(doc.get("tests"), list):
    handled = True
    for j, t in enumerate(doc["tests"]):
        if not isinstance(t, dict):
            continue
        sname = str(t.get("service", "") or "").strip() or "local"
        iid = str(t.get("instance", "") or "").strip() or "-"
        ctr = str(t.get("container", "") or "")
        emit_test(t, sname, iid, ctr, "%s/%s" % (sname, iid), j)

# ---- ③ config.yaml（mcp-gw v3 内嵌 tests + 内置 gateway-healthz）----
if not handled and isinstance(doc, dict) and is_v3(doc):
    handled = True
    cfg = doc.get("config") or {}
    services = cfg.get("services") if isinstance(cfg.get("services"), dict) else {}
    listen = cfg.get("listen") or 8888
    emit_test({"type": "http", "id": "gateway-healthz", "port": listen,
               "path": "/healthz", "expect_status": 200},
              "gateway", "main", "", "gateway/main", 0)
    for sname in sorted(services):
        sdef = services[sname]
        if not isinstance(sdef, dict):
            continue
        s_tests = sdef.get("tests") if isinstance(sdef.get("tests"), list) else []
        insts = sdef.get("instances") if isinstance(sdef.get("instances"), list) else []
        if insts:
            for idef in insts:
                if not isinstance(idef, dict):
                    continue
                iid = str(idef.get("id", "")).strip() or "main"
                ep = idef.get("endpoint") if isinstance(idef.get("endpoint"), dict) else {}
                eport = ep.get("port")
                eroute = str(ep.get("route", "") or "")
                itests = idef.get("tests") if isinstance(idef.get("tests"), list) else []
                all_t = list(itests) + list(s_tests)
                for j, t in enumerate(all_t):
                    t = dict(t) if isinstance(t, dict) else {}
                    if t.get("port") in (None, "") and eport not in (None, ""):
                        t["port"] = eport
                    if t.get("path") in (None, "") and eroute:
                        t["path"] = eroute
                    emit_test(t, str(sname), iid, "", "%s/%s" % (sname, iid), j)
        else:
            for j, t in enumerate(s_tests):
                emit_test(t, str(sname), "main", "", "%s/main" % sname, j)

if not handled:
    sys.stderr.write("[st] 输入文件无可识别的测试结构（%s）\n" % inp)
sys.stdout.write("\n".join(out) + ("\n" if out else ""))
STPY
        )" || load_rc=$?
        [ "$load_rc" -eq 0 ] || { st_warn "探针清单解析失败（$input）"; CASES=""; }
    else
        st_warn "未发现测试输入（services.yaml / tests.yaml / config.yaml 皆缺）：$ddir——写空 results.json"
    fi
    if [ -n "$ST_SVC_FILTER" ] && [ -z "$CASES" ] && [ "$load_rc" -eq 0 ]; then
        st_warn "--service $ST_SVC_FILTER 无匹配用例（服务名核对 services.yaml / config.yaml）"
    fi

    # ---- 执行（L1 → 门控 → L2）----
    printf '%s\n' "==================== 部署自检（st_run_all level=$level）===================="
    printf '%-38s %-5s %-3s %-44s %-14s %-30s %s\n' "ID" "类型" "级别" "目标" "期望" "实际" "结果"
    printf '%s\n' "------------------------------------------------------------------------------------------"
    local total=0 npass=0 nfail=0 nskip=0 l1_fail=0 block_l2=0
    local id service instance container ctype scheme port path expect_status expect_contains gw_port rowlevel
    if [ "$level" != "L2" ]; then
        while IFS=$'\t' read -r id service instance container ctype scheme port path expect_status expect_contains gw_port rowlevel; do
            [ -n "$id" ] || continue
            [ "$rowlevel" = "L1" ] || continue
            st_run_row exec "$id" "$service" "$instance" "$container" "$ctype" "$scheme" "$port" "$path" "$expect_status" "$expect_contains" "$gw_port" "$rowlevel"
            total=$(( total + 1 ))
            case "$ST_ROW_PASS" in
                1) npass=$(( npass + 1 )) ;;
                S) nskip=$(( nskip + 1 )) ;;
                *) nfail=$(( nfail + 1 )); l1_fail=$(( l1_fail + 1 )) ;;
            esac
        done <<< "$CASES"
    fi
    if [ "$level" = "all" ] && [ "$l1_fail" -gt 0 ]; then
        block_l2=1
        st_warn "L1 存在失败（$l1_fail 项），L2 整级跳过（先修复 L1 后复跑）"
    fi
    if [ "$level" != "L1" ]; then
        while IFS=$'\t' read -r id service instance container ctype scheme port path expect_status expect_contains gw_port rowlevel; do
            [ -n "$id" ] || continue
            [ "$rowlevel" = "L2" ] || continue
            if [ "$block_l2" = "1" ]; then
                st_run_row blockskip "$id" "$service" "$instance" "$container" "$ctype" "$scheme" "$port" "$path" "$expect_status" "$expect_contains" "$gw_port" "$rowlevel"
            else
                st_run_row exec "$id" "$service" "$instance" "$container" "$ctype" "$scheme" "$port" "$path" "$expect_status" "$expect_contains" "$gw_port" "$rowlevel"
            fi
            total=$(( total + 1 ))
            case "$ST_ROW_PASS" in
                1) npass=$(( npass + 1 )) ;;
                S) nskip=$(( nskip + 1 )) ;;
                *) nfail=$(( nfail + 1 )) ;;
            esac
        done <<< "$CASES"
    fi

    # ---- results.json 组装（python3 保证 JSON 转义正确；原子写 tmp+replace；
    #      结果 TSV 经 argv 传入——stdin 已被 heredoc 脚本占用，不能走管道；
    #      available-upgrade 标记作为第 4 个 argv 注入，见下方 au_blob 采集）----
    local au_blob="" au_mk="$ddir/available-upgrade.json"
    if [ -f "$au_mk" ]; then
        au_blob="$(python3 - "$au_mk" <<'AUPY' 2>/dev/null || true
import sys, json
try:
    with open(sys.argv[1], encoding="utf-8") as f:
        doc = json.load(f)
except Exception:
    try:
        import yaml
        with open(sys.argv[1], encoding="utf-8") as f:
            doc = yaml.safe_load(f)
    except Exception:
        sys.exit(1)
items = doc if isinstance(doc, list) else [doc]
for it in items:
    if isinstance(it, dict) and (it.get("service") or it.get("new_tag") or it.get("new_digest")):
        print(json.dumps({
            "service": it.get("service") or "",
            "new_tag": it.get("new_tag") or it.get("new_digest") or "",
            "discovered_at": it.get("discovered_at") or "",
        }, ensure_ascii=False))
        break
AUPY
)"
    fi
    python3 - "$out_json" "$level" "$ST_RES" "$au_blob" <<'STJSON'
import json, sys, datetime, os, socket
out_path, level, blob = sys.argv[1], sys.argv[2], sys.argv[3]
au_blob = sys.argv[4] if len(sys.argv) > 4 else ""
rows, flags = [], []
for line in blob.split("\n"):
    line = line.rstrip("\r")
    if not line.strip():
        continue
    p = line.split("\t")
    while len(p) < 10:
        p.append("")
    flags.append(p[8])
    rows.append({
        "id": p[0], "service": p[2], "instance": p[3],
        "type": p[4], "target": p[5], "expect": p[6], "actual": p[7],
        "pass": p[8] == "1", "duration_ms": int(p[9] or 0),
    })
doc = {
    "timestamp": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
    "host": socket.gethostname(),
    "level": level,
    "cases": rows,
    "summary": {
        "total": len(rows),
        "pass": sum(1 for v in flags if v == "1"),
        "fail": sum(1 for v in flags if v == "0"),
        "skip": sum(1 for v in flags if v == "S"),
    },
}
if au_blob:
    try:
        doc["available_upgrade"] = json.loads(au_blob)
    except Exception:
        pass
tmp = out_path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(doc, f, ensure_ascii=False, indent=2)
    f.write("\n")
os.replace(tmp, out_path)
STJSON

    printf '%s\n' "------------------------------------------------------------------------------------------"
    printf '汇总：总 %d ｜ PASS %d ｜ FAIL %d ｜ SKIP %d ｜ level=%s\n' \
        "$total" "$npass" "$nfail" "$nskip" "$level"
    printf '结果文件：%s\n' "$out_json"
    local rc=0
    [ "$load_rc" -ne 0 ] && rc=1
    [ "$nfail" -gt 0 ] && rc=1
    [ "$block_l2" = "1" ] && rc=1
    return "$rc"
}
