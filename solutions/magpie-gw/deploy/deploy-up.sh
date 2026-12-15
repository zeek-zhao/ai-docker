#!/usr/bin/env bash
# =============================================================================
# 【v23 废弃标注 2026-12-15】v23 两容器形态废弃本文件，网关由 devbox-gw 镜像承担
# （决议 D5，docs/tasks/网关化设计决议-20261215.md）：本脚本为旧三容器编排
# （docker-compose.yml + Caddyfile 渲染 + 证书/help 物料）的渲染器与启动器；
# 目标态走 installer-lib 一键部署（deploy/questions.yaml + templates/*.tmpl）。
# 历史保留不删除，GW-6 真机切换验收后统一清理。
# =============================================================================
# =============================================================================
# deploy-up.sh —— magpie-gw 部署渲染器+启动器（v3 · 2026-12-13 · v20-P2 配置一份化）
# 职责：deploy/config.yaml（唯一配置源，软链 → remote|local-config.yaml）→ compose env 渲染
#       → docker compose up（compose 文件在方案目录根：../docker-compose.yml）
# 变更（v3）：
#   ① 配置一份化：STATE(gw-state.yaml) 退役，改读 deploy/config.yaml（cfg_resolve 多级回落）；
#      旧 gw-state.yaml 存在时自动迁移生成 local-config.yaml 并软链（config-lib.cfg_migrate_legacy）。
#   ② 缺失显式报错：config 无文件 → 明确 FATAL 指引（修复 .214「line 16 读缺失文件」神秘报错）。
#   ③ SKIP_UP=1：仅渲染 env/证书/帮助页等物料即退出（供 CI/冷启动干跑），不执行 compose。
#   ④ 横幅 TS FQDN bug：${_tsfqdn} 此前只在 Caddyfile 渲染分支赋值 → 现在横幅处无条件兜底探测。
#   ⑤ /help 页与备份下载解耦：本脚本不再调 fetch-config（gen-help 只读本地 config.yaml）。
# 硬校验：TS 节点名必须 magpie-ts；GATEWAY_KEY/WEB_KEY 非空（authkey 可空=无 TS 模式）
# 用法：./deploy-up.sh [compose 参数...]（默认 up -d）；SKIP_UP=1 ./deploy-up.sh 仅渲染
# =============================================================================
set -euo pipefail
# v20-P4.2h：ERR trap——set -e 静默塌陷的永久根治（用户机实证：卡在配置源打印后无声退出）。
# 任何命令失败立即打印 文件/行号/函数链/rc 再退出，排障从「猜」变「看行号」。
trap_err_report(){ echo "[WARN] $0 第 ${BASH_LINENO[0]:-?} 行命令失败 rc=$?（函数: ${FUNCNAME[1]:-main}；set +e 区仅记录不退出）" >&2; }
trap 'trap_err_report' ERR
cd "$(dirname "$0")"
GW_ROOT="$(cd .. && pwd)"          # 方案目录根（cwd=deploy/ 时 ../ 即方案根）
# common 库定位（按优先级探测，避免 source 报错噪音）：
#   ① 仓内方案目录：方案根/../../common（仓库顶层 common）
#   ② kit 部署工作区：deploy/../common（WORK 根，install.sh 拷贝落位）
#   ③ kit 部署工作区变体：deploy/common
# 教训（e2e 实证）：deploy/ 的 ../.. 会越过 WORK 根跳到宿主上级，找不到库。
_cfg_lib=""
for _cand in "$GW_ROOT/../../common/config-lib.sh" "$(pwd)/../common/config-lib.sh" "$(pwd)/common/config-lib.sh"; do
  [ -f "$_cand" ] && { _cfg_lib="$_cand"; break; }
done
[ -n "$_cfg_lib" ] || { echo "[FATAL] 找不到 common/config-lib.sh（仓内或部署工作区均未命中）" >&2; exit 1; }
# shellcheck disable=SC1090
source "$_cfg_lib"

# ── ⓪ kit 裸跑自适配（v20-P4.2g：横幅日常运维命令不带 env 也可用）───────────
#   教训（用户机实证）：直接跑 /kit/deploy/deploy-up.sh 时容器内不知道 /work
#   对应宿主哪里 → cfg_resolve FATAL。install.sh 的三级探测下沉到
#   common/config-lib.sh 的 detect_host_work()，此处与 install 共用。
kit_autowire   # v20-P4.2i：统一自适配（WORK/GEN_DIR/宿主 UID/宿主 WORK），实现见 config-lib

# ── ① 配置解析（一份化）──────────────────────────────────────────────────────
# config.yaml 缺失 → 尝试旧态迁移 → 仍缺失则显式 FATAL（永不进入「读不存在文件」路径）
if ! cfg_migrate_legacy; then
  if ! cfg_resolve >/dev/null; then
    cat >&2 <<'EOF'
[FATAL] 缺少 deploy/config.yaml（唯一配置源）。
  两种来源任选其一：
    A) 备份数据（推荐，换机/重装）：bash tools/ops/fetch-config.sh   （需要备份仓 token）
    B) 全新生成：              docker run -it --rm -v ${MAGPIE_GW_WORK:-~/.magpie-gw}:/work \
         ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest bash /kit/installer/install.sh
EOF
    exit 2
  fi
