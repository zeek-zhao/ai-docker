#!/usr/bin/env bash
# env-check —— .env 配置校验与端口预检（M18/T18.5：compose up 前一键自检）
# 用法：tools/env-check.sh [--env /path/to/.env] [--ports 8080 2222]
# 检查：①关键键存在与格式 ②端口占用预检 ③敏感值非默认弱值提示 ④tailnet 配置一致性提示
set -u
ENV_FILE="${ENV_FILE:-.env}"
PORTS="${PORTS:-8080 2222}"
while [ $# -gt 0 ]; do
  case "$1" in
    --env) ENV_FILE="$2"; shift 2;;
    --ports) PORTS="$2"; shift 2;;
    *) echo "未知参数 $1"; exit 1;;
  esac
done
FAIL=0; WARN=0
say()  { echo "  [通过] $*"; }
warn() { echo "  [警告] $*"; WARN=$((WARN + 1)); }
bad()  { echo "  [失败] $*"; FAIL=$((FAIL + 1)); }

echo "== env-check：$ENV_FILE =="
if [ ! -f "$ENV_FILE" ]; then
  echo "  [失败] $ENV_FILE 不存在（cp .env.example .env 开始配置）"; exit 1
fi
kv() { grep -E "^$1=" "$ENV_FILE" | head -1 | cut -d= -f2- | sed 's/[[:space:]]*#.*$//'; }

# ① 关键键
for k in HOST_UID HOST_GID WEB_PORT SSH_PORT TS_HOSTNAME ENABLE_TAILSCALE ENABLE_DSH ENABLE_MAGPIE; do
  v=$(kv "$k")
  [ -n "$v" ] && say "$k=$v" || { bad "缺少 $k（可参考 .env.example）"; }
done
# uid/gid 数值性
for k in HOST_UID HOST_GID; do
  v=$(kv "$k"); case "$v" in ''|*[!0-9]*) bad "$k 非数字：$v";; esac
done
# ② 弱值提示（仅提示不阻断）
PW=$(kv DEV_PASSWORD); RP=$(kv ROOT_PASSWORD)
for pair in "DEV_PASSWORD:$PW" "ROOT_PASSWORD:$RP"; do
  k="${pair%%:*}"; v="${pair#*:}"
  case "$v" in ""|123|123456|password|admin|root|dev) [ -z "$v" ] && say "$k 留空=启动时随机生成（推荐）" || warn "$k 为弱密码（仅警告放行）";; *) say "$k 已设置非弱密码";; esac
done
# ③ 端口占用预检（宿主侧）
for p in $PORTS; do
  if command -v ss >/dev/null 2>&1 && ss -tln 2>/dev/null | grep -q ":$p "; then
    warn "宿主端口 $p 已被占用（若为旧 devbox 容器可忽略）"
  else
    say "宿主端口 $p 空闲"
  fi
done
# ④ Tailscale 一致性
TS=$(kv TS_HOSTNAME)
[ "$TS" = "devbox" ] || warn "TS_HOSTNAME=$TS 与镜像内置 authkey 绑定的默认名 devbox 不同：改名将触发重新认证（需删旧设备或配置 TAILSCALE_API_KEY 自动清理）"
echo "== 结果：失败 $FAIL / 警告 $WARN =="
exit $([ "$FAIL" -eq 0 ] && echo 0 || echo 1)
