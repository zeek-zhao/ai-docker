#!/usr/bin/env bash
# dshmarket-restore —— 从 gist 还原 dsh-market profile 备份（TD-012/T17.6）
# 用法：tools/dshmarket-restore.sh [--gist USER/GIST_ID] [--no-restart]
# 环境变量：DSH_MARKET_GIST（默认 zeek-zhao/d827b23db474d5e355fb1f36320ce59d，.env 可覆盖）
#           DSH_PROFILE_ROOT（默认 /home/dev/.dsh/profiles）
# 备份格式：dsh-profile-backup JSON（files[].path 相对 profile 根，lines[] 即文件内容，profile 字段定根目录）
set -eu
GIST="${DSH_MARKET_GIST:-zeek-zhao/d827b23db474d5e355fb1f36320ce59d}"
while [ $# -gt 0 ]; do
  case "$1" in
    --gist) GIST="$2"; shift 2;;
    --no-restart) shift;;
    *) echo "未知参数 $1"; exit 1;;
  esac
done
GID="${GIST##*/}"
API="https://api.github.com/gists/$GID"
GH_AUTH=""
[ -n "${GH_TOKEN:-}" ] && GH_AUTH="Authorization: Bearer ${GH_TOKEN}"

# 1) 取 gist 内 JSON 备份
META=$(curl -s ${GH_AUTH:+-H "$GH_AUTH"} "$API")
FN=$(printf '%s' "$META" | jq -r '[.files[] | select(.type | contains("json"))][0].filename // empty')
[ -n "$FN" ] || { echo "gist $GID 中未找到 JSON 备份文件"; exit 1; }
RAW=$(printf '%s' "$META" | jq -r --arg f "$FN" '.files[$f].raw_url')
TMP=$(mktemp /tmp/dshm-restore.XXXXXX)
curl -sL ${GH_AUTH:+-H "$GH_AUTH"} "$RAW" -o "$TMP"
jq -e . "$TMP" >/dev/null 2>&1 || { echo "下载内容非合法 JSON"; rm -f "$TMP"; exit 1; }
echo "[dshmarket-restore] 备份源：$FN（$(wc -c < "$TMP") bytes）"

# 2) 展开 files[]：path 相对 profile 根，lines[] join 成文件内容
PROFILE=$(jq -r '.profile // "web"' "$TMP")
ROOT="${DSH_PROFILE_ROOT:-/home/dev/.dsh/profiles}/$PROFILE"
COUNT=$(jq -r '.files | length' "$TMP")
i=0
while [ "$i" -lt "$COUNT" ]; do
  P=$(jq -r ".files[$i].path // empty" "$TMP")
  L=$(jq -r ".files[$i].lines | length" "$TMP")
  if [ -n "$P" ] && [ "$L" -gt 0 ] 2>/dev/null; then
    case "$P" in *..*) echo "[dshmarket-restore] 拒绝越权路径 $P"; i=$((i + 1)); continue;; esac
    DEST_F="$ROOT/$P"
    mkdir -p "$(dirname "$DEST_F")"
    jq -r ".files[$i].lines | join(\"\n\")" "$TMP" > "$DEST_F"
    echo "[dshmarket-restore] 还原 $P → $DEST_F（$L 行）"
  fi
  i=$((i + 1))
done
[ "$(id -u)" = "0" ] && chown -R dev:dev "${ROOT%/*}/$PROFILE" 2>/dev/null || true
rm -f "$TMP"
echo "[dshmarket-restore] 完成（profile=$PROFILE，共 $COUNT 项）；重登 DSH Web 后市场数据生效"
