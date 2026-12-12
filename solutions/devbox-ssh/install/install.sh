#!/bin/sh
# 代码目录：solutions/devbox/install/（v10 D1~D3：安装器随 devbox 方案归位）
# 分支：deploy/workbuddy
# 用途：devbox 单脚本安装器——免克隆仓库、拉 GHCR 镜像即用（交互/参数双模式）
# 用法（双模式）：
#   交互模式：curl -fsSL https://raw.githubusercontent.com/zeek-zhao/ai-docker/main/solutions/devbox/install/install.sh | sh
#             或下载后：./install.sh [--port N] [--ssh-port N] [--no-tls] [--no-dsh] [--no-magpie] [--no-tailscale] [--uninstall] [--purge]
#   非交互模式：./install.sh -f install.env --non-interactive      （CI/自动化，无 TTY）
#   指定形态：./install.sh --profile local|workbuddy [--config-dir <path>]  （开关默认值取自 config/profiles/<name>.env）
#   自动判定：有 TTY 走交互向导；无 TTY 且给了 -f 走非交互；无 TTY 且无 -f 报错退出。
# 全部参数可用环境变量覆盖（无变量则自动推断）：
#   HOST_UID/HOST_GID（默认 id -u/-g）、WEB_PORT（默认 8080，占用自动 +1）、SSH_PORT（默认 2222，同上）
#   ENABLE_TLS（默认 1，自签 https；tmux 拖选即复制需 secure context）、ENABLE_DSH/MAGPIE/TAILSCALE（默认 1）
#   TS_HOSTNAME（留空=按命名规则自动生成，见 tailscale-access.md）、DEV_PASSWORD/ROOT_PASSWORD（默认留空=容器自动生成 24 位随机）
#   Tailscale 凭证：交互问答或配置文件 TAILSCALE_API_KEY；未启用 Tailscale 时非必填。
# 配置文件（-f/--config）：KEY=VALUE 逐行（同 .env 口径），见 install.env.example。
#   非交互最小必填：DEVBOX_NAME、DEV_PASSWORD；启用 Tailscale 时另需 TAILSCALE_API_KEY。
#   非交互确认：需 --non-interactive 显式声明（等价于确认），或配置内 CONFIRM=yes。
set -eu
IMAGE="${DEVBOX_IMAGE:-ghcr.io/zeek-zhao/devbox:latest}"
NAME="${DEVBOX_NAME:-devbox}"
DIR="${DEVBOX_DIR:-}"  # 默认 $REAL_HOME/.devbox（见下方 sudo 防护段）
WAIT="${DEVBOX_WAIT_SEC:-120}"

