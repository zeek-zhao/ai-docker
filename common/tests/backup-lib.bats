#!/usr/bin/env bats
# =============================================================================
# backup-lib.bats —— W0-5/BK-04 common/backup-lib.sh 行为断言（离线，零远端触达）
#
# 断言面（实施计划-v2 §5.5 Wave-0 W0-5 验收）：
#   ① 模式开关（--git/--dir/--api、默认 api、非法拒绝、env 非法回落）
#   ② 两模式分发行为对比（api 缺 token 拒绝；git 缺凭证落 local-snapshot）
#   ③ bk_pick_latest / bk_git_pick_latest / bk_download_file 空凭据拒绝
#   ④ 保留份数 BK_KEEP 默认 5 滚动删除（假数据 + 假 date shim）
#   ⑤ 主机名隔离（同子域两 HOSTNAME 覆写互不覆盖）
#   ⑥ sha256 校验失败拒绝（篡改快照 → restore return 3 且目标不动）
#   ⑦ pre-restore 强制钩子（默认快照 + 可覆写仍强制调用）
#   ⑧ 端到端：本地临时目录真实快照+恢复演练（假凭证，不触远端）
#
# 离线纪律：unset GH_TOKEN/GIT_PUSH_CRED；BK_TOKEN_FILE 指向不存在路径；
# MAGPIE_GW_WORK 指向空目录（断开 config-lib yaml token 源）；HOST_SHORT_NAME
# 固定（防 bk_host_short 触发 docker）。全程无 curl/git 网络调用。
# =============================================================================

LIB="${BATS_LIB:-$(dirname "${BATS_TEST_FILENAME}")/../backup-lib.sh}"
[[ -f "$LIB" ]] || { echo "找不到 backup-lib.sh: $LIB" >&2; exit 1; }

setup() {
  export W="$(mktemp -d)"
  export GH_TOKEN=""
  export GITHUB_TOKEN=""
  unset GIT_PUSH_CRED || true
  export BK_TOKEN_FILE="$W/no-such-token-file"      # 不存在路径：token 恒空
  export MAGPIE_GW_WORK="$W/empty-cfg"              # 空目录：断开 cfg_get yaml 源
  mkdir -p "$W/empty-cfg" "$W/localsnap" "$W/snapshots" "$W/work"
  export BK_LOCAL_SNAPSHOT_DIR="$W/localsnap"
  export BK_SNAPSHOT_DIR="$W/snapshots"
  export HOST_SHORT_NAME="bk-test-host"             # 防触发 docker
  export HOSTNAME="bk-test-host"                    # 覆写 bash 自置 HOSTNAME（快照主机名口径，可溯源）
  source "$LIB"
}

teardown() { rm -rf "$W"; }

# ---------- ① 模式开关 ----------

@test "模式开关：默认 api；--git/--dir/--api 切换生效" {
  run bk_mode
  [ "$status" -eq 0 ]; [ "$output" == "api" ]
  bk_set_mode --git || fail "bk_set_mode --git 拒绝"     # 直接调用：run 子 shell 不回传模式变更
  run bk_mode; [ "$output" == "git" ]
  bk_set_mode --dir || fail "bk_set_mode --dir 拒绝"
  run bk_mode; [ "$output" == "dir" ]
  bk_set_mode --api || fail "bk_set_mode --api 拒绝"
  run bk_mode; [ "$output" == "api" ]
}

@test "模式开关：非法值拒绝 return 1 且模式不变" {
  run bk_set_mode --rsync
  [ "$status" -eq 1 ]
  run bk_mode; [ "$output" == "api" ]
  run bk_set_mode
  [ "$status" -eq 1 ]
}

@test "模式开关：BK_MODE env 非法值加载时回落 api 并告警（run 合并 stderr，双重断言）" {
  run bash -c "BK_MODE=bogus source '$LIB'; bk_mode"
  [ "$status" -eq 0 ]
  [[ "$output" == *'BK_MODE 非法值'* ]]
  [[ "$output" == *'api'* ]]
}

# ---------- ② 两模式分发行为对比 ----------

@test "两模式：api 模式 bk_push_file 缺 token 直接拒绝 return 1（契约：恒输出 commit sha，不落 local-snapshot）" {
  printf 'body\n' > "$W/work/config.yaml"
  run bk_push_file owner/repo main devbox-ssh/config.yaml "$W/work/config.yaml" "test: push"
  [ "$status" -eq 1 ]
  [[ "$output" == *'缺少备份仓 token'* ]]
  [[ "$output" != *'local-snapshot'* ]]    # api 契约：绝不返回 local-snapshot 字符串
}

