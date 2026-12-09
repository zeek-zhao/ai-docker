#!/usr/bin/env bash
# verify.sh —— IMG-LAYER-001 构建后/拉取后内容验证（README §9 内容期口径）
# 用法: verify.sh <base|config|dsh> <image-tag>
# 逐条断言并打印标签化结果（CI 日志可直接定位失败项），任一失败 exit 1。
set -uo pipefail
LAYER="${1:?usage: verify.sh <layer> <tag>}"; TAG="${2:?need tag}"
rc=0
check() { # check <描述> <sh 表达式> —— --entrypoint sh 覆盖 dsh 层 ENTRYPOINT；timeout 防挂
  if timeout 120 docker run --rm --entrypoint sh "${TAG}" -c "$2" >/dev/null 2>&1; then
    echo "[verify][${LAYER}] ✓ $1"
  else
    echo "[verify][${LAYER}] ✗ $1"; rc=1
  fi
}

case "${LAYER}" in
  base)
    check "ttyd 可执行"        'test -x /usr/local/bin/ttyd'
    check "caddy 可执行"       'test -x /usr/local/bin/caddy'
    check "nvm 目录"           'test -d /opt/nvm'
    check "pytools 目录"       'test -d /opt/pytools'
    check "go 链接"            'test -x /usr/local/bin/go'
    check "vim 可执行"         'test -x /usr/bin/vim || test -x /usr/local/bin/vim'
    check "vimrc skel"         'test -f /etc/skel/.vimrc'
    check "无 dsh（分层边界）" 'test ! -e /usr/local/bin/dsh && test ! -e /opt/devbox/dsh-version.env'
    check "xray 可执行"        'test -x /usr/local/bin/xray'
    check "homepage 目录"      'test -d /opt/homepage'
    check "auth-gate 可执行"   'test -x /usr/local/bin/auth-gate'
    check "lazygit/dust/yq"    'test -x /usr/local/bin/lazygit && test -x /usr/local/bin/dust && test -x /usr/local/bin/yq'
    ;;
  config)
    check "entrypoint 可执行"  'test -x /usr/local/bin/entrypoint.sh'
    check "entrypoint.d 目录"  'test -d /usr/local/bin/entrypoint.d'
    check "gitconfig"          'test -f /etc/gitconfig'
    check "Caddyfile"          'test -f /etc/devbox/caddy/Caddyfile'
    check "manifest.yaml"      'test -f /opt/devbox/config/manifest.yaml'
    check "compose.yaml"       'test -f /opt/devbox/compose.yaml'
    check "tests 目录"         'test -d /usr/local/share/devbox/tests'
    check "render-config"      'test -x /usr/local/bin/render-config'
    check "tmuxs"              'test -x /usr/local/bin/tmuxs'
    check "skel settings.yaml" 'test -f /etc/skel/.dsh/settings.yaml'
    check "无 dsh（分层边界）" 'test ! -e /usr/local/bin/dsh'
    ;;
  dsh)
    check "dsh-version.env"    '. /opt/devbox/dsh-version.env && test -n "${DSH_VERSION}"'
    check "versions.json"      'test -f /opt/devbox/versions.json'
    check "skel desktop 档案"  'test -d /etc/skel/.dsh/profiles/desktop && ls /etc/skel/.dsh/profiles/desktop | grep -q .'
    check "dsh CLI"            'export NVM_DIR=/opt/nvm && . ${NVM_DIR}/nvm.sh && nvm use default >/dev/null && command -v dsh'
    ;;
  *) echo "usage: verify.sh <base|config|dsh> <tag>"; exit 2 ;;
esac
if [ "${rc}" = "0" ]; then echo "[verify][${LAYER}] OK ${TAG}"; else echo "[verify][${LAYER}] FAIL ${TAG}"; fi
exit "${rc}"