usage() {  # X1：显式 heredoc，不再 grep 自身注释（避免头部注释改动导致帮助错位）
  cat <<'USAGE'
DevBox 一键安装器（免克隆仓库，拉 GHCR 镜像即用；交互/非交互双模式）

用法：
  install.sh [选项]                      交互安装（有 TTY 走向导）
  install.sh -f install.env --non-interactive   非交互安装（CI/自动化）
  install.sh --uninstall [--purge]       卸载（--purge 连数据卷与目录一并删除）
  install.sh -h|--help                   本帮助

常用选项：
  --port N            Web 端口（默认 8080，被占自动 +1）
  --ssh-port N        SSH 端口（默认 2222，同上）
  --profile NAME      部署形态 local|workbuddy（默认 local）
  --config-dir PATH   配置目录（默认 <安装目录>/config）
  --env-key K=V       跳问覆盖变量（如 TZ=UTC）
  --no-tls / --no-dsh / --no-magpie / --no-tailscale   关闭对应功能
  --non-interactive   非交互确认（需配合 -f 配置文件）

环境变量：DEVBOX_NAME / DEVBOX_DIR / DEVBOX_IMAGE / HOST_UID / HOST_GID /
  WEB_PORT / SSH_PORT / ENABLE_TLS / ENABLE_DSH / ENABLE_MAGPIE / ENABLE_TAILSCALE /
  TS_HOSTNAME / DEV_PASSWORD / ROOT_PASSWORD / MAGPIE_WEB_KEY / TAILSCALE_API_KEY /
  PUBLIC_URL / DEVBOX_EXTRA_TRUSTED_HOSTS / TZ

配置文件示例见同目录 install.env.example；详细说明见仓库
solutions/devbox/docs/guides/。
USAGE
  exit 0
}
ACT=up
NON_INTERACTIVE=0
CONFIG_FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --port) WEB_PORT="$2"; shift 2;;
    --ssh-port) SSH_PORT="$2"; shift 2;;
    -f|--config) CONFIG_FILE="$2"; shift 2;;
    --profile) DEVBOX_PROFILE="$2"; shift 2;;
    --config-dir) DEVBOX_CONFIG_DIR_ARG="$2"; shift 2;;
    --non-interactive) NON_INTERACTIVE=1; shift;;
    --env-key)  # M26：跳问覆盖（KEY=VAL），问答默认值即该值
      case "$2" in *[!A-Za-z0-9_=./:@-]*|"") echo "[!] --env-key 仅支持 KEY=VAL 形式"; exit 1;; esac
      _ek="${2%%=*}"; _ev="${2#*=}"
      case "$_ek" in *[!A-Z0-9_]*|"") echo "[!] --env-key 变量名仅允许大写字母/数字/下划线"; exit 1;; esac
      export "$_ek=$_ev"; shift 2;;  # W3/I2：禁用动态表达式求值，改为安全赋值
    --no-tls) ENABLE_TLS=0; shift;;
    --no-dsh) ENABLE_DSH=0; shift;;
    --no-magpie) ENABLE_MAGPIE=0; shift;;
    --no-tailscale) ENABLE_TAILSCALE=0; shift;;
    --uninstall) ACT=uninstall; shift;;
    --purge) PURGE=1; shift;;
    -h|--help) usage;;
    --yes|-y) echo "[!] --yes/-y 已移除：交互模式请逐项确认；非交互请用 -f <env-file> --non-interactive。"; exit 1;;
    *) echo "未知参数: $1（--help 查看用法）"; exit 1;;
  esac
done

# W3：安全加载配置文件（KEY=VALUE，跳过空行/注释；键名限 [A-Z0-9_]；禁用动态求值）
load_config_file() {
  _f="$1"
  [ -f "$_f" ] || { echo "[!] 配置文件不存在: $_f"; exit 2; }
  _ln=0
  while IFS= read -r _line || [ -n "$_line" ]; do
    _ln=$((_ln+1))
    case "$_line" in ''|\#*) continue;; esac
    # 去行尾 CR（Windows 换行）、首尾空白与行内 # 注释（F6，与 profile 解析器一致：# 前须有空白）
    _line="$(printf '%s' "$_line" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]]+#.*$//')"
    case "$_line" in ''|\#*) continue;; esac
    case "$_line" in *=*) ;; *) echo "[!] 配置第 ${_ln} 行非法（缺 =）: $_line"; exit 2;; esac
    _k="${_line%%=*}"; _v="${_line#*=}"
    case "$_k" in *[!A-Z0-9_]*|"") echo "[!] 配置第 ${_ln} 行键名非法（仅 A-Z0-9_）: $_k"; exit 2;; esac
    # 去包裹引号
    case "$_v" in \"*\") _v="${_v#\"}"; _v="${_v%\"}";; \'*\') _v="${_v#\'}"; _v="${_v%\'}";; esac
    export "$_k=$_v"  # 禁用动态求值：安全赋值（配置文件值为最终值）
  done < "$_f"
}
if [ -n "$CONFIG_FILE" ]; then
  load_config_file "$CONFIG_FILE"
  NON_INTERACTIVE=1  # 给 -f 即视为非交互意图；仍可用 --non-interactive 显式声明
  # W7：非交互密码来自配置（必为用户自设），显式标注来源，避免完成提示误报"随机生成"
  [ -n "${DEV_PASSWORD:-}" ] && DEV_PW_SRC=自设
fi

# W2-3（v20-AC）：profiles 已退役（不兼容旧 values）；功能开关以 env/交互/单 YAML 为准。

