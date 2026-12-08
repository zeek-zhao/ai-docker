# devbox 三层镜像构建方案（代码外）

- 文档编号：IMG-LAYER-001 · 版本：v1.1 · 2026-12-09T07:00:00+08:00
- 维护人：zeek.zhao
- 状态：**已确认（2026-12-09 用户批准全部决策），实施中**
- 位置：代码外 `/home/jenkins/zeek_work/layered-image-build/`，不修改 `ai-docker/solutions/devbox/Dockerfile` 及任何仓库代码。

## 0. 已确认决策（2026-12-09，全部经用户批准）

| # | 决策点 | 结论 |
|---|---|---|
| D1 | 与现有流程关系 | **替代现有流程**：dsh 层产出即最终运行镜像；`devbox-build.yml` 的 build-and-push 改造为分层构建 job（magpie/tailscale 镜像流程不动） |
| D2 | 构建位置 | **GitHub CI**（devbox-build.yml 分层 job；runner 上 `npm view`/下载保留重试） |
| D3 | base 层 ARG | **锁定当前 build 实际值**，写入 `layers.yaml base.args` 固化；变更即触发 base 重建 |
| D4 | STRICT/FORCE | **STRICT=1**（关键插件无兼容版本即中止）；**FORCE 默认 0** |
| D5 | 私有 CA/subscription | **GitHub Secrets**：`DEVBOX_CA_CRT`、`DEVBOX_SUBSCRIPTION_JS`（用户负责配置）；CI 构建期注入 `.buildctx`，不落盘 |
| D6 | 切换节奏 | **验证后即切换**：首次分层构建+verify 通过后，`deploy-state.yaml images.devbox` 改指 dsh 层**固定内容寻址标签**（非浮动别名），全栈 `--force-recreate` 复验 |

---

## 1. 目标与原则

1. 将现有 644 行的 `solutions/devbox/Dockerfile` 按"稳定度"拆为三层镜像：
   - **base 层**：操作系统、语言工具链、vim、常用服务二进制等"重编译"内容；不含 dsh；只要基础 Dockerfile 哈希不变就完全不重建。
   - **config 层**：基于 base，COPY 所有本地配置/脚本/入口等；对全部被 COPY 的文件与目录内容计算总哈希；内容不变则不重建。
   - **dsh 层**：基于 config，加入 dsh CLI + 动态生成的插件清单/依赖；每次检查 dsh 版本与插件兼容最新版本，只有版本/插件哈希变化才重建。
2. 标签体系同时提供"内容寻址标签"（`<层>-<哈希>`）和"浮动别名"（`base` / `config` / `dsh` / `latest`），别名始终指向最新哈希。
3. 构建全流程在代码外目录完成；只在需要时读取仓库中的配置/脚本作为 COPY 源，不写回仓库。
4. 失败可回滚：构建失败不动别名；回滚到上一个已验证哈希；拉取后校验 digest/内容。

## 2. 目录结构（代码外）

