#!/usr/bin/env bash
# =============================================================================
# verify.sh —— devbox-gw 层内容验证（IMG-LAYER-002 · 引擎 build 后门禁）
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
assert "tailscale 可执行"        'command -v tailscale && tailscale version'
assert "tailscaled 可执行"       'command -v tailscaled'
assert "ts-serve 配置在镜像"     'test -f /opt/devbox/ts/config/ts-serve.json'
assert "sidecar 入口在镜像"      'test -x /usr/local/bin/ts-entrypoint.sh'
assert "ts-cleanup 工具在镜像"   'test -x /usr/local/share/devbox/tools/runtime/ts-cleanup.sh'
assert "上游 ssh 层边界保留"     'test -x /usr/local/bin/entrypoint.sh && test -f /usr/local/bin/auth-gate'
assert "上游检测钩子继承"        'test -f /usr/local/bin/entrypoint.d/70-tailscale.sh'
assert "gw 双模式入口在镜像（GW-2）"     'test -x /usr/local/bin/gw-entrypoint.sh'
assert "supervisord 可执行（GW-2 托管）" 'command -v supervisord'
assert "envsubst 可执行（GW-2 渲染）"    'command -v envsubst'
assert "gw-render 在镜像（GW-1 契约）"  'test -x /opt/devbox/gw/bin/gw-render.sh'
assert "gw-reload 在镜像（GW-1 契约）"  'test -x /opt/devbox/gw/bin/gw-reload.sh'
assert "supervisord 编排模板在镜像"      'test -f /opt/devbox/gw/supervisord.conf.tmpl'
assert "caddy 可执行（上游层继承，托管对象）" 'command -v caddy'
echo "[verify][${LAYER}] OK ${TAG}"
