#!/usr/bin/env bash
# 60-dsh.sh —— DSH web 启动封装（含 trusted hosts 收集）
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

# ---------- v13-1：web 档案播种辅助（抽出便于 bats 注入测试）----------
# 测试可覆盖 _v13_avail_kb/_v13_dir_kb 伪造磁盘水位与档案体积，验证回落分支。
_v13_avail_kb() { df -Pk "$1" 2>/dev/null | awk 'NR==2{print $4+0}'; }
_v13_dir_kb()   { du -sk "$1" 2>/dev/null | awk '{print $1+0}'; }

# 从 desktop 播种 web 档案；返回 0 成功 / 1 失败（失败写 seed-failed 标记 + ERROR 日志）
_seed_web_profile() {
  # 路径可注入（测试覆盖）：生产默认 /home/<dev>/.dsh/profiles
  local _base="${V13_PROFILES_BASE:-/home/${DEV_USER:-dev}/.dsh/profiles}"
  local _src="$_base/desktop" _dst="$_base/web"
  local _marker="${V13_SEED_MARKER:-${RUN_DIR:-/run/devbox}/dsh/seed-failed}"
  [ -d "$_src" ] || { log "警告：无 desktop 档案可播种，dsh 将使用默认空档案"; return 1; }
  # §5.1.4：残留目录（无 package.json）或 web/desktop 嵌套坏档案 → 先清再播
  if [ -e "$_dst" ] && { [ ! -f "$_dst/package.json" ] || [ -d "$_dst/desktop" ]; }; then
    log "v13 播种：检测到残留/嵌套坏档案（web/desktop），删除重建"
    rm -rf "$_dst"
  fi
  local _t0 _t1 _elapsed _mode _src_kb _avail_kb _need_kb
  _t0="$(date +%s)"
  _src_kb="$(_v13_dir_kb "$_src")"
  _avail_kb="$(_v13_avail_kb "$_base")"
  _need_kb=$((_src_kb * 12 / 10))   # 预留 1.2 倍（v13 §5.1.2）
  # v13 §5.4.2：水位 critical（<512MB）时强制硬链接，跳过任何拷贝
  [ "${DEVBOX_LOW_DISK:-ok}" = "critical" ] && _avail_kb=0
  if [ "$_avail_kb" -lt "$_need_kb" ]; then
    _mode="hardlink"
    log "v13 播种：可用 ${_avail_kb}KB < 需求 ${_need_kb}KB，回落硬链接（零空间，v13 §5.1.2）"
    cp -al "$_src" "$_dst" 2>/dev/null || cp -al "$_src" "$_dst"
  else
    _mode="cow"
    # --reflink=auto 在不支持的 fs 上静默退化为全拷贝；空间已预检充足，退化无害
    cp -a --reflink=auto "$_src" "$_dst" 2>/dev/null || cp -a "$_src" "$_dst" 2>/dev/null
  fi
  # §5.1.3/1.4：失败显式化——断言 package.json，缺则 rm -rf 重试一次硬链接兜底
  if [ ! -f "$_dst/package.json" ]; then
    log "ERROR v13 播种：$_mode 后 package.json 缺失，rm -rf 重试一次（硬链接兜底）"
    rm -rf "$_dst"
    cp -al "$_src" "$_dst" 2>/dev/null || true
  fi
  if [ ! -f "$_dst/package.json" ]; then
    printf 'seed failed at %s\n' "$(date -u +%FT%TZ)" > "$_marker" 2>/dev/null || true
    log "ERROR v13 播种失败：web/package.json 仍缺失，dsh 使用空档案（标记 $_marker）"
    return 1
  fi
  rm -f "$_marker" 2>/dev/null || true
  _t1="$(date +%s)"; _elapsed=$((_t1 - _t0))
  log "v13 播种完成：mode=$_mode 耗时=${_elapsed}s web 档案就绪（v13 §5.1.5）"
  return 0
}