fi
CONF="$(cfg_resolve)"
echo "[cfg] 配置源: $CONF"

# ── 键读取适配层（新 schema 优先，旧键回落；全走 cfg_get，读不到为空不炸）────
sget(){ # <section> <key> → <value>（等价旧 state_get2 <key> <section>）
  strip_q "$(cfg_get "$1.$2" 2>/dev/null || true)"
}
# 两段兼容读取：新键优先，旧键回落（迁移期双读）
sg2(){ # <key> <new_section> <old_section>
  local v
  v="$(strip_q "$(cfg_get "$2.$1" 2>/dev/null || true)")"
  [ -n "$v" ] || v="$(strip_q "$(cfg_get "$3.$1" 2>/dev/null || true)")"
  printf '%s' "$v"
}
strip_q() { local v="$1"; v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"; echo "$v"; }

# ── TLS 万能证书（SAN=全部入口名；无通配避免 on-demand permission 限制）──────
export MAGPIE_GEN_DIR="${MAGPIE_GEN_DIR:-$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]:-$0}")")" && pwd)/generated}"   # v20-P4：generated 归 WORK 根（镜像内调用方传 $WORK/generated）；export 供 compose 插值（cert 挂载）
CERT_DIR="$MAGPIE_GEN_DIR"
export HELP_MOUNT="${MAGPIE_GEN_DIR%/}/help.html"   # gen-help 产物名 help.html（compose 挂载为 /srv/help/index.html）
export HELP_REPORT_MOUNT="${MAGPIE_GEN_DIR%/}/quality-report.html"   # 质检报告（deploy-up 收尾生成；compose 挂载）   # v20-P4：help 页挂载源（compose ${HELP_MOUNT:?} 必填，export 传入 compose）
mkdir -p "$CERT_DIR"
if [ ! -s "$CERT_DIR/wildcard.crt" ] || [ ! -s "$CERT_DIR/wildcard.key" ]; then
  rm -f "$CERT_DIR/openssl-err.log" "$CERT_DIR/wildcard.crt" "$CERT_DIR/wildcard.key" 2>/dev/null || true
  _lan="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"   # busybox hostname 无 -I：rc!=0 纯噪音，兜底在下
  [ -n "${_lan:-}" ] || _lan="$(ip -4 addr show scope global 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1 || true)"
  # FQDN/TS-IP 探测：优先 magpie-gw-ts 容器（独立 TS 节点）；devbox ts-hosts 共享 netns 遗留路径次之
  _tsip="$(docker exec magpie-gw-ts tailscale ip -4 2>/dev/null | head -1 || true)"
  _fq="$(docker exec magpie-gw-ts tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*"\(.*\)"$/\1/' | sed 's/\.$//' || true)"
  [ -n "$_fq" ] || _fq="$(awk '$1 !~ /^100\./{print $1; exit}' /run/devbox/dsh/ts-hosts 2>/dev/null || true)"
  [ -n "$_fq" ] || _fq="$(sget tailscale node_name 2>/dev/null || echo magpie-ts)"   # v20-P4⑤：兜底=配置节点名（短域名 SAN），不再写死旧宿主名
  _san_ip_extra=""
  [ -n "${_tsip:-}" ] && _san_ip_extra=",IP:${_tsip}"
  echo "[cert] lan=${_lan:-none} fq=${_fq} ts_ip=${_tsip:-none}"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 \
    -keyout "$CERT_DIR/wildcard.key" -out "$CERT_DIR/wildcard.crt" \
    -days 825 -nodes -subj "/CN=magpie-gw" \
    -addext "subjectAltName=DNS:magpie-ts,DNS:localhost,DNS:${_fq},IP:${_lan:-127.0.0.1}${_san_ip_extra},IP:127.0.0.1" 2>&1 \
    || { echo "[FATAL] 生成 TLS 证书失败（openssl），错误见上方输出" >&2
                  echo "  常见原因: generated/ 内有 root 属主残留 → 归权命令（用自有 kit 镜像，root 身份执行）："
         echo "    docker run --rm -v ${MAGPIE_GW_WORK:-~/.magpie-gw}:/work ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest sh -c \"chown -R 1000:1000 /work && chmod -R a+rwX /work\"" >&2
         exit 1; }
  chmod 600 "$CERT_DIR/wildcard.key" 2>/dev/null || true
  echo "TLS_CERT=fresh（SAN: magpie-ts/localhost/${_fq}/${_lan}/${_tsip:-待TS就绪刷新}/127.0.0.1）"
else
  echo "TLS_CERT=reuse"
fi

