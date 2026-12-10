#!/usr/bin/env bash
# 代码目录：develop/devbox/workbuddy/scripts/
# 分支：deploy/workbuddy
# =============================================================================
# start-devbox.sh —— DevBox 沙箱托管启动脚本
# 合规目录声明：develop/devbox/workbuddy/scripts/（本部署分支正式脚本区）
# 由 supervisor 以 [program:workbuddy-devbox] 拉起，前台常驻（exec docker run --rm）。
# 职责：等 dockerd 就绪 → 确保镜像存在 → 清理残留容器 → 前台运行 devbox 容器。
# 凭据与口令均通过本文件内默认值或环境变量注入，不写入仓库其他位置。
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# 场景 profile 加载（WP-004 §3 通用化）
#   workbuddy 部署加载 config/profiles/workbuddy.env（Tailscale/VPN 等开关默认值）。
#   原则：调用者显式 export 的变量优先，profile 仅提供默认值。
#   用 WB_PROFILE_FILE 指向其它 profile（如 local.env）；WB_PROFILE=0 禁用加载。
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVBOX_ROOT="$(cd "$SCRIPT_DIR/../../../../solutions/devbox" && pwd)"
# 修复（v8 迭代实机验证发现）：_read_cred 引用 workbuddy 目录，原脚本未定义 ROOT 导致 set -u 报错
WB_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
load_profile() {
  local f="$1" line key val
  [ -f "$f" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    key="${line%%=*}"; val="${line#*=}"
    # 去行尾注释（形如 "1  # 说明"）：截掉 " #" 之后的空白与注释
    val="$(printf '%s' "$val" | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//')"
    # 去首尾双引号
    val="${val%\"}"; val="${val#\"}"
    case "$key" in ''|*[!A-Za-z0-9_]*) continue ;; esac
    if [ -z "${!key+x}" ]; then export "$key=$val"; fi
  done < "$f"
}
if [ "${WB_PROFILE:-1}" != "0" ]; then
  PROFILE_FILE="${WB_PROFILE_FILE:-$DEVBOX_ROOT/config/profiles/workbuddy.env}"
  load_profile "$PROFILE_FILE"
fi

# W2：默认对齐 GHCR 正式镜像；本地 workbuddy:latest 仅为本地调试产物，可用 DEVBOX_IMAGE 覆盖。
IMAGE="${DEVBOX_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}"
NAME="${DEVBOX_NAME:-workbuddy-devbox}"
WEB_PORT="${WEB_PORT:-8080}"
SSH_PORT="${SSH_PORT:-2222}"
# P2-1：路径基于脚本位置推导（DEVBOX_ROOT 见顶部），不再写死 /workspace/ai-docker；
#       环境变量 DEVBOX_DATA_DIR / WB_CONFIG_SRC 可覆盖。
DATA_DIR="${DEVBOX_DATA_DIR:-$DEVBOX_ROOT/data}"
# 配置目录（外挂只读）：values.yaml + manifest.yaml + templates/，由容器内 render-config 渲染落位
# 归属 solutions/devbox（产品自带配置）；本部署的实际值 values.yaml 也放这里（不入库）
CONFIG_DIR="${WB_CONFIG_SRC:-$DEVBOX_ROOT/config}"
# v8 R1/H1：移除硬编码明文口令（旧值已进入 Git 历史，视为泄露）。
# 优先级：显式环境变量 > portal/credentials.json（values.yaml 渲染值）> 持久化凭证文件。
# 若全部缺失则留空，由容器内 entrypoint 的凭证库按场景生成并持久化（workbuddy 自动 / local 询问）。
_read_cred() { # $1=json路径 $2=持久化文件名
  local v=""
  if [ -f "$WB_DIR/portal/credentials.json" ]; then
    v="$(python3 - "$WB_DIR/portal/credentials.json" "$1" <<'PY'
import sys, json
try:
    d = json.load(open(sys.argv[1])); k = sys.argv[2].split('.')
    for x in k: d = (d or {}).get(x, {}) if isinstance(d, dict) else None
    print(d if isinstance(d, str) else '')
except Exception: print('')
PY
)"
  fi
  [ -n "$v" ] || v="$(cat "/var/lib/devbox/$2" 2>/dev/null || true)"
  printf '%s' "$v"
}
if [ -z "${DEV_PASSWORD:-}" ]; then DEV_PASSWORD="$(_read_cred 'devbox.password' dev-password)"; fi
if [ -z "${ROOT_PASSWORD:-}" ]; then ROOT_PASSWORD="$(_read_cred 'devbox.rootPassword' root-password)"; fi
# I7（v8 迭代实机验证发现）：容器需知道 L1 分享码供 HomePage A 类链接拼接直达；
# 来源优先级：显式 env > portal/credentials.json（values.yaml 渲染）> 持久化文件。
if [ -z "${SHARECODE:-}" ]; then SHARECODE="$(_read_cred 'gateway.sharecode' sharecode)"; fi
# v10 C3（§7.3）：Tailscale 机器名来源优先级：
#   显式 env TS_HOSTNAME > values.yaml devbox.tailscale.hostname（经 credentials.json 渲染）>
#   持久化文件 /var/lib/devbox/tailscale-hostname > 按 cred 库场景生成（workbuddy=自动生成并持久化）。
#   仍为空则不传，容器内 70-tailscale.sh 按 ts_resolve_hostname 自行生成（不落字面量 devbox）。
if [ -z "${TS_HOSTNAME:-}" ]; then
  TS_HOSTNAME="$(_read_cred 'devbox.tailscale.hostname' tailscale-hostname)"
