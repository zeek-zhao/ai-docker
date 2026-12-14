#!/usr/bin/env bash
# =============================================================================
# mcp-gw/tools/restore.sh —— mcp-gw 一键还原适配层（docs/15 §4 通用契约）
#
# 用法:
#   tools/restore.sh [L1|L2|L3|L4] [--dry-run] [--json] [--yes]
#                    [--config backup|fresh|<配置文件>] [--source <配置文件>]
#     L1 重启服务容器（保留数据卷）          L2 原位重建（默认，保留数据卷）
#     L3 全栈重建（删除数据卷后重建，破坏性）  L4 从备份仓全新重建（init --from-backup）
#     --dry-run   只打印将执行的命令与全部前置检查结论，零部署面变更
#     --json      机器可读还原报告（stdout 仅输出一份 JSON，schema=restore-report/1）
#     --yes       非交互确认破坏性等级（L3/L4 必需，否则退出 64）
#     --config    显式指定配置来源（backup=备份仓最新 / fresh=交互重新生成 / 文件路径）
#     --source    等价 --config <文件路径>
#
# 配置来源链（缺省自动）: 现配置 deploy/mcp-gw.yaml → 备份仓最新（fetch-config）
#   → fresh 不参与自动链。链全落空或校验失败 → 退出 2，零变更。
#   MCP_GW_CONFIG_FILE 覆盖主配置路径（与 deploy-up.sh 口径一致）。
#
# 退出码: 0 成功/幂等 no-op/dry-run 通过 | 1 用法或前置检查失败
#   2 配置链全落空或校验失败 | 3 容器动作执行失败
#   4 verify 未过且回滚成功 | 5 verify 未过且回滚失败（L4 无回滚语义）
#   6 还原锁冲突 | 64 非交互 L3/L4 未显式 --yes | 130 操作者中止
#
# 幂等: /run/devbox/restore.lock（flock 独占，不可用时回落 /tmp）；
#   L1-L3 且 verify 全绿且落位配置与 pre-restore 备份一致 → no-op 成功退出。
# 安全: 还原前先备份现配置至 out/pre-restore-<ts>.yaml；verify 未过即回滚
#   （还原 pre-restore 配置 + 重建 + 复 verify）。
# 注入 seam（仅供离线 bats 测试，生产勿用）:
#   RESTORE_LOCK 锁路径覆盖 | RESTORE_VERIFY_CMD 覆盖 verify 命令
#   RESTORE_EXEC_CMD 包装全部真实命令执行（argv1=计划命令串）
# =============================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# 备份仓公共库（bk_pre_restore_hook 远端快照用；缺失时仅远端钩子不可用，本地快照保底）
_baklib=""
for _c in "${ROOT}/common/backup-lib.sh" "${ROOT}/../common/backup-lib.sh" "${ROOT}/../../common/backup-lib.sh" /kit/common/backup-lib.sh; do
  [ -f "$_c" ] && { _baklib="$_c"; break; }
done
[ -n "$_baklib" ] && { # shellcheck source=/dev/null
  source "$_baklib"; }
cd "$ROOT" || exit 1

SOLUTION="mcp-gw"
PROJECT="mcp-gw"
COMPOSE_FILE="docker-compose.yml"
CONFIG_MAIN="${MCP_GW_CONFIG_FILE:-deploy/mcp-gw.yaml}"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="out/restore-$STAMP.log"
PRE_BAK="out/pre-restore-$STAMP.yaml"
VERIFY_OUT="out/restore-$STAMP.verify.txt"
TMPD="$(mktemp -d "${TMPDIR:-/tmp}/restore-$SOLUTION.XXXXXX")"
T_CHECKS="$TMPD/checks.tsv"; T_ITEMS="$TMPD/items.tsv"; T_SKIP="$TMPD/skipped.tsv"
T_BC="$TMPD/before_containers.txt"; T_BV="$TMPD/before_volumes.txt"
ENVF="$TMPD/compose.env"
LOCK_FILE="${RESTORE_LOCK:-/run/devbox/restore.lock}"

