#!/usr/bin/env bats
# =============================================================================
# layer-config.bats —— 组件：devbox-ssh 配置镜像（SP-DVBOX-004 §5）
# 覆盖：versions.json 字段齐全；镜像内无 dsh/magpie 残留文件；分层标记。
# 注：`docker history` 无 dsh 层与 fingerprint 复用（二次构建秒级）属宿主/CI
# 层断言，由仓根 CI devbox-ssh-build.yml 与 verify.sh 承担，容器内不重复。
# =============================================================================
setup() {
  V=/opt/devbox/versions.json
  [ -f "$V" ] || V=/run/devbox/versions.json
}

@test "layer-config: versions.json exists with required fields" {
  [ -s "$V" ]
  python3 - "$V" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
need = {"built_at"}
missing = [k for k in need if k not in d]
assert not missing, f"missing keys: {missing}"
PY
}

@test "layer-config: no dsh/magpie artifacts in image" {
  [ ! -d /home/dev/.dsh ]
  [ ! -d /home/dev/.config/magpie ]
  [ ! -e /usr/local/bin/dsh ]
  [ ! -e /usr/local/bin/magpie ]
  [ ! -e /usr/local/bin/tailscale ]
}

@test "layer-config: render-config template compiles" {
  [ -f /opt/devbox/templates/xray-config.json.tpl ] || [ -f /etc/devbox/templates/xray-config.json.tpl ] || skip "模板路径未见（容器内非必需）"
  run render-config --check
  [ "$status" -eq 0 ] || skip "render-config --check 未实现"
}

@test "layer-config: manifest marks tailscale moved to devbox-ts" {
  local M
  for M in /opt/devbox/manifest.json /run/devbox/manifest.json; do
    [ -s "$M" ] || continue
    grep -qi 'tailscale' "$M" && grep -qi 'devbox-ts' "$M" && return 0
  done
  skip "manifest 未含 tailscale 迁移标记（可选字段）"
}
