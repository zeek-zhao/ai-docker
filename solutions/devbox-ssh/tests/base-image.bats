#!/usr/bin/env bats
# =============================================================================
# base-image.bats —— 组件：devbox-ssh-base 工具链（SP-DVBOX-004 §5）
# 覆盖：caddy/ttyd/filebrowser/xray/zsh/git/tmux/uv/python 各 --version 可执行
# 注：config 层 FROM base（sha256 引用），base 安装的二进制在 ssh 镜像内同文件系统。
# =============================================================================
@test "base: caddy --version" {
  caddy version >/dev/null 2>&1
}

@test "base: ttyd --version" {
  ttyd --version >/dev/null 2>&1
}

@test "base: filebrowser version（v2 为子命令形态）" {
  filebrowser version >/dev/null 2>&1 || filebrowser --version >/dev/null 2>&1
}

@test "base: xray version" {
  /usr/local/bin/xray version >/dev/null 2>&1
}

@test "base: zsh present and is default-capable shell" {
  [ -x /bin/zsh ]
  zsh -c 'echo ok' >/dev/null 2>&1
}

@test "base: git --version" {
  git --version >/dev/null 2>&1
}

@test "base: tmux --version" {
  tmux -V >/dev/null 2>&1
}

@test "base: uv 不属于 ssh 基座层（v20 归属上层方案）" {
  # v20 分层后 uv 随上层方案（devbox-dsh）交付，ssh 基座镜像不再强制携带；
  # 上层镜像的 uv 校验归各方案自身测试。此处仅记录分层边界。
  skip "分层边界：uv 由上层方案交付"
}

@test "base: python3 --version" {
  python3 --version >/dev/null 2>&1
}
