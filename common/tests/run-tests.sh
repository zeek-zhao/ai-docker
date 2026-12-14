#!/usr/bin/env bash
# =============================================================================
# run-tests.sh —— common/ 库离线测试统一入口（W0，仓根可执行：bash common/tests/run-tests.sh）
#
# 纪律：
#   - 离线：不得触达远端（GitHub API / git clone / docker pull）。测试文件内
#     已将 token/凭证全部指向空值（BK_TOKEN_FILE 不存在路径、MAGPIE_GW_WORK 空目录、
#     unset GH_TOKEN/GIT_PUSH_CRED、HOST_SHORT_NAME 固定防 docker 触发）。
#   - 退出码：全部通过 0；任一失败非 0。
#   - 兼容既有口径：coverage_scope.json 2026-12-13 版已将 common 划入 B1 层；
#     本 runner 只收集 common/tests/*.bats（W0-5 backup-lib、W0-6 render-lib…）。
# =============================================================================
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1   # 仓根

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
ran=0

command -v bats >/dev/null 2>&1 || { echo "[run-tests] 缺少 bats（host 213 已装 Bats 1.2.1）" >&2; exit 1; }

for t in "$here"/*.bats; do
  [ -f "$t" ] || continue
  echo "== bats $(basename "$t") =="
  if bats "$t"; then
    echo "== $(basename "$t"): PASS =="
  else
    echo "== $(basename "$t"): FAIL ==" >&2
    fail=1
  fi
  ran=$((ran + 1))
done

[ "$ran" -gt 0 ] || { echo "[run-tests] 未发现用例文件：$here/*.bats" >&2; exit 1; }

if [ "$fail" -eq 0 ]; then
  echo "[run-tests] 全部通过：$ran 个用例文件"
else
  echo "[run-tests] 存在失败用例" >&2
fi
exit "$fail"
