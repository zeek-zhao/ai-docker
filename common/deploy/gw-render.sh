#!/usr/bin/env bash
# =============================================================================
# gw-render.sh —— devbox-gw 网关 Caddyfile 渲染器（v23 阶段三 GW-1 · 决议 D3/D4）
# 契约源：docs/tasks/网关化设计决议-20261215.md §4（proxies.yaml schema）、§6（三变体渲染规则）
# 用法：gw-render.sh [--proxies <yaml>] [--out <caddyfile>]
#   --proxies  集中代理清单路径，默认 ${GW_PROXIES:-/opt/devbox/gw/proxies.yaml}
#              （部署目录 proxies.yaml 只读挂载，跨方案全服务条目，决议 D3）
#   --out      渲染产物路径，默认 ${GW_OUT:-/run/devbox-gw/Caddyfile}
# 输入 env（部署 .env / compose 注入；DEPLOY_* → 容器 env 映射接线 <待 installer 实现>）：
#   LAN_IP           必填，LAN 变体站点地址（IPv4/IPv6/主机名）
#   TS_IP            可选；ENABLE_TAILSCALE=1 时必填（TS 100.x 变体站点地址）
#   TS_NAME          可选，TS MagicDNS 短域名（非空时渲染短域名变体组）
#   WEB_PORT         默认 8000（LAN/TS 变体共用端口，决议 D4）
#   ENABLE_TAILSCALE 默认 1；=0 时 TS IP 与短域名两组整组不渲染，仅 LAN 组（决议 D6）
#   ENABLE_X         proxies 条目 feature 门控开关（ENABLE_X 取 env，缺省 0 = 条目不渲染）
#   TLS_CERT/TLS_KEY 自签证书对路径，默认 /var/lib/devbox/tls/{cert,key}.pem
#                    （TLS=1 自签段沿用现行 Caddyfile 口径：
#                     solutions/devbox-ssh/config/vpn/Caddyfile v21-M3 固定证书文件指令）
#   GW_VALIDATE      默认 1；=0 跳过 caddy validate（离线测试缝；caddy 不在 PATH 时自动跳过）
# 行为：python3 读 proxies[] 条目（name/port/feature(always|ENABLE_X)/scheme/skip 注记）
#   → skip 注记条目整条剔除 → feature 开关过滤 → 条目×{LAN_IP, TS_IP, TS 短域名} 展开
#   单 Caddy 多站点块 → 原子写（tmp+mv，渲染失败保留上一版产物）；caddy 在 PATH 时
#   caddy validate 复核。每条目生成一个 handle_path /proxies/<name>/* 块反代
#   127.0.0.1:<port>（sidecar 模式网关与上游同 netns 走回环；standalone 分支以注释
#   内联保留，按部署 .env 替换上游地址）。
# /selftest 自检状态页路由（v24 SV-2 · 决议 B）：每个站点块 route 内、proxies 之前
#   渲染 handle /selftest/* → file_server（root=${ST_SERVE_ROOT:-/opt/devbox/gw/selftest}，
#   compose 只读挂载部署目录 selftest/；install 首轮自检写入 results.json 与 index.html）；
#   /selftest 无斜杠 308 跳 /selftest/；最小配置（退出码 3）同样保留该路由。
# 退出码：0 成功；1 其他错误（PyYAML 缺失 / caddy validate 不通过）；
#   2 配置缺失（LAN_IP 空 / proxies.yaml 缺失或 schema 违规 / TS=1 而 TS_IP 空）；
#   3 渲染空（全条目被开关关闭——stderr 告警，仍写最小 Caddyfile 保持监听）。
# 依赖：bash、python3 + PyYAML（与 installer 问卷校验同依赖）；caddy 可选。
# =============================================================================
set -u

