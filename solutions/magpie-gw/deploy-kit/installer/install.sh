#!/usr/bin/env bash
# =============================================================================
# install.sh —— magpie-gw 交互式一键部署（v7 · 2026-12-13 · v20-P4 目录收敛）
# 变更（v7，八项批示+三点修正）：
#   ① 宿主目录收敛（用户批示⑥）：WORK 只生成 config.yaml + generated/
#      （help 页/质检报告/证书）；脚本与物料全部留在镜像内，不落宿主；
#      日志只进容器与屏幕（不落 WORK）。运维命令统一为镜像内运行形态。
#   ② 权限自检自愈（用户批示⑦）：install 最开头探测 WORK 可写性，不可写时
#      用 docker.sock 以 root chown 自愈，无 docker.sock 或失败则给出 sudo 指引。
#   ③ 凭据 yaml-only（用户批示②）：GitHub PAT 不再写 env/文件，只进
#      config.yaml 的 deploy.gh_token；fetch/make-backup 经 backup-lib 直读 yaml。
#   ④ LAN IP 探测与 docker run 根治（.214/213，v20-P4 终修）：kit 镜像 ENTRYPOINT=bash + CMD=install.sh，
#      docker run kit <任意命令> 直达目标命令；所有 docker run 均为裸 IMAGE CMD 形态
#      是 install.sh，缺 sh 会把 -c 当 install 参数）；kit 镜像加装 iproute2；
#      探测失败必须人工填写（不再放空进配置）。
#   ⑤ TS 持久化（用户批示①c）：不在配置阶段单独拉起 TS；ts-state 命名卷
#      持久化保证节点 IP 一经分配不再变化；TS IPv4 先占位、就绪后回填。
#   ⑥ 质检报告（用户批示②）：部署完成后自动执行 services[].test →
#      generated/quality-report.html；help 页与横幅给出入口。
#   ⑦ 横幅改版（用户批示④⑤⑧）：help 页三入口为第一屏（账号密码+质检链接），
#      TS 短域名优先；运维命令全部镜像形态。
# 继承（v6）：配置一份化（config.yaml 唯一源）、MODE 菜单、升级模式免交互、
#   TS API 同名节点清理（⑦批示）、逐容器 healthy 判定、TS 回填+证书刷新、
#   OFM 插件补丁、DRYRUN。
# 运行环境：magpie-gw-deploy-kit 镜像内（挂载 docker.sock 与目标目录 /work）
# =============================================================================
set -euo pipefail
# v20-P4.2h：ERR trap——set -e 静默塌陷的永久根治（用户机实证：卡在配置源打印后无声退出）。
# 任何命令失败立即打印 文件/行号/函数链/rc 再退出，排障从「猜」变「看行号」。
trap_err_report(){ local rc=$?; echo "[FATAL] $0 第 ${BASH_LINENO[0]:-?} 行退出 rc=$rc（函数: ${FUNCNAME[1]:-main}）" >&2; exit "$rc"; }
trap 'trap_err_report' ERR
KIT=/kit; WORK=${WORK_DIR:-/work}
[ -d "$KIT/tools" ] || KIT="$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd)"   # 宿主直跑：方案根（判据=含 tools/）
[ -d "$KIT" ] || KIT="$(dirname "$0")/.."
KIT_IMAGE="${KIT_IMAGE:-ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest}"

ask(){ local p="$1" d="${2:-}" a=""; read -r -p "$p${d:+ [$d]}: " a || a="$d"; echo "${a:-$d}"; }
genkey(){ local pfx="$1"; echo "${pfx}-$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)"; }
genpw(){ openssl rand -hex 8 2>/dev/null || (cat /proc/sys/kernel/random/uuid | tr -d '-' | cut -c1-16); }

# ── ② 权限自检自愈（批示⑦：最前面处理，避免中途报错）─────────────────────────
mkdir -p "$WORK" 2>/dev/null || true
if [ ! -w "$WORK" ]; then
  echo "[perm] $WORK 当前不可写（属主非本进程用户）——尝试自愈 …"
  if sudo -n chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null; then
    echo "[perm] 已归权（宿主 sudo）"
  elif docker info >/dev/null 2>&1; then
    # stdin 管道形态：ENTRYPOINT=bash 从 stdin 读脚本——不传任何 flag（企业 wrapper 会吞 -c/--entrypoint）
    echo 'chown -R '"${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}"' /w && chmod -R u+rwX /w' | \
      timeout 15 docker run --rm -i -v "${WORK}:/w" "$KIT_IMAGE" \
      && echo "[perm] 已归权（root 容器代执行）" \
      || { echo "[FATAL] 自动归权失败。请在宿主手工执行其一：" >&2
           echo "  sudo chown -R \$(id -u):\$(id -g) $WORK" >&2
           echo "  echo 'chown -R 1000:1000 /w && chmod -R u+rwX /w' | docker run --rm -i -v $WORK:/w $KIT_IMAGE" >&2
           exit 1; }
  else
    echo "[FATAL] 无法访问 docker（docker.sock 未挂载？）且 $WORK 不可写。" >&2
    echo "  请在宿主执行：sudo chown -R \$(id -u):\$(id -g) $WORK 后重试" >&2
    exit 1
  fi
fi
mkdir -p "$WORK/generated"

