# layered-image-build —— 分层镜像构建共享引擎（IMG-LAYER-002）

- 版本：v2.0 · 2026-12-10 · 维护人：zeek.zhao
- 定位：`solutions/*/` 各方案的通用分层镜像构建引擎。方案只提供
  `layered/config/layers.yaml`（v2 清单）与 `layered/verify.sh`（内容验证），
  哈希判定 / SKIP / 构建 / 推送 / 别名 / 保留策略全部由本引擎实现。

## 1. 核心机制

- **单镜像多 tag 变体**：每条产品线一个 GHCR 镜像名，层以 tag 后缀区分：
  `devbox-ssh:{core,toolchain,base,ssh}-<hash12>` + 滚动别名 `:{core,toolchain,base,ssh}`。
- **内容寻址 tag**：`<layer>-<hash12>`，hash 输入 = 层 Dockerfile 内容 + args 段原文
  + 上游层当前内容 tag + copy_entries 全部文件（路径+内容）。同内容必同 tag，
  远端已存在同 tag 即 SKIP 构建（`FORCE=1` 越过判定）。
- **链式 FROM 固定寻址**：下游层 `FROM` 上游的**内容 tag**（经 `from_arg` 注入），
  不用浮动别名，避免漂移导致缓存误命中。上游重建 → 下游 FROM 变 → 自动级联重建。
- **verify 门禁**：每层构建后跑方案 `layered/verify.sh <layer> <tag>`，失败不推送别名。
- **谱系**：`layered/state/layers.json`（当前哈希）、`state/history.log`（审计）。

## 2. 方案接入三件事

1. `solutions/<方案>/layered/config/layers.yaml`（schema 见 `config/schema-layers.yaml`）：
   ```yaml
   version: 2
   solution: devbox-ssh          # = solutions/<solution>/
   image: devbox-ssh             # GHCR 镜像名（单镜像多 tag 变体）
   chain: [core, toolchain, base, ssh]
   <layer>:
     dockerfile: dockerfiles/Dockerfile.core   # 方案目录相对
     from_layer: core                          # 上游层（可省 = 根层）
     from_arg: CORE_REF                        # FROM 占位 ARG 名
     args: {K: V}                              # 参与哈希并显式传给 build
     copy_entries: [路径, ...]                  # 哈希 + 构建上下文
   ```
   copy_entries 三种前缀：`solutions/<sol>/…`（仓根）、`context/…|state/…`（方案 layered/）、
   其余（方案目录相对）。`context/ca/*.crt` 自动注入构建上下文 `.buildctx/ca/`。
2. `solutions/<方案>/layered/verify.sh <layer> <tag>`：逐条断言（`docker run` 探针），
   失败 exit 1。
3. 方案入口 `scripts/build.sh`：薄壳（CA 注入 + 前置编译）后
   `exec <仓根>/solutions/layered-image-build/scripts/build-layer.sh <方案ID> [层|all]`。

## 3. 引擎 CLI

| 脚本 | 用法 | 说明 |
|---|---|---|
| `scripts/hash.sh` | `hash.sh <方案> <层>` | 输出 `<layer>-<hash12>`（不构建） |
| `scripts/build-layer.sh` | `build-layer.sh <方案> [层|all]` | 哈希→SKIP/构建→verify→push 内容 tag→滚动别名 |
| `scripts/verify.sh` | `verify.sh <方案> all` | 按 chain 调方案 verify.sh |
| `scripts/pull-layer.sh` | `pull-layer.sh <方案> <层>[:<tag|别名>]` | 拉取 + digest 校验 |
| `scripts/rollback.sh` | `rollback.sh <方案> <层>` | 滚动别名回退到 state 上一成功哈希 |
| `scripts/tag-retention.sh` | `TAG=… KEEP=3 [APPLY=1] tag-retention.sh` | GHCR tag 保留策略（默认 dry-run） |

环境变量：`REG_FULL`（默认 `ghcr.io/zeek-zhao`）、`FORCE`、`KEEP`、
`SRC_REPO`（仓根覆盖，测试用）、`GH_TOKEN`（透传 `--secret gh_token` 供 buildkit）。

## 4. 单测

`bats solutions/layered-image-build/tests/engine.bats`（12 用例：解析器/哈希敏感度/
失败路径；fixtures 为最小双 layer 方案 `sol-x`）。

## 5. 与 v1（devbox 双层 base/ssh 硬编码）的差异

| | v1 | v2（本引擎） |
|---|---|---|
| 清单 | 脚本内硬编码 | layers.yaml v2 声明式 |
| 镜像名 | 每层独立 image | 单 image 多 tag 变体（用户定案） |
| 层数 | 固定 2 | 任意 chain |
| 复用 | devbox 专用 | devbox / devbox-ts / magpie-gw 均接入 |
| retention | 无 | tag-retention.sh（每 family KEEP=3，滚动别名豁免） |