# GW-6 运行期事实源：ts-entry 在 tailscale up 后将真实节点 FQDN 落
# /run/devbox-gw/ts-facts（KEY=VAL 行）；存在则以其覆盖 TS_NAME env
# （安装期派生值可能缺节点名前缀，运行期以 Self.DNSName 为准）。
if [ -r /run/devbox-gw/ts-facts ]; then
  . /run/devbox-gw/ts-facts
  export TS_NAME
fi

usage() {
  sed -n '3,9p' "$0" | sed 's/^# //; s/^#//'
}

PROXIES="${GW_PROXIES:-/opt/devbox/gw/proxies.yaml}"
OUT="${GW_OUT:-/run/devbox-gw/Caddyfile}"
while [ $# -gt 0 ]; do
  case "$1" in
    --proxies)
      [ $# -ge 2 ] || { echo "[gw-render] --proxies 缺参数" >&2; exit 2; }
      PROXIES="$2"; shift 2 ;;
    --out)
      [ $# -ge 2 ] || { echo "[gw-render] --out 缺参数" >&2; exit 2; }
      OUT="$2"; shift 2 ;;
    --once) shift ;;   # GW-2 契约兼容：gw-entrypoint.sh 首渲染以 --once 调用（幂等 no-op，GW-6 核销修正——
                       # 旧版参数解析器不识别 --once 会 rc2 退出，首渲染永远走失败分支）
    -h|--help) usage; exit 0 ;;
    *) echo "[gw-render] 未知参数：$1（--help 看用法）" >&2; exit 2 ;;
  esac
done

# env 归一（python 子进程经环境读取，默认值在此处导出）
WEB_PORT="${WEB_PORT:-8000}"
ENABLE_TAILSCALE="${ENABLE_TAILSCALE:-1}"
TLS_CERT="${TLS_CERT:-/var/lib/devbox/tls/cert.pem}"
TLS_KEY="${TLS_KEY:-/var/lib/devbox/tls/key.pem}"
export WEB_PORT ENABLE_TAILSCALE TLS_CERT TLS_KEY LAN_IP TS_IP TS_NAME

# ---- 配置完整性校验（exit 2 = 配置缺失）----
[ -n "${LAN_IP:-}" ] || { echo "[gw-render] LAN_IP 必填（LAN 变体站点地址）" >&2; exit 2; }
case "$WEB_PORT" in
  ''|*[!0-9]*) echo "[gw-render] WEB_PORT 非法（须 1-65535 整数）：$WEB_PORT" >&2; exit 2 ;;
esac
[ "$WEB_PORT" -ge 1 ] && [ "$WEB_PORT" -le 65535 ] || { echo "[gw-render] WEB_PORT 越界：$WEB_PORT" >&2; exit 2; }
[ -e "$PROXIES" ] || { echo "[gw-render] proxies 清单缺失：$PROXIES" >&2; exit 2; }
  # （存在但不可读——目录/权限——不在此硬失败：python 侧读取失败兜底写最小配置，v28-F6）
ts_enabled=0
case "${ENABLE_TAILSCALE,,}" in
  1|true|yes) ts_enabled=1 ;;
esac
if [ "$ts_enabled" = "1" ] && [ -z "${TS_IP:-}" ]; then
  echo "[gw-render] ENABLE_TAILSCALE=1 时 TS_IP 必填（TS 变体站点地址；如无 TS 请置 ENABLE_TAILSCALE=0）" >&2
  exit 2
fi
command -v python3 >/dev/null 2>&1 || { echo "[gw-render] 缺少 python3" >&2; exit 1; }
command -v caddy >/dev/null 2>&1 || echo "[gw-render] 提示：caddy 不在 PATH，跳过 validate" >&2

mkdir -p "$(dirname "$OUT")"
TMP="${OUT}.tmp.$$"
trap 'rm -f "$TMP"' EXIT

python3 - "$PROXIES" "$OUT" <<'PY' > "$TMP"
import os, re, sys, datetime

def die(code, msg):
    sys.stderr.write("[gw-render] " + msg + "\n")
    sys.exit(code)

try:
    import yaml
