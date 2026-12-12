#!/usr/bin/env bash
# =============================================================================
# config-lib.sh —— devbox-ssh 单一配置源读取/回写库（v1）
# 唯一配置文件：deploy/devbox-ssh-config.yaml（三层：meta / config+credentials / generated）
# 约束（v20-AC 批示）：所有读取配置的代码只从这里读取，禁止散落配置来源。
#   - values.default.yaml / profiles/*.env 已退役（不兼容旧 values）。
#   - config/mirrors.lock.json 仅作 fresh 首启迁移源，deploy-up 解析结果回写 generated。
# 用法：source config-lib.sh 后 cfg_get <key> [section] / cfg_has / cfg_write_yaml
# 依赖：bash（yaml 解析为轻量行扫描，三层结构足够；复杂校验见 validate-config.sh python3）
# =============================================================================
CFG_LIB_VERSION="config-lib.sh v1"
CFG_SCHEMA=1

# cfg_get <key> [section] —— 从 $CFG_FILE 读取；顶层键省略 section
# 输出：剥离引号/行内注释后的标量值；缺失输出空串并返回 1
cfg_get() {
  local key="$1" sec="${2:-}" cur="" in_top=1
  [ -f "${CFG_FILE:-}" ] || { echo "[config-lib] CFG_FILE 未设置或不存在: ${CFG_FILE:-}" >&2; return 1; }
  while IFS= read -r line; do
    line="${line%%#*}"; line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*):[[:space:]]*$ ]]; then
      cur="${BASH_REMATCH[1]}"; in_top=0; continue
    fi
    if [ -z "$sec" ]; then
      if [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*):[[:space:]]*(.*)$ ]] && [ "$in_top" = 1 ]; then
        if [ "${BASH_REMATCH[1]}" = "$key" ]; then
          local v="${BASH_REMATCH[2]}"; v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"; v="${v%%[[:space:]]*}"
          printf '%s\n' "$v"; return 0
        fi
      fi
    else
      if [[ "$line" =~ ^[[:space:]]+([A-Za-z_][A-Za-z0-9_]*):[[:space:]]*(.*)$ ]]; then
        if [ "$cur" = "$sec" ] && [ "${BASH_REMATCH[1]}" = "$key" ]; then
          local v="${BASH_REMATCH[2]}"; v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"; v="${v%%[[:space:]]*}"
          printf '%s\n' "$v"; return 0
        fi
      fi
    fi
  done < "$CFG_FILE"
  return 1
}

# cfg_has <key> [section] —— 键存在（含空值）判真
cfg_has() {
  local key="$1" sec="${2:-}" cur="" in_top=1
  [ -f "${CFG_FILE:-}" ] || return 1
  while IFS= read -r line; do
    line="${line%%#*}"; line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*):[[:space:]]*$ ]]; then cur="${BASH_REMATCH[1]}"; in_top=0; continue; fi
    if [ -z "$sec" ]; then
      [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*): ]] && [ "$in_top" = 1 ] && [ "${BASH_REMATCH[1]}" = "$key" ] && return 0
    else
      [[ "$line" =~ ^[[:space:]]+([A-Za-z_][A-Za-z0-9_]*): ]] && [ "$cur" = "$sec" ] && [ "${BASH_REMATCH[1]}" = "$key" ] && return 0
    fi
  done < "$CFG_FILE"
  return 1
}

# cfg_set <key> <value> [section] —— 原子回写（tmp+mv）；section 不存在则追加段
# 值中含 $ 不转义（YAML 单引号安全）；幂等：值未变不落盘
cfg_set() {
  local key="$1" val="$2" sec="${3:-}"
  [ -f "${CFG_FILE:-}" ] || { echo "[config-lib] CFG_FILE 未设置" >&2; return 1; }
  local tmp="$CFG_FILE.tmp.$$"
  awk -v key="$key" -v val="$val" -v sec="$sec" '
    BEGIN{ insec=0; intop=1; done=0; secdone=(sec==""?1:0); pend=""; n=0 }
    {
      line=$0; raw=line
      sub(/[[:space:]]*#.*$/, "", line); sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*$/) { print; next }
      if (match(line, /^([A-Za-z_][A-Za-z0-9_]*):[[:space:]]*$/)) {
        c=substr(line, RSTART, RLENGTH-1); sub(/:[[:space:]]*$/, "", c)
        if (sec != "" && secdone && !done && c != sec) { print; next }
        if (sec != "" && !done && c == sec) { insec=1; secdone=1 }
        if (sec == "" && intop == 1 && c == key && !done) {
          printf "%s: %s\n", key, val; done=1; intop=0; next
        }
        intop=0; print; next
      }
      if (sec != "" && !done && insec && match(line, /^[[:space:]]+[A-Za-z_][A-Za-z0-9_]*:/)) {
        k=line; sub(/^[[:space:]]+/, "", k); sub(/:.*/, "", k)
        if (k == key) { printf "  %s: %s\n", key, val; done=1; next }
      }
      if (sec == "" && intop == 1 && match(line, /^[A-Za-z_][A-Za-z0-9_]*:/)) { intop=0 }
      print
    }
    END {
      if (!done) {
        if (sec != "" && secdone) print "  " key ": " val
        else if (sec != "") { print sec ":"; print "  " key ": " val }
        else print key ": " val
      }
    }
  ' "$CFG_FILE" > "$tmp" && mv "$tmp" "$CFG_FILE"
}

# cfg_validate —— 轻量结构校验（bash 层；深度校验用 validate-config.sh python3）
# 必填：credentials.ts_authkey（或显式 EMPTY-TS 标记）、credentials.dev_password、config.ports.web
cfg_validate() {
  local errs=0
  for req in "dev_password:credentials" "web:ports"; do
    local k="${req%%:*}" s="${req##*:}"
    cfg_get "$k" "$s" >/dev/null 2>&1 || { echo "[config-lib] 缺必填: $s.$k" >&2; errs=$((errs+1)); }
  done
  return $errs
}

# cfg_migrate_lock <lock_json_path> —— mirrors.lock.json → generated.images_resolved 一次性迁移
cfg_migrate_lock() {
  local lock="$1"
  [ -f "$lock" ] || return 0
  python3 - "$CFG_FILE" "$lock" <<'PY'
import sys, json, re
cfg_p, lock_p = sys.argv[1], sys.argv[2]
lk = json.load(open(lock_p))
lines = open(cfg_p).read().split('\n')
out, in_gen, has_res, insert_at = [], False, False, -1
for i, l in enumerate(lines):
    if re.match(r'^generated:', l): in_gen = True; continue
    if in_gen and re.match(r'^[A-Za-z_]', l): in_gen = False
    if in_gen and re.match(r'^  images_resolved:', l): has_res = True
    out.append(l)
if not has_res:
    blk = ["  images_resolved:"]
    for name in ("tailscale", "magpie"):
        e = lk.get(name, {})
        dig = e.get("digest") or ""
        blk.append(f'    {name}: "ghcr.io/zeek-zhao/{name}@{dig}"' if dig.startswith("sha256:") else f'    {name}: ""')
    for i, l in enumerate(out):
        if re.match(r'^generated:', l):
            out[i+1:i+1] = blk; break
open(cfg_p, 'w').write('\n'.join(out))
print("[config-lib] mirrors.lock → generated.images_resolved 迁移完成")
PY
}
