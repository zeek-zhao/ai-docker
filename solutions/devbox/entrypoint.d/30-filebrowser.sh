#!/usr/bin/env bash
# 30-filebrowser.sh —— filebrowser 数据视图 + 系统只读视图
# 由 entrypoint.sh 顺序 source；只定义函数，全局状态由主入口初始化。
# shellcheck source=/dev/null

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

start_filebrowser() {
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
init_sys_view
}
