#!/usr/bin/env bash
# 30-filebrowser.sh —— filebrowser 数据视图 + 系统只读视图
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

# 5.4b 系统只读视图（方案 C / v8 R2）：容器根目录下的系统配置子集，经独立 filebrowser 只读暴露。
# 实时优先：mount --bind + remount ro（需 CAP_SYS_ADMIN + seccomp/apparmor unconfined）；
# 无权限时自动回落 cp -a 启动快照 + chmod a-w（物理只读）。二者都不允许逃逸到容器真正的 /。
# v8 R2：全程诊断落 /run/devbox/sys-view.log（含能力位、errno、源目录 ls），不再吞掉 mount 错误。
init_sys_view() {
  SYS_VIEW=/export/system
  SYS_LOG="$RUN_DIR/sys-view.log"
  mkdir -p "$RUN_DIR"
  : > "$SYS_LOG"
  _svlog() { printf '[sys-view] %s\n' "$*" >> "$SYS_LOG"; log "$*"; }

  # R2 诊断 1：能力位与 seccomp 状态（确认 CAP_SYS_ADMIN 是否置位）
  _svlog "能力诊断开始 $(date '+%FT%T%:z')"
  if [ -r /proc/self/status ]; then
    grep -E '^(CapEff|CapBnd|Seccomp):' /proc/self/status >> "$SYS_LOG" 2>&1 || true
  fi
  if command -v capsh >/dev/null 2>&1; then
    capsh --print 2>/dev/null | grep -E 'Current:|Bounding set' >> "$SYS_LOG" || true
  fi
  case "$(awk '/^Seccomp:/{print $2}' /proc/self/status 2>/dev/null)" in
    0) _svlog "Seccomp=0（unconfined 生效）" ;;
    2) _svlog "Seccomp=2（filter 模式，mount 可能被拦）" ;;
    *) _svlog "Seccomp 状态未知" ;;
  esac

  # DB 必须落在 dev 可写目录（/var/lib/devbox 属 root，dev 无法初始化；数据视图 DB 也在 ~/.filebrowser）
  SYS_DB="/home/$DEV_USER/.filebrowser/fb-sys.db"
  mkdir -p "$SYS_VIEW" "/home/$DEV_USER/.filebrowser"
  chown "$DEV_USER:$DEV_USER" "/home/$DEV_USER/.filebrowser" 2>/dev/null || true
  local _mode="bind" _srcs="etc opt usr/local/etc var/log var/lib/devbox root"
  # R2 诊断 2：逐个挂载系统目录子集；bind 前断言源存在且非空；失败记录 errno + ls，回落快照。
  for p in $_srcs; do
    if [ ! -e "/$p" ]; then _svlog "源 /$p 不存在，跳过"; continue; fi
    if [ -z "$(ls -A "/$p" 2>/dev/null)" ]; then _svlog "源 /$p 为空目录，跳过（bind 无意义）"; continue; fi
    # v8 R2 关键修复：mount --bind 的目标挂载点必须已存在，否则报 "mount point does not exist"
    # 并回落快照（这正是正式镜像一直走快照的根因）。先建父目录与挂载点本身，再 bind。
    mkdir -p "$SYS_VIEW/$(dirname "$p")" "$SYS_VIEW/$p"
    local _err
    if _err="$(mount --bind "/$p" "$SYS_VIEW/$p" 2>&1)"; then
      # bind 成功；再以只读重挂（第二道保险，即使 filebrowser 权限漏配也写不进去）
      local _rerr
      if _rerr="$(mount -o remount,ro,bind "$SYS_VIEW/$p" 2>&1)"; then
        _svlog "实时 bind+ro 成功: /$p → $SYS_VIEW/$p"
      else
        _mode="degraded"
        _svlog "警告：bind 成功但 remount,ro 失败: /$p → $SYS_VIEW/$p（errno: $_rerr）；以 filebrowser perm 只读兜底"
      fi
    else
      _mode="snapshot"
      _svlog "bind 失败: /$p → $SYS_VIEW/$p（errno: $_err）；源: $(ls -ld "/$p" 2>&1)"
      mkdir -p "$SYS_VIEW/$p"
      cp -a "/$p/." "$SYS_VIEW/$p/" 2>/dev/null || true
    fi
  done
  if [ "$_mode" = "snapshot" ]; then
    chmod -R a-w "$SYS_VIEW" 2>/dev/null || true
    _svlog "系统视图最终模式：启动快照（cp -a + chmod a-w，物理只读、非实时）"
  elif [ "$_mode" = "degraded" ]; then
    chmod -R a-w "$SYS_VIEW" 2>/dev/null || true
    _svlog "系统视图最终模式：bind 部分成功但只读重挂不完整（degraded，物理只读兜底）"
  else
    _svlog "系统视图最终模式：实时只读 bind 模式（mountpoint 应为真，内容为容器实时配置）"
  fi
  # 第二个 filebrowser 实例：独立 DB，用户仅 download 权限（不给 create/modify/delete/rename/admin）
  # I5：系统视图口令独立于数据视图——经凭证库生成+持久化(system-view-password, 600)，重启沿用。
  # ensure_credential 成功值走 stdout 捕获、提示走 stderr；显式 SYSTEM_VIEW_PASSWORD 优先。
  SYS_VIEW_PW="$(ensure_credential 'system-view-password' password "${SYSTEM_VIEW_PASSWORD:-}" '系统视图只读口令')" || SYS_VIEW_PW=""
  [ -z "$SYS_VIEW_PW" ] && SYS_VIEW_PW="$DEV_PASSWORD"   # 极端兜底：凭证库不可用时不阻断启动
  SYS_HASH="$(filebrowser hash "$SYS_VIEW_PW" 2>/dev/null | tail -1)"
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

