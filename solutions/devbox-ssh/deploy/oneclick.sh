#!/usr/bin/env bash
# =============================================================================
# oneclick.sh —— devbox-ssh v21 一键部署+自动验收（宿主运行）
# 用法:
#   bash deploy/oneclick.sh                      # 交互问模式（本地随机密码/备份仓）
#   bash deploy/oneclick.sh --mode local --stop-old
#   bash deploy/oneclick.sh --mode backup --backup-repo owner/devbox-backup \
#        --backup-path devbox-ssh/config.yaml
# 可选: --web-port 8000（默认 8443；宿主 8000 已被 magpie-gw 占用，gw 下线后可改 8000）  --ssh-publish 0.0.0.0:2222（默认不发布）
# =============================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${DEVBOX_IMAGE:-ghcr.io/${REG_OWNER:-$(git -C "$ROOT" remote get-url origin 2>/dev/null | sed -E 's#.*[:/]([^/]+)/ai-docker.*#\1#')}/devbox-ssh:latest}"   # 镜像名已统一 devbox-ssh（2026-12-14 B-5）；默认 latest 与 compose 默认一致
WEB_PORT=8443; SSH_PUBLISH=""; MODE=""; STOP_OLD=0; B_REPO=""; B_PATH=""; B_BRANCH=main
NONINT="${NONINTERACTIVE:-0}"
say(){ printf '\n\033[1;36m== %s\033[0m\n' "$*"; }
die(){ printf '\033[1;31m[oneclick] %s\033[0m\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do case "$1" in
  --mode) MODE="$2"; shift 2;;
  --backup-repo) B_REPO="$2"; shift 2;;
  --backup-path) B_PATH="$2"; shift 2;;
  --backup-branch) B_BRANCH="$2"; shift 2;;
  --web-port) WEB_PORT="$2"; shift 2;;
  --ssh-publish) SSH_PUBLISH="$2"; shift 2;;
  --stop-old) STOP_OLD=1; shift;;
  *) die "未知参数: $1";;
esac; done

# ---- 0. 模式确认（交互模式）----
if [ "$MODE" = "" ] && [ "$NONINT" != "1" ]; then
  printf '部署模式: [1] 本地随机密码（init 自动生成+逐项确认）  [2] 备份仓配置\n选择: '
  read -r m; [ "$m" = "2" ] && MODE=backup || MODE=local
fi
[ "$MODE" = "" ] && MODE=local
if [ "$MODE" = "backup" ]; then
  if [ "$NONINT" != "1" ]; then
    [ -n "$B_REPO" ] || { printf '备份仓 repo（owner/name）: '; read -r B_REPO; }
    [ -n "$B_PATH" ] || { printf '配置文件 path（如 devbox-ssh/config.yaml）: '; read -r B_PATH; }
  fi
  [ -n "$B_REPO" ] && [ -n "$B_PATH" ] || die "备份仓模式需要 --backup-repo 与 --backup-path（不给即退出）"
fi

# ---- 1. 停旧栈（可选）----
if [ "$STOP_OLD" = "1" ]; then
  say "停旧栈（devbox / devbox-gw / devbox-magpie）"
  docker rm -f devbox devbox-gw devbox-magpie devbox-gw-cleanup 2>/dev/null || true
  docker network ls --format '{{.Name}}' | grep -E '^devbox' | xargs -r docker network rm 2>/dev/null || true
fi

# ---- 2. 生成配置 ----
GEN="$ROOT/deploy/generated"; mkdir -p "$GEN"
say "生成配置（mode=$MODE → $GEN/config.yaml）"
TTY=""; [ -t 0 ] && [ "$NONINT" != "1" ] && TTY="-it"
if [ "$MODE" = "local" ]; then
  INIT_ARGS="--local --out /out/config.yaml --set network.web_port=$WEB_PORT"
  [ "$NONINT" = "1" ] && INIT_ARGS="$INIT_ARGS --yes"
else
  INIT_ARGS="--backup-repo $B_REPO --backup-path $B_PATH --backup-branch $B_BRANCH"
fi
docker run --rm $TTY -e GH_TOKEN="${GH_TOKEN:-}" -v "$GEN:/out" "$IMAGE" \
  bash -c "/usr/local/share/devbox/tools/v21/init $INIT_ARGS"
# 以配置实际 web_port 为准（backup 模式端口来自仓，避免 compose 参数错位）
_cfg_port="$(awk '/web_port/{print $NF; exit}' "$GEN/config.yaml" 2>/dev/null || true)"
case "$_cfg_port" in ''|*[!0-9]*) ;; *) WEB_PORT="$_cfg_port";; esac

# ---- 3. compose up ----
say "启动容器（WEB_PORT=$WEB_PORT${SSH_PUBLISH:+ SSH_PUBLISH=$SSH_PUBLISH}）"
cd "$ROOT"
WEB_PORT="$WEB_PORT" SSH_PUBLISH="$SSH_PUBLISH" DEVBOX_NAME="${DEVBOX_NAME:-devbox-ssh}" DEVBOX_IMAGE="$IMAGE" \
  docker compose -f docker-compose.yml -p devbox-ssh up -d --force-recreate

# ---- 4. 等 healthy ----
say "等待 healthy"
CN="${DEVBOX_NAME:-devbox-ssh}"
for i in $(seq 1 60); do
  st="$(docker inspect -f '{{.State.Health.Status}}' "$CN" 2>/dev/null || echo starting)"
  [ "$st" = healthy ] && break; [ "$i" = 60 ] && die "60×2s 未 healthy（docker logs $CN 排查）"
  sleep 2
done
echo "healthy ✓"

# ---- 5. 容器内自检 ----
say "verify（容器内分服务自检）"
docker exec "$CN" /usr/local/share/devbox/tools/v21/verify

# ---- 6. 宿主冒烟 ----
say "宿主冒烟"
c1="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "https://127.0.0.1:$WEB_PORT/login")"
case "$c1" in 200|302) echo "https /login → $c1 ✓";; *) die "https /login → $c1";; esac

# ---- 7. 访问清单 ----
say "部署完成 · 访问清单"
echo "  面板:   https://$(hostname -I 2>/dev/null | awk '{print $1}'):$WEB_PORT"
docker exec "$CN" bash -c 'grep -E "portal_password|^      password|^      password" /etc/devbox/config.yaml' | \
  awk '{v=$NF; mask=substr(v,1,length(v)-4)"****"; sub($NF" *$", mask); print "  凭证:   " $0}'
echo "  配置:   $GEN/config.yaml（容器内 /etc/devbox/config.yaml）"
echo "  SSH:    ${SSH_PUBLISH:-未发布}"
echo "  回滚:   docker compose -p devbox-ssh down；旧栈镜像 ghcr.io/*devbox:ssh-* 可随时重建"