except ImportError:
    die(1, "缺少 PyYAML（python3-yaml）——gw-render 渲染依赖，与 installer 问卷校验同依赖")

src_path, out_path = sys.argv[1], sys.argv[2]
read_err = ""

try:
    with open(src_path, "r", encoding="utf-8") as f:
        doc = yaml.safe_load(f)
except OSError as e:
    # 读取失败（目录/权限等）：不再硬失败——写最小 Caddyfile 兜底（exit 3），
    # 保持 /healthz、/selftest 存活，gw-reload 守护在清单恢复后补渲染（v28-F6）。
    read_err = str(e)
    doc = {"proxies": []}
except yaml.YAMLError as e:
    die(2, "proxies.yaml 解析失败（YAML 语法）：%s" % e)

if not isinstance(doc, dict) or "proxies" not in doc:
    die(2, "proxies.yaml 缺少顶层 proxies 键（schema 见 docs/tasks/网关化设计决议-20261215.md §4）")
entries_raw = doc["proxies"]
if not isinstance(entries_raw, list):
    die(2, "proxies 顶层必须是列表")

lan_ip = (os.environ.get("LAN_IP") or "").strip()
ts_ip = (os.environ.get("TS_IP") or "").strip()
ts_name = (os.environ.get("TS_NAME") or "").strip()
# GW-6 真机批次：default_sni（全局段）——IP 字面量 URL 不发 SNI，需固定兜底名使命中证书池。
#   派生序：GW_DEFAULT_SNI env > TS_NAME > LAN_IP（三者均在自签 cert SAN 内）。
gw_default_sni = (os.environ.get("GW_DEFAULT_SNI") or "").strip() or ts_name or lan_ip
web_port = (os.environ.get("WEB_PORT") or "8000").strip()
ts_on = (os.environ.get("ENABLE_TAILSCALE") or "1").strip().lower() in ("1", "true", "yes")
tls_cert = os.environ.get("TLS_CERT") or "/var/lib/devbox/tls/cert.pem"
tls_key = os.environ.get("TLS_KEY") or "/var/lib/devbox/tls/key.pem"
st_serve_root = os.environ.get("ST_SERVE_ROOT") or "/opt/devbox/gw/selftest"

if not re.fullmatch(r"[0-9]+", web_port) or not (1 <= int(web_port) <= 65535):
    die(2, "WEB_PORT 非法（须 1-65535）：%r" % web_port)
web_port = int(web_port)
if not lan_ip:
    die(2, "LAN_IP 必填")
if ts_on and not ts_ip:
    die(2, "ENABLE_TAILSCALE=1 时 TS_IP 必填（或置 ENABLE_TAILSCALE=0）")
if ts_name and not re.fullmatch(r"[a-z0-9][a-z0-9.-]*", ts_name):
    die(2, "TS_NAME 非法（MagicDNS 短名，小写字母/数字/点/连字符）：%r" % ts_name)

def host(s):
    """IPv6 字面量加方括号（Caddy 站点地址语法）。"""
    return "[%s]" % s if ":" in s else s

NAME_RE = re.compile(r"[a-z0-9][a-z0-9-]*")
FEAT_RE = re.compile(r"ENABLE_[A-Z0-9_]+")

def note_line(s):
    """note 注记压成单行注释安全文本。"""
    return re.sub(r"[\s#]+", " ", str(s)).strip() if s is not None else ""

