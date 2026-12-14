#!/usr/bin/env bats
# TS-04 断言套件：镜像内调用路径断言（脚本 grep，验收口径）+ 薄壳纯度 + 无重复实现
# 说明：本套件在仓库形态做静态断言；真实镜像构建与镜像内运行由 CI 承担
# （213 主机 ghcr 上游拉取受限，本地实构建为待执行项，见执行记录-W1-SIDE）。
TS_SOL_ROOT="${TS_SOL_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null)/solutions/devbox-ts}"
DF="$TS_SOL_ROOT/dockerfiles/Dockerfile.ts"
SHIM="$TS_SOL_ROOT/tools/runtime/ts-extract-hosts.sh"
ENTRY="$TS_SOL_ROOT/dockerfiles/ts-entrypoint.sh"

@test "001 构建期 COPY：common/ts 进镜像 /opt/devbox/common/ts（TS-04 拍板）" {
  grep -q 'COPY context/common-ts/ /opt/devbox/common/ts/' "$DF"
}

@test "002 运行期 PATH 注入 /opt/devbox/common/ts（镜像内按名可调用 ts-cli）" {
  grep -q 'ENV PATH="/opt/devbox/common/ts:' "$DF"
}

@test "003 镜像内 ts-extract-hosts.sh 为符号链接→镜像内副本（非仓库薄壳）" {
  grep -q 'ln -sf /opt/devbox/common/ts/extract-hosts.sh /usr/local/share/devbox/tools/runtime/ts-extract-hosts.sh' "$DF"
}

@test "004 镜像不再 COPY 仓库薄壳文件（仓库相对路径在镜像内必然失效）" {
  ! grep -q 'COPY tools/runtime/ts-extract-hosts.sh' "$DF"
}

@test "005 build.sh 构建前镜像 common/ts→layered/context/common-ts（context 语义，参与 hash）" {
  grep -qF 'cp -a "${REPO_ROOT}/common/ts/." "${HERE}/layered/context/common-ts/"' "$TS_SOL_ROOT/scripts/build.sh"
  grep -qF 'context/common-ts/' "$TS_SOL_ROOT/layered/config/layers.yaml"
}

@test "006 仓库薄壳纯度：仅路径转发（无 jq/无内联解析，唯一 exec 出口）" {
  [ "$(grep -c 'jq' "$SHIM" || true)" -eq 0 ]
  grep -q 'exec sh' "$SHIM"
}

@test "007 无第二套 extract-hosts 实现（TailscaleIPs 解析逻辑仅存 common/ts）" {
  # 排除 layered/（构建产物 staging 镜像副本，gitignore 不入库）；tests/ 内无该实现引用
  [ -z "$(grep -rl 'Self\.TailscaleIPs' "$TS_SOL_ROOT" --exclude-dir=layered 2>/dev/null || true)" ]
}

@test "008 入口 ts-cleanup 调用点为镜像内副本路径且 Dockerfile 有对应 COPY" {
  grep -qF 'bash /usr/local/share/devbox/tools/runtime/ts-cleanup.sh' "$ENTRY"
  grep -qF 'COPY tools/runtime/ts-cleanup.sh /usr/local/share/devbox/tools/runtime/ts-cleanup.sh' "$DF"
}

@test "009 common/ts 副本可执行位：Dockerfile chmod 覆盖 .sh 与 ts-cli" {
  grep -q 'chmod 755 /usr/local/bin/ts-entrypoint.sh' "$DF"
  grep -q '/opt/devbox/common/ts/\*.sh /opt/devbox/common/ts/ts-cli' "$DF"
}
