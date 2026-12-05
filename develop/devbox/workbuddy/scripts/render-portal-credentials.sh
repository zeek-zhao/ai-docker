#!/usr/bin/env bash
# =============================================================================
# render-portal-credentials.sh —— 在宿主侧把 values.yaml 渲染成 portal/credentials.json
# 分支：deploy/workbuddy
#
# 背景：门户（portal/server.js）运行在宿主，读取 develop/devbox/workbuddy/portal/credentials.json。
#       渲染清单已统一到 solutions/devbox/config/manifest.yaml（portal 段标记 disabled，
#       容器内默认跳过）；门户凭证由本脚本在宿主以 --only portal-credentials 显式启用渲染。
#       模板仍在 workbuddy/config/templates/portal/，故 --config-root 指向 workbuddy config。
#
# 用法：./scripts/render-portal-credentials.sh [--check|--dry-run]
#   --check     只校验模板与值，不落盘
#   --dry-run   预演，打印将写入的目标与摘要
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

ROOT="$(pwd)"
REPO="$(cd "$ROOT/../../.." && pwd)"
BIN="$REPO/solutions/devbox/scripts/render-config/bin/render-config"
DEVBOX_CFG="$REPO/solutions/devbox/config"
MANIFEST="$DEVBOX_CFG/manifest.yaml"                      # 统一清单：portal 段已下沉
VALUES="${WB_VALUES:-$DEVBOX_CFG/values.yaml}"
PORTAL="$ROOT/portal"
MODE="apply"

# render-config 的 check() 会校验清单里【所有】item 的模板（不受 --only 约束）。
# 合并后清单含 devbox 模板(vpn/、devbox/)与 workbuddy 模板(templates/portal/)，
# 分处两个 config 目录。构造临时 config-root 把两类模板聚合：portal 模板仍以
# workbuddy/config/templates/portal 为唯一事实源（此处仅链接），devbox 模板做链接。
TEMPLATES_ROOT="$(mktemp -d)"
cleanup_tpl() { rm -rf "$TEMPLATES_ROOT"; }
trap cleanup_tpl EXIT
for d in vpn devbox; do
  [ -e "$DEVBOX_CFG/$d" ] && ln -s "$DEVBOX_CFG/$d" "$TEMPLATES_ROOT/$d"
done
mkdir -p "$TEMPLATES_ROOT/templates"
ln -s "$ROOT/config/templates/portal" "$TEMPLATES_ROOT/templates/portal"

case "${1:-}" in
  --check)   MODE="check" ;;
  --dry-run) MODE="dry-run" ;;
  "")        ;;
  *) echo "未知参数：$1（可用 --check / --dry-run）" >&2; exit 2 ;;
esac

[ -x "$BIN" ] || { echo "缺少 $BIN，请先执行 solutions/devbox/scripts/build-render.sh" >&2; exit 1; }
[ -f "$VALUES" ] || { echo "缺少 $VALUES（从 solutions/devbox/config/values.example.yaml 复制并填值）" >&2; exit 1; }

# 备份原文件（仅 apply 且文件存在时）
if [ "$MODE" = "apply" ] && [ -f "$PORTAL/credentials.json" ]; then
  cp -a "$PORTAL/credentials.json" "$PORTAL/credentials.json.bak.$(date +%Y%m%d-%H%M%S)"
fi

"$BIN" --manifest "$MANIFEST" --values "$VALUES" \
       --config-root "$TEMPLATES_ROOT" \
       --portal-root "$PORTAL" \
       --only portal-credentials \
       --mode "$MODE"

if [ "$MODE" = "apply" ]; then
  chmod 600 "$PORTAL/credentials.json"
  echo "[render-portal] 已生成 $PORTAL/credentials.json (0600)"
fi
