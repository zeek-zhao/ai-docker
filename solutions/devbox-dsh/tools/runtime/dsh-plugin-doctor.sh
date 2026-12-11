#!/usr/bin/env bash
# dsh-plugin-doctor.sh —— v11 B1：DSH 面板安装插件失败诊断（root 或 sudo 运行）
# 输出：HOME/npm prefix/全局 node_modules 属主/profile 目录属主与残留锁/registry 连通性/
#       dsh-web.log 近期权限与网络错误目标路径。只读诊断，不改任何状态。
# 用法：docker exec <实例> dsh-plugin-doctor.sh          （或容器内 sudo dsh-plugin-doctor.sh）
# 文档编号：RT-00x（v11 B1）· 对应 docs/guides/troubleshooting.md《面板更新插件》四步排查
set -u
DEV_USER="${DEV_USER:-dev}"
HOME_DEV="/home/$DEV_USER"
PROFILE="$HOME_DEV/.dsh/profiles/web"
LOG="/tmp/dsh-web.log"

say() { printf '%s\n' "$*"; }
hdr() { say ""; say "── $* ──"; }

hdr "1) 进程与家目录"
say "当前用户: $(id -un 2>/dev/null)（诊断需含 root 视角）"
say "dev 用户: $(id "$DEV_USER" 2>/dev/null || echo '未找到')"
DPID="$(pgrep -u "$DEV_USER" -f 'dsh web' 2>/dev/null | head -1 || true)"
if [ -n "$DPID" ]; then
  say "dsh web 进程: pid=$DPID  cwd=$(readlink "/proc/$DPID/cwd" 2>/dev/null || echo '?')"
  say "  进程环境: $(tr '\0' '\n' < "/proc/$DPID/environ" 2>/dev/null | grep -E '^(HOME|PATH|NPM_REGISTRY|HTTPS?_PROXY|NO_PROXY)=' | tr '\n' ' ')"
else
  say "dsh web 进程: 未运行（ENABLE_DSH=0 或已退出）"
fi

hdr "2) npm/pnpm prefix 与全局 node_modules 属主（根因①：写 root 前缀 → EACCES）"
NODE_BIN="$(ls /opt/nvm/versions/node/*/bin/node 2>/dev/null | head -1 || true)"
if [ -n "$NODE_BIN" ]; then
  PREFIX="$("$NODE_BIN" npm config get prefix 2>/dev/null || echo '?')"
  say "npm prefix: $PREFIX"
  say "  属主: $(stat -c '%U:%G %a' "$PREFIX" 2>/dev/null || echo '?')"
  NM="$PREFIX/lib/node_modules"
  say "全局 node_modules 属主: $(stat -c '%U:%G %a' "$NM" 2>/dev/null || echo '?')"
  say "  dev 可写: $([ -w "$NM" ] && echo 是 || echo 否)（以当前诊断用户视角，dev 视角见属主）"
  # dev 视角可写性（v12 §7：无 sudo/runuser 时降级为属主推断，不静默误报）
  if _as_dev() { if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then sudo -u "$DEV_USER" "$@"; elif [ "$(id -u)" = "0" ] && command -v runuser >/dev/null 2>&1; then runuser -u "$DEV_USER" -- "$@"; else return 127; fi; }; _as_dev test -w "$NM" 2>/dev/null; then
    say "  dev 用户视角可写: 是"
  elif [ "$?" = "127" ]; then
    _owner="$(stat -c '%U' "$NM" 2>/dev/null || echo '?')"
    if [ "$_owner" = "$DEV_USER" ]; then
      say "  dev 用户视角可写: 推断是（属主=$DEV_USER；无 sudo/runuser 未以 dev 视角验证）"
    else
      say "  dev 用户视角可写: 推断否（属主=$_owner≠$DEV_USER；无 sudo/runuser 未以 dev 视角验证）← 若面板安装写这里将报无权限（根因①疑似命中）"
    fi
  else
    say "  dev 用户视角可写: 否 ← 若面板安装写这里将报无权限（根因①命中）"
  fi
