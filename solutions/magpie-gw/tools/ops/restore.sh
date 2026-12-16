#!/usr/bin/env bash
# =============================================================================
# magpie-gw/tools/ops/restore.sh —— magpie-gw 一键还原适配层（docs/15 §4 通用契约）
#
# 用法:
#   tools/ops/restore.sh [L1|L2|L3|L4] [--dry-run] [--json] [--yes]
#                    [--config backup|fresh|<配置文件>] [--source <配置文件>]
#     L1 重启服务容器（保留数据卷）          L2 原位重建（默认 → redeploy upgrade）
#     L3 全栈重建（→ redeploy reset 删数据卷，破坏性）  L4 从备份仓全新重建（套件 install）
#     --dry-run   只打印将执行的命令与全部前置检查结论，零部署面变更
#     --json      机器可读还原报告（stdout 仅输出一份 JSON，schema=restore-report/1）
#     --yes       非交互确认破坏性等级（L3/L4 必需，否则退出 64）
#     --config    显式指定配置来源（backup=备份仓最新 / fresh=保持现配置 / 文件路径）
#     --source    等价 --config <文件路径>
#
# 复用既有能力（薄壳，不复制实现）:
#   L1 → deploy/deploy-up.sh restart；L2 → tools/runtime/redeploy-gw.sh upgrade --config fresh --yes
#   L3 → tools/runtime/redeploy-gw.sh reset --config fresh --yes；L4 → deploy-suite:kit 套件镜像（--scheme magpie-gw）
#   配置链 → tools/ops/fetch-config.sh + tools/ops/validate-backup-config.sh
#   门槛 → tools/runtime/verify.sh all（PASS>0 且 FAIL=0 才算全绿）
#
# 配置来源链（缺省自动）: 现配置 deploy/config.yaml（软链唯一配置源）→ 备份仓最新
#   → fresh 不参与自动链。链全落空或校验失败 → 退出 2，零变更。
#   落位: 快照经 fetch-config.sh 直落 config.yaml（v20-P2 一份化口径；旧 cfg_link remote 双文件语义退役）。
#
# 已知集成风险（真实还原前须在役确认）: redeploy-gw.sh v1.0 仍读旧态 deploy/gw-state.yaml，
#   v20-P2 配置一份化后该文件由 cfg_migrate_legacy 迁移退役；若在役机已迁移，redeploy
#   路径需先与一份化口径对齐（见 docs/15 附录·待在役验证）。
#
# 退出码: 0 成功/幂等 no-op/dry-run 通过 | 1 用法或前置检查失败
#   2 配置链全落空或校验失败 | 3 容器动作执行失败
#   4 verify 未过且回滚成功 | 5 verify 未过且回滚失败（L4 无回滚语义）
#   6 还原锁冲突 | 64 非交互 L3/L4 未显式 --yes | 130 操作者中止
#
# 幂等: /run/devbox/restore.lock（flock 独占，不可用时回落 /tmp）；
#   L1-L3 且 verify 全绿且落位配置与 pre-restore 备份一致 → no-op 成功退出。
# 安全: 还原前先备份现配置至 out/pre-restore-<ts>.yaml；verify 未过即回滚
#   （还原 pre-restore 配置 + L2 重建 + 复 verify）。
# 注入 seam（仅供离线 bats 测试，生产勿用）:
#   RESTORE_LOCK 锁路径覆盖 | RESTORE_VERIFY_CMD 覆盖 verify 命令
#   RESTORE_EXEC_CMD 包装全部真实命令执行（argv1=计划命令串）
# 阈值: MAGPIE_RESTORE_MIN_DISK_GB（默认 20）/ MAGPIE_RESTORE_READY_TIMEOUT（默认 120s）
# =============================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 1