command -v docker >/dev/null 2>&1 || { echo "[!] 未检测到 docker，请先安装：https://docs.docker.com/engine/install/"; exit 1; }
# W3/I3：探测 compose（plugin v2 优先，回退 v1 独立命令），缺失即明确报错
if docker compose version >/dev/null 2>&1; then
  COMPOSE_CMD="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE_CMD="docker-compose"
else
  echo "[!] 未检测到 docker compose（plugin v2 或 docker-compose v1 均不可用）；请先安装 compose 插件。"
  exit 1
fi

# W3：双模式 TTY 判定——有 TTY 走交互向导；非交互模式（显式 --non-interactive / -f）跳过 TTY 检查。
#     无 TTY 且未声明非交互 → 明确报错退出（保留 M28 契约，绝不静默采用默认值）。
has_tty() { { true </dev/tty; } 2>/dev/null && { true >/dev/tty; } 2>/dev/null; }
if [ "$ACT" = "up" ] && [ "$NON_INTERACTIVE" != "1" ] && ! has_tty; then
  echo "[!] 当前环境无法交互输入（如 curl|sh 管道/CI）。本安装器要求逐项人工确认，已退出（未做任何变更）。"
  echo "    如需非交互安装，请下载后执行：sh install.sh -f install.env --non-interactive"
  exit 1
fi
# 非交互模式必须由 --non-interactive 显式确认，或配置内 CONFIRM=yes（防止无意识静默安装）
if [ "$ACT" = "up" ] && [ "$NON_INTERACTIVE" = "1" ] && [ "${CONFIRM:-}" != "yes" ] && [ "$CONFIG_FILE" = "" ]; then
  echo "[!] --non-interactive 需配合 -f <配置文件>（或配置内 CONFIRM=yes）以确认安装意图。"; exit 2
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

# W3/I5：非交互模式必填预检——缺项列出清单并 exit 2，绝不静默采用默认值
if [ "$ACT" = "up" ] && [ "$NON_INTERACTIVE" = "1" ]; then
  _missing=""
  [ -n "${DEVBOX_NAME:-}" ] || _missing="$_missing DEVBOX_NAME"
  [ -n "${DEV_PASSWORD:-}" ] || _missing="$_missing DEV_PASSWORD"
  # Tailscale 开启（默认 1）时 TAILSCALE_API_KEY 必填
  case "${ENABLE_TAILSCALE:-1}" in 0|no|false) ;; *) [ -n "${TAILSCALE_API_KEY:-}" ] || _missing="$_missing TAILSCALE_API_KEY";; esac
  if [ -n "$_missing" ]; then
    echo "[!] 非交互模式缺少必填项：$_missing" >&2
    echo "    请在配置文件（install.env）中提供，或关闭对应功能（如 ENABLE_TAILSCALE=0）。" >&2
    exit 2
  fi
fi

