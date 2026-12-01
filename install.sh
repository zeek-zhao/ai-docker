#!/bin/sh
# devbox 单脚本安装器（T22.5）——免克隆仓库，拉镜像即用
# 用法：curl -fsSL https://raw.githubusercontent.com/zeek-zhao/ai-docker/main/install.sh | sh
#   或下载后：./install.sh [--port N] [--ssh-port N] [--no-tls] [--no-dsh] [--no-magpie] [--no-tailscale] [--uninstall] [--enable-key]
# 全部参数可用环境变量覆盖（无变量则自动推断）：
#   HOST_UID/HOST_GID（默认 id -u/-g）、WEB_PORT（默认 8080，占用自动 +1）、SSH_PORT（默认 2222，同上）
#   ENABLE_TLS（默认 1，自签 https；tmux 拖选即复制需 secure context）、ENABLE_DSH/MAGPIE/TAILSCALE（默认 1）
#   TS_HOSTNAME（默认本机 hostname 短名）、DEV_PASSWORD/ROOT_PASSWORD（默认留空=容器自动生成 24 位随机）
#   密钥：安装过程交互询问 key 文件完整路径（必答；输入 skip 可跳过加密功能）
#   注意：本脚本要求可交互终端；所有配置必须人工确认，无 TTY 将报错退出
set -eu
IMAGE="${DEVBOX_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}"
NAME="${DEVBOX_NAME:-devbox}"
DIR="${DEVBOX_DIR:-}"  # 默认 $REAL_HOME/.devbox（见下方 sudo 防护段）
WAIT="${DEVBOX_WAIT_SEC:-120}"

usage() { grep '^#' "$0" | head -20; exit 0; }
ACT=up
while [ $# -gt 0 ]; do
  case "$1" in
    --port) WEB_PORT="$2"; shift 2;;
    --ssh-port) SSH_PORT="$2"; shift 2;;
    --env-key)  # M26：跳问覆盖（KEY=VAL），问答默认值即该值
      case "$2" in *[!A-Za-z0-9_=./:@-]*|"") echo "[!] --env-key 仅支持 KEY=VAL 形式"; exit 1;; esac
      _ek="${2%%=*}"; _ev="${2#*=}"
      case "$_ek" in *[!A-Z_]*|"") echo "[!] --env-key 变量名仅允许大写字母/下划线"; exit 1;; esac
      eval "export $_ek=\$_ev"; shift 2;;
    --no-tls) ENABLE_TLS=0; shift;;
    --no-dsh) ENABLE_DSH=0; shift;;
    --no-magpie) ENABLE_MAGPIE=0; shift;;
    --no-tailscale) ENABLE_TAILSCALE=0; shift;;
    --uninstall) ACT=uninstall; shift;;
    --enable-key) ACT=enable-key; shift;;
    -h|--help) usage;;
    --yes|-y) echo "[!] --yes/-y 已移除：M28 起所有选项必须交互确认，无 TTY 将报错退出。"; exit 1;;
    *) echo "未知参数: $1（--help 查看用法）"; exit 1;;
  esac
done

command -v docker >/dev/null 2>&1 || { echo "[!] 未检测到 docker，请先安装：https://docs.docker.com/engine/install/"; exit 1; }

# M28：强制交互——无可用终端直接报错退出，绝不静默采用默认值
has_tty() { { true </dev/tty; } 2>/dev/null && { true >/dev/tty; } 2>/dev/null; }
if [ "$ACT" = "up" ] && ! has_tty; then
  echo "[!] 当前环境无法交互输入（如 curl|sh 管道/CI）。本安装器要求逐项人工确认，已退出。"
  echo "    请下载后执行：curl -fsSL <url> -o install.sh && sh install.sh"
  exit 1
fi

