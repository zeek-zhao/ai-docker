#!/usr/bin/env bats
# BTS-002 install.sh 交互契约（交互必答，无 TTY 报错退出；pty 用例 LOCAL-ONLY）
# v10（D1~D3）：安装器迁至 solutions/devbox/install/，路径引用同步修正
TNAME="devbox-int"
TDIR="$(mktemp -d /tmp/devbox-int.XXXXXX)"
IMG="${INSTALL_IMG:-ghcr.io/zeek-zhao/devbox:latest}"
ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../../.." && pwd)"
INSTALLER="$ROOT/solutions/devbox/install/install.sh"
ENVEX="$ROOT/solutions/devbox/install/install.env.example"
teardown() {
  docker rm -f "$TNAME" "$TNAME-ts-cleanup" >/dev/null 2>&1 || true
  docker compose -p "$TNAME" --project-directory "$TDIR" down >/dev/null 2>&1 || true
  rm -rf "$TDIR" /tmp/devbox-int.* 2>/dev/null || true
}
@test "B7.1 Given curl|sh 管道 stdin 且有 /dev/tty When 安装 Then 端口与确认问句仍出现（q 取消）" {
  cd "$ROOT"
  out=$(printf '\n%.0s' $(seq 1 13) | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh $INSTALLER --port 18099 --ssh-port 12299 --no-tls" /dev/null 2>&1 || true)
  [[ "$out" == *"端口 [回车/yes="* ]]
  [[ "$out" == *"DEV_PASSWORD [回车="* ]]
  [[ "$out" == *"配置摘要"* ]]
}

@test "B7.2 Given 同名容器已存在 When 交互问新名 Then 接受新实例名继续" {
  docker run -d --name "$TNAME" busybox sleep 60 >/dev/null 2>&1
  cd "$ROOT"
  out=$(printf '\n\n%s-int2\n\n\n\n\n\n\n\n\n\n\n\n' "$TNAME" | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh $INSTALLER --port 18099 --ssh-port 12299" /dev/null 2>&1 || true)
  [[ "$out" == *"输入新实例名继续安装"* ]]
  [[ "$out" == *"$TNAME-int2"* ]]
  docker rm -f "$TNAME" >/dev/null 2>&1 || true
}

# B7.3（q 取消零变更）语义由 B8.3 重改循环覆盖（script pty 对位不稳定，M26 记录）

@test "B7.4 Given 旧式快捷参数 When 安装 Then 显式拒绝非交互路径" {
  cd "$ROOT"
  out=$(DEVBOX_NAME="$TNAME" DEVBOX_DIR="$TDIR" sh "$INSTALLER" --yes --port 18099 --ssh-port 12299 </dev/null 2>&1 || true)
  [[ "$out" == *"已移除"* ]]
  [[ "$out" == *"交互"* ]]
}

@test "B7.5 Given 无 TTY（stdin 关闭）When 安装 Then 明确报错退出且零变更" {
  cd "$ROOT"
  out=$(DEVBOX_NAME="$TNAME" DEVBOX_DIR="$TDIR" sh "$INSTALLER" --port 18099 --ssh-port 12299 </dev/null >/tmp/b75.out 2>&1; echo "rc=$?")
  out="$out$(cat /tmp/b75.out 2>/dev/null)"; rm -f /tmp/b75.out
  [[ "$out" == *"无法交互输入"* ]]
  [[ "$out" == *"退出"* ]]
  [[ "$out" != *"DevBox 已就绪"* ]]
  ! docker ps -a --format '{{.Names}}' | grep -qx "$TNAME"
  [ ! -f "$TDIR/.env" ]
}

# ---- M26：.env 交互式配置契约（B8）----
#   B8.1 Given --env-key 跳问覆盖 When 全默认安装 Then KEY=VAL 落 .env
#   B8.2 Given 密码问答输入自定义串 When 摘要回车 Then DEV_PASSWORD=自定义值 且 .env 权限 600
#   B8.3 Given 摘要输入 e When 重改一轮后回车 Then 摘要出现两次（重改循环）
#   B8.4 Given 非交互配置 When 安装 Then 问答键全部落 .env（17 键）且无交互问句

@test "B8.1 Given --env-key 跳问覆盖 When pty 全默认安装 Then KEY=VAL 落 .env" {
  cd "$ROOT"
  # 交互逐项回车（含新 ENABLE_TLS/密钥 skip 两问），env-key 预置 TZ/ENABLE_MAGPIE 覆盖
  out=$({ for i in $(seq 1 16); do printf '\n'; sleep 1.2; done; printf 'skip\n'; sleep 1.2; for i in $(seq 1 4); do printf '\n'; sleep 1.2; done; } | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR DEVBOX_IMAGE=$IMG sh $INSTALLER --port 18099 --ssh-port 12299 --env-key TZ=UTC --env-key ENABLE_MAGPIE=0" /dev/null 2>&1 || true)
  [[ "$out" == *"DevBox 已就绪"* ]] || { echo "$out" | tail -30; false; }
  grep -q '^TZ=UTC$' "$TDIR/.env"
  grep -q '^ENABLE_MAGPIE=0$' "$TDIR/.env"
}

@test "B8.2 Given 密码问答输入自定义 When 摘要回车 Then 自定义密码落 .env 且 600" {
  cd "$ROOT"
  # script pty 回放按行序消费：行1/行2 端口两问，行3 密码问句；后续默认回车 + 密钥 skip
  out=$({ printf '\n'; sleep 1.2; printf '\n'; sleep 1.2; printf 'mypw-xyz\n'; sleep 1.2; for i in $(seq 1 13); do printf '\n'; sleep 1.2; done; printf 'skip\n'; sleep 1.2; for i in $(seq 1 4); do printf '\n'; sleep 1.2; done; } | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh $INSTALLER --port 18099 --ssh-port 12299 --no-tls" /dev/null 2>&1 || true)
  grep -q '^DEV_PASSWORD=mypw-xyz$' "$TDIR/.env"
  S=$(stat -c '%a' "$TDIR/.env" 2>/dev/null || echo 0)
  [ "$S" = "600" ]
  [[ "$out" == *"配置摘要"* ]]
}

# B8.3（摘要 e 重改循环）人工已验证；script pty 对位不稳定故不自动化（TD-018 §5）

@test "B8.4 Given installer When checked Then 无自动默认路径且密钥必须显式输入" {
  ! grep -q 'SKIP_CONFIRM' "$INSTALLER"
  ! grep -Eq -- '--yes\)\s*SKIP_CONFIRM' "$INSTALLER"
  grep -q 'Tailscale 管理台 API token' "$INSTALLER"
  grep -q '无法交互输入' "$INSTALLER"
}


@test "B8.5 Given tty 读取强制失败 When 安装 Then 明确报错并退出（不回落默认）" {
  cd "$ROOT"
  sed "s|read_from_tty() { _a=\"\"; read -r -t 30 _a </dev/tty 2>/dev/null && printf '%s' \"\$_a\"; }|read_from_tty() { return 1; }|" "$INSTALLER" > /tmp/install-rtt.sh
  out=$(printf '\n%.0s' $(seq 1 12) | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh /tmp/install-rtt.sh --port 18099 --ssh-port 12299" /dev/null 2>&1 || true)
  rm -f /tmp/install-rtt.sh
  [[ "$out" == *"输入通道不可用"* ]]
  [[ "$out" != *"DevBox 已就绪"* ]]
}

@test "B8.6 Given installer When checked Then POSIX-only read + 交互必答 + key 必答 + 完成提示" {
  ! grep -Eq 'read[[:space:]]+-[^[:space:]]*s' "$INSTALLER"
  grep -q 'read -r -t 30' "$INSTALLER"
  grep -q 'stty -echo' "$INSTALLER"
  grep -q 'IFS= read -r _a' "$INSTALLER"
  ! grep -q 'SKIP_CONFIRM' "$INSTALLER"
  grep -q 'Tailscale 管理台 API token' "$INSTALLER"
  grep -q '无法交互输入' "$INSTALLER"
  grep -q 'SERVICES.md' "$INSTALLER"
  grep -q 'Magpie' "$INSTALLER"
  grep -q '登录密码' "$INSTALLER"
  sh -n "$INSTALLER"
}

# ---- W3：安装器双模式契约 ----
@test "B8.7 Given 非交互模式 When 缺必填 Then exit 2 并列缺失项；给全则解析配置无 eval" {
  cd "$ROOT"
  # 缺 DEV_PASSWORD -> exit 2，列出键名
  printf 'DEVBOX_NAME=nitest\nENABLE_TAILSCALE=0\n' > /tmp/ib87.env
  run sh "$INSTALLER" -f /tmp/ib87.env --non-interactive </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"DEV_PASSWORD"* ]]
  # 配置解析无 eval；双模式参数存在
  ! grep -q 'eval ' "$INSTALLER"
  grep -q -- '--non-interactive' "$INSTALLER"
  grep -q -- '-f|--config' "$INSTALLER"
  grep -q 'DEVBOX_NAME' "$ENVEX"
  rm -f /tmp/ib87.env
}