if [ "$ACT" = "uninstall" ]; then
  # 仅卸载本脚本安装的实例（安装目录内必有 compose.yaml）；防误伤手工部署（M22 实测教训）
  if [ ! -f "$DIR/compose.yaml" ]; then
    echo "[!] 未在 $DIR 发现本脚本安装的实例（compose.yaml 缺失），拒绝盲卸载。"
    echo "    手工部署请在原目录执行 docker compose down；如确需按项目名清理：docker compose -p $NAME down"
    exit 1
  fi
  if [ "${PURGE:-0}" = "1" ]; then
    echo ">> --purge：停止并移除容器/网络 + 删除数据卷 + 删除安装目录"
    $COMPOSE_CMD -p "$NAME" --project-directory "$DIR" --env-file "$DIR/.env" down -v 2>/dev/null || true
    rm -rf "$DIR"
    echo ">> 已清除 $DIR（含数据卷）"
  else
    echo ">> 停止并移除容器/网络（数据卷 devbox-tailscale 保留，加 --purge 可删）"
    $COMPOSE_CMD -p "$NAME" --project-directory "$DIR" --env-file "$DIR/.env" down 2>/dev/null || true
    echo ">> 数据保留于 $DIR；完全清理请加 --purge"
  fi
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
ask_port() { # M28：交互必答（回车=确认默认值）；非交互模式直接回落默认值
  _name="$1"; _def="$2"
  [ "$NON_INTERACTIVE" = "1" ] && { echo "$_def"; return; }  # W3：非交互从配置/环境取值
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
ask_var() { # M28：交互必答；非交互模式直接回落默认值（必填项由 preflight 校验）
  _n="$1"; _d="$2"; _q="$3"; _m="${4:-general}"
  [ "$NON_INTERACTIVE" = "1" ] && { echo "${_d:-}"; return; }  # W3：非交互从配置/环境取值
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
# W2-1：多网卡/WSL 下 hostname -I 首项常取错（如 docker0/虚拟网卡）；改用默认路由出口 IP
LAN_IP="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')"
[ -n "$LAN_IP" ] || LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
LAN_IP="${LAN_IP:-127.0.0.1}"
DEV_USER="${DEV_USER:-dev}"; TZ="${TZ:-Asia/Shanghai}"
# v10 C5（§7.2/§9.8）：TS_HOSTNAME 留空 = 容器内按命名规则自动生成（devbox-<宿主≤20>-<6位随机>，生成后持久化）；
# 不再默认取本机 hostname 短名，更不落字面量 devbox（多机互踢根因）。显式赋值仍支持（最高优先）。
TS_HOSTNAME="${TS_HOSTNAME:-}"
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
TS_HOSTNAME=$(ask_var "TS_HOSTNAME" "${TS_HOSTNAME:-留空=自动生成}" "Tailscale 机器名（多实例须唯一；回车=按 devbox-<宿主>-<6位> 自动生成）")
case "$TS_HOSTNAME" in 留空=自动生成|"") TS_HOSTNAME="";; esac
# W5-3：preflight——TS_HOSTNAME 与本机其它 devbox 实例重名时告警（ts-cleanup 会互踢设备）
if command -v docker >/dev/null 2>&1; then
  for _cid in $(docker ps -a --format '{{.ID}}' 2>/dev/null); do
    [ "$_cid" = "$NAME" ] && continue
    _other_ts="$(docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$_cid" 2>/dev/null | sed -n 's|^TS_HOSTNAME=||p' | head -1)"
    if [ -n "$_other_ts" ] && [ "$_other_ts" = "$TS_HOSTNAME" ]; then
      echo "[!] 警告：TS_HOSTNAME=$TS_HOSTNAME 与已有容器 $_cid 重名——Tailscale ts-cleanup 会互踢设备，请改用唯一名称。" >&2
      break
    fi
  done
fi
DEVBOX_EXTRA_TRUSTED_HOSTS=$(ask_var "DEVBOX_EXTRA_TRUSTED_HOSTS" "" "额外信任域名/IP（空格分隔；如域名、公网 IP、ts.net FQDN；回车=跳过）")
# W2-2：把本机 LAN IP 并入信任列表（去重、空格分隔）——避免 DSH 经 LAN IP 访问时被 403
case " $DEVBOX_EXTRA_TRUSTED_HOSTS " in *" $LAN_IP "*) ;; *) DEVBOX_EXTRA_TRUSTED_HOSTS="${DEVBOX_EXTRA_TRUSTED_HOSTS:+$DEVBOX_EXTRA_TRUSTED_HOSTS }$LAN_IP";; esac
# W3-4：配置/env 优先；留空则随机生成并写入 .env（重启不变），≥16 字符满足 Magpie 约束
MAGPIE_WEB_KEY="${MAGPIE_WEB_KEY:-}"
MAGPIE_WEB_KEY=$(ask_var "MAGPIE_WEB_KEY" "$MAGPIE_WEB_KEY" "Magpie 面板访问 key（留空=随机生成并持久化，≥16字符）")
TAILSCALE_API_KEY=$(ask_var "TAILSCALE_API_KEY" "" "Tailscale 管理台 API token（同名设备清理；非交互模式为必填项）" general)
case "$TAILSCALE_API_KEY" in 留空*|"") TAILSCALE_API_KEY="";; esac
TZ=$(ask_var "TZ" "${TZ:-Asia/Shanghai}" "容器时区")
ENABLE_TLS=$(ask_var "ENABLE_TLS" "${ENABLE_TLS:-1}" "启用自签 HTTPS（tmux 拖选复制需 secure context）" yn)
# W2-6：--config-dir 显式指定配置目录，否则默认 $DIR/config
CFG_DIR="${DEVBOX_CONFIG_DIR_ARG:-${DEVBOX_CONFIG_DIR:-$DIR/config}}"