# v20-P4.2g：宿主 WORK 探测下沉共用——实现见 common/config-lib.sh detect_host_work()（三级：
# ①env ②docker.sock ancestor 反查 ③mountinfo 兜底；容器 HOSTNAME=宿主名特殊配置见函数注释）。
for _cand in "$KIT/../common/config-lib.sh" "$KIT/common/config-lib.sh"; do
  [ -f "$_cand" ] && { # shellcheck disable=SC1090
    source "$_cand"; break; }
done
if [ -z "${MAGPIE_HOST_WORK:-}" ] && _hw="$(detect_host_work)"; then
  export MAGPIE_HOST_WORK="$_hw"
  echo "[host] 宿主 WORK=$MAGPIE_HOST_WORK（detect_host_work）"
fi
# ── 模式判定（升级模式免交互）───────────────────────────────────────────────
CFG="$WORK/config.yaml"
MODE="${MODE:-}"
if [ -f "$CFG" ]; then
  echo "==== magpie-gw 升级模式：检测到 $CFG，跳过交互 ===="
  echo "[refresh] 刷新帮助页 …"
  if ! MAGPIE_GW_WORK="$WORK" MAGPIE_GEN_DIR="$WORK/generated" bash "$KIT/tools/runtime/gen-help.sh" 2>&1 | tail -4; then
    echo "[refresh][WARN] gen-help 刷新失败（原因见上）——部署继续，help 页沿用旧内容" >&2
  fi
  # v20-P4.2：升级模式也同步 env 凭据到 config（authkey 轮换/TS_API_KEY 新增不必手改 yaml）
  if [ -n "${TS_AUTHKEY:-}" ]; then
    _cur="$(_get deploy authkey 2>/dev/null || true)"
    if [ "$_cur" != "$TS_AUTHKEY" ]; then
      if grep -q '^deploy:' "$CFG" && grep -q '^  authkey:' "$CFG"; then
        sed -i "s|^  authkey:.*|  authkey: \"$TS_AUTHKEY\"|" "$CFG" && echo "[cfg] deploy.authkey 已按 env 更新"
      else
python3 - "$CFG" "$TS_AUTHKEY" <<'PYE' 2>/dev/null || echo "[cfg][WARN] authkey 写入失败（yaml 结构不符），请手补 deploy.authkey" >&2
import sys
p,k=sys.argv[1],sys.argv[2]; s=open(p).read()
ok=0
if 'deploy:' in s and 'authkey:' not in s:
    s=s.replace('deploy:', 'deploy:' + chr(10) + '  authkey: "' + k + '"', 1); ok=1; open(p,"w").write(s)
sys.exit(0 if ok else 1)
PYE
      fi
    fi
  fi
  if [ -n "${TS_API_KEY:-}" ]; then
    _curk="$(_get deploy ts_api_key 2>/dev/null || true)"
    if [ "$_curk" != "$TS_API_KEY" ]; then
      if grep -q '^  ts_api_key:' "$CFG"; then
        sed -i "s|^  ts_api_key:.*|  ts_api_key: \"$TS_API_KEY\"|" "$CFG" && echo "[cfg] deploy.ts_api_key 已按 env 更新"
      else
        sed -i "s|^deploy:|deploy:\n  ts_api_key: \"$TS_API_KEY\"|" "$CFG" && echo "[cfg] deploy.ts_api_key 已新增"
      fi
    fi
  fi
  if [ -n "${DRYRUN:-}" ]; then echo "[DRYRUN] 升级模式：物料就绪，跳过启动"; exit 0; fi
# ── 卷属主预置（v20-P4.2p：命名卷首建为 root，magpie 以 MAGPIE_UID 运行会 mkdir 被拒）──
MAGPIE_UID="${MAGPIE_UID:-$(id -u)}"; MAGPIE_GID="${MAGPIE_GID:-$(id -g)}"
echo "[vol] 预置卷属主 ${MAGPIE_UID}:${MAGPIE_GID}"
for _v in magpie-gw-data magpie-gw-config; do
  docker volume create "magpie-gw_${_v}" >/dev/null 2>&1 || true
  docker run --rm -u 0 -v "magpie-gw_${_v}:/d" alpine sh -c "chown -R ${MAGPIE_UID}:${MAGPIE_GID} /d" \
    || echo "[vol][WARN] ${_v} 属主预置失败——手工: docker run --rm -u 0 -v magpie-gw_${_v}:/d alpine chown -R ${MAGPIE_UID}:${MAGPIE_GID} /d" >&2
done
  echo "[up] 启动/更新栈 …"
  MAGPIE_GW_WORK="$WORK" MAGPIE_GEN_DIR="$WORK/generated" \
    MAGPIE_UID="${MAGPIE_UID:-1000}" MAGPIE_GID="${MAGPIE_GID:-1000}" \
    MAGPIE_GW_WORK="$WORK" MAGPIE_GEN_DIR="$WORK/generated" bash "$KIT/deploy/deploy-up.sh" up -d || { echo "[提示] 启动失败——回查命令见上方输出" >&2; exit 1; }
  echo "==== 升级完成（config.yaml 未改动）===="
  exit 0
fi

# ── 备份仓 token（yaml-only：env 仅作可选预置，最终落 deploy.gh_token）───────
BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"
BACKUP_DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-magpie-gw}"
BACKUP_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-${BACKUP_TOKEN:-}}}"
HAVE_TOKEN=0; [ -n "$BACKUP_TOKEN" ] && HAVE_TOKEN=1

