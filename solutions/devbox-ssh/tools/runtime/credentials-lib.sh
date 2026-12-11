#!/usr/bin/env bash
# =============================================================================
# credentials-lib.sh —— 凭证分场景口径共享库（v8 R1）
#
# 两种场景（由 DEVBOX_PROFILE 判定，默认 local）：
#   · workbuddy：缺配置 → 自动生成 + 持久化(/var/lib/devbox, 600) + 由宿主侧
#                ensure-generated-values.sh 汇总到 values.generated.yaml 并触发备份；
#                已存在则直接复用，重启不变（幂等，V12 验收点）。
#   · local：缺配置 → 交互询问[1/2]；非交互默认随机并持久化；STRICT_SECRETS=1 直接报错退出。
#
# 幂等与持久化是本库的核心：任何凭证都已持久化值为准，绝不覆盖、绝不重复生成。
# 调用方：entrypoint.d/10-base.sh、entrypoint.d/50-magpie.sh（容器内），
#         develop/devbox/workbuddy/scripts/ensure-generated-values.sh（宿主侧）。
#
# 用法：source 本文件后调用 ensure_credential <persist_name> <kind> <env_value> <display_name>
#   成功时凭证值从 stdout 输出（用 val="$(ensure_credential ...)" 捕获）；
#   STRICT 拒绝 / 用户选择退出时返回非 0 并把原因写 stderr（调用方 set -e 下会中止）。
# =============================================================================

# 持久化目录（可用 WB_SECRET_PERSIST_DIR 覆盖，便于宿主侧非 root 调试）
: "${CRED_PERSIST_DIR:="${WB_SECRET_PERSIST_DIR:-/var/lib/devbox}"}"

# 日志：一律走 stderr——凭证值经 stdout 由调用方 $(ensure_credential ...) 捕获，
# 任何 stdout 日志都会污染凭证值（曾导致 UUID 混入日志文本、sed 表达式崩溃）。
# 容器内的 log() 默认写 stdout，故此处不复用它，统一用 stderr 前缀输出。
_cred_log() {
  printf '[cred] %s\n' "$*" >&2
}

# 当前场景：仅 DEVBOX_PROFILE=workbuddy 视为 workbuddy，其余一律 local（安全默认）
cred_profile() {
  case "${DEVBOX_PROFILE:-local}" in
    workbuddy) printf 'workbuddy' ;;
    *)         printf 'local' ;;
  esac
}

# 按类型生成凭证值（仅生成，不持久化）
cred_gen() {
  local kind="$1"
  case "$kind" in
    password)      openssl rand -base64 18 2>/dev/null | tr -d '/+=' ;;
    sharecode)     openssl rand -hex 5 2>/dev/null | tr 'a-f' 'A-F' ;;   # 10 位大写 hex
    gatewaykey)    openssl rand -hex 12 2>/dev/null ;;                    # 24 字符，满足 Magpie key≥16
    webkey)        openssl rand -hex 12 2>/dev/null ;;
    uuid)          cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen 2>/dev/null ;;
    sessionsecret) openssl rand -hex 24 2>/dev/null ;;
    hostname)      cred_ts_hostname_gen ;;
    *)             openssl rand -hex 16 2>/dev/null ;;
  esac
}

# =============================================================================
# v10 A1：Tailscale 机器名生成（§7.2 命名规则）
#   devbox-<宿主短名清洗≤20>-<6位随机>；随机段字符集剔除易混 0/o/1/l（32 字符）；
#   总长≤63，超长截断宿主段、随机段永远完整保留；一旦生成不再变（§7.3）。
# 宿主名来源：TS_HOSTNAME_HOST_SRC 环境变量可覆盖（测试用），默认 hostname -s。
# =============================================================================
_ts_host_src() {
  if [ -n "${TS_HOSTNAME_HOST_SRC:-}" ]; then printf '%s' "$TS_HOSTNAME_HOST_SRC"
  else hostname -s 2>/dev/null || printf 'host'
  fi
}

cred_ts_hostname_clean_host() {
  local h
  h="$(printf '%s' "$(_ts_host_src)" | tr 'A-Z' 'a-z')"
  h="${h%.local}"   # 剥离 mDNS 后缀（'Mac Mini.local' → 'mac mini'）
  h="$(printf '%s' "$h" | sed -E 's/[^a-z0-9-]+/-/g; s/-+/-/g' | cut -c1-20)"
  h="$(printf '%s' "$h" | sed -E 's/^-+//; s/-+$//')"
  [ -n "$h" ] || h="host"
  printf '%s' "$h"
}

cred_ts_hostname_gen() {
  local host rand
  host="$(cred_ts_hostname_clean_host)"
  rand="$(tr -dc '23456789abcdefghjkmnpqrstuvwxyz' </dev/urandom 2>/dev/null | head -c 6)"
  [ "${#rand}" = "6" ] || rand="$(od -An -N6 -tu1 </dev/urandom 2>/dev/null | tr -dc '0-9' | head -c 6)"
  printf 'devbox-%s-%s' "$host" "$rand"
}