# ── v20-AC：生成唯一配置源 devbox-ssh-config.yaml（三层；后续备份/拉取/校验链的入口）──
# LAN IP 推断（docker-in-docker）：借宿主 netns 查默认路由 src；回退 kit 容器 IP 并 WARN
detect_host_lan_ip() {
  local img ip
  for img in "${DEVBOX_IMAGE}" "alpine:3.19"; do
    [ -n "$img" ] || continue
    ip="$(docker run --rm --network host --entrypoint sh "$img" -c 'ip -4 route get 1.1.1.1 2>/dev/null' 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}' | head -1)"
    [ -n "$ip" ] && { echo "$ip"; return 0; }
  done
  ip="$(ip -4 addr show scope global 2>/dev/null | grep -oE 'inet [0-9.]+' | grep -vE 'inet (172\.(1[6-9]|2[0-9]|3[01])\.|127\.)' | head -1 | cut -d' ' -f2)"
  [ -n "$ip" ] && { echo "[WARN] LAN IP 仅取到本容器地址（$ip），请手动确认" >&2; echo "$ip"; return 0; }
  echo ""
}
LAN_IP="${LAN_IP:-$(detect_host_lan_ip)}"
mkdir -p "$DIR/deploy-state"
GEN_CFG="$DIR/deploy-state/devbox-ssh-config.yaml"
if [ -s "$GEN_CFG" ]; then
  echo " 配置: $GEN_CFG 已存在（保留，不覆盖；如需重装请先删除）"
else
  cat > "$GEN_CFG" <<YEOF
meta:
  host: "$(hostname -s 2>/dev/null || echo devbox)"
  generated: "$(date '+%F')"
  generator: "install.sh v20-AC"
  schema: 1
config:
  lan_ip: "${LAN_IP}"
  ports:
    web: ${WEB_PORT:-8000}
    ssh: "${SSH_PORT:-127.0.0.1:2222}"
    ttyd: 7681
    fileshare: 8081
    sysview: 8082
  entries:
    homepage: "1"
    terminal: "1"
    fileshare: "1"
    console: "${ENABLE_CONSOLE:-0}"
    vpn: "${ENABLE_VPN:-0}"
    dsh: "${ENABLE_DSH:-1}"
    magpie: "${ENABLE_MAGPIE:-1}"
    tailscale: "${ENABLE_TAILSCALE:-1}"
    tls: "${ENABLE_TLS:-1}"
    portal_auth: "${ENABLE_PORTAL_AUTH:-0}"
  mounts:
    workspace_dir: ""
    host_browse_dir: ""
  images:
    devbox: ""
    tailscale: ""
    magpie: ""
  gateway:
    url: ""
    usage_key: ""
  backup:
    repo: "zeek-zhao/backup"
    dir: "devbox-ssh"
    branch: "main"
credentials:
  dev_password: "${DEV_PASSWORD}"
  root_password: "${ROOT_PASSWORD}"
  magpie_web_key: "${MAGPIE_WEB_KEY}"
  magpie_gateway_key: "${MAGPIE_GATEWAY_KEY:-}"
  ts_authkey: "${TS_AUTHKEY:-}"
  ts_api_key: "${TAILSCALE_API_KEY:-}"
  gh_token: ""
render:
  git_name: ""
  git_email: ""
  git_default_branch: "main"
  public_host: "${PUBLIC_URL:-}"
  vpn_path: "/vless"
  vpn_uuid: ""
generated:
  build: { base_digest: "", ssh_digest: "", built_at: "", fingerprint: "" }
  tailscale: { ts_ipv4: "", hostname: "${TS_HOSTNAME:-}", magicdns_suffix: "" }
  urls: { lan: "", ts_ipv4: "", ts_name: "" }
  images_resolved: { tailscale: "", magpie: "" }
