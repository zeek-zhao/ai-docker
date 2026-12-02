#!/bin/sh
# M33 O5：文档追溯自动校验——FM-001 冒烟用例引用与 tests/ 实际用例、配置键与 .env.example 一致性
# CI 门禁用：不一致即退出 1。无外部依赖（POSIX sh + grep）。
set -eu
cd "$(dirname "$0")/.."
FAIL=0

# 1) .env.example 键 vs compose 引用键 双向校验
KEYS_ENV=$(grep -oE '^#[[:space:]]?[A-Z_][A-Z0-9_]*=' .env.example 2>/dev/null  | sed 's/^#[[:space:]]*//' | tr -d '=') || KEYS_ENV=""
if [ -z "$KEYS_ENV" ]; then echo "[trace] 警告：找不到 .env.example，跳过键校验"; else
  for k in $KEYS_ENV; do
    grep -q "$k" docker-compose.yml && continue
    grep -rq "$k" tools/*.sh 2>/dev/null && continue   # 工具脚本运行时键（还原/备份/市场）合法
    echo "[trace] FAIL: .env.example 键 $k 未出现在 docker-compose.yml 且无 tools 引用"; FAIL=1
  done
fi
for k in $(grep -oE '\$\{([A-Z_][A-Z0-9_]*):-' docker-compose.yml | sed 's/\${//;s/:-//' | sort -u); do
  echo "$KEYS_ENV" | grep -qx "$k" && continue
  # 安装器写入键（install.sh 生成 .env）或工具脚本运行时键视为合法来源
  grep -q "$k=" install.sh ../install.sh ../../install.sh 2>/dev/null && continue
  grep -rq "$k" tools/*.sh 2>/dev/null && continue
  echo "[trace] FAIL: compose 键 $k 未登记在 .env.example（且非 install.sh/tools 引用）"; FAIL=1
done

# 2) FM-001 引用的冒烟用例编号必须存在于 tests/
BATS_B=$(cat tests/*.bats ../../tests/*.bats 2>/dev/null | grep -hoE 'B[0-9]+\.[0-9]+' | sort -u || true)
FM_B=$(grep -hoE 'B[0-9]+\.[0-9]+' docs/01-功能全景矩阵.md 2>/dev/null | sort -u || true)
for b in $FM_B; do
  echo "$BATS_B" | grep -qx "$b" || { echo "[trace] FAIL: FM-001 引用用例 $b 在 tests/ 中不存在"; FAIL=1; }
done

# 3) FM-001 引用键存在性提示（WARN 级，人工确认运行时键）
for k in $(grep -oE '[A-Z][A-Z0-9_]{4,}' docs/01-功能全景矩阵.md | sort -u); do
  case "$k" in TS_HOSTNAME|DEV_USER|DEV_PASSWORD|WEB_PORT|SSH_PORT|ENABLE_*|PUBLIC_URL|DEVBOX_*|MAGPIE_*|TS_AUTHKEY|TAILSCALE_*|DSH_*) ;; *) continue;; esac
  grep -qE "^#[[:space:]]*$k=" .env.example || grep -qE "^$k=" .env.example 2>/dev/null || echo "[trace] WARN: FM-001 引用键 $k 不在 .env.example（人工确认是否运行时键）"
done

[ "$FAIL" -eq 0 ] && echo "[trace] OK：文档追溯校验通过" || exit 1