@test "两模式：--git 开（缺 GIT_PUSH_CRED）落本地快照并输出 local-snapshot return 0；--git 关（api）拒绝 return 1" {
  printf 'body\n' > "$W/work/config.yaml"
  # --git 开：无凭证 → 本地快照语义（先于任何网络调用，零网络）；直接调用使模式对 run 子 shell 生效
  bk_set_mode --git || fail "bk_set_mode --git 拒绝"
  run bk_push_file owner/repo main devbox-ssh/config.yaml "$W/work/config.yaml" "test: git push"
  [ "$status" -eq 0 ]
  [[ "$output" == *'无推送凭证'* ]]                    # run 合并 stderr，警告在输出首行
  [[ "$output" == *'local-snapshot'* ]]
  [ -n "$(ls -1 "$BK_LOCAL_SNAPSHOT_DIR" 2>/dev/null)" ]   # 快照确已落盘
  # --git 关（回落 api）：缺 token 拒绝
  bk_set_mode --api || fail "bk_set_mode --api 拒绝"
  run bk_push_file owner/repo main devbox-ssh/config.yaml "$W/work/config.yaml" "test: api push"
  [ "$status" -eq 1 ]
  [[ "$output" == *'缺少备份仓 token'* ]]
}

@test "两模式：dir 模式 bk_push_file / bk_download_file return 64 并提示目录快照通道" {
  bk_set_mode --dir
  printf 'body\n' > "$W/work/config.yaml"
  run bk_push_file owner/repo main devbox-ssh/config.yaml "$W/work/config.yaml" "test: dir"
  [ "$status" -eq 64 ]
  [[ "$output" == *'bk_snapshot_push'* ]]
  run bk_download_file owner/repo main devbox-ssh/config.yaml "$W/work/out.yaml"
  [ "$status" -eq 64 ]
  [[ "$output" == *'bk_snapshot_latest'* ]]
  bk_set_mode --api   # 模式卫生：复位默认
}

# ---------- ③ 空凭据拒绝 ----------

@test "bk_pick_latest 空凭据链路①：bk_list_dir 无 token return 1 不触网" {
  run bk_list_dir owner/repo main devbox-ssh
  [ "$status" -eq 1 ]
  [[ "$output" == *'缺少备份仓 token'* ]]
}

@test "bk_pick_latest 空凭据链路②：api 模式 bk_download_file 失败 return 2 且不落空文件（加固断言）" {
  run bk_download_file owner/repo main devbox-ssh/config.yaml "$W/work/out.yaml"
  [ "$status" -eq 2 ]
  [ ! -e "$W/work/out.yaml" ]              # 加固：API 失败不再落空文件
}

@test "bk_pick_latest：纯函数对空/垃圾输入返回空不崩溃（空凭据下永远拿不到远端名单）" {
  run bash -c "source '$LIB' 2>/dev/null; bk_pick_latest '' cfg 2>/dev/null; echo rc=\$?"
  [[ "$output" == *'rc=0'* ]]
  run bash -c "source '$LIB' 2>/dev/null; printf '%s' 'not-json' | bk_pick_latest /dev/stdin cfg; echo rc=\$?"
  [[ "$output" == *'rc=0'* ]]
}

@test "bk_git_pick_latest：空凭据拒绝 return 2 且输出拒绝文案（凭证缺失先行，零网络）" {
  run bk_git_pick_latest owner/devbox-backup main devbox-ssh config.yaml yaml
  [ "$status" -eq 2 ]
  [[ "$output" == *'GIT_PUSH_CRED 为空'* ]]
}

@test "bk_git_pick_latest：用法缺参 return 1（凭证在位时用法检查先于任何克隆）" {
  export GIT_PUSH_CRED="user:dummy"        # 假凭证占位，仅测用法分支
  run bk_git_pick_latest owner/devbox-backup main
  [ "$status" -eq 1 ]
  [[ "$output" == *'用法'* ]]
  unset GIT_PUSH_CRED
}

# ---------- ④ 保留份数滚动删除 ----------

@test "bk_keep：默认 5；BK_KEEP=2 生效；非法值回退 5" {
  run bk_keep; [ "$output" == "5" ]
  BK_KEEP=2 run bk_keep; [ "$output" == "2" ]
  BK_KEEP=abc run bk_keep; [ "$output" == "5" ]
  BK_KEEP=0 run bk_keep;  [ "$output" == "5" ]
}

