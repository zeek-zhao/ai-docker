#!/usr/bin/env bash
# 代码目录：solutions/devbox/
# 分支：deploy/workbuddy
# 用途：devbox 通用镜像入口，渲染配置并启动全部内置服务（SSH/Caddy/终端/DSH/Magpie）
#
# TLS 模式（T22.2，需求方拍板默认 1）：https 自签 → secure context → tmux 拖选 OSC52 直进浏览器剪贴板
SCHEME=$([ "${ENABLE_TLS:-1}" = "1" ] && echo https || echo http)
# =============================================================================
# entrypoint.sh —— devbox 启动入口（PLAN §7.2 六步序列）
# 文档编号：RT-001 · 版本：v1.0 · 2026-11-27 · 维护人：zeek.zhao
# 序列：1权限对齐 → 2密码 → 3配置渲染(见 entrypoint-vpn) → 4目录准备 → 5拉起服务 → 6Caddy前台守护
# =============================================================================
set -euo pipefail

DEV_USER="${DEV_USER:-dev}"
HOST_UID="${HOST_UID:-1000}"
HOST_GID="${HOST_GID:-1000}"
DEV_PASSWORD="${DEV_PASSWORD:-}"
ROOT_PASSWORD="${ROOT_PASSWORD:-}"
# D37：gen-services-md.sh 为子进程，需导出凭据变量才能渲染进 SERVICES.md（auth-gate 本就以 env 方式获取，无新增暴露面）
export DEV_PASSWORD ROOT_PASSWORD DEV_PW_GENERATED
ENABLE_TAILSCALE="${ENABLE_TAILSCALE:-0}"
ENABLE_DSH="${ENABLE_DSH:-0}"
ENABLE_MAGPIE="${ENABLE_MAGPIE:-0}"
RUN_DIR=/run/devbox

log() { echo "[entrypoint] $*"; }

# ---------- 1) 对齐权限：开发用户 UID/GID 对齐本地（PLAN §7.2.1） ----------
mkdir -p "$RUN_DIR"
# D37：ubuntu:24.04 基础镜像自带 ubuntu 用户/组（uid/gid=1000），与 compose 默认
# HOST_UID/GID=1000 冲突（groupadd/useradd 报 already exists → set -e 退出 → restart 循环）。
# 建账号前先清理内置 ubuntu 账号，其余 uid/gid 冲突仍按错误处理（真实占用需人工确认）
userdel -r ubuntu 2>/dev/null || true
groupdel ubuntu 2>/dev/null || true
if ! getent group "$DEV_USER" >/dev/null 2>&1; then
  groupadd -g "$HOST_GID" "$DEV_USER"
fi
if id "$DEV_USER" >/dev/null 2>&1; then
  usermod -o -u "$HOST_UID" -g "$HOST_GID" -d "/home/$DEV_USER" -s /usr/bin/zsh "$DEV_USER"
else
  useradd -M -u "$HOST_UID" -g "$HOST_GID" -d "/home/$DEV_USER" -s /usr/bin/zsh "$DEV_USER"
  cp -a /etc/skel/. "/home/$DEV_USER/"
fi
echo "$DEV_USER ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/dev
chmod 440 /etc/sudoers.d/dev
log "dev 用户就绪: uid=${HOST_UID} gid=${HOST_GID} shell=zsh"

# ---------- 2) 设置密码（TD-009/D30：默认随机生成；显式弱密码仅警告——需求方拍板） ----------
# 未显式提供时生成 24 字符随机密码（openssl rand -base64 18），写入服务汇总文件与启动日志；
# 弱密码（<6 位/纯数字/常见弱表）打警告继续，公网部署请务必显式传入强密码
DEV_PW_GENERATED=0
if [ -z "$DEV_PASSWORD" ]; then
  DEV_PASSWORD="$(openssl rand -base64 18 2>/dev/null || head -c 24 /dev/urandom | base64 | tr -d '/+=' | cut -c1-24)"
  DEV_PW_GENERATED=1
fi
if [ -z "$ROOT_PASSWORD" ]; then
  ROOT_PASSWORD="$(openssl rand -base64 18 2>/dev/null || head -c 24 /dev/urandom | base64 | tr -d '/+=' | cut -c1-24)"
fi
case "$DEV_PASSWORD" in
  [0-9][0-9][0-9][0-9][0-9]*|[0-9][0-9][0-9][0-9]|[0-9][0-9][0-9]|123|123456|password|admin|root|dev|000000|111111)
    log "警告: DEV_PASSWORD 为弱密码，公网部署请更换（本容器仅为联调便利放行）" ;;
