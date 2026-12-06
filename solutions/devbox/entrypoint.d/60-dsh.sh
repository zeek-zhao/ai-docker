#!/usr/bin/env bash
# 60-dsh.sh —— DSH web 启动封装（含 trusted hosts 收集）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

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
          # v12-4（§3.4）：播种弃用 cp -al 硬链接——硬链接共享 inode，原地写 web 档案会连带
          # 改掉 desktop（追加/原地修改类工具不安全）；改 CoW：--reflink=auto 支持则零成本，
          # 不支持退化 cp -a 全拷贝，两份档案互不影响由结构保证。
          # 属主回收不再依赖"硬链接继承 chown"副作用（守卫 chown 只落 web 本身）。
          cp -a --reflink=auto "/home/$DEV_USER/.dsh/profiles/desktop" "/home/$DEV_USER/.dsh/profiles/web" 2>/dev/null \
            || cp -a "/home/$DEV_USER/.dsh/profiles/desktop" "/home/$DEV_USER/.dsh/profiles/web" \
            && echo "[entrypoint] web 档案已从 desktop 播种（CoW/全拷贝，与 desktop 互不影响）" \
            || echo "[warn] web 档案播种失败，dsh 将使用默认空档案"
        else
          echo "[warn] 无 desktop 档案可播种，dsh 将使用默认空档案"
        fi
      fi
      # v11 B2/B3：启动守卫——① web 档案属主回收（v11 时 cp -al 硬链接播种曾保留 root 属主；
      #   v12-4 播种已改 CoW/全拷贝，root 遗留仅可能来自旧版本升级场景，守卫继续兜底）；
      #   ② 安装中断残留清理（仅 .tmp*/.staging 且超 1h，防误删活跃安装；锁文件只诊断不删）
      _wp="/home/$DEV_USER/.dsh/profiles/web"
      if [ -d "$_wp" ]; then
        _bad="$(find "$_wp" ! -user "$DEV_USER" 2>/dev/null | wc -l || echo 0)"
        if [ "${_bad:-0}" -gt 0 ]; then
          chown -R "$DEV_USER:$DEV_USER" "$_wp" 2>/dev/null || true
          log "v11 启动守卫：web 档案属主回收（${_bad} 条非 dev 条目，root 遗留回收）"
        fi
        find "$_wp/node_modules" -maxdepth 2 \( -name '.tmp*' -o -name '*.staging' \) -mmin +60 -exec rm -rf {} + 2>/dev/null || true
      fi
      # v11-CI：源策略统一——DSH 档案 npmrc registry 同步为运行期源策略决策。
      # desktop/.npmrc 为构建期镜像源写死，web 由桌面档案播种且 dsh 不消费注入的
      # NPM_REGISTRY → official/manual-env 模式下面板装插件会偏离策略源，此处统一改写
      if [ -n "${SOURCE_NPM_REGISTRY:-}" ] && [ -d "$_wp" ]; then
        _npm_changed=0
        for _nf in "$_wp/.npmrc" "/home/$DEV_USER/.dsh/profiles/desktop/.npmrc"; do
          if [ -f "$_nf" ] && ! grep -qs "^registry=${SOURCE_NPM_REGISTRY}\$" "$_nf"; then
            sed -i "s|^registry=.*|registry=${SOURCE_NPM_REGISTRY}|" "$_nf"
            _npm_changed=1
          fi
        done
        find "/home/$DEV_USER/.dsh/profiles" -name .npmrc -exec chown "$DEV_USER:$DEV_USER" {} + 2>/dev/null || true
        [ "$_npm_changed" = "1" ] && log "v11 启动守卫：DSH 档案 npmrc registry 已同步为源策略 ${SOURCE_NPM_REGISTRY}"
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
      # v8 R5：五类默认信任来源——逐个列举（禁通配符/0.0.0.0/0）：
      #   ① 分享域名（PUBLIC_HOST / PUBLIC_URL / DSH_PUBLIC_URL）
      #   ② Tailscale IPv4（ts-hosts 内 100.x，与容器 IP 分开统计）
      #   ③ 容器全部网卡 IPv4（hostname -I）④ 本机 LAN IPv4（与 R4 C 类同源，hostname -I 首个）
      #   ⑤ DEVBOX_EXTRA_TRUSTED_HOSTS（额外域名/公网 IP）
      #   代理环境（HTTP(S)_PROXY）仅记录提示，不做信任来源（代理地址非浏览器 Host）。
      _ths=""
      _th_n_share=0; _th_n_ts=0; _th_n_lan=0; _th_n_extra=0
      _th_add() { # $1=host $2=类别(share/ts/lan/extra)
        local h="$1" cat2="${2:-extra}"
        [ -n "$h" ] || return 0
        # 边界：拒绝通配符与 0.0.0.0(/0)、以及 URL 残留 scheme/path/query
        case "$h" in
          \*|'*.*'|'0.0.0.0'|'0.0.0.0/0'|*/*|*\?*|*:*) return 0 ;;
        esac
        case " $_ths " in *" $h "*) return 0 ;; esac   # 去重
        _ths="$_ths $h"
        case "$cat2" in
          share) _th_n_share=$((_th_n_share+1)) ;;
          ts)    _th_n_ts=$((_th_n_ts+1)) ;;
          lan)   _th_n_lan=$((_th_n_lan+1)) ;;
          *)     _th_n_extra=$((_th_n_extra+1)) ;;
        esac
      }
      _th_host() { printf '%s' "$1" | sed -E 's|^https?://([^/:]+).*|\1|'; }
      # ① 分享域名：DSH_PUBLIC_URL / PUBLIC_URL / PUBLIC_HOST 三个都纳入（空值自然跳过）
      _th_add "$(_th_host "$DSH_PUBLIC_URL")" share
      _th_add "$(_th_host "${PUBLIC_URL:-}")" share
      _th_add "${PUBLIC_HOST:-}" share
      # ③④ 容器全部网卡 IPv4（hostname -I 已含容器 IP 与可见 LAN IP）；首个按 R4 C 类记 lan
      _first_lan=1
      for _ip in $(hostname -I 2>/dev/null); do
        _th_add "$_ip" "$([ "$_first_lan" = "1" ] && echo lan || echo extra)"
        _first_lan=0
      done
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
      # ② Tailscale：100.x 归 ts 类（与容器 IP 分开统计）；MagicDNS 域名归 extra 类（仍信任，但非 100.x）
      _th_from_ts_file() {
        local fp="$1" th
        for th in $(cat "$fp" 2>/dev/null); do
          case "$th" in 100.*) _th_add "$th" ts ;; *) _th_add "$th" extra ;; esac
        done
      }
      if [ -s "$RUN_DIR/dsh/ts-hosts" ]; then
        _th_from_ts_file "$RUN_DIR/dsh/ts-hosts"
      elif [ -s /var/lib/devbox/ts-hosts.cache ]; then
        log "ts-hosts 为空，使用持久化缓存"
        _th_from_ts_file /var/lib/devbox/ts-hosts.cache
      else
        _tsip="$(ip -4 addr show tailscale0 2>/dev/null | grep -oE '100\.[0-9]+\.[0-9]+\.[0-9]+' | head -1)" || _tsip=""
        _th_add "$_tsip" ts
      fi
      # ⑤ 额外来源（DNS 名/固定公网 IP）
      for _x in ${DEVBOX_EXTRA_TRUSTED_HOSTS:-}; do _th_add "$_x" extra; done
      _ths="$(printf '%s\n' $_ths | tr ' ' '\n' | sed '/^$/d')"
      printf '%s\n' $_ths > "$RUN_DIR/dsh/trusted-hosts.txt" 2>/dev/null || true
      _th_n="$(printf '%s\n' $_ths | grep -c . || true)"
      log "DSH 信任来源 ${_th_n} 个（分享 ${_th_n_share} / TS100.x ${_th_n_ts} / LAN ${_th_n_lan} / 额外 ${_th_n_extra}）：$(echo $_ths | tr '\n' ' ')"
      if [ -n "${HTTPS_PROXY:-}${https_proxy:-}${HTTP_PROXY:-}${http_proxy:-}" ]; then log "提示：检测到代理环境变量，浏览器经代理访问时 Host 为代理后地址，请将其加入 DEVBOX_EXTRA_TRUSTED_HOSTS"; fi
      set -- dsh web --host 127.0.0.1 --port 3081 --no-open --public-url "$DSH_PUBLIC_URL"
      for _h in $_ths; do set -- "$@" --trusted-host "$_h"; done
      # FIX(token-sync)：/tmp/dsh-web.log 以 >> 追加，容器 stop/start 后跨次累积。
      # 若直接对全日志 grep|tail -1，会在本次 token 输出前抓到上次遗留的旧 token，
      # 导致 url.txt/SERVICES.md 记录失效链接（浏览器实测旧 token 401、新 token 303）。
      # 记录启动前行数，之后只在新追加的日志区间内抓取本次 token。
      : >> /tmp/dsh-web.log 2>/dev/null || true
      # FIX(dsh-log-perm)：dsh web 由 dev 用户启动并以 >> 追加本日志；若首次由 entrypoint(root)
      # 以 ": >>" 创建，文件属主为 root:root 644，runuser -u dev 追加时 Permission denied，
      # 导致 dsh web 启动即失败、无 token 输出、url.txt 缺失（CI smoke B4.2/B4.2c/B9.2 红灯）。
      # 触碰后交还属主给 dev，root 后续仍可无条件写入，不影响 token-sync 的跨次累积抓取。
      chown "$DEV_USER:$DEV_USER" /tmp/dsh-web.log 2>/dev/null || true
      DSH_LOG_LINES_BEFORE="$(wc -l < /tmp/dsh-web.log 2>/dev/null || echo 0)"
      (
        # v11 A3/B3：源策略注入（registry/代理/NO_PROXY）——DSH 面板安装插件继承同一策略
        runuser -u "$DEV_USER" -- env \
          HOME="/home/$DEV_USER" PATH="${NODE_BIN_DIR}:/usr/local/bin:/usr/bin:/bin" DSH_PUBLIC_URL="$DSH_PUBLIC_URL" DEVBOX_EXTRA_TRUSTED_HOSTS="${DEVBOX_EXTRA_TRUSTED_HOSTS:-}" PUBLIC_URL="${PUBLIC_URL:-}" \
          MAGPIE_GATEWAY_KEY="${MAGPIE_GATEWAY_KEY:-}" \
          ${SOURCE_NPM_REGISTRY:+NPM_REGISTRY="$SOURCE_NPM_REGISTRY"} \
          ${SOURCE_HTTP_PROXY:+HTTP_PROXY="$SOURCE_HTTP_PROXY" http_proxy="$SOURCE_HTTP_PROXY"} \
          ${SOURCE_HTTPS_PROXY:+HTTPS_PROXY="$SOURCE_HTTPS_PROXY" https_proxy="$SOURCE_HTTPS_PROXY"} \
          NO_PROXY="${SOURCE_NO_PROXY:-127.0.0.1,localhost,.local,100.64.0.0/10}" no_proxy="${SOURCE_NO_PROXY:-127.0.0.1,localhost,.local,100.64.0.0/10}" \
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
