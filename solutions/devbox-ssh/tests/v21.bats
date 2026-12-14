#!/usr/bin/env bats
# devbox-ssh v21 镜像内嵌最小验收集（M5）：config/Caddyfile/verify/入口语法
@test "v21-config: /etc/devbox/config.yaml 关键字段可解析" {

  [ -f /etc/devbox/config.yaml ] || skip "运行时配置未生成（CI 仅静态检查）"
  run yq eval '.identity.name' /etc/devbox/config.yaml
  [ "$status" -eq 0 ]
  run yq eval '.network.web_port' /etc/devbox/config.yaml
  [ "$status" -eq 0 ] && [ -n "$output" ]
  run yq eval '.auth.users | length' /etc/devbox/config.yaml
  [ "$output" -ge 1 ]
}
@test "v21-caddy: /etc/devbox/caddy/Caddyfile 校验通过（含 tls 指令）" {
  [ -f /etc/devbox/caddy/Caddyfile ] || skip "运行时渲染产物（CI 仅静态检查）"
  [ -f /etc/devbox/caddy/Caddyfile ]
  run caddy validate --config /etc/devbox/caddy/Caddyfile --adapter caddyfile
  [ "$status" -eq 0 ]
  grep -q 'tls /var/lib/devbox/tls' /etc/devbox/caddy/Caddyfile
}
@test "v21-verify: 分服务自检 FAIL=0" {
  [ -f /run/devbox/verify.log ] || skip "运行时自检产物（CI 仅静态检查）"
  run bash -c '/usr/local/share/devbox/tools/v21/verify 3>&1 >/dev/null 2>/dev/null; true; grep -c "^\[verify\] FAIL" /run/devbox/verify.log 2>/dev/null || echo 0'
  [ "$output" = "0" ]
}
@test "v21-entrypoint: 入口与分段脚本语法全通过" {
  [ -f /usr/local/bin/entrypoint ] || skip "镜像内路径（宿主抽查无此文件，容器矩阵内跑）"
  bash -n /usr/local/bin/entrypoint   # 镜像内入口无 .sh 后缀
  for f in /usr/local/bin/entrypoint.d/*.sh; do bash -n "$f"; done
}