esac
if [ ${#DEV_PASSWORD} -lt 6 ] && [ "$DEV_PW_GENERATED" = "0" ]; then
  log "警告: DEV_PASSWORD 长度不足 6 位，存在被暴力破解风险"
fi
echo "$DEV_USER:$DEV_PASSWORD" | chpasswd
echo "root:$ROOT_PASSWORD" | chpasswd
log "密码已写入（dev/root${DEV_PW_GENERATED:+，dev 密码为随机生成，见服务汇总文件}）"

# ---------- 2.5/3) 配置落位说明 ----------
# 配置由入口 entrypoint-vpn.sh 用 render-config 按 config/manifest.yaml 渲染落位
# （values.yaml 挂载优先，镜像内置 values.default.yaml 兜底）。此阶段不再做 age 解密还原。
log "配置由 render-config 渲染落位（见 entrypoint-vpn 日志）"

# ---------- 4) 准备目录（PLAN §7.2.4） ----------
mkdir -p "/home/$DEV_USER/data" "/home/$DEV_USER/.config" "/home/$DEV_USER/go" \
         /var/lib/devbox /var/lib/tailscale /var/run/sshd
# WorkBuddy 宿主根只读挂载在 /home/$DEV_USER/workbuddy，必须排除：否则 chown 递归进整个宿主
# 文件系统（/proc/sys/docker overlay 等）产生海量 EPERM 并卡死启动；逐顶层项 chown 跳过该挂载点。
find "/home/$DEV_USER" -mindepth 1 -maxdepth 1 ! -name workbuddy -exec chown -R "$DEV_USER:$DEV_USER" {} + 2>/dev/null || true
chown "$DEV_USER:$DEV_USER" "/home/$DEV_USER" 2>/dev/null || true
log "目录就绪: /home/$DEV_USER/{data,.config,go}（workbuddy 挂载点已排除 chown）"

# ---------- 5) 拉起服务（PLAN §7.2.5） ----------

# 5.1 SSH（禁 root 直登）
cat > /etc/ssh/sshd_config.d/50-devbox.conf <<EOF
PasswordAuthentication yes
PermitRootLogin no
PrintMotd no
EOF
ssh-keygen -A >/dev/null
/usr/sbin/sshd
log "sshd 已启动（容器内 :22）"

# 5.2 auth-gate 统一会话鉴权（Cookie 签名密钥持久化，重启不失效）
SECRET_FILE=/var/lib/devbox/cookie-secret
if [ ! -s "$SECRET_FILE" ]; then
  openssl rand -hex 32 > "$SECRET_FILE"
  chmod 600 "$SECRET_FILE"
fi
AUTH_USER="$DEV_USER" AUTH_PASSWORD="$DEV_PASSWORD" \
SESSION_TTL_HOURS="${SESSION_TTL_HOURS:-168}" COOKIE_SECRET="$(cat "$SECRET_FILE")" \
LISTEN_ADDR=127.0.0.1:9090 /usr/local/bin/auth-gate &
log "auth-gate 已启动 (127.0.0.1:9090, 会话 ${SESSION_TTL_HOURS:-168}h)"

# 5.3 ttyd Web 终端（以 dev 身份，禁 root 会话，PLAN §6.1）
runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
  /usr/local/bin/ttyd -b /term -p 7681 -W zsh -l &
log "ttyd 已启动 (127.0.0.1:7681, /term)"

# 5.4 filebrowser 文件共享（根目录绑定 devbox 数据目录，PLAN §6.2）
# 注：filebrowser 新版 CLI 拒绝弱密码（"too short"/"too easy"），测试密码 123 无法
# 经 users add 写入；改用 filebrowser hash 生成 bcrypt 哈希后经 users import 注入。
FB_DB_DIR="/home/$DEV_USER/.filebrowser"
FB_DB="$FB_DB_DIR/filebrowser.db"
mkdir -p "$FB_DB_DIR"
chown -R "$DEV_USER:$DEV_USER" "$FB_DB_DIR"
FB_HASH="$(filebrowser hash "$DEV_PASSWORD" 2>/dev/null | tail -1)"
FB_USERS_JSON="/tmp/devbox-fb-users.json"
printf '[{"username":"%s","password":"%s","scope":".","perm":{"admin":true}}]\n' \
  "$DEV_USER" "$FB_HASH" > "$FB_USERS_JSON"
chown "$DEV_USER:$DEV_USER" "$FB_USERS_JSON"
runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" sh -c "\
  filebrowser -d '$FB_DB' config init >/dev/null 2>&1 || true
  if ! filebrowser -d '$FB_DB' users import '$FB_USERS_JSON' >/dev/null 2>&1; then
    filebrowser -d '$FB_DB' users rm '$DEV_USER' >/dev/null 2>&1 || true
    filebrowser -d '$FB_DB' users import '$FB_USERS_JSON' >/dev/null 2>&1 || \
      echo '[devbox][ERROR] filebrowser 用户初始化失败，文件共享登录不可用' >&2
  fi
  exit 0"
rm -f "$FB_USERS_JSON"
runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
  filebrowser -d "$FB_DB" -a 127.0.0.1 -p 8081 -b /file-share -r "/home/$DEV_USER/data" &
log "filebrowser 已启动 (127.0.0.1:8081, /file-share, root=/home/$DEV_USER/data)"

# 5.4b 系统只读视图（方案 C）：容器根目录下的系统配置子集，经独立 filebrowser 只读暴露。
# 实时优先：mount --bind + remount ro（需 CAP_SYS_ADMIN + seccomp/apparmor unconfined）；
# 无权限时自动回落 cp -a 启动快照 + chmod a-w（物理只读）。二者都不允许逃逸到容器真正的 /。
init_sys_view() {
  SYS_VIEW=/export/system
  # DB 必须落在 dev 可写目录（/var/lib/devbox 属 root，dev 无法初始化；数据视图 DB 也在 ~/.filebrowser）
  SYS_DB="/home/$DEV_USER/.filebrowser/fb-sys.db"
  mkdir -p "$SYS_VIEW" "/home/$DEV_USER/.filebrowser"
  chown "$DEV_USER:$DEV_USER" "/home/$DEV_USER/.filebrowser" 2>/dev/null || true
  local _mode="bind"
  # 逐个挂载系统目录子集；bind 失败即回落快照（保持目录树结构一致）
  for p in etc opt usr/local/etc var/log var/lib/devbox root; do
    [ -e "/$p" ] || continue
    mkdir -p "$SYS_VIEW/$(dirname "$p")"
    if ! mount --bind "/$p" "$SYS_VIEW/$p" 2>/dev/null; then
      _mode="snapshot"
      mkdir -p "$SYS_VIEW/$p"
      cp -a "/$p/." "$SYS_VIEW/$p/" 2>/dev/null || true
    else
      # bind 成功；再以只读重挂（第二道保险，即使 filebrowser 权限漏配也写不进去）
      mount -o remount,ro,bind "$SYS_VIEW/$p" 2>/dev/null || true
    fi
  done
  if [ "$_mode" = "snapshot" ]; then
    chmod -R a-w "$SYS_VIEW" 2>/dev/null || true
    log "系统视图采用启动快照模式（无 CAP_SYS_ADMIN/bind 失败，物理只读）"
  else
    log "系统视图采用实时只读 bind 模式（CAP_SYS_ADMIN；内容为容器实时配置）"
  fi
  # 第二个 filebrowser 实例：独立 DB，用户仅 download 权限（不给 create/modify/delete/rename/admin）
  SYS_HASH="$(filebrowser hash "$DEV_PASSWORD" 2>/dev/null | tail -1)"
  SYS_USERS_JSON="/tmp/devbox-fb-sys-users.json"
  printf '[{"username":"%s","password":"%s","scope":".","perm":{"download":true}}]\n' \
    "$DEV_USER" "$SYS_HASH" > "$SYS_USERS_JSON"
  chown "$DEV_USER:$DEV_USER" "$SYS_USERS_JSON"
  runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" sh -c "\
    filebrowser -d '$SYS_DB' config init >/dev/null 2>&1 || true
    if ! filebrowser -d '$SYS_DB' users import '$SYS_USERS_JSON' >/dev/null 2>&1; then
      filebrowser -d '$SYS_DB' users rm '$DEV_USER' >/dev/null 2>&1 || true
      filebrowser -d '$SYS_DB' users import '$SYS_USERS_JSON' >/dev/null 2>&1 || true
    fi
    exit 0"
  rm -f "$SYS_USERS_JSON"
  runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
    filebrowser -d "$SYS_DB" -a 127.0.0.1 -p 8082 -b /sys-share -r "$SYS_VIEW" &
  log "系统视图 filebrowser 已启动 (127.0.0.1:8082, /sys-share, root=$SYS_VIEW, mode=$_mode, 只读)"
}
init_sys_view

# 5.5 HomePage 导航首页（聚合全部对外服务入口，PLAN §6.1）
chown -R "$DEV_USER:$DEV_USER" /opt/homepage
NODE_BIN="$(bash -c '. /opt/nvm/nvm.sh >/dev/null 2>&1; command -v node')"
if [ -n "$NODE_BIN" ] && [ -f /opt/homepage/server.js ]; then
  runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
    PATH="$(dirname "$NODE_BIN"):/usr/local/bin:/usr/bin:/bin" \
    PORT=3000 HOSTNAME=0.0.0.0 node /opt/homepage/server.js &
  log "HomePage 已启动 (127.0.0.1:3000, node=$(basename "$NODE_BIN"))"
else
  log "警告：node 或 /opt/homepage/server.js 缺失，HomePage 未启动"
fi

# 5.6 Tailscale（用户态模式；state 卷持久化免重登录）
# 首启链路：state 缺失时取 auth key —— 优先 TS_AUTHKEY 环境变量，
# 其次读渲染产物 ~/.config/devbox/tailscale-authkey（由 render-config 从 values.yaml 落位）。
# 一旦 /var/lib/tailscale/tailscaled.state 由 named volume 持久化，
# 后续重启走免登录路径（机器身份已在 state 内，仅 up 保持连接）。
if [ "$ENABLE_TAILSCALE" = "1" ]; then
  mkdir -p /var/lib/tailscale
  TS_SOCK=/run/devbox/tailscaled.sock
  # D29 修正：state 存在性判断必须在 tailscaled 启动之前——daemon 启动 ~1s 内即写入空 state，
  # 启动后再判断会恒为「已持久化」而跳过首启解密登录链（首启实机踩坑，见 R19）
  TS_NEEDS_LOGIN=0
  [ ! -f /var/lib/tailscale/tailscaled.state ] && TS_NEEDS_LOGIN=1
  tailscaled --tun=userspace-networking --statedir=/var/lib/tailscale --socket="$TS_SOCK" &
  sleep 2
  TS_UP_ARGS="--hostname=${TS_HOSTNAME:-devbox}"
  # W5-1：移除 ENABLE_TS_EXIT_NODE 出口节点广播——userspace 模式不支持 exit node 服务端，
  # 保留 --advertise-exit-node 只会产生无意义且需管理台 approve 的节点。
  # R21：up 统一后台化+限时探测——authkey 型节点重启后 state 可能失效（Logged out），
  # 前台 up 会无限阻塞拖死整个启动序列；失败只警告，绝不阻塞核心服务
  # TD-021 T3：authkey 解密链提炼成函数（首启与 state 失效回退复用）
  ts_resolve_authkey() {
    TS_AUTHKEY_RESOLVED="${TS_AUTHKEY:-}"
    if [ -z "$TS_AUTHKEY_RESOLVED" ]; then
      # 渲染产物（values.yaml → ~/.config/devbox/tailscale-authkey）
      for f in "/home/$DEV_USER/.config/devbox/tailscale-authkey" /run/devbox/tailscale-authkey; do
        if [ -s "$f" ]; then
          TS_AUTHKEY_RESOLVED="$(tr -d '[:space:]' < "$f")" && [ -n "$TS_AUTHKEY_RESOLVED" ] && break
        fi
      done
    fi
    printf '%s' "$TS_AUTHKEY_RESOLVED"
  }
  ts_up_bg() {
    # $@ = up 参数；返回 0=已连接
    tailscale --socket="$TS_SOCK" up "$@" &
    local UP_PID=$! _i=0
    while [ "$_i" -lt 15 ]; do
      sleep 1; _i=$((_i + 1))
      if tailscale --socket="$TS_SOCK" status >/dev/null 2>&1; then
        return 0
      fi
    done
    kill "$UP_PID" 2>/dev/null
    return 1
  }
  if [ "$TS_NEEDS_LOGIN" = "1" ]; then
    TS_AUTHKEY_RESOLVED="$(ts_resolve_authkey)"
    if [ -n "$TS_AUTHKEY_RESOLVED" ]; then
      log "Tailscale 首启：使用解密 auth key 登录（hostname=${TS_HOSTNAME:-devbox}，advertise-exit-node）"
      if ts_up_bg --authkey="$TS_AUTHKEY_RESOLVED" $TS_UP_ARGS; then
        log "Tailscale 已连接（首次登录）"
      else
        log "警告：tailscale 首启登录未在 15s 内完成（authkey 失效/网络受限），后台重试中；核心服务不受影响"
      fi
    else
      log "提示：state 缺失且未提供 TS_AUTHKEY/tailscale-authkey 文件，tailscaled 已就绪待登录（免重登录需挂载 values.yaml 或命名卷）"
    fi
  else
    log "Tailscale：检测到持久化 state，尝试免登录保持连接"
    if ts_up_bg $TS_UP_ARGS; then
      log "Tailscale 已连接（免登录）"
    else
      # state 失效（authkey ephemeral/节点过期）：回退解密链重登一次
      log "state 失效或登录超时，回退 authkey 重登"
      TS_AUTHKEY_RESOLVED="$(ts_resolve_authkey)"
      if [ -n "$TS_AUTHKEY_RESOLVED" ]; then
        if ts_up_bg --authkey="$TS_AUTHKEY_RESOLVED" $TS_UP_ARGS; then
          log "Tailscale 已重新连接（authkey 重登）"
        else
          log "警告：Tailscale 重登失败（不阻塞核心服务；检查 authkey 有效期/网络）"
        fi
      else
        log "警告：无可用 authkey（TS_AUTHKEY/tailscale-authkey），Tailscale 保持未登录；核心服务不受影响"
      fi
    fi
  fi
  unset TS_AUTHKEY TS_AUTHKEY_RESOLVED
  log "tailscale 已启动（用户态模式；状态卷 /var/lib/tailscale）"
  # M33 T2 / TD-021：探测 Tailscale IP + MagicDNS 写 ts-hosts（上限 30s；结束写 .done 标记）；
  # 结果持久化 ts-hosts.cache；探测为空回落上次缓存（重启首启窗口可用）
  (
    _ts_wait=0
    while [ "$_ts_wait" -lt 15 ]; do
      tailscale --socket="$TS_SOCK" status >/dev/null 2>&1 && break
      _ts_wait=$((_ts_wait+1)); sleep 2
    done
    _ts_out=""
    if tailscale --socket="$TS_SOCK" status >/dev/null 2>&1; then
      _ts_out="$(tailscale --socket="$TS_SOCK" status --json 2>/dev/null | ts-extract-hosts.sh)" || _ts_out=""
    fi
    if [ -z "$_ts_out" ] && [ -s /var/lib/devbox/ts-hosts.cache ]; then
      _ts_out="$(cat /var/lib/devbox/ts-hosts.cache 2>/dev/null)"
      log "Tailscale 探测为空，使用上次缓存：$(echo $_ts_out | tr '\n' ' ')"
    fi
    mkdir -p /run/devbox/dsh 2>/dev/null
    printf '%s\n' $_ts_out > /run/devbox/dsh/ts-hosts 2>/dev/null || true
    : > /run/devbox/dsh/ts-hosts.done 2>/dev/null || true
    if [ -n "$_ts_out" ]; then
      printf '%s\n' "$_ts_out" > /var/lib/devbox/ts-hosts.cache 2>/dev/null || true
      log "Tailscale 信任探测：$(echo $_ts_out | tr '\n' ' ')"
    else
      log "Tailscale 探测无结果（未登录/超时），信任收集走回落路径"
    fi
  ) &
else
  log "tailscale 未启用（ENABLE_TAILSCALE=0）"
fi

# 5.7/5.8 DSH Web + Magpie 的启动封装为函数，延迟到 Caddy 监听之后执行（见文末）。
# 依据（D12/D13 排障实证）：dsh fence 在 entrypoint 早期（反代未就绪时）启动会出现代理信任链异常
# （同参数同 env 的实例在 Caddy 就绪后启动则完全正常，复刻实验 3083=200 / entrypoint 3081=401）。
# desktop 档案为 Electron 应用专属（dsh CLI 报 "profile desktop is managed exclusively by the
# Electron application"），CLI 侧一律使用默认 web profile；desktop 档案保留在镜像内供云端导入参考。
start_dsh() {
  if [ "$ENABLE_DSH" = "1" ]; then
    DSH_BIN="$(ls /opt/nvm/versions/node/*/bin/dsh 2>/dev/null | head -1)"
    NODE_BIN_DIR="$(dirname "${DSH_BIN:-/nonexist}" 2>/dev/null || true)"
    if [ -n "$NODE_BIN_DIR" ] && [ -x "${NODE_BIN_DIR}/dsh" ]; then
      mkdir -p "$RUN_DIR/dsh"
      # M10/D26：web 档案插件播种——dsh web 运行于 ~/.dsh/profiles/web（desktop 是 Electron 专属），
      # 首启（web 档案不存在时）用镜像模板 /opt/devbox-skel/web-profile 原位迁移（mv 同文件系统零拷贝），
      # 插件面板即出现完整插件列表；模板属 root，落家目录后统一交还 dev
      if [ ! -f "/home/$DEV_USER/.dsh/profiles/web/package.json" ]; then
        mkdir -p "/home/$DEV_USER/.dsh/profiles"
        if [ -d "/home/$DEV_USER/.dsh/profiles/desktop" ]; then
          # M19/T19.1 瘦身：镜像不双拷模板，从 desktop 硬链接树生成 web 档案（零额外空间）
          cp -al "/home/$DEV_USER/.dsh/profiles/desktop" "/home/$DEV_USER/.dsh/profiles/web" \
            && echo "[entrypoint] web 档案已从 desktop 硬链接播种" \
            || echo "[warn] web 档案硬链接播种失败，dsh 将使用默认空档案"
        else
          echo "[warn] 无 desktop 档案可播种，dsh 将使用默认空档案"
        fi
      fi
      # M15：对外地址解析链（用户报告 url.txt 落 127.0.0.1）——
      # DSH_PUBLIC_URL 显式 > PUBLIC_URL（.env 集中配置，含宿主地址）> 容器 IP 探测 > 127.0.0.1 兜底；
      # 容器无法感知宿主端口映射，精确对外地址请用 PUBLIC_URL 配置
      if [ -z "${DSH_PUBLIC_URL:-}" ] && [ -n "${PUBLIC_URL:-}" ]; then
        DSH_PUBLIC_URL="${PUBLIC_URL%/}/dsh/"
      fi
      if [ -z "${DSH_PUBLIC_URL:-}" ] && [ "$ENABLE_TAILSCALE" = "1" ] && [ -s "$RUN_DIR/dsh/ts-hosts" ]; then
        _dhost="$(grep -v '^100\.' "$RUN_DIR/dsh/ts-hosts" 2>/dev/null | head -1)"; [ -z "$_dhost" ] && _dhost="$(head -1 "$RUN_DIR/dsh/ts-hosts")"
        DSH_PUBLIC_URL="${SCHEME}://${_dhost}:${WEB_PORT:-8080}/dsh/"
        log "DSH_PUBLIC_URL 采用 Tailscale 探测地址：$DSH_PUBLIC_URL"
      fi
      if [ -z "${DSH_PUBLIC_URL:-}" ]; then
        _CIP="$(hostname -I 2>/dev/null | awk '{print $1}')"
        [ -n "$_CIP" ] && DSH_PUBLIC_URL="${SCHEME}://${_CIP}:8080/dsh/"
      fi
      DSH_PUBLIC_URL="${DSH_PUBLIC_URL:-${SCHEME}://127.0.0.1:8080/dsh/}"
      # D12 实证：dsh fence 在代理场景校验 X-Forwarded-Host 必须 ∈ trusted-host（Caddy 无法删/改 XFH 自动头）
      # M29：多来源信任收集——逐个列举（禁通配符/0.0.0.0）：
      #   ① DSH_PUBLIC_URL host ② PUBLIC_URL host ③ 容器全部 IPv4（hostname -I）
      #   ④ tailscale0 网卡 100.x（容器内可见时）⑤ DEVBOX_EXTRA_TRUSTED_HOSTS（用户额外域名/公网 IP，空格分隔）
      #   ⑥ 代理环境（HTTP(S)_PROXY）仅记录提示，不做信任来源（代理地址非浏览器 Host）
      _ths=""; _th_add() { [ -n "$1" ] || return 0; case " $_ths " in *" $1 "*) ;; *) _ths="$_ths $1";; esac; }
      _th_host() { printf '%s' "$1" | sed -E 's|^https?://([^/:]+).*|\1|'; }
      _th_add "$(_th_host "$DSH_PUBLIC_URL")"
      _th_add "$(_th_host "${PUBLIC_URL:-}")"
      for _ip in $(hostname -I 2>/dev/null); do _th_add "$_ip"; done
      # M33 T2 / TD-021 T1：等待探测落盘（非空或 .done 标记，上限 30s，超时不阻塞核心服务）
      if [ "$ENABLE_TAILSCALE" = "1" ]; then
        _tsw=0
        while [ "$_tsw" -lt 15 ]; do
          [ -s "$RUN_DIR/dsh/ts-hosts" ] && break
          [ -f "$RUN_DIR/dsh/ts-hosts.done" ] && break
          sleep 2; _tsw=$((_tsw+1))
        done
      fi
      # TD-021 T2：探测文件为空时回落持久化缓存，再回落 100.x 网卡探测（userspace 模式通常无此网卡）
      if [ -s "$RUN_DIR/dsh/ts-hosts" ]; then
        for _th in $(cat "$RUN_DIR/dsh/ts-hosts" 2>/dev/null); do _th_add "$_th"; done
      elif [ -s /var/lib/devbox/ts-hosts.cache ]; then
        log "ts-hosts 为空，使用持久化缓存"
        for _th in $(cat /var/lib/devbox/ts-hosts.cache 2>/dev/null); do _th_add "$_th"; done
      else
        _tsip=""; _tsip="$(ip -4 addr show tailscale0 2>/dev/null | grep -oE '100\.[0-9]+\.[0-9]+\.[0-9]+' | head -1)" || _tsip=""; _th_add "$_tsip"
      fi
      for _x in ${DEVBOX_EXTRA_TRUSTED_HOSTS:-}; do _th_add "$_x"; done
      _ths="$(printf '%s\n' $_ths | tr ' ' '\n' | sed '/^$/d')"
      printf '%s\n' $_ths > "$RUN_DIR/dsh/trusted-hosts.txt" 2>/dev/null || true
      _th_n="$(printf '%s\n' $_ths | grep -c . || true)"
      log "DSH 信任来源 ${_th_n} 个：$(echo $_ths | tr '\n' ' ')"
      if [ -n "${HTTPS_PROXY:-}${https_proxy:-}${HTTP_PROXY:-}${http_proxy:-}" ]; then log "提示：检测到代理环境变量，浏览器经代理访问时 Host 为代理后地址，请将其加入 DEVBOX_EXTRA_TRUSTED_HOSTS"; fi
      set -- dsh web --host 127.0.0.1 --port 3081 --no-open --public-url "$DSH_PUBLIC_URL"
      for _h in $_ths; do set -- "$@" --trusted-host "$_h"; done
      # FIX(token-sync)：/tmp/dsh-web.log 以 >> 追加，容器 stop/start 后跨次累积。
      # 若直接对全日志 grep|tail -1，会在本次 token 输出前抓到上次遗留的旧 token，
      # 导致 url.txt/SERVICES.md 记录失效链接（浏览器实测旧 token 401、新 token 303）。
      # 记录启动前行数，之后只在新追加的日志区间内抓取本次 token。
      : >> /tmp/dsh-web.log 2>/dev/null || true
      DSH_LOG_LINES_BEFORE="$(wc -l < /tmp/dsh-web.log 2>/dev/null || echo 0)"
      (
        runuser -u "$DEV_USER" -- env \
          HOME="/home/$DEV_USER" PATH="${NODE_BIN_DIR}:/usr/local/bin:/usr/bin:/bin" DSH_PUBLIC_URL="$DSH_PUBLIC_URL" DEVBOX_EXTRA_TRUSTED_HOSTS="${DEVBOX_EXTRA_TRUSTED_HOSTS:-}" PUBLIC_URL="${PUBLIC_URL:-}" \
          MAGPIE_GATEWAY_KEY="${MAGPIE_GATEWAY_KEY:-}" \
          sh -c 'cd "$HOME" && exec "$@" >>/tmp/dsh-web.log 2>&1' sh "$@"
      ) &
      # M10/D26 排障：22 插件档案使 dsh web 初始化 >3s，token URL 迟出；
      # grep 空匹配在 set -o pipefail + set -e 下会退出整个 entrypoint（Exited(1) 根因）——
      # 轮询等待（最多 30s）并对 grep 空匹配兜底（|| true）
      DSH_URL=""
      _dsh_i=0
      while [ "$_dsh_i" -lt 30 ]; do
        # 只看本次启动新增的日志行（跳过 DSH_LOG_LINES_BEFORE 行之前的历史 token）
        DSH_URL="$(tail -n "+$((DSH_LOG_LINES_BEFORE + 1))" /tmp/dsh-web.log 2>/dev/null | grep -oE '(https?)://[^ ]*token=[A-Za-z0-9._-]*' | tail -1 || true)"
        [ -n "$DSH_URL" ] && break
        sleep 1
        _dsh_i=$((_dsh_i + 1))
      done
      if [ -n "$DSH_URL" ]; then
        printf '%s\n' "$DSH_URL" > "$RUN_DIR/dsh/url.txt"
        log "DSH 登录链接（把入口前缀换成宿主映射后访问）：$DSH_URL"
      else
        log "警告：未抓取到 dsh 登录 token 链接（docker exec cat /tmp/dsh-web.log 查看）"
      fi
      touch "$RUN_DIR/dsh/enabled"
      log "DSH 已启动（dsh web 默认档案，127.0.0.1:3081；日志 /tmp/dsh-web.log）"
    else
      log "警告：ENABLE_DSH=1 但镜像内未找到 dsh 可执行，/dsh 将返回 503"
    fi
  else
    log "DSH 未启用（ENABLE_DSH=0）"
  fi
}