# 条目校验 + skip 注记剔除 + feature 开关过滤（ENABLE_X 取 env，缺省 0）
rendered = []
for i, e in enumerate(entries_raw, 1):
    if not isinstance(e, dict):
        die(2, "proxies[%d] 非映射（schema 违规）" % i)
    name = str(e.get("name", "")).strip()
    if not NAME_RE.fullmatch(name):
        die(2, "proxies[%d].name 非法（小写字母/数字/连字符）：%r" % (i, name))
    port = e.get("port")
    if isinstance(port, bool) or not isinstance(port, int) or not (1 <= port <= 65535):
        die(2, "proxies[%d].port 非法（1-65535 整数）：%r" % (i, port))
    scheme = str(e.get("scheme", "http")).strip().lower()
    if scheme not in ("http", "https"):
        die(2, "proxies[%d].scheme 非法（http|https）：%r" % (i, scheme))
    feat = str(e.get("feature", "always")).strip()
    if feat != "always" and not FEAT_RE.fullmatch(feat):
        die(2, "proxies[%d].feature 非法（always|ENABLE_X）：%r" % (i, feat))
    if str(e.get("skip", "")).strip().lower() in ("1", "true", "yes"):
        continue  # skip 注记：整条剔除，恒不渲染
    if feat != "always":
        gate = (os.environ.get(feat) or "0").strip().lower()
        if gate not in ("1", "true", "yes"):
            continue  # feature 开关关闭：该条目全变体不渲染（决议 D3/D6）
    upstream = str(e.get("upstream") or "127.0.0.1").strip()
    host_header = str(e.get("host_header") or "").strip()
    catch_all = str(e.get("catch_all") or "").strip().lower() in ("1", "true", "yes")
    auth = str(e.get("auth") or "").strip().lower()
    if auth not in ("", "key"):
        die(2, "proxies[%d].auth 非法（空|key）：%r" % (i, auth))
    if auth == "key" and not (os.environ.get("GATEWAY_KEYS") or "").strip():
        die(2, "proxies[%d].auth=key 但 env GATEWAY_KEYS 为空（Bearer 门无密钥）" % i)
    rendered.append({"name": name, "port": port, "scheme": scheme,
                     "feature": feat, "note": note_line(e.get("note")),
                     "upstream": upstream, "host_header": host_header,
                     "catch_all": catch_all, "auth": auth})

def _emit_upstream(L, e, ups, indent):
    # GW-6 真机核销：上游寻址/鉴权/Host 改写渲染——upstream 字段缺省 127.0.0.1
    # （sidecar 同 netns 回环口径不变）；standalone 网关自持 netns，填上游容器名
    # （docker 网络名解析，决议 D7）。auth=key 渲染 Bearer 门（GATEWAY_KEYS 白名单）。
    m = "\t" * indent
    if e["auth"] == "key":
        keys = [k.strip() for k in (os.environ.get("GATEWAY_KEYS") or "").replace(",", " ").split() if k.strip()]
        pat = "^Bearer (%s)$" % "|".join(re.escape(k) for k in keys)
        L.append('%s@unauth_%s not header_regexp Authorization "%s"' % (m, e["name"], pat))
        L.append("%srespond @unauth_%s 401" % (m, e["name"]))
    if e["scheme"] == "https":
        # scheme=https：上游自身 TLS 终结，跳过自签上游证书校验（proxies.yaml 模板口径）
        L.append("%sreverse_proxy https://%s {" % (m, ups))
        L.append("%s\ttransport http {" % m)
        L.append("%s\t\ttls_insecure_skip_verify" % m)
        L.append("%s\t}" % m)
        if e["host_header"]:
            L.append("%s\theader_up Host %s" % (m, e["host_header"]))
        L.append("%s}" % m)
    elif e["host_header"]:
        L.append("%sreverse_proxy %s {" % (m, ups))
        L.append("%s\theader_up Host %s" % (m, e["host_header"]))
        L.append("%s}" % m)
    else:
        L.append("%sreverse_proxy %s" % (m, ups))