fi
if [ -z "${TS_HOSTNAME:-}" ]; then
  TS_HOSTNAME="$(CRED_PERSIST_DIR=/var/lib/devbox DEVBOX_PROFILE="${DEVBOX_PROFILE:-workbuddy}" \
    bash -c ". '$DEVBOX_ROOT/tools/runtime/credentials-lib.sh'; \
             ensure_credential tailscale-hostname hostname '' 'Tailscale 机器名'" 2>/dev/null || true)"
  [ -n "$TS_HOSTNAME" ] && log "TS_HOSTNAME 已生成并持久化：$TS_HOSTNAME"
fi
TS_HOST_ARGS=()
if [ -n "${TS_HOSTNAME:-}" ]; then
  TS_HOST_ARGS+=( -e TS_HOSTNAME="$TS_HOSTNAME" )
fi
# P2-1：公网入口改为环境变量驱动，默认值不再内联沙箱专用域名。
#       生产须显式提供 PUBLIC_HOST（或 PUBLIC_URL）；未配置时回落到 localhost 仅用于本地联调。
PUBLIC_HOST="${PUBLIC_HOST:-}"
# v8 R1：容器需知道当前场景以选择凭证口径（workbuddy 自动 / local 询问）
DEVBOX_PROFILE="${DEVBOX_PROFILE:-workbuddy}"
PUBLIC_URL="${PUBLIC_URL:-${PUBLIC_HOST:+https://${PUBLIC_HOST}}}"
DSH_PUBLIC_URL="${DSH_PUBLIC_URL:-${PUBLIC_HOST:+https://${PUBLIC_HOST}/dsh/}}"
MAGPIE_WEB_URL="${MAGPIE_WEB_URL:-${PUBLIC_HOST:+https://${PUBLIC_HOST}/magpie/}}"
# P2-1：预览域名环境变量驱动，默认空（不再写死 cloudstudio 沙箱域名）
PREVIEW_HOST="${PREVIEW_HOST:-}"
# DSH/Magpie 的 Origin/Host fence 需信任公网域名，否则反代场景 401
# D：额外纳入 profile / 调用者显式设置的本地域名与固定 LAN IP（容器 IP/同网段 IPv4 由 entrypoint hostname -I 自动收集）
TRUSTED_HOSTS="${PUBLIC_HOST} ${PREVIEW_HOST} ${DEVBOX_EXTRA_TRUSTED_HOSTS:-}"

log() { echo "[start-devbox] $*"; }

# 1) 等待 dockerd 就绪（docker 由 supervisor 的另一 program 拉起，存在启动竞态）
for i in $(seq 1 60); do
  if docker info >/dev/null 2>&1; then
    log "dockerd 已就绪"
    break
  fi
  if [ "$i" -eq 60 ]; then
    log "错误：等待 120s 后 dockerd 仍未就绪"
    exit 1
  fi
  sleep 2
done

# 2) 确保镜像存在
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  log "镜像不存在，拉取 $IMAGE"
  if ! docker pull "$IMAGE"; then
    log "错误：拉取 $IMAGE 失败。请先本地构建正式镜像（develop/devbox/workbuddy/scripts/build-workbuddy.sh，--target final），"
    log "      或用 DEVBOX_IMAGE=<本地镜像名> 显式指定已有镜像后重试。"
    exit 1
  fi
else
  log "镜像已存在：$IMAGE"
fi

# 3) 清理残留容器
docker rm -f "$NAME" >/dev/null 2>&1 || true

# 4) 数据目录
mkdir -p "$DATA_DIR"

