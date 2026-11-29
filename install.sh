#!/bin/sh
# devbox 单脚本安装器（T22.5）——免克隆仓库，拉镜像即用
# 用法：curl -fsSL https://raw.githubusercontent.com/zeek-zhao/ai-docker/main/install.sh | sh
#   或下载后：./install.sh [--port N] [--ssh-port N] [--no-tls] [--no-dsh] [--no-magpie] [--no-tailscale] [--uninstall] [--yes]
# 全部参数可用环境变量覆盖（无变量则自动推断）：
#   HOST_UID/HOST_GID（默认 id -u/-g）、WEB_PORT（默认 8080，占用自动 +1）、SSH_PORT（默认 2222，同上）
#   ENABLE_TLS（默认 1，自签 https；tmux 拖选即复制需 secure context）、ENABLE_DSH/MAGPIE/TAILSCALE（默认 1）
#   TS_HOSTNAME（默认本机 hostname 短名）、DEV_PASSWORD/ROOT_PASSWORD（默认留空=容器自动生成 24 位随机）
#   DEVBOX_KEY_FILE（默认 ~/.devbox/key.txt，存在则自动挂载启用加密相关功能）
set -eu
IMAGE="${DEVBOX_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}"
NAME="${DEVBOX_NAME:-devbox}"
DIR="${DEVBOX_DIR:-$HOME/.devbox}"
WAIT="${DEVBOX_WAIT_SEC:-120}"

usage() { grep '^#' "$0" | head -20; exit 0; }
ACT=up
while [ $# -gt 0 ]; do
  case "$1" in
    --port) WEB_PORT="$2"; shift 2;;
    --ssh-port) SSH_PORT="$2"; shift 2;;
    --no-tls) ENABLE_TLS=0; shift;;
    --no-dsh) ENABLE_DSH=0; shift;;
    --no-magpie) ENABLE_MAGPIE=0; shift;;
    --no-tailscale) ENABLE_TAILSCALE=0; shift;;
    --yes|-y) SKIP_CONFIRM=1; shift;;
    --uninstall) ACT=uninstall; shift;;
    -h|--help) usage;;
    *) echo "未知参数: $1（--help 查看用法）"; exit 1;;
  esac
done

command -v docker >/dev/null 2>&1 || { echo "[!] 未检测到 docker，请先安装：https://docs.docker.com/engine/install/"; exit 1; }

if [ "$ACT" = "uninstall" ]; then
  # 仅卸载本脚本安装的实例（安装目录内必有 compose.yaml）；防误伤手工部署（M22 实测教训）
  if [ ! -f "$DIR/compose.yaml" ]; then
    echo "[!] 未在 $DIR 发现本脚本安装的实例（compose.yaml 缺失），拒绝盲卸载。"
    echo "    手工部署请在原目录执行 docker compose down；如确需按项目名清理：docker compose -p $NAME down"
    exit 1
  fi
  echo ">> 停止并移除容器/网络（数据卷 devbox-tailscale 保留，加 -v 可删）"
  docker compose -p "$NAME" --project-directory "$DIR" down 2>/dev/null || true
  echo ">> 完全清理：docker compose -p $NAME --project-directory $DIR down -v && rm -rf $DIR"
  exit 0
fi

HOST_UID="${HOST_UID:-$(id -u 2>/dev/null || echo 1000)}"
HOST_GID="${HOST_GID:-$(id -g 2>/dev/null || echo 1000)}"
WEB_PORT="${WEB_PORT:-8080}"; SSH_PORT="${SSH_PORT:-2222}"
free_port() { # 端口被占则 +1 递增探测
  _p="$1"
  while docker ps --format '{{.Ports}}' 2>/dev/null | grep -q ":$_p->" || (command -v ss >/dev/null 2>&1 && ss -tln 2>/dev/null | grep -q ":$_p "); do
    echo "   端口 $_p 已被占用，尝试 $((_p+1))" >&2; _p=$((_p+1))
  done
  echo "$_p"
}
WEB_PORT=$(free_port "$WEB_PORT"); SSH_PORT=$(free_port "$SSH_PORT")
ENABLE_TLS="${ENABLE_TLS:-1}"; ENABLE_DSH="${ENABLE_DSH:-1}"; ENABLE_MAGPIE="${ENABLE_MAGPIE:-1}"; ENABLE_TAILSCALE="${ENABLE_TAILSCALE:-1}"
TS_HOSTNAME="${TS_HOSTNAME:-$(hostname -s 2>/dev/null || echo devbox)}"
KEY_SRC="${DEVBOX_KEY_FILE:-$DIR/key.txt}"

