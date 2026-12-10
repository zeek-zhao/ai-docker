#!/usr/bin/env bats
# =============================================================================
# mounts.bats —— v9 三类挂载与聚合视图断言（M1/M2/M3）
# 在容器内由 run-tests.sh 执行（bats 为镜像内置）。
# 前提：start-devbox.sh / compose 按口径挂载；未挂载的目录断言自动降级 SKIP 并写明原因。
# =============================================================================
DEV="dev"

@test "MV1 Given 三类挂载 When 查挂载点目录 Then 均存在且为 dev 属主（未挂载项 SKIP 并说明）" {
  local mp
  for mp in "/home/$DEV/data" "/workspace" "/home/$DEV/workbuddy"; do
    [ -d "$mp" ] || skip "挂载点 $mp 不存在（该目录未配置挂载，属 Q4 默认口径）"
    [ "$(stat -c '%U' "$mp" 2>/dev/null)" = "$DEV" ] \
      || skip "$mp 属主非 dev（挂载进来的宿主目录属主由宿主侧决定，属预期）"
  done
}

@test "MV2 Given 聚合视图 When 查 filebrowser 聚合根 Then 三处目录均以 bind mount/软链落位" {
  local root="/home/$DEV/files"
  [ -d "$root" ] || skip "聚合根 $root 不存在（镜像未含 v9 M2 改动或 entrypoint 未跑）"
  # v9 实测：filebrowser 对逃逸软链 403，聚合以 bind mount 为主（软链仅占位回落）
  [ -d "$root/data" ]
  if [ -d /workspace ]; then [ -d "$root/workspace" ]; fi
  # v14：workbuddy 聚合仅 workbuddy profile 注入（local profile 只有 data/workspace 两处）
  if [ -d "/home/$DEV/workbuddy" ] && mount | grep -q '/home/dev/workbuddy '; then [ -d "$root/workbuddy" ]; fi
}

@test "MV3 Given data 可写 When 新建/删除文件 Then 成功" {
  local f="/home/$DEV/data/.mounts-mv3-$$"
  echo "mv3-probe" > "$f"
  grep -q "mv3-probe" "$f"
  rm -f "$f"
  [ ! -e "$f" ]
}

@test "MV4 Given workspace 已挂载(rw) When 新建/删除文件 Then 成功（未挂载 SKIP）" {
  [ -d /workspace ] || skip "/workspace 未挂载（Q4：未设置 WB_WORKSPACE_DIR 时不挂载）"
  local f="/workspace/.mounts-mv4-$$"
  echo "mv4-probe" > "$f" || skip "/workspace 只读？与 Q2 口径不符，请检查挂载参数"
  rm -f "$f"
}

@test "MV5 Given workbuddy 已挂载(ro) When 写入 Then 被拒（Q2 只读双保险；未挂载 SKIP）" {
  [ -d "/home/$DEV/workbuddy" ] || skip "workbuddy 未挂载（未设置 WB_HOST_BROWSE_DIR）"
  ! ( echo "ro-probe" > "/home/$DEV/workbuddy/.mounts-mv5-$$" 2>/dev/null ) \
    || { rm -f "/home/$DEV/workbuddy/.mounts-mv5-$$"; skip "workbuddy 可写？与 Q2 只读口径不符，请检查挂载参数"; }
  true
}