# W3-4：Magpie key 配置优先，空则随机生成并持久化（重启不变）；web/gateway 拆分，绝不共用字面量。
# Magpie 硬约束：key ≥16 字符且仅 [A-Za-z0-9._~-]，随机串取 24 位十六进制满足之。
_ensure_magpie_key() {
  _name="$1"          # magpie-web-key / magpie-gateway-key
  _varname="$2"       # 环境变量名（MAGPIE_WEB_KEY / MAGPIE_GATEWAY_KEY）
  _persist="/var/lib/devbox/$_name"
  eval "_val=\"\${${_varname}:-}\""   # 取环境变量值（set -u 安全）
  if [ -z "$_val" ] && [ -s "$_persist" ]; then
    _val="$(cat "$_persist")"
  fi
  if [ -z "$_val" ]; then
    _val="$(openssl rand -hex 12 2>/dev/null || head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-24)"
    mkdir -p /var/lib/devbox && printf '%s' "$_val" > "$_persist" && chmod 600 "$_persist"
    log "已随机生成并持久化 $_name（/var/lib/devbox/，重启不变）"
  fi
  eval "${_varname}=\"$_val\""
}

start_magpie() {
  if [ "$ENABLE_MAGPIE" = "1" ]; then
    if command -v magpie >/dev/null 2>&1; then
      mkdir -p "$RUN_DIR/magpie"
      # TD-022/O3：对外地址回落链——MAGPIE_WEB_URL 显式 > PUBLIC_URL > ts-hosts(MagicDNS) > 容器 IP > 127.0.0.1
      if [ -z "${MAGPIE_WEB_URL:-}" ]; then
        if [ -n "${PUBLIC_URL:-}" ]; then
          MAGPIE_WEB_URL="${PUBLIC_URL%/}/magpie/"
        elif [ -s "$RUN_DIR/dsh/ts-hosts" ]; then
          _mhost="$(grep -v '^100\.' "$RUN_DIR/dsh/ts-hosts" 2>/dev/null | head -1)"; [ -z "$_mhost" ] && _mhost="$(head -1 "$RUN_DIR/dsh/ts-hosts")"
          MAGPIE_WEB_URL="${SCHEME}://${_mhost}:${WEB_PORT:-8080}/magpie/"
        else
          _CIP="$(hostname -I 2>/dev/null | awk '{print $1}')"
          [ -n "$_CIP" ] && MAGPIE_WEB_URL="${SCHEME}://${_CIP}:8080/magpie/" || MAGPIE_WEB_URL="${SCHEME}://127.0.0.1:8080/magpie/"
        fi
      fi
      # W3-4：面板 key 由 _ensure_magpie_key 保证（配置优先/空则随机持久化），链接见 SERVICES.md
      # M15：去掉 --gateway——gateway 模式会禁用面板的 Agents/Sessions/Library（用户「找不到 agent」根因）；
      # 实测无 --gateway 时网关 3425 照常监听，DSH 供给链路（M11）不受影响
      runuser -u "$DEV_USER" -- env \
        HOME="/home/$DEV_USER" MAGPIE_WEB_KEY="$MAGPIE_WEB_KEY" MAGPIE_GATEWAY_KEY="$MAGPIE_GATEWAY_KEY" MAGPIE_WEB_URL="$MAGPIE_WEB_URL" \
        MAGPIE_TRUST_PROXY=1 \
        sh -c 'cd "$HOME" && exec magpie web --addr 127.0.0.1:3430 --no-open >/tmp/magpie-web.log 2>&1' &
      touch "$RUN_DIR/magpie/enabled"
      log "Magpie 已启动（面板 127.0.0.1:3430 + 网关 3425；入口 /magpie/?k=，key 见 SERVICES.md；对外 URL $MAGPIE_WEB_URL）"
    else
      log "警告：ENABLE_MAGPIE=1 但镜像内未找到 magpie 可执行，/magpie 将返回 503"
    fi
  else
    log "Magpie 未启用（ENABLE_MAGPIE=0）"
  fi
}

