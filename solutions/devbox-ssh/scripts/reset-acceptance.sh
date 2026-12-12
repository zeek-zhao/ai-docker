#!/usr/bin/env bash
# =============================================================================
# reset-acceptance.sh —— devbox-ssh 验收环境一键部署还原（v20-AC 第二步交付）
# 用途：把测试环境恢复到「可复用的初始态」，支撑反复验收（bats 全集/浏览器 E2E/真机手测）。
# 用法：
#   scripts/reset-acceptance.sh                 # 标准还原：清栈清卷 → 重建（指纹命中秒级）→ up → 冒烟
#   scripts/reset-acceptance.sh --keep-data     # 保留工作区数据（data/）仅重启重置配置
#   scripts/reset-acceptance.sh --full          # 连镜像一并重建（不走分层指纹缓存）
#   scripts/reset-acceptance.sh --no-smoke      # 跳过还原后冒烟
# 判定：退出码 0 = 初始态就绪（容器 healthy + smoke 通过）。
# 口径（v20-AC）：所有配置读取唯一来源 deploy-state/devbox-ssh-config.yaml（config-lib.sh）。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

KEEP_DATA=0; FULL=0; SMOKE=1
for a in "$@"; do
  case "$a" in
    --keep-data) KEEP_DATA=1;;
    --full) FULL=1;;
    --no-smoke) SMOKE=0;;
    *) echo "[reset] 未知参数 $a"; exit 1;;
  esac
done

CFG="deploy-state/devbox-ssh-config.yaml"
[ -f "$CFG" ] || { echo "[reset] 缺少唯一配置源 $CFG（参考 devbox-ssh-config.yaml.example）"; exit 1; }
source tools/runtime/config-lib.sh
export CFG_FILE="$PWD/$CFG"
WEB_PORT="$(cfg_get web ports || echo 8000)"

echo "──────────────────────────────────────────────"
echo " devbox-ssh 验收环境还原（keep-data=$KEEP_DATA full=$FULL）"
echo "──────────────────────────────────────────────"

# 1) 清栈清卷（验收镜像/容器/卷全部回收）
echo "[1/6] down -v（清栈清卷）"
docker compose -p devbox down -v --remove-orphans >/dev/null 2>&1 || true
if [ "$KEEP_DATA" != 1 ]; then
  echo "[reset] 清理运行数据目录 data/（--keep-data 可保留）"
  rm -rf data && mkdir -p data
fi

# 2) 重置唯一配置源 generated 段（初始态：无运行态残留）
echo "[2/6] 重置 generated 段"
python3 - "$CFG" <<'PYEOF'
import sys, re
p = sys.argv[1]
s = open(p).read()
def clear(sec):
    global s
    m = re.search(r'^%s:\n((?:[ \t]+.*\n)*)' % sec, s, re.M)
    if not m:
        return
    body = m.group(1)
    nb = re.sub(r':\s*"[^"]*"', ': ""', body)
    nb = re.sub(r':\s*(?![\s"\'{])[^ \n{][^\n]*', ': ""', nb) if False else nb
    s = s[:m.start(1)] + nb + s[m.end(1):]
for sec in ("build", "tailscale", "urls", "images_resolved"):
    clear(sec)
open(p, "w").write(s)
print("[reset] generated 已清零")
PYEOF

# 3) 镜像构建（分层指纹：未变则秒级；--full 强制重建）
echo "[3/6] 镜像构建（$([ "$FULL" = 1 ] && echo 全量 || echo 分层指纹)）"
if [ "$FULL" = 1 ]; then
  bash scripts/build.sh --no-cache 2>/dev/null || bash scripts/build.sh
else
  bash scripts/build.sh
fi

# 4) 拉起栈（唯一配置源 → compose env）
echo "[4/6] compose up -d"
bash deploy-up.sh up -d

# 5) 等待 healthy
echo "[5/6] 等待容器 healthy（最多 180s）"
CNAME="${DEVBOX_NAME:-devbox}"
for i in $(seq 1 60); do
  ST="$(docker inspect -f '{{.State.Health.Status}}' "$CNAME" 2>/dev/null || echo missing)"
  [ "$ST" = "healthy" ] && { echo "[reset] $CNAME healthy"; break; }
  [ $i -eq 60 ] && { echo "[reset][FATAL] 180s 内未 healthy（当前 $ST）"; docker ps --filter "name=$CNAME"; exit 1; }
  sleep 3
done

# 6) 还原后冒烟（初始态可复用性验证）
if [ "$SMOKE" = 1 ]; then
  echo "[6/6] 冒烟验证（smoke.bats，WEB_PORT=$WEB_PORT）"
  WEB_PORT="$WEB_PORT" bash tests/run-tests.sh devbox-ssh smoke.bats
else
  echo "[6/6] 冒烟跳过（--no-smoke）"
fi

echo "──────────────────────────────────────────────"
echo " ✅ 初始态就绪：入口 http/https://127.0.0.1:${WEB_PORT}（tls 开关见唯一配置源 entries.tls）"
echo "    验收入口：bash tests/run-tests.sh devbox-ssh        # 15 文件全集"
echo "──────────────────────────────────────────────"
