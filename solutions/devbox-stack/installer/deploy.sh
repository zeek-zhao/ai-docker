#!/usr/bin/env bash
# =============================================================================
# deploy.sh —— devbox-stack 阶段②部署（v0.4 IMG-LAYER-002 · E2-A3）
# 用法（阶段②，需挂载 docker.sock 与阶段①目标目录）：
#   docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
#     -v <目标目录>:<目标目录> -w <目标目录> \
#     ghcr.io/zeek-zhao/devbox-stack:kit deploy
# ⚠ 路径同一性红线：compose 相对 bind 由 docker daemon 在宿主侧解析，容器内路径
#   必须与宿主路径一致（同路径挂载），否则 Caddyfile 等文件 bind 会报
#   "not a directory"（CI E2-A3 实锤）。config 阶段无此要求。
# 流程：compose up -d → 逐服务健康门禁 → 渲染 Stack 页 → 起 :${STACK_PAGE_PORT} 静态展示容器
# 红线：健康门禁未过 = 非零退出（Stack 页标注 degraded，不标 healthy）。
# =============================================================================
set -euo pipefail
KIT=/kit; WORK=${WORK_DIR:-$(pwd)}
CMD="${1:-deploy}"; [ "${CMD}" = "deploy" ] || { echo "[FATAL] 用法：kit deploy（阶段①请运行 config）" >&2; exit 2; }
[ "${WORK}" != "/stack/work" ] || { echo "[FATAL] deploy 需同路径挂载工作目录（-v <目录>:<目录> -w <目录>）；先运行 kit config 渲染配置" >&2; exit 3; }
[ -f "${WORK}/.env" ] || { echo "[FATAL] 未找到 ${WORK}/.env——先运行阶段① config" >&2; exit 3; }
STACK_PAGE_PORT="$(grep -E '^STACK_PAGE_PORT=' "${WORK}/.env" | cut -d= -f2 || echo 8090)"; STACK_PAGE_PORT="${STACK_PAGE_PORT:-8090}"
MG="${WORK}/magpie-gw"; PROJECT=magpie-gw   # 固定名：compose container_name 固定契约（整机唯一栈，E2 复现实锤改名会引发容器置换事故）

# ── HELP_PW 链兜底（2026-12-12 CI E2 实锤）：HELP_HASH 为空时补随机密码并 bcrypt 化 ──
# magpie-gw 的 deploy-up.sh 有此链（备份密码>本地回落>随机），kit deploy 直跑 compose 需自带兜底，
# 否则 caddy help_page 的 basic_auth 拿到空值直接 Exited(1)（parsing caddyfile: username and password cannot be empty）。
if ! grep -qE '^HELP_HASH=.+' "${WORK}/.env"; then
  HPW="$(head -c24 /dev/urandom | base64 | tr -d '/+=')"
  HH="$(python3 - "$HPW" <<'PY'
import sys, bcrypt
print(bcrypt.hashpw(sys.argv[1].encode(), bcrypt.gensalt(rounds=12)).decode())
PY
)"
  printf 'HELP_PW=%s\nHELP_HASH=%s\n' "$HPW" "$(printf '%s' "$HH" | sed 's/[$]/$$/g')" >> "${WORK}/.env"
  chmod 600 "${WORK}/.env"
  echo "[deploy] HELP_HASH 缺失 → 已生成随机 help 密码并写入 .env（HELP_HASH bcrypt）"
fi