SOLUTION="magpie-gw"
PROJECT="magpie-gw"
CONFIG_LINK="deploy/config.yaml"
CONFIG_REMOTE="deploy/remote-config.yaml"
STATE_LEGACY="deploy/gw-state.yaml"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="out/restore-$STAMP.log"
PRE_BAK="out/pre-restore-$STAMP.yaml"
VERIFY_OUT="out/restore-$STAMP.verify.txt"
TMPD="$(mktemp -d "${TMPDIR:-/tmp}/restore-$SOLUTION.XXXXXX")"
T_CHECKS="$TMPD/checks.tsv"; T_ITEMS="$TMPD/items.tsv"; T_SKIP="$TMPD/skipped.tsv"
T_BC="$TMPD/before_containers.txt"; T_BV="$TMPD/before_volumes.txt"
LOCK_FILE="${RESTORE_LOCK:-/run/devbox/restore.lock}"

LEVEL="L2"; DRY=0; JSON=0; YES=0; CFG_SPEC=""; SRC_FILE=""
RESULT=""; VERIFIED="unverified"; VERIFY_PASS=0; VERIFY_FAIL=0
CONFIG_SRC_LEVEL=""; CONFIG_SRC_DETAIL=""
RESULT_CONFIG=""
ROLLBACK="not_applicable"; ROLLBACK_DETAIL=""
CONFIG_PLACED=0; FRESH_PLAN=0; PRECHECK_FAIL=0; PRECHECK_LOCAL_FAIL=0
CFG_SHA_BEFORE=""; CFG_SHA_AFTER=""
ACTION_DESC=""; PLANNED_CMDS=(); ROLLBACK_CMDS=()

mkdir -p out
trap 'rm -rf "$TMPD"' EXIT
trap 'log "收到 SIGINT，中止"; finish 130 aborted' INT

# ---------- 基础 ----------
log() { printf '[restore] %s %s\n' "$(date '+%H:%M:%S')" "$*" | tee -a "$LOG" 1>&2; }
sha_file() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
chk() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$T_CHECKS" 2>/dev/null || true; \
        printf '[restore]   [%s] %s —— %s\n' "$2" "$1" "$3" | tee -a "$LOG" 1>&2; }
add_item() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$T_ITEMS" 2>/dev/null || true; }
skip_level() { printf '%s\t%s\n' "$1" "$2" >> "$T_SKIP" 2>/dev/null || true; \
               log "  来源链跳过 [$1] $2"; }

usage() {
  cat >&2 <<'EOF'
用法: tools/ops/restore.sh [L1|L2|L3|L4] [--dry-run] [--json] [--yes]
                [--config backup|fresh|<配置文件>] [--source <配置文件>]
  L1 重启服务容器 | L2 原位重建(默认,redeploy upgrade) | L3 全栈重建(redeploy reset,删卷)
  L4 备份仓全新重建(套件 install)
退出码: 0 成功/no-op/dry-run | 1 用法或前置检查 | 2 配置链落空 | 3 动作失败
        4 回滚成功 | 5 回滚失败 | 6 锁冲突 | 64 非交互未--yes | 130 中止
EOF
}
usage_exit() { usage >&2; log "参数错误: $*"; finish 1 failed; }

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      L1|L2|L3|L4) LEVEL="$1";;
      --dry-run) DRY=1;;
      --json) JSON=1;;
      --yes) YES=1;;
      --config) [ $# -ge 2 ] || usage_exit "--config 需要值"; CFG_SPEC="$2"; shift;;
      --source) [ $# -ge 2 ] || usage_exit "--source 需要值"; SRC_FILE="$2"; shift;;
      -h|--help) usage; exit 0;;
      *) usage_exit "未知参数 $1";;
    esac
    shift
  done
  case "$LEVEL" in L1|L2|L3|L4) ;; *) usage_exit "非法等级 $LEVEL";; esac
}

