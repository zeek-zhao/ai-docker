#!/usr/bin/env bash
# =============================================================================
# gen-help.sh —— 从唯一配置源生成 /help 静态页（v1.0 · 2026-12-12）
# 输入：deploy/config-from-backup.yaml（唯一源本地副本；fetch-config.sh 产出）
# 输出：deploy/generated/help.html（Caddy 静态服务：/srv/help/index.html）
# 内容：常用直达（access 段三地址 for 循环）+ 服务入口（services 段）+ curl 示例
# 用法: gen-help.sh [--config <yaml>]（默认 deploy/config-from-backup.yaml）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
CFG="${2:-deploy/config-from-backup.yaml}"
[ "${1:-}" = "--config" ] && CFG="${2:-$CFG}"
[ -f "$CFG" ] || { echo "[FATAL] 缺少 $CFG（先跑 tools/fetch-config.sh）" >&2; exit 1; }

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

TS4="$(cfg_get ts_ipv4 access)"; TSN="$(cfg_get ts_name access)"; LAN="$(cfg_get lan access)"
PANEL="$(cfg_get panel_ts_ipv4 services)"; GW="$(cfg_get gateway_v1 services)"; MCP="$(cfg_get mcp_hub services)"
USAGE_KEY="$(cfg_get gateway_key_usage credentials)"

[ -n "$TS4" ] && [ -n "$LAN" ] || { echo "[FATAL] 配置缺 access 段（先 validate）" >&2; exit 1; }

# ── 常用直达（for 循环：名称|地址，条目增删只改备份配置，脚本自动跟随）─────────
LINKS_HTML=""
i=0
while IFS='|' read -r n u; do
  [ -n "$n" ] || continue
  i=$((i+1))
  LINKS_HTML+="            <li><b>${n}</b>：<code>$(printf '%s' "$u" | esc_html)</code> <a href=\"$(printf '%s' "$u" | esc_html)\">打开 ↗</a></li>\n"
done <<EOF
IP 直连|${TS4}
主机地址|${LAN}
域名地址|${TSN}
EOF

mkdir -p deploy/generated
cat > deploy/generated/help.html <<HTML
<!DOCTYPE html><html lang="zh"><head><meta charset="utf-8"><title>magpie-gw 使用说明</title>
<style>body{font-family:system-ui;max-width:860px;margin:40px auto;padding:0 20px;line-height:1.8}
code{background:#f4f4f4;padding:2px 6px;border-radius:4px}pre{background:#f4f4f4;padding:12px;border-radius:6px;overflow:auto}
.meta{color:#888;font-size:13px}</style></head><body>
<h1>magpie-gw 使用说明</h1>
<p class="meta">本页由唯一配置源自动生成（tools/gen-help.sh · $(date +%F)）——地址/服务变更只需更新备份配置后重跑。</p>
<h2>1. 常用直达（${i} 条）</h2>
<ul>
${LINKS_HTML}        </ul>
<h2>2. 服务入口</h2>
<ul>
            <li><b>控制台面板</b>：<code>$(printf '%s' "$PANEL" | esc_html)</code></li>
            <li><b>OpenAI 兼容网关</b>：<code>$(printf '%s' "$GW" | esc_html)</code></li>
            <li><b>MCP hub</b>：<code>$(printf '%s' "$MCP" | esc_html)</code></li>
        </ul>
<h2>3. 模型调用示例（Bearer 用 usage 网关 Key）</h2>
<pre>curl -sk -H 'Authorization: Bearer &lt;usage_key&gt;' ${TS4}/v1/models

curl -sk -X POST ${TS4}/v1/chat/completions \\
  -H 'Authorization: Bearer &lt;usage_key&gt;' -H 'Content-Type: application/json' \\
  -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"hi"}]}'</pre>
<h2>4. 本页访问控制</h2>
<p>/help 含面板 Key 等敏感信息，已启用 HTTP Basic 密码门（密码见备份配置 <code>credentials.help_password</code>，唯一来源）。</p>
<p><a href="/">← 打开控制台面板</a></p>
</body></html>
HTML
chmod 644 deploy/generated/help.html
echo "[gen-help] 已生成 deploy/generated/help.html（常用直达 ${i} 条；来源 $CFG）"