# ── TLS 证书兜底（2026-12-12 CI E2 实锤）：无 wildcard 证书时生成自签 ──
# 真实部署由唯一源快照（deploy/generated/）提供证书；CI/冷启动无证书时 docker 会把
# 不存在的 bind 源建成目录 → caddy "read wildcard.crt: is a directory" Exited(1)。
# 此处生成自签证书保证栈可起（浏览器会告警，属预期；拿到真实证书后由 deploy-up 链覆盖）。
if [ ! -s "${MG}/deploy/generated/wildcard.crt" ]; then
  mkdir -p "${MG}/deploy/generated"
  openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -keyout "${MG}/deploy/generated/wildcard.key" \
    -out "${MG}/deploy/generated/wildcard.crt" \
    -subj "/CN=*.local.invalid" -addext "subjectAltName=DNS:*.local.invalid" >/dev/null 2>&1
  chmod 644 "${MG}/deploy/generated/wildcard.crt"; chmod 600 "${MG}/deploy/generated/wildcard.key"
  echo "[deploy] 未发现 wildcard 证书 → 已生成自签证书（冷启动兜底）"
fi

# ── 拉起（上游镜像 digest 锚点缺失时 build-up 兜底逻辑已在方案 deploy-up.sh 内置）──
echo "[deploy] compose -p ${PROJECT} up -d"
docker compose -p "${PROJECT}" --env-file "${WORK}/.env" -f "${MG}/docker-compose.yml" up -d

# ── 健康门禁（manifest.services[*].health 硬编码当前唯一服务；后续服务按 manifest 扩展）──
# 口径（2026-12-11 实锤）：:8000 为 TLS 站点（https://{{LAN_IP}}:8000），纯 HTTP 探测得 400；
#   https://127.0.0.1 探测 Host 不匹配站点得空 200。真探测 = 直连上游 3430 + 带 LAN_IP 主机名走全链。
declare -a FAILED=()
gate(){ # gate <名称> <重试次数> <间隔秒> <命令...>
  local name="$1" tries="$2" iv="$3"; shift 3
  local i
  for ((i=1;i<=tries;i++)); do
    if "$@" >/dev/null 2>&1; then echo "[deploy][gate] ${name} ✓（第 ${i} 次）"; return 0; fi
    sleep "${iv}"
  done
  # 失败取证（CI 排查关键）：容器清单 + 各容器尾部日志一次落盘（2026-12-11 实锤引入）
  docker ps -a --format '{{.Names}}  {{.Status}}' 2>&1 | grep -Ei "magpie|devbox|caddy|stack" | head -8 >&2 || true
  for c in "${PROJECT}-magpie-gh" "${PROJECT}" "${PROJECT}-caddy" "${PROJECT}-ts" magpie-gw magpie-gw-caddy magpie-gw-ts; do
    docker logs --tail 15 "$c" 2>&1 | tail -15 >&2 || true
  done
  # magpie-web 专项取证：门禁探针原样回放（带输出）+ magpie 时间戳日志（定位 bind 时刻）
  echo "[deploy][gate][probe-replay] WEB_KEY=${WEB_KEY:0:4}***" >&2
  docker exec "${PROJECT}-caddy" sh -c 'wget -q -S -O /dev/null "http://127.0.0.1:3430/?k=$1" 2>&1 | head -3' sh "${WEB_KEY}" >&2 || true
  docker logs --tail 30 --timestamps magpie-gw 2>&1 | tail -30 >&2 || true
  echo "[deploy][gate][FATAL] ${name} 门禁未过（${tries} 次）" >&2; FAILED+=("${name}"); return 1
}
LAN_IP="$(grep -E '^LAN_IP=' "${WORK}/.env" | cut -d= -f2-)"
WEB_KEY="$(grep -E '^WEB_KEY=' "${WORK}/.env" | cut -d= -f2-)"
# magpie 配置了 web key 后：无 k → 401；带 k → 303 See Other（种 cookie 后回 /）——
# 探针带 ?k= 并以 2xx/3xx 任一为健康（2026-12-11 实锤）
gate "magpie-gw/magpie-web" 30 4 docker exec "${PROJECT}-caddy" sh -c \
  'wget -q -S -O /dev/null "http://127.0.0.1:3430/?k=$1" 2>&1 | grep -qE "HTTP/1.1 (2|3)[0-9][0-9]"' sh "${WEB_KEY}"
