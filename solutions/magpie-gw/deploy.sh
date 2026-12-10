#!/usr/bin/env bash
# =============================================================================
# deploy.sh —— magpie-gw 一键部署入口（v2 · 2026-12-10）
# 用法:
#   ./deploy.sh up        部署/更新（默认动作）
#   ./deploy.sh down      停止并移除容器
#   ./deploy.sh status    容器/健康/端口一览
#   ./deploy.sh test      运行 BATS 测试（tests/）并出报告
#   ./deploy.sh backup    生成访问信息全量备份并直推备份仓（zeek-zhao/backup）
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
  upgrade)
    # 稳定版升级（每夜 mirror 通道）：拉最新 stable → 重建 → 健康检查
    # 本地升级影响（批示 2026-12-10 须考虑）：
    #   · magpie 容器重建：面板/网关中断约 10-20s；插件数据卷 magpie-gw-data 保留不丢
    #   · our-free-model standalone 会话进程随容器重启；service.lock 由 deploy-up.sh 幂等清除
    #   · caddy/ts 容器不动（无新镜像时 compose 不会重建它们）
    #   · TS 节点身份卷 magpie-gw-ts-state 保留，TS IPv4/域名不变
    echo "== 拉取最新稳定版镜像 =="
    docker pull "${MAGPIE_IMAGE:-ghcr.io/zeek-zhao/magpie:stable}"
    echo "== 滚动重建 magpie =="
    ./deploy/deploy-up.sh up -d --no-deps --force-recreate magpie-gw
    sleep 6
    CODE=$(curl -sk -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $(grep -E '^[[:space:]]*gateway_key_usage:' deploy/deploy-state.yaml | sed -E 's/.*:[[:space:]]*//; s/"//g')" https://100.91.201.123/v1/models || true)
    if [ "$CODE" = "200" ]; then echo "升级完成，健康检查 200 OK"; else echo "::警告 健康检查失败（HTTP ${CODE:-无响应}），可回滚：docker tag <旧版本号> ghcr.io/zeek-zhao/magpie:stable 后重跑 up" >&2; fi ;;
  *)
    echo "用法: ./deploy.sh up|down|status|test|backup|upgrade" >&2; exit 1 ;;
esac
