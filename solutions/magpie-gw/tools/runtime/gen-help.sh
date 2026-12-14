#!/usr/bin/env bash
# =============================================================================
# gen-help.sh —— 从唯一配置源生成 /help 静态页（v2 · v20-P3 备份优化方案一/二）
# 输入：deploy/config.yaml（v20-P2 一份化软链入口；v4/v5 服务清单式）
# 输出：${MAGPIE_GEN_DIR:-WORK/generated}/index.html（Caddy 静态服务：/srv/help/index.html；v20-P4 generated 归 WORK 根）
# 结构：常用直达（access 三地址 for 循环）+ 服务清单（services 条目 for 循环渲染：
#       三入口 URL + 凭证正下方含用途注释 + 测试方法）+ curl 示例 + 自检速查
# 用法: gen-help.sh [--config <yaml>]（默认 deploy/config.yaml——v20-P2 一份化软链入口）
# =============================================================================
set -euo pipefail
cd "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/../.."   # 脚本自定位方案根（调用方 cwd 无关）
# v20-P3⑤（2026-12-13 批示）：/help 生成与备份下载彻底解耦——只读本地配置，
# 缺失时渲染骨架占位页并正常退出（不再自动 fetch、不再 FATAL）。
CFG="${2:-}"
[ "${1:-}" = "--config" ] && CFG="${2:-$CFG}"
if [ -z "$CFG" ]; then
  # shellcheck disable=SC1091
  _SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for _c in "$_SD/../../../common/config-lib.sh" "$_SD/../../../../common/config-lib.sh" /kit/common/config-lib.sh; do
    [ -f "$_c" ] && { # shellcheck disable=SC1090
      source "$_c"; break; }
  done
  type cfg_resolve >/dev/null 2>&1 && CFG="$(cfg_resolve || true)" || true
fi
CFG="${CFG:-deploy/config.yaml}"
if [ ! -f "$CFG" ]; then
  echo "[gen-help] WARN: 尚无 $CFG（fetch-config.sh 或 install 生成后重跑本脚本）——渲染骨架占位页"
  mkdir -p "${MAGPIE_GEN_DIR:-/tmp/magpie-gw-gen}"
  printf '<!DOCTYPE html><html lang="zh"><meta charset="utf-8"><title>magpie-gw</title><body><h1>magpie-gw</h1><p>帮助页尚未生成：config.yaml 就绪后重跑 install（升级模式）自动生成。</p></body></html>\n' > "${GEN_DIR}/help.html"
  chmod 644 "${MAGPIE_GEN_DIR:-/tmp/magpie-gw-gen}/help.html"
  exit 0
fi

cfg_get() { # <key> <section>
  local key="$1" sec="$2" cur="" val=""
  while IFS= read -r line; do
    line="${line%%#*}"; line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^([A-Za-z0-9]+):[[:space:]]*$ ]]; then cur="${BASH_REMATCH[1]}"; continue; fi
    if [ "$cur" = "$sec" ] && [[ "$line" =~ ^[[:space:]]+${key}:[[:space:]]*\"?([^\"#]*) ]]; then
      val="${BASH_REMATCH[1]}"; val="${val% }"; echo "$val"; return
    fi
  done < "$CFG"
}
esc_html() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }

GEN_DIR="${MAGPIE_GEN_DIR:-}"   # v20-P4：generated 归 WORK 根
[ -n "$GEN_DIR" ] || { _cr="$(cfg_resolve 2>/dev/null || true)"; [ -n "$_cr" ] && GEN_DIR="$(dirname "$_cr")/generated"; }
[ -n "$GEN_DIR" ] || GEN_DIR="deploy/generated"   # --config 模式（未 source config-lib，cfg_resolve 不存在）：方案根 deploy/generated（compose HELP_MOUNT 口径）
mkdir -p "$GEN_DIR"
TS4="$(cfg_get ts_ipv4 access)"; TSN="$(cfg_get ts_name access)"; LAN="$(cfg_get lan access)"
USAGE_KEY="$(cfg_get gateway_key_usage credentials)"
HUSER="$(cfg_get help_user credentials)"; [ -n "$HUSER" ] || HUSER=help

[ -n "$LAN" ] || { echo "[WARN] 配置缺 access.lan —— 页面入口将以占位渲染（首次部署后回填）" >&2; }
# v20-P4：TS IPv4 允许为空（首部署尚未回填）——占位渲染，不 FATAL（用户批示：校验放宽）

# ── 常用直达（for 循环：名称|地址）─────────────────────────────────────────
LINKS_HTML=""
i=0
while IFS='|' read -r n u; do
  [ -n "$n" ] || continue
  i=$((i+1))
  LINKS_HTML+="            <li><b>${n}</b>：<a href=\"$(printf '%s' "$u" | esc_html)\"><code>$(printf '%s' "$u" | esc_html)</code></a></li>"$'\n'
done <<EOF
IP 直连|${TS4}
主机地址|${LAN}
域名地址|${TSN}
EOF