YEOF
  chmod 600 "$GEN_CFG"
  echo " 配置: $GEN_CFG 已生成（三层；LAN_IP=${LAN_IP:-未推断到}）"
fi

echo "=============================================="
echo " DevBox 一键安装（镜像 $IMAGE）"
echo "=============================================="
echo " 用户映射: UID=$HOST_UID GID=$HOST_GID（自动推断，可用 env 覆盖）"
echo " 端口: WEB=$WEB_PORT SSH=$SSH_PORT（占用自动避让）"
echo " TLS: $([ "$ENABLE_TLS" = 1 ] && echo '启用（自签 https，浏览器首次访问需信任证书）' || echo '关闭（http）')"
echo " DSH/Magpie/Tailscale: $ENABLE_DSH/$ENABLE_MAGPIE/$ENABLE_TAILSCALE  主机名: ${TS_HOSTNAME:-留空=自动生成}"
[ -f "$CFG_DIR/values.yaml" ] && echo " 配置: $CFG_DIR/values.yaml（将挂载渲染）" || echo " 配置: 未提供 values.yaml（使用镜像内置默认值，VPN 可用）"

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
  NAME="$_new"; DIR="$REAL_HOME/.devbox/$_new"
  echo ">> 将以实例名 \"$NAME\"（目录 $DIR）继续安装。"
fi

# M26/M28：完整配置摘要 + 确认（回车=开始 / e=逐项重改 / q=退出）
# W3：非交互模式跳过确认环（必填已由 preflight 校验，--non-interactive/-f 即视为确认）
_pwdisp() { [ -n "$1" ] && echo "已自定义" || echo "随机生成"; }
_mkkdisp() { [ -n "$MAGPIE_WEB_KEY" ] && printf '%*s' "${#MAGPIE_WEB_KEY}" '' | tr ' ' '*' || echo '（空）'; }  # W7：全掩码，不泄露任何字符
_round=0
if [ "$NON_INTERACTIVE" = "1" ]; then
  echo ">> 非交互模式：跳过配置确认（$([ -n "$CONFIG_FILE" ] && echo "配置 $CONFIG_FILE" || echo "环境变量")）。"
else
while [ "$_round" -lt 3 ]; do
  cat >&2 <<SUMMARY
------------------ 配置摘要 ------------------
 端口: WEB=$WEB_PORT($([ "$ENABLE_TLS" = 1 ] && echo https || echo http)) SSH=$SSH_PORT   主机名: $TS_HOSTNAME   时区: $TZ
 账号: dev（密码=$(_pwdisp "$DEV_PASSWORD")） root（密码=$(_pwdisp "$ROOT_PASSWORD")）  UID/GID=$HOST_UID/$HOST_GID
 功能: DSH=$ENABLE_DSH Magpie=$ENABLE_MAGPIE Tailscale=$ENABLE_TAILSCALE   MagpieKey=$(_mkkdisp)
 对外地址: $PUBLIC_URL   TS_API: $([ -n "$TAILSCALE_API_KEY" ] && echo 已配置 || echo 读渲染产物)
 低频项(默认): IMAGE=$IMAGE USER=$DEV_USER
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
      TS_HOSTNAME=$(ask_var "TS_HOSTNAME" "${TS_HOSTNAME:-留空=自动生成}" "Tailscale 机器名（多实例须唯一；回车=按 devbox-<宿主>-<6位> 自动生成）")
      case "$TS_HOSTNAME" in 留空=自动生成|"") TS_HOSTNAME="";; esac
DEVBOX_EXTRA_TRUSTED_HOSTS=$(ask_var "DEVBOX_EXTRA_TRUSTED_HOSTS" "" "额外信任域名/IP（空格分隔；如域名、公网 IP、ts.net FQDN；回车=跳过）")
      MAGPIE_WEB_KEY=$(ask_var "MAGPIE_WEB_KEY" "$MAGPIE_WEB_KEY" "Magpie 面板访问 key（留空=随机持久化）")
      TAILSCALE_API_KEY=$(ask_var "TAILSCALE_API_KEY" "$TAILSCALE_API_KEY" "Tailscale 管理台 API token")
      continue;;
    *) echo ">> 无效输入（回车/e/q）" >&2; _round=$((_round-1)); continue;;
  esac