# ── ⓪ 配置样例生成（m25429：无 PAT/暂不拉取时不再终止，落样例引导手工配置）──
emit_config_sample() {
  local OUT="$WORK/config.yaml.sample"
  cat > "$OUT" <<SEOF
# =============================================================================
# magpie-gw 部署配置样例（deploy-kit 自动生成 —— 仅供手工填写参考）
#
# 使用方法：
#   1. 把下面各处的 CHANGE_ME_* 占位值、<宿主IP>、<TS_IP> 等改成真实值
#   2. 将本文件另存为 WORK 目录下的 config.yaml（去掉 .sample 后缀）
#   3. 重新运行部署命令（docker run ... ghcr.io/zeek-zhao/magpie-gw:kit）
#      检测到 config.yaml 后会直接进入部署，不再询问
# 说明：credentials 段的密钥留空时由部署器随机生成并回写本文件
# =============================================================================
meta:
  host: "$(hostname -s)"
  generated: "$(date '+%F')"
  generator: install.sh sample（手工填写模板）
  lan_ip: auto            # auto=自动探测出网 IP；也可写死如 10.22.67.213
  web_port: 8000
access:
  ts_ipv4: ""             # 留空=部署后自动探测 Tailscale IP 并回填
  ts_name: ""             # 留空=自动生成节点短名（如 magpie-gw-<宿主短名>）
  lan: ""                 # 留空=按 lan_ip 自动拼 https://<ip>:8000
  scheme: https-only
  cert: caddy-internal-ca
services:                 # 服务清单（部署后 make-backup 会生成完整清单）
  - id: panel
    desc: "magpie 控制台面板（web_key 登录）"
    url_lan: "https://<宿主IP>:8000/?k=CHANGE_ME_web_key"
  - id: gateway
    desc: "OpenAI 兼容网关 /v1（Bearer gateway_key）"
    url_lan: "https://<宿主IP>:8000/v1/models"
    raw_port: 3425
  - id: mcp-hub
    desc: "MCP Hub 端点（Bearer gateway_key）"
    url_lan: "https://<宿主IP>:8000/mcp/magpie/hub"
    raw_port: 3425
  - id: help
    desc: "帮助页（help_password Basic 门）"
    url_lan: "https://<宿主IP>:8000/help/"
ports:
  https_lan: 8000
  https_ts: 443
  gateway_raw: 3425
  panel_raw: 3430
credentials:
  web_key: ""                # 面板登录 key（留空=随机生成）
  gateway_key_deploy: ""     # 网关部署 Key（留空=随机生成）
  gateway_key_usage: ""      # 网关使用 Key（对外发这份；留空=随机生成）
  gateway_key_dev: ""        # 开发用 Key（可留空）
  help_user: help
  help_password: ""          # 帮助页 Basic 密码（留空=随机生成）
tailscale:
  node_name: ""              # 留空=自动生成
  ts_ipv4: ""                # 留空=自动探测
deploy:
  gh_token: ""               # GitHub PAT（推备份仓用；留空=不推备份）
  authkey: ""                # Tailscale authkey（留空=交互登录）
  ts_api_key: ""             # Tailscale API key（可选）
  http_proxy: ""
  https_proxy: ""
  images:
    magpie: "ghcr.io/zeek-zhao/magpie:stable"
    caddy: "ghcr.io/zeek-zhao/caddy:2"
    npm_registry: ""
SEOF
  chmod 600 "$OUT" 2>/dev/null || true
  echo ""
  echo "==================== 需要手工配置 ===================="
  echo "[install] 未检测到可用配置（WORK/config.yaml 不存在，且备份拉取不可用/未配置 PAT）"
  echo "[install] 已生成样例模板：$OUT"
  echo "  下一步："
  echo "    1) 编辑该 sample：把 CHANGE_ME_*、<宿主IP>、<TS_IP> 等占位改成真实值"
  echo "       （credentials 留空的密钥由部署器随机生成并回写）"
  echo "    2) 另存为 WORK/config.yaml（去掉 .sample 后缀）"
  echo "    3) 重新运行原部署命令，检测到 config.yaml 即直接部署"
  echo "====================================================="
}

# ── MODE 菜单 ───────────────────────────────────────────────────────────────
if [ -z "$MODE" ]; then
  echo "==== magpie-gw 部署 · 选择配置来源 ===="
  [ "$HAVE_TOKEN" = 1 ] && echo "  1) 使用备份数据（拉取备份仓快照 → config.yaml）  ← 推荐（换机/重装）"
  echo "  2) 全新生成（逐项填写 → config.yaml）"
  _def=2; [ "$HAVE_TOKEN" = 1 ] && _def=1
  if [ -t 0 ]; then MODE="$(ask "选择 [${_def}]" "$_def")"; else MODE="$_def"; echo "  （stdin 非交互 → 自动选择 $MODE）"; fi
fi
case "$MODE" in 1|backup) MODE=backup ;; 2|fresh) MODE=fresh ;; *) echo "[FATAL] MODE 只支持 backup|fresh（输入：$MODE）" >&2; exit 1 ;; esac

# ── 全程执行日志（容器内 + 屏幕，不落宿主；批示⑥）────────────────────────────
LOGF="/kit/var/install-$(date '+%Y%m%d-%H%M%S').log"
mkdir -p "$(dirname "$LOGF")" 2>/dev/null && exec > >(tee "$LOGF") 2>&1 && echo "[log] 本次安装日志：$LOGF（kit 容器内；失败环节以屏幕输出为准）" || true

