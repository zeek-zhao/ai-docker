#!/usr/bin/env bash
# deps-drift.sh —— 组件版本漂移巡检（M21/T21.2）
# 用法：deps-drift.sh [--issue]   （--issue 时漂移自动提 Issue，供 weekly job 调用）
# 背景：M15/D38 起全部版本 ARG=auto 构建期探测，镜像内版本=构建时刻最新；
#       本脚本对比「镜像内实际 vs 上游最新」，漂移说明镜像构建滞后或上游 major 变更。
set -u
REPORT_ISSUE=0; [ "${1:-}" = "--issue" ] && REPORT_ISSUE=1
command -v gh >/dev/null 2>&1 || { echo "[deps-drift] gh 未安装"; exit 0; }
command -v docker >/dev/null 2>&1 || { echo "[deps-drift] 需在宿主侧对镜像容器运行"; exit 0; }
C="${DEPS_DRIFT_CONTAINER:-devbox-drift}"
IMG="${DEPS_DRIFT_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}"
docker rm -f "$C" >/dev/null 2>&1
docker run -d --name "$C" -e HOST_UID=1001 -e HOST_GID=1001 "$IMG" >/dev/null
for i in $(seq 1 40); do sleep 3; docker exec "$C" curl -sf -o /dev/null http://127.0.0.1:8080/login && break; done
NB='export PATH="$(ls -d /opt/nvm/versions/node/*/bin | head -1)":$PATH'
inver(){ docker exec "$C" sh -c "$NB; $1" 2>/dev/null | tail -1; }
up(){ gh api "repos/$1/releases/latest" --jq .tag_name 2>/dev/null | sed 's/^v//'; }
DRIFTED=""; printf "%-12s %-14s %-14s\n" 组件 镜像内 上游最新
chk(){ local name="$1" got="$2" want="$3"
  local gm=$(printf '%s' "$got" | grep -oE '^[0-9]+'); local gw=$(printf '%s' "$want" | grep -oE '^[0-9]+')
  printf "%-12s %-14s %-14s\n" "$name" "${got:-n/a}" "${want:-n/a}"
  [ -n "$gm" ] && [ -n "$gw" ] && [ "$gm" != "$gw" ] && DRIFTED="$DRIFTED $name($got→$want)"; }
chk dsh      "$(inver 'dsh --version 2>/dev/null | grep -oE "[0-9]+\.[0-9]+\.[0-9]+[^ ]*"')" "$(npm view @deepseek-ai/dsh dist-tags.latest 2>/dev/null)"
chk magpie   "$(inver 'magpie --version 2>/dev/null | grep -oE "[0-9]+\.[0-9]+\.[0-9]+[^ ]*"')" "$(up yetone/magpie)"
chk bun      "$(inver 'bun --version')" "$(up oven-sh/bun)"
chk ttyd     "$(inver 'ttyd --version 2>/dev/null | grep -oE "[0-9]+\.[0-9]+\.[0-9]+"')" "$(up tsl0922/ttyd)"
chk lazygit  "$(inver 'lazygit --version 2>/dev/null | grep -oE "[0-9]+\.[0-9]+\.[0-9]+"')" "$(up jesseduffield/lazygit)"
chk dust     "$(inver 'dust --version 2>/dev/null | grep -oE "[0-9]+\.[0-9]+\.[0-9]+"')" "$(up bootandy/dust)"
chk filebrowser "$(inver 'filebrowser version 2>/dev/null | grep -oE "[0-9]+\.[0-9]+\.[0-9]+"')" "$(up filebrowser/filebrowser)"
chk tailscale "$(inver 'tailscale --version 2>/dev/null | head -1 | grep -oE "[0-9]+\.[0-9]+\.[0-9]+"')" "$(up tailscale/tailscale)"
docker rm -f "$C" >/dev/null 2>&1
if [ -n "$DRIFTED" ]; then
  echo "[deps-drift] 检测到 major 漂移：$DRIFTED"
  if [ "$REPORT_ISSUE" = "1" ]; then
    gh issue create --repo zeek-zhao/ai-docker \
      --title "[deps-drift] 组件 major 版本漂移（weekly 巡检）" \
      --label "ai-devbox" \
      --body "镜像 ghcr.io/zeek-zhao/devbox:latest 存在 major 版本漂移：$DRIFTED

建议：重跑 CI 构建（workflow_dispatch）使 auto 探测拿到上游最新；若上游为破坏性变更请先评估 plugin 兼容性（tools/build/plugin-version-match.sh）。

_本 issue 由 weekly deps-drift 巡检自动创建（M21/T21.2）。_" || echo "[deps-drift] Issue 提交失败（跳过）"
  fi
  exit 2
fi
echo "[deps-drift] 无 major 漂移"