gate "magpie-gw/caddy-tls"  30 4 docker exec "${PROJECT}-caddy" sh -c \
  'wget -q --no-check-certificate -S -O /dev/null "https://$1:8000/?k=$2" 2>&1 | grep -qE "HTTP/1.1 (2|3)[0-9][0-9]"' sh "${LAN_IP:-127.0.0.1}" "${WEB_KEY}"
gate "magpie-gw/容器健康" 30 4 docker inspect -f '{{.State.Health.Status}}' "${PROJECT}" 2>/dev/null || \
gate "magpie-gw/容器运行"  5 2 docker inspect -f '{{.State.Status}}' "${PROJECT}"

# ── TS IPv4/域名探测（Stack 页 URL 渲染；失败不阻塞，标注 pending）────────────
TS_IPV4=""; TS_HOST=""
TS_IPV4="$(docker exec "${PROJECT}-ts" tailscale ip -4 2>/dev/null | head -1 || true)"
TS_HOST="$(docker exec "${PROJECT}-ts" sh -c 'hostname' 2>/dev/null || true)"
WEB_KEY="$(grep -E '^WEB_KEY=' "${WORK}/.env" | cut -d= -f2)"

# ── Stack 页渲染（静态资源 + 状态 JSON，单页无外部依赖）──────────────────────
STATUS=healthy; [ "${#FAILED[@]}" -eq 0 ] || STATUS=degraded
python3 - "${WORK}" "${STATUS}" "${TS_IPV4}" "${TS_HOST}" "${WEB_KEY}" "${STACK_PAGE_PORT}" <<'PY'
import json, os, sys
work, status, ts4, tshost, webkey, port = sys.argv[1:7]
base = json.load(open(os.path.join(work, "config-summary.json")))
urls = [{"name": "面板（局域网）", "url": f"https://LAN:8000/?key={webkey}"}]
if ts4:   urls.append({"name": "面板（Tailscale IPv4）", "url": f"https://{ts4}/?key={webkey}"})
if tshost: urls.append({"name": "面板（Tailscale 节点）", "url": f"https://{tshost}/?key={webkey}"})
state = {"stack": "devbox-stack", "status": status,
         "generated_at": base.get("generated_at"),
         "services": [{"name": s["name"], "status": ("healthy" if status == "healthy" else "degraded")} for s in base.get("services", [])],
         "urls": urls, "page_port": port}
json.dump(state, open(os.path.join(work, "stack-state.json"), "w"), ensure_ascii=False, indent=2)
PY

# ── 展示容器（复用 kit 镜像起 python http.server；已存在则重建以刷新状态）──────
KIT_IMAGE="${KIT_IMAGE:-}"
[ -n "${KIT_IMAGE}" ] || { echo "[FATAL] 需以 -e KIT_IMAGE=<kit镜像> 指定本 kit 镜像引用（展示容器复用其 python3）" >&2; exit 4; }
docker rm -f devbox-stack-page >/dev/null 2>&1 || true
# 同路径契约（2026-12-11 实锤）：docker.sock 启动的容器按宿主路径解析 -v；
# ${KIT}=/kit 是 kit 容器内路径，宿主不存在→空目录→index.html 缺失。
# 先把页面资产复制进 ${WORK}（同路径挂载点，宿主可达）再引用。
mkdir -p "${WORK}/stack-page"
cp -rf "${KIT}/stack-page/." "${WORK}/stack-page/" 2>/dev/null || true
docker run -d --name devbox-stack-page --restart unless-stopped \
  -p "${STACK_PAGE_PORT}:8090" \
  -v "${WORK}:/stack/work" -v "${WORK}/stack-page:/stack/page:ro" \
  --entrypoint sh "${KIT_IMAGE}" \
  -c 'cp -f /stack/page/index.html /stack/work/ 2>/dev/null || true; cd /stack/work && exec python3 -m http.server 8090'

echo "[deploy] 完成：status=${STATUS}；Stack 页 http://<宿主IP>:${STACK_PAGE_PORT}/"
[ "${#FAILED[@]}" -eq 0 ] || exit 5