LAN_IP="${LAN_IP:-}"; TS_HOSTNAME="${TS_HOSTNAME:-magpie-ts}"; MAGPIE_VER="${MAGPIE_VER:-stable}"; PROXY="${PROXY:-}"
TS_API_KEY_IN="${TS_API_KEY:-}"
WEB_KEY="${WEB_KEY:-}"; GK_DEPLOY="${GK_DEPLOY:-}"; GK_USAGE="${GK_USAGE:-}"; GK_DEV="${GK_DEV:-}"
HELP_PW="${HELP_PW:-}"; HELP_USER="${HELP_USER:-help}"
TS_AUTHKEY="${TS_AUTHKEY:-}"

check_authkey(){ case "$1" in
  tskey-auth-*|"") : ;;
  tskey-api-*) echo "[FATAL] 你填的是 API key（tskey-api-…），节点登录需要 Auth key（tskey-auth-）；admin → Settings → Keys → Generate auth key（勾 Reusable）" >&2; exit 1 ;;
  *) echo "[警告] authkey 前缀不是 tskey-auth-，请确认来源" >&2 ;; esac; }

# ── ④ LAN IP 探测（显式 sh -c；kit 镜像已装 iproute2）─────────────────────────
detect_host_lan_ip() {
  # v20-P4 终修：全程本地命令（ip/hostname），不借 docker run——企业 wrapper 会吞 -c/--entrypoint 等 flag。
  # 容器形态要求 --network host（README 部署命令已强制），此时容器 IP 即宿主 IP；宿主直跑同理。
  local ip
  ip="$(ip -4 route get 1.1.1.1 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}' | head -1)"
  [ -n "$ip" ] && { echo "$ip"; return 0; }
  ip="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -vE '^(172\.(1[6-9]|2[0-9]|3[01])\.|127\.)' | grep -E '^[0-9]+\.' | head -1)"
  [ -n "$ip" ] && { echo "$ip"; return 0; }
  return 1   # 失败不打印占位 —— 由调用方强制追问（批示④）
}
if [ "$MODE" = backup ]; then
  # ── 路径 A：使用备份数据 ────────────────────────────────────────────────
  echo "---- 路径 A：拉取备份仓快照 ----"
  BACKUP_REPO="${BACKUP_REPO:-$(ask "备份仓 owner/repo（回车=默认）" "zeek-zhao/backup")}" || BACKUP_REPO="zeek-zhao/backup"
  BACKUP_DIR_IN_REPO="${BACKUP_DIR_IN_REPO:-$(ask "仓内目录（回车=默认 magpie-gw）" "magpie-gw")}" || BACKUP_DIR_IN_REPO="magpie-gw"
  [ -n "$BACKUP_DIR_IN_REPO" ] || { echo "[FATAL] 仓内目录必填（防误推仓根）" >&2; exit 1; }
  echo "      拉取目标：${BACKUP_REPO}@main:${BACKUP_DIR_IN_REPO}/ → $CFG"
  RESTORE_ARGS=()
  [ -n "${RESTORE_FILE:-}" ] && RESTORE_ARGS=(--file "$RESTORE_FILE")
  if ! (GH_TOKEN="${BACKUP_TOKEN:-}" BACKUP_REPO="$BACKUP_REPO" BACKUP_DIR_IN_REPO="$BACKUP_DIR_IN_REPO" \
        MAGPIE_GW_WORK="$WORK" bash "$KIT/tools/ops/fetch-config.sh" "${RESTORE_ARGS[@]}"); then
    echo "[FATAL] 快照拉取失败。常见原因：" >&2
    echo "  1) kit 容器内无法探测宿主短名 → 加 -e HOST_SHORT_NAME=<宿主短名>（如 RSZ-ED-SVR146）" >&2
    echo "  2) 指定本地快照 → 加 -e RESTORE_FILE=/data/<快照>.yaml（挂载进容器）" >&2
    echo "  3) token 缺失 → -e GH_TOKEN=<PAT>（或改 MODE=fresh 全新生成）" >&2
    # m25429：无 PAT（暂不拉取）→ 落样例引导手工配置，不再硬终止
    if [ -z "${BACKUP_TOKEN:-}" ]; then
      emit_config_sample
      exit 0
    fi
    exit 1
  fi
  # 快照→本地变量（供横幅/回填；config.yaml 即唯一源）
  _get(){ python3 - "$CFG" "$1" "$2" <<'PY'
import sys, re
txt = open(sys.argv[1], encoding='utf-8').read()
sec, key = sys.argv[2], sys.argv[3]
m = re.search(r'^' + sec + r':\n((?:[ \t]+.*\n?)+)', txt, re.M)
body = m.group(1) if m else ''
k = re.search(r'^[ \t]+' + re.escape(key) + r':[ \t]*["\x27]?([^"\x27#\n]*)', body, re.M)
print((k.group(1) if k else '').strip())
PY
}
  WEB_KEY="${WEB_KEY:-$(_get credentials web_key)}"
  GK_USAGE="${GK_USAGE:-$(_get credentials gateway_key_usage)}"
  GK_DEPLOY="${GK_DEPLOY:-$(_get credentials gateway_key_deploy)}"
  GK_DEV="${GK_DEV:-$(_get credentials gateway_key_dev)}"
  HELP_USER="$(_get credentials help_user)"; HELP_USER="${HELP_USER:-help}"
  HELP_PW="${HELP_PW:-$(_get credentials help_password)}"
  BACKUP_TOKEN="${BACKUP_TOKEN:-$(_get deploy gh_token)}"
  [ -n "$WEB_KEY" ] && [ -n "$GK_USAGE" ] || { echo "[FATAL] 快照缺 web_key/gateway_key_usage（还原中止；可用 RESTORE_FILE 指定完整快照或 MODE=fresh）" >&2; exit 1; }
  LAN_IP="${LAN_IP:-$(_get meta lan_ip)}"; LAN_IP="${LAN_IP:-$(_get access lan)}"; LAN_IP="${LAN_IP#https://}"; LAN_IP="${LAN_IP%%:*}"
  TS_HOSTNAME="$(_get tailscale node_name)"; TS_HOSTNAME="${TS_HOSTNAME:-magpie-ts}"
  TS_AUTHKEY="${TS_AUTHKEY:-$(_get deploy authkey)}"
  TS_API_KEY_IN="${TS_API_KEY_IN:-$(_get deploy ts_api_key)}"
  PROXY="${PROXY:-$(_get deploy http_proxy)}"
  if [ -z "$LAN_IP" ]; then LAN_IP="$(detect_host_lan_ip 2>/dev/null || true)" || true; fi
  check_authkey "$TS_AUTHKEY"
  [ -n "$TS_AUTHKEY" ] || TS_AUTHKEY="$(ask "Tailscale authkey（快照未带；回车=跳过 TS 容器仅面板/网关）" "")"
  check_authkey "$TS_AUTHKEY"
  echo "---- 路径 A 就绪：凭据已自快照回填（web_key=${WEB_KEY:0:8}…）----"
