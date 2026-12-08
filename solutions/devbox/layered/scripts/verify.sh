#!/usr/bin/env bash
# verify.sh —— IMG-LAYER-001 构建后/拉取后内容验证（README §9 内容期口径）
# 用法: verify.sh <base|config|dsh> <image-tag>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAYER="${1:?usage: verify.sh <layer> <tag>}"; TAG="${2:?need tag}"
vr() { docker run --rm "${TAG}" sh -c "$1"; }

case "${LAYER}" in
  base)
    # 不含 dsh；基础文件存在
    vr 'test -x /usr/local/bin/ttyd && test -x /usr/local/bin/caddy && test -d /opt/nvm \
        && test -d /opt/pytools && test -x /usr/local/bin/go && test -x /usr/local/bin/vim \
        && test ! -e /usr/local/bin/dsh && test ! -e /opt/devbox/dsh-version.env \
        && test -x /usr/local/bin/xray && test -d /opt/homepage' ;;
  config)
    # 关键配置/脚本/入口存在（抽样）
    vr 'test -x /usr/local/bin/entrypoint.sh && test -d /usr/local/bin/entrypoint.d \
        && test -f /etc/gitconfig && test -f /etc/devbox/caddy/Caddyfile \
        && test -f /opt/devbox/config/manifest.yaml && test -f /opt/devbox/compose.yaml \
        && test -d /usr/local/share/devbox/tests && test -x /usr/local/bin/render-config \
        && test -x /usr/local/bin/tmuxs && test -f /etc/skel/.dsh/settings.yaml \
        && test ! -e /usr/local/bin/dsh' ;;
  dsh)
    # dsh 版本与 CLI；skel 包含 @deepseek-ai 产物
    vr '. /opt/devbox/dsh-version.env && test -n "${DSH_VERSION}" \
        && test -f /opt/devbox/versions.json \
        && test -d /etc/skel/.dsh/profiles/desktop \
        && ls /etc/skel/.dsh/profiles/desktop | grep -q . \
        && export NVM_DIR=/opt/nvm && . ${NVM_DIR}/nvm.sh && nvm use default >/dev/null \
        && command -v dsh' ;;
  *) echo "usage: verify.sh <base|config|dsh> <tag>"; exit 2 ;;
esac
echo "[verify][${LAYER}] OK ${TAG}"