done
[ "$_round" -ge 3 ] && { echo ">> 重改已达 3 轮上限，取消安装（请用 --env-key 传参后重试）。"; exit 0; }
fi  # W3：非交互跳过确认环

echo ">> 拉取镜像（首次约数分钟）..."
docker pull "$IMAGE" >/dev/null
# v10 IMG4：安装完成打印实际使用的 digest 与 tag（生产锁 digest 回滚对账用；取值优先级见文件头）
IMG_DIGEST="$(docker image inspect --format '{{index .RepoDigests 0}}' "$IMAGE" 2>/dev/null || true)"
mkdir -p "$DIR"
echo ">> 从镜像导出部署模板（脱离仓库）..."
docker run --rm --entrypoint cat "$IMAGE" /opt/devbox/compose.yaml > "$DIR/compose.yaml"
if [ ! -s "$DIR/compose.yaml" ]; then echo "[!] 模板导出失败"; exit 1; fi
# W1 防御性校验：通用模板绝不允许把宿主根 / 挂进容器（含 :/home/dev/workbuddy 形式）。
# 命中即报错退出，防止带宿主根的旧模板被烘焙进镜像后被本安装器扩散。
if grep -nE '^[[:space:]]*-[[:space:]]+/:' "$DIR/compose.yaml" >/dev/null 2>&1 \
   || grep -nE '^[[:space:]]*-[[:space:]]+/[[:space:]]*:/home/dev/workbuddy' "$DIR/compose.yaml" >/dev/null 2>&1; then
  echo "[!] 导出的 compose.yaml 含宿主根 / 挂载（W1 禁止），拒绝安装。"
  grep -nE '^[[:space:]]*-[[:space:]]+/:' "$DIR/compose.yaml" >&2 || true
  exit 1
fi
# W2-4：把 profile 文件导出到部署目录，供 compose 的 env_file 读取（直接 compose up 场景）
mkdir -p "$CFG_DIR/profiles"
for _pf in local workbuddy; do
  docker run --rm --entrypoint cat "$IMAGE" "/opt/devbox/config/profiles/${_pf}.env" > "$CFG_DIR/profiles/${_pf}.env" 2>/dev/null || true
done
# 配置目录：values.yaml 由用户自备（唯一事实源），未提供则用镜像内置默认值
mkdir -p "$CFG_DIR"
if [ -f "$CFG_DIR/values.yaml" ]; then
  chmod 600 "$CFG_DIR/values.yaml" 2>/dev/null || true
  echo ">> 使用 $CFG_DIR/values.yaml（容器启动时渲染落位）"
else
  echo ">> 未提供 values.yaml：使用镜像内置 values.default.yaml（VPN 开箱可用，家目录凭证跳过）"
  echo "   补充方式：把 values.yaml 放到 $CFG_DIR/ 后 docker restart <实例名>"
fi

# W3-4：Magpie web key 留空则随机（≥16 字符），写入 .env 持久化；重启不变
if [ -z "$MAGPIE_WEB_KEY" ]; then
  MAGPIE_WEB_KEY="$(openssl rand -hex 12 2>/dev/null || head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-24)"
  echo ">> Magpie key 留空，已随机生成并写入 .env（重启不变）：${MAGPIE_WEB_KEY%????????????}********"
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
DEV_USER=$DEV_USER
DEV_PASSWORD=$DEV_PASSWORD
ROOT_PASSWORD=$ROOT_PASSWORD
PUBLIC_URL=$PUBLIC_URL
MAGPIE_WEB_KEY=$MAGPIE_WEB_KEY
DEVBOX_EXTRA_TRUSTED_HOSTS=$DEVBOX_EXTRA_TRUSTED_HOSTS
TAILSCALE_API_KEY=$TAILSCALE_API_KEY
TZ=$TZ
# W2 新增：profile 与配置目录（compose env_file / config 挂载源插值用）
DEVBOX_PROFILE=$DEVBOX_PROFILE
DEVBOX_CONFIG_DIR=$CFG_DIR
ENABLE_VPN=${ENABLE_VPN:-1}
ENVEOF
chmod 600 "$DIR/.env"

