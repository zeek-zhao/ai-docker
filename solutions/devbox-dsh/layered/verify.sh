#!/usr/bin/env bash
# =============================================================================
# verify.sh —— devbox 层内容验证（IMG-LAYER-002 · 引擎 build 后门禁）
# 用法: verify.sh <layer> <tag>    探针任一失败 exit 1（不推滚动别名）
# =============================================================================
set -euo pipefail
LAYER="${1:?usage: verify.sh <layer> <tag>}"
TAG="${2:?usage: verify.sh <layer> <tag>}"
assert() { # assert <描述> <容器内命令>
  local d="$1" c="$2"
  # --entrypoint 覆盖上游 entrypoint ENTRYPOINT；-c 非 login（不加载上游 profile PATH，与 devbox-ssh verify 一致）
  if ! docker run --rm --entrypoint /bin/bash "${TAG}" -c "${c}" >/dev/null 2>&1; then
    echo "[verify][${LAYER}] ✗ ${d}"
    exit 1
  fi
  echo "[verify][${LAYER}] ✓ ${d}"
}
assert "DSH CLI 可执行"          'command -v dsh && dsh --version'
assert "DSH 版本记录"            'test -f /opt/devbox/dsh-version.env && test -f /opt/devbox/versions.json'
assert "DSH 插件骨架"            'test -d /etc/skel/.dsh/profiles/desktop && grep -q storeDir /etc/skel/.dsh/profiles/desktop/pnpm-workspace.yaml'
assert "钩子真身覆盖（60-dsh/50-magpie/70-tailscale 非桩）" \
  '! grep -qs "未随 devbox-ssh 基线部署" /usr/local/bin/entrypoint.d/60-dsh.sh && ! grep -qs "未随 devbox-ssh 基线部署" /usr/local/bin/entrypoint.d/50-magpie.sh && ! grep -qs "未随 devbox-ssh 基线部署" /usr/local/bin/entrypoint.d/70-tailscale.sh'
assert "90-smoke 覆盖版（全服务探测）" 'grep -q "8081:FileShare" /usr/local/bin/entrypoint.d/90-smoke.sh'
assert "上游 ssh 层边界保留"     'test -x /usr/local/bin/entrypoint.sh && test -f /usr/local/bin/auth-gate && test -f /etc/devbox/caddy/Caddyfile'
assert "服务面继承（caddy/ttyd）" 'command -v caddy && command -v ttyd && command -v filebrowser'
assert "语言工具链继承"          'test -d /opt/nvm && command -v go && command -v bun'
assert "compose/tests 覆盖（三容器 compose）" 'test -f /opt/devbox/compose.yaml && grep -q "devbox-dsh" /opt/devbox/compose.yaml && test -f /usr/local/share/devbox/tests/smoke.bats'
assert "versions.json 归属（devbox-dsh）" 'grep -q "\"image\": \"devbox-dsh\"" /opt/devbox/versions.json'
assert "DSH 专属工具" 'test -x /usr/local/bin/dsh-plugin-doctor.sh && test -f /usr/local/share/devbox/tools/runtime/e2e-browser.mjs'
echo "[verify][dsh] OK ${TAG}"