echo "=============================================="
echo " DevBox 一键安装（镜像 $IMAGE）"
echo "=============================================="
echo " 用户映射: UID=$HOST_UID GID=$HOST_GID（自动推断，可用 env 覆盖）"
echo " 端口: WEB=$WEB_PORT SSH=$SSH_PORT（占用自动避让）"
echo " TLS: $([ "$ENABLE_TLS" = 1 ] && echo '启用（自签 https，浏览器首次访问需信任证书）' || echo '关闭（http）')"
echo " DSH/Magpie/Tailscale: $ENABLE_DSH/$ENABLE_MAGPIE/$ENABLE_TAILSCALE  主机名: $TS_HOSTNAME"
[ -f "$KEY_SRC" ] && echo " 密钥: $KEY_SRC（将挂载，加密相关功能启用）" || echo " 密钥: 未提供 $KEY_SRC"

if [ -f "$KEY_SRC" ]; then mkdir -p "$DIR/secrets"; cp "$KEY_SRC" "$DIR/secrets/key.txt"; chmod 600 "$DIR/secrets/key.txt"; fi

if docker ps -a --format '{{.Names}}' | grep -qx "$NAME"; then
  echo "[!] 检测到已存在同名容器 \"$NAME\"（可能属于其他 DevBox 实例）。"
  echo "    如需多实例：用 DEVBOX_NAME=<新名> 区分；如需重装：$0 --uninstall 后再运行。"
  exit 1
fi

echo ">> 拉取镜像（首次约数分钟）..."
docker pull "$IMAGE" >/dev/null
mkdir -p "$DIR"
echo ">> 从镜像导出部署模板（脱离仓库）..."
docker run --rm --entrypoint cat "$IMAGE" /opt/devbox/compose.yaml > "$DIR/compose.yaml"
if [ ! -s "$DIR/compose.yaml" ]; then echo "[!] 模板导出失败"; exit 1; fi
if [ ! -f "$DIR/secrets/key.txt" ]; then
  sed -i '/key.txt:\/run\/devbox\/key.txt/d' "$DIR/compose.yaml" 2>/dev/null || sed -i '' '/key.txt:\/run\/devbox\/key.txt/d' "$DIR/compose.yaml"
  # 删行后清空的 volumes: 键改为 []（如 ts-cleanup 服务仅剩该挂载时），否则 compose 校验失败
  awk 'BEGIN{buf=""}
  {
    if (buf != "") {
      if ($0 ~ /^[[:space:]]*-[[:space:]]/ || $0 ~ /^[[:space:]]*#/) { print buf; print $0; buf=""; next }
      sub(/:[[:space:]]*$/, ": []", buf); print buf; print $0; buf=""; next
    }
    if ($0 ~ /^[[:space:]]+volumes:[[:space:]]*$/) { buf=$0; next }
    print $0
  }
  END{ if (buf != "") { sub(/:[[:space:]]*$/, ": []", buf); print buf } }' "$DIR/compose.yaml" > "$DIR/compose.yaml.tmp" && mv "$DIR/compose.yaml.tmp" "$DIR/compose.yaml"
  echo "=============================================="
  echo "!! 未提供 key，加密相关功能无法使用"
  echo "   受影响功能：1) Tailscale 组网  2) 加密配置还原  3) ts-cleanup API  4) magpie 备份解密"
  echo "   将 key.txt 放到 $DIR/key.txt 后重新运行即可启用"
  echo "=============================================="
  if [ "${SKIP_CONFIRM:-0}" != 1 ] && [ -t 0 ]; then
    printf "10 秒后自动继续，按回车立即继续: "; read -t 10 _r || true
  fi
fi

cat > "$DIR/.env" <<ENVEOF
DEVBOX_NAME=$NAME
HOST_UID=$HOST_UID
HOST_GID=$HOST_GID
WEB_PORT=$WEB_PORT
SSH_PORT=$SSH_PORT
ENABLE_TLS=$ENABLE_TLS
ENABLE_DSH=$ENABLE_DSH
ENABLE_MAGPIE=$ENABLE_MAGPIE
ENABLE_TAILSCALE=$ENABLE_TAILSCALE
TS_HOSTNAME=$TS_HOSTNAME
ENVEOF

echo ">> 启动容器..."
docker compose -p "$NAME" --project-directory "$DIR" up -d
echo ">> 等待就绪（最长 ${WAIT}s）..."
_i=0
while [ "$_i" -lt "$WAIT" ]; do
  H=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}unknown{{end}}' "$NAME" 2>/dev/null || echo missing)
  [ "$H" = healthy ] && break
  _i=$((_i+2)); sleep 2
done
SCHEME=$([ "$ENABLE_TLS" = 1 ] && echo https || echo http)
echo "=============================================="
echo " DevBox 已就绪：$SCHEME://127.0.0.1:$WEB_PORT/"
echo " 登录凭证与全部服务入口：docker exec $NAME cat /run/devbox/SERVICES.md"
echo " SSH: ssh -p $SSH_PORT dev@<宿主IP>（密码同上；root 禁登）"
echo " 管理: docker logs -f $NAME ｜ 卸载: $0 --uninstall"
echo "=============================================="
[ "$H" = healthy ] || echo "[!] 等待超时（状态=$H），查看日志: docker logs $NAME"