# ---------- JSON 报告 ----------
emit_json() {
  python3 - "$1" "$SOLUTION" "$LEVEL" "$DRY" "$RESULT" \
    "$CONFIG_SRC_LEVEL" "$CONFIG_SRC_DETAIL" "$VERIFIED" "$VERIFY_PASS" "$VERIFY_FAIL" \
    "$ROLLBACK" "$ROLLBACK_DETAIL" "$LOG" "$STAMP" \
    "$T_CHECKS" "$T_ITEMS" "$T_SKIP" "$T_BC" "$T_BV" \
    "$CFG_SHA_BEFORE" "$CFG_SHA_AFTER" "$PRE_BAK" <<'PY'
import json, sys, os
(rc, solution, level, dry, result, cfg_level, cfg_detail, verified, vp, vf,
 rb, rbd, logf, ts, t_checks, t_items, t_skip, t_bc, t_bv,
 sha_before, sha_after, pre_bak) = sys.argv[1:]
def tsv3(p):
    out = []
    if os.path.exists(p):
        for line in open(p, encoding="utf-8"):
            line = line.rstrip("\n")
            if not line.strip():
                continue
            a = line.split("\t")
            if len(a) == 3:
                out.append({"name": a[0], "status": a[1], "detail": a[2]})
    return out
def tsv2(p):
    out = []
    if os.path.exists(p):
        for line in open(p, encoding="utf-8"):
            line = line.rstrip("\n")
            if not line.strip():
                continue
            a = line.split("\t")
            if len(a) >= 2:
                out.append({"level": a[0], "reason": "	".join(a[1:])})
    return out
def lines(p):
    if os.path.exists(p) and os.path.getsize(p) > 0:
        return [l.rstrip("\n") for l in open(p, encoding="utf-8")]
    return []
report = {
    "schema": "restore-report/1",
    "solution": solution,
    "level": level,
    "dry_run": dry == "1",
    "result": result,
    "exit_code": int(rc),
    "started_at": ts,
    "log_file": logf,
    "config": {
        "source_level": cfg_level or None,
        "source_detail": cfg_detail or None,
        "sha256_before": sha_before or None,
        "sha256_after": sha_after or None,
        "pre_restore_backup": pre_bak if os.path.exists(pre_bak) else None,
        "skipped_levels": tsv2(t_skip),
    },
    "checks": tsv3(t_checks),
    "verify": {"status": verified, "pass": int(vp), "fail": int(vf)},
    "rollback": {"triggered": rb != "not_applicable", "result": rb, "detail": rbd or None},
    "before": {"containers": lines(t_bc), "volumes": lines(t_bv)},
    "items": tsv3(t_items),
}
json.dump(report, sys.stdout, ensure_ascii=False, indent=2)
sys.stdout.write("\n")
PY
}

finish() {
  local rc="$1"; RESULT="$2"
  [ -e "$CONFIG_LINK" ] && CFG_SHA_AFTER="$(sha_file "$CONFIG_LINK")"
  log "==================== 还原报告 (magpie-gw) ===================="
  log "等级/模式 : $LEVEL$( [ "$DRY" = 1 ] && printf ' (dry-run)' )"
  log "结果      : $RESULT（exit $rc）"
  [ -n "$CONFIG_SRC_LEVEL" ] && log "配置来源  : $CONFIG_SRC_LEVEL —— $CONFIG_SRC_DETAIL"
  log "verify    : $VERIFIED（PASS=$VERIFY_PASS FAIL=$VERIFY_FAIL）"
  log "回滚      : $ROLLBACK${ROLLBACK_DETAIL:+ —— $ROLLBACK_DETAIL}"
  log "日志      : $LOG"
  [ "$JSON" = 1 ] && emit_json "$rc"
  exit "$rc"
}

# ---------- 锁 ----------
lock_acquire() {
  local lockdir; lockdir="$(dirname "$LOCK_FILE")"
  if ! mkdir -p "$lockdir" 2>/dev/null; then
    LOCK_FILE="${TMPDIR:-/tmp}/devbox-restore.lock"
    log "  $lockdir 不可创建，锁回落至 $LOCK_FILE"
  fi
  if ! exec 9<>"$LOCK_FILE"; then
    chk "锁" FAIL "$LOCK_FILE 不可写"; finish 1 failed
  fi
  if ! flock -n 9; then
    chk "锁" FAIL "并发还原进行中（$LOCK_FILE 被占用）"; finish 6 aborted
  fi
  local old old_pid
  old="$(cat <&9 2>/dev/null || true)"
  if [ -n "$old" ]; then
    old_pid="$(printf '%s' "$old" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("pid",""))
except Exception: print("")' 2>/dev/null || true)"
    if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
      log "  注意: 锁残留活动 pid=$old_pid 记录（其已不持有 flock），本次接管继续"
    else
      log "  陈旧锁接管: $LOCK_FILE 存在残留记录${old_pid:+（pid=$old_pid 已退出）}，已覆盖"
    fi
  fi
  printf '{"solution":"%s","pid":%d,"started_at":"%s","level":"%s"}\n' \
    "$SOLUTION" "$$" "$(date -Iseconds)" "$LEVEL" > "$LOCK_FILE"
  chk "锁" PASS "$LOCK_FILE"
}