ENVF=$(mktemp /tmp/magpie-gw-env.XXXXXX); trap 'rm -f "$ENVF"' EXIT
{
  echo "TS_NODE_NAME=$(sget tailscale node_name)"
  # 键迁移：authkey/api_key 新家在 deploy 段，回落 tailscale 段（旧文件兼容）
  echo "TS_AUTHKEY=$(strip_q "$(cfg_get deploy.authkey tailscale.authkey 2>/dev/null || true)")"
  echo "TS_API_KEY=$(strip_q "$(cfg_get deploy.ts_api_key tailscale.api_key 2>/dev/null || true)")"   # 方案三：Admin API（固定名保障）
  # 三把网关 Key（v3 · 2026-12-10 批示）：deploy=部署测试 usage=正常使用 dev=开发
  GK_D="$(sg2 gateway_key_deploy credentials magpie)"
  GK_U="$(sg2 gateway_key_usage credentials magpie)"
  GK_V="$(sg2 gateway_key_dev credentials magpie)"
  echo "MAGPIE_GATEWAY_KEY=${GK_U}"          # 主 Key（magpie 网关/远端 DSH 种入）
  echo "CADDY_GATEWAY_KEYS=${GK_D}|${GK_U}|${GK_V}"   # Caddy 入口任一命中即放行
  echo "MAGPIE_WEB_KEY=$(sg2 web_key credentials magpie)"
  echo "MAGPIE_PROVIDERS=$(strip_q "$(cfg_get deploy.magpie.providers magpie.providers 2>/dev/null || true)")"
  _console="$(strip_q "$(cfg_get deploy.magpie.console magpie.console 2>/dev/null || true)")"; [ -n "$_console" ] || _console=1
  echo "MAGPIE_CONSOLE_AUTO=$_console"
  echo "MAGPIE_REDACT=$(strip_q "$(cfg_get deploy.magpie.redact magpie.redact 2>/dev/null || true)")"
  echo "DEBUG_LAN_PORTS=$(sget meta debug_lan_ports)"
  # images/proxy：新家 deploy.images.* 与 deploy.http_proxy；旧 images.* 段回落
  for pair in "MAGPIE_IMAGE:deploy.images.magpie:magpie_image" \
              "CADDY_IMAGE:deploy.images.caddy:caddy_image" \
              "NPM_REGISTRY:deploy.images.npm_registry:npm_registry" \
              "HTTP_PROXY:deploy.http_proxy:http_proxy" \
              "HTTPS_PROXY:deploy.https_proxy:https_proxy"; do
    outk="${pair%%:*}"; rest="${pair#*:}"; newp="${rest%%:*}"; oldk="${rest##*:}"
    v="$(strip_q "$(cfg_get "$newp" "images.$oldk" 2>/dev/null || true)")"
    [ -n "$v" ] && echo "$outk=$v"
  done
  # 备份仓 token（2026-12-10 批示②：注入 magpie 容器，gh CLI 直接可用）
  [ -f backup.env ] && grep -E '^GH_TOKEN=' backup.env >> "$ENVF" || true
  # /help 密码门（v20-P3 · 唯一源=config.yaml credentials.help_password）：
  #   优先级：deploy/config.yaml（软链入口，含 remote/local 两来源） > deploy/backup-latest-local.yaml
  #   均缺失 → 生成本地随机密码并落 deploy/help-password.local（WARN 提示跑 make-backup.sh 固化）
  # v20-P4⑥：密码唯一落点=config.yaml credentials.help_password（宿主不再出现 .local 文件）
  HELP_PW="$(strip_q "$(cfg_get credentials.help_password 2>/dev/null || true)")"
  case "$HELP_PW" in ""|见*) HELP_PW="" ;; esac   # 「见 xxx」指引文本视为未设置
  if [ -z "$HELP_PW" ]; then
    HELP_PW="$(openssl rand -hex 8 2>/dev/null || (cat /proc/sys/kernel/random/uuid | tr -d '-' | cut -c1-16))"
    if cfg_set credentials.help_password "$HELP_PW" 2>/dev/null; then
      echo "[WARN] 配置缺 credentials.help_password → 已生成并写回 config.yaml（建议跑 make-backup.sh 固化到备份仓）" >&2
    else
      echo "[FATAL] 配置缺 credentials.help_password 且自动写回失败（PyYAML 不可用）——请手工在 config.yaml credentials 段补 help_password" >&2
      exit 1
    fi
  fi
  echo "HELP_USER=$(sg2 help_user credentials magpie)" >> "$ENVF"  # v20-P3 方案二：账号进唯一源（bcrypt 复用本地 caddy 镜像）
  # bcrypt 每次哈希带随机 salt：同一密码每次算出的 hash 都不同 → env 变化 → caddy 无谓 Recreate。
  # 因此 hash 必须缓存：密码与缓存一致时复用旧 hash，密码真正变化时才重算。
  # v20-P4⑥：bcrypt hash 缓存进 config.yaml deploy.help_hash_bcrypt（密码不变→hash 复用→caddy 不无谓 Recreate）
  CACHED_HASH="$(strip_q "$(cfg_get deploy.help_hash_bcrypt 2>/dev/null || true)")"
  CACHED_PW="$(strip_q "$(cfg_get credentials.help_password 2>/dev/null || true)")"
  if [ -n "$CACHED_HASH" ] && [ "$CACHED_PW" = "$HELP_PW" ]; then
    HELP_HASH="$CACHED_HASH"
  else
    HELP_HASH="$(docker run --rm -i "${CADDY_IMAGE:-ghcr.io/zeek-zhao/caddy:2}" caddy hash-password --plaintext "$HELP_PW" 2>/dev/null)" \
      || { echo "[FATAL] caddy hash-password 失败（镜像不可用？）" >&2; exit 1; }
    cfg_set deploy.help_hash_bcrypt "$HELP_HASH" 2>/dev/null || { _e="$(cfg_set deploy.help_hash_bcrypt "$HELP_HASH" 2>&1 >/dev/null | head -2)"; echo "[WARN] hash 缓存写回 config.yaml 失败（不影响正确性，原因如下）\n${_e:-原因未捕获：检查 $MAGPIE_GW_WORK/config.yaml 权限/属主}" >&2; }
  fi
  echo "HELP_HASH=$(printf '%s' "$HELP_HASH" | sed 's/\$/\$\$/g')" >> "$ENVF"   # compose env-file 会插值 $VAR → bcrypt 的 $2a$14$ 必须转义为 $$
  # 面板可信任 Host（v20-P2）：magpie 拒绝陌生 Host 头（IP 直连 401 根因）→
  # 面板反代固定 Host=完整 MagicDNS FQDN（唯一配置源 access.lan 剥 scheme；缺失时探测现网）
  PANEL_HOST=""
  _cfl="$(cfg_resolve 2>/dev/null || true)"
  if [ -n "$_cfl" ] && [ -f "$_cfl" ]; then
    PANEL_HOST="$(awk '/^access:/{f=1;next} /^[^[:space:]]/{f=0} f&&/^[[:space:]]+lan:/{v=$2; gsub(/https?:\/\//,"",v); sub(/[[:space:]]*#.*$/,"",v); gsub(/"/,"",v); print v; exit}' "$_cfl")"
  fi
  [ -n "$PANEL_HOST" ] || PANEL_HOST="$(sget tailscale node_name).$(docker exec magpie-gw-ts tailscale status --json 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin).get('MagicDNSSuffix',''))" 2>/dev/null || echo local)"
  echo "PANEL_HOST=$PANEL_HOST" >> "$ENVF"
  # 复查③④：Caddyfile 占位 env（default_sni / FQDN 通配后缀）
  LAN_IP="$(ip route get 1.1.1.1 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}')"
  [ -n "${LAN_IP:-}" ] || LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
  echo "LAN_IP=$LAN_IP" >> "$ENVF"
  TS_DNS_SUFFIX="$(docker exec magpie-gw-ts tailscale status --json 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin).get('MagicDNSSuffix','') or '')" 2>/dev/null || true)"
  echo "TS_DNS_SUFFIX=$TS_DNS_SUFFIX" >> "$ENVF"
} > "$ENVF"

