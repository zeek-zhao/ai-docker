#!/usr/bin/env bash
# build-layer.sh —— IMG-LAYER-001 分层构建（README §6 缓存判定逻辑）
# 用法: build-layer.sh <base|config|dsh> [all]
# 口径：FROM 上层固定哈希标签；先查远程内容寻址标签是否已存在（存在则只校准别名）；
#       成功 push 内容标签后再推别名；全部动作写 state/layers.json + state/history.log。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_REPO="${SRC_REPO:-/home/jenkins/zeek_work/ai-docker}"
REG_FULL="${REG_FULL:-ghcr.io/zeekzhao}"; IMAGE="${IMAGE:-devbox}"
IMAGE_FULL="${REG_FULL}/${IMAGE}"
FORCE="${FORCE:-0}"
LAYER="${1:?usage: build-layer.sh <base|config|dsh>}"
STATE="${ROOT}/state/layers.json"
HIST="${ROOT}/state/history.log"
log() { printf '%s | %s | %s\n' "$(date -u +%FT%TZ)" "$1" "$2" >> "${HIST}"; }

jqget() { jq -r ".$1 // empty" "${STATE}" 2>/dev/null || true; }
tag_of() { # $1=层 -> 内容寻址标签全名（按 state）
  case "$1" in
    base)   echo "${IMAGE_FULL}:base-$(jqget base_hash)" ;;
    config) echo "${IMAGE_FULL}:config-$(jqget config_hash)" ;;
    dsh)    v="$(jqget dsh_version)"; p="$(jqget plugin_hash | cut -c1-12)"; c="$(jqget config_hash | cut -c1-8)"
            echo "${IMAGE_FULL}:dsh-v${v}-${p}-${c}" ;;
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
    config) jq --arg h "${h#config-}" '.config_hash = $h' "${STATE}" > "${STATE}.tmp" ;;
    dsh)
      v="$(jq -r .dsh_version "${ROOT}/state/resolved.json")"
      p="$(jq -r .plugin_hash "${ROOT}/state/resolved.json")"
      jq --arg v "${v}" --arg p "${p}" '.dsh_version=$v | .plugin_hash=$p' "${STATE}" > "${STATE}.tmp" ;;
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
        # COPY 源摆放：config/caddy/authgate/
        mkdir -p "${ctx}/config/caddy"
        cp -a "${SRC_REPO}/solutions/devbox/config/caddy/authgate" "${ctx}/config/caddy/"
        DOCKER_BUILDKIT=1 docker build -f "${ROOT}/dockerfiles/Dockerfile.base" \
          --build-arg GH_PROXY="${GH_PROXY:-}" \
          --secret id=gh_token,env=GH_TOKEN \
          -t "${tag}" "${ctx}" ;;
      config)
        mkdir -p "${ctx}"
        while IFS= read -r e; do
          dest="${ctx}/${e#solutions/devbox/}"; mkdir -p "$(dirname "${dest}")"
          cp -a "${SRC_REPO}/${e}" "${dest}"
        done < <(awk '/^config:/{s=1} s&&/^dsh:/{exit} s&&/^    +- /{sub(/^    +- /,"");sub(/ +#.*$/,"");gsub(/[ \t]+$/,"");print}' "${ROOT}/config/layers.yaml")
        DOCKER_BUILDKIT=1 docker build -f "${ROOT}/dockerfiles/Dockerfile.config" \
          --build-arg BASE_LAYER_TAG="$(tag_of base)" \
          -t "${tag}" "${ctx}" ;;
      dsh)
        mkdir -p "${ctx}/tools/build" "${ctx}/config/dsh"
        cp "${SRC_REPO}/solutions/devbox/tools/build/plugin-version-match.sh" \
           "${SRC_REPO}/solutions/devbox/tools/build/gen-dsh-plugin-list.sh" "${ctx}/tools/build/"
        cp "${SRC_REPO}/solutions/devbox/config/dsh/cordis.yml" \
           "${SRC_REPO}/solutions/devbox/config/dsh/cordis.patch.yml" \
           "${SRC_REPO}/solutions/devbox/config/dsh/plugin-sources.yaml" "${ctx}/config/dsh/"
        cp "${ROOT}/config/plugin-sources.snapshot.yaml" "${ctx}/config/dsh/plugin-sources.yaml"
        DOCKER_BUILDKIT=1 docker build -f "${ROOT}/dockerfiles/Dockerfile.dsh" \
          --build-arg CONFIG_LAYER_TAG="$(tag_of config)" \
          --build-arg IMAGE_REVISION="${IMAGE_REVISION:-unknown}" \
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
    config) push_alias "${tag}" "${IMAGE_FULL}:config" ;;
    dsh)
      v="$(jqget dsh_version)"; p="$(jqget plugin_hash | cut -c1-12)"
      push_alias "${tag}" "${IMAGE_FULL}:dsh"
      push_alias "${tag}" "${IMAGE_FULL}:dsh-v${v}"
      push_alias "${tag}" "${IMAGE_FULL}:dsh-v${v}-${p}" ;;
  esac
  log "${layer}" "ALIAS OK"
}

mkdir -p "${ROOT}/state" "${ROOT}/out"
[ -f "${STATE}" ] || echo '{"base_hash":"","config_hash":"","dsh_version":"","plugin_hash":""}' > "${STATE}"
command -v jq >/dev/null || { echo "需要 jq"; exit 1; }

if [ "${LAYER}" = "all" ]; then
  bash "${ROOT}/scripts/resolve-dsh.sh"
  build_one base; build_one config; build_one dsh
else
  [ "${LAYER}" = "dsh" ] && bash "${ROOT}/scripts/resolve-dsh.sh"
  build_one "${LAYER}"
fi
echo "[build-layer] 完成"
