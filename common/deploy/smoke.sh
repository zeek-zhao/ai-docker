#!/usr/bin/env bash
# =============================================================================
# smoke.sh —— devbox deploy-kit 镜像冒烟断言脚本（KIT-2，docs/13.3 §5.3/§6；T-11 批次一）
# 落位：common/deploy/smoke.sh（随 Dockerfile `COPY common/ /kit/common/` 进入镜像）
# 用法：smoke.sh <kit根路径>
#   CI 调用（单一调用行，devbox-ssh-build.yml deploy-kit job）：
#     docker run --rm <kit镜像> -c 'bash /kit/common/deploy/smoke.sh /kit'
# 断言（任一失败：stderr 指引 + 非零退出；全部通过：stdout 打印 kit-ok）：
#   1) <kit>/installer/install.sh 存在且可执行（镜像内 chmod 缺失即失败）
#   2) install.sh 通过 bash -n 语法检查
#   3) <kit>/tools/v21/init 方案入口存在且可执行
# 依赖：bash（kit 镜像 ENTRYPOINT ["bash"]）；无其他外部依赖。
# =============================================================================
set -u
KIT="${1:-/kit}"
fail() { printf '[kit-smoke] FAIL: %s\n' "$1" >&2; exit 1; }
INS="$KIT/installer/install.sh"
INIT="$KIT/tools/v21/init"
[ -f "$INS" ] || fail "未找到 $INS"
[ -x "$INS" ] || fail "$INS 不可执行（镜像内 chmod 缺失或源文件未带执行位）"
bash -n "$INS" || fail "$INS bash -n 语法检查未通过"
[ -e "$INIT" ] || fail "未找到 $INIT（方案入口缺失）"
[ -x "$INIT" ] || fail "$INIT 不可执行"
printf 'kit-ok\n'
