#!/usr/bin/env bash
# verify.sh —— IMG-LAYER-001 构建后/拉取后内容验证（README §9 内容期口径）
# 用法: verify.sh <base|ssh> <image-tag>
# 逐条断言并打印标签化结果（CI 日志可直接定位失败项），任一失败 exit 1。
set -uo pipefail
if [ "${1:-}" = "all" ]; then
  # all：按 state/layers.json 的内容 tag 依次校验两层（供 CI 与本地一键调用）
  HERE="$(cd "$(dirname "$0")/.." && pwd)"
  STATE="${STATE:-${HERE}/state/layers.json}"
  [ -s "$STATE" ] || { echo "[verify][all] state 不存在：${STATE}"; exit 2; }
  REG_FULL="${REG_FULL:-ghcr.io/zeek-zhao}"; IMAGE="${IMAGE:-dvbox-ssh}"
  bh="$(jq -r .base_hash "$STATE")"; sh_="$(jq -r .ssh_hash "$STATE")"
  rc_all=0
  bash "$0" base "${REG_FULL}/${IMAGE}:base-${bh}" || rc_all=1
  bash "$0" ssh  "${REG_FULL}/${IMAGE}:ssh-${sh_}"  || rc_all=1
  exit "$rc_all"
fi
LAYER="${1:?usage: verify.sh <layer|all> <tag>}"; TAG="${2:?need tag}"
rc=0
check() { # check <描述> <sh 表达式> —— --entrypoint sh 覆盖镜像 ENTRYPOINT；timeout 防挂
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
  ssh)
    check "entrypoint 可执行"  'test -x /usr/local/bin/entrypoint.sh'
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
  *) echo "usage: verify.sh <base|ssh> <tag>"; exit 2 ;;
esac
if [ "${rc}" = "0" ]; then echo "[verify][${LAYER}] OK ${TAG}"; else echo "[verify][${LAYER}] FAIL ${TAG}"; fi
exit "${rc}"