```
/home/jenkins/zeek_work/layered-image-build/
├── README.md                       # 本方案总览与快速使用说明
├── config/
│   ├── layers.yaml                 # 各层定义：Dockerfile 源、COPY 清单、依赖层、标签规则
│   ├── plugin-sources.snapshot.yaml # 构建时从仓库 plugin-sources.yaml 复制的快照（用于哈希）
│   └── registry.yaml               # registry/仓库/别名前缀/保留策略
├── dockerfiles/
│   ├── Dockerfile.base             # 从现有 Dockerfile 抽取：xray-src/base/devtools/toolchain-build/config/vim-fast/services/homepage-src 中"非 dsh"部分合并
│   ├── Dockerfile.config           # FROM base 镜像，COPY 配置/脚本/入口/tests/compose 等
│   └── Dockerfile.dsh              # FROM config 镜像，COPY dsh-build 产物 + 动态生成配置
├── scripts/
│   ├── hash.sh                     # 统一哈希计算（指定文件列表/目录集合 → 总 sha256）
│   ├── resolve-dsh.sh              # 解析 dsh 最新版本 + 插件兼容版本 → 版本清单与哈希
│   ├── build-layer.sh              # 按层构建：哈希判定 → build → tag → push → 更新别名
│   ├── pull-layer.sh               # 拉取指定层/别名并校验 digest
│   ├── rollback.sh                 # 失败回滚：别名指回上一哈希/上一清单
│   └── verify.sh                   # 构建后/拉取后内容验证（标签、版本、文件存在性）
├── state/
│   ├── .gitkeep
│   ├── layers.json                 # 当前各层生效哈希/标签/digest 状态（本地状态文件）
│   └── history.log                 # 构建/回滚审计日志
├── context/
│   ├── .gitkeep                    # 构建上下文暂存区（构建后清理，临时文件不入库）
│   └── ca/                         # 私有 CA（若需）
└── out/
    └── .gitkeep                    # 构建日志/报告（临时，可清理）
```

## 3. 源文件映射（现有 Dockerfile → 三层）

| 现有 stage | 归入层 | 说明 |
|---|---|---|
| `xray-src`、`base`、`devtools`、`toolchain-build`、`config`（oh-my-zsh/tmux/fzf 等）、`vim-fast`、`services`、`homepage-src` | base | 重编译、低频变化；`toolchain-build` 保留 NVM/Go/Bun；**不含 dsh-build** |
| `final` 中 `COPY config/...`、`COPY tools/`、`COPY entrypoint*`、`COPY docker-compose.yml`、`COPY tests/`、`COPY scripts/render-config...`、`COPY config/profiles/`、`COPY config/templates/`、`COPY .buildctx/ca/` 等 | config | 全部本地配置与脚本；COPY 源清单见 `layers.yaml` |
| `dsh-build`（含 `gen-dsh-plugin-list.sh`、`plugin-version-match.sh`、`plugin-sources.yaml`、`cordis.yml`/`cordis.patch.yml`、`pnpm install`、`dsh-version.env`、`skel-dsh`、`dsh-global`） | dsh | 动态解析版本 + 插件兼容清单后构建；产物为 `/out/skel-dsh`、`/out/dsh-global`、`/out/dsh-version.env` |
| `final` 中 dsh 相关 COPY（`COPY --from=dsh-build ...`） | dsh | 改在 Dockerfile.dsh 中 COPY 上述产物到 `/etc/skel/.dsh/profiles/desktop/`、`/opt/dsh-global/`、`/opt/devbox/dsh-version.env` |

> 注意：`services`/`toolchain-build` 中含 `GH_PROXY`、镜像源等 ARG；在 `layers.yaml` 中固定这些 ARG 的默认值，任何变化都计入 base 哈希（确保"基础 Dockerfile 哈希不变就不重新编译"）。

## 4. 哈希计算口径

### 4.1 base 层哈希

- 输入：`dockerfiles/Dockerfile.base` 内容 + `layers.yaml` 中 `base.args` + 构建上下文中被 base 阶段 COPY 的文件（当前 `config/gitconfig`、`config/caddy/authgate/`、CA 证书集合；若抽取后 base 内仍有 COPY 则一并纳入）。
- 算法：对每个文件按路径排序，计算 `sha256(相对路径 + '\0' + 文件内容)`，再对所有结果拼接取 sha256；Dockerfile 本身作为普通文件纳入。
- 输出：`base-<前 12 位>`（例如 `base-a1b2c3d4e5f6`）。

### 4.2 config 层哈希

- 输入：`Dockerfile.config` + 其 FROM 的 base 标签（含完整哈希）+ `layers.yaml` `config.copy_entries` 列出的**每一个文件或目录**：
  - 文件：内容哈希；
  - 目录：递归展开所有普通文件（排除 `.git`、`node_modules`、`.DS_Store`、临时文件），按相对路径排序逐文件哈希，再聚合；
  - 符号链接：按目标路径字符串参与哈希（不跟随）。
