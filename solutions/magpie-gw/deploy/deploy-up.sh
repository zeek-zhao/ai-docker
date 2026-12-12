#!/usr/bin/env bash
# =============================================================================
# deploy-up.sh —— magpie-gw 部署渲染器+启动器（v2 · 2026-12-10）
# 职责：deploy-state.yaml（本地事实源）→ compose env 渲染（纯 bash，无 python3/PyYAML 依赖）
#       → docker compose up（compose 文件在方案目录根：../docker-compose.yml）
# 硬校验：TS 节点名必须 magpie-ts；TS_AUTHKEY/GATEWAY_KEY/WEB_KEY 非空
# 用法：./deploy-up.sh [compose 参数...]（默认 up -d）；由根级 deploy.sh 调用，也可独立使用
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"
STATE=deploy-state.yaml
[ -f "$STATE" ] || { echo "缺少 $STATE（复制 deploy-state.yaml.example 填写）" >&2; exit 1; }

# ── yaml-lite 解析（仅支持本文件的二级缩进结构）─────────────────────────────
# 用法: state_get2 <key> <section>；顶层键在首个段头前按无段处理
state_get2() {
  local key="$1" sec="${2:-}" cur="" val="" in_top=1
  while IFS= read -r line; do
    line="${line%%#*}"; line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^([A-Za-z0-9_]+):[[:space:]]*$ ]]; then cur="${BASH_REMATCH[1]}"; in_top=0; continue; fi
    if [[ "$line" =~ ^([A-Za-z0-9_]+):[[:space:]]*(.*)$ ]] && [ "$in_top" = 1 ]; then
      [ -z "$sec" ] && [ "${BASH_REMATCH[1]}" = "$key" ] && { echo "${BASH_REMATCH[2]}"; return; }
      continue
    fi
    if [[ "$line" =~ ^[[:space:]]+([A-Za-z0-9_]+):[[:space:]]*(.*)$ ]]; then
      if [ -n "$sec" ] && [ "$cur" = "$sec" ] && [ "${BASH_REMATCH[1]}" = "$key" ]; then
        echo "${BASH_REMATCH[2]}"; return
      fi
    fi
  done < "$STATE"
}
strip_q() { local v="$1"; v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"; echo "$v"; }

# 两段兼容读取（2026-12-12 批示：STATE 键统一 magpie: 段；兼容历史 credentials:/meta: 段）
sg2() { local v; v="$(strip_q "$(state_get2 "$1" "$2" 2>/dev/null || true)")"; [ -n "$v" ] || v="$(strip_q "$(state_get2 "$1" "$3" 2>/dev/null || true)")"; printf '%s' "$v"; }

# ── TLS 万能证书（SAN=全部入口名；无通配避免 on-demand permission 限制）──────
# 缺陷⑫：line10 已 cd 脚本目录后，BASH_SOURCE 相对路径 ./deploy/... 会二次相对解析 → 先 readlink -f 绝对化
CERT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]:-$0}")")" && pwd)/generated"
mkdir -p "$CERT_DIR"
if [ ! -s "$CERT_DIR/wildcard.crt" ] || [ ! -s "$CERT_DIR/wildcard.key" ]; then
  rm -f "$CERT_DIR/openssl-err.log" "$CERT_DIR/wildcard.crt" "$CERT_DIR/wildcard.key" 2>/dev/null || true   # 缺陷⑭：清掉上次 root 产物避免覆盖失败
  _lan="$(hostname -I 2>/dev/null | awk '{print $1}')"
  # 缺陷⑬：busybox hostname -I 可能无输出/含 IPv6——回落 ip -4 global 取首个并去掩码
  [ -n "$_lan" ] || _lan="$(ip -4 addr show scope global 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1)"
  _fq="$(awk '$1 !~ /^100\./{print $1; exit}' /run/devbox/dsh/ts-hosts 2>/dev/null || true)"
  [ -n "$_fq" ] || _fq="devbox-unknown.ts.net"
  echo "[cert] lan=${_lan:-none} fq=${_fq}"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 \
    -keyout "$CERT_DIR/wildcard.key" -out "$CERT_DIR/wildcard.crt" \
    -days 825 -nodes -subj "/CN=magpie-gw" \
    -addext "subjectAltName=DNS:magpie-ts,DNS:localhost,DNS:${_fq},IP:${_lan:-127.0.0.1},IP:100.127.230.24,IP:100.121.76.60,IP:127.0.0.1" 2>&1 \
    || { echo "[FATAL] 生成 TLS 证书失败（openssl），错误见上方输出" >&2
                  echo "  常见原因: generated/ 内有 root 属主残留 → 归权命令（用自有 kit 镜像，root 身份执行）："
         echo "    docker run --rm -v ~/.magpie-gw:/work ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest sh -c \"chown -R 1000:1000 /work && chmod -R a+rwX /work\"" >&2
         exit 1; }
  chmod 600 "$CERT_DIR/wildcard.key"
  echo "TLS_CERT=fresh（SAN: magpie-ts/localhost/${_fq}/${_lan}/TS-IP/127.0.0.1）"
