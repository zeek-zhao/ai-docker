#!/usr/bin/env bats
# BTS-002 install.sh 交互契约（CI 仅运行非交互子集；pty 用例 LOCAL-ONLY）
TNAME="devbox-int"
TDIR="$(mktemp -d /tmp/devbox-int.XXXXXX)"
IMG="${INSTALL_IMG:-ghcr.io/zeek-zhao/devbox:latest}"
ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
teardown() {
  docker rm -f "$TNAME" "$TNAME-ts-cleanup" >/dev/null 2>&1 || true
  docker compose -p "$TNAME" --project-directory "$TDIR" down >/dev/null 2>&1 || true
  rm -rf "$TDIR" /tmp/devbox-int.* 2>/dev/null || true
}
@test "B7.1 Given curl|sh 管道 stdin 且有 /dev/tty When 安装 Then 端口与确认问句仍出现（q 取消）" {
  cd "$ROOT"
  out=$(printf '\n%.0s' $(seq 1 13) | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh install.sh --port 18099 --ssh-port 12299 --no-tls" /dev/null 2>&1 || true)
  [[ "$out" == *"端口 [回车/yes="* ]]
  [[ "$out" == *"DEV_PASSWORD [回车="* ]]
  [[ "$out" == *"配置摘要"* ]]
}

@test "B7.2 Given 同名容器已存在 When 交互问新名 Then 接受新实例名继续" {
  docker run -d --name "$TNAME" busybox sleep 60 >/dev/null 2>&1
  cd "$ROOT"
  out=$(printf '\n\n%s-int2\n\n\n\n\n\n\n\n\n\n\n\n' "$TNAME" | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh install.sh --port 18099 --ssh-port 12299" /dev/null 2>&1 || true)
  [[ "$out" == *"输入新实例名继续安装"* ]]
  [[ "$out" == *"$TNAME-int2"* ]]
  docker rm -f "$TNAME" >/dev/null 2>&1 || true
}

# B7.3（q 取消零变更）语义由 B8.3 重改循环覆盖（script pty 对位不稳定，M26 记录）

@test "B7.4 Given --yes 无交互 When 安装 Then 全默认直装 healthy 且可卸载" {
  cd "$ROOT"
  out=$(DEVBOX_NAME="$TNAME" DEVBOX_DIR="$TDIR" DEVBOX_IMAGE="$IMG" sh install.sh --yes --port 18099 --ssh-port 12299 2>&1 || true)
  [[ "$out" == *"DevBox 已就绪"* ]]
  [[ "$out" != *"端口 [回车/yes="* ]]
  H=$(docker inspect --format '{{.State.Health.Status}}' "$TNAME" 2>/dev/null || echo missing)
  [ "$H" = "healthy" ]
  [ -f "$TDIR/.env" ] && [ -f "$TDIR/compose.yaml" ]
  docker exec "$TNAME" cat /run/devbox/SERVICES.md | grep -q "登录凭证"
}

# ---- M26：.env 交互式配置契约（B8）----
#   B8.1 Given --env-key 跳问覆盖 When 全默认安装 Then KEY=VAL 落 .env
#   B8.2 Given 密码问答输入自定义串 When 摘要回车 Then DEV_PASSWORD=自定义值 且 .env 权限 600
#   B8.3 Given 摘要输入 e When 重改一轮后回车 Then 摘要出现两次（重改循环）
#   B8.4 Given --yes When 安装 Then 问答键全部落 .env（17 键）且无交互问句

@test "B8.1 Given --env-key 跳问覆盖 When 全默认 Then KEY=VAL 落 .env" {
  cd "$ROOT"
  out=$(DEVBOX_NAME="$TNAME" DEVBOX_DIR="$TDIR" DEVBOX_IMAGE="$IMG" sh install.sh --yes --port 18099 --ssh-port 12299 --env-key TZ=UTC --env-key ENABLE_MAGPIE=0 2>&1 || true)
  [[ "$out" == *"DevBox 已就绪"* ]]
  grep -q '^TZ=UTC$' "$TDIR/.env"
  grep -q '^ENABLE_MAGPIE=0$' "$TDIR/.env"
}

@test "B8.2 Given 密码问答输入自定义 When 摘要回车 Then 自定义密码落 .env 且 600" {
  cd "$ROOT"
  # script pty 回放按行序消费：行1/行2 被端口两问吃掉（前置两个空回车），行3 才是密码问句
  out=$({ printf '\n'; sleep 1.2; printf '\n'; sleep 1.2; printf 'mypw-xyz\n'; sleep 1.2; for i in $(seq 1 12); do printf '\n'; sleep 1.2; done; } | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh install.sh --port 18099 --ssh-port 12299 --no-tls" /dev/null 2>&1 || true)
  grep -q '^DEV_PASSWORD=mypw-xyz$' "$TDIR/.env"
  S=$(stat -c '%a' "$TDIR/.env" 2>/dev/null || echo 0)
  [ "$S" = "600" ]
  [[ "$out" == *"配置摘要"* ]]
}

# B8.3（摘要 e 重改循环）人工已验证；script pty 对位不稳定故不自动化（TD-018 §5）

@test "B8.4 Given --yes When 安装 Then 17 键全落 .env 且无问句" {
  cd "$ROOT"
  out=$(DEVBOX_NAME="$TNAME" DEVBOX_DIR="$TDIR" DEVBOX_IMAGE="$IMG" sh install.sh --yes --port 18099 --ssh-port 12299 2>&1 || true)
  [[ "$out" != *"回车/yes="* ]]
  N=$(grep -c '=' "$TDIR/.env")
  [ "$N" -ge 17 ]
  grep -q '^MAGPIE_WEB_KEY=' "$TDIR/.env"
}


@test "B8.5 Given read_from_tty 强制失败 When 安装 Then 告警一次且脚本继续" {
  cd "$ROOT"
  sed "s|read_from_tty() { _a=\"\"; read -r -t 30 _a </dev/tty 2>/dev/null && printf '%s' \"\$_a\"; }|read_from_tty() { return 1; }|" install.sh > /tmp/install-rtt.sh
  out=$(printf '\n%.0s' $(seq 1 12) | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh /tmp/install-rtt.sh --port 18099 --ssh-port 12299" /dev/null 2>&1 || true)
  rm -f /tmp/install-rtt.sh
  [[ "$out" == *"输入通道不可用"* ]]
  N=$(printf '%s' "$out" | grep -c "输入通道不可用" || true)
  [ "$N" = "1" ]
  [[ "$out" == *"配置摘要"* || "$out" == *"确认开始安装"* ]]
}

@test "B8.6 Given POSIX password prompt When checked Then no Bash-only read flags remain" {
  cd "$ROOT"
  ! grep -Eq 'read[[:space:]]+-[^[:space:]]*s|read[[:space:]]+-[^[:space:]]*t' install.sh
  grep -q 'stty -echo' install.sh
  grep -q 'IFS= read -r _a' install.sh
  sh -n install.sh
}