- 同样按"路径 + 内容"逐项聚合；输出 `config-<12 位>`。
- 语义：只要任何被 COPY 的文件内容或路径集合变化 → 哈希变化 → 重建 config 及其下游 dsh（因 dsh FROM config）。

### 4.3 dsh 层哈希

- 输入：
  1. `Dockerfile.dsh` 内容；
  2. config 层完整标签；
  3. 解析得到的 `DSH_VERSION`（npm 具体版本，如 `0.2.1`）；
  4. 插件清单哈希：由 `resolve-dsh.sh` 动态生成 `package.json`（与现有 `gen-dsh-plugin-list.sh` 同逻辑：核心 bundle + 第三方插件兼容版本），对生成的 `package.json` 内容取 sha256；
  5. `cordis.yml` / `cordis.patch.yml` 内容哈希；
  6. `plugin-sources.snapshot.yaml` 内容哈希。
- 输出：`dsh-v<DSH_VERSION>-<插件哈希前 12 位>-<配置哈希前 8 位>`，例如 `dsh-v0.2.1-9f8e7d6c5b4a-1a2b3c4d`。
- **固定版本标签**：额外打 `dsh-v<DSH_VERSION>-<插件哈希前 12 位>`（不含 config 哈希），保证同一 dsh 版本+插件集合的稳定标识；再打 `dsh-v<DSH_VERSION>` 别名（指向该版本当前最新插件哈希）。
- 判定"版本最新"：`npm view @deepseek-ai/dsh@latest version`（带重试）；`DSH_VERSION=latest` 时解析为具体版本；若显式指定版本则校验其存在。
- 判定"插件兼容最新"：复用 `plugin-version-match.sh` 与 `gen-dsh-plugin-list.sh`（代码外调用，不修改它们）生成清单；与上一版清单哈希比较；"不兼容/无版本"的插件保持原策略（strict 模式可中止构建）。

## 5. 标签命名规则与别名

| 层 | 内容寻址标签（示例） | 浮动别名 | 说明 |
|---|---|---|---|
| base | `devbox:base-<12hex>` | `devbox:base` | 指向最新 base 哈希；base 哈希不变不重建 |
| config | `devbox:config-<12hex>` | `devbox:config` | 指向最新 config 哈希；内容变化才重建 |
| dsh | `devbox:dsh-v<版本>-<插件12hex>-<配置8hex>` | `devbox:dsh`、`devbox:dsh-v<版本>`、`devbox:dsh-v<版本>-<插件12hex>` | 固定版本标签不漂移；别名指向最新 |
| 最终运行 | 复用现有 `devbox:<tag>` / `devbox:latest` | — | 由后续 `deploy-up.sh` 消费；本方案产物为三层基础镜像，最终 `devbox:latest` 可由 dsh 层 `FROM` 链继续构建或单独 alias |

Registry 统一：`ghcr.io/zeek-zhao/devbox`。推送用 `<TOKEN-redacted>`（走环境变量，不落文件）。

## 6. 缓存判定逻辑

```
build_layer(layer):
  h = compute_hash(layer)                  # 第 4 节口径
  if remote_manifest_exists("devbox:<layer>-" + h):   # 已存在同内容镜像
      ensure_alias(layer, h)               # 只更新别名（若指向旧哈希）
      skip build
  else:
      build --tag devbox:<layer>-<h>       # FROM 上层别名/固定标签
      verify(digest, content)
      push tagged
      update_alias(layer, h)               # 仅成功后更新
  write state/layers.json + history.log
```

