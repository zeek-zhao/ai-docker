#!/usr/bin/env bats
# local 部署外壳契约测试（v10 D8/X2 补落：本地部署形态测试归属 develop/devbox/local/tests/）
# 定位：零网络、零 docker 依赖的静态契约；起容器联调请用 solutions/devbox/tests/run-tests.sh
ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"   # develop/devbox/local
REPO="$(cd "$ROOT/../../.." && pwd)"                           # 仓库根

@test "LC1 Given 三个脚本 When bash -n Then 全部语法通过" {
  for f in "$ROOT"/scripts/*.sh; do bash -n "$f"; done
}

@test "LC2 Given compose.local.yml 叠加主 compose When docker compose config Then 解析通过且无宿主根 / 挂载" {
  command -v docker >/dev/null 2>&1 || skip "无 docker"
  # compose.local.yml 是叠加文件（镜像取自主 compose），单独 config 会报 invalid project
  out=$(docker compose -f "$ROOT/../../../solutions/devbox/docker-compose.yml" -f "$ROOT/compose.local.yml" config 2>&1) || { echo "$out"; false; }
  ! grep -qE '^[[:space:]]*-[[:space:]]+/:' <(printf '%s\n' "$out")
}

@test "LC3 Given start.sh When checked Then 镜像取值可被 DEVBOX_IMAGE 覆盖且默认不带 digest 锁" {
  grep -q 'DEVBOX_IMAGE="${DEVBOX_IMAGE:-' "$ROOT/scripts/start.sh"
  ! grep -q 'DEVBOX_IMAGE="ghcr.io/zeek-zhao/devbox@sha256' "$ROOT/scripts/start.sh"
}

@test "LC4 Given 本地外壳 When checked Then 不含写死 devbox 主机名的强制默认（TS_HOSTNAME 留空=自动生成，v10）" {
  ! grep -qE 'TS_HOSTNAME=devbox([^-a-z0-9]|$)' "$ROOT/scripts/start.sh" "$ROOT/compose.local.yml" "$ROOT/README.md"
}