# 假 date shim：每次调用输出递增 8 位序号，避免同秒 -N 后缀歧义（只影响本次 run 的 PATH）
_make_date_shim() {
  export FAKEBIN="$W/fakebin"; mkdir -p "$FAKEBIN"
  cat > "$FAKEBIN/date" <<'EOF'
#!/usr/bin/env bash
n=$(cat "$(dirname "$0")/.n" 2>/dev/null || echo 0)
n=$((n+1))
printf '%s' "$n" > "$(dirname "$0")/.n"
printf '%s' "$(printf '%08d' "$n")"
EOF
  chmod +x "$FAKEBIN/date"
}

@test "保留份数：默认 5 份滚动删除——7 份假数据只留最新 5 份，最新快照完整" {
  _make_date_shim
  printf 'v1\n' > "$W/work/config.yaml"
  local i
  for i in 1 2 3 4 5 6 7; do
    PATH="$FAKEBIN:$PATH" run bk_snapshot_push cfg "$W/work/config.yaml"
    [ "$status" -eq 0 ]
  done
  count="$(ls -1 "$BK_SNAPSHOT_DIR/cfg/bk-test-host" | wc -l)"
  [ "$count" -eq 5 ]                       # 7 推 5 留（BK_KEEP 默认 5）
  latest="$(bk_snapshot_latest cfg)"
  [ -f "$latest/config.yaml" ]             # 最新快照完整可用
  [ -f "$latest/sha256sums.txt" ]
}

@test "保留份数：BK_KEEP=2 收紧生效——5 份假数据追加 1 次后只留 2 份" {
  _make_date_shim
  printf 'v1\n' > "$W/work/config.yaml"
  local i
  for i in 1 2 3 4 5; do
    PATH="$FAKEBIN:$PATH" run bk_snapshot_push cfg "$W/work/config.yaml"
    [ "$status" -eq 0 ]
  done
  export BK_KEEP=2
  PATH="$FAKEBIN:$PATH" run bk_snapshot_push cfg "$W/work/config.yaml"
  [ "$status" -eq 0 ]
  count="$(ls -1 "$BK_SNAPSHOT_DIR/cfg/bk-test-host" | wc -l)"
  [ "$count" -eq 2 ]
}

# ---------- ⑤ 主机名隔离 ----------

@test "主机名隔离：同子域两 HOSTNAME 覆写各成快照树，latest 互异互不覆盖" {
  printf 'v1\n' > "$W/work/config.yaml"
  HOSTNAME=host-a run bk_snapshot_push cfg "$W/work/config.yaml"; [ "$status" -eq 0 ]
  HOSTNAME=host-b run bk_snapshot_push cfg "$W/work/config.yaml"; [ "$status" -eq 0 ]
  [ -d "$BK_SNAPSHOT_DIR/cfg/host-a" ]
  [ -d "$BK_SNAPSHOT_DIR/cfg/host-b" ]
  HOSTNAME=host-a run bk_snapshot_latest cfg; [ "$status" -eq 0 ]
  [[ "$output" == *'/cfg/host-a/'* ]]
  HOSTNAME=host-b run bk_snapshot_latest cfg; [ "$status" -eq 0 ]
  [[ "$output" == *'/cfg/host-b/'* ]]
  # host-a 树未被 host-b 的推送滚动删除（隔离树）
  count_a="$(ls -1 "$BK_SNAPSHOT_DIR/cfg/host-a" | wc -l)"
  [ "$count_a" -eq 1 ]
  # HOSTNAME 覆写优先于 HOST_SHORT_NAME（bk_host_name 口径）
  HOSTNAME=host-z run bash -c "source '$LIB'; bk_host_name"; [ "$output" == "host-z" ]
}

# ---------- ⑥ sha256 校验 ----------

@test "快照推送：sha256sums.txt 在位且 bk_verify_sha256 通过；list 命名含主机名" {
  printf 'v1\n' > "$W/work/config.yaml"
  run bk_snapshot_push cfg "$W/work/config.yaml"
  [ "$status" -eq 0 ]
  [ -f "$output/sha256sums.txt" ]
  run bk_verify_sha256 "$output"
  [ "$status" -eq 0 ]
  run bk_snapshot_list cfg
  [ "$status" -eq 0 ]
  [[ "$output" == *'bk-test-host'* ]]
}

