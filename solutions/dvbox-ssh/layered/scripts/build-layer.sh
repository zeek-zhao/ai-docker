#!/usr/bin/env bash
# build-layer.sh —— IMG-LAYER-001 分层构建（README §6 缓存判定逻辑）
# 用法: build-layer.sh <base|ssh> [all]
# 口径：FROM 上层固定哈希标签；先查远程内容寻址标签是否已存在（存在则只校准别名）；
#       成功 push 内容标签后再推别名；全部动作写 state/layers.json + state/history.log。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_REPO="${SRC_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)}"  # 仓根由脚本位置推导（layered/scripts 上溯 4 级）
REG_FULL="${REG_FULL:-ghcr.io/zeek-zhao}"; IMAGE="${IMAGE:-dvbox-ssh}"
IMAGE_FULL="${REG_FULL}/${IMAGE}"
FORCE="${FORCE:-0}"
LAYER="${1:?usage: build-layer.sh <base|ssh>}"
STATE="${ROOT}/state/layers.json"
HIST="${ROOT}/state/history.log"
log() { printf '%s | %s | %s\n' "$(date -u +%FT%TZ)" "$1" "$2" >> "${HIST}"; }

jqget() { jq -r ".$1 // empty" "${STATE}" 2>/dev/null || true; }
tag_of() { # $1=层 -> 内容寻址标签全名（按 state）
  case "$1" in
    base)   echo "${IMAGE_FULL}:base-$(jqget base_hash)" ;;
    ssh)    echo "${IMAGE_FULL}:ssh-$(jqget ssh_hash)" ;;
  esac
}

# 远程标签是否已存在
remote_has() {
  docker manifest inspect "$1" >/dev/null 2>&1
}
push_tag() { docker push "$1"; }

push_alias() { # $1=源标签 $2=别名（不带 registry） —— 用 buildx imagetools 或 docker tag+push
  docker pull -q "$1" >/dev/null 2>&1 || true
  local short="${2#${IMAGE_FULL}:}"
  docker tag "$1" "${IMAGE_FULL}:${short}"
  push_tag "${IMAGE_FULL}:${short}"
}

build_one() {
  local layer="$1" h tag
  h="$(bash "${ROOT}/scripts/hash.sh" "${layer}")"
  case "${layer}" in
    base)   jq --arg h "${h#base-}"   '.base_hash   = $h' "${STATE}" > "${STATE}.tmp" ;;
    ssh)    jq --arg h "${h#ssh-}" '.ssh_hash = $h' "${STATE}" > "${STATE}.tmp" ;;
  esac
  mv "${STATE}.tmp" "${STATE}"
  tag="$(tag_of "${layer}")"
  echo "[build-layer][${layer}] tag=${tag}"

  if [ "${FORCE}" != "1" ] && remote_has "${tag}"; then
    echo "[build-layer][${layer}] 远程已存在同内容镜像，跳过构建"
    log "${layer}" "SKIP remote-exists ${tag}"
    docker pull -q "${tag}" >/dev/null || true
  else
    # 构建上下文准备
    ctx="${ROOT}/context/${layer}"; rm -rf "${ctx}"; mkdir -p "${ctx}/.buildctx/ca"
    # CA 注入（本地 context/ca/ 或 CI 已写入的 .buildctx）
    if [ -d "${ROOT}/context/ca" ] && compgen -G "${ROOT}/context/ca/*.crt" >/dev/null; then
      cp "${ROOT}/context/ca/"*.crt "${ctx}/.buildctx/ca/"
    fi
    case "${layer}" in
      base)
        # v4.1：base 构建上下文 = 整个 solutions/dvbox-ssh（Dockerfile.base 的 COPY 面
        # 覆盖 config/、tools/、entrypoint.*、scripts/render-config 等，staging 目录摆不全）。
        # CA 注入方案目录 .buildctx/ca（gitignored，构建后清理）；上游下载重试由 Dockerfile 内部承担。
        _base_ctx="${SRC_REPO}/solutions/dvbox-ssh"
        mkdir -p "${_base_ctx}/.buildctx/ca"
        if compgen -G "${ROOT}/context/ca/*.crt" >/dev/null; then
          cp "${ROOT}/context/ca/"*.crt "${_base_ctx}/.buildctx/ca/"
        fi
        DOCKER_BUILDKIT=1 docker build -f "${_base_ctx}/dockerfiles/Dockerfile.base" \
          --build-arg GH_PROXY="${GH_PROXY:-}" \
          --secret id=gh_token,env=GH_TOKEN \
          -t "${tag}" "${_base_ctx}"
        rm -rf "${_base_ctx}/.buildctx" ;;
      ssh)
        [ -x "${SRC_REPO}/solutions/dvbox-ssh/scripts/render-config/bin/render-config" ] \
          || { echo "[build-layer][ssh][FATAL] render-config 未编译：先跑 bash solutions/dvbox-ssh/scripts/build-render.sh" >&2; exit 1; }
        mkdir -p "${ctx}"
        while IFS= read -r e; do
          dest="${ctx}/${e#solutions/dvbox-ssh/}"; mkdir -p "$(dirname "${dest}")"
          cp -a "${SRC_REPO}/${e}" "${dest}"
        done < <(awk '/^ssh:/{s=1} s&&/^[a-z_]+:/{if($0!~/^ssh:/)exit} s&&/^    +- /{sub(/^    +- /,"");sub(/ +#.*$/,"");gsub(/[ \t]+$/,"");print}' "${ROOT}/config/layers.yaml")
        DOCKER_BUILDKIT=1 docker build -f "${SRC_REPO}/solutions/dvbox-ssh/dockerfiles/Dockerfile" \
          --build-arg BASE_LAYER_TAG="$(tag_of base)" \
          -t "${tag}" "${ctx}" ;;
    esac
    echo "[build-layer][${layer}] 构建完成，verify…"
    bash "${ROOT}/scripts/verify.sh" "${layer}" "${tag}"
    push_tag "${tag}"
    log "${layer}" "BUILD+PUSH OK ${tag}"
    rm -rf "${ctx}"
  fi

  # 别名（内容标签已 push 成功后才推别名 —— README §10.7 原子性）
  case "${layer}" in
    base)   push_alias "${tag}" "${IMAGE_FULL}:base" ;;
    ssh)    push_alias "${tag}" "${IMAGE_FULL}:ssh" ;;
  esac
  log "${layer}" "ALIAS OK"
}

mkdir -p "${ROOT}/state" "${ROOT}/out"
[ -f "${STATE}" ] || echo '{"base_hash":"","ssh_hash":""}' > "${STATE}"
command -v jq >/dev/null || { echo "需要 jq"; exit 1; }

if [ "${LAYER}" = "all" ]; then
  build_one base; build_one ssh
else
  build_one "${LAYER}"
fi
echo "[build-layer] 完成"
