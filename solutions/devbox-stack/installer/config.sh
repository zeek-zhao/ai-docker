#!/usr/bin/env bash
# =============================================================================
# config.sh —— devbox-stack 阶段①配置（v0.4 IMG-LAYER-002 · E2-A3）
# 用法（阶段①）：
#   docker run --rm -v <目标目录>:/stack/work -v <values目录>:/stack/values:ro \
#     ghcr.io/zeek-zhao/devbox-stack:kit config
# 输入：/stack/values/values.yaml（可空/缺省 → 自动生成默认值并回写提示）
# 输出：<target>/magpie-gw/（compose+caddy 渲染就绪）、<target>/.env、<target>/config-summary.json
# 不拉镜像、不建容器（那是阶段② deploy.sh 的事）。
# =============================================================================
set -euo pipefail
KIT=/kit; WORK=${WORK_DIR:-$(pwd)}; VALUES=${VALUES_FILE:-/stack/values/values.yaml}
[ -f "${KIT}/manifest.yaml" ] || { echo "[FATAL] kit 损坏：manifest.yaml 缺失" >&2; exit 1; }
mkdir -p "${WORK}"
CMD="${1:-config}"; [ "${CMD}" = "config" ] || { echo "[FATAL] 用法：kit config（阶段②请运行 deploy）" >&2; exit 2; }

# ── 值读取（values.yaml 平面两段：顶层标量 + urls 渲染用）──────────────────────
vg(){ # vg <键> <默认值> —— python3 yaml 读取（缺文件/缺键回默认）
  python3 - "$1" "${2:-}" "${VALUES}" <<'PY'
import sys, os, re
key, dflt, path = sys.argv[1], sys.argv[2], sys.argv[3]
val = dflt
if os.path.exists(path):
    try:
        import yaml
        data = yaml.safe_load(open(path)) or {}
        v = data.get(key, dflt)
        val = "" if v is None else str(v)
    except Exception as e:
        print(f"[config][WARN] values.yaml 解析失败（{e}），键 {key} 用默认值", file=sys.stderr)
print(val)
PY
}
genkey(){ echo "$1-$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)"; }
now(){ date -u '+%Y-%m-%dT%H:%M:%SZ'; }