# sudo/root 运行防护（M23-1）：文件属主/目录/UID 推断一律归属真实用户
REAL_USER="$(id -un 2>/dev/null || echo nobody)"; REAL_UID="$(id -u 2>/dev/null || echo 1000)"; REAL_GID="$(id -g 2>/dev/null || echo 1000)"; REAL_HOME="$HOME"
if [ "$(id -u 2>/dev/null || echo 1)" = "0" ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
  REAL_USER="$SUDO_USER"; REAL_UID="$(id -u "$SUDO_USER" 2>/dev/null || echo 1000)"; REAL_GID="$(id -g "$SUDO_USER" 2>/dev/null || echo 1000)"
  REAL_HOME="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6)"; [ -n "$REAL_HOME" ] || REAL_HOME="/home/$SUDO_USER"
  echo ">> 检测到以 sudo/root 运行：目录与文件将归属真实用户 $REAL_USER (UID=$REAL_UID)"
  echo "   建议：sudo usermod -aG docker $REAL_USER 后重新登录，即可免 sudo 运行本脚本"
fi
[ -n "$DIR" ] || DIR="$REAL_HOME/.devbox"

if [ "$ACT" = "uninstall" ]; then
  # 仅卸载本脚本安装的实例（安装目录内必有 compose.yaml）；防误伤手工部署（M22 实测教训）
  if [ ! -f "$DIR/compose.yaml" ]; then
    echo "[!] 未在 $DIR 发现本脚本安装的实例（compose.yaml 缺失），拒绝盲卸载。"
    echo "    手工部署请在原目录执行 docker compose down；如确需按项目名清理：docker compose -p $NAME down"
    exit 1
  fi
  echo ">> 停止并移除容器/网络（数据卷 devbox-tailscale 保留，加 -v 可删）"
  docker compose -p "$NAME" --project-directory "$DIR" --env-file "$DIR/.env" down 2>/dev/null || true
  echo ">> 完全清理：docker compose -p $NAME --project-directory $DIR down -v && rm -rf $DIR"
  exit 0
fi

if [ "$ACT" = "enable-key" ]; then
  # M24：后期热启用加密功能（无需重跑安装）
  KEY_SRC="${DEVBOX_KEY_FILE:-$DIR/key.txt}"
  if [ ! -s "$KEY_SRC" ]; then
    echo "[!] 未在 $KEY_SRC 检测到非空 key.txt，无法启用。"; exit 1
  fi
  mkdir -p "$DIR/secrets"; cp "$KEY_SRC" "$DIR/secrets/key.txt"; chmod 600 "$DIR/secrets/key.txt"
  # 容器名以实例目录 .env 为准（多实例场景 DEVBOX_NAME env 缺省时不能误重启其他实例）
  CNAME="$(grep '^DEVBOX_NAME=' "$DIR/.env" 2>/dev/null | cut -d= -f2)"; [ -n "$CNAME" ] || CNAME="$NAME"
  echo ">> ✓ 密钥已就位（$(wc -c < "$DIR/secrets/key.txt") 字节），重启容器使加密功能生效..."
  docker restart "$CNAME" >/dev/null
  echo ">> 等待就绪（最长 ${WAIT}s）..."
  _i=0
  while [ "$_i" -lt "$WAIT" ]; do
    H=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}unknown{{end}}' "$CNAME" 2>/dev/null || echo missing)
    [ "$H" = healthy ] && break
    _i=$((_i+2)); sleep 2
  done
  [ "$H" = healthy ] && echo ">> ✓ 容器已就绪（恢复状态见: docker logs $CNAME | grep entrypoint）" \
    || { echo "[!] 等待超时（状态=$H），查看日志: docker logs $CNAME"; exit 1; }
  exit 0
fi

