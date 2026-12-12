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
  grep -q '${WEB_PORT:?WEB_PORT 必须显式指定}' "$DIR/compose.local.yml"   # v15：宿主/容器同端口直映
}

@test "deploy-state 是唯一配置源（v19 起）且不入库、.env 为生成物" {
  _state="$DIR/../../../solutions/devbox-ssh/deploy-state.yaml"
  [ -f "$_state" ]
  ! git -C "$DIR" ls-files --error-unmatch "$_state" >/dev/null 2>&1   # 凭证面不入库（硬约束）
  ! ls "$DIR/.env.example" 2>/dev/null                     # DL-010：模板已删除
  ! git -C "$DIR" ls-files -- "$DIR/.env" | grep -q .      # .env 生成物不入库
  ! grep -qE 'PASSWORD|ghp_' "$DIR/compose.local.yml"
}

@test "detect-env: deploy-state 渲染 .env（端口/SSH/PUBLIC_URL 与 state 一致；测试输出隔离）" {
  tmp="$(mktemp -d)"
  HOME_BAK="$HOME"
  HOME="$tmp"
  _state="$DIR/../../../solutions/devbox-ssh/deploy-state.yaml"
  _wp="$(awk '/^ports:/{f=1;next} f && /web:/{gsub("\"","",$2); print $2; exit}' "$_state")"
  DEVENV_OUT="$tmp/.env" bash "$DIR/scripts/detect-env.sh" >/dev/null
  grep -q "^WEB_PORT=$_wp\$" "$tmp/.env"
  grep -q '^SSH_PORT=' "$tmp/.env"
  grep -qE "^PUBLIC_URL=https?://[0-9.]+:$_wp\$" "$tmp/.env"
  grep -q '^ENABLE_TAILSCALE=' "$tmp/.env"
  grep -q '^WB_HOST_BROWSE_DIR=' "$tmp/.env"
  # v20-P1：渲染产物经 DEVENV_OUT 写 tmp——测试不再触碰/删除仓库 .env（生成物语义）
  HOME="$HOME_BAK"
  rm -rf "$tmp"
}