else
  # ── 路径 B：全新生成 ────────────────────────────────────────────────────
  echo "---- 路径 B：全新生成 config.yaml ----"
  TS_AUTHKEY="${TS_AUTHKEY:-$(ask "Tailscale 预授权密钥 authkey（tskey-auth-…；回车=跳过 TS 容器）" "")}"
  check_authkey "$TS_AUTHKEY"
  [ -n "$WEB_KEY" ]    || WEB_KEY="$(genkey web)"
  [ -n "$GK_DEPLOY" ]  || GK_DEPLOY="$(genkey deploy)"
  [ -n "$GK_USAGE" ]   || GK_USAGE="$(genkey usage)"
  [ -n "$GK_DEV" ]     || GK_DEV="$(genkey dev)"
  [ -n "$HELP_PW" ]    || HELP_PW="$(genpw)"
  # ④ LAN IP 必填：探测失败不落空，人工输入直到非空
  if [ -z "$LAN_IP" ]; then LAN_IP="$(detect_host_lan_ip 2>/dev/null || true)" || LAN_IP=""; fi
  while [ -z "$LAN_IP" ]; do
    LAN_IP="$(ask "局域网入口 IP【必填】（宿主网卡 IP，如 10.22.67.213；自动推断失败请查看 ip addr）" "")"
    [ -n "$LAN_IP" ] || echo "  （不能为空——部署入口与质检都依赖它）"
  done
  TS_HOSTNAME="$(ask "Tailscale 节点名" "$TS_HOSTNAME")"
  TS_API_KEY_IN="$(ask "Tailscale Admin API key（可选；回车=不做固定名保障）" "${TS_API_KEY_IN:-${TS_API_KEY:-}}")" || TS_API_KEY_IN=""
  BACKUP_TOKEN="$(ask "GitHub PAT（可选；用于推备份仓，回车=暂不配置）" "$BACKUP_TOKEN")" || BACKUP_TOKEN=""
  MAGPIE_VER="$(ask "magpie 镜像 tag" "stable")"
  PROXY="$(ask "HTTP 代理（可选，回车跳过）" "")" || PROXY=""
  [ -t 0 ] || true
  WEB_KEY="$(ask "面板登录 web_key" "$WEB_KEY")" || true
  GK_USAGE="$(ask "网关 Key·正常使用主 Key" "$GK_USAGE")" || true
  GK_DEPLOY="$(ask "网关 Key·部署测试" "$GK_DEPLOY")" || true
  GK_DEV="$(ask "网关 Key·开发" "$GK_DEV")" || true
fi

# ── ⓪.5 配置兜底挪至 fresh 写段之后（见下） ────────────────────────────────


if [ "$MODE" = fresh ]; then
  STAMP="$(date '+%F')"
  cat > "$CFG" <<YEOF
# =============================================================================
# magpie-gw 唯一配置源（本地生成：install.sh v7 · ${STAMP}）
# schema = 备份快照 v5 服务清单式（meta/access/services/ports/credentials/tailscale/usage + deploy 部署段）
# 部署完成后跑 make-backup.sh 可把本文件推回备份仓（生成完整 services 清单）
# =============================================================================
meta:
  host: "$(hostname -s)"
  generated: "${STAMP}"
  generator: install.sh v7 fresh
  lan_ip: "${LAN_IP}"
  web_port: 8000
access:
  ts_ipv4: ""
  ts_name:  https://${TS_HOSTNAME}
  lan:      https://${LAN_IP}:8000
  scheme: https-only
  cert: caddy-internal-ca