# ---------- 6) Caddy 单端口统一反代（PLAN §7.2.5/7.2.6） ----------
# 顺序（D12 时序实证）：Caddy 先监听 → dsh/magpie 在反代就绪后启动 → wait 前台守护
CADDY_CONF="/etc/devbox/caddy/Caddyfile"
if [ "${ENABLE_TLS:-1}" = "1" ]; then
  mkdir -p /run/devbox /var/lib/devbox/tls
  # 自签证书对（CN=devbox）：tls internal 按需签发无法处理无域名（IP 访问）站点（握手 550 internal error 实测），
  # 故预生成固定证书对——文件指令形态对任意 IP 生效；证书落 /var/lib/devbox，容器 restart 间保持，避免浏览器重复信任
  if [ ! -f /var/lib/devbox/tls/cert.pem ]; then
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
      -keyout /var/lib/devbox/tls/key.pem -out /var/lib/devbox/tls/cert.pem \
      -subj "/CN=devbox" -addext "subjectAltName=DNS:devbox,DNS:localhost,IP:127.0.0.1" >/dev/null 2>&1
    chmod 600 /var/lib/devbox/tls/key.pem
  fi
  sed "s|^:8080 {|&\n\ttls /var/lib/devbox/tls/cert.pem /var/lib/devbox/tls/key.pem|" "$CADDY_CONF" > /run/devbox/Caddyfile.gen
  if grep -q "tls /var/lib" /run/devbox/Caddyfile.gen; then
    CADDY_CONF="/run/devbox/Caddyfile.gen"
    log "Caddy TLS 已启用（自签证书；浏览器访问 https://IP:8080 需手动信任一次；secure context 下 tmux 拖选即复制）"
  else
    log "警告：tls 注入失败，回退 http"
  fi
