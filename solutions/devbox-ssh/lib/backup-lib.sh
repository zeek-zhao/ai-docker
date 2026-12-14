#!/usr/bin/env bash
# =============================================================================
# backup-lib.sh —— 薄壳（BK-05 单仓迁移收敛，2026-12-15 拍板：统一 <owner>/backup 单仓）
# 本方案不再维护本地备份实现；分叉副本（git 通道 v21-M6 版 + config-lib 旧版）已删除。
# 正源：common/backup-lib.sh（bk_* 七函数 + 快照函数，布局 <子域>/<主机名>/<时间戳>，BK_KEEP=5）
# 候选链：仓库根 common → /kit/common（deploy-kit 镜像捆绑）
# 消费方：tools/v21/config-push、tools/v21/config-fetch（bk_* 契约不变，含 config-fetch readlink 回退）
# 遗留（待执行）：devbox-ssh-build 镜像上下文未含 common/，重建镜像内备份操作将显式 FATAL
#                （接 /kit/common 或 COPY common/ 后恢复；现网已建容器不受影响）。
# =============================================================================
_bk_self="$(readlink -f "${BASH_SOURCE[0]}")"
_bk_dir="$(dirname "$_bk_self")"
for _c in "$_bk_dir/../../../common/backup-lib.sh" /kit/common/backup-lib.sh; do
  if [ -f "$_c" ]; then
    # shellcheck source=/dev/null
    source "$_c" && { return 0 2>/dev/null; exit 0; }
  fi
done
echo "[FATAL] lib/backup-lib.sh（薄壳）未找到 common/backup-lib.sh（仓库根 common 或 /kit/common）" >&2
exit 1
