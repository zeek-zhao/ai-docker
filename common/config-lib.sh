#!/usr/bin/env bash
# =============================================================================
# config-lib.sh —— magpie-gw 配置统一读取库（v20-P2 配置一份化）
#
# 唯一配置源：deploy/config.yaml（软链入口）
#   物理文件两份（用户批示 2026-12-13）：
#     deploy/remote-config.yaml —— 备份仓快照落位（fetch-config.sh 写入并软链）
#     deploy/local-config.yaml  —— install 交互生成（同 schema）
#   消费方（deploy-up/gen-help/verify）只认 deploy/config.yaml。
#
# schema：快照 v4 服务清单式 + deploy 段（部署参数扩展，见 make-backup.sh 模板注释）。
#   meta(host/generated/generator/lan_ip/web_port) / access / services /
#   ports / credentials / tailscale(node_name/ts_ipv4) /
#   deploy(authkey/ts_api_key/http_proxy/https_proxy/images.{magpie,caddy,npm_registry}/
#         magpie.{providers,console,redact})
#
# 全库 bash/awk 实现，零外部依赖（PyYAML 非必需）。
# =============================================================================
# cfg_dir：配置目录定位。显式 MAGPIE_GW_WORK 优先（v20-P4：WORK 根即配置根）；旧 MAGPIE_GW_LOCALDIR 兼容（容器内 kit 用）；否则按本库
# 自身位置推导（仓顶层 common/ → ../solutions/magpie-gw/deploy），**不依赖调用方 cwd**
#（教训：deploy-up.sh 会 cd 到 deploy/ 再 source，相对 'deploy' 会解析成 deploy/deploy）。
cfg_dir(){
  if [ -n "${MAGPIE_GW_WORK:-}" ]; then printf '%s' "$MAGPIE_GW_WORK"; return 0; fi
  if [ -n "${MAGPIE_GW_LOCALDIR:-}" ]; then printf '%s' "$MAGPIE_GW_LOCALDIR"; return 0; fi
  local lib
  lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [ -d "$lib/../deploy" ] && [ -d "$lib/../tools" ]; then printf '%s' "$lib/../deploy"; return 0; fi
  # ↑ 部署目录形态（kit 把 common/ 与 deploy/、tools/ 复制到部署根；双条件防仓根误判）
  printf '%s' "$lib/../solutions/magpie-gw/deploy"
  # ↑ 仓内形态（common/ 在仓根）
}

# cfg_resolve → 按优先级解析出实际可读的配置文件路径；都没有则 return 1
cfg_resolve(){
  # MAGPIE_GW_WORK 优先（v20-P4：WORK 口径唯一源；kit 外宿主调用必传）
  if [ -n "${MAGPIE_GW_WORK:-}" ] && [ -f "$MAGPIE_GW_WORK/config.yaml" ]; then
    printf '%s' "$MAGPIE_GW_WORK/config.yaml"; return 0
  fi
  local d f
  d=$(cfg_dir)
  for f in "$d/config.yaml" "$d/local-config.yaml" "$d/remote-config.yaml"; do
    [ -f "$f" ] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

# cfg_link <remote|local> → 建软链 deploy/config.yaml → <x>-config.yaml
cfg_link(){
  local which="$1" d f
  d=$(cfg_dir)
  case "$which" in
    remote) f=remote-config.yaml ;;
    local)  f=local-config.yaml ;;
    *) echo "cfg_link: 参数须为 remote|local" >&2; return 1 ;;
  esac
  [ -f "$d/$f" ] || { echo "cfg_link: $d/$f 不存在" >&2; return 1; }
  ln -sfn "$f" "$d/config.yaml"
}