services:
  - id: panel
    desc: "magpie 控制台面板（web_key 登录）"
    url_ts_name: "https://${TS_HOSTNAME}/?k=${WEB_KEY}"
    url_ts_ipv4: "https://<TS_IP>/?k=${WEB_KEY}"
    url_lan:     "https://${LAN_IP}:8000/?k=${WEB_KEY}"
    docker: "docker exec magpie-gw printenv MAGPIE_WEB_KEY"
    credentials:
    test: "curl -sk -o /dev/null -w '%{http_code}' https://${TS_HOSTNAME}/  # 200/303 即在线"
  - id: gateway
    desc: "OpenAI 兼容网关 /v1（Bearer gateway_key）"
    url_ts_name: "https://${TS_HOSTNAME}/v1/models"
    url_ts_ipv4: "https://<TS_IP>/v1/models"
    url_lan:     "https://${LAN_IP}:8000/v1/models"
    raw_port: 3425
    docker: "docker exec magpie-gw printenv MAGPIE_GATEWAY_KEY"
    credentials:
      - 网关Key: "${GK_USAGE}"   # DSH 侧 MAGPIE_GATEWAY_KEY 同值
    test: "curl -sk -H \"Authorization: Bearer \$GK_USAGE\" https://${TS_HOSTNAME}/v1/models   # 运行时变量：quality-check export
  - id: mcp-hub
    desc: "MCP Hub 端点（Bearer gateway_key，可加 ?tools=on-demand）"
    url_ts_name: "https://${TS_HOSTNAME}/mcp/magpie/hub"
    url_ts_ipv4: "https://<TS_IP>/mcp/magpie/hub"
    url_lan:     "https://${LAN_IP}:8000/mcp/magpie/hub"
    raw_port: 3425
    docker: "docker exec magpie-gw printenv MAGPIE_GATEWAY_KEY"
    credentials:
      - 网关Key: "${GK_USAGE}"   # 同网关
    test: "curl -sk -H \"Authorization: Bearer \$GK_USAGE\" https://${TS_HOSTNAME}/mcp/magpie/hub   # 运行时变量：quality-check export
  - id: help
    desc: "本帮助页（help_password Basic 门）"
    url_ts_name: "https://${TS_HOSTNAME}/help/"
    url_ts_ipv4: "https://<TS_IP>/help/"
    url_lan:     "https://${LAN_IP}:8000/help/"
    docker: "-"
    credentials:
      - 帮助密码: "${HELP_PW}"
    test: "curl -sk -o /dev/null -w '%{http_code}' https://${TS_HOSTNAME}/help/ | grep -q 401 && curl -sk -u help:\$HPW -o /dev/null -w '%{http_code}' https://${TS_HOSTNAME}/help/ | grep -q 200   # 运行时变量：quality-check export
ports:
  https_lan: 8000
  https_ts: 443
  gateway_raw: 3425
  panel_raw: 3430
credentials:
  web_key: "${WEB_KEY}"
  gateway_key_deploy: "${GK_DEPLOY}"
  gateway_key_usage: "${GK_USAGE}"
  gateway_key_dev: "${GK_DEV}"
  help_user: "${HELP_USER}"
  help_password: "${HELP_PW}"
  mcp_key: 见面板-设置-MCP
  providers: 见面板-供应商
tailscale:
  node_name: ${TS_HOSTNAME}
  ts_ipv4: ""
usage:
  panel: "浏览器打开任一 access 地址 → 输入 web_key"
  models_list: "curl -sk -H 'Authorization: Bearer <gateway_key_usage>' https://<TS_IP>/v1/models"
  backup: "make-backup.sh（部署完成后跑一次，生成完整服务清单并推备份仓）"
deploy:
  gh_token: "${BACKUP_TOKEN}"
  authkey: "${TS_AUTHKEY}"
  ts_api_key: "${TS_API_KEY_IN}"
  http_proxy: "${PROXY}"
  https_proxy: "${PROXY}"
  images:
    magpie: "ghcr.io/zeek-zhao/magpie:${MAGPIE_VER}"
    caddy: "${CADDY_IMAGE:-ghcr.io/zeek-zhao/caddy:2}"
    npm_registry: ""
  magpie:
    providers: ""
    console: "1"
    redact: "1"
YEOF
  echo "[install] 已生成 $CFG（唯一配置，含全部凭据）"
fi

# ── ⓪.5 配置兜底：走到这里还没有 config.yaml → 落样例并友好退出（不终止报错）──
if [ ! -f "$CFG" ]; then
  emit_config_sample
  exit 0
fi

# ── 归权收尾 ────────────────────────────────────────────────────────────────
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true
chmod -R a+rwX "$WORK" 2>/dev/null || true
if [ -n "${DRYRUN:-}" ]; then
  echo "[DRYRUN] 配置就绪（MODE=$MODE），跳过启动 —— config.yaml 摘要："
  grep -E '^(meta:|  host:|  generator:|  lan_ip:|  web_port:|credentials:|  web_key:|deploy:|  gh_token:|  authkey:)' "$CFG" | head -12
  exit 0
fi

# ── ⑦ Tailscale API 固定名保障：同名旧节点先删再启动 ─────────────────────────
if docker volume inspect magpie-gw_magpie-gw-ts-state >/dev/null 2>&1; then
  echo "[ts-api] 检测到 ts-state 卷（节点身份保留）——跳过同名清理，IP 保持不变"
elif [ -n "${TS_API_KEY_IN:-}" ] && [ -n "${TS_HOSTNAME:-}" ]; then
  echo "[ts-api] 检查同名节点（hostname=${TS_HOSTNAME}）…"
  if python3 - "$TS_API_KEY_IN" "$TS_HOSTNAME" <<'PYTS'
import sys, json, base64, urllib.request
key, host = sys.argv[1], sys.argv[2]
auth = 'Basic ' + base64.b64encode((key + ':').encode()).decode()
def api(url, method='GET'):
    r = urllib.request.Request(url, method=method)
    r.add_header('Authorization', auth)
    return urllib.request.urlopen(r, timeout=20)