# ---------- 前置检查 ----------
precheck_surface() {
  local miss=0 f
  for f in deploy/deploy-up.sh tools/runtime/redeploy-gw.sh tools/ops/fetch-config.sh \
           tools/ops/validate-backup-config.sh tools/runtime/verify.sh; do
    [ -e "$f" ] || { chk "部署面完整性" FAIL "缺少 $f"; miss=1; }
  done
  # v27 T-S1：L4 重建改由 deploy-suite:kit 套件镜像执行（镜像拉取失败在执行步显式报错；
  # 原仓内 deploy-kit/installer/install.sh 断言随方案级 deploy-kit 目录退役删除）
  command -v docker >/dev/null 2>&1 || { chk "部署面完整性" FAIL "docker 不可用"; miss=1; }
  [ "$miss" = 0 ] && chk "部署面完整性" PASS "deploy-up/redeploy/fetch/validate/verify 工具面完整"
  return $miss
}

fetch_backup_config() {
  local out="$TMPD/config-from-backup.yaml"
  if MAGPIE_GW_WORK="$TMPD/fetch" bash tools/ops/fetch-config.sh >>"$LOG" 2>&1 \
     && [ -s "$TMPD/fetch/config.yaml" ]; then
    cp -f "$TMPD/fetch/config.yaml" "$out"
    printf '%s' "$out"; return 0
  fi
  return 1
}

precheck_remote() {
  local need_remote=0
  if [ "$CFG_SPEC" = "backup" ]; then need_remote=1
  elif [ -z "$CFG_SPEC" ] && [ ! -e "$CONFIG_LINK" ]; then need_remote=1
  fi
  if [ "$need_remote" = 0 ]; then
    chk "备份仓可达" SKIP "来源链不含远端"; return 0
  fi
  local probe
  if probe="$(fetch_backup_config)" && [ -s "$probe" ]; then
    chk "备份仓可达" PASS "fetch-config 探测成功"; return 0
  fi
  chk "备份仓可达" FAIL "fetch-config 探测失败（token/网络/仓参数，详见 $LOG）"
  return 1
}

pre_restore_backup() {
  if [ ! -e "$CONFIG_LINK" ]; then
    chk "pre-restore备份" SKIP "无现有配置（$CONFIG_LINK 不存在）"; return 0
  fi
  if cp -Lf "$CONFIG_LINK" "$PRE_BAK" && chmod 600 "$PRE_BAK" 2>/dev/null; then
    chk "pre-restore备份" PASS "$CONFIG_LINK -> $PRE_BAK"; return 0
  fi
  chk "pre-restore备份" FAIL "复制失败（中止，未做任何变更）"; return 1
}

precheck_disk() {
  local threshold="${MAGPIE_RESTORE_MIN_DISK_GB:-20}"
  command -v docker >/dev/null 2>&1 || { chk "磁盘水位" SKIP "docker 不可用"; return 0; }
  local root avail_gb
  root="$(docker info -f '{{.DockerRootDir}}' 2>/dev/null || echo /var/lib/docker)"
  avail_gb="$(df -BG --output=avail "$root" 2>/dev/null | tail -n1 | tr -dc '0-9')"
  if [ -z "$avail_gb" ]; then
    chk "磁盘水位" SKIP "无法获取 docker 根分区可用空间"; return 0
  fi
  if [ "$avail_gb" -ge "$threshold" ]; then
    chk "磁盘水位" PASS "可用 ${avail_gb}GB ≥ 阈值 ${threshold}GB"; return 0
  fi
  chk "磁盘水位" FAIL "可用 ${avail_gb}GB < 阈值 ${threshold}GB（防止重建中途磁盘耗尽）"
  return 1
}

