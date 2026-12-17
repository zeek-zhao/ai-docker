#!/usr/bin/env bash
# v28-P0‴（task-29）项目名撞车防护单测（宿主 bash 直跑；docker 用桩替身，不依赖真实 docker）
set -u
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/deploy"
PASS=0; FAIL=0
chk(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); echo "PASS: $1"; else FAIL=$((FAIL+1)); echo "FAIL: $1 (got=$2 want=$3)"; fi }

# docker 桩：读环境变量 STUB_ROWS（label 过滤行）/STUB_DUP（同名容器行）模拟 docker ps 输出
STUB_DIR="$(mktemp -d)"
cat > "$STUB_DIR/docker" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "ps -a")
    for a in "$@"; do
      case "$a" in
        label=*) KEY="${a#label=com.docker.compose.project=}"; printf '%b' "${STUB_ROWS:-}" ;;
        name=*)  printf '%b' "${STUB_DUP_ROWS:-${STUB_DUP:-}}" ;;
      esac
    done ;;
  inspect*) printf '%s' "${STUB_DUP_LABEL:-}" ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$STUB_DIR/docker"
export PATH="$STUB_DIR:$PATH"

source "$LIB_DIR/installer-lib.sh"

# 1) 项目空闲 → 放行
STUB_ROWS='' STUB_DUP=''
ins_guard_project_conflict /work/devbox-gw devbox-gw >/dev/null 2>&1
chk "1a 项目空闲放行" "$?" "0"

# 2) 同名在役 + 部署根不同 → 拦截（宿主视图映射后仍不同）
export HOST_WORK=/tmp/hostroot; INS_HOST_WORK_EXPLICIT=1
export STUB_ROWS='devbox-gw\t/home/prod/devbox-gw\n' STUB_DUP=''
OUT=$(ins_guard_project_conflict /work/devbox-gw devbox-gw 2>&1); RC=$?
chk "2a 撞车拦截返回非零" "$RC" "1"
echo "$OUT" | grep -q "项目名撞车防护"; chk "2b 锚点文案「项目名撞车防护」" "$?" "0"
echo "$OUT" | grep -q "/home/prod/devbox-gw"; chk "2c 清单含在役部署根" "$?" "0"

# 3) 同目录升级路径（working_dir == deploy_dir）→ 放行
STUB_ROWS='devbox-gw\t/work/devbox-gw\n' STUB_DUP=''
ins_guard_project_conflict /work/devbox-gw devbox-gw >/dev/null 2>&1
chk "3 同目录重装放行" "$?" "0"

# 4) kit 升级映射视图（working_dir == 宿主视图 HOST_WORK 前缀路径）→ 放行
STUB_ROWS='devbox-gw\t/tmp/hostroot/devbox-gw\n' STUB_DUP=''
ins_guard_project_conflict /work/devbox-gw devbox-gw >/dev/null 2>&1
chk "4 宿主视图等价放行（kit 升级）" "$?" "0"

# 5) 非 compose 同名容器 → 拦截；本项目 compose 管理（label 相符）→ 放行
STUB_ROWS='' STUB_DUP='devbox-gw\n' STUB_DUP_LABEL=''
OUT=$(ins_guard_project_conflict /work/devbox-gw devbox-gw 2>&1); RC=$?
chk "5a 非 compose 同名容器拦截" "$RC" "1"
echo "$OUT" | grep -q "容器名撞车防护"; chk "5b 锚点文案「容器名撞车防护」" "$?" "0"
export STUB_ROWS='' STUB_DUP='devbox-gw\n' STUB_DUP_LABEL='devbox-gw'
( ins_guard_project_conflict /work/devbox-gw devbox-gw ) >/dev/null 2>&1
chk "5c compose 管理同名容器放行" "$?" "0"

# 6) DEPLOY_PROJECT 覆盖解析序（--project > DEPLOY_PROJECT > questions.yaml > 方案ID）：lib 行在位即 wiring 检查
grep -q 'INS_PROJECT="${project:-${DEPLOY_PROJECT:' "$LIB_DIR/installer-lib.sh"
chk "6a DEPLOY_PROJECT 覆盖行在位" "$?" "0"
grep -q 'ins_guard_project_conflict "\$deploy_dir" "\$INS_PROJECT"' "$LIB_DIR/installer-lib.sh"
chk "6b installer_main 预检调用在位" "$?" "0"
grep -q 'ins_guard_container_names "\$deploy_dir" "\$INS_PROJECT"' "$LIB_DIR/installer-lib.sh"
chk "6c container_name 闸门调用在位" "$?" "0"

# 7) compose.yml container_name 撞车：在役容器属其他 compose 项目 → 拦截
CN_DIR="$(mktemp -d)"
printf 'services:\n  web:\n    container_name: devbox-gw\n    image: x\n' > "$CN_DIR/compose.yml"
export STUB_ROWS='' STUB_DUP='' STUB_DUP_ROWS='devbox-gw\tdevbox-prod\n'
OUT=$(ins_guard_container_names "$CN_DIR" v28probe-gw 2>&1); RC=$?
chk "7a container_name 撞车拦截" "$RC" "1"
echo "$OUT" | grep -q "容器名撞车防护"; chk "7b 锚点文案「容器名撞车防护」" "$?" "0"
echo "$OUT" | grep -q "devbox-prod"; chk "7c 清单含在役项目名" "$?" "0"

# 8) container_name 同名但属本项目（重建路径）→ 放行
export STUB_DUP_ROWS='devbox-gw\tv28probe-gw\n'
ins_guard_container_names "$CN_DIR" v28probe-gw >/dev/null 2>&1
chk "8 本项目同名重建放行" "$?" "0"

# 9) compose.yml 无 container_name（或文件缺失）→ 直接放行
printf 'services:\n  web:\n    image: x\n' > "$CN_DIR/compose.yml"
export STUB_DUP_ROWS='devbox-gw\tdevbox-prod\n'
ins_guard_container_names "$CN_DIR" v28probe-gw >/dev/null 2>&1
chk "9a 无 container_name 放行" "$?" "0"
ins_guard_container_names "$CN_DIR/no-such.yml" v28probe-gw >/dev/null 2>&1
chk "9b compose.yml 缺失放行" "$?" "0"
rm -rf "$CN_DIR"

rm -rf "$STUB_DIR"
echo "=== 单测结果 PASS=$PASS FAIL=$FAIL ==="
exit "$FAIL"
