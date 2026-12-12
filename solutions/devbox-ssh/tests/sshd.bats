#!/usr/bin/env bats
# =============================================================================
# sshd.bats —— 组件：OpenSSH server（SP-DVBOX-004 §5）
# 运行：tests/run-tests.sh <容器> sshd.bats（容器内 bats）
# 覆盖：:22 监听；版本横幅；dev 登录 shell=zsh；密码登录回环
# =============================================================================
setup() {
  DEV="${DEV_USER:-dev}"
  RUN=/run/devbox
  SUMMARY="${RUN}/SERVICES.md"
  DEV_PW="$(sed -n 's|^.*dev / \([^ （（]*\).*$|\1|p' "$SUMMARY" 2>/dev/null | head -1)"
}

@test "sshd: port 22 listening in container" {
  run timeout 3 bash -c 'exec 3<>/dev/tcp/127.0.0.1/22'
  [ "$status" -eq 0 ]
}

@test "sshd: version banner is OpenSSH" {
  run timeout 3 bash -c 'exec 3<>/dev/tcp/127.0.0.1/22; head -1 <&3'
  [ "$status" -eq 0 ]
  [[ "$output" == SSH-2.0-OpenSSH* ]]
}

@test "sshd: dev login shell is zsh" {
  run getent passwd "$DEV"
  [ "$status" -eq 0 ]
  [[ "$output" == */bin/zsh ]]
}

@test "sshd: dev password login works (loopback)" {
  [ -n "$DEV_PW" ] || skip "SERVICES.md 未解析到 dev 密码"
  command -v sshpass >/dev/null || skip "镜像内无 sshpass（CI 宿主侧覆盖）"
  run sshpass -p "$DEV_PW" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 "$DEV@127.0.0.1" 'echo ok'
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok"* ]]   # v20-AC：known_hosts 首连 Warning 行噪声容忍
}