confirm_destructive() {
  case "$LEVEL" in L3|L4) ;; *) return 0;; esac
  if [ "$DRY" = 1 ]; then
    chk "破坏性确认" SKIP "dry-run：真实执行要求 --yes 或交互确认"; return 0
  fi
  if [ "$YES" = 1 ]; then
    chk "破坏性确认" PASS "--yes 显式确认（$ACTION_DESC）"; return 0
  fi
  if [ -t 0 ]; then
    local ans
    log "即将执行 $LEVEL：$ACTION_DESC（删除数据卷）。输入 yes 继续，其他任意内容中止："
    read -r ans
    if [ "$ans" = "yes" ] || [ "$ans" = "y" ]; then
      chk "破坏性确认" PASS "交互确认"; return 0
    fi
    chk "破坏性确认" SKIP "操作者拒绝"; log "操作者中止"
    finish 130 aborted
  fi
  chk "破坏性确认" FAIL "非交互 L$LEVEL 未显式 --yes"
  finish 64 aborted
}

before_state() {
  docker ps --format '{{.Names}}' --filter "label=com.docker.compose.project=$PROJECT" \
    > "$T_BC" 2>>"$LOG" || true
  docker volume ls --format '{{.Name}}' --filter "label=com.docker.compose.project=$PROJECT" \
    > "$T_BV" 2>>"$LOG" || true
  local nc nv
  nc="$(wc -l < "$T_BC" 2>/dev/null || echo 0)"; nv="$(wc -l < "$T_BV" 2>/dev/null || echo 0)"
  chk "变更前快照" PASS "容器 $nc / 卷 $nv（JSON before 块与 $LOG 可查）"
  log "  变更前容器: $(paste -sd, "$T_BC" 2>/dev/null)"
  log "  变更前卷  : $(paste -sd, "$T_BV" 2>/dev/null)"
}

# ---------- 配置链 ----------
cfg_validate() {
  local out
  out="$(bash tools/ops/validate-backup-config.sh "$1" 2>&1)"
  local rc=$?
  [ -n "$out" ] && printf '%s\n' "$out" >> "$LOG"
  return $rc
}

config_is_local() {
  # deploy/config.yaml 为指向方案内 local-config.yaml/remote-config.yaml 的软链 → 本地现配置
  [ -e "$CONFIG_LINK" ] || return 1
  local tgt
  tgt="$(readlink -f "$CONFIG_LINK" 2>/dev/null || true)"
  case "$tgt" in
    "$ROOT"/deploy/local-config.yaml|"$ROOT"/deploy/remote-config.yaml|"$ROOT"/deploy/config.yaml) return 0;;
    *) [ -n "$tgt" ] && [ -f "$tgt" ] && return 0 || return 1;;
  esac
}

chain_fresh() {
  if [ "$DRY" = 1 ]; then
    CONFIG_SRC_LEVEL="fresh"
    CONFIG_SRC_DETAIL="保持现配置不动（动作由 redeploy --config fresh 落实）"
    FRESH_PLAN=1
    return 0
  fi
  CONFIG_SRC_LEVEL="fresh"
  CONFIG_SRC_DETAIL="保持现配置不动（动作由 redeploy --config fresh 落实）"
  RESULT_CONFIG=""
  return 0
}