else
  log "TLS 未启用（ENABLE_TLS=0）：tmux 拖选自动复制需 secure context，建议开启"
fi
log "Caddy 启动（对外 :8080，${SCHEME}，统一会话鉴权）"
/usr/local/bin/caddy run --config "$CADDY_CONF" --adapter caddyfile &
CADDY_PID=$!
_wait_i=0
while [ "$_wait_i" -lt 30 ]; do
  if curl -skf -o /dev/null "${SCHEME}://127.0.0.1:8080/" 2>/dev/null; then
    break
  fi
  sleep 1
  _wait_i=$((_wait_i + 1))
done
log "Caddy 就绪（等待 ${_wait_i}s），启动 DSH/Magpie"
# W3-4：key 保障需在两个服务启动前完成（DSH 插件也要用 gateway key）
_ensure_magpie_key magpie-web-key MAGPIE_WEB_KEY
_ensure_magpie_key magpie-gateway-key MAGPIE_GATEWAY_KEY
start_dsh
start_magpie

# ---------- 6.1) 服务汇总文件（TD-009/T13.4；TD-022/T1 改 gen-services-md.sh 统一生成+即用链接） ----------
SUMMARY="${RUN_DIR}/SERVICES.md"
ENABLE_DSH="${ENABLE_DSH:-0}" ENABLE_MAGPIE="${ENABLE_MAGPIE:-0}" MAGPIE_WEB_KEY="${MAGPIE_WEB_KEY:-}" \
  /usr/local/share/devbox/tools/gen-services-md.sh || log "警告：SERVICES.md 生成失败（gen-services-md.sh 非 0 退出）"
