#!/usr/bin/env bash
# hash.sh —— IMG-LAYER-001 统一哈希计算（README §4 口径）
# 用法: hash.sh <base|ssh>   输出: "<layer>-<hash12>"
# 口径：对每个输入按"相对路径+\0+文件内容"取 sha256，按路径排序后逐行喂入再取总 sha256。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_REPO="${SRC_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)}"  # 仓根由脚本位置推导（layered/scripts 上溯 4 级）
LAYERS_YAML="${ROOT}/config/layers.yaml"
LAYER="${1:?usage: hash.sh <base|ssh>}"

# 遍历 YAML 某段下的 list 项（仅支持 "- xxx" 简单格式）
yaml_list() { # $1=段名
  awk -v sec="$1" '
    /^[a-z_]+:/ { insec = ($0 ~ "^"sec":") }
    insec && /^  +- / { sub(/^  +- /,""); print }
  ' "${LAYERS_YAML}"
}
yaml_scalar() { # $1=段名 $2=key
  awk -v sec="$1" -v key="$2" '
    /^[a-z_]+:/ { insec = ($0 ~ "^"sec":") }
    insec && $0 ~ "^    "key":" {
      sub("^    "key": *",""); gsub(/^["]|[",]$/,""); gsub(/ +#.*$/,""); print; exit }
  ' "${LAYERS_YAML}"
}

# hash_file <display-path> <abs-or-repo-path>  → 输出一行 "sha256  <path>"
hash_one() {
  local disp="$1" p="$2" real
  real="${p/#\{SRC_REPO\}/${SRC_REPO}}"
  if [ -f "${real}" ]; then
    printf '%s\0' "${disp}" | cat - "${real}" | sha256sum | awk '{print $1"  '"${disp}"'"}'
  else
    echo "[hash][FATAL] 输入不存在: ${disp} -> ${real}" >&2; exit 1
  fi
}
hash_tree() { # 目录：递归普通文件，排除 .git/node_modules/.DS_Store/临时文件
  local disp="$1" p="$2" real
  real="${p/#\{SRC_REPO\}/${SRC_REPO}}"
  [ -d "${real}" ] || { echo "[hash][FATAL] 目录不存在: ${disp} -> ${real}" >&2; exit 1; }
  ( cd "${real}" && find . -type f \
      ! -path '*/.git/*' ! -path '*/node_modules/*' ! -name '.DS_Store' \
      ! -name '*.tmp' ! -name '*~' ! -name '.gitkeep' -print0 ) \
   | while IFS= read -r -d '' f; do
       hash_one "${disp}/${f#./}" "${real}/${f#./}"
     done
}

inputs=()  # 占位保留：下方按段精确收集 copy_entries
collect_entries() { # $1=段名（base/ssh），输出 copy_entries 下 "- " 项
  awk -v sec="$1" '
    /^[a-z_]+:/ { insec = ($0 ~ "^"sec":") }
    insec && /^  copy_entries:/ { ce=1; next }
    insec && ce && /^  [a-z_]+:/ { ce=0 }
    insec && ce && /^    +- / { sub(/^    +- /,""); sub(/ +#.*$/,""); gsub(/[ \t]+$/,""); print }
  ' "${LAYERS_YAML}"
}

# ---- 生成输入命令列表（重写，覆盖上方 case 逻辑） ----
cmds=()
case "${LAYER}" in
  base)
    cmds+=( "hash_one dockerfiles/Dockerfile.base ${SRC_REPO}/solutions/dvbox-ssh/dockerfiles/Dockerfile.base" )
    cmds+=( "sed -n '/^base:/,/^ssh:/p' ${LAYERS_YAML} | grep -E '^    [A-Z_]+:' | sha256sum | awk '{print \$1\"  layers.yaml:base.args\"}'" )
    while IFS= read -r e; do
      case "${e}" in
        context/*) p="${ROOT}/${e}" ;;
        *) p="${SRC_REPO}/${e}" ;;
      esac
      if [ -d "${p}" ]; then
        cmds+=( "hash_tree base-ctx/${e#solutions/dvbox-ssh/} ${p}" )
      else
        cmds+=( "hash_one base-ctx/${e#solutions/dvbox-ssh/} ${p}" )
      fi
    done < <(collect_entries base)
    ;;
  ssh)
    cmds+=( "hash_one dockerfiles/Dockerfile ${SRC_REPO}/solutions/dvbox-ssh/dockerfiles/Dockerfile" )
    cmds+=( "printf '%s' \"\${BASE_LAYER_TAG:-unset}\" | sha256sum | awk '{print \$1\"  from-tag:base\"}'" )
    while IFS= read -r e; do
      if [ -d "${SRC_REPO}/${e}" ]; then
        cmds+=( "hash_tree ssh-ctx/${e#solutions/dvbox-ssh/} ${SRC_REPO}/${e}" )
      else
        cmds+=( "hash_one ssh-ctx/${e#solutions/dvbox-ssh/} ${SRC_REPO}/${e}" )
      fi
    done < <(collect_entries ssh)
    ;;
  *) echo "usage: hash.sh <base|ssh>" >&2; exit 2 ;;
esac

tmp="$(mktemp)"; trap 'rm -f "${tmp}"' EXIT
for c in "${cmds[@]}"; do eval "${c}" >> "${tmp}"; done
sort -k2 "${tmp}" | awk '{print $1}' | sha256sum | awk -v L="${LAYER}" '{print L"-"substr($1,1,12)}'