doc = json.load(api('https://api.tailscale.com/api/v2/tailnet/-/devices'))
def _same(d):
    h = (d.get('hostname') or '').lower()
    dns = ((d.get('dnsName') or '').split('.')[0] or '').lower()
    return host.lower() in (h, dns)
hits = [d for d in doc.get('devices', []) if _same(d)]
if not hits:
    print("[ts-api] 无同名节点，直接启动")
else:
    for d in hits:
        api('https://api.tailscale.com/api/v2/device/' + d['id'], 'DELETE')
        print("[ts-api] 已删除同名旧节点：", d.get('hostname'), d['id'])
PYTS
  then
    sleep 3   # 服务端删除生效窗口
  else
    echo "[ts-api][WARN] 同名清理未完成（key 无效/网络不通）——继续启动；如遇注册冲突请检查 api key" >&2
  fi
fi
# ── 卷属主预置（v20-P4.2p：命名卷首建为 root，magpie 以 MAGPIE_UID 运行会 mkdir 被拒）──
MAGPIE_UID="${MAGPIE_UID:-$(id -u)}"; MAGPIE_GID="${MAGPIE_GID:-$(id -g)}"
echo "[vol] 预置卷属主 ${MAGPIE_UID}:${MAGPIE_GID}"
for _v in magpie-gw-data magpie-gw-config; do
  docker volume create "magpie-gw_${_v}" >/dev/null 2>&1 || true
  docker run --rm -u 0 -v "magpie-gw_${_v}:/d" alpine sh -c "chown -R ${MAGPIE_UID}:${MAGPIE_GID} /d" \
    || echo "[vol][WARN] ${_v} 属主预置失败——手工: docker run --rm -u 0 -v magpie-gw_${_v}:/d alpine chown -R ${MAGPIE_UID}:${MAGPIE_GID} /d" >&2
done
echo "==== 配置完成，启动服务 ===="
if MAGPIE_GW_WORK="$WORK" MAGPIE_GEN_DIR="$WORK/generated" \
   MAGPIE_UID="${MAGPIE_UID:-1000}" MAGPIE_GID="${MAGPIE_GID:-1000}" \
   bash "$KIT/deploy/deploy-up.sh" up -d; then
  _up_ok=1
else
  _up_ok=0
  echo "[HOOK] deploy-up 失败（exit 非 0）——上方输出即完整过程" >&2
  echo "  常见原因：ghcr 未 login（docker login ghcr.io -u <user> -p <PAT>）；docker.sock 权限" >&2
fi
chown -R "${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}" "$WORK" 2>/dev/null || true

# ── 逐容器 healthy 判定 ─────────────────────────────────────────────────────
_up_all_healthy=0
if [ "$_up_ok" = 1 ]; then
  _exp=(magpie-gw magpie-gw-caddy); [ -n "$TS_AUTHKEY" ] && _exp+=(magpie-gw-ts)
  _up_all_healthy=1
  for c in "${_exp[@]}"; do
    st=starting
    for i in $(seq 1 36); do   # 180s（magpie seed 启动实测 1-2 分钟）
      st="$(docker inspect -f '{{.State.Health.Status}}' "$c" 2>/dev/null || echo starting)"
      [ "$st" = healthy ] && break
      [ $((i % 6)) = 0 ] && echo "[wait] $c 健康等待中 …$((i * 5))s" >&2
      sleep 5
    done
    [ "$st" = healthy ] || { _up_all_healthy=0; echo "[WARN] $c 未达 healthy（当前：$st）——docker logs $c 查看详情" >&2; }
  done
fi

# ── TS 就绪后：回填 config.yaml + 证书刷新（SAN 带真实 TS IP/FQDN）────────────
TSIP="$(docker exec magpie-gw-ts tailscale ip -4 2>/dev/null | head -1 || true)"
THOST="$(docker exec magpie-gw-ts hostname 2>/dev/null || echo "${TS_HOSTNAME}")"
TSFQDN="$(docker exec magpie-gw-ts tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*"\(.*\)"$/\1/' | sed 's/\.$//' || true)"
if [ -n "$TSIP" ]; then
  python3 - "$CFG" "$TSIP" "$THOST" "${TSFQDN:-}" <<'PY' 2>/dev/null || \
    sed -i -e "s|ts_ipv4: \"\"|ts_ipv4: \"${TSIP}\"|" "$CFG"
import sys, yaml
path, tsip, thost, tsfq = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
doc = yaml.safe_load(open(path))
doc.setdefault('tailscale', {})['ts_ipv4'] = tsip
doc.setdefault('access', {})['ts_ipv4'] = 'https://' + tsip
doc['access']['ts_name'] = 'https://' + (tsfq or thost)
doc['tailscale']['node_name'] = thost
yaml.safe_dump(doc, open(path, 'w'), allow_unicode=True, sort_keys=False, default_flow_style=False)
PY
  echo "[ts] 已回填 config.yaml：TS IPv4=${TSIP} 节点=${THOST} FQDN=${TSFQDN:-<unknown>}（ts-state 卷持久化，IP 不随重建变化）"
  if [ "$_up_all_healthy" = 1 ] && [ -f "$WORK/generated/wildcard.crt" ]; then
    rm -f "$WORK/generated/wildcard.crt" "$WORK/generated/wildcard.key"
    SKIP_UP=1 MAGPIE_GW_WORK="$WORK" MAGPIE_GEN_DIR="$WORK/generated" bash "$KIT/deploy/deploy-up.sh" >/dev/null 2>&1 || true
    MAGPIE_GW_WORK="$WORK" MAGPIE_GEN_DIR="$WORK/generated" bash "$KIT/deploy/deploy-up.sh" up -d --force-recreate magpie-gw-caddy >/dev/null 2>&1 || true
    echo "[cert] TLS 证书已按真实 TS 地址刷新（recreate caddy 生效）"
  fi