@test "sha256 校验失败拒绝：篡改快照文件后 restore return 3 且目标文件不动" {
  printf 'v1\n' > "$W/work/config.yaml"
  dir="$(bk_snapshot_push cfg "$W/work/config.yaml")"
  printf 'v2-TAMPERED\n' > "$dir/config.yaml"     # 篡改快照内容
  printf 'v2-TAMPERED\n' > "$W/work/target.yaml"  # 目标现存文件（防误覆盖）
  run bk_snapshot_restore cfg config.yaml "$W/work/target.yaml" "$dir"
  [ "$status" -eq 3 ]
  [[ "$output" == *'sha256 校验失败'* ]]
  grep -q 'v2-TAMPERED' "$W/work/target.yaml"     # 目标内容未被篡改版覆盖
}

# ---------- ⑦ pre-restore 强制钩子 ----------

@test "pre-restore：目标现存文件恢复前必先默认快照（.pre-restore 标记+内容可回溯），随后恢复成功" {
  printf 'v1\n' > "$W/work/config.yaml"
  printf 'v1\n' > "$W/work/target.yaml"
  dir="$(bk_snapshot_push cfg "$W/work/config.yaml")"
  run bk_snapshot_restore cfg config.yaml "$W/work/target.yaml" "$dir"
  [ "$status" -eq 0 ]
  latest="$(bk_snapshot_latest cfg)"
  [ -f "$latest/.pre-restore" ]                   # 强制快照发生
  [ -f "$latest/target.yaml" ]
  grep -q 'v1' "$latest/target.yaml"              # 恢复前现状可回溯
  grep -q 'v1' "$W/work/target.yaml"              # 恢复后内容正确
}

@test "pre-restore：覆写钩子实现仍被强制调用（不可跳过），用后恢复默认实现" {
  _orig_hook="$(declare -f bk_pre_restore_hook)"
  bk_pre_restore_hook() { printf 'called\n' > "$W/work/hook.called"; return 0; }
  printf 'v1\n' > "$W/work/config.yaml"
  printf 'v1\n' > "$W/work/target.yaml"
  dir="$(bk_snapshot_push cfg "$W/work/config.yaml")"
  run bk_snapshot_restore cfg config.yaml "$W/work/target.yaml" "$dir"
  [ "$status" -eq 0 ]
  [ -f "$W/work/hook.called" ]
  eval "$_orig_hook"                              # 恢复默认实现，不污染后续用例
}

@test "pre-restore：目标文件不存在时不触发钩子，直接落位成功" {
  printf 'v1\n' > "$W/work/config.yaml"
  dir="$(bk_snapshot_push cfg "$W/work/config.yaml")"
  run bk_snapshot_restore cfg config.yaml "$W/work/new-target.yaml" "$dir"
  [ "$status" -eq 0 ]
  grep -q 'v1' "$W/work/new-target.yaml"
}

# ---------- ⑧ 端到端演练 ----------

@test "端到端：本地临时目录真实快照→篡改→恢复演练（假凭证，零远端触达）" {
  printf 'line1\nline2\n' > "$W/work/real.yaml"
  # 1) 快照推送（本地真实写入 + sha256 清单）
  dir="$(bk_snapshot_push cfg "$W/work/real.yaml")"
  [ -n "$dir" ]
  [ -f "$dir/sha256sums.txt" ]
  # 2) 生产文件被"破坏"
  printf 'BROKEN\n' > "$W/work/real.yaml"
  grep -q 'BROKEN' "$W/work/real.yaml"
  # 3) 恢复（校验→pre-restore 快照→原子落位→回读比对）
  run bk_snapshot_restore cfg real.yaml "$W/work/real.yaml" "$dir"
  [ "$status" -eq 0 ]
  grep -q 'line1' "$W/work/real.yaml" && grep -q 'line2' "$W/work/real.yaml"
  # 4) 恢复前现状快照在位（破坏态可回溯，恢复可逆）
  latest="$(bk_snapshot_latest cfg)"
  grep -q 'BROKEN' "$latest/real.yaml"
  # 5) 假凭证不触远端：git 模式下无 GIT_PUSH_CRED 瞬时落本地快照（零网络）
  bk_set_mode --git || fail "bk_set_mode --git 拒绝"
  run bk_push_file owner/repo main devbox-ssh/config.yaml "$W/work/real.yaml" "test"
  [ "$status" -eq 0 ]
  [[ "$output" == *'local-snapshot'* ]]               # run 合并 stderr，用子串断言
}