# ── 硬校验 ─────────────────────────────────────────────────────────────────
NODE="$(grep '^TS_NODE_NAME=' "$ENVF" | cut -d= -f2-)"
[[ "$NODE" == magpie-ts* ]] || { echo "[FATAL] TS 节点名须以 magpie-ts 开头（当前：$NODE）" >&2; exit 1; }
# 批示：authkey 可空（备份仓还原路径无 authkey）→ TS 容器跳过，仅面板/网关/帮助页
TS_AUTHKEY_V="$(grep '^TS_AUTHKEY=' "$ENVF" | cut -d= -f2- || true)"
if [ -z "$TS_AUTHKEY_V" ]; then echo "[ts] 配置无 authkey → 跳过 Tailscale（仅面板/网关/帮助页）；补 deploy.authkey 后重跑即可恢复 TS 入口"; fi
for K in MAGPIE_GATEWAY_KEY MAGPIE_WEB_KEY CADDY_GATEWAY_KEYS; do
  V="$(grep "^$K=" "$ENVF" | cut -d= -f2-)"
  [ -n "$V" ] || { echo "[FATAL] $K 为空（deploy/config.yaml credentials 必填）" >&2; exit 1; }
done

# ── ③ SKIP_UP：物料渲染完成即退出（CI/冷启动干跑；不执行 compose）────────────
if [ "${SKIP_UP:-0}" = "1" ]; then
  echo "[skip-up] 物料就绪（env/证书/帮助页渲染完成），按批示跳过 compose up。"
  exit 0
fi

