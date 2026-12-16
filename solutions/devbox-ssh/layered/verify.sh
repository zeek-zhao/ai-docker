#!/usr/bin/env bash
# =============================================================================
# verify.sh —— devbox-ssh 分层内容验证（IMG-LAYER-002；引擎按 <层> <内容标签> 调用）
# 版本：v1.0 · 2026-12-10 · 维护人：zeek.zhao
# 逐条断言并打印标签化结果（CI 日志可直接定位失败项），任一失败 exit 1。
# =============================================================================
set -uo pipefail
LAYER="${1:?usage: verify.sh <core|toolchain|base|ssh|app> <tag>}"; TAG="${2:?need tag}"
rc=0
check() { # check <描述> <sh 表达式> —— --entrypoint sh 覆盖镜像 ENTRYPOINT；timeout 防挂
  if timeout 120 docker run --rm --entrypoint sh "${TAG}" -c "$2" >/dev/null 2>&1; then
    echo "[verify][${LAYER}] ✓ $1"
  else
    echo "[verify][${LAYER}] ✗ $1"; rc=1
  fi
}

case "${LAYER}" in
  core)
    check "git 可执行"         'test -x /usr/bin/git'
    check "jq/curl 可执行"     'test -x /usr/bin/jq && test -x /usr/bin/curl'
    check "C/C++ 工具链"       'test -x /usr/bin/gcc && test -x /usr/bin/make && test -x /usr/bin/cmake'
    check "python3 可执行"     'test -x /usr/bin/python3'
    check "zh_CN.UTF-8 locale" 'locale -a 2>/dev/null | grep -qi "zh_CN.utf8"'
    check "ca-certificates"    'test -d /etc/ssl/certs && test -x /usr/sbin/update-ca-certificates'
    check "分层边界：无 nvm"   'test ! -d /opt/nvm'
    check "分层边界：无 xray"  'test ! -e /usr/local/bin/xray'
    ;;
  toolchain)
    check "nvm 目录"           'test -d /opt/nvm'
    check "node 可用"          'test -x /usr/local/bin/node && node --version >/dev/null'
    check "go 链接"            'test -x /usr/local/bin/go && test -x /usr/local/bin/gofmt'
    check "bun 可执行"         'test -x /usr/local/bin/bun'
    check "bats 链接"          'test -x /usr/local/bin/bats'
    check "auth-gate 可执行"   'test -x /usr/local/bin/auth-gate'
    check "xray 可执行"        'test -x /usr/local/bin/xray'
    check "pytools 目录"       'test -d /opt/pytools'
    check "gopls/dlv 成品"     'test -x /usr/local/bin/gopls && test -x /usr/local/bin/dlv'
    check "分层边界：无 ttyd"  'test ! -e /usr/local/bin/ttyd'
    ;;
  base)
    check "ttyd 可执行"        'test -x /usr/local/bin/ttyd'
    check "caddy 可执行"       'test -x /usr/local/bin/caddy'
    check "filebrowser 可执行" 'test -x /usr/local/bin/filebrowser'
    check "vim 可执行（编译版）" 'test -x /usr/bin/vim || test -x /usr/local/bin/vim'
    check "vimrc skel"         'test -f /etc/skel/.vimrc'
    check "omz 目录"           'test -d /usr/share/oh-my-zsh'
    check "zshrc/tmux skel"    'test -f /etc/skel/.zshrc && test -f /etc/skel/.tmux.conf'
    check "homepage 目录"      'test -d /opt/homepage'
    check "lazygit/dust/yq"    'test -x /usr/local/bin/lazygit && test -x /usr/local/bin/dust && test -x /usr/local/bin/yq'
    check "浏览器依赖"         'test -x /usr/bin/google-chrome || test -x /usr/bin/chromium || test -e /opt/chrome-headless'
    check "pytools PATH 激活"  'test -d /opt/pytools/local/bin'
    check "分层边界：无 dsh"   'test ! -e /usr/local/bin/dsh && test ! -e /opt/devbox/dsh-version.env'
    check "分层边界：无 magpie" 'test ! -e /usr/local/bin/magpie'
    check "分层边界：无入口"   'test ! -e /usr/local/bin/entrypoint.sh'
    ;;
  ssh)
    check "entrypoint 可执行"  'test -x /usr/local/bin/entrypoint'
    check "entrypoint.d 目录"  'test -d /usr/local/bin/entrypoint.d'
    check "gitconfig"          'test -f /etc/gitconfig'
    check "Caddyfile"          'test -f /etc/devbox/caddy/Caddyfile'
    check "manifest.yaml"      'test -f /opt/devbox/config/manifest.yaml'
    check "compose.yaml"       'test -f /opt/devbox/compose.yaml'
    check "tests 目录"         'test -d /usr/local/share/devbox/tests'
    check "render-config"      'test -x /usr/local/bin/render-config'
    check "tmuxs"              'test -x /usr/local/bin/tmuxs'
    check "versions.json 组件边界" "python3 -c \"import json;d=json.load(open('/opt/devbox/versions.json'));assert d['components']['dsh']=='removed' and d['components']['magpie']=='removed'\""
    check "无 dsh（分层边界）" 'test ! -e /usr/local/bin/dsh && test ! -e /opt/devbox/dsh-version.env'
    check "无 magpie（分层边界）" 'test ! -e /usr/local/bin/magpie && test ! -e /opt/devbox/magpie-version.env'
    ;;
  app)
    check "entrypoint 可执行"  'test -x /usr/local/bin/entrypoint'
    check "entrypoint.d 目录"  'test -d /usr/local/bin/entrypoint.d'
    check "config 模板目录"    'test -f /usr/local/share/devbox/config/manifest.yaml'
    check "lib 目录"           'test -d /usr/local/share/devbox/lib'
    check "tools/v21 五件套"   'test -x /usr/local/share/devbox/tools/v21/init && test -x /usr/local/share/devbox/tools/v21/verify && test -x /usr/local/share/devbox/tools/v21/config-fetch && test -x /usr/local/share/devbox/tools/v21/config-push && test -x /usr/local/share/devbox/tools/v21/restore.sh'
    check "devbox-verify 链接" 'test -x /usr/local/bin/devbox-verify'
    check "devbox-init 链接"   'test -x /usr/local/bin/devbox-init'
    check "tests 目录"         'test -d /usr/local/share/devbox/tests'
    check "无 dsh（分层边界）" 'test ! -e /usr/local/bin/dsh && test ! -e /opt/devbox/dsh-version.env'
    check "无 magpie（分层边界）" 'test ! -e /usr/local/bin/magpie && test ! -e /opt/devbox/magpie-version.env'
    ;;
  *) echo "usage: verify.sh <core|toolchain|base|ssh|app> <tag>"; exit 2 ;;
esac
if [ "${rc}" = "0" ]; then echo "[verify][${LAYER}] OK ${TAG}"; else echo "[verify][${LAYER}] FAIL ${TAG}"; fi
exit "${rc}"
