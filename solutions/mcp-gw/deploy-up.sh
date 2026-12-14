#!/usr/bin/env bash
# =============================================================================
# deploy-up.sh —— mcp-gw 一键部署外壳（宿主侧只做 docker 编排；拉起与测试全在容器内）
#
# 四阶段（配置 → 安装 → 启动 → 测试）：
#   ① 配置：探测本地 deploy/mcp-gw.yaml（validate 通过后询问使用）
#           --from-backup  : 备份仓 mcp-gw/ 目录最新快照（validate 后询问使用）
#           --init-from-legacy : 数据继承——从备份仓 mcp/ 旧 RSZ 快照迁移生成 v3 配置
#   ② 安装：下线旧 mcp-suite 容器（释放 8888）→ 解析镜像 → docker pull → compose config 校验
#   ③ 启动：compose up -d（唯一端口 + 配置单文件 ro 挂载）→ 等待 healthy
#   ④ 测试：docker exec mcp-gw verify（按配置内嵌 tests 全量探测）→ 全绿才算部署完成
#
# 用法: deploy-up.sh [--from-backup] [--init-from-legacy] [--yes] [--skip-legacy-off]
# Token: GH_TOKEN/GITHUB_TOKEN env / MCP_GW_TOKEN_FILE（备份仓通道）；镜像引用 config.image > MCP_GW_IMAGE env
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FROM_BACKUP=0; INIT_LEGACY=0; ASSUME_YES=0; OFF_LEGACY=1
for a in "$@"; do case "$a" in
  --from-backup) FROM_BACKUP=1;;
  --init-from-legacy) INIT_LEGACY=1;;
  --yes|-y) ASSUME_YES=1;;
  --skip-legacy-off) OFF_LEGACY=0;;
  *) echo "未知参数 $1" >&2; exit 1;;
esac; done
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
[ -z "$TOKEN" ] && [ -n "${MCP_GW_TOKEN_FILE:-}" ] && [ -f "$MCP_GW_TOKEN_FILE" ] && TOKEN=$(cat "$MCP_GW_TOKEN_FILE")
export MCP_GW_TOKEN_FILE="${MCP_GW_TOKEN_FILE:-$HOME/.config/mcp-gw/backup.token}"

ask_use() { # $1 提示 $2 默认(y/n) → 0=是
  [ "$ASSUME_YES" = "1" ] && { echo "[deploy] --yes：默认选择 $2"; [ "$2" = "y" ] && return 0 || return 1; }
  local d="Y/n"; [ "$2" = "n" ] && d="y/N"
  read -r -p "$1 ($d): " ans || ans=""
  ans=${ans:-$2}; [ "$ans" = "y" ]
}

mkdir -p "${HERE}/deploy"
CONFIG=""

# ---------- ① 配置 ----------
if [ "$INIT_LEGACY" = "1" ]; then
  echo "[deploy] ① 数据继承：备份仓旧 mcp-suite 快照 → v3 配置"
  [ -n "$TOKEN" ] || export GH_TOKEN="$TOKEN"
  GH_TOKEN="$TOKEN" bash "${HERE}/tools/ops/init-config.sh" --from-backup --out "${HERE}/deploy/mcp-gw.yaml"
  CONFIG="${HERE}/deploy/mcp-gw.yaml"
elif [ "$FROM_BACKUP" = "1" ]; then
  echo "[deploy] ① 通道 B：备份仓最新快照"
  GH_TOKEN="$TOKEN" bash "${HERE}/tools/ops/fetch-config.sh" --out "${HERE}/deploy/config-from-backup.yaml"
  if bash "${HERE}/tools/build/validate-config.sh" "${HERE}/deploy/config-from-backup.yaml"; then
    ask_use "使用该备份快照部署？" y && CONFIG="${HERE}/deploy/config-from-backup.yaml"
  else
    ask_use "校验未通过（见上）。仍强制使用？" n && CONFIG="${HERE}/deploy/config-from-backup.yaml"
  fi
