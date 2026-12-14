# devbox-ssh 分层镜像（layered/）

- 文档编号：IMG-LAYER-002 · 版本：v2.0 · 2026-12-10 · 维护人：zeek.zhao
- 引擎：`common/layered-image-build/`（共享；机制/CLI 见其 README.md）
- 镜像：`ghcr.io/zeek-zhao/devbox-ssh`，层=tag 变体：
  `core-<hash>` → `toolchain-<hash>` → `base-<hash>` → `ssh-<hash>`，
  滚动别名 `:core` `:toolchain` `:base` `:ssh`；每 family 仅保留最新 3 个内容 tag。

## 层定义（config/layers.yaml 为唯一口径）

| 层 | 内容 | Dockerfile | 典型重建触发 |
|---|---|---|---|
| core | ubuntu 基座 + 全量 apt（类别 A）+ 私有 CA | `dockerfiles/Dockerfile.core` | apt 清单/镜像源/CA 变更 |
| toolchain | pytools + nvm/node + go + auth-gate(go) + bun + xray 提取 + bats | `dockerfiles/Dockerfile.toolchain` | 语言工具链版本/ARG 变更 |
| base | 交互与服务面：omz(ys)/tmux/LazyVim/vim-fast 编译/ttyd/filebrowser/Caddy/HomePage/Chrome | `dockerfiles/Dockerfile.base` | 交互工具版本/服务版本变更 |
| ssh | 业务配置与入口（原单层 Dockerfile，不动）：COPY 全部 config/tools/入口/tests | `dockerfiles/Dockerfile`（`FROM ${BASE_LAYER_TAG}`） | 任何配置/脚本/入口变更 |

## 使用

```bash
# 本地全链构建（哈希命中即 SKIP）
bash solutions/devbox-ssh/scripts/build.sh            # = LAYER=all
bash solutions/devbox-ssh/scripts/build.sh core       # 单层
FORCE=1 bash solutions/devbox-ssh/scripts/build.sh    # 越过 SKIP 强制重建

# 验证 / 拉取 / 回滚 / 保留策略
bash ../../../common/layered-image-build/scripts/verify.sh devbox-ssh all
bash ../../../common/layered-image-build/scripts/pull-layer.sh devbox-ssh ssh
bash ../../../common/layered-image-build/scripts/rollback.sh devbox-ssh base
APPLY=1 bash ../../../common/layered-image-build/scripts/tag-retention.sh   # 默认 dry-run
```

CI（`.github/workflows/devbox-ssh-build.yml`）：validate（语法+引擎单测+bats 解析+compose）
→ build（全链，SKIP 生效，GH_TOKEN 供 buildkit secret）→ 引擎 verify 全链。

## 状态与谱系

- `state/layers.json`：当前各层内容 tag（本地生成物，不入库）。
- `state/history.log`：构建/回滚审计。
- `context/ca/`：企业私有 CA（orgflow-caddy.crt；构建时注入上下文，参与 core 哈希）。

## 注意事项

1. `dockerfiles/Dockerfile`（ssh 层）顶层 `ARG BASE_LAYER_TAG` 的**默认值必须存在**，
   供引擎探测 FROM 名；实际构建由引擎以 `BASE_LAYER_TAG=<上游内容 tag>` 覆盖。
2. args 段任何值变更（含注释）→ 该层哈希变化 → 本层及下游重建。
3. copy_entries 列出的路径必须真实存在，否则哈希阶段即失败（fail-fast）。
4. verify.sh 探针里 `分层边界` 用例（如 ssh 层无 dsh/magpie）是分层正确性的最后防线，
   不得删除断言，只能随层内容演进同步更新。
5. 旧版文档（IMG-LAYER-001 devbox 三层方案）已由本引擎方案取代并归档于 git 历史。