HOST_UID="${HOST_UID:-$REAL_UID}"
HOST_GID="${HOST_GID:-$REAL_GID}"
WEB_PORT="${WEB_PORT:-8080}"; SSH_PORT="${SSH_PORT:-2222}"
free_port() { # 端口被占则 +1 递增探测
  _p="$1"
  while docker ps --format '{{.Ports}}' 2>/dev/null | grep -q ":$_p->" || (command -v ss >/dev/null 2>&1 && ss -tln 2>/dev/null | grep -q ":$_p "); do
    echo "   端口 $_p 已被占用，尝试 $((_p+1))" >&2; _p=$((_p+1))
  done
  echo "$_p"
}
read_from_tty() { _a=""; read -r -t 30 _a </dev/tty 2>/dev/null && printf '%s' "$_a"; }
TTYMARK="${TMPDIR:-/tmp}/.devbox-tty-warn.$$"; trap 'rm -f "$TTYMARK"' EXIT INT TERM
tty_read() { # R34：set -e/-u 安全封装——read 失败（/dev/tty 被拒/超时）不终止脚本，回落未输入；提示按进程去重（文件标记，跨命令替换子 shell 有效）
  _a=""; _st=0
  if ! _a="$(read_from_tty)"; then
    _a=""; _st=1
    if [ ! -e "$TTYMARK" ]; then : > "$TTYMARK" 2>/dev/null || true
      echo ">> [提示] 终端输入通道不可用（curl|sh 受限环境常见）。" >&2
    fi
  fi
} # M26：-t 30 防管道喂尽后 read 永久阻塞（超时视为未输入回落默认）
ask_port() { # M28：交互必答（回车=确认默认值）；输入通道不可用即报错退出
  _name="$1"; _def="$2"
  _try=0
  while true; do
    printf "%s 端口 [回车/yes=%s，或输入自定义]: " "$_name" "$_def" >&2  # 提示走 stderr，stdout 只留返回值
    tty_read
    [ "$_st" -ne 0 ] && { echo "[!] 终端输入通道不可用，无法交互确认，退出。"; exit 1; }
    case "$_a" in
      ""|y|Y|yes|Yes|YES) echo "$_def"; return;;
      *[!0-9]*|0|"")
        _try=$((_try+1)); [ "$_try" -ge 2 ] && { echo "   两次无效输入，使用默认 $_def" >&2; echo "$_def"; return; }
        echo "   无效端口（需 1-65535 数字）" >&2;;
      *)
        if [ "$_a" -ge 1 ] && [ "$_a" -le 65535 ] 2>/dev/null; then echo "$_a"; return; fi
        _try=$((_try+1)); [ "$_try" -ge 2 ] && { echo "   两次无效输入，使用默认 $_def" >&2; echo "$_def"; return; }
        echo "   端口需为 1-65535" >&2;;
    esac
  done
}
WEB_PORT=$(ask_port "WEB" "$WEB_PORT"); WEB_PORT=$(free_port "$WEB_PORT")
SSH_PORT=$(ask_port "SSH" "$SSH_PORT"); SSH_PORT=$(free_port "$SSH_PORT")

# ---- M26/M28：.env 变量交互式配置（回车=确认默认值；全部人工确认，无 TTY 报错退出） ----
ask_var() { # M28：交互必答；输入通道不可用即报错退出（不留默认）
  _n="$1"; _d="$2"; _q="$3"; _m="${4:-general}"
  _try=0
  while :; do
    case "$_m" in
      pass) printf "%s [回车=%s] %s（输入不回显）: " "$_n" "$_d" "$_q" >&2
            _a=""; _st=0
            # POSIX /bin/sh 不支持 read -s；用 stty 控制回显，并确保所有路径恢复终端。
            if ! has_tty; then
              echo "[!] 终端输入通道不可用，退出。"; exit 1
            fi
            _stty_state="$(stty -g </dev/tty 2>/dev/null || true)"
            if [ -n "$_stty_state" ] && stty -echo </dev/tty 2>/dev/null; then
              if IFS= read -r _a </dev/tty; then _st=0; else _st=1; _a=""; fi
              stty "$_stty_state" </dev/tty 2>/dev/null || true
              printf '\n' >&2
            else
              echo "[!] 终端不支持回显控制，退出。"; exit 1
            fi
            echo "${_a:-}"; return;
            echo "${_a:-}"; return;;
      yn)   printf "%s [回车=%s] %s(y/n): " "$_n" "$_d" "$_q" >&2
            tty_read
            [ "$_st" -ne 0 ] && { echo "[!] 终端输入通道不可用，退出。"; exit 1; }
            case "$_a" in ""|y|Y|yes|n|N|no) ;; *)
              _try=$((_try+1)); [ "$_try" -ge 2 ] && { echo "   两次无效输入，使用默认 $_d" >&2; echo "$_d"; return; }
              echo "   无效输入（y/n）" >&2; continue;; esac
            case "$_a" in n|N|no) echo 0;; *) echo "${_d:-1}";; esac; return;;
      *)    printf "%s [回车=%s] %s: " "$_n" "$_d" "$_q" >&2
            tty_read
            [ "$_st" -ne 0 ] && { echo "$_d"; return; }
            echo "${_a:-$_d}"; return;;
    esac
  done
}
LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"; LAN_IP="${LAN_IP:-127.0.0.1}"
DEV_USER="${DEV_USER:-dev}"; TZ="${TZ:-Asia/Shanghai}"
TS_HOSTNAME="${TS_HOSTNAME:-$(hostname -s 2>/dev/null || echo devbox)}"
DEV_PASSWORD=$(ask_var "DEV_PASSWORD" "" "网页/SSH 登录密码（回车=自动生成 24 位随机并固定）" pass)
if [ -z "$DEV_PASSWORD" ]; then
  DEV_PASSWORD="$(head -c24 /dev/urandom 2>/dev/null | base64 | tr -d '+/=' | cut -c1-24)"; DEV_PW_SRC=随机生成
