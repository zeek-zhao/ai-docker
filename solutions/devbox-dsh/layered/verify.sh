#!/usr/bin/env bash
# =============================================================================
# verify.sh —— devbox-dsh 分层内容验证（IMG-LAYER-002；引擎按 <层> <内容标签> 调用）
# 层：tools（Chromium+playwright-core，E4 D1）→ dsh（DSH 应用差量）
# =============================================================================
set -euo pipefail
LAYER="${1:?usage: verify.sh <tools|dsh> <tag>}"; TAG="${2:?need tag}"
rc=0
check() { # check <描述> <容器内命令>
  if docker run --rm --entrypoint /bin/bash "${TAG}" -c "${2}" >/dev/null 2>&1; then
    echo "[verify][${LAYER}] ✓ $1"
  else
    echo "[verify][${LAYER}] ✗ $1"; rc=1
  fi
}

case "${LAYER}" in
  tools)
    check "Chrome 可执行（D1）"        'command -v google-chrome && google-chrome --version'
    check "playwright-core 烘焙（D1）" '[ -d /opt/e2e/node_modules/playwright-core ]'
    check "冒烟脚本在位（D1）"         'test -f /opt/e2e/smoke-browser.mjs'
    check "上游 ssh 层边界保留"        'test -x /usr/local/bin/entrypoint.sh && test -f /usr/local/bin/auth-gate && test -f /etc/devbox/caddy/Caddyfile'
    check "服务面继承（caddy/ttyd）"   'command -v caddy && command -v ttyd && command -v filebrowser'
    ;;
  dsh)
    check "DSH CLI 可执行"          'command -v dsh && dsh --version'
    check "tools 继承（D1）"        'command -v google-chrome && [ -d /opt/e2e/node_modules/playwright-core ]'
    check "e2e 脚本在位"            'test -f /usr/local/share/devbox/tools/runtime/e2e-browser.mjs'
    check "DSH 版本记录"            'test -f /opt/devbox/dsh-version.env && test -f /opt/devbox/versions.json'
    check "DSH 插件骨架"            'test -d /etc/skel/.dsh/profiles/desktop && grep -q storeDir /etc/skel/.dsh/profiles/desktop/pnpm-workspace.yaml'
    check "钩子真身覆盖（60-dsh/45-gw/70-tailscale 非桩）" \
      '! grep -qs "未随 devbox-ssh 基线部署" /usr/local/bin/entrypoint.d/60-dsh.sh && ! grep -qs "未随 devbox-ssh 基线部署" /usr/local/bin/entrypoint.d/45-gw.sh && ! grep -qs "未随 devbox-ssh 基线部署" /usr/local/bin/entrypoint.d/70-tailscale.sh'
    check "90-smoke 覆盖版（全服务探测）" 'grep -q "8081:FileShare" /usr/local/bin/entrypoint.d/90-smoke.sh'
    check "上游 ssh 层边界保留"     'test -x /usr/local/bin/entrypoint.sh && test -f /usr/local/bin/auth-gate && test -f /etc/devbox/caddy/Caddyfile'
    check "服务面继承（caddy/ttyd）" 'command -v caddy && command -v ttyd && command -v filebrowser'
    check "语言工具链继承"          'test -d /opt/nvm && command -v go && command -v bun'
    check "compose/tests 覆盖（两容器 compose）" 'test -f /opt/devbox/compose.yaml && grep -q "devbox-dsh" /opt/devbox/compose.yaml && test -f /usr/local/share/devbox/tests/smoke.bats'
    check "compose 无内嵌 magpie（D2）" '! grep -qs "^  magpie:" /opt/devbox/compose.yaml'
    check "gw 钩子在位（D2）"       'grep -q "_is_gw_mode" /usr/local/bin/entrypoint.d/45-gw.sh'
    check "versions.json 归属（devbox-dsh）" 'grep -q "\"image\": \"devbox-dsh\"" /opt/devbox/versions.json'
    ;;
  *)
    echo "[verify] 未知层：${LAYER}（期望 tools|dsh）" >&2; exit 1 ;;
esac

if [ "${rc}" = "0" ]; then echo "[verify][${LAYER}] OK ${TAG}"; else echo "[verify][${LAYER}] FAIL ${TAG}"; fi
exit "${rc}"
