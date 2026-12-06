#!/usr/bin/env bash
# 代码目录：solutions/devbox/tools/
# 分支：deploy/workbuddy
# magpie-restore —— 从 backup 仓还原 Magpie 配置（TD-012/T17.5）
# 前提：备份由 magpie auto-backups 自动生成并加密上传至 backup 仓 magpie/ 目录（本工程只管还原）。
# 用法：tools/magpie-restore.sh [--repo OWNER/REPO] [--path magpie] [--file <密文名>] [--no-restart]
# 环境变量：MAGPIE_BACKUP_REPO（默认 zeek-zhao/backup）、MAGPIE_BACKUP_PASSPHRASE（默认 GITHUB_TOKEN，.env 可覆盖）
# 行为：GH API 列 magpie/ 目录 → 取最新 .enc/.age 密文（openssl aes-256-cbc+pbkdf2） → age -d 口令解密 → 按清单还原 ~/.config/magpie/ → 重启 magpie。
set -eu
REPO="${MAGPIE_BACKUP_REPO:-zeek-zhao/backup}"
DIRPATH="magpie"
FILE=""
RESTART=1
GH_TOKEN_ENV="${GH_TOKEN:-}"
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="$2"; shift 2;;
    --path) DIRPATH="$2"; shift 2;;
    --file) FILE="$2"; shift 2;;
    --no-restart) RESTART=0; shift;;
    *) echo "未知参数 $1"; exit 1;;
  esac
done
[ -n "$GH_TOKEN_ENV" ] || { echo "错误：需要 GH_TOKEN 环境变量（backup 为私有仓库）"; exit 1; }
PHRASE="${MAGPIE_BACKUP_PASSPHRASE:-GITHUB_TOKEN}"
API="https://api.github.com/repos/$REPO/contents/$DIRPATH"

# 1) 列目录取最新密文
if [ -z "$FILE" ]; then
  FILE=$(curl -s -H "Authorization: Bearer $GH_TOKEN_ENV" "$API" \
    | jq -r '[.[] | select(.name | endswith(".age") or endswith(".enc"))] | sort_by(.name) | last | .name // empty')
  [ -n "$FILE" ] || { echo "backup 仓 $REPO/$DIRPATH 下无 .age 密文"; exit 1; }
fi
echo "[magpie-restore] 还原密文：$FILE"

# 2) 下载（download_url 匿名不可达 private 仓 → 走 API blob base64）
B64=$(curl -s -H "Authorization: Bearer $GH_TOKEN_ENV" \
  "https://api.github.com/repos/$REPO/contents/$DIRPATH/$FILE" | jq -r '.content // empty' | tr -d '\n')
[ -n "$B64" ] || { echo "下载失败：$DIRPATH/$FILE"; exit 1; }
TMP=$(mktemp /tmp/magpie-restore.XXXXXX)
printf '%s' "$B64" | base64 -d > "$TMP.age"

# 3) 口令解密（openssl aes-256-cbc + pbkdf2，与 magpie auto-backups 加密形态一致）
mv "$TMP.age" "$TMP.enc"
if ! printf '%s' "$PHRASE" | openssl enc -d -aes-256-cbc -pbkdf2 -a -pass stdin -in "$TMP.enc" -out "$TMP" 2>/dev/null; then
  echo "解密失败：口令不匹配或密文损坏（MAGPIE_BACKUP_PASSPHRASE）"; rm -f "$TMP" "$TMP.enc"; exit 1
fi

# 4) 还原（密文=tar.gz，内含 ~/.config/magpie 相对结构）
CFG="${MAGPIE_CFG_DIR:-/home/dev/.config/magpie}" # 固定 dev 家（root 执行脚本时 $HOME=/root 会错位）
mkdir -p "$CFG"
tar -xzf "$TMP" -C "$CFG" && echo "[magpie-restore] 已解包至 $CFG"
rm -f "$TMP" "$TMP.age"

# 5) 重启 magpie 使配置生效
if [ "$RESTART" = 1 ]; then
  pkill -f "[m]agpie web" 2>/dev/null || true
  sleep 1
  chown -R dev:dev "$CFG" 2>/dev/null || true
  # 以 dev 身份重启（与 entrypoint 启动形态一致，日志/进程归属 dev）
  runuser -u dev -- bash -c '
    _mweb="${MAGPIE_WEB_KEY:-}"; [ -z "$_mweb" ] && [ -s /var/lib/devbox/magpie-web-key ] && _mweb="$(cat /var/lib/devbox/magpie-web-key)"
    _mgw="${MAGPIE_GATEWAY_KEY:-}"; [ -z "$_mgw" ] && [ -s /var/lib/devbox/magpie-gateway-key ] && _mgw="$(cat /var/lib/devbox/magpie-gateway-key)"
    MAGPIE_WEB_KEY="$_mweb" \
    MAGPIE_TRUST_PROXY=1 MAGPIE_WEB_URL="${MAGPIE_WEB_URL:-http://127.0.0.1:8080/magpie/}" \
    MAGPIE_GATEWAY_KEY="$_mgw" \
    NODE_EXTRA_CA_CERTS="${NODE_EXTRA_CA_CERTS:-/etc/ssl/certs/ca-certificates.crt}" \
    nohup magpie web --addr 127.0.0.1:3430 --no-open >> /tmp/magpie-web.log 2>&1 &'
  echo "[magpie-restore] magpie 已重启（dev 身份，日志 /tmp/magpie-web.log）"
fi
echo "[magpie-restore] 完成"