# ── Caddyfile 占位符渲染（kit 一键部署：TS 身份动态，模板不得硬编码）────────────
#   {{LAN_IP}}  ← meta.lan_ip；{{TS_IPV4}}/{{TS_HOST}} ← tailscale 实际值
#   首次部署 ts 未起时先单独拉起 ts 取 IP，再渲染并整体 up；SKIP_UP 时永不走容器路径
CF="../caddy/Caddyfile"   # 脚本自身 cd 到 deploy/；Caddyfile 在方案根 caddy/（相对须带 ..，实测缺陷⑪）
# v20-P4.2：CF_OUT 产出无条件化（有占位→渲染；无占位→原样复制）——MAGPIE_CADDYFILE 必须恒有值，
# 否则 compose 挂载源回落相对路径，kit docker.sock 部署下 dockerd 会把容器内路径当宿主目录建出来而崩溃。
_gen_dir="${MAGPIE_GEN_DIR:-../generated}"; mkdir -p "$_gen_dir"
CF_OUT="$_gen_dir/Caddyfile"; CF_OUT="$(cd "$(dirname "$CF_OUT")" && pwd)/$(basename "$CF_OUT")"
export MAGPIE_CADDYFILE="$CF_OUT"
if grep -q '{{TS_IPV4}}' "$CF" 2>/dev/null; then
  LAN_IP="$(sget meta lan_ip)"
  CF_ABS="$(cd .. && pwd)/docker-compose.yml"
  if [ -n "$TS_AUTHKEY_V" ] && [ "${SKIP_UP:-0}" != "1" ]; then
  docker compose -p "${COMPOSE_PROJECT:-magpie-gw}" --project-directory "${MAGPIE_HOST_WORK:-.}" -f "$CF_ABS" --env-file "$ENVF" up -d magpie-ts >/dev/null 2>&1
  for i in 1 2 3 4 5 6 7 8 9 10; do
    TIP="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale ip -4 2>/dev/null | head -1)"
    [ -n "$TIP" ] && break; sleep 3
  done
  [ -n "${TIP:-}" ] || { echo "[FATAL] tailscale 未就绪，无法渲染 {{TS_IPV4}}" >&2; exit 1; }
  else   # 无 authkey（或 SKIP_UP）：TS 段回落配置静态值，渲染不依赖容器
    TIP="$(sget access ts_ipv4)"; TIP="${TIP#https://}"; TIP="${TIP%%/*}"
    [ -n "$TIP" ] || TIP="$(sget tailscale ts_ipv4)"; TIP="${TIP#https://}"; TIP="${TIP%%/*}"
    THOST="$(sget access ts_name)"; THOST="${THOST#https://}"; THOST="${THOST%%/*}"
    [ -n "$THOST" ] || THOST="$(sget tailscale node_name)"
    _tsfqdn="$(strip_q "$(cfg_get access.ts_name tailscale.ts_fqdn 2>/dev/null || true)")"; _tsfqdn="${_tsfqdn#https://}"; _tsfqdn="${_tsfqdn%%/*}"
    echo "[render] 无 authkey/SKIP_UP：TS 段用配置静态值 ip=${TIP:-none} host=${THOST:-none}"
  fi
  # 缺陷⑯：OS hostname≠TS 机器名（重名自动加 -1）——以 tailscale status 的 DNSName 为准
  THOST="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*"\(.*\)"$/\1/' | sed 's/\.$//' | awk -F. '{print $1}')" || true
  [ -n "$THOST" ] || THOST="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" hostname 2>/dev/null || echo magpie-ts)" || true
  _tsfqdn="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*"\(.*\)"$/\1/' | sed 's/\.$//')" || true
  [ -n "${_tsfqdn:-}" ] || _tsfqdn="${THOST}.ts.net"
  echo "[ts] 实际机器名=${THOST} FQDN=${_tsfqdn}（如需固定名字请到 admin → Machines 删除旧节点后重跑）"
  sed -e "s|{{LAN_IP}}|${LAN_IP}|g" -e "s|{{TS_IPV4}}|${TIP}|g" -e "s|{{TS_HOST}}|${THOST}|g" "$CF" > "$CF_OUT" \
    || { echo "[render][WARN] Caddyfile 产物覆盖失败（容器 root 产物？），沿用现有产物" >&2; }
  echo "[render] Caddyfile: LAN=${LAN_IP} TS=${TIP} host=${THOST} → $CF_OUT"
else
  cp "$CF" "$CF_OUT"   # 无占位（已渲染过的镜像内模板）：原样复制仍走宿主可见产物路径
  echo "[render] Caddyfile 无占位，原样外化 → $CF_OUT"
fi
# v20-P4.2d：glue 入口目录复制到 generated/magpie（容器形态 IO，宿主化转换在 compose 调用前统一做）——
# kit 场景镜像内 /kit/magpie 对宿主 dockerd 不可见，bind 源必须落 WORK 产物区
if [ -d "$GW_ROOT/magpie" ]; then
  mkdir -p "${MAGPIE_GEN_DIR%/}/magpie"
  cp -f "$GW_ROOT"/magpie/* "${MAGPIE_GEN_DIR%/}/magpie/" 2>/dev/null || true
fi

# ── /help 静态页生成（v3 ⑤：只读本地 config.yaml，与备份下载彻底解耦）──────────
_gen_dir="${MAGPIE_GEN_DIR:-../generated}"; mkdir -p "$_gen_dir"
_help_is_placeholder=0
if [ ! -s "${_gen_dir%/}/index.html" ] || grep -q "帮助页尚未生成" "${_gen_dir%/}/index.html" 2>/dev/null; then
  _help_is_placeholder=1
fi
if [ -f "$GW_ROOT/tools/runtime/gen-help.sh" ] && cfg_resolve >/dev/null 2>&1; then
  if _gh_out="$(bash "$GW_ROOT/tools/runtime/gen-help.sh" 2>&1)"; then
    _help_is_placeholder=0
  else
    echo "[help][WARN] gen-help 失败（下方输出）——继续用占位页" >&2
    printf '%s\n' "$_gh_out" | tail -3 >&2
  fi
fi
if [ "$_help_is_placeholder" = 1 ]; then
  printf '<!DOCTYPE html><html lang="zh"><meta charset="utf-8"><title>magpie-gw</title><body><h1>magpie-gw</h1><p>帮助页尚未生成：config.yaml 就绪后在宿主执行 tools/runtime/gen-help.sh，再重建 caddy 容器（bash deploy/deploy-up.sh up -d --force-recreate caddy）。</p></body></html>\n' > "${MAGPIE_GEN_DIR%/}/index.html"
  echo "[help] 帮助页未生成，已落占位页" >&2
else
  echo "[help] help.html 已生成/刷新"
  # bind 单文件 inode 钉死：栈已在跑时须 recreate caddy 才能吃到新页
  docker ps --format '{{.Names}}' 2>/dev/null | grep -qx 'magpie-gw-caddy' && \
    docker compose -p "${COMPOSE_PROJECT:-magpie-gw}" --project-directory "${MAGPIE_HOST_WORK:-.}" -f "$GW_ROOT/docker-compose.yml" up -d --force-recreate magpie-gw-caddy >/dev/null 2>&1 || true
fi

# ── 镜像更新检测（v20-P4.5：本地已有 stable 时对比 registry digest，有更新提示拉取）──
MAGPIE_STABLE_IMG="ghcr.io/zeek-zhao/magpie:stable"; SKIP_PULL=0
if docker image inspect "$MAGPIE_STABLE_IMG" >/dev/null 2>&1 && [ -t 0 ]; then
  _local="$(docker image inspect "$MAGPIE_STABLE_IMG" --format '{{index .RepoDigests 0}}' 2>/dev/null | cut -d@ -f2)"
  _remote="$(docker manifest inspect -v "$MAGPIE_STABLE_IMG" 2>/dev/null | grep -m1 '"digest"' | sed 's/.*"digest": *"//;s/".*//')"
  if [ -n "$_local" ] && [ -n "$_remote" ] && [ "$_local" != "$_remote" ]; then
    printf '[image] 检测到镜像更新（本地 %s… ≠ registry %s…）\n' "${_local:7:16}" "${_remote:7:16}" >&2
    printf '[image] 是否拉取新版？[y/N] ' >&2; read -r _ans || _ans=n
    case "$_ans" in y|Y|yes|YES) docker pull -q "$MAGPIE_STABLE_IMG" >/dev/null 2>&1 && echo "[image] 已拉取新版" || echo "[WARN] 拉取失败，沿用本地版" >&2;; *) SKIP_PULL=1; echo "[image] 沿用本地版（本次不拉取）" >&2;; esac
  fi