# W4：gen-services-md.sh 会重写整个 SERVICES.md，故 VPN（本地）段须在其后再追加（幂等）
if [ "${ENABLE_VPN:-0}" = "1" ]; then
  WEB_PORT="${WEB_PORT:-8080}" bash /usr/local/share/devbox/tools/vpn-sub.sh --port "$WEB_PORT" --tls 0 >/dev/null 2>&1 \
    || log "警告：VPN 本地订阅段追加失败，不影响启动"
fi
log "服务汇总已生成: docker exec $(hostname) cat /run/devbox/SERVICES.md"
# TD-022/T1：启动即打印唯一凭据视图（替代散落的完成提示）
echo "===== DevBox 服务一览（凭据与即用链接） ====="
cat "$SUMMARY" || true
echo "===== 以上为唯一凭据视图，重跑 gen-services-md.sh 可刷新 ====="

# M19/T19.7：Magpie 每日自动备份（默认关；ENABLE_MAGPIE_BACKUP=1 开启，GH_TOKEN 走容器 env 或密文还原产物）
if [ "${ENABLE_MAGPIE_BACKUP:-0}" = "1" ]; then
  (while true; do
     sleep "${MAGPIE_BACKUP_INTERVAL:-86400}"
     GH_SRC="${GH_TOKEN:-}"
     if [ -z "$GH_SRC" ] && [ -f "/home/$DEV_USER/.config/devbox/tokens.env" ]; then
       GH_SRC=$(grep -E "^GH_TOKEN=" "/home/$DEV_USER/.config/devbox/tokens.env" | tail -1 | cut -d= -f2-)
     fi
     [ -z "$GH_SRC" ] && { log "备份跳过（无 GH_TOKEN）"; continue; }
     [ -d "/home/$DEV_USER/.config/magpie" ] || { log "备份跳过（magpie 配置不存在）"; continue; }
     runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" GH_TOKEN="$GH_SRC" \
       MAGPIE_BACKUP_PASSPHRASE="${MAGPIE_BACKUP_PASSPHRASE:-GITHUB_TOKEN}" \
       /usr/local/bin/magpie-backup.sh >/dev/null 2>&1 \
       && log "Magpie 自动备份成功" || log "Magpie 自动备份失败（下轮重试）"
   done) &
  log "Magpie 自动备份已启用（每 $(( ${MAGPIE_BACKUP_INTERVAL:-86400} / 3600 ))h；compose: ENABLE_MAGPIE_BACKUP=1）"