else
  CAND="${HERE}/deploy/mcp-gw.yaml"
  if [ -f "$CAND" ]; then
    echo "[deploy] ① 发现本地配置：$CAND"
    if bash "${HERE}/tools/build/validate-config.sh" "$CAND"; then
      ask_use "使用该本地配置部署？" y && CONFIG="$CAND"
    else
      ask_use "本地配置校验未通过（见上）。仍强制使用？" n && CONFIG="$CAND" \
        || { echo "[deploy] 请先修复配置（init-config / fetch-config / --init-from-legacy）" >&2; exit 1; }
    fi
  fi
fi
[ -n "$CONFIG" ] || { echo "[deploy] 未选定配置，退出（--init-from-legacy / --from-backup / 先生成 deploy/mcp-gw.yaml）" >&2; exit 1; }
echo "[deploy] 配置选定：$CONFIG"

read -r LISTEN IMAGE <<< "$(python3 - "$CONFIG" <<'PY'
import sys, yaml
cfg = yaml.safe_load(open(sys.argv[1])).get("config", {})
print(cfg.get("listen", 8888), cfg.get("image", "") or "")
PY
)"
IMAGE="${IMAGE:-${MCP_GW_IMAGE:-ghcr.io/zeek-zhao/mcp-gw:final}}"
echo "[deploy] listen=$LISTEN image=$IMAGE"

# ---------- ② 安装 ----------
if [ "$OFF_LEGACY" = "1" ]; then
  if docker ps --format '{{.Names}}' | grep -qx 'mcp-suite'; then
    echo "[deploy] ② 下线旧 mcp-suite 容器（释放 ${LISTEN}）"
    docker rm -f mcp-suite >/dev/null
    docker volume rm mcp-suite_mcp-suite-logs 2>/dev/null || true
  fi
fi
echo "[deploy] ② 准备镜像 $IMAGE"
if docker image inspect "$IMAGE" >/dev/null 2>&1; then
  echo "[deploy] 本地已有该镜像，跳过 pull"
elif docker pull "$IMAGE" >/dev/null 2>&1; then
  echo "[deploy] 镜像已拉取"
else
  echo "[deploy] ❌ 镜像不可用（本地无且远端拉取失败）" >&2; exit 1
fi
ENVF=$(mktemp); trap 'rm -f "$ENVF"' EXIT
printf 'MCP_GW_IMAGE=%s\nMCP_GW_LISTEN=%s\nMCP_GW_CONFIG_FILE=%s\n' \
  "$IMAGE" "$LISTEN" "$CONFIG" > "$ENVF"
docker compose --env-file "$ENVF" -f "${HERE}/docker-compose.yml" config --quiet \
  && echo "[deploy] compose 校验通过"

# ---------- ③ 启动 ----------
echo "[deploy] ③ 启动（配置唯一输入，容器内全量初始化）"
docker compose --env-file "$ENVF" -f "${HERE}/docker-compose.yml" up -d
for i in $(seq 1 30); do
  ST=$(docker inspect mcp-gw --format '{{.State.Health.Status}}' 2>/dev/null || echo starting)
  [ "$ST" = "healthy" ] && break
  sleep 5
done
ST=$(docker inspect mcp-gw --format '{{.State.Health.Status}}' 2>/dev/null || echo unknown)
echo "[deploy] 容器健康：$ST"

# ---------- ④ 测试 ----------
echo "[deploy] ④ 按配置内嵌 tests 全量测试（容器内 verify）"
if docker exec mcp-gw verify /run/config/mcp-gw.yaml; then
  echo "[deploy] ✅ 部署完成：启动 + 测试全绿。建议推送快照：docker exec mcp-gw bash /opt/mcp-gw/tools/ops/make-backup.sh $CONFIG（或在仓内 bash tools/ops/make-backup.sh）"
else
  echo "[deploy] ❌ 测试存在失败项，部署未通过（见上清单）" >&2
  exit 1
fi