else
  DEV_PW_SRC=自设
fi
ROOT_PASSWORD=$(ask_var "ROOT_PASSWORD" "留空=随机24位" "root 密码（建议留空）" pass)
PUBLIC_URL=$(ask_var "PUBLIC_URL" "http://$LAN_IP:$WEB_PORT" "对外地址（DSH token 链接用；NAT/远程环境必配）")
ENABLE_DSH=$(ask_var "ENABLE_DSH" "${ENABLE_DSH:-1}" "启用 DSH（/dsh/）" yn)
ENABLE_MAGPIE=$(ask_var "ENABLE_MAGPIE" "${ENABLE_MAGPIE:-1}" "启用 Magpie（/magpie/ 面板+网关）" yn)
ENABLE_TAILSCALE=$(ask_var "ENABLE_TAILSCALE" "${ENABLE_TAILSCALE:-1}" "启用 Tailscale（密钥/密文链路）" yn)
TS_HOSTNAME=$(ask_var "TS_HOSTNAME" "$TS_HOSTNAME" "Tailscale 机器名（多实例须唯一）")
DEVBOX_EXTRA_TRUSTED_HOSTS=$(ask_var "DEVBOX_EXTRA_TRUSTED_HOSTS" "" "额外信任域名/IP（空格分隔；如域名、公网 IP、ts.net FQDN；回车=跳过）")
MAGPIE_WEB_KEY="${MAGPIE_WEB_KEY:-$(head -c12 /dev/urandom 2>/dev/null | base64 2>/dev/null | tr -d '+/=' | cut -c1-16)}"; MAGPIE_WEB_KEY="${MAGPIE_WEB_KEY:-devbox-magpie-key}"
MAGPIE_WEB_KEY=$(ask_var "MAGPIE_WEB_KEY" "$MAGPIE_WEB_KEY" "Magpie 面板访问 key")
TAILSCALE_API_KEY=$(ask_var "TAILSCALE_API_KEY" "留空=内置密文" "Tailscale 管理台 API token（同名设备清理）" general)
case "$TAILSCALE_API_KEY" in 留空*|"") TAILSCALE_API_KEY="";; esac
TZ=$(ask_var "TZ" "${TZ:-Asia/Shanghai}" "容器时区")
ENABLE_TLS=$(ask_var "ENABLE_TLS" "${ENABLE_TLS:-1}" "启用自签 HTTPS（tmux 拖选复制需 secure context）" yn)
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

if [ -f "$DIR/.env" ] && grep -q '^DEVBOX_NAME=' "$DIR/.env" && [ "$(grep '^DEVBOX_NAME=' "$DIR/.env" | cut -d= -f2)" != "$NAME" ]; then
  echo "[!] 安装目录 $DIR 已被实例 \"$(grep '^DEVBOX_NAME=' "$DIR/.env" | cut -d= -f2)\" 占用（.env 不匹配）。"
  echo "    多实例请指定 DEVBOX_DIR=<独立目录> DEVBOX_NAME=<新名>；或先 $0 --uninstall 清理原实例。"
  exit 1
fi
if docker ps -a --format '{{.Names}}' | grep -qx "$NAME"; then
  echo "[!] 检测到已存在同名容器 \"$NAME\"（可能属于其他 DevBox 实例）。"
  if ! has_tty; then
    echo "[!] 无法交互（无可用终端）。多实例请用 DEVBOX_NAME=<新名>；重装请先 $0 --uninstall。"; exit 1
  fi
  printf "输入新实例名继续安装（q/回车=退出）: "
  tty_read; _new="$_a"
  case "$_new" in ""|q|Q|quit) echo ">> 已退出，未做任何变更。"; exit 0;; esac
  case "$_new" in *[!a-zA-Z0-9_.-]*|"") echo "[!] 实例名仅允许字母/数字/._-，退出。"; exit 1;; esac
  if docker ps -a --format '{{.Names}}' | grep -qx "$_new"; then echo "[!] 容器名 \"$_new\" 也已存在，退出。"; exit 1; fi
  if [ -f "$REAL_HOME/.devbox/$_new/.env" ] || [ -f "$REAL_HOME/.devbox/$_new/compose.yaml" ]; then
    echo "[!] 目录 $REAL_HOME/.devbox/$_new 已被占用，退出（可改用 DEVBOX_DIR 指定独立目录）。"; exit 1
  fi
  NAME="$_new"; DIR="$REAL_HOME/.devbox/$_new"; KEY_SRC="$DIR/key.txt"
  echo ">> 将以实例名 \"$NAME\"（目录 $DIR）继续安装。"