else
  say "未找到 nvm node（DSH 未随镜像安装？）"
fi

hdr "3) profile 目录属主与残留（根因③：半成品/锁文件）"
if [ -d "$PROFILE" ]; then
  say "profile: $PROFILE（$(stat -c '%U:%G' "$PROFILE" 2>/dev/null)）"
  NOTDEV="$(find "$PROFILE" ! -user "$DEV_USER" 2>/dev/null | head -20 | wc -l)"
  say "属主非 dev 的条目（前 20 计数）: $NOTDEV"
  [ "$NOTDEV" -gt 0 ] && find "$PROFILE" ! -user "$DEV_USER" 2>/dev/null | head -10 | sed 's/^/  例如: /'
  # 残留锁/临时目录（pnpm 安装中断痕迹）
  find "$PROFILE/node_modules" -maxdepth 2 \( -name '*.lock' -o -name '.tmp*' -o -name '*.staging' \) 2>/dev/null | head -5 | sed 's/^/  残留: /' || true
  [ -d "$PROFILE/node_modules/.pnpm" ] && say "node_modules/.pnpm 存在（$(find "$PROFILE/node_modules/.pnpm" -maxdepth 1 ! -user "$DEV_USER" 2>/dev/null | wc -l) 条属主异常）"
else
  say "profile 目录不存在（首启未播种？）"
fi

hdr "4) registry 连通性（根因②：下载阶段失败被报成安装失败）"
for _rcfile in "$HOME_DEV/.npmrc" "$PROFILE/.npmrc"; do
  [ -s "$_rcfile" ] && say "$_rcfile: $(grep -E '^registry=' "$_rcfile" | head -1)"
done 2>/dev/null
REG="$(grep -E '^registry=' "$HOME_DEV/.npmrc" 2>/dev/null | cut -d= -f2 | head -1)"
REG="${REG:-https://registry.npmmirror.com}"
for _r in "https://registry.npmmirror.com" "https://registry.npmjs.org"; do
  curl -fsS -m 4 -o /dev/null "$_r" 2>/dev/null && say "  $_r 可达" || say "  $_r 不可达"
done
if _as_dev env HOME="$HOME_DEV" curl -fsS -m 4 -o /dev/null "$REG" 2>/dev/null; then
  say "  dev 用户访问生效源 $REG 可达"
elif [ "${?}" = "127" ]; then
  # 无 sudo/runuser 可用：降级为诊断用户直测并标注未以 dev 视角验证
  if curl -fsS -m 4 -o /dev/null "$REG" 2>/dev/null; then
    say "  dev 用户访问生效源 $REG: 推断可达（无 sudo/runuser，以诊断用户视角实测）"
  else
    say "  dev 用户访问生效源 $REG 不可达 ← 检查代理/网络（根因②）"
  fi
else
  say "  dev 用户访问生效源 $REG 不可达 ← 检查代理/网络（根因②）"
fi

hdr "5) dsh-web.log 近期错误目标路径（权限错 vs 网络错）"
if [ -s "$LOG" ]; then
  grep -nE 'EACCES|EROFS|permission denied|Permission denied|ENOENT.*node_modules|ETIMEDOUT|ECONNREFUSED|403|404' "$LOG" 2>/dev/null | tail -10 | sed 's/^/  /' || say "  近期无权限/网络类错误"
else
  say "日志为空或不存在: $LOG"
fi

hdr "结论指引"
say "· 根因①（dev 视角全局 node_modules 不可写 + 日志 EACCES 指向全局前缀）→ 兜底："
say "    chown -R $DEV_USER:$DEV_USER <全局前缀>/lib/node_modules/@deepseek-ai  （仅放开 DSH 插件子目录，勿整目录放开）"
say "· 根因②（registry 不可达/代理缺失）→ 配置 NPM_REGISTRY 或标准 HTTP_PROXY/HTTPS_PROXY 后重启，见 SERVICES.md 源策略段"
say "· 根因③（残留锁/属主异常）→ 重启容器（启动守卫自动修复属主与残留）或删除 $PROFILE/node_modules 后重装"