log "启动 devbox 容器：$NAME (web=${WEB_PORT}, ssh=${SSH_PORT})"

# v9 M1：三类挂载与 compose 叠加文件同源（同一组变量名 WB_WORKSPACE_DIR / WB_HOST_BROWSE_DIR，
#        消除"compose 挂了、docker run 没挂"的双链路漂移 O2）。
# 口径（v9 拍板）：workspace rw（Q2）；宿主浏览目录 ro（Q2）；空值不生成挂载行（对齐 compose N2/N3）。
VOL_ARGS=()
if [ -n "${WB_WORKSPACE_DIR:-}" ]; then
  [ -d "$WB_WORKSPACE_DIR" ] || mkdir -p "$WB_WORKSPACE_DIR"
  VOL_ARGS+=( -v "$WB_WORKSPACE_DIR:/workspace:rw" )
  log "挂载 workspace：$WB_WORKSPACE_DIR → /workspace (rw)"
fi
if [ -n "${WB_HOST_BROWSE_DIR:-}" ]; then
  [ "$WB_HOST_BROWSE_DIR" = "/" ] && { log "错误：WB_HOST_BROWSE_DIR 禁止为 /（N3，与 compose.workbuddy.yml 同口径）"; exit 1; }
  [ -d "$WB_HOST_BROWSE_DIR" ] || mkdir -p "$WB_HOST_BROWSE_DIR"
  VOL_ARGS+=( -v "$WB_HOST_BROWSE_DIR:/home/dev/workbuddy:ro" )
  log "挂载宿主浏览目录：$WB_HOST_BROWSE_DIR → /home/dev/workbuddy (ro)"
fi
[ ${#VOL_ARGS[@]} -eq 0 ] && log "提示：未设置 WB_WORKSPACE_DIR / WB_HOST_BROWSE_DIR，仅挂载 data（v9 Q4 口径，可按需显式传入）"

# 5) 前台运行，supervisor 管理生命周期
# v9 P4：TLS 口径与 compose 同源（compose 默认 1=自签 https 供独立部署）；
#        workbuddy 链路 portal↔Caddy 为 http，默认 0；需要 https 入口时显式传 ENABLE_TLS=1。
# 方案 C 系统只读视图：实时 bind 需 CAP_SYS_ADMIN + 放开 seccomp/apparmor 的 mount 限制；
# 无此能力时 entrypoint 自动回落 cp -a 快照（物理只读），服务不受影响。安全面变差，见 docs/从零部署指南.md。
exec docker run --rm --name "$NAME" \
  --hostname devbox \
  --cap-add SYS_ADMIN \
  --security-opt seccomp=unconfined \
  --security-opt apparmor=unconfined \
  -p "${WEB_PORT}:8080" \
  -p "${SSH_PORT}:22" \
  -e HOST_UID="${HOST_UID:-$(id -u)}" \
  -e HOST_GID="${HOST_GID:-$(id -g)}" \
  -e DEV_USER=dev \
  -e DEV_PASSWORD="$DEV_PASSWORD" \
  -e ROOT_PASSWORD="$ROOT_PASSWORD" \
  -e PUBLIC_URL="$PUBLIC_URL" \
  -e DSH_PUBLIC_URL="$DSH_PUBLIC_URL" \
  -e MAGPIE_WEB_URL="$MAGPIE_WEB_URL" \
  -e WEB_PORT="$WEB_PORT" \
  -e SSH_PORT="$SSH_PORT" \
  -e ENABLE_TLS="${ENABLE_TLS:-0}" \
  -e ENABLE_TAILSCALE="${ENABLE_TAILSCALE:-1}" \
  -e ENABLE_DSH=1 \
  -e ENABLE_MAGPIE=1 \
  -e ENABLE_VPN="${ENABLE_VPN:-1}" \
  -e WB_CONFIG_DIR=/run/wb-config \
  -e VLESS_PORT="${VLESS_PORT:-10000}" \
  -e VLESS_UUID="${VLESS_UUID:-}" \
  -e SHARECODE="${SHARECODE:-}" \
  -e DEVBOX_PROFILE="$DEVBOX_PROFILE" \
  -e DEVBOX_EXTRA_TRUSTED_HOSTS="$TRUSTED_HOSTS" \
  "${TS_HOST_ARGS[@]}" \
  -e TZ=Asia/Shanghai \
  -v "$DATA_DIR:/home/dev/data" \
  -v "$CONFIG_DIR:/run/wb-config:ro" \
  "${VOL_ARGS[@]}" \
  "$IMAGE"