# ── 服务清单（v4 结构：条目 for 循环；url_*/credentials/test 渲染进帮助页）───
SVCS_HTML=""
TESTS_HTML=""
N=0
SVC_RAW="$(awk '/^services:/{f=1;next} /^[^ #]/{f=0} f' "$CFG")"
while IFS= read -r -d $'\x01' blk; do
  [ -n "$blk" ] || continue
  N=$((N+1))
  sid=$(grep -oE '^  - id:.*' <<<"$blk" | head -1 | sed -E 's/^  - id:[[:space:]]*//; s/"//g')
  sdesc=$(awk -F'desc:' '/desc:/{print $2; exit}' <<<"$blk" | sed -E 's/^[[:space:]]*//; s/[[:space:]]*$//; s/^"//; s/"$//')
  stest=$(awk -F'test:' '/test:/{print $2; exit}' <<<"$blk" | sed -E 's/^[[:space:]]*//; s/^"//; s/"$//')
  SVC_HTML=""
  while IFS= read -r uline; do
    [[ "$uline" =~ url_ ]] || continue
    uk="${uline%%:*}"; uk="${uk##* }"
    uv=$(sed -E "s/^[[:space:]]+${uk}:[[:space:]]*\"//; s/\"[[:space:]]*$//" <<<"$uline")
    [ -n "$uv" ] || continue
    case "$uk" in
      url_ts_name) un="TS 域名";; url_ts_ipv4) un="TS IPv4";; url_lan) un="局域网";; *) un="$uk";;
    esac
    SVC_HTML+="                <li><b>${un}</b>：<a href=\"$(printf '%s' "$uv" | esc_html)\"><code>$(printf '%s' "$uv" | esc_html)</code></a></li>"$'\n'
  done <<<"$blk"
  CRED_HTML=""
  while IFS= read -r cline; do
    [[ "$cline" =~ ^[[:space:]]+-\ [a-z_]+: ]] || continue
    cn="$(sed -E 's/^[[:space:]]+-\ ([a-z_]+):.*/\1/' <<<"$cline")"
    cv="$(sed -E 's/^[[:space:]]+-\ [a-z_]+:[[:space:]]*"?//; s/"?[[:space:]]*#.*$//; s/[[:space:]]*$//' <<<"$cline")"
    cwhere="$(sed -nE 's/^.*#[[:space:]]*//p' <<<"$cline")"
    [ -n "$cv" ] || continue
    CRED_HTML+="                <li><code>$(printf '%s' "$cv" | esc_html)</code> —— ${cwhere:-$(printf '%s' "$cn" | esc_html)}</li>"$'\n'
  done <<<"$blk"
  [ -n "$stest" ] && TESTS_HTML+="            <li><b>${sid}</b>：$(printf '%s' "$stest" | esc_html)</li>"$'\n'
  SVC_HTML+="            <li style=\"list-style:none;margin-top:6px\"><b>凭证</b>：
              <ul>
${CRED_HTML}              </ul>
            </li>"
  SVCS_HTML+="        <li style=\"margin:14px 0\">
          <b>${N}. ${sid}</b> —— ${sdesc}
          <ul>
${SVC_HTML}
          </ul>
        </li>"
done < <(printf '%s' "$SVC_RAW" | awk -v RS='  - id:' 'NR>1{printf "  - id:%s\x01", $0}')

mkdir -p "$GEN_DIR"
cat > "${GEN_DIR}/help.html" <<HTML
<!DOCTYPE html><html lang="zh"><head><meta charset="utf-8"><title>magpie-gw 使用说明</title>
<style>body{font-family:system-ui;max-width:900px;margin:40px auto;padding:0 20px;line-height:1.8}
code{background:#f4f4f4;padding:2px 6px;border-radius:4px}pre{background:#f4f4f4;padding:12px;border-radius:6px;overflow:auto}
.meta{color:#888;font-size:13px}ul ul{margin:4px 0}</style></head><body>
<h1>magpie-gw 使用说明</h1>
<p class="meta">本页由唯一配置源自动生成（tools/runtime/gen-help.sh v2 · $(date +%F)）——地址/服务/凭证变更只需更新备份配置后重跑。</p>
<h2>1. 常用直达（${i} 条）</h2>
<ul>
${LINKS_HTML}        </ul>
<h2>2. 服务清单（${N} 个服务）</h2>
<ul>
${SVCS_HTML}
        </ul>
<h2>3. 模型调用示例（Bearer 用 usage 网关 Key）</h2>
<pre>curl -sk -H 'Authorization: Bearer &lt;usage_key&gt;' ${TS4}/v1/models

curl -sk -X POST ${TS4}/v1/chat/completions \\
  -H 'Authorization: Bearer &lt;usage_key&gt;' -H 'Content-Type: application/json' \\
  -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"hi"}]}'</pre>
<h2>4. 服务自检速查</h2>
<ul>
${TESTS_HTML}        </ul>
<h2>5. 本页访问控制</h2>
<p>/help 含面板 Key 等敏感信息，已启用 HTTP Basic 认证（账号 <code>${HUSER}</code> / 密码即本页登录密码；登录对与唯一来源见备份配置 <code>credentials.help_password</code> 与 <code>usage.help_login</code>，复查⑥）。</p>
<p><a href="/">← 打开控制台面板</a></p>
<p style="color:#b45309;margin-top:14px">⚠ 局域网入口（主机IP:8000）当前宿主防火墙未对外放行（仅宿主本机可用）；外部访问请使用「TS 域名」或「TS IPv4」入口。</p></body></html>
HTML
chmod 644 "${GEN_DIR}/help.html"   # 与写入目录 GEN_DIR 同源（原 /work/generated 默认与 GEN_DIR 探测不一致，宿主裸跑 chmod 必挂）
echo "[gen-help] 已生成 ${GEN_DIR}/help.html（常用直达 ${i} 条；服务清单 ${N} 个；来源 $CFG）"
