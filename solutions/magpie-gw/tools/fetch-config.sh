#!/usr/bin/env bash
# =============================================================================
# fetch-config.sh —— 从备份仓拉取 magpie-gw 唯一配置源（v2 · 2026-12-12 批示）
# 用法：
#   fetch-config.sh                    # 主机短名 + 最新时间戳快照
#   fetch-config.sh <文件名>           # 按指定文件名下载（如 RSZ-ED-SVR146-20261212-1833.yaml）
#   fetch-config.sh --file <本地yaml>  # 使用本地既有备份文件（离线/演练）
# env 可覆盖：BACKUP_REPO / BACKUP_BRANCH / BACKUP_DIR_IN_REPO / HOST_SHORT_NAME
# Token：GH_TOKEN > GITHUB_TOKEN > deploy/gw-deploy.env > ~/.config/magpie-gw/backup.token
# 行为约定：无参且找不到匹配快照 → 打印候选清单并退出（不猜测、不误下载）
# =============================================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# backup-lib 三级定位：部署目录（tools/../common，kit 复制形态/容器内 install 调用）
# → 仓内（tools/../../../common）→ kit 镜像 /kit/common（.214 首跑教训：只写仓内相对路径在宿主部署目录必挂）
_LIB=""
for _c in "$SCRIPT_DIR/../common/backup-lib.sh" "$SCRIPT_DIR/../../../common/backup-lib.sh" /kit/common/backup-lib.sh; do
  [ -f "$_c" ] && _LIB="$_c" && break
done
[ -n "$_LIB" ] || { echo "[FATAL] backup-lib.sh 未找到（$SCRIPT_DIR 及上级均无 common/）" >&2; exit 1; }
# shellcheck disable=SC1090
source "$_LIB"
type bk_token_resolve >/dev/null 2>&1 || { echo "[FATAL] backup-lib.sh 加载异常（$_LIB）" >&2; exit 1; }
cd "$SCRIPT_DIR/.."   # 仓内=方案根；部署目录/容器内=部署根（OUT 相对该根的 deploy/）
OUT=deploy/remote-config.yaml   # v20-P2 一份化：远端来源物理文件；消费入口=软链 deploy/config.yaml
REPO="${BACKUP_REPO:-zeek-zhao/backup}"
BRANCH="${BACKUP_BRANCH:-main}"
DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-magpie-gw}"
mkdir -p deploy

if [ "${1:-}" = "--file" ]; then
  [ -n "${2:-}" ] && [ -f "$2" ] || { echo "用法: fetch-config.sh --file <本地yaml>" >&2; exit 1; }
  cp "$2" "$OUT" && chmod 600 "$OUT"
  # v20-P3③：--file 分支同样做空凭据落位校验（与下载分支一致）
  if grep -qE '^  web_key: *(""|)[[:space:]]*(#.*)?$' "$OUT" || ! grep -q '^  gateway_key_usage:' "$OUT"; then
    rm -f "$OUT"
    echo "[FATAL] 快照缺 web_key/gateway_key_usage（空凭据快照，拒绝落位）——文件已丢弃，未动软链" >&2
    exit 1
  fi
  ln -sfn "$(basename "$OUT")" deploy/config.yaml
  echo "[fetch] 已使用本地备份文件 → $OUT（软链 deploy/config.yaml 已就位）"
  exit 0
fi

if [ -n "${1:-}" ]; then   # 按文件名精确下载
  LATEST="$1"
else                       # 主机短名 + 最新
  HOST_S="$(bk_host_short)"
  [ -n "$HOST_S" ] || { echo "[FATAL] 无法确定主机短名（可设 HOST_SHORT_NAME env）" >&2; exit 1; }
  LIST="$(bk_list_dir "$REPO" "$BRANCH" "$DIR_IN_REPO")" \
    || { echo "[FATAL] 备份仓目录读取失败（${REPO}/${DIR_IN_REPO}@${BRANCH}）" >&2; exit 1; }
  LATEST="$(bk_pick_latest "$LIST" "${HOST_S}-" ".yaml")"
  if [ -z "$LATEST" ]; then
    echo "[FATAL] 备份仓中未找到「${HOST_S}-*.yaml」快照（不猜测、不下载）。候选清单：" >&2
    printf '%s' "$LIST" | grep -o '"name": *"[^"]*\.yaml"' | sed 's/"name": *"//; s/"$//' | sed 's/^/  - /' >&2
    echo "  如需指定：fetch-config.sh <文件名>" >&2
    exit 1
  fi
fi

bk_download_file "$REPO" "$BRANCH" "${DIR_IN_REPO}/${LATEST}" "$OUT" \
  || { echo "[FATAL] 快照内容下载失败（$LATEST）" >&2; exit 1; }
chmod 600 "$OUT"
# v20-P3③：落位校验——空凭据快照拒绝软链（防止污染唯一源）
if grep -qE '^  web_key: *(""|)[[:space:]]*(#.*)?$' "$OUT" || ! grep -q '^  gateway_key_usage:' "$OUT"; then
  rm -f "$OUT"
  echo "[FATAL] 快照缺 web_key/gateway_key_usage（空凭据快照，拒绝落位）——文件已丢弃，未动软链" >&2
  exit 1
fi
ln -sfn "$(basename "$OUT")" deploy/config.yaml
echo "[fetch] 快照 $LATEST → $OUT（$(wc -l < "$OUT") 行；repo=${REPO}@${BRANCH}；软链 deploy/config.yaml 已就位）"