else
  echo "TLS_CERT=reuse"
fi

ENVF=$(mktemp /tmp/magpie-gw-env.XXXXXX); trap 'rm -f "$ENVF"' EXIT
{
  echo "TS_NODE_NAME=$(strip_q "$(state_get2 node_name tailscale)")"
  echo "TS_AUTHKEY=$(strip_q "$(state_get2 authkey tailscale)")"
  echo "TS_API_KEY=$(strip_q "$(state_get2 api_key tailscale)")"   # 方案三：Admin API（固定名保障）
  # 三把网关 Key（v3 · 2026-12-10 批示）：deploy=部署测试 usage=正常使用 dev=开发
  GK_D="$(sg2 gateway_key_deploy magpie credentials)"
  GK_U="$(sg2 gateway_key_usage magpie credentials)"
  GK_V="$(sg2 gateway_key_dev magpie credentials)"
  echo "MAGPIE_GATEWAY_KEY=${GK_U}"          # 主 Key（magpie 网关/远端 DSH 种入）
  echo "CADDY_GATEWAY_KEYS=${GK_D}|${GK_U}|${GK_V}"   # Caddy 入口任一命中即放行
  echo "MAGPIE_WEB_KEY=$(sg2 web_key magpie credentials)"
  echo "MAGPIE_PROVIDERS=$(strip_q "$(state_get2 providers magpie)")"
  echo "MAGPIE_CONSOLE_AUTO=$(strip_q "$(state_get2 console magpie 2>/dev/null || echo 1)")"
  echo "MAGPIE_REDACT=$(strip_q "$(state_get2 redact magpie)")"
  echo "DEBUG_LAN_PORTS=$(strip_q "$(state_get2 debug_lan_ports meta)")"
  for k in ts_image magpie_image caddy_image npm_registry http_proxy https_proxy; do
    v=$(strip_q "$(state_get2 "$k" images)"); [ -n "$v" ] && echo "$(echo "$k" | tr '[:lower:]' '[:upper:]')=$v"
  done
  # 备份仓 token（2026-12-10 批示②：注入 magpie 容器，gh CLI 直接可用）
  [ -f backup.env ] && grep -E '^GH_TOKEN=' backup.env >> "$ENVF" || true
  # /help 密码门（v20-P2 · 唯一源=备份配置 credentials.help_password）：
  #   优先级：deploy/config-from-backup.yaml（fetch-config 产出） > deploy/backup-latest-local.yaml（make-backup 本地产）
  #   均缺失 → 生成本地随机密码并落 deploy/help-password.local（WARN 提示跑 make-backup.sh 固化）
  HELP_PW=""
  for CF in config-from-backup.yaml backup-latest-local.yaml; do
    if [ -f "$CF" ]; then
      HELP_PW="$(awk '/^credentials:/{f=1;next} /^[^[:space:]]/{f=0} f&&/^[[:space:]]+help_password:/{sub(/^.*help_password:[[:space:]]*"?/,"");sub(/".*$/,"");print;exit}' "$CF")"
      [ -n "$HELP_PW" ] && { echo "HELP_PW_SRC=$CF" >&2; break; }
    fi
  done
  if [ -z "$HELP_PW" ]; then
    HELP_PW="$(openssl rand -hex 8 2>/dev/null || (cat /proc/sys/kernel/random/uuid | tr -d '-' | cut -c1-16))"
    printf '%s\n' "$HELP_PW" > help-password.local && chmod 600 help-password.local
    echo "[WARN] 备份配置缺 credentials.help_password → 已生成本地临时密码（deploy/help-password.local）；请尽快跑 tools/make-backup.sh 固化到备份仓" >&2
  fi
  echo "HELP_USER=$(sg2 help_user magpie credentials)" >> "$ENVF"  # v20-P3 方案二：账号进唯一源（bcrypt 复用本地 caddy 镜像）
  # bcrypt 每次哈希带随机 salt：同一密码每次算出的 hash 都不同 → env 变化 → caddy 无谓 Recreate。
  # 因此 hash 必须缓存：密码与缓存一致时复用旧 hash，密码真正变化时才重算。
  HPF=help-password.local; HSHF=help-hash.local
  # set -e 陷阱：cat 缓存文件不存在 → 赋值语句退出码 1 → 整脚本静默退出（2026-12-12 实测踩坑）
  CACHED_PW="$(cat "$HPF" 2>/dev/null || true)"; CACHED_HASH="$(cat "$HSHF" 2>/dev/null || true)"
  if [ -n "$CACHED_HASH" ] && [ "$CACHED_PW" = "$HELP_PW" ]; then
    HELP_HASH="$CACHED_HASH"
  else
    HELP_HASH="$(docker run --rm -i "${CADDY_IMAGE:-ghcr.io/zeek-zhao/caddy:2}" caddy hash-password --plaintext "$HELP_PW" 2>/dev/null)" \
      || { echo "[FATAL] caddy hash-password 失败（镜像不可用？）" >&2; exit 1; }
    printf '%s\n' "$HELP_PW" > "$HPF" && chmod 600 "$HPF"
    printf '%s\n' "$HELP_HASH" > "$HSHF" && chmod 600 "$HSHF"
  fi
  echo "HELP_HASH=$(printf '%s' "$HELP_HASH" | sed 's/\$/\$\$/g')" >> "$ENVF"   # compose env-file 会插值 $VAR → bcrypt 的 $2a$14$ 必须转义为 $$
  # 面板可信任 Host（v20-P2）：magpie 拒绝陌生 Host 头（IP 直连 401 根因）→
  # 面板反代固定 Host=完整 MagicDNS FQDN（唯一配置源 access.ts_name 剥 scheme；快照缺失时探测现网）
  PANEL_HOST=""
  for _cf in config-from-backup.yaml backup-latest-local.yaml; do
    [ -f "$_cf" ] || continue
    PANEL_HOST="$(awk '/^access:/{f=1;next} /^[^[:space:]]/{f=0} f&&/^[[:space:]]+lan:/{v=$2; gsub(/https?:\/\//,"",v); sub(/[[:space:]]*#.*$/,"",v); gsub(/"/,"",v); print v; exit}' "$_cf")"
    [ -n "$PANEL_HOST" ] && break
  done
  [ -n "$PANEL_HOST" ] || PANEL_HOST="$(state_get2 tailscale node_name).$(docker exec magpie-gw-ts tailscale status --json 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin).get('MagicDNSSuffix',''))" 2>/dev/null || echo local)"
  echo "PANEL_HOST=$PANEL_HOST" >> "$ENVF"
  # 复查③④：Caddyfile 占位 env（default_sni / FQDN 通配后缀）
  LAN_IP="$(ip route get 1.1.1.1 2>/dev/null | grep -oE 'src [0-9.]+' | awk '{print $2}')"
  [ -n "$LAN_IP" ] || LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
  echo "LAN_IP=$LAN_IP" >> "$ENVF"
  TS_DNS_SUFFIX="$(docker exec magpie-gw-ts tailscale status --json 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin).get('MagicDNSSuffix','') or '')" 2>/dev/null || true)"
  echo "TS_DNS_SUFFIX=$TS_DNS_SUFFIX" >> "$ENVF"
} > "$ENVF"