pick_config() {
  local cand=""
  [ -n "$SRC_FILE" ] && CFG_SPEC="$SRC_FILE"
  case "$CFG_SPEC" in
    "")
      ;;
    fresh)
      chain_fresh; return $?
      ;;
    backup)
      if cand="$(fetch_backup_config)" && cfg_validate "$cand"; then
        RESULT_CONFIG="$cand"
        CONFIG_SRC_LEVEL="backup"; CONFIG_SRC_DETAIL="$cand（备份仓最新）"
        return 0
      fi
      skip_level "backup" "备份仓获取或校验失败"
      return 2
      ;;
    *)
      if [ ! -f "$CFG_SPEC" ]; then log "配置文件不存在: $CFG_SPEC"; return 2; fi
      if cfg_validate "$CFG_SPEC"; then
        RESULT_CONFIG="$CFG_SPEC"
        CONFIG_SRC_LEVEL="explicit"; CONFIG_SRC_DETAIL="$CFG_SPEC（显式指定）"
        return 0
      fi
      log "显式配置未过校验: $CFG_SPEC"; return 2
      ;;
  esac
  # 自动链: 现配置 → 备份仓 → (fresh 不参与自动链)
  if config_is_local; then
    if cfg_validate "$CONFIG_LINK"; then
      RESULT_CONFIG="$CONFIG_LINK"
      CONFIG_SRC_LEVEL="local"; CONFIG_SRC_DETAIL="$CONFIG_LINK（本地现配置）"
      return 0
    fi
    skip_level "local" "现配置未过校验（$CONFIG_LINK）"
  else
    skip_level "local" "无现配置（$CONFIG_LINK 不存在）"
  fi
  if cand="$(fetch_backup_config)" && cfg_validate "$cand"; then
    RESULT_CONFIG="$cand"
    CONFIG_SRC_LEVEL="backup"; CONFIG_SRC_DETAIL="$cand（备份仓最新）"
    return 0
  fi
  skip_level "backup" "备份仓不可达/获取失败/校验未过"
  skip_level "fresh" "不参与自动链（需显式 --config fresh）"
  return 2
}

