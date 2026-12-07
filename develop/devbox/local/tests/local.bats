#!/usr/bin/env bats
# =============================================================================
# local.bats —— develop/devbox/local 部署外壳用例（local-N，分支 local）
# 只做不依赖 docker 运行时的静态/规则校验；部署级验证见 docs 验收报告。
# DL-010：ENV 手工配置废弃 → 唯一配置源 config.yaml，.env 为生成物。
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

@test "config.yaml 是唯一配置源且不含真实口令" {
  [ -f "$DIR/config.yaml" ]
  ! grep -qE 'PASSWORD|TOKEN|SECRET|ghp_' "$DIR/config.yaml"
  ! ls "$DIR/.env.example" 2>/dev/null   # DL-010：模板已删除
}

@test "detect-env: config.yaml 渲染 .env（默认 8000/回环 SSH/动态 PUBLIC_URL）" {
  tmp="$(mktemp -d)"
  HOME_BAK="$HOME"
  HOME="$tmp"
  LOCAL_WEB_PORT=8000 bash "$DIR/scripts/detect-env.sh" >/dev/null
  grep -q '^WEB_PORT=8000$' "$DIR/.env"
  grep -q '^SSH_PORT=127.0.0.1:2222$' "$DIR/.env"
  grep -qE '^PUBLIC_URL=http://[0-9.]+:8000$' "$DIR/.env"
  grep -q '^ENABLE_TAILSCALE=' "$DIR/.env"
  grep -q '^WB_HOST_BROWSE_DIR=' "$DIR/.env"
  # 还原 .env 为生成物语义（测试不污染工作树）
  git -C "$DIR" checkout -- .env 2>/dev/null || rm -f "$DIR/.env"
  HOME="$HOME_BAK"
  rm -rf "$tmp"
}