fi

# ── ⑥ 质检报告（services[].test → generated/quality-report.html）─────────────
if [ "$_up_all_healthy" = 1 ]; then
  echo "[check] 逐服务质检（生成 generated/quality-report.html）…"
  MAGPIE_GW_WORK="$WORK" MAGPIE_GEN_DIR="$WORK/generated" bash "$KIT/tools/runtime/quality-check.sh" || \
    echo "[WARN] 质检执行未完成（详见上方输出；报告仍会生成已测部分）" >&2
fi

# ── 帮助页重生成（质检报告入口落页）──────────────────────────────────────────
MAGPIE_GW_WORK="$WORK" MAGPIE_GEN_DIR="$WORK/generated" bash "$KIT/tools/runtime/gen-help.sh" >/dev/null 2>&1 || true
# ── 横幅（④ help 三入口为第一屏 + ⑤ TS 短域名 + ⑧ 镜像形态运维命令）──────────
WK_LINE="$(grep -E '^  web_key:' "$CFG" | head -1 | sed -E 's/^.*web_key:[[:space:]]*"?//; s/".*$//')"
# v20-P4.2j：运维命令块挂载源必须用宿主路径（$WORK 是容器内路径，宿主直接复制会挂错）
HW_LINE="${MAGPIE_HOST_WORK:-<宿主工作目录（本机 $PWD）>}"
LAN_LINE="$(grep -E '^  lan_ip:' "$CFG" | head -1 | sed -E 's/^.*lan_ip:[[:space:]]*"?//; s/".*$//')"
LAN_LINE="${LAN_LINE:-${LAN_IP:-<LAN_IP>}}"
TSN_LINE="${TSFQDN:-${TS_HOSTNAME}}"
HP_LINE="$(grep -E '^  help_password:' "$CFG" | head -1 | sed -E 's/^.*help_password:[[:space:]]*"?//; s/".*$//')"
cat <<EOF

==== magpie-gw 部署完成 ====
■ 帮助页（浏览器打开，含全部入口/凭据/使用说明；Basic 认证）：
    局域网：    https://${LAN_LINE}:8000/help
    TS 域名：   https://${TSN_LINE}/help/
    TS IPv4：   ${TSIP:+https://$TSIP/help/}
    账号：help / 密码：${HP_LINE:-见 config.yaml credentials.help_password}
■ 面板（magpie 控制台，web_key 登录）：
    https://${TSN_LINE}/?k=${WK_LINE}
    ${TSIP:+https://$TSIP/?k=$WK_LINE}
    https://${LAN_LINE}:8000/?k=${WK_LINE}（自签证书需信任一次）
■ 质检报告（逐服务 test 结果）：
    https://${LAN_LINE}:8000/help/quality-report.html
■ 网关 / MCP：
    https://${TSN_LINE}/v1（Bearer gateway_key_usage）
    https://${TSN_LINE}/mcp/magpie/hub
■ 日常运维（宿主机直接跑，镜像内工具形态）：
    docker run --rm -v "$HW_LINE":/work -v /var/run/docker.sock:/var/run/docker.sock ${KIT_IMAGE} /kit/deploy/deploy-up.sh up -d   # 启动/重建
    docker run --rm -v "$HW_LINE":/work -v /var/run/docker.sock:/var/run/docker.sock ${KIT_IMAGE} /kit/tools/runtime/verify.sh all    # 全量自检（应 PASS=18）
    docker run --rm -v "$HW_LINE":/work -v /var/run/docker.sock:/var/run/docker.sock ${KIT_IMAGE} /kit/tools/runtime/quality-check.sh    # 重新质检
    docker run --rm -v "$HW_LINE":/work -v /var/run/docker.sock:/var/run/docker.sock ${KIT_IMAGE} /kit/tools/ops/make-backup.sh      # 推备份仓
    docker run --rm -v "$HW_LINE":/work -v /var/run/docker.sock:/var/run/docker.sock ${KIT_IMAGE} /kit/installer/install.sh      # 升级模式（改配置后刷新物料）
EOF
if [ "${_up_all_healthy:-0}" != 1 ]; then
  echo "[提示] 部署未完全就绪（容器未全 healthy）——重跑升级模式即可：上方 install 命令"
  [ -n "${WK_LINE:-}" ] && echo "       web_key（config.yaml）：${WK_LINE}"
fi
# our-free-model 插件 upstream 缺陷补丁（2026-12-11 实测：attach 模式 403/404）
if docker exec magpie-gw true 2>/dev/null; then
  bash "$KIT/installer/patch-ofm-plugin.sh" magpie-gw && docker restart magpie-gw >/dev/null 2>&1 && echo "[patch] 容器已重启使补丁生效"
else
  echo "[patch] magpie-gw 容器未运行，跳过补丁"
fi
echo "备份推送：make-backup.sh → ${BACKUP_REPO}/${BACKUP_DIR_IN_REPO}/（token 取自 config.yaml deploy.gh_token）"
