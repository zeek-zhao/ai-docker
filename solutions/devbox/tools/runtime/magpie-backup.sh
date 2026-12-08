#!/usr/bin/env bash
# magpie-backup —— 打包并加密上传 Magpie 配置到备份仓（M18/T18.5 补齐备份闭环）
# 用法：tools/magpie-backup.sh [--repo OWNER/REPO] [--path magpie]
# 环境变量：MAGPIE_BACKUP_REPO（默认 zeek-zhao/backup）、MAGPIE_BACKUP_PASSPHRASE（默认 GITHUB_TOKEN）、GH_TOKEN
# 行为：tar ~/.config/magpie 核心文件 → openssl aes-256-cbc+pbkdf2 口令加密 → PUT backup 仓 magpie/（与 magpie-restore.sh 对称）
set -eu
REPO="${MAGPIE_BACKUP_REPO:-zeek-zhao/backup}"
DIRPATH="magpie"
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="$2"; shift 2;;
    --path) DIRPATH="$2"; shift 2;;
    *) echo "未知参数 $1"; exit 1;;
  esac
done
[ -n "${GH_TOKEN:-}" ] || { echo "错误：需要 GH_TOKEN 环境变量"; exit 1; }
PHRASE="$(printenv MAGPIE_BACKUP_PASSPHRASE 2>/dev/null || true)"; PHRASE="${PHRASE:-GITHUB_TOKEN}"
# v18 P1（RF-006 E4）：magpie 0.1.59xx 卷布局再变——state 文件全在卷根 $DATA，
# 插件目录为 $DATA/plugins（旧 $DATA/.config/magpie 已不存在，硬编码路径致 B6.3 失败）。
DATA="${MAGPIE_DATA_DIR:-/mnt/magpie-data}"
[ -d "$DATA" ] || { echo "未找到 $DATA（magpie 容器卷未挂载？）"; exit 1; }

# 1) 打包核心配置（state 文件在卷根 $DATA，插件在 $DATA/plugins）
STAMP=$(date +%Y%m%d-%H%M%S)
TMP=$(mktemp /tmp/magpie-backup.XXXXXX)
tar -czf "$TMP" -C "$DATA" \
  --exclude='*.lock' --exclude='icons' \
  plugins.yml plugins.json gateway.json cli-identity.json caller-keys.json \
  settings.json stash.json auto-backups plugins/package.json plugins/bun.lock \
  2>/dev/null || true
[ -s "$TMP" ] || { echo "打包为空"; rm -f "$TMP"; exit 1; }

# 2) 口令加密（与 restore 对称：openssl aes-256-cbc+pbkdf2）
printf '%s' "$PHRASE" | openssl enc -aes-256-cbc -pbkdf2 -salt -a -pass stdin -in "$TMP" -out "$TMP.enc"
NAME="magpie-backup-${STAMP}.tar.gz.enc"
B64=$(base64 -w0 "$TMP.enc")

# 3) PUT contents API（jq 构造 payload，容器无 python3）
PAYLOAD=$(mktemp /tmp/mb-payload.XXXXXX)
jq -n --arg m "backup(devbox): magpie ${STAMP}" --arg c "$B64" '{message: $m, content: $c}' > "$PAYLOAD"
HTTP=$(curl -s -o /tmp/mb-resp.json -w "%{http_code}" -X PUT \
  -H "Authorization: Bearer ${GH_TOKEN}" -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/${REPO}/contents/${DIRPATH}/${NAME}" \
  --data-binary @"$PAYLOAD")
rm -f "$TMP" "$TMP.enc" "$PAYLOAD" /tmp/mb-resp.json
if [ "$HTTP" = "201" ]; then
  echo "[magpie-backup] 完成 → $REPO/$DIRPATH/$NAME（口令见 .env MAGPIE_BACKUP_PASSPHRASE；还原用 tools/runtime/magpie-restore.sh）"
else
  echo "[magpie-backup] 上传失败 HTTP $HTTP"; exit 1
fi
