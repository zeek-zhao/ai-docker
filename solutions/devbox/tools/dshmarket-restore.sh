#!/usr/bin/env bash
# dshmarket-restore —— 从 gist 还原 dsh-market 数据（TD-012/T17.6）
# 用法：tools/dshmarket-restore.sh [--gist USER/GIST_ID] [--no-restart]
# 环境变量：DSH_MARKET_GIST（默认 zeek-zhao/d827b23db474d5e355fb1f36320ce59d，.env 可覆盖）
# 行为：拉 gist 内 dsh-market 备份（tar.gz）→ 还原 ~/.dsh/profiles/web/.dsh-market/ → 提示重启 dsh。
set -eu
GIST="${DSH_MARKET_GIST:-zeek-zhao/d827b23db474d5e355fb1f36320ce59d}"
RESTART=1
while [ $# -gt 0 ]; do
  case "$1" in
    --gist) GIST="$2"; shift 2;;
    --no-restart) RESTART=0; shift;;
    *) echo "未知参数 $1"; exit 1;;
  esac
done
# gist id 形态兼容：纯 id 或 user/id
GID="${GIST##*/}"
API="https://api.github.com/gists/$GID"
GH_AUTH=""
[ -n "${GH_TOKEN:-}" ] && GH_AUTH="Authorization: Bearer ${GH_TOKEN}"

# 1) 列 gist 文件找 .tar.gz（raw_url）
TMP=$(mktemp /tmp/dshm-restore.XXXXXX)
FOUND=""
for RAW in $(curl -s ${GH_AUTH:+-H "$GH_AUTH"} "$API" | jq -r '.files[]?.raw_url // empty'); do
  curl -sL ${GH_AUTH:+-H "$GH_AUTH"} "$RAW" -o "$TMP"
  if file "$TMP" 2>/dev/null | grep -qi gzip || tar -tzf "$TMP" >/dev/null 2>&1; then
    FOUND="$RAW"; break
  fi
done
[ -n "$FOUND" ] || { echo "gist $GID 中未找到 tar.gz 备份"; rm -f "$TMP"; exit 1; }
echo "[dshmarket-restore] 备份源：$FOUND"

# 2) 还原到 web profile 的 .dsh-market/
DEST="$HOME/.dsh/profiles/web/.dsh-market"
mkdir -p "$(dirname "$DEST")"
tar -xzf "$TMP" -C "$(dirname "$DEST")" && echo "[dshmarket-restore] 已还原至 $DEST"
rm -f "$TMP"

# 3) 所有权与提示
[ "$(id -u)" = "0" ] && chown -R dev:dev "$(dirname "$DEST")" 2>/dev/null || true
if [ "$RESTART" = 1 ]; then
  echo "[dshmarket-restore] 提示：重启容器或重登 DSH Web 后市场数据生效（dsh web 由 entrypoint 托管）"
fi
echo "[dshmarket-restore] 完成"
