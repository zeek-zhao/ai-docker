#!/usr/bin/env bash
# =============================================================================
# install-portal-service.sh —— 可移植安装 portal.service（I2）
# 用途：把 portal.service 中的 [PLACEHOLDER_DEVBOX_ROOT] 占位符替换为当前检出目录的
#       绝对路径，安装到 systemd 单元目录，解决原文件硬编码 /workspace/ai-docker 的问题。
# 用法：
#   ./scripts/install-portal-service.sh            # 安装到 /etc/systemd/system（需 root）
#   SYSTEMD_UNIT_DIR=<dir> ./scripts/install-portal-service.sh   # 自定义安装目录（便于测试）
#   ./scripts/install-portal-service.sh --dry-run   # 仅生成到临时文件并打印，不安装
# 说明：脚本不含任何凭证；仅做路径替换与文件安装。
# =============================================================================
set -euo pipefail

# v9 P2（Q6 拍板）：ENABLE_PORTAL_AUTH=0（local 场景）不安装 portal L2 systemd 单元
if [ "${ENABLE_PORTAL_AUTH:-1}" = "0" ]; then
  echo "[install-portal] ENABLE_PORTAL_AUTH=0：按场景口径不安装门户服务单元（local 不部署 portal）" >&2
  exit 0
fi

HERE="$(cd "$(dirname "$0")" && pwd)"
WB_DIR="$(cd "$HERE/.." && pwd)"           # workbuddy 目录，即原硬编码路径所指
SRC="$HERE/../portal.service"
UNIT_DIR="${SYSTEMD_UNIT_DIR:-/etc/systemd/system}"
DRY_RUN=0
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

if [ ! -f "$SRC" ]; then
  echo "[install-portal] 找不到 $SRC" >&2
  exit 1
fi
if ! grep -q '\[PLACEHOLDER_DEVBOX_ROOT\]' "$SRC"; then
  echo "[install-portal] $SRC 无占位符（可能已替换），拒绝重复安装" >&2
  exit 1
fi

OUT="$(mktemp)"
# 仅替换本脚本推导出的检出根路径，保持 exec 行由 start-portal.sh 自行推导 portal 目录
sed "s|\[PLACEHOLDER_DEVBOX_ROOT\]|$WB_DIR|g" "$SRC" > "$OUT"

if [ "$DRY_RUN" = "1" ]; then
  echo "[install-portal] dry-run，生成单元（WB_DIR=$WB_DIR）："
  cat "$OUT"
  rm -f "$OUT"
  exit 0
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "[install-portal] 安装到 $UNIT_DIR 需 root，请用 sudo 或设置 SYSTEMD_UNIT_DIR" >&2
  rm -f "$OUT"
  exit 1
fi

mkdir -p "$UNIT_DIR"
install -m 644 "$OUT" "$UNIT_DIR/portal.service"
rm -f "$OUT"
echo "[install-portal] 已安装 $UNIT_DIR/portal.service（WB_DIR=$WB_DIR）"
command -v systemctl >/dev/null 2>&1 && systemctl daemon-reload || true
echo "[install-portal] 如需自启：systemctl enable --now portal.service"