# cfg_lookup <file> <dot.path> —— awk 缩进解析任意层级键（内部实现）
_cfg_lookup(){
  local f="$1" p="$2"
  awk -v path="$p" '
    BEGIN{ n=split(path,K,".") }
    {
      raw=$0
      # 行内注释剥除（保守：# 前须有空白）
      sub(/[ \t]+#.*$/, "", raw)
      if (raw !~ /:/) next
      match(raw, /^[ \t]*/)
      ind = RLENGTH
      body = substr(raw, ind+1)
      # 列表项不参与键查找
      if (body ~ /^-/) next
      key = body; sub(/:.*/, "", key)
      gsub(/^[ \t]+|[ \t]+$/, "", key)
      lvl = int(ind/2) + 1
      # 上层路径必须已匹配
      ok = 1
      for (i=1; i<lvl; i++) if (!matched[i]) { ok=0; break }
      if (!ok) { delete matched[lvl]; next }
      if (key == K[lvl]) {
        if (lvl == n) {
          val = body
          sub(/^[^:]*:[ \t]*/, "", val)
          # 剥引号与残留注释
          gsub(/^[ \t]+/, "", val)
          sub(/[ \t]+$/, "", val)
          gsub(/^"/, "", val); gsub(/"$/, "", val)
          gsub(/^'\''/, "", val); gsub(/'\''$/, "", val)
          print val
          exit
        }
        matched[lvl] = 1
      } else {
        delete matched[lvl]
      }
    }
  ' "$f"
}

# cfg_get '<a.b.c>' ['<fallback.path>' ...] —— 多路径依次尝试（键迁移兼容），全空则 return 1
cfg_get(){
  local f; f=$(cfg_resolve) || return 1
  local p out
  for p in "$@"; do
    out=$(_cfg_lookup "$f" "$p")
    [ -n "$out" ] && { printf '%s' "$out"; return 0; }
  done
  return 1
}

# cfg_set <dot.path> <value> —— 就地写值（python3+yaml 优先；失败打印手工指引）
cfg_set(){
  local p="$1" val="$2" f _e
  f=$(cfg_resolve) || { echo "cfg_set: 无配置文件可写" >&2; return 1; }
  if python3 - "$f" "$p" "$val" <<'PY' 2>/tmp/cfgset-err.$$; then

import sys, yaml
path, dotted, value = sys.argv[1], sys.argv[2], sys.argv[3]
doc = yaml.safe_load(open(path)) or {}
cur = doc
keys = dotted.split('.')
for k in keys[:-1]:
    cur = cur.setdefault(k, {})
cur[keys[-1]] = value
yaml.safe_dump(doc, open(path, 'w'), allow_unicode=True, sort_keys=False, default_flow_style=False)
PY
    return 0
  fi
  _e="$(head -c 300 /tmp/cfgset-err.$$ 2>/dev/null)"; rm -f /tmp/cfgset-err.$$ 2>/dev/null
  # v20-P4.2k：无 python3/PyYAML 时降级 sed 就地写（仅支持 a.b 两段键；失败才报手工指引）
  local sec key
  sec="${p%%.*}"; key="${p#*.}"
  if [ "$sec" != "$p" ] && grep -q "^${sec}:" "$f"; then
    if grep -qE "^  ${key}:" "$f"; then
      sed -i "s|^  ${key}:.*|  ${key}: \"${val}\"|" "$f" && return 0
    elif sed -i "/^${sec}:/a\  ${key}: \"${val}\"" "$f" && grep -qE "^  ${key}:" "$f"; then
      return 0
    fi
  fi
  echo "cfg_set: python3+PyYAML 不可用${_e:+（$$_e）}，且 sed 降级未成功——请手工把 $p 设置为 $val（文件 $f）" >&2
  return 1
}

# cfg_ensure_link —— 兼容层：无软链但有旧部署事实源（gw-state.yaml）时自动迁移生成
#   local-config.yaml（键迁移：tailscale.authkey→deploy.authkey 等）并软链。
cfg_migrate_legacy(){
  local d f legacy
  d=$(cfg_dir)
  f="$d/config.yaml"
  if [ -e "$f" ]; then return 0; fi              # 软链/文件已在
  # 旧态探测：deploy/ 下排除已知白名单后的首个 .yaml（旧 STATE 文件名不定，按排除法识别）
  legacy=""
  for cand in "$d"/*; do
    [ -f "$cand" ] || continue
    case "$(basename "$cand")" in
      config.yaml|config.yaml.*|local-config.yaml|remote-config.yaml|backup-latest-local.yaml|config-from-backup.yaml|*.example|*.sh|*.local|*.env|*.log|*.html|*.crt|*.key|generated) continue ;;
    esac
    # 内容嗅探：确认是旧 STATE（含 meta: 与 gateway_key 键），而非随手存放的其他文件
    grep -q '^meta:' "$cand" 2>/dev/null && grep -q 'gateway_key' "$cand" 2>/dev/null || continue
    legacy="$cand"; break
  done
  [ -n "$legacy" ] || return 1                  # 无旧态，交给调用方处理
  if python3 - "$legacy" "$d/local-config.yaml" <<'PY' 2>/dev/null; then
import sys, yaml
src, dst = sys.argv[1], sys.argv[2]
doc = yaml.safe_load(open(src)) or {}
out = {}
m = doc.get('meta', {})
out['meta'] = {'host': m.get('host',''), 'generated': m.get('generated',''),
               'generator': 'migrated-from-gw-state', 'lan_ip': m.get('lan',''),
               'web_port': m.get('web_port', 8000)}
ts = doc.get('tailscale', {})
out['access'] = {'ts_ipv4': (doc.get('access') or {}).get('ts_ipv4','') or ts.get('ts_ipv4',''), 'ts_name': 'https://' + ts.get('node_name',''),
                 'lan': '', 'scheme': 'https-only', 'cert': 'caddy-internal-ca'}
out['services'] = doc.get('services', [])
ports = doc.get('ports', {})
out['ports'] = ports or {'https_lan': 8000, 'https_ts': 443, 'gateway_raw': 3425, 'panel_raw': 3430}
cred = doc.get('credentials', {})
out['credentials'] = {k: cred.get(k, '') for k in
    ('web_key','gateway_key_deploy','gateway_key_usage','gateway_key_dev','help_user','help_password')}
out['tailscale'] = {'node_name': ts.get('node_name',''), 'ts_ipv4': (doc.get('access') or {}).get('ts_ipv4','') or ts.get('ts_ipv4','')}
mg = doc.get('magpie', {})
imgs = doc.get('images', {})
out['deploy'] = {
    'authkey': ts.get('authkey', ''), 'ts_api_key': ts.get('api_key', ''),
    'http_proxy': imgs.get('http_proxy', ''), 'https_proxy': imgs.get('https_proxy', ''),
    'images': {'magpie': imgs.get('magpie_image', ''), 'caddy': imgs.get('caddy_image', ''),
               'npm_registry': imgs.get('npm_registry', '')},
    'magpie': {'providers': mg.get('providers', ''), 'console': mg.get('console', '1'),
               'redact': mg.get('redact', '1')},
}
yaml.safe_dump(out, open(dst, 'w'), allow_unicode=True, sort_keys=False, default_flow_style=False)
PY
    mv -f "$d/local-config.yaml" "$f" 2>/dev/null || true   # v20-P4：单一 config.yaml（不再 local/remote 分身+软链）
    echo "[cfg] 已从旧部署清单迁移生成 $f"
    return 0
  fi
  # ── awk 回落：逐键提取旧 STATE（两级结构），模板化输出新 schema（零 PyYAML 依赖）──
  _gv(){ _cfg_lookup "$legacy" "$1" 2>/dev/null || true; }
  local _host="$(_gv meta.host)" _lan="$(_gv meta.lan)" _port="$(_gv meta.web_port)"
  local _node="$(_gv tailscale.node_name)" _ak="$(_gv tailscale.authkey)" _api="$(_gv tailscale.api_key)"
  local _tsip="$(_gv access.ts_ipv4)"
  local _wk="$(_gv credentials.web_key)" _gd="$(_gv credentials.gateway_key_deploy)" _gu="$(_gv credentials.gateway_key_usage)" _gdv="$(_gv credentials.gateway_key_dev)"
  local _hu="$(_gv credentials.help_user)" _hp="$(_gv credentials.help_password)"
  local _prov="$(_gv magpie.providers)" _con="$(_gv magpie.console)" _red="$(_gv magpie.redact)"
  local _im="$(_gv images.magpie_image)" _ic="$(_gv images.caddy_image)" _nr="$(_gv images.npm_registry)" _px="$(_gv images.http_proxy)"
  _port="${_port:-8000}"; _con="${_con:-1}"; _red="${_red:-1}"; _hu="${_hu:-help}"
  local _lanacc=""
  [ -n "$_lan" ] && _lanacc="https://${_lan}:${_port}"
  { cat <<YEOF
# 唯一配置源（由旧部署清单自动迁移生成：config-lib.sh cfg_migrate_legacy awk 路径）
meta:
  host: ${_host}
  generated: "$(date '+%F')"
  generator: migrated-from-gw-state
  lan_ip: ${_lan}
  web_port: ${_port}
access:
  ts_ipv4: ${_tsip}
  ts_name: https://${_node}
  lan: ${_lanacc}
  scheme: https-only
  cert: caddy-internal-ca
YEOF
    awk '/^services:/{f=1} f' "$legacy" 2>/dev/null || printf 'services: []\n'
    cat <<YEOF
ports:
  https_lan: ${_port}
  https_ts: 443
  gateway_raw: 3425
  panel_raw: 3430
credentials:
  web_key: "${_wk}"
  gateway_key_deploy: "${_gd}"
  gateway_key_usage: "${_gu}"
  gateway_key_dev: "${_gdv}"
  help_user: "${_hu}"
  help_password: "${_hp}"
tailscale:
  node_name: ${_node}
  ts_ipv4: ${_tsip}
usage:
  panel: "浏览器打开任一 access 地址 → 输入 web_key"
  backup: "tools/make-backup.sh（跑一次生成完整服务清单并推备份仓）"
deploy:
  authkey: "${_ak}"
  ts_api_key: "${_api}"
  http_proxy: "${_px}"
  https_proxy: "${_px}"
  images:
    magpie: ${_im}
    caddy: ${_ic}
    npm_registry: ${_nr}
  magpie:
    providers: "${_prov}"
    console: "${_con}"
    redact: "${_red}"
YEOF
  } > "$d/local-config.yaml"
  chmod 600 "$d/local-config.yaml" 2>/dev/null || true
  mv -f "$d/local-config.yaml" "$f" 2>/dev/null || true        # v20-P4：单一 config.yaml
  echo "[cfg] 已从旧部署清单迁移生成 $f（awk 零依赖路径）"
  return 0
}

# ── detect_host_work：宿主 WORK 三级探测（v20-P4.2g 下沉共用）────────────────
#   kit 容器内的 /work/** 对宿主 dockerd 不可见（bind 源按宿主视角解析）。
#   ① MAGPIE_HOST_WORK / HOST_WORK env 显式优先 → ② docker.sock 按 ancestor 反查
#   本容器挂载源（唯一实例时可靠）→ ③ mountinfo root 字段兜底（跨挂载点时可能缺前缀）。
#   输出：宿主绝对路径（stdout）；非 0 = 探测失败。调用方自行 export。
#   注意：容器 HOSTNAME=/etc/hostname 均为宿主名（daemon 特殊配置），inspect "$HOSTNAME" 会 404。
detect_host_work(){
  local img="${KIT_IMAGE:-ghcr.io/zeek-zhao/deploy-suite:kit}" _hw=""
  # ① 显式 env 优先：MAGPIE_HOST_WORK（旧口径）→ HOST_WORK（v27 T-S1 套件口径）
  for _hw in "${MAGPIE_HOST_WORK:-}" "${HOST_WORK:-}"; do
    if [ -n "$_hw" ]; then printf '%s\n' "$_hw"; return 0; fi
  done
  if [ -S /var/run/docker.sock ] && command -v docker >/dev/null 2>&1; then
    _hw="$(docker ps -q --filter ancestor="$img" 2>/dev/null | head -1 \
          | xargs -r docker inspect --format '{{range .Mounts}}{{if eq .Destination "/work"}}{{.Source}}{{end}}{{end}}' 2>/dev/null | head -1)" || _hw=""
    if [ -n "$_hw" ]; then printf '%s\n' "$_hw"; return 0; fi
  fi
  if [ -r /proc/self/mountinfo ]; then
    _hw="$(grep ' /work ' /proc/self/mountinfo | awk '{print $4}' | grep '^/' | head -1)"
    if [ -n "$_hw" ]; then printf '%s\n' "$_hw"; return 0; fi
  fi
  return 1
}

# ── kit_autowire：kit 容器裸跑自适配（v20-P4.2i 统一入口，验收 D5 根治）──────
#   deploy-up/verify-gw/quality-check/make-backup/install 五入口头部统一调用。
#   自动：WORK 定位（/work/config.yaml）、GEN_DIR、宿主 UID/GID（bind 挂载下
#   stat /work 即宿主属主，验收 D4 实证 root 产物会让宿主拒绝覆盖）、宿主 WORK。
#   输出走 stderr（不打染工具 stdout 断言）。幂等：已设 env 不覆盖。
kit_autowire(){
  if [ -f /work/config.yaml ] && [ -z "${MAGPIE_GW_WORK:-}" ]; then
    export MAGPIE_GW_WORK=/work
    export MAGPIE_GEN_DIR="${MAGPIE_GEN_DIR:-/work/generated}"
    [ -n "${MAGPIE_UID:-}" ] || export MAGPIE_UID="$(stat -c %u /work 2>/dev/null || echo 1000)"
    [ -n "${MAGPIE_GID:-}" ] || export MAGPIE_GID="$(stat -c %g /work 2>/dev/null || echo 1000)"
    echo "[env] 裸跑自适配：WORK=/work GEN=$MAGPIE_GEN_DIR UID=$MAGPIE_UID GID=$MAGPIE_GID" >&2
  fi
  if [ -n "${MAGPIE_GW_WORK:-}" ] && [ -z "${MAGPIE_HOST_WORK:-}" ] \
     && { [ -f /kit/deploy/deploy-up.sh ] || [ -f /kit/tools/verify-gw.sh ] \
          || [ -f /kit/common/deploy/install.sh ]; }; then
    if _hw="$(detect_host_work 2>/dev/null)"; then export MAGPIE_HOST_WORK="$_hw" HOST_WORK="$_hw"; fi
  fi
  return 0
}
