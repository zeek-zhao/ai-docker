#!/usr/bin/env bash
# =============================================================================
# wait-digest.sh —— 等待上游镜像内容 tag 在 registry 就绪（IMG-LAYER-002）
# 用途：PR 触发时 devbox-ts/devbox-dsh 与 devbox-ssh 并行启动，而前两者 FROM
#       devbox:ssh 的 digest 固定引用——必须等 ssh 内容 tag 推送完成后才能解析。
# 用法: wait-digest.sh <image:tag> [超时秒，默认 2400] [轮询间隔秒，默认 60]
# 退出：0=就绪（stdout 输出 manifest digest）；1=超时未就绪。
# 注意：要求调用方已完成 registry 登录（workflow 中置于「登录 GHCR」之后）。
# =============================================================================
set -euo pipefail
REF="${1:?usage: wait-digest.sh <image:tag> [timeout_s] [interval_s]}"
TIMEOUT="${2:-2400}"
INTERVAL="${3:-60}"
START="$(date +%s)"
while true; do
  DIG="$(docker buildx imagetools inspect "${REF}" --raw 2>/dev/null | sha256sum | awk '{print $1}')"
  if [ -n "${DIG}" ] && [ "${DIG}" != "$(printf '' | sha256sum | awk '{print $1}')" ]; then
    echo "[wait-digest] ${REF} 就绪 digest=sha256:${DIG}"
    exit 0
  fi
  NOW="$(date +%s)"
  if [ $((NOW - START)) -ge "${TIMEOUT}" ]; then
    echo "[wait-digest][FATAL] 等待 ${REF} 超时（${TIMEOUT}s）——上游构建未完成或镜像不存在" >&2
    exit 1
  fi
  echo "[wait-digest] ${REF} 尚未就绪，${INTERVAL}s 后重试（已等 $((NOW - START))s）"
  sleep "${INTERVAL}"
done
