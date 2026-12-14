#!/usr/bin/env bash
# =============================================================================
# fetch-config.sh —— 从备份仓拉取 mcp-suite 三层配置最新快照（v1.0 · 2026-12-12）
# 快照链 = backup 仓 mcp/RSZ-<主机短名>-<YYYYMMDD-HHMM>.yaml（backup-config.sh 生成）
# 用法：
#   fetch-config.sh                     # 取备份仓 mcp/ 下最新 RSZ-*.yaml
#   fetch-config.sh --host <短名>       # 只在该主机短名的快照里取最新
#   fetch-config.sh --file <本地yaml>   # 使用本地既有文件（离线/演练）
# 产出：deploy/config-from-backup.yaml（本地私有 600；仅是候选，须 validate 通过才可部署）
# Token 来源：GH_TOKEN 环境变量 > .mcp-suite.local 的 GH_TOKEN_FILE；仓库 = BACKUP_REPO
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${HERE}/deploy/config-from-backup.yaml"
HOST_FILTER=""
if [ "${1:-}" = "--file" ]; then
  [ -n "${2:-}" ] && [ -f "$2" ] || { echo "用法: fetch-config.sh --file <本地yaml>" >&2; exit 1; }
  mkdir -p "$(dirname "$OUT")" && cp "$2" "$OUT" && chmod 600 "$OUT"
  echo "[fetch] 已使用本地文件 → $OUT"; exit 0
fi
while [ $# -gt 0 ]; do case "$1" in
  --host) HOST_FILTER="$2"; shift 2;;
  *) echo "未知参数 $1" >&2; exit 1;;
esac; done

LOCALS="${HERE}/.mcp-suite.local"
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [ -z "$TOKEN" ] && [ -f "$LOCALS" ]; then
  TF=$(grep -E '^GH_TOKEN_FILE=' "$LOCALS" 2>/dev/null | cut -d= -f2- || true)
  [ -n "$TF" ] && [ -f "$TF" ] && TOKEN=$(cat "$TF")
fi
[ -n "$TOKEN" ] || { echo "[FATAL] 缺少备份仓 token（GH_TOKEN / .mcp-suite.local:GH_TOKEN_FILE）" >&2; exit 1; }
REPO=$(grep -E '^BACKUP_REPO=' "$LOCALS" 2>/dev/null | cut -d= -f2- || true)
REPO="${REPO:-zeek-zhao/backup}"
DIR_IN_REPO="mcp"

LIST=$(curl -sf -H "Authorization: Bearer $TOKEN" "https://api.github.com/repos/${REPO}/contents/${DIR_IN_REPO}") \
  || { echo "[FATAL] 备份仓目录读取失败（${REPO}/${DIR_IN_REPO}）" >&2; exit 1; }
PAT='RSZ-'
[ -n "$HOST_FILTER" ] && PAT="RSZ-${HOST_FILTER}-"
LATEST=$(echo "$LIST" | grep -o '"name": *"'"${PAT}"'[^"]*\.yaml"' | sed 's/"name": *"//; s/"//' | sort | tail -1)
[ -n "$LATEST" ] || { echo "[FATAL] 备份仓中未找到 ${PAT}*.yaml 快照" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
curl -sf -H "Authorization: Bearer $TOKEN" \
  "https://api.github.com/repos/${REPO}/contents/${DIR_IN_REPO}/${LATEST}" \
  | python3 -c 'import json,sys,base64; d=json.load(sys.stdin); sys.stdout.write(base64.b64decode(d["content"]).decode("utf-8"))' \
  > "$OUT.tmp" || { echo "[FATAL] 快照内容下载失败（$LATEST）" >&2; exit 1; }
mv "$OUT.tmp" "$OUT" && chmod 600 "$OUT"
echo "[fetch] 最新快照 $LATEST → $OUT（$(wc -l < "$OUT") 行；使用前须 validate-config.sh 校验通过）"