def site_block(title, addr, tls_note):
    L = []
    L.append("# ===== %s =====" % title)
    L.append("%s {" % addr)
    L.append("\t# TLS=1 自签段沿用现行 Caddyfile 口径（%s）" % tls_note)
    L.append("\ttls %s %s" % (tls_cert, tls_key))
    L.append("\tencode zstd gzip")
    L.append("\troute {")
    # /selftest 自检状态页（v24 SV-2 · 决议 B）：静态服务部署目录 selftest/
    # （results.json + index.html，compose 只读挂载；install 首轮自检写入）。
    # 置于 proxies 之前：状态页路由优先于反代条目。
    L.append("\t\tredir /selftest /selftest/ 308")
    L.append("\t\thandle /selftest/* {")
    L.append("\t\t\turi strip_prefix /selftest")
    L.append("\t\t\tfile_server {")
    L.append("\t\t\t\troot %s" % st_serve_root)
    L.append("\t\t\t\tindex index.html")
    L.append("\t\t\t}")
    L.append("\t\t}")
    help_user = (os.environ.get("HELP_USER") or "").strip()
    help_hash = (os.environ.get("HELP_HASH") or "").strip()
    # /healthz 健康面（GW-6 真机批次补齐）：svc status 双检与 compose healthcheck 的依赖面；
    #   容器内自探无上游依赖，supervisor 存活即 200。置于 proxies 之前（优先于反代条目）。
    L.append("\t\t# /healthz 健康面（svc status / compose healthcheck 依赖，GW-6 补齐）")
    L.append("\t\thandle /healthz {")
    L.append("\t\t\trespond \"ok\" 200")
    L.append("\t\t}")
    if help_user and help_hash:
        # GW-6 真机核销：/help 帮助页——HELP_USER/HELP_HASH(bcrypt) basic_auth 门
        # + /srv/help 静态目录（magpie-gw 栈 compose 只读挂载，旧栈生成物沿用）
        L.append("\t\t# /help 帮助页（basic_auth 门 + /srv/help 静态，GW-6 核销）")
        L.append("\t\thandle_path /help/* {")
        L.append("\t\t\tbasic_auth {")
        L.append("\t\t\t\t%s %s" % (help_user, help_hash))
        L.append("\t\t\t}")
        L.append("\t\t\troot * /srv/help")
        L.append("\t\t\tfile_server")
        L.append("\t\t}")
    for e in rendered:
        note = ("；%s" % e["note"]) if e["note"] else ""
        ups = "%s:%d" % (e["upstream"], e["port"])
        auth_note = "；auth=key(Bearer 门)" if e["auth"] == "key" else ""
        L.append("\t\t# %s -> %s（feature=%s%s%s）" % (e["name"], ups, e["feature"], auth_note, note))
        L.append("\t\thandle_path /proxies/%s/* {" % e["name"])
        _emit_upstream(L, e, ups, 3)
        L.append("\t\t}")
        if e["catch_all"]:
            # GW-6 真机核销：catch-all 兜底（根路径直达上游；magpie 面板 303 探针口径）
            L.append("\t\t# %s catch-all 兜底（根路径直达上游）" % e["name"])
            L.append("\t\thandle {")
            _emit_upstream(L, e, ups, 3)
            L.append("\t\t}")
    L.append("\t\t# 兜底：未命中任何 handle 的请求 404（沿用现行 Caddyfile 口径）")
    L.append("\t\trespond 404")
    L.append("\t}")
    L.append("}")
    L.append("")
    return L

ts_tls_note = ("TS 变体证书策略（tailscale cert）<待核对>，暂沿用同一自签段"
               "（文件指令对任意 host 生效）")
now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
head = [
    "# =============================================================================",
    "# Caddyfile（gw-render 生成产物）—— DO NOT EDIT：改 proxies.yaml 或开关 env 后",
    "# 由 gw-reload 重渲染；手工改动将被下次渲染覆盖（决议 D3 单一事实源）。",
    "# generated: %s（gw-render · 决议 D4 三变体渲染）" % now,
    "# source: %s" % src_path,
    "# entries: %d/%d 条（feature/skip 过滤后）" % (len(rendered), len(entries_raw)),
    "# =============================================================================",
    "{",
    "\t# admin 端点仅本机回环：gw-reload 执行 caddy reload 依赖",
    "# \t（区别于现行 v21 站点级 Caddyfile 的 admin off——网关形态需 reload 生效链）",
    "\tadmin localhost:2019",
    "# GW-6 真机批次补齐：IP 字面量 URL（https://<LAN_IP>:8000）不发送 SNI，缺 default_sni 时",
    "# \t证书池按名查找落空 → tlsv1 alert internal error。优先 TS_NAME（DNS 名，cert SAN 必含），",
    "# \tTS=0 时回落 LAN_IP（cert SAN IP:LAN_IP）。GW_DEFAULT_SNI 允许 env 覆盖（不设则按上述派生）。",
    "\tdefault_sni %s" % gw_default_sni,
    "}",
    "",
]

