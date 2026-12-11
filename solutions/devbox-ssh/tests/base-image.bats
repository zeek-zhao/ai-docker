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

@test "base: filebrowser --version" {
  filebrowser --version >/dev/null 2>&1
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

@test "base: uv --version" {
  uv --version >/dev/null 2>&1
}

@test "base: python3 --version" {
  python3 --version >/dev/null 2>&1
}