# 带锁生成（防并发双进程同时首次生成出不同名字，HN8）：mkdir 原子锁 + 复读持久化值。
# 注意：本函数只负责落盘，不向 stdout 打印值（调用方 ensure_credential 统一输出）。
_ts_hostname_with_lock() {
  local name="$1" val="" try=0
  mkdir -p "$CRED_PERSIST_DIR" 2>/dev/null || true
  chmod 700 "$CRED_PERSIST_DIR" 2>/dev/null || true
  while [ "$try" -lt 20 ]; do
    if mkdir "$CRED_PERSIST_DIR/.lock-$name" 2>/dev/null; then
      val="$(cred_persist_read "$name")"
      if [ -z "$val" ]; then
        val="$(cred_gen hostname)"
        if [ -n "$val" ]; then
          cred_persist_write "$name" "$val" || val=""
        fi
      fi
      rmdir "$CRED_PERSIST_DIR/.lock-$name" 2>/dev/null || true
      [ -n "$val" ] && return 0
      return 1
    fi
    sleep 0.1 2>/dev/null || sleep 1
    try=$((try + 1))
  done
  # 锁竞争超时：以持久化值为准（可能已被并发方写入）
  val="$(cred_persist_read "$name")"
  [ -n "$val" ] && return 0
  return 1
}

# 读持久化值（存在且非空输出，否则空）
cred_persist_read() {
  local pf="$CRED_PERSIST_DIR/$1"
  [ -s "$pf" ] && cat "$pf" || true
}

# 持久化（600），best-effort：失败时告警但不伪造成功
cred_persist_write() {
  local name="$1" val="$2" pf="$CRED_PERSIST_DIR/$1"
  mkdir -p "$CRED_PERSIST_DIR" 2>/dev/null || true
  chmod 700 "$CRED_PERSIST_DIR" 2>/dev/null || true
  printf '%s' "$val" > "$pf" || {
    printf '[cred] 无法写入 %s（权限不足？）\n' "$pf" >&2
    return 1
  }
  chmod 600 "$pf" 2>/dev/null || true
}

# 核心：按场景确保一个凭证有值。优先级：
#   1) 显式环境变量 env_value（调用方传入，来自 values.yaml / -e 注入）
#   2) 持久化文件（重启沿用，幂等）
#   3) 缺失 → 按场景（workbuddy 自动 / local 询问或随机 / STRICT 报错）
# 参数：$1 persist_name  $2 kind  $3 env_value  $4 display_name
ensure_credential() {
  local name="$1" kind="$2" envval="${3:-}" display="${4:-$1}" val=""

  # 1) 显式配置优先
  if [ -n "$envval" ]; then printf '%s' "$envval"; return 0; fi

  # 2) 持久化值复用（幂等，重启不变）；hostname 类走带锁读取（防并发双写）
  if [ "$kind" = "hostname" ]; then
    val="$(cred_persist_read "$name")"
    if [ -n "$val" ]; then printf '%s' "$val"; return 0; fi
  else
    val="$(cred_persist_read "$name")"
    if [ -n "$val" ]; then printf '%s' "$val"; return 0; fi
  fi

  # 3) 缺失：分场景
  case "$(cred_profile)" in
    workbuddy)
      if [ "$kind" = "hostname" ]; then
        # v10 A1：hostname 类带锁生成（防并发双进程各生成各的，HN8）
        if _ts_hostname_with_lock "$name"; then
          _cred_log "workbuddy 已自动生成并持久化 $display（重启沿用）"
          cred_persist_read "$name"
          return 0
        fi
        printf '[cred] workbuddy 生成 %s 失败\n' "$display" >&2
        return 1
      fi
      val="$(cred_gen "$kind")"
      [ -n "$val" ] || { printf '[cred] workbuddy 生成 %s 失败\n' "$display" >&2; return 1; }
      cred_persist_write "$name" "$val" || return 1
      _cred_log "workbuddy 已自动生成并持久化 $display（重启沿用）"
      printf '%s' "$val"
      ;;
    local)
      # STRICT 最高优先：任何交互都不做，直接报错
      if [ "${STRICT_SECRETS:-0}" = "1" ]; then
        printf '[cred] STRICT_SECRETS=1 且缺少 %s（%s），拒绝随机生成。请在 values.yaml 填写。\n' \
          "$display" "$name" >&2
        return 2
      fi
      # 交互环境：按方案 2.3 文案询问 [1/2]
      if [ -t 0 ]; then
        local ans="1"
        printf '未在 values.yaml 读到 %s。\n  [1] 随机生成并持久化（写入 %s，重启沿用）\n  [2] 退出，由我手工填配置\n请选择 [1/2]（非交互环境默认 1；STRICT_SECRETS=1 直接退出）：' \
          "$display" "$CRED_PERSIST_DIR" >&2
        read -r ans || ans="1"
        case "$ans" in
          2|2\ *) printf '[cred] 用户选择退出，请手工填写 %s（%s）后重启。\n' "$display" "$name" >&2; return 3 ;;
          *) ;;  # 空/1/其它 → 随机
        esac
      fi
      if [ "$kind" = "hostname" ]; then
        if _ts_hostname_with_lock "$name"; then
          _cred_log "local 已随机生成并持久化 $display（重启沿用；如需固定请填 values.yaml）"
          cred_persist_read "$name"
          return 0
        fi
        printf '[cred] local 生成 %s 失败\n' "$display" >&2
        return 1
      fi
      val="$(cred_gen "$kind")"
      [ -n "$val" ] || { printf '[cred] local 生成 %s 失败\n' "$display" >&2; return 1; }
      cred_persist_write "$name" "$val" || return 1
      _cred_log "local 已随机生成并持久化 $display（重启沿用；如需固定请填 values.yaml）"
      printf '%s' "$val"
      ;;
  esac
}