fi

# M26/M28：完整配置摘要 + 确认（回车=开始 / e=逐项重改 / q=退出）
_pwdisp() { [ -n "$1" ] && echo "已自定义" || echo "随机生成"; }
_mkkdisp() { [ ${#MAGPIE_WEB_KEY} -ge 16 ] && echo "${MAGPIE_WEB_KEY%????????????}********" || echo "$MAGPIE_WEB_KEY"; }
_round=0
while [ "$_round" -lt 3 ]; do
  cat >&2 <<SUMMARY
------------------ 配置摘要 ------------------
 端口: WEB=$WEB_PORT($([ "$ENABLE_TLS" = 1 ] && echo https || echo http)) SSH=$SSH_PORT   主机名: $TS_HOSTNAME   时区: $TZ
 账号: dev（密码=$(_pwdisp "$DEV_PASSWORD")） root（密码=$(_pwdisp "$ROOT_PASSWORD")）  UID/GID=$HOST_UID/$HOST_GID
 功能: DSH=$ENABLE_DSH Magpie=$ENABLE_MAGPIE Tailscale=$ENABLE_TAILSCALE   MagpieKey=$(_mkkdisp)
 对外地址: $PUBLIC_URL   TS_API: $([ -n "$TAILSCALE_API_KEY" ] && echo 已配置 || echo 内置密文)
 低频项(默认): IMAGE=$IMAGE USER=$DEV_USER TS_AGE_KEY=${TS_AGE_KEY_FILE:-/run/devbox/key.txt}
----------------------------------------------
SUMMARY
  printf "确认开始安装？[回车=开始 / e=逐项重改 / q=退出]: "
  tty_read; _c="$_a"
  [ "$_st" -ne 0 ] && { echo ">> 输入不可用，已取消。"; exit 0; }
  case "$_c" in
    ""|y|Y|yes|Y|YES) break;;
    q|Q|quit) echo ">> 已取消，未做任何变更。"; exit 0;;
    e|E)
      WEB_PORT=$(free_port "$(ask_port "WEB" "$WEB_PORT")")
      SSH_PORT=$(free_port "$(ask_port "SSH" "$SSH_PORT")")
      DEV_PASSWORD=$(ask_var "DEV_PASSWORD" "$DEV_PASSWORD" "网页/SSH 登录密码" pass)
      ROOT_PASSWORD=$(ask_var "ROOT_PASSWORD" "$ROOT_PASSWORD" "root 密码（建议留空）" pass)
      PUBLIC_URL=$(ask_var "PUBLIC_URL" "$PUBLIC_URL" "对外地址（DSH token 链接用）")
      ENABLE_DSH=$(ask_var "ENABLE_DSH" "$ENABLE_DSH" "启用 DSH（/dsh/）" yn)
      ENABLE_MAGPIE=$(ask_var "ENABLE_MAGPIE" "$ENABLE_MAGPIE" "启用 Magpie（/magpie/）" yn)
      ENABLE_TAILSCALE=$(ask_var "ENABLE_TAILSCALE" "$ENABLE_TAILSCALE" "启用 Tailscale" yn)
      TS_HOSTNAME=$(ask_var "TS_HOSTNAME" "$TS_HOSTNAME" "Tailscale 机器名（多实例须唯一）")
DEVBOX_EXTRA_TRUSTED_HOSTS=$(ask_var "DEVBOX_EXTRA_TRUSTED_HOSTS" "" "额外信任域名/IP（空格分隔；如域名、公网 IP、ts.net FQDN；回车=跳过）")
      MAGPIE_WEB_KEY=$(ask_var "MAGPIE_WEB_KEY" "$MAGPIE_WEB_KEY" "Magpie 面板访问 key")
      TAILSCALE_API_KEY=$(ask_var "TAILSCALE_API_KEY" "$TAILSCALE_API_KEY" "Tailscale 管理台 API token")
      continue;;
    *) echo ">> 无效输入（回车/e/q）" >&2; _round=$((_round-1)); continue;;
  esac
