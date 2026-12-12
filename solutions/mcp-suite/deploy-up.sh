#!/usr/bin/env bash
# =============================================================================
# deploy-up.sh —— mcp-suite 部署/升级入口 v2（三层配置治理 · 2026-12-12）
# 配置决策顺序（用户确认口径）：
#   1. --from-backup：直接从备份仓拉最新快照（fetch → validate → 询问使用）
#   2. 默认：探测本地配置（.mcp-suite.local LOCAL_CONFIG > deploy/mcp-suite.yaml）
#      → 有：validate 后询问是否使用（校验失败需二次确认）
#      → 无：提示运行 tools/init-config.sh 生成交互式配置
#   3. 部署后：健康探测（/healthz + 各端点路由）→ 回写 runtime 层（image_resolved/
#      last_deploy/endpoints_health/updated）→ 稳定后提示 backup-config.sh 推送备份
# 镜像：config.image 优先 > 第 1 参数 > ghcr final 别名
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCALS="${HERE}/.mcp-suite.local"
FROM_BACKUP=0; ASSUME_YES=0; IMG_ARG=""
for a in "$@"; do case "$a" in
  --from-backup) FROM_BACKUP=1;;
  --yes|-y) ASSUME_YES=1;;
  *) IMG_ARG="$a";;
esac; done
[ -f "${LOCALS}" ] || { echo "[deploy] 缺 ${LOCALS}（BACKUP_REPO/GH_TOKEN_FILE/LOCAL_CONFIG，见 README §配置治理）" >&2; exit 2; }
# shellcheck source=/dev/null
source "${LOCALS}"
BACKUP_REPO="${BACKUP_REPO:-zeek-zhao/backup}"

ask_use() { # $1 提示 $2 默认(y/n) → 0=是
  [ "$ASSUME_YES" = "1" ] && { echo "[deploy] --yes：默认选择 $2"; [ "$2" = "y" ] && return 0 || return 1; }
  local d="Y/n"; [ "$2" = "n" ] && d="y/N"
  read -r -p "$1 ($d): " ans || ans=""
  ans=${ans:-$2}
  [ "$ans" = "y" ] || [ "$ans" = "Y" ]
}

CONFIG=""
if [ "$FROM_BACKUP" = "0" ]; then
  CAND=""
  [ -n "${LOCAL_CONFIG:-}" ] && [ -f "$LOCAL_CONFIG" ] && CAND="$LOCAL_CONFIG"
  [ -z "$CAND" ] && [ -f "${HERE}/deploy/mcp-suite.yaml" ] && CAND="${HERE}/deploy/mcp-suite.yaml"
  if [ -n "$CAND" ]; then
    echo "[deploy] 发现本地配置：$CAND"
    if bash "${HERE}/tools/validate-config.sh" "$CAND"; then
      ask_use "使用该本地配置部署？" y && CONFIG="$CAND"
    else
      ask_use "本地配置校验未通过（见上）。仍强制使用？" n && CONFIG="$CAND" \
        || echo "[deploy] 转为从备份仓拉取 …"
    fi
  else
    echo "[deploy] 本地未发现配置（deploy/mcp-suite.yaml）。"
    echo "[deploy] 如需交互式生成：bash tools/init-config.sh [--migrate <旧yaml>]"
  fi
fi

if [ -z "$CONFIG" ]; then
  bash "${HERE}/tools/fetch-config.sh"
  echo "[deploy] 已拉取备份仓快照：${HERE}/deploy/config-from-backup.yaml"
  if bash "${HERE}/tools/validate-config.sh" "${HERE}/deploy/config-from-backup.yaml"; then
    ask_use "校验通过。使用该备份快照部署？" y && CONFIG="${HERE}/deploy/config-from-backup.yaml"
  else
    echo "[deploy] 备份快照校验未通过：拒绝使用（须先修复或重新生成配置）。" >&2
    exit 1
  fi
fi
[ -n "$CONFIG" ] || { echo "[deploy] 未选定配置，退出（可先 init-config.sh 生成）" >&2; exit 1; }

LISTEN=$(python3 -c "import sys,yaml;print(yaml.safe_load(open(sys.argv[1]))['config']['listen'])" "$CONFIG")
IMAGE="${IMG_ARG:-}"
if [ -z "$IMAGE" ]; then
  IMAGE=$(python3 -c "import sys,yaml;print(yaml.safe_load(open(sys.argv[1]))['config'].get('image',''))" "$CONFIG")
