#!/usr/bin/env bash
# 90-verify.sh —— v21 启动后自动分服务自检（IMG-V21 §5：安装成功即测）
# 由 entrypoint.sh 顺序 source；只定义函数。
VERIFY_TOOL="/usr/local/share/devbox/tools/v21/verify"
[ -f "$VERIFY_TOOL" ] || VERIFY_TOOL="$(cd "$(dirname "$0")/.." && pwd)/tools/v21/verify"

verify_all() {
  [ -x "$VERIFY_TOOL" ] || { log "警告：verify 工具缺失（$VERIFY_TOOL），跳过自检"; return 0; }
  log "启动自检（verify all）…"
  if bash "$VERIFY_TOOL" all >> /run/devbox/verify.log 2>&1; then
    log "启动自检：全部 PASS（详情 /run/devbox/verify.log）"
  else
    log "警告：启动自检存在 FAIL 项（不影响前台守护；详情 /run/devbox/verify.log）"
  fi
}
