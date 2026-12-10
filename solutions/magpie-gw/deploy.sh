#!/usr/bin/env bash
# =============================================================================
# deploy.sh —— magpie-gw 一键部署入口（v2 · 2026-12-10）
# 用法:
#   ./deploy.sh up        部署/更新（默认动作）
#   ./deploy.sh down      停止并移除容器
#   ./deploy.sh status    容器/健康/端口一览
#   ./deploy.sh test      运行 BATS 测试（tests/）并出报告
#   ./deploy.sh backup    生成 deploy/backup-<日期>.yaml（访问信息全量备份）
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"
ACT="${1:-up}"

case "$ACT" in
  up)
    ./deploy/deploy-up.sh up -d
    docker ps --format '{{.Names}}\t{{.Status}}' | grep '^magpie-gw' || true
    ;;
  down)
    docker compose -p magpie-gw down || true ;;
  status)
    docker compose -p magpie-gw ps || true
    echo "—— 端口自检 ——"
    curl -sk  -o /dev/null -w 'LAN  https://10.22.67.213:8000  → %{http_code}\n' https://10.22.67.213:8000/ || true
    curl -sk  -o /dev/null -w 'TS   https://100.91.201.123          → %{http_code}\n' https://100.91.201.123/ || true
    curl -sk  -o /dev/null -w 'TS   https://magpie-ts               → %{http_code}\n' https://magpie-ts/ || true
    ;;
  test)
    exec tests/run-tests.sh ;;
  backup)
    bash tools/make-backup.sh ;;
  *)
    echo "用法: ./deploy.sh up|down|status|test|backup" >&2; exit 1 ;;
esac