# ── 硬校验 ─────────────────────────────────────────────────────────────────
NODE="$(grep '^TS_NODE_NAME=' "$ENVF" | cut -d= -f2-)"
[[ "$NODE" == magpie-ts* ]] || { echo "[FATAL] TS 节点名须以 magpie-ts 开头（当前：$NODE）" >&2; exit 1; }
# 批示：authkey 可空（备份仓还原路径无 authkey）→ TS 容器跳过，仅面板/网关/帮助页
TS_AUTHKEY_V="$(grep '^TS_AUTHKEY=' "$ENVF" | cut -d= -f2-)"
if [ -z "$TS_AUTHKEY_V" ]; then echo "[ts] STATE 无 authkey → 跳过 Tailscale（仅面板/网关/帮助页）；补 authkey 后重跑即可恢复 TS 入口"; fi
for K in MAGPIE_GATEWAY_KEY MAGPIE_WEB_KEY CADDY_GATEWAY_KEYS; do
  V="$(grep "^$K=" "$ENVF" | cut -d= -f2-)"
  [ -n "$V" ] || { echo "[FATAL] $K 为空（deploy/deploy-state.yaml 必填）" >&2; exit 1; }
done

# ── Caddyfile 占位符渲染（kit 一键部署：TS 身份动态，模板不得硬编码）────────────
#   {{LAN_IP}}  ← state meta.lan_ip；{{TS_IPV4}}/{{TS_HOST}} ← tailscale 实际值
#   首次部署 ts 未起时先单独拉起 ts 取 IP，再渲染并整体 up
CF="../caddy/Caddyfile"   # 脚本自身 cd 到 deploy/；Caddyfile 在方案根 caddy/（相对须带 ..，实测缺陷⑪）
if grep -q '{{TS_IPV4}}' "$CF" 2>/dev/null; then
  LAN_IP="$(strip_q "$(state_get2 lan_ip meta)")"
  CF_ABS="$(cd .. && pwd)/docker-compose.yml"
  if [ -n "$TS_AUTHKEY_V" ]; then
  docker compose -p "${COMPOSE_PROJECT:-magpie-gw}" --project-directory "${MAGPIE_HOST_WORK:-.}" -f "$CF_ABS" --env-file "$ENVF" up -d magpie-ts >/dev/null 2>&1
  for i in 1 2 3 4 5 6 7 8 9 10; do
    TIP="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale ip -4 2>/dev/null | head -1)"
    [ -n "$TIP" ] && break; sleep 3
  done
  [ -n "${TIP:-}" ] || { echo "[FATAL] tailscale 未就绪，无法渲染 {{TS_IPV4}}" >&2; exit 1; }
  else   # 无 authkey：TS 段回落 STATE 静态值，渲染不依赖容器
    TIP="$(strip_q "$(state_get2 ts_ipv4 tailscale)")"; TIP="${TIP#https://}"; TIP="${TIP%%/*}"
    THOST="$(strip_q "$(state_get2 ts_name tailscale)")"; THOST="${THOST#https://}"; THOST="${THOST%%/*}"
    _tsfqdn="$(strip_q "$(state_get2 ts_fqdn tailscale 2>/dev/null || true)")"
    echo "[render] 无 authkey：TS 段用 STATE 静态值 ip=${TIP:-none} host=${THOST:-none}"
  fi
  # 缺陷⑯：OS hostname≠TS 机器名（重名自动加 -1）——以 tailscale status 的 DNSName 为准
  THOST="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*"\(.*\)"$/\1/' | sed 's/\.$//' | awk -F. '{print $1}')"
  [ -n "$THOST" ] || THOST="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" hostname 2>/dev/null || echo magpie-ts)"
  _tsfqdn="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale status --json 2>/dev/null | grep -o '"DNSName": *"[^"]*"' | head -1 | sed 's/.*"\(.*\)"$/\1/' | sed 's/\.$//')"
  [ -n "${_tsfqdn:-}" ] || _tsfqdn="${THOST}.ts.net"
  echo "[ts] 实际机器名=${THOST} FQDN=${_tsfqdn}（如需固定名字请到 admin → Machines 删除旧节点后重跑）"
  sed -e "s|{{LAN_IP}}|${LAN_IP}|g" -e "s|{{TS_IPV4}}|${TIP}|g" -e "s|{{TS_HOST}}|${THOST}|g" "$CF" > "$CF.tmp" \
    && cat "$CF.tmp" > "$CF" && rm -f "$CF.tmp"   # inode 就地写：sed -i 换 inode 会破坏已建容器的文件 bind mount（实测缺陷⑩）
  echo "[render] Caddyfile: LAN=${LAN_IP} TS=${TIP} host=${THOST}"
fi

# ── /help 静态页生成（每次 up 都尝试刷新；占位页视为未生成；缺陷⑮：tools 相对路径须 ../tools/）──
mkdir -p generated
_help_is_placeholder=0
if [ ! -s generated/help.html ] || grep -q "帮助页尚未生成" generated/help.html 2>/dev/null; then
  _help_is_placeholder=1
fi
if [ -f ../tools/fetch-config.sh ]; then bash ../tools/fetch-config.sh >/dev/null 2>&1 || true; fi
if [ -f ../tools/gen-help.sh ] && [ -f deploy/config-from-backup.yaml ]; then
  bash ../tools/gen-help.sh >/dev/null 2>&1 && _help_is_placeholder=0
fi
if [ "$_help_is_placeholder" = 1 ]; then
  printf '<!DOCTYPE html><html lang="zh"><meta charset="utf-8"><title>magpie-gw</title><body><h1>magpie-gw</h1><p>帮助页尚未生成：请在宿主执行 tools/fetch-config.sh && tools/gen-help.sh 后重建 caddy 容器（需备份仓 token：GH_TOKEN env / deploy/gw-deploy.env / ~/.config/magpie-gw/backup.token）。</p></body></html>\n' > generated/help.html
  echo "[help] 帮助页未生成，已落占位页" >&2
else
  echo "[help] help.html 已生成/刷新"
  # bind 单文件 inode 钉死：栈已在跑时须 recreate caddy 才能吃到新页
  docker ps --format '{{.Names}}' 2>/dev/null | grep -qx 'magpie-gw-caddy' && \
    docker compose -p "${COMPOSE_PROJECT:-magpie-gw}" --project-directory "${MAGPIE_HOST_WORK:-.}" -f "$(cd .. && pwd)/docker-compose.yml" up -d --force-recreate magpie-gw-caddy >/dev/null 2>&1 || true
fi

# ── magpie 运行时镜像（v20-P3：magpie:stable 唯一规范名；gw 一体镜像下线）────
# 规范路径：ghcr.io/zeek-zhao/magpie:stable（mirror-sync CI 维护；v20-P3 起 gw 一体镜像下线）。
# 仅当 registry 不可达（离线网关站）时本地兜底构建 magpie:local：
#   基座 = $MAGPIE_IMAGE（magpie 副本）+ git 身份网关（D7-4：gh 归宿主，不入镜像）。
# 已存在则跳过；升级重建见 docs/upgrade-strategy.md。
if ! docker pull -q "ghcr.io/zeek-zhao/magpie:stable" >/dev/null 2>&1; then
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
# 容器已起且提供 TS_API_KEY 时执行 create-node：本机同名复用 / 非本机同名 API 删除后
# 以 authkey 重注册固定名（控制面延迟重试内置）。失败只告警不阻断（面板 LAN 口仍可用）。
TS_NODE_NAME="$(strip_q "$(state_get2 node_name tailscale)")"
TS_API_KEY="$(strip_q "$(state_get2 api_key tailscale)")"
if [ -n "$TS_API_KEY" ] && ! [[ "$TS_API_KEY" == *CHANGE-ME* ]] && docker ps --format '{{.Names}}' | grep -q '^magpie-gw-ts$'; then
  export TS_API_KEY TS_AUTHKEY="$(strip_q "$(state_get2 authkey tailscale)")"
  # cwd=deploy/（脚本开头 cd）：相对路径按方案根解析
  GW_ROOT="$(cd .. && pwd)"   # cwd=deploy/（脚本头 cd）；方案根=../
  if bash "$GW_ROOT/tools/tailscale/scripts/create-node.sh" --name "$TS_NODE_NAME" --container magpie-gw-ts; then
    echo "[ts] 固定名保障完成：$TS_NODE_NAME"
  else
    echo "[WARN] TS 固定名保障失败（维持现名；检查 api_key/reusable authkey 后重跑 deploy-up.sh）"
  fi
fi

# ── 启动 + 启动后幂等 seed ─────────────────────────────────────────────────
cd ..   # compose 文件在方案目录根
# 2026-12-10 214 实测：镜像内无 /data 时，命名卷首次创建默认 root 属主 → 容器内 mkdir /data/plugins 被拒、循环重启
# 首启前确保卷存在并把属主改为容器运行用户（MAGPIE_UID/GID）
for VOLV in magpie-gw-data magpie-gw-config; do
  VGOL="${COMPOSE_PROJECT:-magpie-gw}_${VOLV}"
  docker volume inspect "$VGOL" >/dev/null 2>&1 || docker volume create "$VGOL" >/dev/null
  docker run --rm -v "$VGOL:/d" "${INIT_IMAGE:-alpine:3.20}" \
    sh -c "chown -R '${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000}' /d 2>/dev/null || chown -R ${MAGPIE_UID:-1000}:${MAGPIE_GID:-1000} /d" || \
    echo "[WARN] 卷属主初始化失败（${VGOL}），若容器因 Permission denied 重启请手工 chown" >&2
done
# 无参数时默认 up -d（不能用 ${@:-up -d}：空 $@ 时默认值并成单个词，docker 收到 "compose up -d" 整体报 unknown docker command）
if [ "$#" -eq 0 ]; then
  if [ -n "$TS_AUTHKEY_V" ]; then set -- up -d; else set -- up -d magpie-gw magpie-gw-caddy; fi
fi

# ts 容器 auth 失败自检（invalid key 排查引导，2026-12-12 实测 tskey-api- 误当 authkey 用）
if [ "${1:-}" = "up" ] && [ -n "$TS_AUTHKEY_V" ]; then
  sleep 4
  if docker logs magpie-gw-ts 2>&1 | grep -q "invalid key"; then
    echo "[提示] magpie-gw-ts 登录失败（invalid key）——检查 deploy/deploy-state.yaml 里 authkey：" >&2
    echo "       必须是 tskey-auth- 开头的 Auth key（admin → Settings → Keys → Generate auth key，勾 Reusable）；" >&2
    echo "       tskey-api- 是管理 API key，不能登录节点。改好后重跑: bash deploy/deploy-up.sh up -d" >&2
  fi
fi
CF_ABS="$(pwd)/docker-compose.yml"
docker compose -p "${COMPOSE_PROJECT:-magpie-gw}" --project-directory "${MAGPIE_HOST_WORK:-.}" -f "$CF_ABS" --env-file "$ENVF" "$@"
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

# ── 部署完成：打印实际访问入口与凭据（缺陷⑰）──────────────────────────────
if [ "${1:-}" = "up" ] || [ "${1:-}" = "up -d" ] || [ "${1:-}" = "-d" ]; then
  _lan="$(strip_q "$(state_get2 lan_ip meta)")"
  _wk="$(sg2 web_key magpie meta)"; [ -n "$_wk" ] || _wk="$(strip_q "$(state_get2 web_key credentials 2>/dev/null || true)")"
  _tsip="$(docker exec "${COMPOSE_PROJECT:-magpie-gw}-ts" tailscale ip -4 2>/dev/null | head -1)"
  cat <<EOF

==== magpie-gw 部署完成 · 访问入口 ====
  面板(局域网):  https://${_lan:-<LAN_IP>}:8000/?k=${_wk:-<web_key>}
  面板(TS域名):  https://${_tsfqdn:-<ts-name>.ts.net}:443/?k=${_wk:-<web_key>}
  面板(TS IPv4): https://${_tsip:-<TS_IP>}:443/?k=${_wk:-<web_key>}（自签证书需信任一次）
  帮助页:        https://${_lan:-<LAN_IP>}:8000/help   账号 help / 密码 ${HELP_PW:-<见 deploy/help-password.local>}
  自检:          bash ../tools/verify-gw.sh all   （应 PASS=18 FAIL=0）
  web_key 位置:  deploy/deploy-state.yaml · help 密码源: ${HELP_PW_SRC:-deploy/help-password.local}
========================================================
EOF
fi