fi

# ── magpie 运行时镜像（v20-P3：magpie:stable 唯一规范名；gw 一体镜像下线）────
if [ "$SKIP_PULL" = 1 ]; then
  echo "[image] 按选择沿用本地 stable"
elif ! docker pull -q "ghcr.io/zeek-zhao/magpie:stable" >/dev/null 2>&1; then
  echo "[image] registry 不可达 → 本地兜底构建 magpie:local"
  MIMG="$(grep '^MAGPIE_IMAGE=' "$ENVF" | cut -d= -f2- || true)"; MIMG="${MIMG:-ghcr.io/zeek-zhao/magpie:stable}"
  GN="${GIT_USER_NAME:-zeek.zhao}"; GE="${GIT_USER_EMAIL:-zeek.zhao/zeek.zhao@foxmail.com}"
  printf 'FROM %s\nUSER root\nARG GN\nARG GE\nRUN set -eux; if command -v apk >/dev/null 2>&1; then apk add --no-cache git ca-certificates; else apt-get update -qq && apt-get install -y -qq --no-install-recommends git ca-certificates && rm -rf /var/lib/apt/lists/*; fi && git config --system user.name "${GN}" && git config --system user.email "${GE}"\n' "$MIMG" \
    | docker build --build-arg GN="${GN}" --build-arg GE="${GE}" -t magpie:local - >/dev/null 2>&1 \
    && echo "MAGPIE_RUNTIME_IMAGE=magpie:local" >> "$ENVF" \
    && echo "[build] magpie:local（git 身份网关 ${GN}）" \
    || echo "[WARN] 本地兜底构建失败（离线且无镜像缓存，容器将无法启动）"
else
  echo "[image] ghcr.io/zeek-zhao/magpie:stable 已就绪"
fi

# ── 方案三：TS 固定名保障（占用即删重建；幂等）────────────────────────────
TS_NODE_NAME="$(sget tailscale node_name)"
TS_API_KEY="$(strip_q "$(cfg_get deploy.ts_api_key tailscale.api_key 2>/dev/null || true)")"
if [ -n "$TS_API_KEY" ] && ! [[ "$TS_API_KEY" == *CHANGE-ME* ]] && docker ps --format '{{.Names}}' | grep -q '^magpie-gw-ts$' && ! docker exec magpie-gw-ts tailscale ip -4 2>/dev/null | grep -q '^100\.'; then   # v20-P4.4 守卫：ts 已注册(有 100.x IP)时整段跳过——防止误删当前活节点（213 实证）
  export TS_API_KEY TS_AUTHKEY="$TS_AUTHKEY_V"
  if bash "$GW_ROOT/tools/tailscale/scripts/create-node.sh" --name "$TS_NODE_NAME" --container magpie-gw-ts; then
    echo "[ts] 固定名保障完成：$TS_NODE_NAME"
  else
    echo "[WARN] TS 固定名保障失败（维持现名；检查 api_key/reusable authkey 后重跑 deploy-up.sh）"
  fi
fi