LEVEL="L2"; DRY=0; JSON=0; YES=0; CFG_SPEC=""; SRC_FILE=""
RESULT=""; VERIFIED="unverified"; VERIFY_PASS=0; VERIFY_FAIL=0
CONFIG_SRC_LEVEL=""; CONFIG_SRC_DETAIL=""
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
  L1 重启服务容器 | L2 原位重建(默认) | L3 全栈重建(删数据卷) | L4 备份仓全新重建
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
  CFG_SHA_AFTER="$(sha_file "$CONFIG_MAIN")"
  log "==================== 还原报告 ($SOLUTION) ===================="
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
  for f in "$COMPOSE_FILE" deploy-up.sh tools/build/validate-config.sh \
           tools/runtime/verify.py tools/ops/fetch-config.sh; do
    [ -e "$f" ] || { chk "部署面完整性" FAIL "缺少 $f"; miss=1; }
  done
  command -v docker >/dev/null 2>&1 || { chk "部署面完整性" FAIL "docker 不可用"; miss=1; }
  command -v python3 >/dev/null 2>&1 || { chk "部署面完整性" FAIL "python3 不可用"; miss=1; }
  python3 -c 'import yaml' >/dev/null 2>&1 || { chk "部署面完整性" FAIL "python3 缺 pyyaml"; miss=1; }
  [ "$miss" = 0 ] && chk "部署面完整性" PASS "compose+validate+verify+fetch 工具面完整"
  return $miss
}

fetch_backup_config() {
  local out="$TMPD/config-from-backup.yaml"
  local args=(--out "$out")
  if bash tools/ops/fetch-config.sh "${args[@]}" >>"$LOG" 2>&1 && [ -s "$out" ]; then
    printf '%s' "$out"; return 0
  fi
  return 1
}

precheck_remote() {
  local need_remote=0
  if [ "$CFG_SPEC" = "backup" ]; then need_remote=1
  elif [ -z "$CFG_SPEC" ] && [ ! -f "$CONFIG_MAIN" ]; then need_remote=1; fi
  if [ "$need_remote" = 0 ]; then
    chk "备份仓可达" SKIP "来源链不含远端"; return 0
  fi
  local probe="$TMPD/probe.yaml"
  if fetch_backup_config >/dev/null 2>&1 && [ -s "$TMPD/config-from-backup.yaml" ]; then
    chk "备份仓可达" PASS "fetch-config 探测成功"
    return 0
  fi
  chk "备份仓可达" FAIL "fetch-config 探测失败（token/网络/仓参数，详见 $LOG）"
  return 1
}

pre_restore_backup() {
  if [ ! -f "$CONFIG_MAIN" ]; then
    chk "pre-restore备份" SKIP "无现有配置（$CONFIG_MAIN 不存在）"; return 0
  fi
  # 本地快照保底（失败即中止）
  if cp -f "$CONFIG_MAIN" "$PRE_BAK" && chmod 600 "$PRE_BAK" 2>/dev/null; then
    chk "pre-restore备份" PASS "$CONFIG_MAIN -> $PRE_BAK"
  else
    chk "pre-restore备份" FAIL "复制失败（中止，未做任何变更）"; return 1
  fi
  # 备份仓远端快照（best-effort）：--dry-run 零变更语义下跳过；
  # BK_DISABLE_PRE_RESTORE_HOOK=1 显式关闭；推送失败仅 WARN，不阻断还原
  if [ "$DRY" = "1" ]; then
    chk "pre-restore备份(备份仓)" SKIP "dry-run 零变更，不推送"; return 0
  fi
  if [ "${BK_DISABLE_PRE_RESTORE_HOOK:-0}" = "1" ] || [ -z "${_baklib:-}" ]; then
    chk "pre-restore备份(备份仓)" SKIP "钩子关闭或备份仓库缺失（本地快照保底）"; return 0
  fi
  if bk_pre_restore_hook "$CONFIG_MAIN" mcp-gw >>"$LOG" 2>&1; then
    chk "pre-restore备份(备份仓)" PASS "远端快照已推送（bk_pre_restore_hook）"
  else
    chk "pre-restore备份(备份仓)" WARN "远端快照推送失败（本地快照保底，继续还原）"
  fi
  return 0
}

cfg_get_restore() {
  python3 - "$CONFIG_MAIN" "$1" <<'PY' 2>/dev/null
import sys, yaml
try:
    cfg = yaml.safe_load(open(sys.argv[1])) or {}
except Exception:
    print("")
    raise SystemExit
print((cfg.get("restore") or {}).get(sys.argv[2], ""))
PY
}

precheck_disk() {
  local threshold="${MCP_RESTORE_MIN_DISK_GB:-$(cfg_get_restore min_disk_gb)}"
  threshold="${threshold:-20}"   # 与 magpie-gw 对齐：默认 20GB
  if [ -z "$threshold" ]; then
    chk "磁盘水位" SKIP "未配置阈值（deploy mcp-gw.yaml restore.min_disk_gb 或 MCP_RESTORE_MIN_DISK_GB）"
    return 0
  fi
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
  out="$(bash tools/build/validate-config.sh "$1" 2>&1)"
  local rc=$?
  [ -n "$out" ] && printf '%s\n' "$out" >> "$LOG"
  return $rc
}

