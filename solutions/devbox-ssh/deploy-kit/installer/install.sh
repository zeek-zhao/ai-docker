#!/usr/bin/env bash
# =============================================================================
# devbox-ssh deploy-kit 安装器（v21 · 2026-12-13 批示）
# 运行环境：devbox-ssh:kit 镜像内（挂载 docker.sock 与目标目录 /work）
#   docker run -it --rm --network host --pull always \
#     -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD":/work \
#     -e DEVBOX_UID="$(id -u)" -e DEVBOX_GID="$(id -g)" -e GH_TOKEN \
#     ghcr.io/zeek-zhao/devbox-ssh-kit:latest
# 流程：模式选择 → 生成/拉取配置 → 产物落 /work/devbox-data/ → compose 拉起 → verify
# 口径（用户 2026-12-13 批示）：
#   · 备份路径 = devbox-ssh/config.<主机短名>.<YYYYMMDD-HHMMSS>.yaml（每次推送带短名+时间，保留历史）
#   · 镜像 = ghcr.io/zeek-zhao/devbox-ssh-kit:latest；devbox 主镜像 = ghcr.io/zeek-zhao/devbox-ssh:latest（pull_policy always）
# =============================================================================
set -u

KIT=/kit
WORK=${WORK_DIR:-/work}
PROJECT=${DEVBOX_PROJECT:-devbox-ssh}
WEB_DEFAULT=${WEB_PORT_DEFAULT:-8443}
SSH_DEFAULT=${SSH_PUBLISH_DEFAULT:-2222}
DATA="$WORK/devbox-data"
ENVF="$DATA/.env"
CONFIG="$DATA/config.yaml"
STAMP=$(date +%Y%m%d-%H%M%S)
SHORT=$(hostname -s 2>/dev/null || cat /etc/hostname 2>/dev/null || echo unknown)
BACKUP_REPO=${CONFIG_REPO:-zeek-zhao/devbox-backup}
BACKUP_BRANCH=${CONFIG_BRANCH:-main}
BACKUP_PATH_PREFIX="devbox-ssh"
IMAGE=${DEVBOX_IMAGE:-ghcr.io/zeek-zhao/devbox-ssh:latest}

say()  { printf '\033[1;32m[install]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[install] 失败\033[0m %s\n' "$*" >&2; exit 1; }

# ---- 0. 前置检查 ----------------------------------------------------------------
[ -S /var/run/docker.sock ] || die "未挂载 docker.sock（-v /var/run/docker.sock:/var/run/docker.sock）"
[ -w "$WORK" ] || die "目标目录不可写：$WORK（检查 -v 挂载与权限）"
docker info >/dev/null 2>&1 || die "docker daemon 不可达"
mkdir -p "$DATA"

# 宿主真实挂载源探测（根治 bind 源路径语义）：经 docker.sock 反查挂载了 /work 的容器（即 kit 自身）
_self=$(docker ps -q --filter "volume=/work" 2>/dev/null | head -1)
[ -z "$_self" ] && _self="$(hostname 2>/dev/null || echo $$)"
HOST_SRC=$(docker inspect "$_self" \
  --format '{{range .Mounts}}{{if eq .Destination "/work"}}{{.Source}}{{end}}{{end}}' 2>/dev/null)
[ -n "$HOST_SRC" ] || HOST_SRC="$WORK"   # 兜底：自探失败按同路径约定（/work:/work）
[ "$(docker ps -q --filter 'volume=/work' 2>/dev/null | wc -l)" -gt 1 ] && warn "检测到多个挂载 /work 的容器——挂载源取第一个（$HOST_SRC）；如有异常请用同名路径挂载"
say "宿主产物目录 = $HOST_SRC/devbox-data（已自动探测挂载源）"

