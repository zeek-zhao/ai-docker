#!/usr/bin/env bats
# =============================================================================
# local.bats —— develop/devbox/local 部署外壳用例（local-N，分支 local）
# 只做不依赖 docker 运行时的静态/规则校验；部署级验证见 docs 验收报告。
# =============================================================================

DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

@test "scripts 通过 bash -n" {
  bash -n "$DIR/scripts/detect-env.sh"
  bash -n "$DIR/scripts/start.sh"
}

@test "shellcheck error 级零告警" {
  if command -v shellcheck >/dev/null; then
    shellcheck --severity=error "$DIR/scripts/detect-env.sh" "$DIR/scripts/start.sh"
  else
    skip "shellcheck 未安装"
  fi
}

@test "脚本不修改 Caddyfile :8080 监听" {
  ! grep -rn 'config/caddy/Caddyfile\|config/vpn/Caddyfile' "$DIR/scripts/"
}

@test "compose.local.yml 保留强校验与只读语义" {
  grep -q '${WB_WORKSPACE_DIR:?' "$DIR/compose.local.yml"
  grep -q '${WB_HOST_BROWSE_DIR:?' "$DIR/compose.local.yml"
  grep -q '/home/dev/workbuddy:ro' "$DIR/compose.local.yml"
  grep -q ':8080"' "$DIR/compose.local.yml"
}

@test ".env.example 不含真实口令且端口为 9999" {
  ! grep -qE 'PASSWORD|TOKEN|SECRET' "$DIR/.env.example"
  grep -q '^WEB_PORT=9999$' "$DIR/.env.example"
  grep -q '^SSH_PORT=127.0.0.1:2222$' "$DIR/.env.example"
}

@test "detect-env: 默认 9999 且 PUBLIC_URL 用 LOCAL_WEB_PORT" {
  tmp="$(mktemp -d)"
  HOME_BAK="$HOME"
  HOME="$tmp"
  LOCAL_WEB_PORT=9999 bash "$DIR/scripts/detect-env.sh" >/dev/null
  grep -q '^WEB_PORT=9999$' "$DIR/.env"
  grep -q '^SSH_PORT=127.0.0.1:2222$' "$DIR/.env"
  grep -qE '^PUBLIC_URL=http://[0-9.]+:9999$' "$DIR/.env"
  grep -q '^WB_HOST_BROWSE_DIR=' "$DIR/.env"
  # 还原 .env 为模板语义（测试不污染工作树）
  git -C "$DIR" checkout -- .env 2>/dev/null || rm -f "$DIR/.env"
  HOME="$HOME_BAK"
  rm -rf "$tmp"
}
