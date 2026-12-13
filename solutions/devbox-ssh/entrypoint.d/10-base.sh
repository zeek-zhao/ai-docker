#!/usr/bin/env bash
# 10-base.sh —— 用户/目录/权限/SSH/auth-gate/ttyd + Caddy 网关
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

start_base() {
# v18 B：WEB_PORT 唯一事实源=deploy-state.yaml（deploy-up.sh 注入）；镜像内裸跑
# （如 CI 冒烟 docker run）无该变量时给默认值，避免 set -u 崩溃（fix: smoke-test）
WEB_PORT="${WEB_PORT:-8000}"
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
fi
# v19 R38：skel 播种改为无条件幂等（no-clobber）——原先只在新建用户时 cp -a，老用户
#   复用（宿主 UID 变更重建容器等场景）会跳过，导致 bind 挂载的 ~/.dsh 缺
#   settings.yaml（RF-007 基准矩阵要求 600；e2e B11/bats RF-PERM2 因此 FAIL/skip）。
#   -n 不覆盖已有文件，UI/守卫管理的既有内容不受影响。
# v6.4 §term：skel 终端配置（幂等 no-clobber，缺则生成，不覆盖用户自定义）
#   .zshrc：简洁提示符 + tmux 用法提示；.tmux.conf.local：gpakosz 配置的用户覆盖层，
#   开 OSC52（ttyd 1.7.7 支持）使 tmux copy-mode 复制直达系统剪贴板。
_zshrc="/etc/skel/.zshrc"
if [ ! -f "$_zshrc" ]; then
  cat > "$_zshrc" <<'ZRC'
# devbox 默认 zsh 配置（可自由修改，镜像不会覆盖已有文件）
autoload -Uz vcs_info compinit && compinit
zstyle ':vcs_info:git:*' formats ' %F{cyan}%b%f'
setopt PROMPT_SUBST SHARE_HISTORY HIST_IGNORE_DUPS
HISTSIZE=10000; HISTFILE="$HOME/.zsh_history"
PROMPT='%F{green}%n@devbox%f %F{blue}%~%f${vcs_info_msg_0_} %# '
# tmux 提示：会话由 ttyd 自动 attach（main）；断开=Ctrl-b d，滚动/复制=Ctrl-b [ 进入 copy-mode
# 复制到系统剪贴板：copy-mode 内选中后按 y（OSC52，经 ttyd 透传）；粘贴=Ctrl-b ]
[ -t 1 ] && print -P "%F{yellow}[devbox]%f tmux 已启用：Ctrl-b d 分离 · Ctrl-b [ 复制模式 · y 复制到剪贴板"
ZRC
  chmod 644 "$_zshrc"
fi
_tmux_local="/etc/skel/.tmux.conf.local"
if [ ! -f "$_tmux_local" ]; then
  printf '# devbox 用户 tmux 覆盖层（gpakosz/.tmux 约定）\nset -g set-clipboard on\nset -g history-limit 5000\n' > "$_tmux_local"
  chmod 644 "$_tmux_local"
fi
cp -an /etc/skel/. "/home/$DEV_USER/" 2>/dev/null || true
# v19 R38 补充：~/.dsh 实际是符号链接（→ data/.dsh，v17 P0 迁移），GNU cp -an 对
#   「目录符号链接」按非目录文件拒绝（cannot overwrite non-directory）——对 .dsh 内
#   种子文件逐个显式补种（单文件 -n 语义正常：存在即跳过）。
for _sf in /etc/skel/.dsh/* /etc/skel/.dsh/.[!.]*; do
  [ -e "$_sf" ] || continue
  cp -an "$_sf" "/home/$DEV_USER/.dsh/" 2>/dev/null || true
done
echo "$DEV_USER ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/dev
chmod 440 /etc/sudoers.d/dev
log "dev 用户就绪: uid=${HOST_UID} gid=${HOST_GID} shell=zsh"

# ---------- 2) 设置密码（v8 R1：分场景生成，共用凭证库，幂等重启不变） ----------
# workbuddy：缺配置自动生成+持久化；local：询问/随机；STRICT_SECRETS=1 报错。
# 显式值（values.yaml/-e 注入）永远优先；持久化值重启沿用，绝不重复生成。
DEV_PW_GENERATED=0
if [ -z "$DEV_PASSWORD" ]; then
  DEV_PASSWORD="$(ensure_credential 'dev-password' password '' 'DEV_PASSWORD（容器用户密码）')"
  DEV_PW_GENERATED=1
fi
if [ -z "$ROOT_PASSWORD" ]; then
  ROOT_PASSWORD="$(ensure_credential 'root-password' password '' 'ROOT_PASSWORD（容器 root 密码）')"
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
# 配置已由 start_vpn/20-render.sh 用 render-config 按 config/manifest.yaml 渲染落位
# （values.yaml 挂载优先，镜像内置 values.default.yaml 兜底）。此阶段不再做 age 解密还原。
log "配置由 render-config 渲染落位（见 start_vpn 渲染日志）"

# ---------- 4) 准备目录（PLAN §7.2.4） ----------
# v9 M3：/workspace 与 /home/dev/workbuddy 为可选挂载点，必须预先建目录（docker 自动建会属主 root）；
#        属主仅对挂载点本身非递归调整，且仅在未挂载时（挂载进来的宿主目录属主由宿主侧决定，
#        容器内 dev 与 HOST_UID/GID 对齐后天然匹配，递归 chown 会扫进宿主文件系统）。
mkdir -p "/home/$DEV_USER/data" "/home/$DEV_USER/.config" "/home/$DEV_USER/go" \
         "/home/$DEV_USER/workbuddy" /workspace \
         /var/lib/devbox /var/lib/tailscale /var/run/sshd
for _mp in "/home/$DEV_USER/workbuddy" /workspace; do
  if mountpoint -q "$_mp" 2>/dev/null; then
    log "挂载点已挂载，跳过属主调整: $_mp"
  else
    chown "$DEV_USER:$DEV_USER" "$_mp" 2>/dev/null || true
  fi
done
# WorkBuddy 宿主根只读挂载在 /home/$DEV_USER/workbuddy，必须排除：否则 chown 递归进整个宿主
# 文件系统（/proc/sys/docker overlay 等）产生海量 EPERM 并卡死启动；逐顶层项 chown 跳过该挂载点。
# v11 C4/Q4：每次重启对家目录全量 chown -R 扫盘（DSH 档案+Magpie node_modules 量级大）成本高——
#   改为先 find 早退探测（! -user 命中第一条即停，全对齐时近零成本），仅存在属主漂移的顶层项才递归。
find "/home/$DEV_USER" -mindepth 1 -maxdepth 1 ! -name workbuddy | while IFS= read -r _top; do
  if [ -n "$(find "$_top" ! -user "$DEV_USER" -print -quit 2>/dev/null)" ]; then
    chown -R "$DEV_USER:$DEV_USER" "$_top" 2>/dev/null || true
    log "属主回收（存在漂移，递归）: $_top"
  fi
done
chown "$DEV_USER:$DEV_USER" "/home/$DEV_USER" 2>/dev/null || true
log "目录就绪: /home/$DEV_USER/{data,.config,go} + /workspace（挂载点属主已对齐，递归 chown 排除挂载点）"
# 5.1 SSH（禁 root 直登）
cat > /etc/ssh/sshd_config.d/50-devbox.conf <<EOF
PasswordAuthentication yes
PermitRootLogin no
PrintMotd no
EOF
ssh-keygen -A >/dev/null
/usr/sbin/sshd
log "sshd 已启动（容器内 :22）"

# 5.2 auth-gate 统一会话鉴权（Cookie 签名密钥持久化，重启不失效；v8 R1 共用凭证库分场景）
COOKIE_SECRET="$(ensure_credential 'cookie-secret' sessionsecret '' 'cookie-secret（会话签名密钥）')"
AUTH_USER="$DEV_USER" AUTH_PASSWORD="$DEV_PASSWORD" \
SESSION_TTL_HOURS="${SESSION_TTL_HOURS:-168}" COOKIE_SECRET="$COOKIE_SECRET" \
SSO_PEERS_FILE=/run/devbox/dsh/trusted-hosts.txt SSO_PORT="${WEB_PORT:-8000}" LISTEN_ADDR=127.0.0.1:9090 /usr/local/bin/auth-gate &
log "auth-gate 已启动 (127.0.0.1:9090, 会话 ${SESSION_TTL_HOURS:-168}h, SSO 同步开)"

# 5.3 ttyd Web 终端（以 dev 身份，禁 root 会话，PLAN §6.1）
# ttyd 修正：-w 工作目录 + 字号/回滚/光标/去关页弹窗参数（2026-12-09 EXEC-HANDOFF-R36R37）。
# 注意必须用 `zsh -l` 而非 `zsh -li`：实测（新旧镜像一致）ttyd 1.7.7 在本宿主派生 interactive
# 子进程（显式 -i）时段错误退出；`zsh -l` 挂 pty 后自动为 interactive，提示符正常渲染。
# v6.4：子命令包一层 tmux（attach-or-create，断线重连恢复会话）+ skel .zshrc/.tmux.conf.local
#   提供 OSC52 剪贴板（set-clipboard on）与 tmux 用法提示；剪贴板链路 = ttyd -W + https 安全上下文。
runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
  /usr/local/bin/ttyd -b /term -p 7681 -W -m 8 -T xterm-256color \
  -t fontSize=14 -t scrollback=5000 -t cursorBlink=true -t disableLeaveAlert=true \
  -w "/home/$DEV_USER" tmux new-session -A -s main zsh -l &
log "ttyd 已启动 (127.0.0.1:7681, /term)"

# v13 §5.4.2：磁盘水位检查——<2GB 告警、<512MB 时跳过档案播种等重操作并记录
DISK_AVAIL_KB="$(df -Pk /home 2>/dev/null | awk 'NR==2{print $4+0}')"
DISK_AVAIL_MB=$((DISK_AVAIL_KB / 1024))
if [ "$DISK_AVAIL_MB" -lt 512 ]; then
  DEVBOX_LOW_DISK=critical
  log "ERROR v13 磁盘水位告急：/home 可用 ${DISK_AVAIL_MB}MB（<512MB），跳过 DSH 档案播种等非必要拷贝（见 SERVICES.md）"
elif [ "$DISK_AVAIL_MB" -lt 2048 ]; then
  DEVBOX_LOW_DISK=warn
  log "警告 v13 磁盘水位偏低：/home 可用 ${DISK_AVAIL_MB}MB（<2GB），DSH 播种将自动回落硬链接"
else
  DEVBOX_LOW_DISK=ok
fi
export DEVBOX_LOW_DISK DISK_AVAIL_MB   # 供 60-dsh 播种与 80-services 写汇总读取

}

start_caddy() {
# ---------- 6) Caddy 单端口统一反代（PLAN §7.2.5/7.2.6） ----------
# v19 合并：devbox-ssh 基线 = devbox 增量主体 + 本文件 TLS SAN 幂等段（devbox-ssh 特有改进）
# 顺序（D12 时序实证）：Caddy 先监听 → dsh/magpie 在反代就绪后启动 → wait 前台守护
CADDY_CONF="/etc/devbox/caddy/Caddyfile"
# v21-M3 修复：模板就位（镜像内模板 → /etc/devbox/caddy/；{$WEB_PORT:8000} 由 Caddy 运行时 env 解析）
mkdir -p /etc/devbox/caddy
[ -f "$CADDY_CONF" ] || cp /usr/local/share/devbox/config/vpn/Caddyfile "$CADDY_CONF"
if [ "${ENABLE_TLS:-1}" = "1" ]; then
  mkdir -p /run/devbox /var/lib/devbox/tls
  # 自签证书对（CN=devbox）：tls internal 按需签发无法处理无域名（IP 访问）站点（握手 550 internal error 实测），
  # 故预生成固定证书对——文件指令形态对任意 IP 生效；证书落 /var/lib/devbox，容器 restart 间保持，避免浏览器重复信任。
  # SP-DVBOX-004 §5 san：SAN 需含 LAN_IP；SAN 变化（宿主换网段）才重签，未变绝不重签（mtime 幂等）
  _san_want="DNS:devbox,DNS:localhost,IP:127.0.0.1"
  _lan_ip="${LAN_IP:-$(hostname -I 2>/dev/null | awk '{print $1}')}"   # 优先 config hosts[0]（宿主 IP；bridge 下 hostname -I 为容器 IP）
  if [ -n "$_lan_ip" ]; then _san_want="$_san_want,IP:$_lan_ip"; fi
  # v21：config hosts 列表并入 SAN（IP 项→IP:；域名项→DNS:），站点地址变更即重签（幂等比对不变）
  if [ -n "${CADDY_HOSTS:-}" ]; then
    local _h _old_ifs="$IFS"; IFS=','
    for _h in $CADDY_HOSTS; do
      IFS="$_old_ifs"
      _h="$(printf '%s' "$_h" | sed 's/^ *//;s/ *$//')"
      [ -n "$_h" ] || continue
      case "$_h" in *'*'*) ;; # 通配项跳过 SAN（文件证书照发）
        [0-9]*.*.*.[0-9]) case ",$_san_want," in *",IP:$_h,"*) ;; *) _san_want="$_san_want,IP:$_h";; esac;;
        *) case ",$_san_want," in *",DNS:$_h,"*) ;; *) _san_want="$_san_want,DNS:$_h";; esac;;
      esac
    done
    IFS="$_old_ifs"
  fi
  _san_have=""
  if [ -f /var/lib/devbox/tls/cert.pem ]; then
    _san_have="$(openssl x509 -in /var/lib/devbox/tls/cert.pem -noout -ext subjectAltName 2>/dev/null \
      | tail -n +2 | tr -d ' \t' | tr ',' '\n' | sed 's/^IPAddress:/IP:/' | grep -v '^$' | sort | tr '\n' '|')"
  fi
  _san_want_norm="$(printf '%s' "$_san_want" | tr ',' '\n' | sort | tr '\n' '|')"
  if [ ! -f /var/lib/devbox/tls/cert.pem ] || [ "$_san_have" != "$_san_want_norm" ]; then
    if [ -f /var/lib/devbox/tls/cert.pem ]; then
      log "SAN 变化（LAN_IP=$_lan_ip），重新签发自签证书"
    fi
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
      -keyout /var/lib/devbox/tls/key.pem -out /var/lib/devbox/tls/cert.pem \
      -subj "/CN=devbox" -addext "subjectAltName=$_san_want" >/dev/null 2>&1
    chmod 600 /var/lib/devbox/tls/key.pem
  fi
  cp "$CADDY_CONF" /run/devbox/Caddyfile.gen   # v21-M3：模板已内置 tls 指令（证书路径固定），无需运行时 sed 注入（bash/sed 转义地狱终止）
  # v21：config hosts 多站点地址行（gw 同款形态；空列表回落 :PORT 通配）
  if [ -n "${CADDY_HOSTS:-}" ]; then
    _site_list=""
    local _h2 _ifs2="$IFS"; IFS=','
    for _h2 in $CADDY_HOSTS; do
      IFS="$_ifs2"
      _h2="$(printf '%s' "$_h2" | sed 's/^ *//;s/ *$//')"
      [ -n "$_h2" ] || continue
      _site_list="${_site_list:+$_site_list, }https://$_h2:$WEB_PORT"
    done
    IFS="$_ifs2"
    if [ -n "$_site_list" ]; then
      WEB_PORT="$WEB_PORT" CADDY_HOSTS="$_site_list" python3 - <<'PYGEN'
