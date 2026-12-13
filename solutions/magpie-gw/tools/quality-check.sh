#!/usr/bin/env bash
# =============================================================================
# quality-check.sh —— magpie-gw 逐服务质检（v20-P4 · 2026-12-13 批示②）
# 读 config.yaml services[].test 逐条执行（bash -c），结果生成
# ${MAGPIE_GEN_DIR:-WORK根/generated}/quality-report.html，并同步 stdout 摘要。
# 退出码：全 PASS=0；有 FAIL=1（仅作信号，不中断调用方）。
# =============================================================================
set -uo pipefail
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for _c in "$SELF/../common" "$SELF/../../common" /kit/common; do
  [ -f "$_c/config-lib.sh" ] && source "$_c/config-lib.sh" && break
done
type cfg_resolve >/dev/null 2>&1 || { echo "[FATAL] config-lib.sh 不可用（common/ 未随镜像/目录就位）" >&2; exit 1; }
CFG="$(cfg_resolve 2>/dev/null)" || { echo "[FATAL] 未找到 config.yaml（先完成 install/迁移）" >&2; exit 1; }
GEN_DIR="${MAGPIE_GEN_DIR:-$(dirname "$CFG")/generated}"; mkdir -p "$GEN_DIR"
OUT="$GEN_DIR/quality-report.html"
NOW="$(date '+%F %T')"
esc_html() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }
SVC_RAW="$(awk '/^services:/{f=1;next} /^[^ #]/{f=0} f' "$CFG")"
PASS=0; FAIL=0; SKIP=0; ROWS=""
while IFS= read -r -d $'\x01' blk; do
  [ -n "$blk" ] || continue
  sid="$(grep -oE '^  - id:.*' <<<"$blk" | head -1 | sed -E 's/^  - id:[[:space:]]*//; s/"//g')"
  [ -n "$sid" ] || continue
  stest="$(awk -F'test:' '/test:/{print $2; exit}' <<<"$blk" | sed -E 's/^[[:space:]]*//; s/^"//; s/"$//')"
  sdesc="$(awk -F'desc:' '/desc:/{print $2; exit}' <<<"$blk" | sed -E 's/^[[:space:]]*//; s/^"//; s/"$//')"
  if [ -z "$stest" ]; then
    SKIP=$((SKIP+1)); ROWS+="<tr><td><b>${sid}</b></td><td style=\"color:#888\">SKIP</td><td>${sdesc}</td><td>-</td></tr>"$'\n'
    echo "[check] $sid SKIP（无 test）"
    continue
  fi
  if out="$(bash -c "$stest" 2>&1)"; then
    st=PASS; col="#0a7d32"; PASS=$((PASS+1))
  else
    st=FAIL; col="#c0392b"; FAIL=$((FAIL+1))
  fi
  out_esc="$(printf '%s' "$out" | head -c 240 | esc_html)"
  t_esc="$(printf '%s' "$stest" | esc_html)"
  ROWS+="<tr><td><b>${sid}</b></td><td style=\"color:${col}\"><b>${st}</b></td><td>${sdesc}</td><td><code>${t_esc}</code><br><small>${out_esc}</small></td></tr>"$'\n'
  echo "[check] $sid $st"
done < <(printf '%s' "$SVC_RAW" | awk -v RS='  - id:' 'NR>1{printf "  - id:%s\x01", $0}')
{
  echo '<!DOCTYPE html><html lang="zh"><head><meta charset="utf-8"><title>magpie-gw 质检报告</title>'
  echo '<style>body{font-family:system-ui;max-width:960px;margin:40px auto;padding:0 20px;line-height:1.7}'
  echo 'table{border-collapse:collapse;width:100%}td,th{border:1px solid #ddd;padding:8px;text-align:left;vertical-align:top}'
  echo 'code{background:#f4f4f4;padding:1px 5px;border-radius:4px;font-size:.92em}small{color:#666}</style></head><body>'
  echo "<h1>magpie-gw 逐服务质检报告</h1><p>生成时间：${NOW} · 来源：<code>$(printf '%s' "$CFG" | esc_html)</code></p>"
  echo "<p><b>PASS=${PASS}</b> · FAIL=${FAIL} · SKIP=${SKIP}</p>"
  echo '<table><tr><th>服务</th><th>结果</th><th>说明</th><th>test / 输出摘要</th></tr>'
  printf '%s' "$ROWS"
  echo '</table><p><a href="./index.html">← 返回帮助页</a></p></body></html>'
} > "$OUT"
echo "[quality] PASS=${PASS} FAIL=${FAIL} SKIP=${SKIP} → $OUT"
[ "$FAIL" -eq 0 ]