# ── 启动 + 启动后幂等 seed ─────────────────────────────────────────────────
cd ..   # compose 文件在方案目录根
# v20-P4.2：docker.sock（kit）部署时 bind 源必须是宿主视角路径——容器内 /work/** 对宿主 dockerd
# 不可见（会被当目录自动创建→"not a directory"）。compose 调用前把挂载 env 统一转宿主形态；
# IO 此前已全部完成，此后不再引用容器形态路径。
if [ -n "${MAGPIE_HOST_WORK:-}" ]; then
  _hp(){ case "$1" in /work/*) printf '%s%s' "${MAGPIE_HOST_WORK%/}" "${1#/work}";; *) printf '%s' "$1";; esac; }
  export MAGPIE_GEN_DIR="$(_hp "$MAGPIE_GEN_DIR")"
  export HELP_MOUNT="$(_hp "$HELP_MOUNT")"
  export HELP_REPORT_MOUNT="$(_hp "$HELP_REPORT_MOUNT")"
  export MAGPIE_CADDYFILE="$(_hp "${MAGPIE_CADDYFILE:-}")"
  export MAGPIE_GLUE_MOUNT="$(_hp "${MAGPIE_GEN_DIR%/}/magpie")"   # ①中已复制到 generated/magpie；此处仅做宿主路径转换
  echo "[host] compose 挂载源已宿主化：GEN=$MAGPIE_GEN_DIR CADDY=$MAGPIE_CADDYFILE HELP=$HELP_MOUNT"
fi
# 镜像内无 /data 时命名卷首次创建默认 root 属主 → 容器循环重启；首启前确保卷存在并归权
# v20-P4.5（方案B）：卷已存在也做属主增量修正——仅属主不符才 chown -R（防大卷慢卡）
_WANT_UID="${MAGPIE_UID:-1000}"; _WANT_GID="${MAGPIE_GID:-${MAGPIE_UID:-1000}}"
for VOLV in magpie-gw-data magpie-gw-config; do
  VGOL="${COMPOSE_PROJECT:-magpie-gw}_${VOLV}"
  docker volume inspect "$VGOL" >/dev/null 2>&1 || docker volume create "$VGOL" >/dev/null
  _cur="$(docker run --rm -v "$VGOL:/d" "${INIT_IMAGE:-alpine:3.20}" stat -c '%u:%g' /d 2>/dev/null || echo '')"
  if [ -n "$_cur" ] && [ "$_cur" = "${_WANT_UID}:${_WANT_GID}" ]; then
    echo "[vol] ${VGOL} 属主已正确（${_cur}），跳过 chown"
  else
    docker run --rm -v "$VGOL:/d" "${INIT_IMAGE:-alpine:3.20}" \
      sh -c "chown -R '${_WANT_UID}:${_WANT_GID}' /d 2>/dev/null || chown -R ${_WANT_UID}:${_WANT_GID} /d" && \
      echo "[vol] ${VGOL} 属主修正 ${_cur:-未知} → ${_WANT_UID}:${_WANT_GID}" || \
      echo "[WARN] 卷属主修正失败（${VGOL}）；仍 Permission denied 时用方案C：down -v 后重装（config.yaml 凭据无损）" >&2
  fi
done
# 无参数时默认 up -d（不能用 ${@:-up -d}：空 $@ 时默认值并成单个词，docker 收到 "compose up -d" 整体报 unknown docker command）
if [ "$#" -eq 0 ]; then
  if [ -n "$TS_AUTHKEY_V" ]; then set -- up -d; else set -- up -d magpie-gw magpie-gw-caddy; fi
fi

# ts 容器 auth 失败自检（invalid key 排查引导，2026-12-12 实测 tskey-api- 误当 authkey 用）
# v20-P4.2f：横幅区关闭 set -e（config-lib 缺键/管道 SIGPIPE 等任何非致命失败都不再让脚本静默塌陷；rc 归口尾部 exit 0）
set +e
if [ "${1:-}" = "up" ] && [ -n "$TS_AUTHKEY_V" ]; then
  sleep 4
  if docker logs magpie-gw-ts 2>&1 | grep -q "invalid key"; then
    echo "[提示] magpie-gw-ts 登录失败（invalid key）——检查 deploy/config.yaml 的 deploy.authkey：" >&2
    echo "       必须是 tskey-auth- 开头的 Auth key（admin → Settings → Keys → Generate auth key，勾 Reusable）；" >&2
    echo "       tskey-api- 是管理 API key，不能登录节点。改好 config.yaml 后重跑升级模式（install）或 deploy-up.sh up -d" >&2
  fi
fi
CF_ABS="$(pwd)/docker-compose.yml"
docker compose -p "${COMPOSE_PROJECT:-magpie-gw}" --project-directory "${MAGPIE_HOST_WORK:-.}" -f "$CF_ABS" --env-file "$ENVF" "$@"
# v20-P4.2m：ts 容器 recreate 后 tailscale serve 会丢（运行时态，不入卷）→ 幂等恢复 443→caddy 明文后端 8080
_serve_ok=0
for _i in 1 2 3 4 5 6 7 8 9 10 11 12; do   # v20-P4.2q：ts 首启登录需 1-2 分钟，等待而非立即失败
  if docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale serve --bg --https=443 http://127.0.0.1:8080 >/dev/null 2>&1; then _serve_ok=1; break; fi
  [ "$_i" = 1 ] && echo "[serve] ts 未就绪，等待中（最长 2 分钟）…" >&2
  sleep 10
done
[ "$_serve_ok" = 1 ] || echo "[serve][WARN] serve 恢复失败（ts 未就绪？手工：docker exec ${COMPOSE_PROJECT:-magpie-gw}-ts tailscale serve --bg --https=443 http://127.0.0.1:8080）" >&2
# v20-P4.2k：magpie 首启（下载/生成数据、装载插件）可能数分钟不监听 3430——
# 不等就绪就质检/横幅会 502；最多等 180s，超时不阻塞（质检仍会如实报 FAIL）
_wait_up(){
  local i c
  for i in $(seq 1 90); do
    c="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-caddy" wget -q -T 2 -O /dev/null http://127.0.0.1:3430/ 2>/dev/null; echo $?)"
    [ "$c" = "0" ] && { echo "[wait] magpie 上游就绪（${i}x2s）"; return 0; }
    sleep 2
  done
  echo "[wait][WARN] magpie 上游 180s 未就绪——首启可能仍在装载，稍后 docker logs magpie-gw --tail 30 查看进度" >&2
  return 1
}
_wait_up || true
sleep 3
# 陈旧 service.lock 会让 our-free-model standalone 拒绝按需拉起（2026-12-10 实测根因）：
# 容器重建后锁内 pid 已不属于 standalone 进程，须清除让其重新拉起
docker exec "${COMPOSE_PROJECT:-magpie-gw}" sh -c '
  L=/data/our-free-model/service.lock
  if [ -f "$L" ]; then
    P=$(sed -n "s/.*\"pid\":\([0-9]*\).*/\1/p" "$L" | head -1)
    CMD=$(tr "\0" " " < "/proc/$P/cmdline" 2>/dev/null)
    case "$CMD" in *standalone*) : ;; *) rm -f "$L" ;; esac
  fi' >/dev/null 2>&1 || true