- 向上依赖：config 层 FROM `base-<h>`（固定哈希，不用浮动别名），dsh 层 FROM `config-<h>`（固定哈希）——避免别名漂移导致缓存误命中。
- 若 base 哈希变化 → config 层必然重建（FROM 变）→ dsh 层重建；符合预期。
- 若 config 哈希变化但 base 不变 → base 复用，config/dsh 重建。
- 若 dsh 版本/插件哈希变化但 config 不变 → 仅 dsh 重建。
- 强制重建：`FORCE=1` 跳过"远程已存在"判定，但仍按新哈希打标签（若内容未变则同标签覆盖）。

## 7. 构建与拉取流程（交接 AI 按序执行）

### 7.1 准备
1. 在代码外目录创建第 2 节结构（本方案文档已给）。
2. 从仓库复制只读快照：
   - `config/dsh/plugin-sources.yaml` → `config/plugin-sources.snapshot.yaml`
   - 现有 Dockerfile 作为抽取源（只读，不修改）。
3. 设置环境变量：`GH_TOKEN=<TOKEN-redacted>`（或本地 token 环境变量名），`REGISTRY=ghcr.io/zeek-zhao`，`IMAGE=devbox`。

### 7.2 版本/插件探测
4. `scripts/resolve-dsh.sh`：
   - `npm view @deepseek-ai/dsh@latest version`（重试 3 次）；
   - 调用仓库 `gen-dsh-plugin-list.sh --dsh-version <resolved> --sources <snapshot> --out <context>/dshgen`，生成 `package.json` 与兼容版本报告；
   - 输出 `state/resolved.json`：`{"dsh_version":"...","plugin_hash":"...","generated_at":"..."}`；
   - 若任一关键插件无兼容版本且 STRICT=1 → 中止，不构建。

### 7.3 分层构建
5. `scripts/build-layer.sh base` → 计算 `base-hash` → 判定 → 构建/推送 → 更新 `base` 别名。
6. `scripts/build-layer.sh config` → FROM `base-<h>` → 计算 `config-hash` → 构建/推送 → 更新 `config` 别名。
7. `scripts/build-layer.sh dsh` → FROM `config-<h>` → 结合 resolved.json 计算 `dsh-...` → 构建/推送 → 更新 `dsh` / `dsh-v<版本>` / `dsh-v<版本>-<插件>` 别名。
8. 每层完成后 `scripts/verify.sh <layer> <tag>`：拉取镜像、`docker run --rm` 检查关键文件/版本文件存在且内容符合预期。

### 7.4 拉取使用
9. `scripts/pull-layer.sh <layer>[:<hash|alias>]`：先 `docker pull`，再 `docker image inspect` 校验 RepoDigests 与 state 一致；失败则退出非零并记日志。
10. 部署侧（现有 `deploy-up.sh`）如需指向新镜像，取最新 dsh 层标签或最终 `devbox:latest`（由交接 AI 决定是否在 dsh 层后追加一个 `final` 别名步骤；本方案建议保留现有 `devbox:latest` 作为运行入口，三层镜像作为构建缓存底座）。

## 8. 失败回滚

1. **构建失败**：不动任何别名；删除本地半成品标签；`history.log` 记录失败原因与哈希。
2. **验证失败**：不更新别名；若别名已被前一次成功运行更新，则调用 `scripts/rollback.sh <layer>` 把别名重新指向 `state/layers.json` 中上一成功哈希（保留的旧标签镜像仍在 registry 中，直接 re-tag + push）。
3. **拉取失败/校验失败**：保留当前运行容器不变；记录失败，使用上一 digest 重新拉取；必要时 `./deploy-up.sh up -d --force-recreate` 全栈回滚（见风险点）。
4. **版本探测失败（npm 不可达）**：重试 3 次后中止，不构建、不回滚别名（避免半新状态）。
5. 每次成功/失败都写 `state/history.log`（时间、层、哈希、标签、digest、结果、操作人）。

## 9. 验证方式