TS_AUTHKEY="$(vg TS_AUTHKEY '')"
[ -n "${TS_AUTHKEY}" ] || { echo "[FATAL] values.yaml 缺 TS_AUTHKEY（Tailscale 预授权密钥必填）" >&2; exit 3; }
LAN_IP="$(vg LAN_IP "$(ip -4 addr show scope global 2>/dev/null | grep -oE 'inet [0-9.]+' | head -1 | cut -d' ' -f2)")"
[ -n "${LAN_IP}" ] || { echo "[FATAL] 无法确定 LAN_IP（values.yaml 显式指定）" >&2; exit 3; }
WEB_KEY="$(vg WEB_KEY '')";      [ -n "${WEB_KEY}" ]  || WEB_KEY="$(genkey web)"
[ ${#WEB_KEY} -ge 16 ] || { echo "[config][FATAL] WEB_KEY 至少 16 字符（magpie 拒收短 key：MAGPIE_WEB_KEY needs at least 16）" >&2; exit 4; }
GK_DEPLOY="$(vg GK_DEPLOY '')";  [ -n "${GK_DEPLOY}" ] || GK_DEPLOY="$(genkey deploy)"
GK_USAGE="$(vg GK_USAGE '')";    [ -n "${GK_USAGE}" ]  || GK_USAGE="$(genkey usage)"
GK_DEV="$(vg GK_DEV '')";        [ -n "${GK_DEV}" ]    || GK_DEV="$(genkey dev)"
TS_HOSTNAME="$(vg TS_HOSTNAME magpie-ts)"
MAGPIE_IMAGE="$(vg MAGPIE_IMAGE 'ghcr.io/zeek-zhao/magpie:stable')"
GATEWAY_IMAGE="$(vg GATEWAY_IMAGE 'ghcr.io/zeek-zhao/magpie-gw:gw')"
GATEWAY_DIGEST="$(vg GATEWAY_IMAGE_DIGEST '')"

# ── 材料落位（compose/caddy 直接引用方案目录单一份，禁止复制实现）──────────────
MG="${WORK}/magpie-gw"; mkdir -p "${MG}"
cp "${KIT}/solutions/magpie-gw/docker-compose.yml" "${MG}/"
cp -r "${KIT}/solutions/magpie-gw/caddy" "${MG}/caddy"
cp -r "${KIT}/solutions/magpie-gw/magpie" "${MG}/magpie"   # glue 入口（compose entrypoint 与 /opt/magpie-glue 挂载源）

# ── Caddyfile 模板渲染（与 magpie-gw/deploy/deploy-up.sh 同源 sed；2026-12-11 E2 实锤：
#    不渲染则 caddy 启动即崩——host 落在未渲染的 {{LAN_IP}} 上，automation policy 报错）──
#    TS 两值 config 期通常未知（设备未登录）→ pending.ts.invalid 占位（合法主机名不崩），
#    LAN 入口不受影响；TS 就绪后由 deploy-up.sh / 运行期重渲染回填。
LAN_IP="$(vg LAN_IP '')"
[ -n "${LAN_IP}" ] || { echo "[FATAL] values 缺 LAN_IP（caddy 站点主机必填）" >&2; exit 5; }
TS_IPV4="$(vg TS_IPV4 '')"; TS_HOST="$(vg TS_HOST 'pending.ts.invalid')"
sed -e "s|{{LAN_IP}}|${LAN_IP}|g" \
    -e "s|{{TS_IPV4}}|${TS_IPV4:-pending.ts.invalid}|g" \
    -e "s|{{TS_HOST}}|${TS_HOST}|g" \
    "${MG}/caddy/Caddyfile" > "${MG}/caddy/Caddyfile.tmp" \
  && mv "${MG}/caddy/Caddyfile.tmp" "${MG}/caddy/Caddyfile"
echo "[config] Caddyfile 渲染：LAN=${LAN_IP} TS=${TS_IPV4:-pending}"
if [ -n "${GATEWAY_DIGEST}" ]; then GATEWAY_REF="${GATEWAY_IMAGE%@*}@${GATEWAY_DIGEST}"; else GATEWAY_REF="${GATEWAY_IMAGE}"; fi

# ── .env 渲染（compose --env-file 消费；密钥 600）───────────────────────────
umask 077
cat > "${WORK}/.env" <<EOF
# devbox-stack config.sh 渲染于 $(now)（自动生成，手工修改会被 config 覆盖）
TS_AUTHKEY=${TS_AUTHKEY}
WEB_KEY=${WEB_KEY}
MAGPIE_WEB_KEY=${WEB_KEY}
GK_DEPLOY=${GK_DEPLOY}
GK_USAGE=${GK_USAGE}
GK_DEV=${GK_DEV}
LAN_IP=${LAN_IP}
TS_HOSTNAME=${TS_HOSTNAME}
MAGPIE_IMAGE=${MAGPIE_IMAGE}
MAGPIE_RUNTIME_IMAGE=${GATEWAY_REF}
STACK_PAGE_PORT=${STACK_PAGE_PORT:-8090}
EOF
chmod 600 "${WORK}/.env"

# ── compose 校验（红不入库：渲染错误在此失败，不进 deploy）────────────────────
if docker compose -p devbox-stack-check --env-file "${WORK}/.env" \
     -f "${MG}/docker-compose.yml" config --quiet 2>/tmp/stack-cfg.err; then
  echo "[config] compose 校验通过"
else
  echo "[FATAL] compose 校验失败：" >&2; cat /tmp/stack-cfg.err >&2; exit 4
fi

# ── 摘要（deploy.sh 与 Stack 页消费）───────────────────────────────────────
python3 - "${WORK}" <<PY
import json, os
work = "${WORK}"
summary = {
  "stack": "devbox-stack", "generated_at": "$(now)",
  "services": [{"name": "magpie-gw", "project": "magpie-gw", "status": "configured"}],
  "urls": [
    {"name": "面板（局域网）", "url": "https://${LAN_IP}:8000/?key=${WEB_KEY}"},
    {"name": "面板登录 key", "url": "${WEB_KEY}"}
  ]
}
json.dump(summary, open(os.path.join(work, "config-summary.json"), "w"), ensure_ascii=False, indent=2)
PY
echo "[config] 完成：${WORK}/magpie-gw + .env（600）+ config-summary.json"
echo "[config] 下一步（阶段②）：kit deploy"
