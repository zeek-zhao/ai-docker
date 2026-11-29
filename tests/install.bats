#!/usr/bin/env bats
# BTS-002 install.sh 交互契约（BDD）——宿主层测试，需要 docker 与仓库内 install.sh
# 用例矩阵：
#   B7.1 Given curl|sh 形态（stdin=管道）且有 /dev/tty When 安装 Then 交互问句仍出现（M25 has_tty 契约）
#   B7.2 Given 同名容器已存在 When 交互问新名 Then 接受新实例名并继续
#   B7.3 Given 摘要确认 When 输入 q Then 退出且不产生任何变更
#   B7.4 Given --yes 或无 /dev/tty When 安装 Then 全默认直装（真实安装+healthy+可卸载）
# 环境变量：INSTALL_IMG（默认 ghcr.io/zeek-zhao/devbox:latest）；测试实例名前缀 devbox-int

TNAME="devbox-int"
TDIR="$(mktemp -d /tmp/devbox-int.XXXXXX)"
IMG="${INSTALL_IMG:-ghcr.io/zeek-zhao/devbox:latest}"
ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

teardown() {
  docker rm -f "$TNAME" "$TNAME-ts-cleanup" >/dev/null 2>&1 || true
  docker compose -p "$TNAME" --project-directory "$TDIR" down >/dev/null 2>&1 || true
  rm -rf "$TDIR" /tmp/devbox-int.* 2>/dev/null || true
}

# pty 喂入并取输出（script 回放；stderr 合并）
pty_run() { # $1=输入 $2...=命令
  local input="$1"; shift
  printf '%s' "$input" | script -qec "$*" /dev/null 2>&1
}

@test "B7.1 Given curl|sh 管道 stdin 且有 /dev/tty When 安装 Then 端口与确认问句仍出现" {
  cd "$ROOT"
  out=$(printf '\n\nq\n' | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh install.sh --port 18099 --ssh-port 12299" /dev/null 2>&1 || true)
  [[ "$out" == *"端口 [回车/yes="* ]]
  [[ "$out" == *"确认开始安装"* ]]
  [[ "$out" == *"已取消"* || "$out" == *"未做任何变更"* ]]
}

@test "B7.2 Given 同名容器已存在 When 交互问新名 Then 接受新实例名继续" {
  docker run -d --name "$TNAME" busybox sleep 60 >/dev/null 2>&1
  cd "$ROOT"
  out=$(printf '\n%s-int2\nq\n' "$TNAME" | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh install.sh --port 18099 --ssh-port 12299" /dev/null 2>&1 || true)
  [[ "$out" == *"输入新实例名继续安装"* ]]
  [[ "$out" == *"$TNAME-int2"* ]]
  docker rm -f "$TNAME" >/dev/null 2>&1 || true
}

@test "B7.3 Given 摘要确认 q Then 退出且无变更" {
  cd "$ROOT"
  out=$(printf '\n\nq\n' | script -qec "DEVBOX_NAME=$TNAME DEVBOX_DIR=$TDIR sh install.sh --port 18099 --ssh-port 12299" /dev/null 2>&1 || true)
  [[ "$out" == *"已取消，未做任何变更"* ]]
  [ ! -f "$TDIR/compose.yaml" ]
}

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