if not rendered:
    # 渲染空（exit 3）：告警但写最小 Caddyfile，保持 LAN 监听与 admin 端点存活
    if read_err:
        sys.stderr.write("[gw-render] 警告：proxies.yaml 读取失败（%s）——"
                         "写最小 Caddyfile 兜底（/healthz、/selftest 存活；清单恢复后 gw-reload 补渲染，退出码 3）\n"
                         % read_err)
    else:
        sys.stderr.write("[gw-render] 警告：proxies 条目全部被 feature 开关/skip 关闭，"
                         "写最小 Caddyfile（退出码 3）\n")
    body = [
        "# 最小配置：全条目被开关关闭，仅保留 LAN 监听兜底 404",
        "%s {" % ("https://%s:%d" % (host(lan_ip), web_port)),
        "\ttls %s %s" % (tls_cert, tls_key),
        "\troute {",
        "\t\t# /selftest 自检状态页（v24 SV-2 · 决议 B）：最小配置下仍保持可用",
        "\t\tredir /selftest /selftest/ 308",
        "\t\thandle /selftest/* {",
        "\t\t\turi strip_prefix /selftest",
        "\t\t\tfile_server {",
        "\t\t\t\troot %s" % st_serve_root,
        "\t\t\t\tindex index.html",
        "\t\t\t}",
        "\t\t}",
        "\t\t# /healthz 健康面（svc status / compose healthcheck 依赖，GW-6 补齐）",
        "\t\thandle /healthz {",
        "\t\t\trespond \"ok\" 200",
        "\t\t}",
        "\t\trespond 404",
        "\t}",
        "}",
    ]
    sys.stdout.write("\n".join(head + body) + "\n")
    sys.exit(3)

groups = [site_block("变体组 1/3 LAN 入口（LAN/TS 变体共用 %d 端口，决议 D4）" % web_port,
                     "https://%s:%d" % (host(lan_ip), web_port),
                     "solutions/devbox-ssh/config/vpn/Caddyfile v21-M3 自签固定证书，文件指令对任意 IP 生效")]
if ts_on:
    groups.append(site_block("变体组 2/3 TS IP 入口", "https://%s:%d" % (host(ts_ip), web_port),
                             ts_tls_note))
    if ts_name:
        groups.append(site_block("变体组 3/3 TS 短域名入口（MagicDNS）",
                                 "https://%s:%d" % (host(ts_name), web_port), ts_tls_note))

sys.stdout.write("\n".join(head + [ln for g in groups for ln in g]) + "\n")
sys.stderr.write("[gw-render] 渲染 %d/%d 条 → %s（变体组：%s）\n" % (
    len(rendered), len(entries_raw), out_path,
    "LAN" + ("+TSIP" if ts_on else "") + ("+TSNAME" if ts_on and ts_name else "")))
sys.exit(0)
PY
rc=$?
case "$rc" in
  0|3) mv -f "$TMP" "$OUT" ;;
  *) rm -f "$TMP"; exit "$rc" ;;
esac

# caddy validate 复核（caddy 在 PATH 且未被 GW_VALIDATE=0 关闭时）
if [ "${GW_VALIDATE:-1}" != "0" ] && command -v caddy >/dev/null 2>&1; then
  if ! caddy validate --config "$OUT" >/dev/null 2>&1; then
    echo "[gw-render] caddy validate 不通过：产物保留于 $OUT 供排查" >&2
    exit 1
  fi
fi
exit "$rc"