start_filebrowser() {
# 5.4 filebrowser 文件共享（根目录绑定 devbox 数据目录，PLAN §6.2）
# 注：filebrowser 新版 CLI 拒绝弱密码（"too short"/"too easy"），测试密码 123 无法
# 经 users add 写入；改用 filebrowser hash 生成 bcrypt 哈希后经 users import 注入。
FB_DB_DIR="/home/$DEV_USER/.filebrowser"
FB_DB="$FB_DB_DIR/filebrowser.db"
mkdir -p "$FB_DB_DIR"
chown -R "$DEV_USER:$DEV_USER" "$FB_DB_DIR"
# v9 M2（Q5 拍板）：单实例聚合根——同一浏览视图暴露三类目录：
#   data/（rw）、workspace/（rw，未挂载则不出现）、workbuddy/（宿主浏览目录，ro）。
# FILEBROWSER_ROOT 可配（默认聚合根）。
# 实测（2026-12-06 线上）：filebrowser 对"逃逸根目录的软链"一律 403（安全防护），软链聚合不可用；
# 改为 **bind mount** 进聚合根（需 CAP_SYS_ADMIN，本部署具备；sys-view 同机制已验证），
# 失败时回落软链占位并明确告警（网页不可用，需手动排查）。
# 只读双保险（Q2）：挂载层 :ro（start-devbox.sh / compose）为第一道保险，
# bind 后再 remount ro,bind 为第二道。
FB_ROOT="${FILEBROWSER_ROOT:-/home/$DEV_USER/files}"
mkdir -p "$FB_ROOT"
chown "$DEV_USER:$DEV_USER" "$FB_ROOT" 2>/dev/null || true
if [ -d "/home/$DEV_USER/workbuddy" ] && mount -o remount,ro,bind "/home/$DEV_USER/workbuddy" 2>/dev/null; then
  log "workbuddy 视图已 remount,ro,bind（只读第二道保险）"
fi
FB_HASH="$(filebrowser hash "$DEV_PASSWORD" 2>/dev/null | tail -1)"
FB_USERS_JSON="/tmp/devbox-fb-users.json"
printf '[{"username":"%s","password":"%s","scope":".","perm":{"admin":true,"execute":true,"create":true,"rename":true,"modify":true,"delete":true,"share":true,"download":true}}]\n' \
  "$DEV_USER" "$FB_HASH" > "$FB_USERS_JSON"   # v20-AC：fb v2.32 各 perm 独立位（admin 不再隐含全权）
chown "$DEV_USER:$DEV_USER" "$FB_USERS_JSON"
runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" sh -c "\
  filebrowser -d '$FB_DB' config init >/dev/null 2>&1 || true
  if ! filebrowser -d '$FB_DB' users import '$FB_USERS_JSON' >/dev/null 2>&1; then
    echo '[devbox][ERROR] filebrowser 用户初始化失败，文件共享登录不可用' >&2
  fi
  # v20-AC：fb v2.32 id=1 admin 用户不可删、import 对已存在用户跳过更新 → users update 幂等收敛 perm 位
  filebrowser -d '$FB_DB' users update '$DEV_USER' --perm.admin=true --perm.execute=true --perm.create=true \
    --perm.rename=true --perm.modify=true --perm.delete=true --perm.share=true --perm.download=true >/dev/null 2>&1 || \
    echo '[devbox][WARN] filebrowser users update 失败（沿用既有 perm）' >&2
  exit 0"
rm -f "$FB_USERS_JSON"
FB_AGG=""
_fb_bind() { # $1=聚合名 $2=容器内源 $3=ro(可选)
  [ -d "$2" ] || return 0
  mkdir -p "$FB_ROOT/$1"
  if mount --bind "$2" "$FB_ROOT/$1" 2>/dev/null; then
    if [ "${3:-}" = "ro" ] && ! mount -o remount,ro,bind "$FB_ROOT/$1" 2>/dev/null; then
      log "警告：$1 bind 成功但 remount,ro 失败（由挂载层 :ro 兜底）"
    fi
    FB_AGG="$FB_AGG $1(bind)"
    return 0
  fi
  ln -sfn "$2" "$FB_ROOT/$1"
  FB_AGG="$FB_AGG $1(link;无CAP_SYS_ADMIN，filebrowser 对逃逸软链 403，网页不可用)"
  log "警告：$1 无法 bind（无 CAP_SYS_ADMIN？），已软链占位但网页不可浏览"
}
_fb_bind data "/home/$DEV_USER/data"
_fb_bind workspace /workspace
# DL-009 P1：workbuddy 视图仅在 workbuddy profile 挂载；本地部署（local 等）不显示
# workbuddy 相关入口。若镜像/旧挂载残留了 files/workbuddy，则向 filebrowser 注入
# Disallow 规则隐藏该目录（须在 filebrowser 启动前写入，运行中 DB 有锁）。
if [ "${DEVBOX_PROFILE:-local}" = "workbuddy" ]; then
  _fb_bind workbuddy "/home/$DEV_USER/workbuddy" ro
else
  if [ -d "$FB_ROOT/workbuddy" ] || [ -d "/home/$DEV_USER/files/workbuddy" ]; then
    runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
      filebrowser -d "$FB_DB" rules add /workbuddy >/dev/null 2>&1 || true
    log "DL-009：非 workbuddy profile，workbuddy 视图已隐藏（filebrowser Disallow /workbuddy）"
  fi
fi
runuser -u "$DEV_USER" -- env HOME="/home/$DEV_USER" \
  filebrowser -d "$FB_DB" -a 127.0.0.1 -p 8081 -b /file-share -r "$FB_ROOT" &
log "filebrowser 已启动 (127.0.0.1:8081, /file-share, root=$FB_ROOT, 聚合:$FB_AGG；data/workspace 可写${DEVBOX_PROFILE:+，profile=$DEVBOX_PROFILE})"
init_sys_view
}
