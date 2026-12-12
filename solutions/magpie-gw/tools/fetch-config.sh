#!/usr/bin/env bash
# =============================================================================
# fetch-config.sh —— 从备份仓拉取 magpie-gw 唯一配置源到本地（v1.0 · 2026-12-12）
# 唯一源 = backup 仓 magpie-gw/RSZ-ED-SVR146-<stamp>.yaml（访问信息全量备份）
# 产出：deploy/config-from-backup.yaml（本地私有 600；消费方 gen-help/verify/redeploy 只读它）
# 用法：
#   fetch-config.sh                    # 从备份仓拉最新一份
#   fetch-config.sh --file <本地yaml>  # 使用本地既有备份文件（离线/演练）
# Token 来源（与 make-backup.sh 一致）：GH_TOKEN 环境变量 > deploy/backup.env > ~/.config/magpie-gw/backup.token
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=deploy/config-from-backup.yaml
REPO="${BACKUP_REPO:-zeek-zhao/backup}"
DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-magpie-gw}"

if [ "${1:-}" = "--file" ]; then
  [ -n "${2:-}" ] && [ -f "$2" ] || { echo "用法: fetch-config.sh --file <本地yaml>" >&2; exit 1; }
  mkdir -p deploy && cp "$2" "$OUT" && chmod 600 "$OUT"
  echo "[fetch] 已使用本地备份文件 → $OUT"
  exit 0
fi

TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
[ -n "$TOKEN" ] || [ -f deploy/backup.env ] && TOKEN="${TOKEN:-$(grep -E '^GH_TOKEN=' deploy/backup.env 2>/dev/null | cut -d= -f2-)}"
[ -n "$TOKEN" ] || [ -f "$HOME/.config/magpie-gw/backup.token" ] && TOKEN="${TOKEN:-$(cat "$HOME/.config/magpie-gw/backup.token")}"
[ -n "$TOKEN" ] || { echo "[FATAL] 缺少备份仓 token（GH_TOKEN / deploy/backup.env / ~/.config/magpie-gw/backup.token）" >&2; exit 1; }

# 列出备份目录，取 RSZ-* 时间戳最大的一份
LIST=$(curl -sf -H "Authorization: Bearer $TOKEN" \
  "https://api.github.com/repos/${REPO}/contents/${DIR_IN_REPO}") \
  || { echo "[FATAL] 备份仓目录读取失败（${REPO}/${DIR_IN_REPO}）" >&2; exit 1; }
LATEST=$(echo "$LIST" | grep -o '"name": *"RSZ-[^"]*\.yaml"' | sed 's/"name": *"//; s/"//' | sort | tail -1)
[ -n "$LATEST" ] || { echo "[FATAL] 备份仓中未找到 RSZ-*.yaml 快照" >&2; exit 1; }

curl -sf -H "Authorization: Bearer $TOKEN" \
  "https://api.github.com/repos/${REPO}/contents/${DIR_IN_REPO}/${LATEST}" \
  | python3 -c 'import json,sys,base64; d=json.load(sys.stdin); sys.stdout.write(base64.b64decode(d["content"]).decode("utf-8"))' \
  > "$OUT.tmp" || { echo "[FATAL] 快照内容下载失败（$LATEST）" >&2; exit 1; }

mkdir -p deploy && mv "$OUT.tmp" "$OUT" && chmod 600 "$OUT"
echo "[fetch] 最新快照 $LATEST → $OUT（$(wc -l < "$OUT") 行）"