echo ">> 启动容器..."
# 隔离调用方 shell 环境对 compose interpolation 的覆盖（模板变量唯一来源=.env；同名问名切换后 shell 值≠.env 值）
# F7：按 .env 键名逐个 unset 调用方 shell 同名变量，确保 compose 插值唯一来源=.env
# （原来只 unset 两个，调用方 shell 里若 export 了 WEB_PORT/ENABLE_TLS 等会静默覆盖 .env）
for _ek in $(sed -nE 's/^[[:space:]]*([A-Z0-9_]+)=.*/\1/p' "$DIR/.env" 2>/dev/null); do
  unset "$_ek" 2>/dev/null || true
done
unset DEVBOX_NAME DEVBOX_DIR 2>/dev/null || true
$COMPOSE_CMD -p "$NAME" --project-directory "$DIR" --env-file "$DIR/.env" up -d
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
echo "=============================================="
echo " DevBox 已就绪：$BASE/"
echo " 实际镜像 digest：${IMG_DIGEST:-未获取（本地构建镜像无 RepoDigest）}（请求：$IMAGE；生产建议 DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox@sha256:<digest> 锁定）"
echo " 登录密码（dev 用户）：$DEV_PW（来源：${DEV_PW_SRC:-自设}；固定不变，见 $DIR/.env）"
# TD-022/T1：完成提示 = 唯一凭据视图全文（SERVICES.md 内含即用链接，勿再散落打印）
# M29：绑定信任来源汇总（宿主侧探测：局域网 IP/Tailscale/PUBLIC_URL/用户额外项；容器内探测另见 trusted-hosts.txt）
_TH_LIST="$PUBLIC_URL_HOST"
for _ip in $(hostname -I 2>/dev/null | tr ' ' '\n' | grep -v '^$'); do
  case " $_TH_LIST " in *" $_ip "*) ;; *) _TH_LIST="$_TH_LIST $_ip";; esac
done
_TSH="$(docker exec "$NAME" cat /run/devbox/dsh/trusted-hosts.txt 2>/dev/null | tr '\n' ' ' || true)"
[ -n "$_TSH" ] && _TH_LIST="$_TH_LIST $_TSH"
_TH_N=$(printf '%s\n' $_TH_LIST | tr ' ' '\n' | sed '/^$/d' | sort -u | grep -c . || true)
echo " DSH 绑定信任来源 $_TH_N 个：$(printf '%s\n' $_TH_LIST | tr ' ' '\n' | sed '/^$/d' | sort -u | tr '\n' ' ')"
echo " ----- 服务一览（唯一凭据视图 /run/devbox/SERVICES.md 全文） -----"
docker exec "$NAME" cat /run/devbox/SERVICES.md 2>/dev/null || echo "（SERVICES.md 未就绪：docker exec $NAME cat /run/devbox/SERVICES.md）"
echo " -----------------------------------------------"
echo " SSH: ssh -p $SSH_PORT dev@<宿主IP>（密码同上；root 禁登）"
echo " 管理: docker logs -f $NAME ｜ 卸载: $0 --uninstall"
echo "----------------------------------------------"
echo " 验证测试（在哪里执行、怎么看结果）："
echo "   1) 功能自检（44 项，PASS=通过/FAIL=失败）："   # F8：与 smoke.bats 实际 @test 数一致
echo "      docker exec $NAME bats /usr/local/share/devbox/tests/smoke.bats"
echo "   2) 启动与配置渲染状态（含 Tailscale 链路）："
echo "      docker logs $NAME | grep entrypoint"
echo "   3) 配置补充：把 values.yaml 放入 $DIR/config/ 后 docker restart $NAME"
echo "=============================================="
[ "$H" = healthy ] || echo "[!] 等待超时（状态=$H），查看日志: docker logs $NAME"