# 5.7/5.8 DSH Web + Magpie 的启动封装为函数，延迟到 Caddy 监听之后执行（见文末）。
# 依据（D12/D13 排障实证）：dsh fence 在 entrypoint 早期（反代未就绪时）启动会出现代理信任链异常
# （同参数同 env 的实例在 Caddy 就绪后启动则完全正常，复刻实验 3083=200 / entrypoint 3081=401）。
# desktop 档案为 Electron 应用专属（dsh CLI 报 "profile desktop is managed exclusively by the
# Electron application"），CLI 侧一律使用默认 web profile；desktop 档案保留在镜像内供云端导入参考。
start_dsh() {
  if [ "$ENABLE_DSH" = "1" ]; then
    # v17 P0：DSH home 迁移到宿主 bind（./data/.dsh）并留符号链接——magpie 容器经同一
    # bind 挂载（/data/.dsh）才能扫描到 ~/.dsh/profiles/*/cordis.patch.yml，Agents 页
    # 才默认显示 DeepSeek Harness（magpie 仅扫自己 HOME；跨容器文件系统不可见）。
    _dsh_real="/home/$DEV_USER/.dsh"
    _dsh_shared="/home/$DEV_USER/data/.dsh"
    if [ ! -L "$_dsh_real" ]; then
      mkdir -p "/home/$DEV_USER/data"
      if [ -d "$_dsh_real" ]; then
        cp -a "$_dsh_real/." "$_dsh_shared/" 2>/dev/null && rm -rf "$_dsh_real" \
          || log "警告：DSH home 迁移失败，magpie 侧 Agents 页将看不到 DeepSeek Harness"
      fi
      mkdir -p "$_dsh_shared"
      ln -sfn "$_dsh_shared" "$_dsh_real"
      chown -h "$DEV_USER:$DEV_USER" "$_dsh_real" 2>/dev/null || true
      log "v17 DSH home 已共享至宿主 data/.dsh（magpie Agents 页可见）"
    fi
    # v19 R38：skel 种子补种（幂等 no-clobber）——10-base 时 ~/.dsh 尚未就位（迁移前
    #   为普通目录/不存在），整目录 cp -an 在容器重建场景下实测多次漏 settings.yaml；
    #   迁移落定后对共享 home 显式补种。settings.yaml 属密钥基准 600。
    #   （R38C：显式逐文件写法——通配循环在 boot 实测未命中，不再依赖 glob）
    # v20 D2（E4）：skel 种子的网关地址渲染——{{MAGPIE_GW_URL}} 占位符按启动 env 落值
    #   （远端 magpie-gw 栈时由 kit values 注入；默认回环 = 兼容模式）。容器层文件幂等可重写。
    _gw_tpl="/etc/skel/.dsh/settings.yaml"
    if [ -f "$_gw_tpl" ] && grep -q "{{MAGPIE_GW_URL}}" "$_gw_tpl" 2>/dev/null; then
      sed -i "s|{{MAGPIE_GW_URL}}|${MAGPIE_GW_URL:-http://127.0.0.1:3425}|g" "$_gw_tpl"
      log "v20 网关渲染：settings.yaml baseURL → ${MAGPIE_GW_URL:-http://127.0.0.1:3425}/v1"
    fi
    # 存量 home 一次性迁移：字面回环地址 → 当前网关地址（仅远端模式且值不同时改写）
    if _is_gw_mode 2>/dev/null && [ -f "$_dsh_shared/settings.yaml" ] \
        && grep -q "http://127.0.0.1:3425/v1" "$_dsh_shared/settings.yaml" 2>/dev/null; then
      sed -i "s|http://127.0.0.1:3425/v1|${MAGPIE_GW_URL%/}/v1|g" "$_dsh_shared/settings.yaml"
      chown "$DEV_USER:$DEV_USER" "$_dsh_shared/settings.yaml" 2>/dev/null || true
      log "v20 网关迁移：存量 settings.yaml baseURL → ${MAGPIE_GW_URL}/v1"
    fi
    # v20 E4 D4：provider baseURL 存量迁移（cordis.patch.yml；settings.yaml 已被
    #   dsh 0.2.2 改名 .imported，provider 实际注册在 patch 层——回环字面量 → gw）
    if _is_gw_mode 2>/dev/null; then
      for _pf in /home/dev/.dsh/profiles/*/cordis.patch.yml /etc/skel/.dsh/profiles/*/cordis.patch.yml; do
        [ -f "$_pf" ] || continue
        grep -q "http://127.0.0.1:3425/v1" "$_pf" 2>/dev/null || continue
        sed -i "s|http://127.0.0.1:3425/v1|${MAGPIE_GW_URL%/}/v1|g" "$_pf"
        chown "$DEV_USER:$DEV_USER" "$_pf" 2>/dev/null || true
        log "v20 网关迁移：provider baseURL → ${MAGPIE_GW_URL}/v1 ($_pf)"
      done
    fi
    for _name in settings.yaml; do
      _sf="/etc/skel/.dsh/$_name"
      _dst="$_dsh_shared/$_name"
      if [ -f "$_sf" ] && [ ! -e "$_dst" ]; then
        cp -a "$_sf" "$_dst"
        chown "$DEV_USER:$DEV_USER" "$_dst" 2>/dev/null || true
        chmod 600 "$_dst" 2>/dev/null || true
        log "R38 skel 补种：$_dst"
      elif [ ! -f "$_sf" ] && [ ! -e "$_dst" ] && [ -f "$_dst.imported" ]; then
        # v6.5 兜底：镜像无 skel 种子时从 web 导入副本还原（no-clobber，不动 .imported）
        cp -a "$_dst.imported" "$_dst"
        chown "$DEV_USER:$DEV_USER" "$_dst" 2>/dev/null || true
        chmod 600 "$_dst" 2>/dev/null || true
        log "R38 兜底补种（imported→yaml）：$_dst"
      fi
    done
    # v13 §5.3：精确定位——用 nvm which node 推导同版本 bin 目录，避免 ls|head -1 选中无 dsh 的版本
    NODE_BIN_DIR="$(bash -c '. /opt/nvm/nvm.sh >/dev/null 2>&1; dirname "$(nvm which node 2>/dev/null)"' 2>/dev/null || true)"
    if [ -z "$NODE_BIN_DIR" ] || [ ! -x "${NODE_BIN_DIR}/dsh" ]; then
      # 兜底：遍历全部 node 版本找含 dsh 的目录，并把候选列表全部打进日志（不再静默选第一个）
      _dsh_cands="$(ls -d /opt/nvm/versions/node/*/bin/dsh 2>/dev/null || true)"
      log "v13 DSH 定位：nvm 路径 ${NODE_BIN_DIR:-<空>} 无 dsh，遍历候选：${_dsh_cands:-<无>}"
      for _c in $_dsh_cands; do
        [ -x "$_c" ] && { NODE_BIN_DIR="$(dirname "$_c")"; break; }
      done
    fi
    if [ -n "$NODE_BIN_DIR" ] && [ -x "${NODE_BIN_DIR}/dsh" ]; then
      mkdir -p "$RUN_DIR/dsh"
      # M10/D26：web 档案插件播种——dsh web 运行于 ~/.dsh/profiles/web（desktop 是 Electron 专属）。
      # v13-1：播种策略见 _seed_web_profile（空间预检 + CoW/硬链接回落 + 失败显式化 + 坏档案重建）。
      if [ ! -f "/home/$DEV_USER/.dsh/profiles/web/package.json" ]; then
        mkdir -p "/home/$DEV_USER/.dsh/profiles"
        _seed_web_profile || true   # 失败已写 seed-failed 标记 + ERROR 日志，不静默继续但不阻断启动
      fi
      # DL-009 P0：store 固化守卫——历史上容器曾以 root 首跑 dsh，pnpm 把 store 记录到
      #   /root/.local/share/pnpm/store/v11（内容已随镜像层丢失），dev 用户跑 pnpm 时解析出
      #   另一个 store → pnpm 拒绝一切 install/update（面板"升级"按钮全部失败）。
      #   此处在每次启动前幂等地把两个档案的 pnpm-workspace.yaml 顶层写入 storeDir（单引号，
      #   Windows 路径才需注意转义，此处为容器内 Linux 路径），使 store 与调用用户无关、
      #   升级永远命中 /home/<dev>/.local/share/pnpm/store/v11。
      for _prof in web desktop; do
        _pf="/home/$DEV_USER/.dsh/profiles/$_prof/pnpm-workspace.yaml"
        [ -f "$_pf" ] || continue
        if ! grep -q "^storeDir:" "$_pf"; then
          printf "\n# DL-009 P0: 固定 pnpm store 到 dev 可写位置（防 root 首跑记录 /root store）\nstoreDir: '/home/dev/.pnpm-store'\n" >> "$_pf"
          log "DL-009 store 守卫：$_prof 档案写入 storeDir=/home/dev/.pnpm-store"
        fi
      done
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
      # v17：DSH home 全局属主回收——.dsh 已迁宿主 bind（v17 P0），启动期 root 写入
      #   （settings.yaml、两档案 cordis.patch.yml、npmrc）必须回收为 dev，否则 dev 侧
      #   dsh web 读不到 0600 root 文件（DS2 用例断言）。
      chown -R "$DEV_USER:$DEV_USER" "/home/$DEV_USER/.dsh/" 2>/dev/null || true
      # RF-007 P0-2：cordis.patch.yml 改为「缺失才播种」——magpie Agents UI 是 patch 的
      #   唯一运行期写入方（wired 后经 /data/.dsh 共享 bind 直写本文件）；启动强制同步会
      #   把 UI 下发的模型/设置打回仓库旧值（2026-12-08 实证）。仓库版只作首次种子，
      #   结构性变更（MCP insert/插件开关）需要强推时删除档案内 patch 重启即可。
      # v6.5 修复（set -e 陷阱）：原写法为行首 && 条件链，档案 patch 已存在时整链返回
      #   非零，在 `set -euo pipefail` 下直接杀死启动（2026-12-09 19:4x crash-loop 实证）。
      #   改为显式 if，不再让“条件不成立”变成致命错误。
      if [ -d "$_wp" ]; then
        if [ -f "${WB_CONFIG_DIR:-/run/wb-config}/dsh/cordis.patch.yml" ] && [ ! -f "$_wp/cordis.patch.yml" ]; then
          _patch_src="${WB_CONFIG_DIR:-/run/wb-config}/dsh/cordis.patch.yml"
          cp "$_patch_src" "$_wp/cordis.patch.yml" 2>/dev/null || true
          chown "$DEV_USER:$DEV_USER" "$_wp/cordis.patch.yml" 2>/dev/null || true
          chmod 664 "$_wp/cordis.patch.yml" 2>/dev/null || true
          log "RF-007 播种：cordis.patch.yml 缺失，已从仓库种子初始化（此后归 magpie UI 管理或手动删除重建）"
        fi
      fi
      # M15：对外地址解析链（用户报告 url.txt 落 127.0.0.1）——
      # DSH_PUBLIC_URL 显式 > PUBLIC_URL（.env 集中配置，含宿主地址）> 容器 IP 探测 > 127.0.0.1 兜底；
      # 容器无法感知宿主端口映射，精确对外地址请用 PUBLIC_URL 配置
      if [ -z "${DSH_PUBLIC_URL:-}" ] && [ -n "${PUBLIC_URL:-}" ]; then
        DSH_PUBLIC_URL="${PUBLIC_URL%/}/dsh/"
      fi
      if [ -z "${DSH_PUBLIC_URL:-}" ] && [ "$ENABLE_TAILSCALE" = "1" ] && [ -s "$RUN_DIR/dsh/ts-hosts" ]; then
        # v6.5 修复（pipefail 陷阱）：ts-hosts 全为 100. 行时 grep -v 无输出退出码 1，
        #   pipefail 使整管道返回 1，赋值语句非零 → set -e 杀死启动（xtrace 实证）。加 || true 兜底。
        _dhost="$(grep -v '^100\.' "$RUN_DIR/dsh/ts-hosts" 2>/dev/null | head -1 || true)"
        # v6.5 修复（set -e 陷阱）：原 `[ -z "$_dhost" ] && _dhost=...` 行首短路链在
        #   _dhost 非空（ts-hosts 含非 100. 的 MagicDNS FQDN）时返回 1，set -e 直接退出
        #   （2026-12-09 20:1x crash-loop xtrace 实证）。改显式 if。
        if [ -z "$_dhost" ]; then _dhost="$(head -1 "$RUN_DIR/dsh/ts-hosts")"; fi
        DSH_PUBLIC_URL="${SCHEME}://${_dhost}:${WEB_PORT:-8000}/dsh/"
        log "DSH_PUBLIC_URL 采用 Tailscale 探测地址：$DSH_PUBLIC_URL"
      fi
      if [ -z "${DSH_PUBLIC_URL:-}" ]; then
        _CIP="$(hostname -I 2>/dev/null | awk '{print $1}')"
        [ -n "$_CIP" ] && DSH_PUBLIC_URL="${SCHEME}://${_CIP}:${WEB_PORT:-8000}/dsh/"
      fi
      DSH_PUBLIC_URL="${DSH_PUBLIC_URL:-${SCHEME}://127.0.0.1:${WEB_PORT:-8000}/dsh/}"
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
      # v16（RF-005 M3）：物理机 LAN IP（共享 netns 下 hostname -I 只见容器网段，需显式纳入；
      # 同时供 auth-gate /sso-sync 会话同步页与 DSH --trusted-host）
      _th_add "${LAN_IP:-}" extra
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
      # v13 §5.3.3：enabled 标记只在确认 3081 可连后写（重试 3 次），避免标记与真实状态不一致导致 502。
      # 注意：dsh web 未带 token 时返回 401（证明在监听且正常），curl -f 会把 401 误判为失败——
      # 故用 HTTP 响应码非 000 判定"端口可连"，而非要求 2xx。
      # RF-007 P0-1′：权限守卫循环（15s）——取代 v17 P4 一次性延迟 90s 回收。
      #   写入方责任划分：dsh web 以 dev 运行（runuser）天然 dev:dev；我方 root 脚本写入点
      #   均已"写完即 chown+chmod"；唯一无法在写入点修复的是 magpie UI（root，三方二进制）
      #   保存 patch 落 root 600 → 守卫 ≤15s 收敛为基准矩阵，不动内容、无错零开销。
      #   基准矩阵：.dsh 树 dev:dev；patch=664；settings.yaml/.credentials.yaml=600（密钥）；目录=755。
      _perm_repair() {  # $1=path $2=owner $3=mode  —— 写入点自修复 + 守卫共用
        chown "$2" "$1" 2>/dev/null; chmod "$3" "$1" 2>/dev/null || true
      }
      (
        while :; do
          sleep 15
          _fix=0
          # 目录树属主（仅错位条目，避免整树 chown 抖动 mtime）
          _bad="$(find "/home/$DEV_USER/.dsh" ! -user "$DEV_USER" 2>/dev/null | head -200)"
          if [ -n "$_bad" ]; then
            printf '%s\n' "$_bad" | while IFS= read -r _p; do chown "$DEV_USER:$DEV_USER" "$_p" 2>/dev/null; done
            _fix=1
          fi
          for _prof in web desktop headless; do
            _pp="/home/$DEV_USER/.dsh/profiles/$_prof/cordis.patch.yml"
            [ -f "$_pp" ] || continue
            _cur="$(stat -c '%U:%a' "$_pp" 2>/dev/null || true)"
            if [ "$_cur" != "$DEV_USER:664" ]; then _perm_repair "$_pp" "$DEV_USER:$DEV_USER" 664; _fix=1; fi
          done
          for _sf in settings.yaml .credentials.yaml settings.yaml.imported; do
            _sp="/home/$DEV_USER/.dsh/$_sf"
            [ -f "$_sp" ] || continue
            _cur="$(stat -c '%U:%a' "$_sp" 2>/dev/null || true)"
            if [ "$_cur" != "$DEV_USER:600" ]; then _perm_repair "$_sp" "$DEV_USER:$DEV_USER" 600; _fix=1; fi
          done
          [ "$_fix" = "1" ] && log "RF-007 权限守卫：属主/权限错位已收敛（15s 周期）"
        done
      ) &
      # 守卫进程随容器退出（entrypoint 是 PID1 树成员），无需显式清理
      _dsh_up=0
      for _try in 1 2 3; do
        _dsh_code="$(curl -s -o /dev/null -w '%{http_code}' -m 2 "http://127.0.0.1:3081/" 2>/dev/null || true)"
        if [ -n "$_dsh_code" ] && [ "$_dsh_code" != "000" ]; then _dsh_up=1; break; fi
        sleep 1
      done
      if [ "$_dsh_up" = "1" ]; then
        touch "$RUN_DIR/dsh/enabled"
        log "DSH 已启动且 3081 可连（enabled 已写；日志 /tmp/dsh-web.log）"
      else
        rm -f "$RUN_DIR/dsh/enabled" 2>/dev/null || true
        log "ERROR DSH 进程已起但 3081 连不通（enabled 未写，/dsh 将返回 503；见日志 /tmp/dsh-web.log）"
      fi
    else
      log "警告：ENABLE_DSH=1 但镜像内未找到 dsh 可执行，/dsh 将返回 503"
    fi
  else
    log "DSH 未启用（ENABLE_DSH=0）"
  fi
}