done
[ "$_round" -ge 3 ] && { echo ">> 重改已达 3 轮上限，取消安装（请用 --env-key 传参后重试）。"; exit 0; }

echo ">> 拉取镜像（首次约数分钟）..."
docker pull "$IMAGE" >/dev/null
mkdir -p "$DIR"
echo ">> 从镜像导出部署模板（脱离仓库）..."
docker run --rm --entrypoint cat "$IMAGE" /opt/devbox/compose.yaml > "$DIR/compose.yaml"
if [ ! -s "$DIR/compose.yaml" ]; then echo "[!] 模板导出失败"; exit 1; fi
# M28：密钥处理——交互询问 key 文件完整路径（不猜测、不搜索；skip 可跳过加密功能）
KEY_OK=0
while true; do
  printf "请输入 age 私钥 key.txt 的完整路径（输入 skip 跳过加密功能）: "
  tty_read; _kp="$_a"
  [ "$_st" -ne 0 ] && { echo "[!] 终端输入通道不可用，退出。"; exit 1; }
  case "$_kp" in
    skip|SKIP|Skip)
      mkdir -p "$DIR/secrets"; : > "$DIR/secrets/key.txt"; chmod 600 "$DIR/secrets/key.txt"
      echo ">> 已跳过加密功能（占位已挂载）；后期启用：$0 --enable-key"
      break;;
    *)
      if [ -s "$_kp" ]; then
        # M33 O4：格式预校验——age 私钥首行必须是 AGE-SECRET-KEY- 前缀，防贴错文件
        if ! head -c 64 "$_kp" | grep -q 'AGE-SECRET-KEY-1'; then
          echo "[!] 内容不是 age 私钥格式（缺少 AGE-SECRET-KEY- 头），请确认文件：$_kp"
          continue
        fi
        mkdir -p "$DIR/secrets"; cp "$_kp" "$DIR/secrets/key.txt"; chmod 600 "$DIR/secrets/key.txt"
        case "$(stat -c '%a' "$DIR/secrets/key.txt" 2>/dev/null)" in
          600) : ;;
          *) chmod 600 "$DIR/secrets/key.txt" 2>/dev/null || echo "[i] 提示：无法收紧权限，请手动 chmod 600 $DIR/secrets/key.txt";;
        esac
        echo ">> ✓ 密钥已就位（$(wc -c < "$DIR/secrets/key.txt") 字节，权限 600），加密相关功能启用"
        KEY_OK=1; break
      fi
      echo "[!] 文件不存在或为空：$_kp，请重新输入完整路径";;
  esac
done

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
DEV_USER=$DEV_USER
DEV_PASSWORD=$DEV_PASSWORD
ROOT_PASSWORD=$ROOT_PASSWORD
PUBLIC_URL=$PUBLIC_URL
MAGPIE_WEB_KEY=$MAGPIE_WEB_KEY
DEVBOX_EXTRA_TRUSTED_HOSTS=$DEVBOX_EXTRA_TRUSTED_HOSTS
TAILSCALE_API_KEY=$TAILSCALE_API_KEY
TZ=$TZ
ENVEOF
chmod 600 "$DIR/.env"

echo ">> 启动容器..."
# 隔离调用方 shell 环境对 compose interpolation 的覆盖（模板变量唯一来源=.env；同名问名切换后 shell 值≠.env 值）
unset DEVBOX_NAME DEVBOX_DIR 2>/dev/null || true
docker compose -p "$NAME" --project-directory "$DIR" --env-file "$DIR/.env" up -d
echo ">> 等待就绪（最长 ${WAIT}s）..."
_i=0
while [ "$_i" -lt "$WAIT" ]; do
  H=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}unknown{{end}}' "$NAME" 2>/dev/null || echo missing)
  [ "$H" = healthy ] && break
  _i=$((_i+2)); sleep 2
