#!/usr/bin/env bash
# credential-patrol.sh — KEY-02 凭证轮换巡检提醒清单（只读，不自动轮换）
#
# 口径：轮换周期三档制 docs/19-Key统一管理规范.md §8.2（2026-12-14 拍板）：
#   档① SSH/密码类 90 天；档② API key 类（GH/TS 等）180 天；档③ 会话类随登出轮换（无固定周期）；
#   三档未单列类目维持原建议 180 天。
#
# 输入：make-credential 同构 yaml（credentials.<名> 嵌套块）；每项可选 meta 键：
#   rotate_interval_days: <N>   显式周期天数（最高优先）
#   tier: 1|2|3                 档位（无 interval 时按档映射 90/180/NOFIXED）
#   last_rotated: YYYY-MM-DD    上次轮换日期（缺→UNKNOWN 缺登记，列入提醒）
#   三者均缺→按名称启发式分档：
#     *authkey*/*session*/*dsh* → 档③ NOFIXED；
#     *ssh*/*passwd*/*password*/*pwd*/*web_key*/*secret*/*root* → 档① 90d；
#     其余含 *token*/*api*/*pat*/*key* → 档② 180d；兜底 180d。
#
# 输出格式（可断言）：
#   OVERDUE|<名>|周期<N>d|上次轮换<date>|应轮换<date>|已超期<N>d
#   DUE_SOON|<名>|周期<N>d|上次轮换<date>|应轮换<date>|剩<N>d
#   OK|<名>|周期<N>d|上次轮换<date>|应轮换<date>|剩<N>d
#   UNKNOWN|<名>|缺登记(...)
#   NOFIXED|<名>|三档制③会话类/revoke-制: 随登出轮换, 不设固定周期
#   末行：汇总: OVERDUE=n DUE_SOON=n OK=n UNKNOWN=n NOFIXED=n
#   DUE_SOON 阈值 30 天（DUE_SOON_DAYS）。
#
# 用法：credential-patrol.sh --file <credentials.yaml> [--date YYYY-MM-DD(默认今天, 供离线/回放)]
# 安全：只读 meta 键，绝不读取/输出任何凭证值；零网络调用，可离线运行。
set -euo pipefail
DUE_SOON_DAYS=30

usage() { echo "用法: $0 --file <credentials.yaml> [--date YYYY-MM-DD]" >&2; exit 64; }

FILE=""
TODAY="$(date +%F)"
while [ $# -gt 0 ]; do
  case $1 in
    --file) FILE=${2:?--file 需要参数}; shift 2 ;;
    --date) TODAY=${2:?--date 需要参数}; shift 2 ;;
    *) usage ;;
  esac
done
if [ -z "$FILE" ] || [ ! -f "$FILE" ]; then
  echo "FATAL: 凭证清单文件不存在: ${FILE:-<空>}" >&2
  exit 66
fi

# 解析 credentials 嵌套块 → 行: name<TAB>interval<TAB>tier<TAB>last_rotated
ROWS="$(awk -v OFS='\037' '
  /^credentials:/ { inb=1; next }
  inb && /^[^[:space:]#]/ { inb=0 }
  inb && /^  [^[:space:]#]/ {
    n=$0; sub(/:.*/,"",n); sub(/^  /,"",n)
    sub(/^["'\'']*/,"",n); sub(/["'\'']*$/,"",n)
    if (n != "") { cur=n; iv[cur]=""; ti[cur]=""; lr[cur]=""; ord[++k]=cur }
    next
  }
  inb && /^    / && cur != "" {
    if (match($0, /rotate_interval_days:[[:space:]]*[0-9]+/)) { iv[cur]=substr($0,RSTART,RLENGTH); sub(/^[^0-9]*/,"",iv[cur]) }
    if (match($0, /tier:[[:space:]]*[0-9]+/))                 { ti[cur]=substr($0,RSTART,RLENGTH); sub(/^[^0-9]*/,"",ti[cur]) }
    if (match($0, /last_rotated:[[:space:]]*[0-9]{4}-[0-9]{2}-[0-9]{2}/)) { lr[cur]=substr($0,RSTART,RLENGTH); sub(/.*[[:space:]]/,"",lr[cur]) }
  }
  END { for (i=1; i<=k; i++) print ord[i], iv[ord[i]], ti[ord[i]], lr[ord[i]] }
' "$FILE")"

# period_for <名> <tier> <interval> → 天数 | NOFIXED
period_for() {
  local n=$1 t=$2 iv=$3
  if [ -n "$iv" ]; then echo "$iv"; return; fi
  case $t in
    1) echo 90; return ;;
    2) echo 180; return ;;
    3) echo NOFIXED; return ;;
  esac
  case $n in
    *authkey*|*session*|*dsh*) echo NOFIXED ;;
    *ssh*|*passwd*|*password*|*pwd*|*web_key*|*secret*|*root*) echo 90 ;;
    *token*|*api*|*pat*|*key*) echo 180 ;;
    *) echo 180 ;;
  esac
}
ep() { date -d "$1" +%s; }

echo "# 凭证轮换提醒清单（只读巡检，不自动轮换） 生成日期: $TODAY 数据源: $FILE"
echo "# 口径: 轮换周期三档制 docs/19-Key统一管理规范.md §8.2（档①SSH/密码类90d 档②API key类180d 档③会话类随登出; 未单列180d）; DUE_SOON阈值${DUE_SOON_DAYS}d"

OV=0; DS=0; OK=0; UN=0; NF=0
while IFS=$'\037' read -r name iv tier last; do
  [ -n "$name" ] || continue
  p="$(period_for "$name" "$tier" "$iv")"
  if [ "$p" = "NOFIXED" ]; then
    echo "NOFIXED|$name|三档制③会话类/revoke-制: 随登出轮换, 不设固定周期"
    NF=$((NF+1)); continue
  fi
  if [ -z "$last" ]; then
    echo "UNKNOWN|$name|缺登记(last_rotated/rotate_interval_days)——请补登记后重巡"
    UN=$((UN+1)); continue
  fi
  due="$(date -d "$last + $p days" +%F)"
  left=$(( ( "$(ep "$due")" - "$(ep "$TODAY")" ) / 86400 ))
  base="$name|周期${p}d|上次轮换$last|应轮换$due"
  if [ "$left" -lt 0 ]; then
    echo "OVERDUE|$base|已超期$(( -left ))d"; OV=$((OV+1))
  elif [ "$left" -le "$DUE_SOON_DAYS" ]; then
    echo "DUE_SOON|$base|剩${left}d"; DS=$((DS+1))
  else
    echo "OK|$base|剩${left}d"; OK=$((OK+1))
  fi
done <<< "$ROWS"

echo "---"
echo "汇总: OVERDUE=$OV DUE_SOON=$DS OK=$OK UNKNOWN=$UN NOFIXED=$NF"