fi
if [ -z "$IMAGE" ]; then
  LOCAL_TAG=$(docker images 'ghcr.io/zeek-zhao/mcp-suite' --format '{{.CreatedAt}}\t{{.Tag}}' 2>/dev/null | grep -E 'final-' | sort | tail -1 | cut -f2)
  if [ -n "$LOCAL_TAG" ]; then
    IMAGE="ghcr.io/zeek-zhao/mcp-suite:${LOCAL_TAG}"
    echo "[deploy] config.image 为空：使用本地最新镜像 ${IMAGE}"
  else
    echo "[deploy] FATAL: config.image 为空且本地无 ghcr.io/zeek-zhao/mcp-suite 镜像；请填写引用（如 final-YYYYMMDD-HHMM 或内容 tag final-<hash>）" >&2
    exit 1
  fi
fi
echo "[deploy] listen=${LISTEN} image=${IMAGE} config=${CONFIG}"

cd "${HERE}"
MOUNT_CFG="${HERE}/deploy/.mount.yaml"
install -m 644 "${CONFIG}" "${MOUNT_CFG}"
ENVF=$(mktemp); trap 'rm -f "$ENVF"' EXIT
printf 'MCP_SUITE_IMAGE=%s\nMCP_SUITE_LISTEN=%s\nMCP_SUITE_CONFIG_FILE=%s\n' \
  "${IMAGE}" "${LISTEN}" "${MOUNT_CFG}" > "${ENVF}"
docker compose --env-file "${ENVF}" up -d --force-recreate
docker ps --filter name=^mcp-suite$ --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'

# ── 健康探测 + 回写 runtime 层（自动生成层）──────────────────────────────────
python3 - "$CONFIG" "$LISTEN" "$IMAGE" <<'PYEOF'
import datetime, json, subprocess, sys, time
import yaml

cfg_path, listen, image = sys.argv[1], int(sys.argv[2]), sys.argv[3]
doc = yaml.safe_load(open(cfg_path, encoding="utf-8"))
now = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(timespec="seconds")

INIT_BODY = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"deploy-probe","version":"0"}}}'

def curl_code(url, mcp_probe=False):
    cmd = ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}", "--max-time", "5"]
    if mcp_probe:
        cmd += ["-X", "POST", "-H", "Content-Type: application/json",
                "-H", "Accept: application/json, text/event-stream", "-d", INIT_BODY]
    cmd.append(url)
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=8).stdout.strip()
    except Exception:
        return "000"

# 等待 Caddy 就绪（supervisord 拉起需要数秒；最多 40s）
for _ in range(20):
    if curl_code(f"http://127.0.0.1:{listen}/healthz") == "200":
        break
    time.sleep(2)

health = {}
healthz = curl_code(f"http://127.0.0.1:{listen}/healthz")
health["_healthz"] = "ok" if healthz == "200" else f"fail http {healthz}"
for ep in doc["config"].get("endpoints", []):
    n, iid = ep["service"], ep.get("instance", "default")
    route = ep.get("route", f"/mcp/{n}" if iid == "default" else f"/mcp/{n}-{iid}")
    code = curl_code(f"http://127.0.0.1:{listen}{route}", mcp_probe=True)
    health[f"{n}/{iid}"] = "route-ok" if code == "200" else f"fail http {code}"

rt = doc.setdefault("runtime", {})
rt["updated"] = now
rt["image_resolved"] = image
rt["last_deploy"] = now
rt["endpoints_health"] = health
doc["meta"]["generated"] = now
doc["meta"]["generator"] = "deploy-up.sh"
with open(cfg_path, "w", encoding="utf-8") as f:
    yaml.safe_dump(doc, f, allow_unicode=True, sort_keys=False, default_flow_style=False)
os_mode = 0o600
try:
    import os
    os.chmod(cfg_path, os_mode)
except Exception:
    pass
print("[deploy] runtime 层已回写：")
print(json.dumps(health, ensure_ascii=False, indent=2))
if all(v == "ok" or v == "route-ok" for v in health.values()):
    print(f"[deploy] 服务稳定。建议推送备份：bash tools/backup-config.sh {cfg_path}")
else:
    print("[deploy] 存在未通过探测的端点（见上）；修复后再推送备份。")
PYEOF