done
if [ "$(id -u 2>/dev/null || echo 1)" = "0" ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
  chown -R "$REAL_UID:$REAL_GID" "$DIR" 2>/dev/null || true
  echo ">> 已将 $DIR 属主归还 $REAL_USER ($REAL_UID:$REAL_GID)"
fi
# M25：汇总文件由 entrypoint 在 DSH token 抓取后生成（healthy 后仍需数十秒），等它就绪再打印完成信息
_i=0
while [ "$_i" -lt 90 ]; do
  docker exec "$NAME" test -f /run/devbox/SERVICES.md >/dev/null 2>&1 && break
  _i=$((_i+3)); sleep 3
done
SCHEME=$([ "$ENABLE_TLS" = 1 ] && echo https || echo http)
PUBLIC_URL_HOST="$(printf '%s' "$PUBLIC_URL" | sed -E 's|^https?://([^/:]+).*|\1|')"
[ -n "$PUBLIC_URL_HOST" ] || PUBLIC_URL_HOST="127.0.0.1"
BASE="$SCHEME://$PUBLIC_URL_HOST:$WEB_PORT"
DEV_PW=$(docker exec "$NAME" sh -c "grep -oP 'dev / \\K[^ ]+' /run/devbox/SERVICES.md 2>/dev/null | head -1" 2>/dev/null || echo "见 SERVICES.md")
DSH_URL=$(docker exec "$NAME" cat /run/devbox/dsh/url.txt 2>/dev/null || echo "（稍后生成：docker exec $NAME cat /run/devbox/dsh/url.txt）")
echo "=============================================="
echo " DevBox 已就绪：$BASE/"
echo " 登录密码（dev 用户）：$DEV_PW（来源：${DEV_PW_SRC:-自设}；固定不变，见 $DIR/.env）"
# M29：绑定信任来源汇总（宿主侧探测：局域网 IP/Tailscale/PUBLIC_URL/用户额外项；容器内探测另见 trusted-hosts.txt）
_TH_LIST="$PUBLIC_URL_HOST"
for _ip in $(hostname -I 2>/dev/null | tr ' ' '\n' | grep -v '^$'); do
  case " $_TH_LIST " in *" $_ip "*) ;; *) _TH_LIST="$_TH_LIST $_ip";; esac
done
_TSH="$(docker exec "$NAME" cat /run/devbox/dsh/trusted-hosts.txt 2>/dev/null | tr '\n' ' ' || true)"
[ -n "$_TSH" ] && _TH_LIST="$_TH_LIST $_TSH"
_TH_N=$(printf '%s\n' $_TH_LIST | tr ' ' '\n' | sed '/^$/d' | sort -u | grep -c . || true)
echo " DSH 绑定信任来源 $_TH_N 个：$(printf '%s\n' $_TH_LIST | tr ' ' '\n' | sed '/^$/d' | sort -u | tr '\n' ' ')"
[ "$ENABLE_DSH" = "1" ] && echo " DSH 登录链接：$DSH_URL"
[ "$ENABLE_MAGPIE" = "1" ] && echo " Magpie：$BASE/magpie/?k=<MAGPIE_WEB_KEY>（key 见 .env）"
[ "$ENABLE_TLS" = "1" ] && echo " HTTPS 访问（自签证书）：$BASE/ ｜ $BASE/term/ ｜ $BASE/file-share/$( [ "$ENABLE_MAGPIE" = 1 ] && echo " ｜ $BASE/magpie/" )"
[ "$ENABLE_TLS" = 0 ] && echo " HTTP 访问：$BASE/ ｜ $BASE/term/ ｜ $BASE/file-share/$( [ "$ENABLE_MAGPIE" = 1 ] && echo " ｜ $BASE/magpie/" )"
echo " 全部服务入口：docker exec $NAME cat /run/devbox/SERVICES.md"
echo " SSH: ssh -p $SSH_PORT dev@<宿主IP>（密码同上；root 禁登）"
echo " 管理: docker logs -f $NAME ｜ 卸载: $0 --uninstall"
echo "----------------------------------------------"
echo " 验证测试（在哪里执行、怎么看结果）："
echo "   1) 功能自检（32 项，PASS=通过/FAIL=失败）："
echo "      docker exec $NAME bats /usr/local/share/devbox/tests/smoke.bats"
echo "   2) 启动与恢复状态（含 Tailscale/密钥链路日志）："
echo "      docker logs $NAME | grep entrypoint"
echo "   3) 加密功能后期启用：$0 --enable-key"
echo "=============================================="
[ "$H" = healthy ] || echo "[!] 等待超时（状态=$H），查看日志: docker logs $NAME"