fi

# M33 O6：dsh-market gist 数据定时备份（默认关；ENABLE_MARKET_BACKUP=1 开启；结果写日志文件供巡检）
if [ "${ENABLE_MARKET_BACKUP:-0}" = "1" ]; then
  mkdir -p /run/devbox/backup-logs
  (while true; do
     sleep "${MARKET_BACKUP_INTERVAL:-86400}"
     GH_SRC="${GH_TOKEN:-}"
     if [ -z "$GH_SRC" ] && [ -f "/home/$DEV_USER/.config/devbox/tokens.env" ]; then
       GH_SRC=$(grep -E "^GH_TOKEN=" "/home/$DEV_USER/.config/devbox/tokens.env" | tail -1 | cut -d= -f2-)
     fi
     [ -z "$GH_SRC" ] && { log "market 备份跳过（无 GH_TOKEN）"; continue; }
     _tg=/tmp/market-backup.$$.tgz
     runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
       sh -c "cd ~/.dsh && tar czf /tmp/market-user.tgz market 2>/dev/null" && mv /tmp/market-user.tgz "$_tg" || { printf '%s market-backup rc=1（打包失败）\n' "$(date '+%F %T')" >> /run/devbox/backup-logs/market.log; continue; }
     GH_TOKEN="$GH_SRC" gh gist edit "${DSH_MARKET_GIST:-}" "$_tg" >/dev/null 2>&1 && _rc=0 || _rc=1
     rm -f "$_tg"
     printf '%s market-backup rc=%s\n' "$(date '+%F %T')" "$_rc" >> /run/devbox/backup-logs/market.log
     [ "$_rc" -eq 0 ] && log "dsh-market 自动备份成功" || log "dsh-market 自动备份失败（详见 /run/devbox/backup-logs/market.log）"
   done) &
  log "dsh-market 自动备份已启用（每 $(( ${MARKET_BACKUP_INTERVAL:-86400} / 3600 ))h）"
fi

wait "$CADDY_PID"