import os
p='/run/devbox/Caddyfile.gen'
ls=open(p).read().split('\n')
site=':{$WEB_PORT:'+os.environ['WEB_PORT']+'}'
hosts=[h.strip().replace('https://','').replace('http://','') for h in os.environ['CADDY_HOSTS'].split(',') if h.strip()]
hosts=[h.split(':')[0] if ':' in h and not h.endswith(']') else h for h in hosts]   # v21-M3：裸地址+统一端口（带 scheme/端口的 config 值归一化；Caddy 裸地址+tls 文件指令=无 ACME）
newline=', '.join(('*.ts.net:'+os.environ['WEB_PORT']) if h.startswith('*') else h+':'+os.environ['WEB_PORT'] for h in hosts if h)
out=[]
done=False
for l in ls:
    if not done and l.startswith(site):
        out.append(newline+' {   # v21：config hosts 多站点（gw 同款形态）')
        done=True
    else:
        out.append(l)
open(p,'w').write('\n'.join(out))
PYGEN
printf '%s\n' "${CADDY_HOSTS%%,*}" > /run/devbox/caddy-hosts 2>/dev/null || true   # v21：verify 用 hosts 首地址
      log "Caddy 站点地址（config hosts）：$_site_list"
    fi
  fi
  if grep -q "tls /var/lib" /run/devbox/Caddyfile.gen; then
    CADDY_CONF="/run/devbox/Caddyfile.gen"
    log "Caddy TLS 已启用（自签证书；浏览器访问 https://IP:$WEB_PORT 需手动信任一次；secure context 下 tmux 拖选即复制）"
  else
    log "警告：tls 注入失败，回退 http"
  fi
else
  log "TLS 未启用（ENABLE_TLS=0）：tmux 拖选自动复制需 secure context，建议开启"
fi
log "Caddy 启动（对外 :$WEB_PORT，${SCHEME}，统一会话鉴权；v15 全站 https）"
/usr/local/bin/caddy run --config "$CADDY_CONF" --adapter caddyfile &
CADDY_PID=$!
_wait_i=0
while [ "$_wait_i" -lt 30 ]; do
  if curl -skf -o /dev/null "${SCHEME}://127.0.0.1:$WEB_PORT/" 2>/dev/null; then
    break
  fi
  sleep 1
  _wait_i=$((_wait_i + 1))
done
log "Caddy 就绪（等待 ${_wait_i}s），启动 DSH/Magpie"
}