place_config() {
  # fresh 模式：配置不动，交由 redeploy --config fresh 落实
  if [ "$CONFIG_SRC_LEVEL" = "fresh" ]; then
    chk "配置落位" SKIP "fresh：保持现配置"; return 0
  fi
  [ -n "${RESULT_CONFIG:-}" ] || return 0
  local src_abs
  case "$RESULT_CONFIG" in /*) src_abs="$RESULT_CONFIG";; *) src_abs="$ROOT/$RESULT_CONFIG";; esac
  if [ "$(readlink -f "$src_abs" 2>/dev/null)" = "$(readlink -f "$CONFIG_LINK" 2>/dev/null)" ]; then
    chk "配置落位" PASS "来源与目标相同，跳过"; return 0
  fi
  mkdir -p "$(dirname "$CONFIG_REMOTE")" 2>/dev/null || true
  if ! cp -f "$src_abs" "$CONFIG_REMOTE"; then
    chk "配置落位" FAIL "复制到 $CONFIG_REMOTE 失败"; return 1
  fi
  chmod 600 "$CONFIG_REMOTE" 2>/dev/null || true
  if ln -sfn "$(basename "$CONFIG_REMOTE")" "$CONFIG_LINK" \
     && cfg_validate "$CONFIG_LINK"; then
    CONFIG_PLACED=1
    chk "配置落位" PASS "$RESULT_CONFIG -> $CONFIG_REMOTE → $CONFIG_LINK（软链）"
    return 0
  fi
  chk "配置落位" FAIL "软链或落位后校验失败"; return 1
}

restore_pre_config() {
  [ -f "$PRE_BAK" ] || return 0
  if cp -f "$PRE_BAK" "$CONFIG_REMOTE" && ln -sfn "$(basename "$CONFIG_REMOTE")" "$CONFIG_LINK"; then
    log "  已还原 pre-restore 配置（$CONFIG_REMOTE → $CONFIG_LINK）"
    return 0
  fi
  return 1
}

# ---------- 动作与执行 ----------
set_actions() {
  case "$LEVEL" in
    L1)
      ACTION_DESC="重启服务容器（deploy-up.sh restart，保留数据卷）"
      PLANNED_CMDS=("bash deploy/deploy-up.sh restart")
      ROLLBACK_CMDS=("bash tools/runtime/redeploy-gw.sh upgrade --config fresh --yes")
      ;;
    L2)
      ACTION_DESC="原位重建（redeploy-gw.sh upgrade --config fresh，只重建应用容器）"
      PLANNED_CMDS=("bash tools/runtime/redeploy-gw.sh upgrade --config fresh --yes")
      ROLLBACK_CMDS=("bash tools/runtime/redeploy-gw.sh upgrade --config fresh --yes")
      ;;
    L3)
      ACTION_DESC="全栈重建（redeploy-gw.sh reset --config fresh，删数据卷）"
      PLANNED_CMDS=("bash tools/runtime/redeploy-gw.sh reset --config fresh --yes")
      ROLLBACK_CMDS=("bash tools/runtime/redeploy-gw.sh upgrade --config fresh --yes")
      ;;
    L4)
      ACTION_DESC="从备份仓全新重建（deploy-suite:kit 套件安装，待在役验证）"
      PLANNED_CMDS=("docker run --rm -v \"\${MAGPIE_GW_WORK:-\$HOME/.magpie-gw}\":/work -v /var/run/docker.sock:/var/run/docker.sock ghcr.io/zeek-zhao/deploy-suite:kit --scheme magpie-gw")
      ROLLBACK_CMDS=()
      ;;
  esac
}

run_cmd_logged() {
  log "  \$ $1"
  printf '\n$ %s\n' "$1" >> "$LOG" 2>/dev/null || true
  [ "$DRY" = 1 ] && return 0
  if [ -n "${RESTORE_EXEC_CMD:-}" ]; then
    if "$RESTORE_EXEC_CMD" "$1" >>"$LOG" 2>&1; then return 0; fi
    log "  注入执行器退出非零（详见 $LOG）"; return 1
  fi
  if bash -c "$1" >>"$LOG" 2>&1; then return 0; fi
  log "  命令失败（详见 $LOG）"; return 1
}

wait_ready() {
  local timeout="${MAGPIE_RESTORE_READY_TIMEOUT:-120}"
  log "就绪等待（上限 ${timeout}s，redeploy/deploy-up 内部已含等待）..."
  local i=0 c
  while [ "$i" -lt "$timeout" ]; do
    c="$(docker exec magpie-gw-caddy wget -q -T 2 -O /dev/null http://127.0.0.1:3430/ 2>/dev/null; echo $?)"
    [ "$c" = "0" ] && { log "  magpie 上游就绪"; return 0; }
    sleep 5; i=$((i + 5))
  done
  log "  就绪等待超时（交由 verify 判定）"; return 1
}

run_verify() {
  local out="$VERIFY_OUT"
  : > "$out" 2>/dev/null || true
  if [ -n "${RESTORE_VERIFY_CMD:-}" ]; then
    log "  [verify:注入] $RESTORE_VERIFY_CMD"
    "$RESTORE_VERIFY_CMD" > "$out" 2>&1
  else
    bash tools/runtime/verify.sh all > "$out" 2>&1
  fi
  grep -E '^\s*\[(PASS|FAIL|LIMIT)\]' "$out" >> "$LOG" 2>/dev/null || true
  while IFS= read -r t; do [ -n "$t" ] && add_item "$t" PASS ""; done \
    < <(sed -n 's/^[[:space:]]*\[PASS\][[:space:]]*\(.*\)$/\1/p' "$out")
  while IFS= read -r t; do [ -n "$t" ] && add_item "$t" LIMIT ""; done \
    < <(sed -n 's/^[[:space:]]*\[LIMIT\][[:space:]]*\(.*\)$/\1/p' "$out")
  while IFS= read -r t; do [ -n "$t" ] && add_item "$t" FAIL ""; done \
    < <(sed -n 's/^[[:space:]]*\[FAIL\][[:space:]]*\(.*\)$/\1/p' "$out")
  VERIFY_PASS="$(grep -cE '^\s*\[PASS\]' "$out" 2>/dev/null || true)"
  VERIFY_FAIL="$(grep -cE '^\s*\[FAIL\]' "$out" 2>/dev/null || true)"
  if [ "${VERIFY_FAIL:-0}" -eq 0 ] && [ "${VERIFY_PASS:-0}" -gt 0 ]; then
    VERIFIED="pass"; log "  verify: PASS=$VERIFY_PASS FAIL=$VERIFY_FAIL → 全绿"
    return 0
  fi
  VERIFIED="fail"; log "  verify: PASS=$VERIFY_PASS FAIL=$VERIFY_FAIL → 未过全绿门槛"
  return 1
}

do_rollback() {
  ROLLBACK="in_progress"
  log "verify 未过，开始回滚（还原 pre-restore 配置 + L2 重建 + 复 verify）..."
  if [ "$CONFIG_PLACED" = 1 ]; then
    restore_pre_config || { ROLLBACK="failed"; ROLLBACK_DETAIL="配置还原失败"; return 1; }
  fi
  local ok=1 c
  for c in ${ROLLBACK_CMDS[@]+"${ROLLBACK_CMDS[@]}"}; do
    run_cmd_logged "$c" || { ok=0; break; }
  done
  if [ "$ok" = 0 ]; then
    ROLLBACK="failed"; ROLLBACK_DETAIL="重建命令失败"; return 1
  fi
  wait_ready || true
  if run_verify; then
    ROLLBACK="success"; ROLLBACK_DETAIL="pre-restore 配置已还原且复验通过"
    return 0
  fi
  ROLLBACK="failed"; ROLLBACK_DETAIL="回滚后 verify 仍未过"
  return 1
}

# ---------- 主流程 ----------
main() {
  parse_args "$@"
  mkdir -p out
  log "== magpie-gw restore 开始 level=$LEVEL dry=$DRY json=$JSON =="
  lock_acquire
  precheck_surface || PRECHECK_LOCAL_FAIL=1
  precheck_remote  || PRECHECK_FAIL=1
  if [ "$DRY" = 1 ]; then
    chk "pre-restore备份" SKIP "dry-run：跳过落盘（真实执行将备份至 $PRE_BAK）"
  else
    pre_restore_backup || finish 1 failed
  fi
  precheck_disk || PRECHECK_LOCAL_FAIL=1
  [ "$PRECHECK_LOCAL_FAIL" = 1 ] && finish 1 failed
  [ "$PRECHECK_FAIL" = 1 ] && finish 2 fetch-failed   # 仅备份仓链失败 → §4.3 码2
  [ -e "$CONFIG_LINK" ] && CFG_SHA_BEFORE="$(sha_file "$CONFIG_LINK")"
  RESULT_CONFIG=""
  pick_config || finish 2 failed
  set_actions
  confirm_destructive
  if [ "$DRY" = 1 ]; then
    local c
    for c in ${PLANNED_CMDS[@]+"${PLANNED_CMDS[@]}"}; do run_cmd_logged "$c"; done
    finish 0 dry-run-ok
  fi
  place_config || finish 2 failed
  before_state
  # 幂等 no-op 门（L1-L3）：verify 全绿且配置与 pre-restore 备份一致
  if [ "$LEVEL" != "L4" ] && [ -f "$PRE_BAK" ] && [ "$CONFIG_PLACED" = 1 ]; then
    if run_verify && [ "$(sha_file "$CONFIG_REMOTE")" = "$(sha_file "$PRE_BAK")" ]; then
      chk "幂等检查" PASS "verify 全绿且配置与来源一致 → no-op"
      finish 0 success
    fi
  fi
  local act_rc=0 c
  for c in ${PLANNED_CMDS[@]+"${PLANNED_CMDS[@]}"}; do
    run_cmd_logged "$c" || { act_rc=1; break; }
  done
  if [ "$act_rc" = 1 ]; then
    chk "容器动作" FAIL "$ACTION_DESC（详见 $LOG）"
    finish 3 failed
  fi
  chk "容器动作" PASS "$ACTION_DESC"
  wait_ready || true
  if run_verify; then
    finish 0 success
  fi
  if [ "$LEVEL" = "L4" ]; then
    chk "verify" FAIL "L4 无回滚语义（全新重建后仍未全绿）"
    finish 5 failed
  fi
  if do_rollback; then
    finish 4 rolled_back
  fi
  finish 5 failed
}

main "$@"