chain_fresh() {
  if [ "$DRY" = 1 ]; then
    CONFIG_SRC_LEVEL="fresh"
    CONFIG_SRC_DETAIL="python3 tools/ops/init-config.py --out $CONFIG_MAIN（交互生成，真实执行时运行）"
    FRESH_PLAN=1
    return 0
  fi
  if [ ! -t 0 ]; then
    log "fresh 需要交互终端（init-config 问答式生成）"
    finish 1 failed
  fi
  if run_cmd_logged "python3 tools/ops/init-config.py --out $CONFIG_MAIN"; then :; else
    finish 2 failed
  fi
  if ! cfg_validate "$CONFIG_MAIN"; then
    log "新生成配置未过校验"; finish 2 failed
  fi
  CONFIG_SRC_LEVEL="fresh"; CONFIG_SRC_DETAIL="$CONFIG_MAIN（init-config 新生成）"
  RESULT_CONFIG="$CONFIG_MAIN"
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
  if [ -f "$CONFIG_MAIN" ]; then
    if cfg_validate "$CONFIG_MAIN"; then
      RESULT_CONFIG="$CONFIG_MAIN"
      CONFIG_SRC_LEVEL="local"; CONFIG_SRC_DETAIL="$CONFIG_MAIN（本地现配置）"
      return 0
    fi
    skip_level "local" "现配置未过校验（$CONFIG_MAIN）"
  else
    skip_level "local" "无现配置（$CONFIG_MAIN 不存在）"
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
  [ -n "${RESULT_CONFIG:-}" ] || return 0
  local src_abs tgt_abs
  case "$RESULT_CONFIG" in /*) src_abs="$RESULT_CONFIG";; *) src_abs="$ROOT/$RESULT_CONFIG";; esac
  case "$CONFIG_MAIN" in /*) tgt_abs="$CONFIG_MAIN";; *) tgt_abs="$ROOT/$CONFIG_MAIN";; esac
  if [ "$(readlink -f "$src_abs" 2>/dev/null)" = "$(readlink -f "$tgt_abs" 2>/dev/null)" ]; then
    chk "配置落位" PASS "来源与目标相同，跳过复制"; return 0
  fi
  mkdir -p "$(dirname "$tgt_abs")" 2>/dev/null || true
  if cp -f "$src_abs" "$tgt_abs"; then
    chmod 600 "$tgt_abs" 2>/dev/null || true
    if cfg_validate "$tgt_abs"; then
      CONFIG_PLACED=1
      chk "配置落位" PASS "$RESULT_CONFIG -> $CONFIG_MAIN"
      return 0
    fi
    chk "配置落位" FAIL "落位后校验未过"; return 1
  fi
  chk "配置落位" FAIL "复制失败"; return 1
}

# ---------- 动作与执行 ----------
render_envfile() {
  local src="${RESULT_CONFIG:-$CONFIG_MAIN}"
  if [ "$DRY" = 1 ] && [ ! -f "$src" ]; then
    chk "编排参数渲染" SKIP "dry-run 无落位配置可渲染"; return 0
  fi
  if [ ! -f "$src" ]; then
    chk "编排参数渲染" FAIL "配置不存在: $src"; finish 1 failed
  fi
  if python3 - "$src" "$ENVF" "$ROOT" <<'PY'
import sys, yaml
cfg_path, env_path, root = sys.argv[1:4]
if not cfg_path.startswith("/"):
    cfg_path = root + "/" + cfg_path
cfg = yaml.safe_load(open(cfg_path)) or {}
cfg = cfg.get("config") or cfg  # v3.0 结构为 {meta, config}；兼容平铺旧结构
listen = cfg.get("listen", 8888)
img = cfg.get("image", "") or ""
if not isinstance(listen, int) or not (1 <= listen <= 65535):
    sys.exit(3)
# 与 deploy-up.sh:72-76 口径一致：image 留空时由其回退 MCP_GW_IMAGE env / 默认镜像
with open(env_path, "w") as f:
    f.write("MCP_GW_IMAGE=%s\n" % img)
    f.write("MCP_GW_LISTEN=%s\n" % listen)
    f.write("MCP_GW_CONFIG_FILE=%s\n" % cfg_path)
PY
  then
    chk "编排参数渲染" PASS "image/listen 就绪（$ENVF）"
  else
    chk "编排参数渲染" FAIL "配置缺 image/listen 或解析失败"
    finish 1 failed
  fi
}

set_actions() {
  local cbase="docker compose --env-file $ENVF -f $COMPOSE_FILE"
  case "$LEVEL" in
    L1)
      ACTION_DESC="重启服务容器（保留数据卷）"
      PLANNED_CMDS=("$cbase restart")
      ROLLBACK_CMDS=("$cbase up -d --force-recreate")
      ;;
    L2)
      ACTION_DESC="原位重建（up -d --force-recreate，保留数据卷）"
      PLANNED_CMDS=("$cbase up -d --force-recreate")
      ROLLBACK_CMDS=("$cbase up -d --force-recreate")
      ;;
    L3)
      ACTION_DESC="全栈重建（down --volumes 删数据卷后重建）"
      PLANNED_CMDS=("$cbase down --remove-orphans --volumes" "$cbase up -d --force-recreate")
      ROLLBACK_CMDS=("$cbase up -d --force-recreate")
      ;;
    L4)
      ACTION_DESC="从备份仓全新重建（init-config --from-backup + 全栈重建）"
      PLANNED_CMDS=("python3 tools/ops/init-config.py --from-backup --out $CONFIG_MAIN" \
                    "$cbase down --remove-orphans --volumes" "$cbase up -d --force-recreate")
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
  local timeout="${MCP_RESTORE_READY_TIMEOUT:-$(cfg_get_restore ready_timeout)}"
  [ -n "$timeout" ] || timeout=60
  log "就绪等待（上限 ${timeout}s）..."
  local i=0 st
  while [ "$i" -lt "$timeout" ]; do
    st="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$PROJECT" 2>/dev/null || true)"
    if [ "$st" = "healthy" ] || [ "$st" = "running" ]; then
      log "  容器状态: $st"; return 0
    fi
    sleep 2; i=$((i + 2))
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
    python3 tools/runtime/verify.py "$CONFIG_MAIN" > "$out" 2>&1
  fi
  grep -E '^\[(PASS|FAIL)\]' "$out" >> "$LOG" 2>/dev/null || true
  while IFS= read -r t; do [ -n "$t" ] && add_item "$t" PASS ""; done \
    < <(sed -n 's/^\[PASS\][[:space:]]*\(.*\)$/\1/p' "$out")
  while IFS= read -r t; do [ -n "$t" ] && add_item "$t" FAIL ""; done \
    < <(sed -n 's/^\[FAIL\][[:space:]]*\(.*\)$/\1/p' "$out")
  VERIFY_PASS="$(grep -c '^\[PASS\]' "$out" 2>/dev/null || true)"
  VERIFY_FAIL="$(grep -c '^\[FAIL\]' "$out" 2>/dev/null || true)"
  if [ "${VERIFY_FAIL:-0}" -eq 0 ] && [ "${VERIFY_PASS:-0}" -gt 0 ]; then
    VERIFIED="pass"; log "  verify: PASS=$VERIFY_PASS FAIL=$VERIFY_FAIL → 全绿"
    return 0
  fi
  VERIFIED="fail"; log "  verify: PASS=$VERIFY_PASS FAIL=$VERIFY_FAIL → 未过全绿门槛"
  return 1
}

do_rollback() {
  ROLLBACK="in_progress"
  log "verify 未过，开始回滚（还原 pre-restore 配置 + 重建 + 复 verify）..."
  if [ "$CONFIG_PLACED" = 1 ] && [ -f "$PRE_BAK" ]; then
    if cp -f "$PRE_BAK" "$CONFIG_MAIN"; then
      log "  已还原 pre-restore 配置"
    else
      ROLLBACK="failed"; ROLLBACK_DETAIL="配置还原失败"; return 1
    fi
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
  log "== mcp-gw restore 开始 level=$LEVEL dry=$DRY json=$JSON =="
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
  CFG_SHA_BEFORE="$(sha_file "$CONFIG_MAIN")"
  RESULT_CONFIG=""
  pick_config || finish 2 failed
  set_actions
  confirm_destructive
  render_envfile
  if [ "$DRY" = 1 ]; then
    local c
    for c in ${PLANNED_CMDS[@]+"${PLANNED_CMDS[@]}"}; do run_cmd_logged "$c"; done
    finish 0 dry-run-ok
  fi
  place_config || finish 2 failed
  before_state
  # 幂等 no-op 门（L1-L3）：verify 全绿且配置与 pre-restore 备份一致
  if [ "$LEVEL" != "L4" ]; then
    if run_verify && [ "$(sha_file "$CONFIG_MAIN")" = "$(sha_file "$PRE_BAK")" ]; then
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