# ---- 1. 模式选择 ----------------------------------------------------------------
MODE=${DEPLOY_MODE:-}
if [ -z "$MODE" ]; then
  echo
  echo "请选择部署模式："
  echo "  1) 备份仓模式 —— 从备份仓拉取既有配置（升级/迁移）"
  echo "  2) 本地新装模式 —— 生成本机随机密码配置（全新安装）"
  printf '选择 [1/2，默认 2]: '
  read -r _in < /dev/tty || _in=""
  MODE=$([ "$_in" = "1" ] && echo backup || echo local)
fi

# ---- 2. 配置生成 / 拉取 ----------------------------------------------------------
if [ "$MODE" = "backup" ]; then
  echo "备份仓 $BACKUP_REPO@$BACKUP_BRANCH 可用配置（最新在前）："
  _c="https://github.com/${BACKUP_REPO}.git"; [ -n "${GIT_PUSH_CRED:-}" ] && _c="https://${GIT_PUSH_CRED}@github.com/${BACKUP_REPO}.git"
  mapfile -t _list < <(git clone -q --depth 1 --branch "$BACKUP_BRANCH" "$_c" /tmp/_bk_list 2>/dev/null \
    && find "/tmp/_bk_list/${BACKUP_PATH_PREFIX}" -name 'config.*.yaml' -printf '%f\n' 2>/dev/null | sort -r | head -10)
  rm -rf /tmp/_bk_list
  [ ${#_list[@]} -gt 0 ] || die "备份仓 devbox-ssh/ 下没有 config.*.yaml（或无权访问——检查 GH_TOKEN）"
  i=1; for f in "${_list[@]}"; do echo "  $i) $f"; i=$((i+1)); done
  printf '选择配置序号 [默认 1（最新）]: '
  read -r _pick < /dev/tty || _pick=""
  _pick=${_pick:-1}
  _file=${_list[$((_pick-1))]}
  say "拉取 ${BACKUP_PATH_PREFIX}/$_file ← $BACKUP_REPO@$BACKUP_BRANCH"
  GIT_PUSH_CRED="${GIT_PUSH_CRED:-}" bash "$KIT/tools/v21/config-fetch" \
    -r "$BACKUP_REPO" -b "$BACKUP_BRANCH" -p "${BACKUP_PATH_PREFIX}/$_file" -o "$CONFIG" \
    || die "拉取失败"
else
  # 本地新装：经 init 生成随机密码配置（tools/v21/init 已内嵌随机逻辑）
  say "生成本机配置（随机密码，落 $CONFIG）"
  DEVBOX_CONFIG_OUT="$CONFIG" bash "$KIT/tools/v21/init" --local --out "$CONFIG" --yes --set "ssh_bind=${SSH_DEFAULT}" --set "web_port=${WEB_DEFAULT}" \
    || die "init 失败"
  if [ "${PUSH_BACKUP:-0}" = "1" ]; then
    _bp="${BACKUP_PATH_PREFIX}/config.${SHORT}.${STAMP}.yaml"
    say "推送备份 devbox-backup@${BACKUP_BRANCH}:${_bp}"
    GIT_PUSH_CRED="${GIT_PUSH_CRED:-}" bash "$KIT/tools/v21/config-push" \
      -r "$BACKUP_REPO" -b "$BACKUP_BRANCH" -p "$_bp" -f "$CONFIG" -m "kit: $SHORT $STAMP" || warn "备份推送失败（本地配置已可用）"
  fi
fi

# ---- 3. 校验配置 ----------------------------------------------------------------
python3 - "$CONFIG" <<'PY' || die "config.yaml 结构校验失败"
import sys, yaml
c = yaml.safe_load(open(sys.argv[1]))
assert isinstance(c, dict) and 'network' in c and 'auth' in c and 'services' in c, "缺 network/auth/services 段"
PY

# ---- 4. 渲染 .env 并拉起 --------------------------------------------------------
chmod 600 "$CONFIG"
read_cfg() { CONFIG_YAML="$1" CONFIG_KEY="$2" python3 -c 'import os,yaml; c=yaml.safe_load(open(os.environ["CONFIG_YAML"])); v=c
for k in os.environ["CONFIG_KEY"].split("."):
    v = v.get(k) if isinstance(v, dict) else (v[int(k)] if isinstance(v, list) and k.isdigit() else None)
    if v is None: break
print(v if v is not None else "")'; }
WEB_PORT=$(read_cfg "$CONFIG" network.web_port); WEB_PORT=${WEB_PORT:-8443}
PULL_POLICY=always; case "$IMAGE" in ghcr.io/*) ;; *) PULL_POLICY=missing;; esac   # 非 ghcr 镜像（本地/CI）不拉远端
SSH_PUBLISH=$(read_cfg "$CONFIG" network.ssh_bind); SSH_PUBLISH=${SSH_PUBLISH:-2222}
cat > "$ENVF" <<EOF
DEVBOX_IMAGE=$IMAGE
PULL_POLICY=$PULL_POLICY
DEVBOX_NAME=$PROJECT
CONFIG_FILE=$HOST_SRC/devbox-data/config.yaml
WEB_PORT=$WEB_PORT
SSH_PUBLISH=$SSH_PUBLISH
GH_TOKEN=${GH_TOKEN:-}
CONFIG_REPO=$BACKUP_REPO
CONFIG_BRANCH=$BACKUP_BRANCH
CONFIG_FROM_BACKUP=
TZ=Asia/Shanghai
EOF
chmod 600 "$ENVF"
say "渲染完成 $ENVF（CONFIG_FILE 按宿主绝对路径注入 compose）"

say "compose 拉起（devbox 单容器，端口 $WEB_PORT / SSH $SSH_PUBLISH）"
docker compose -f "$KIT/docker-compose.yml" --env-file "$ENVF" -p "$PROJECT" up -d --force-recreate \
  || die "compose 拉起失败（回查：docker compose -f $KIT/docker-compose.yml --env-file $ENVF -p devbox-ssh up -d）"

# ---- 5. verify + 凭证清单 -------------------------------------------------------
say "等待 healthy（最长 60s）"
for i in $(seq 1 45); do
  st=$(docker inspect "$PROJECT" --format '{{.State.Health.Status}}' 2>/dev/null || echo starting)
  [ "$st" = "healthy" ] && break
  sleep 2
done
[ "$st" = "healthy" ] || warn "容器未达 healthy（当前 $st）——verify 可后补：docker run --rm $KIT 镜像 verify"

say "服务自检"
docker exec "$PROJECT" /usr/local/share/devbox/tools/v21/verify all 2>&1 | tail -8 || warn "verify 未全绿（服务可能仍在启动）"

# 凭证清单
WEB_PASS=$(read_cfg "$CONFIG" auth.portal_password)
SSH_PASS=$(read_cfg "$CONFIG" auth.users.0.password)
LAN_IP=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -1)
cat <<EOF

===================== 部署完成 =====================
面板:  https://${LAN_IP:-<本机IP>}:${WEB_PORT}   密码: ${WEB_PASS:-(见 $CONFIG)}
SSH:   ssh -p ${SSH_PUBLISH##*:} dev@${LAN_IP:-<本机IP>}   密码: ${SSH_PASS:-(见 $CONFIG)}
配置:  $CONFIG （备份: devbox-backup@${BACKUP_BRANCH}:${BACKUP_PATH_PREFIX}/config.${SHORT}.*.yaml）
产物:  $HOST_SRC/devbox-data/ （属主已按 DEVBOX_UID/GID 对齐）
卸载:  docker compose -f <kit镜像> --env-file $ENVF -p '$PROJECT' down
=====================================================
EOF
[ -n "${DEVBOX_UID:-}" ] && chown -R "${DEVBOX_UID}:${DEVBOX_GID:-${DEVBOX_UID}}" "$DATA" 2>/dev/null
say "完成"