- **构建期**：`bash -n` 所有脚本；YAML parse；`docker build` 成功退出；`docker run --rm <image> sh -c 'test -f ...'` 检查文件。
- **标签期**：`skopeo inspect docker://ghcr.io/...:base` 的 Digest 与 `state/layers.json` 一致；固定版本标签不可漂移（连续两次 resolve 同版本+同插件哈希应得到同标签）。
- **内容期**：
  - base：`cat /opt/devbox/versions.json` 不含 dsh 字段；`which dsh` 应为"不存在"（证明基础层不含 dsh）；
  - config：所有预期配置/脚本文件存在且内容与源快照一致（抽样 sha256 对比）；
  - dsh：`cat /opt/devbox/dsh-version.env` 的 `DSH_VERSION` 与 resolved.json 一致；`/etc/skel/.dsh/profiles/desktop/package.json` 的 bundles 与生成清单一致；
- **运行期（最终部署后）**：沿用现有口径 e2e 26/26 + bats 125 全绿；三容器 healthy；DSH Agents 可见 DeepSeek Harness；Magpie token/MCP/skill → DSH 链路专项确认（与执行报告一致）。

## 10. 注意事项与风险

1. **本方案不改变现有 Dockerfile**：三层 Dockerfile 从现有文件抽取，抽取过程必须逐 stage 对照，避免遗漏 ARG/ENV（尤其 `GH_PROXY`、镜像源、pnpm storeDir 修复注释对应的逻辑）。
2. **构建上下文差异**：现有 `build.sh` 会注入宿主机私有 CA 到 `.buildctx/ca/` 并校验 `subscription.js` 两副本一致；抽取后 base/config 阶段若仍需这些文件，必须在代码外重建同样的 `.buildctx` 与校验逻辑，否则构建失败或行为变化。
3. **pnpm storeDir 陷阱**：dsh 层仍须保留 `pnpm-workspace.yaml` 的 `storeDir: '/home/dev/.pnpm-store'` 与 `.npmrc`，否则运行期 dev 用户 install 全挂（历史 DL-009/DL-010 教训）。
4. **单文件 bind mount inode 钉死**：分层镜像构建后部署时若脚本是 bind 挂载，必须全栈 `--force-recreate`，否则容器内仍是旧文件。
5. **网络抖动**：213 宿主出海不稳，构建期所有下载（npm/pnpm/git/curl）必须保留现有重试逻辑；新脚本的 `npm view` 也需重试。
6. **敏感信息**：`<TOKEN-redacted>` 只走环境变量；`config/values.yaml`、`deploy-state.yaml` 等真实凭证只以只读方式参与哈希/COPY，不进入代码外目录的持久化文件（除非本地 600 临时且用完即删）。
7. **别名更新原子性**：先 push 内容寻址标签成功，再 push 别名；禁止先移动别名后构建。
8. **registry 权限**：GHCR 需 `write:packages`；token 过期会导致 push 失败，需在失败信息中明确提示，不重试 authentication 循环。
9. **插件兼容策略**：`plugin-sources.yaml` 中 URL 型包（如 dsh-bot-toggle、dsh-web-notification）不参与 npm 版本匹配，但其 URL 内容变化应计入插件哈希（可在 resolve 阶段对 URL 字符串取哈希）。
10. **与执行报告的关系**：本镜像分层方案是**独立方案**，与 `EXECUTION-HANDOFF-20261208.md` 中的"基于 main 生成并拉取 devbox/magpie/tailscale 镜像"有交叉；若两者同时执行，须先完成分层方案评审，再由用户决定最终采用哪套镜像生成流程，避免重复构建/标签冲突。

## 11. 修订历史

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-08T17:30:00+08:00 | 首版方案（待确认，未实施） |
| v1.1 | 2026-12-09T07:00:00+08:00 | 用户批准全部决策（§0）：替代现有流程 / GitHub CI / ARG 锁当前值 / STRICT=1 FORCE=0 / CA 走 Secrets / 验证后切换；转入实施 |