docker exec "${COMPOSE_PROJECT:-magpie-gw}" magpie gateway-key add deploy-seed --key \
  "$(grep '^MAGPIE_GATEWAY_KEY=' "$ENVF" | cut -d= -f2-)" >/dev/null 2>&1 || true

# v20-P4：质检报告生成（失败不阻塞；保证挂载文件存在）
if [ -f ../tools/runtime/quality-check.sh ]; then
  MAGPIE_GW_WORK="$MAGPIE_GW_WORK" MAGPIE_GEN_DIR="$MAGPIE_GEN_DIR" bash ../tools/runtime/quality-check.sh >/dev/null 2>&1 || true
fi
touch "$HELP_REPORT_MOUNT" 2>/dev/null || true
# v20-P4.2e：产物属主统一（kit 容器 root 写 / 宿主 jenkins 写混用会互相拒绝覆盖）
if [ -n "${MAGPIE_UID:-}" ] && [ -d "${MAGPIE_GEN_DIR%/}" ]; then
  chown -R "${MAGPIE_UID}:${MAGPIE_GID:-${MAGPIE_UID}}" "${MAGPIE_GEN_DIR%/}" 2>/dev/null || true
fi

# ── 部署完成：打印实际访问入口与凭据（缺陷⑰；④：_tsfqdn 无条件兜底）──────────
if [ "${1:-}" = "up" ] || [ "${1:-}" = "up -d" ] || [ "${1:-}" = "-d" ]; then
  _lan="$(sget meta lan_ip 2>/dev/null || true)"; _lan="$(strip_q "$_lan" 2>/dev/null || printf '%s' "$_lan")"   # 缺键时不因 set -e 静默退出（横幅塌陷 rc1 根因）
  _wk="$(sg2 web_key credentials magpie 2>/dev/null || true)"
  _tsip="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale ip -4 2>/dev/null | head -1 || true)"
  if [ -z "${_tsfqdn:-}" ]; then
    _tsfqdn="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*"\(.*\)"$/\1/' | sed 's/\.$//')" || true
    [ -n "$_tsfqdn" ] || _tsfqdn="$(strip_q "$(cfg_get access.ts_name tailscale.node_name 2>/dev/null || true)")"; _tsfqdn="${_tsfqdn#https://}"; _tsfqdn="${_tsfqdn%%/*}"
    [ -n "$_tsfqdn" ] || _tsfqdn="<ts-name>.ts.net"
  fi
  _tsn="$(strip_q "$(cfg_get tailscale.node_name 2>/dev/null || true)")"; _tsn="${_tsn:-magpie-ts}"
  cat <<EOF

==== magpie-gw 部署完成 · 访问入口 ====
  ■ 帮助页（推荐首选，含全部入口/凭据说明）：
      局域网:      https://${_lan:-<LAN_IP>}:8000/help
      TS 域名:     https://${_tsn}/help/
      TS IPv4:     ${_tsip:+https://${_tsip}/help/}
      账号: help / 密码: ${HELP_PW:-见 config.yaml credentials.help_password}
  ■ 面板（web_key 登录）：
      https://${_tsn}/?k=${_wk:-<web_key>}
      https://${_lan:-<LAN_IP>}:8000/?k=${_wk:-<web_key>}（自签证书需信任一次）
  ■ 质检报告：  https://${_lan:-<LAN_IP>}:8000/help/quality-report.html
  ■ 自检:        docker run --rm -v <WORK>:/work -v /var/run/docker.sock:/var/run/docker.sock ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest bash /kit/tools/runtime/verify.sh all   （应 PASS=18 FAIL=0）
  ■ 唯一配置:    <WORK>/config.yaml（全部凭据；help 密码源=credentials.help_password）
========================================================
EOF
fi

exit 0