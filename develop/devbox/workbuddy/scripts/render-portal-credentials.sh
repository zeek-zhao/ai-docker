#!/usr/bin/env bash
# =============================================================================
# render-portal-credentials.sh —— 在宿主侧把 values.yaml 渲染成 portal/credentials.json
# 分支：deploy/workbuddy
#
# 背景：门户（portal/server.js）运行在宿主，读取 develop/devbox/workbuddy/portal/credentials.json。
#       容器内只渲染 DevBox 系统配置（solutions/devbox/config/manifest.yaml），
#       门户凭证由本脚本在宿主用 workbuddy 侧清单渲染。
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
MANIFEST="$ROOT/config/manifest.yaml"
TEMPLATES_ROOT="$ROOT/config"
VALUES="${WB_VALUES:-$REPO/solutions/devbox/config/values.yaml}"
PORTAL="$ROOT/portal"
MODE="apply"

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
