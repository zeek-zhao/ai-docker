# REQ-004 · devbox-dsh 方案独立设计文档

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

> 文档编号：REQ-004（全局需求序号，序号表见 §4.5）· 版本：v1.2 · 2026-12-14 · 维护人：zeek.zhao
> 方案目录：`solutions/devbox-dsh/`（仓库 `ai-docker-main`）
> 写作口径：勘查实况取证（一律给 `file:line`）；用户口径照录（§4.1）；未执行/未核实事项显式标注「待执行 / 待勘查 / 待确认」（仓库根 `AGENTS.md` §3.5 诚实性红线）。真实密钥零出现：涉密变量一律以环境变量名或「见 docs/规范/19」指代。
> **v1.1 拆分口径**：本文档收敛为设计六要素——原始需求（§4）/ 实现方式（§5）/ 架构设计（§6）/ 测试方法（§7）/ 部署方式（§8）/**备份方式（§9）**；原「工程遗留问题」章整体迁出至 `docs/GAP-REQ-004-devbox-dsh-差距与待办.md`（§10 仅留引用行），历史/差距与弥补待办以该 GAP 文档为唯一载体，本文不重复登记。v1.2 新增「10 规范符合性」章（对齐 docs/规范/20-解决方案统一设计规范.md）。

---

## 1 范围

### 1.1 适用范围

本文档是 devbox-dsh 方案（`solutions/devbox-dsh/`）的**独立设计文档**，按拆分规范组织为设计六要素：

1. **原始需求**（§4）：方案定位与能力边界，用户口径照录与需求序号映射；
2. **实现方式**（§5）：分层镜像、版本自动获取、插件清单生成器、启动钩子链、配置渲染、运维工具，全部按仓库实况撰写；
3. **架构设计**（§6）：compose 栈拓扑、方案间关系与调用矩阵、接口契约；
4. **测试方法**（§7）：方案内测试资产、分层内容验证、CI devbox-dsh-build 门禁；
5. **部署方式**（§8）：镜像产物、deploy-up 栈编排与 depends_on 链、本地一键部署壳；
6. **备份方式**（§9）：栈配置的备份链与还原（compose volumes、凭证/部署态备份链、基座 v21 配置备份链、reset 口径）。

### 1.2 不在本文范围

- 代码实现与修改（本批任务铁律：只产出文档，无代码变更、无 git commit）；
- 基座镜像内部实现（归 REQ-003 devbox-ssh）、Magpie 网关实现（归 REQ-002 magpie-gw）、MCP 定制服务（归 REQ-001 mcp-gw）、Tailscale sidecar 实现（归 REQ-005 devbox-ts）；
- **工程遗留问题与弥补待办**：全文迁至 `docs/GAP-REQ-004-devbox-dsh-差距与待办.md`（§11 引用）；
- 本文档不视为 docs/规范/16 G-04「docs/ 最小集（01/03/04）」整改的完成凭证（GAP-004-01）。

## 2 规范性引用文件

| 引用 | 用途 |
|---|---|
| `AGENTS.md`（仓库根） | 全局硬性约束（§3 脚本边界/诚实性/配置单一来源） |
| `docs/规范/00-文档管理规范.md` | 文档编号与修订历史规范 |
| `docs/规范/01-镜像管理规范.md` | 镜像 tag 通道与 rolling 别名口径 |
| `docs/规范/02-网络方案.md` | 部署口径（§8 引用其 devbox-dsh 部署壳表述） |
| `docs/规范/10-CI流水线设计.md` 及 10.1/10.2/10.4 | CI 触发矩阵、产物出口、W3 改造清单（§7.3 引用） |
| `docs/规范/13.1-备份与快照库.md` | 备份仓与快照契约、bk_* 函数族、收编清单（§9 引用） |
| `docs/规范/13.2-配置渲染与校验库.md` | render-config 渲染链口径 |
| `docs/规范/14-重复代码清理方案.md` | 游离文件 devbox-ssh-v21/config.yaml 处置前置（§9.4 引用） |
| `docs/规范/15-通用一键还原设计规范.md` | 还原分级 L1/L2/L3 与适配矩阵（§9.5 引用） |
| `docs/规范/16-代码解决方案设计规范.md` | 方案目录规范与 G-04/G-05 整改条目（GAP 文档引用） |
| `docs/规范/18-devbox-stack移除方案.md` | Q4/Q7 遗留与移除走向（GAP 文档引用） |
| `docs/规范/19-Key统一管理规范.md` | key 链唯一权威（§6.7、§9 引用，不重复登记） |
| `docs/tasks/README.md` | 治理任务拆分索引（GAP 文档 §4 弥补路线对齐） |
| `docs/GAP-REQ-004-devbox-dsh-差距与待办.md` | 本方案差距总表与弥补待办唯一载体（§11 引用） |
| `common/layered-image-build/`（IMG-LAYER-002 共享引擎） | 分层构建引擎，方案内不复制引擎代码 |

## 3 术语和定义

| 术语 | 定义 |
|---|---|
| DSH | DeepSeek Harness，npm 包 `@deepseek-ai/dsh`，本方案的应用主体；运行形态为容器内 `dsh web`（Cordis UI） |
| Cordis / patch 层 | DSH 的 profile 组合体系：`cordis.yml` 为空根，树由 package.json `dsh.profile.bundles`、`cordis.patch.yml` 与 `--patch` 叠加构成（`config/dsh/cordis.yml:1-4`）；patch 运行期由 magpie Agents UI 管理（`config/dsh/cordis.patch.yml:1`） |
| 插件骨架（skel） | 构建期生成、随镜像置于 `/etc/skel/.dsh/profiles/desktop/` 的 profile 种子（`Dockerfile.dsh:85`） |
| 网关模式 / 兼容模式 | 以 `MAGPIE_GW_URL` 判定：非回环值 = 网关模式（magpie-gw 独立栈）；空/`127.0.0.1:3425`/`localhost:3425` = 兼容模式（回环内嵌旧路径）（`entrypoint.d/45-gw.sh:29-34`） |
| 回环 key 链 | 兼容模式下 usage key 经本地凭证库生成并持久化于 `/var/lib/devbox/magpie-gateway-key`，DSH provider 经回环 3425 携 key 调用（`docs/规范/19` 表行 3/149） |
| trusted-host | DSH web 校验 `X-Forwarded-Host` 的显式信任名单；本方案启动期收集五类来源逐个传入 `--trusted-host`，禁通配符（`entrypoint.d/60-dsh.sh:224-297`） |
| sidecar | devbox-ts 容器（REQ-005）：持有 Tailscale 身份与网络栈，主容器 `network_mode: "service:devbox-ts"` 共享（`docker-compose.yml:67`） |
| 内容寻址 tag | 镜像 tag `dsh-<hash12>` 形态，由分层构建引擎产出（`README.md:18`、`layered/config/layers.yaml:8`） |
| 单文件全量备份 | `backup-credentials.sh` 产物形态：`backup/<host>.yaml`（600）六节结构 meta/services/credentials/tokens/runtime_links/sites（+deploy_state 内嵌），一台机器全部信息归档于一个文件（`develop/devbox/local/scripts/backup-credentials.sh:4-9,77-119`） |
| 栈字段 | 部署值备份索引 `index.yaml` 中每条记录的检索字段集：sharecode/host/deployed_at/image_digest/profile/ts_hostname（`develop/devbox/local/scripts/backup-deploy-values.sh:5-6,73-86`） |
| 还原分级 L1/L2/L3 | docs/规范/15 §4 统一契约：L1 compose restart / L2 up --force-recreate / L3 down -v 全删重建+配置重拉（`docs/规范/15:97,22`） |
| reset 口径 | `docker compose -p devbox down -v --remove-orphans` 全删重建（`solutions/devbox-ssh/tools/runtime/redeploy-clean.sh:15`）；命名卷随之销毁，宿主 bind 不受影响（§9.5） |

## 4 原始需求

### 4.1 用户口径（照录）

> **定位：基于 DSH 做增强，提供 DSH 的 UI 服务；能自动获取 DSH 的相关版本，生成插件列表并可一键安装。**

全局需求序号：REQ-004。序号表见 §4.5。

### 4.2 能力分解与归属

用户口径分解为三项能力，全部归本方案：

| # | 能力 | 实况承载 |
|---|---|---|
| 1 | DSH 的 UI 服务 | 容器内 `dsh web --host 127.0.0.1 --port 3081`（`entrypoint.d/60-dsh.sh:296`）+ 基座 Caddy `/dsh/` 反代入口（`WEB_PORT` 默认 8000，`docker-compose.yml:44`）；token 免登链接落 `/run/devbox/dsh/url.txt`（`60-dsh.sh:332-334`） |
| 2 | DSH 版本自动获取 | 构建期 `npm view` 解析 DSH/cordis/engines.node 版本并落 `dsh-version.env`、`versions.json`（`dockerfiles/Dockerfile.dsh:29-39,94-99`）；运行期 `upgrade.sh --check` 对照镜像记录与上游 latest（`tools/ops/upgrade.sh:46-54`） |
| 3 | 插件清单生成与一键安装 | 构建期 `plugin-sources.yaml` → `gen-dsh-plugin-list.sh` → package.json（依赖+ bundles）→ `pnpm install` 烘焙进镜像骨架（`Dockerfile.dsh:41-59`）；面板内安装走同一 pnpm store；诊断/恢复工具 `dsh-plugin-doctor.sh`、`dshmarket-restore.sh` |

### 4.3 边界界定

| 关注点 | 归属 | 依据 |
|---|---|---|
| 基座运行时（系统基座/语言工具链/服务面/ssh+auth-gate/入口框架/渲染引擎） | **REQ-003 devbox-ssh** | 本方案镜像 `FROM devbox-ssh:ssh`（digest 固定，`README.md:5-11`、`layers.yaml:3-4`、`Dockerfile.dsh:3-5`） |
| 模型与 MCP 网关 | **REQ-002 magpie-gw** | v20 D2 起内嵌 magpie 容器移除，面板/网关走 magpie-gw 独立栈；DSH 经 magpie provider 接入（`docker-compose.yml:53-54,94`；key 链唯一权威见 `docs/规范/19`） |
| MCP 定制服务 | **REQ-001 mcp-gw** | 本方案仅保留 stdio 服务持久安装目录 `./mcp-servers:/opt/mcp-servers`（`docker-compose.yml:119`），不实现服务本体 |
| devbox-ts（Tailscale sidecar） | **REQ-005 devbox-ts** | 拍板形态 = 独立方案 + 附加组件编排；本文档只写接口引用（端口发布在 sidecar、共享 netns），不内嵌其实现 |
| DSH 应用差量（钩子真身/DSH 配置/插件链/bats/tests/DSH 专属工具） | **本方案（REQ-004）** | `README.md:13-16`、`layers.yaml:26-41` copy_entries 全集 |

### 4.4 基线桩与钩子真身

基座（REQ-003）镜像带全套入口钩子桩；本方案以同名文件**覆盖**提供真身，并删除被取代的基线桩：

- 覆盖：`60-dsh.sh`、`45-gw.sh`、`70-tailscale.sh`、`90-smoke.sh`（`layers.yaml:27-30`）；
- 删除：`50-magpie.sh`（v20 D2：保留会按 source 顺序后加载覆盖 45-gw 定义，`Dockerfile.dsh:107-109`）；
- 函数名兼容：`45-gw.sh` 保持基线 `entrypoint.sh main()` 固定调用点 `ensure_magpie_keys/start_magpie`（`45-gw.sh:4-5`）。

### 4.5 全局需求序号表（口径照录）

| 序号 | 方案 | 独立设计文档 |
|---|---|---|
| REQ-001 | mcp-gw | docs/需求/REQ-001-*（由对应子任务产出） |
| REQ-002 | magpie-gw | docs/需求/REQ-002-*（同上） |
| REQ-003 | devbox-ssh | docs/REQ-003-*（同上） |
| **REQ-004** | **devbox-dsh** | **本文档**（docs/REQ-004-devbox-dsh-设计文档.md） |
| REQ-005 | devbox-ts | docs/需求/REQ-005-*（同上） |

### 4.6 整改归属口径（一行注记）

docs/规范/16 G-04/G-05 的任务归属口径差异（docs/tasks T-18/T-19 覆盖域 vs 需求简报「T-19 域」）及 G-04/G-05 现状（`docs/规范/16:298-299`，均待执行）——详见 GAP 文档 §3.1/§3.2（GAP-004-01/02、GAP-004 归属差异条目）；本文档 §6.7 已把 settings/patch 契约写实，可作 G-05 输入，但不构成整改完成凭证。

## 5 实现方式（勘查实况）

> 勘查时间 2026-12-14，对象为工作区实存文件。任务口径中的 `Dockerfile.app`、`gen-magpie-plugin-list` 与实况命名不符：实况为 `dockerfiles/Dockerfile.tools` + `dockerfiles/Dockerfile.dsh` 两段 Dockerfile 与 `tools/build/gen-dsh-plugin-list.sh`，下文按实况撰写（名差清单登记 GAP）。

### 5.1 目录与分层构建

- 分层清单 `layered/config/layers.yaml:6-9`：`solution: devbox-dsh`、`chain: [tools, dsh]`；链上只允许镜像依赖，`dsh` 层 `from_layer: tools`（digest 固定 FROM，`layers.yaml:19-22`）。
- tools 层（E4 D1）：Chromium 官方 deb + playwright-core 烘焙 `/opt/e2e` + 构建期 headless 冒烟（`dockerfiles/Dockerfile.tools:16-32`）；FROM 上游 `devbox:ssh` 滚动别名经引擎解析 digest（`layers.yaml:12-13`）。
- dsh 层三段（`Dockerfile.dsh`）：`FROM ${TOOLS_REF}`（:11）→ `dsh-build`（`FROM node:${DSH_NODE_VERSION}-bookworm-slim`，:14；node 版本由 `layers.yaml:24` `DSH_NODE_VERSION: "22.14.0"` 注入；npm 源 `NPM_REGISTRY=https://registry.npmmirror.com`，`layers.yaml:25`）→ app 组装（:67 起）。
- 构建入口 `scripts/build.sh:19-24`：薄壳委托共享引擎 `common/layered-image-build/scripts/build-layer.sh`；`LAYER=dsh` 或 `all`。
- 方案内验证 `layered/verify.sh`：tools 层 5 项 / dsh 层 14 项断言（CLI 可执行、版本记录在位、插件骨架 storeDir、钩子非桩、compose 无内嵌 magpie、gw 钩子在位、versions.json 归属等，`layered/verify.sh:14-36`）。

### 5.2 DSH 版本自动获取（dsh-build 段）

`Dockerfile.dsh:29-39` 单一构建段完成版本解析与安装：

1. `npm view @deepseek-ai/dsh@${DSH_VERSION} version` 重试 4 次（指数退避 5/10/15/20s），4 次均失败即 `FATAL` 退出（:30）；`DSH_VERSION=latest` 为默认 ARG（:16），即「自动获取上游最新版」。
2. 同步解析 `engines.node` 与构建用 node 版本，打印对照（:32-34）。
3. `npm install -g --prefix=/out/dsh-prefix --allow-scripts=@deepseek-ai/dsh-subprocess-local,koffi,node-pty,protobufjs`（:35-37，3 次重试）。
4. 版本落档：`printf 'DSH_VERSION=... NODE_VERSION=... DSH_ENGINE_NODE=...' > /out/dsh-version.env`（:38）。
5. app 段组装：DSH 全局产物并入 nvm node、软链 `/usr/local/bin/dsh*`（:87-93）；`versions.json` 记录 `image/base_ref/dsh_version/node_version/dsh_engine_node/built_at/components`（components 标注 magpie 归 magpie-gw 远端栈、tailscale 归 devbox-ts 独立容器，:94-99）。

### 5.3 插件清单生成与一键安装

**手工维护入口（唯一）**：`config/dsh/plugin-sources.yaml`（22 条目：20 个 npm 名 + 2 个 URL 型；另有 1 条注释停用 `dsh-at-file`，:30-32；清单见附录 B）。

**清单生成器** `tools/build/gen-dsh-plugin-list.sh`（构建期执行，职责五步，:3-23）：

1. 解析 DSH 依赖的 cordis 版本（插件 peer 的真正目标，:50-59）；
2. 用内嵌 python 极简解析 YAML（避免 pyyaml 依赖，:64-86）；
3. 逐插件调 `plugin-version-match.sh` 判定「兼容的最新版本」；URL 型原样、range 型按约束（:95-123）；peer 无果回退 npm 最新稳定版并标注 `fallback-latest`（:106-117）；
4. 生成 `<out>/package.json`（dependencies + `dsh.profile.bundles`）与版本矩阵报告 `plugin-versions.tsv`（:121-158）；strict 模式下任一插件无兼容版本即中止（:163-166）。
5. 核心 bundle 固定 7 个内置包置于 bundles 前列（缺失会导致全部第三方插件 pending、3081 永不监听，:126-130）。

**版本匹配器** `tools/build/plugin-version-match.sh` 匹配规则五条（:15-21）：peer 为核心库 semver range → 用 cordis 实际版本判定；peer 为宿主白名单形态 → 用 DSH/Magpie 目标版本显式命中；无 peer 声明 → 相邻小版本兼容（fallback-minor）；从最新往回找第一个兼容版本即停（:95-103）；退出码 0=有推荐，4=无兼容。

**一键安装（镜像内烘焙）**：`Dockerfile.dsh:41-59` 在 dsh-build 段以 pnpm 安装清单到骨架，写入 `.npmrc` registry、固化 `storeDir: '/home/dev/.pnpm-store'`（DL-009，:48-49），校验 store 解析与 `@deepseek-ai` 产物在位后清理缓存（:54-59）。运行期面板「安装/升级」共用同一 store（见 §5.4 DL-009 守卫），即为「一键安装」的运行时通道；诊断兜底见 `tools/runtime/dsh-plugin-doctor.sh`（只读诊断，三根因输出，:2-6、:95-99）。

### 5.4 启动链（entrypoint.sh → 钩子真身 → 前台 Caddy）

`start_dsh()`（`60-dsh.sh:61-394`）按序执行（只列勘查确认的关键步骤）：

1. **v17 P0 home 共享**：`~/.dsh` 迁至宿主 bind `data/.dsh` 并留符号链接，使 magpie-gw 侧能扫到各档案 `cordis.patch.yml`（:63-78）。
2. **R38 补种 + v20 D2 网关渲染**：对 skel 种子幂等补种 `settings.yaml`（600）；含 `{{MAGPIE_GW_URL}}` 占位符时按启动 env 落值（:85-89）；存量 home/patch 内回环字面量 `http://127.0.0.1:3425/v1` 一次性迁移到当前网关地址（仅网关模式，:91-107）。
3. **DSH 定位**：`nvm which` 精确定位含 `dsh` 的 bin 目录，兜底遍历候选并全量打日志（:125-133）。
4. **web 档案播种**：desktop → web 播种（`_seed_web_profile`，:12-54）：空间预检 1.2 倍、CoW/硬链接回落、坏档案删重建、失败写 `seed-failed` 标记（v13）。
5. **DL-009 store 守卫**：幂等向两档案 `pnpm-workspace.yaml` 顶层写 `storeDir`，防 root 首跑把 store 记到 `/root` 致面板升级全败（:142-155）。
6. **v11 启动守卫**：web 档案属主回收、超 1h 安装中断残留清理（.tmp*/.staging）、npmrc registry 同步运行期源策略（:156-181）；`.dsh` 全局属主回收（:182-185）。
7. **RF-007 patch 播种**：`cordis.patch.yml` 改「缺失才播种」——magpie Agents UI 是 patch 唯一运行期写入方，启动强制同步会把 UI 下发配置打回仓库旧值（:186-201，头注释 `cordis.patch.yml:1`）。
8. **M15 对外地址链**：`DSH_PUBLIC_URL` 显式 > `PUBLIC_URL + /dsh/` > Tailscale 探测 > 容器 IP > `127.0.0.1` 兜底（:202-223）。
9. **trusted-host 五类收集**：分享域名 / Tailscale 100.x / 容器网卡 IPv4 / LAN IP / 额外来源，逐个列举禁通配符（:224-295），落 `trusted-hosts.txt`。
10. **启动与 token 抓取**：`runuser -u dev` 启动 `dsh web --host 127.0.0.1 --port 3081 --no-open --public-url ... --trusted-host ...`（:296-318）；日志行数锚定后只在新区间抓 token，落 `url.txt`（:298-337）。
11. **RF-007 P0-1′ 权限守卫循环（15s）**：基准矩阵 `.dsh` 树 dev:dev / patch=664 / settings.yaml 与 credentials=600 / 目录 755；收敛 magpie UI（root）写入的错位文件，不动内容（:341-373）。
12. **enabled 标记**：确认 3081 可连（HTTP 码非 000，401 亦算在监听）后写 `/run/devbox/dsh/enabled`，否则删除标记且 `/dsh` 走 503（:375-387）。

前置钩子 `start_magpie()`（`45-gw.sh:50-90`）：网关模式探测 `${MAGPIE_PANEL_BASE}/magpie/`（https，-k，≤60s）置 enabled；兼容模式探测内嵌 `127.0.0.1:3430`；失败只告警不阻塞核心服务。key 保障（`ensure_magpie_keys`，:36-48）：网关模式 key 由 kit values 提供、不在本地铸造；兼容模式 web/gateway 拆分双 key。

`90-smoke.sh`（入口自检）：探测 3000 HomePage / 8081 FileShare / 8082 SysView / 3081 DSH + magpie 路由（:40-46），随后前台守护 Caddy（:48-51）。`70-tailscale.sh`：sidecar 模式下仅等待共享 netns 内 `tailscale0` 出现、写 `ts-hosts` 兼容文件（:1-12）。

### 5.5 配置与 patch/settings 渲染

| 文件 | 语义 | 渲染/消费点 |
|---|---|---|
| `config/dsh/settings.yaml` | DSH provider 配置：magpie（openai-completions）与 magpie-responses（openai-responses）两组，`apiKeyEnv` 指向 usage key env，`baseURL: {{MAGPIE_GW_URL}}/v1` 为占位符（:7-9、:44-46） | 首启渲染 `60-dsh.sh:85-89`；存量迁移 :91-96 |
| `config/dsh/cordis.patch.yml` | patch 层首播种子（llm-pi-ai/插件市场/MCP 客户端/功能开关；本勘查仅通读前 80 行） | RF-007 缺失才播种（`60-dsh.sh:193-201`）；运行期归 magpie Agents UI；网关模式回环字面量迁移 :99-107 |
| `config/dsh/cordis.yml` | Cordis 空根（`[]`），树由 bundles + patch 组成 | 随骨架 COPY（`Dockerfile.dsh:26,47`） |
| `config/dsh/plugin-sources.yaml` | 插件清单唯一手工入口 | 构建期 `gen-dsh-plugin-list.sh`（§5.3） |
| `config/vpn/Caddyfile` | gw 占位化部署源，覆盖基层回环硬编码版（v20 E4 D5） | `Dockerfile.dsh:104-106` |
| values/manifest 渲染 | 归基座 REQ-003（`render-config --manifest /opt/devbox/config/manifest.yaml`，`docker-compose.yml:139-141`）；kit values 注入 `magpie_gw.{url,usage_key,panel_base}`（`README.md:15-16`） | — |

### 5.6 运维与诊断工具

| 工具 | 用途 | 证据 |
|---|---|---|
| `tools/ops/upgrade.sh`（RT-003 v1.1） | 运行期一键升级：Tailscale/DSH/Magpie/插件四通道；**v10 V5 口径：运行期升级非持久，重建即回滚，真升级走 CI 重建镜像**；`--check` 对照 versions.json 暴露漂移（:11-13、:46-54）；插件按新 DSH 版本经 plugin-version-match 自动匹配重装（:92-119） | `layers.yaml:37` |
| `tools/runtime/dsh-plugin-doctor.sh` | 面板安装失败只读诊断（npm prefix 属主 / registry 连通 / 残留锁 / dsh-web.log 错误分类，三根因结论指引） | :2-6、:95-99 |
| `tools/runtime/dshmarket-restore.sh` | 从 gist JSON 备份还原 dsh-market profile（TD-012）；脚本内置默认 gist 标识（:4-5），路径越权拒绝（:40） | `layers.yaml:39` |
| `tools/runtime/e2e-browser.mjs` | Playwright 浏览器 E2E | `layers.yaml:40` |
| `tools/build/smoke-browser.mjs` | 构建期 headless 冒烟 | `Dockerfile.tools:29,32` |

## 6 架构设计

### 6.1 compose 栈（两容器 + 手动 profile）

`docker-compose.yml`（v20 D2 起，文档编号 BD-002 v14.0，:2-3）：

- `devbox-ts`（REQ-005 sidecar）：`NET_ADMIN` + `/dev/net/tun`、身份卷 `tailscale-state`、发布 `${WEB_PORT:-8000}` 与 `${SSH_PORT:-2222}:22`（共享 netns 模式下端口必须发布在网络栈持有者，:21-51）；healthcheck `tailscale status`（:46-51）。
- `devbox`（本方案主容器，镜像默认 `ghcr.io/<owner>/devbox-dsh:latest`）：`network_mode: "service:devbox-ts"`（:67）；`depends_on: devbox-ts (service_healthy)`（:68-70）；healthcheck 探测 `https|http://127.0.0.1:${WEB_PORT}/login` 200/302（:71-76）；env 全集见附录 C（含 `ENABLE_DSH`、`MAGPIE_GW_URL`、`MAGPIE_API_BASE`、`MAGPIE_PANEL_BASE`、`MAGPIE_GW_USAGE_KEY`、`MAGPIE_WEB_KEY` 等，:93-100）；卷策略 E4 自包含——代码/配置一律随镜像交付，仅保留运行数据与 `./mcp-servers` 持久安装目录（:111-119）。
- 内嵌 `magpie` 服务**已移除**（:53-54 注释占位；`layered/verify.sh` 以「compose 无内嵌 magpie」为断言项）。
- `ts-cleanup`（`profiles: ["ts-cleanup"]` 手动触发）：渲染 tailscale-api-key 后执行清理脚本（:123-142）。
- 启动顺序（depends_on 链）：devbox-ts（healthy）→ devbox（magpie 由 magpie-gw 栈承担，D5 顺序链随 D2 收敛为两容器；依赖语义详见 §8.2）。

### 6.2 对 REQ-003 devbox-ssh（基座）

- 镜像依赖：`devbox-dsh → devbox-ssh:ssh（digest 固定）→ base → toolchain → core`（`README.md:5-11`、`AGENTS.md` §2.1）；tools 层 FROM 上游滚动别名由引擎解析 digest（`layers.yaml:12-13`）。
- 上游变化自动重建：workflow paths 监听 `solutions/devbox-ssh/**`（`.github/workflows/devbox-dsh-build.yml:13`）；构建前 `wait-digest.sh` 最长 40 分钟等待上游 digest（`devbox-dsh-build.yml:66-67`）。
- 继承面：系统基座/语言工具链/服务面（caddy/ttyd/filebrowser）/ssh+auth-gate/入口框架/渲染源与部署配置全套（`Dockerfile.dsh:3-5`）；verify 断言「上游 ssh 层边界保留」（`layered/verify.sh:19,28`）。

### 6.3 对 REQ-002 magpie-gw（模型与 MCP 网关）

- DSH 经 magpie provider 接入：`settings.yaml` 两组 provider 的 `baseURL` 均指向 `${MAGPIE_GW_URL}/v1`，鉴权 env 为 usage key（`config/dsh/settings.yaml:3-9,42-46`）。
- 网关模式（v20 D2 主形态）：`MAGPIE_GW_URL` 由 kit values 渲染（默认 `http://127.0.0.1:3425`，`docker-compose.yml:94`）；面板探测上游 `MAGPIE_PANEL_BASE`（默认 `https://127.0.0.1:8000`，`docker-compose.yml:99`）；`MAGPIE_API_BASE` 供 Caddy `/v1/*` 网关上游（gw 模式 = gw url，兼容模式回落回环 3425，`docker-compose.yml:100`）。
- 回环 key 链：usage key `MAGPIE_GW_USAGE_KEY`（兼容模式回落旧变量名，`docker-compose.yml:97`）与面板 `MAGPIE_WEB_KEY`（`?k=` 渲染用，:98）——登记、轮换、流向的唯一权威为 `docs/规范/19`（表行 1/3/10/149/150），本文不重复登记。

### 6.4 对 REQ-005 devbox-ts（sidecar）

- 拍板形态 = 独立方案 + 附加组件编排；本方案 compose 直接引用其服务定义并共享网络栈（`docker-compose.yml:21-51,67`）。
- 端口发布承接口：宿主 `WEB_PORT/SSH_PORT` 发布在 devbox-ts（D1/D3 约束，:42-45）；Tailscale 443 serve 由部署后钩子以 CLI 设置（v20-P1，:38-39）。
- 本方案消费其产物：`ts-hosts` 探测文件（`70-tailscale.sh:8-10`）、trusted-host 来源②（`60-dsh.sh:274-288`）。

### 6.5 对 REQ-001 mcp-gw（MCP 定制服务）

- MCP 定制服务归 REQ-001；本方案仅承载 stdio 服务持久安装目录 `./mcp-servers:/opt/mcp-servers`（`docker-compose.yml:119`），并经 magpie patch 的 MCP 客户端条目消费（`cordis.patch.yml` 头注释 :3）。

### 6.6 调用矩阵

| 调用方 → 被调方 | 端口 / 通道 | 协议 | 归属 | 证据 |
|---|---|---|---|---|
| 浏览器 → Caddy 入口（/dsh/、/login、/magpie/、/console/） | `${WEB_PORT:-8000}`（宿主发布于 devbox-ts） | HTTPS/HTTP | 入口=REQ-003 基座；/dsh/ 路由=REQ-004 | `docker-compose.yml:44`、`60-dsh.sh:296` |
| Caddy → dsh web（Cordis UI） | `127.0.0.1:3081` | HTTP（回环） | REQ-004 | `60-dsh.sh:296`、`90-smoke.sh:43` |
| dsh web → magpie-gw `/v1` | `MAGPIE_GW_URL`（默认回环 3425；gw 模式 kit values 注入） | HTTP openai-completions/responses | REQ-002 | `settings.yaml:9,46` |
| Caddy → magpie 面板（/magpie/、/console/） | `MAGPIE_PANEL_BASE`（默认 `https://127.0.0.1:8000`） | HTTPS(-k) | REQ-002 | `45-gw.sh:27,59`、`docker-compose.yml:99` |
| devbox 主容器 → devbox-ts | 共享 netns（`network_mode: service:devbox-ts`） | 内核网络栈 | REQ-005 | `docker-compose.yml:67` |
| devbox → MCP stdio 服务 | `/opt/mcp-servers`（bind 持久目录） | stdio | REQ-001 | `docker-compose.yml:119` |
| 构建期 → npm registry | `NPM_REGISTRY`（默认 npmmirror） | HTTPS | REQ-004（构建） | `layers.yaml:15,25` |

### 6.7 接口契约

#### 6.7.1 Cordis UI 端口与入口

- 容器内监听：`dsh web --host 127.0.0.1 --port 3081 --no-open --public-url "$DSH_PUBLIC_URL" [--trusted-host ...]×N`（`60-dsh.sh:296-297`）。
- 对外入口：基座 Caddy `/dsh/` 反代；EXPOSE `22 8080 10000 10001`（`Dockerfile.dsh:121`）；Caddy 监听 `=WEB_PORT`（宿主/TS 同端口）。
- 免登链接：启动日志抓取 `token=` 链接落 `/run/devbox/dsh/url.txt`（`60-dsh.sh:332-334`）；token 随容器重建重签发（docs/规范/19 表行 10）。

#### 6.7.2 env 契约（节选，全集见附录 C）

| 变量 | 默认 | 语义 | 证据 |
|---|---|---|---|
| `ENABLE_DSH` | `1` | DSH 功能总开关（0 时 `/dsh` 503 文案） | `docker-compose.yml:93`、`60-dsh.sh:61-62,391-393` |
| `MAGPIE_GW_URL` | `http://127.0.0.1:3425` | 网关 API 基址；回环=兼容模式 | `docker-compose.yml:94`、`45-gw.sh:26` |
| `MAGPIE_API_BASE` | `${MAGPIE_GW_URL}` | Caddy `/v1/*` 网关上游 | `docker-compose.yml:100` |
| `MAGPIE_PANEL_BASE` | `https://127.0.0.1:8000` | Caddy /magpie、/console 上游 | `docker-compose.yml:99`、`45-gw.sh:27` |
| `MAGPIE_GW_USAGE_KEY` / `MAGPIE_WEB_KEY` | kit values 渲染 | 网关 usage key / 面板 web key（值零出现，登记归 docs/规范/19） | `docker-compose.yml:97-98` |
| `DSH_PUBLIC_URL` | 空（启动链解析） | 对外地址显式覆盖（M15 链最高优先） | `docker-compose.yml:96`、`60-dsh.sh:202-223` |
| `WEB_PORT` / `SSH_PORT` | `8000` / `2222` | 入口与 ssh 宿主端口（发布在 sidecar） | `docker-compose.yml:44-45,84-85` |

#### 6.7.3 patch / settings 契约

- `settings.yaml`：`apiKeyEnv` 引用 usage key 环境变量、`baseURL` 以 `{{MAGPIE_GW_URL}}` 占位入库（`settings.yaml:7-9`）；启动期渲染 + 存量回环迁移（`60-dsh.sh:85-107`）；密钥基准权限 600（`60-dsh.sh:345`）。
- `cordis.patch.yml`：仓库版仅首播种子；`managed-by: magpie-agent-ui`，结构性强推需删除档案内 patch 后重启（`cordis.patch.yml:1`、`60-dsh.sh:186-201`）；基准权限 664（`60-dsh.sh:363`）。
- 权限矩阵守卫：15s 循环收敛（dev:dev / patch 664 / settings·credentials 600 / 目录 755，`60-dsh.sh:346-373`）。

#### 6.7.4 版本记录契约

- `/opt/devbox/dsh-version.env`：`DSH_VERSION / NODE_VERSION / DSH_ENGINE_NODE`（`Dockerfile.dsh:38`）。
- `/opt/devbox/versions.json`：`image/base_ref/dsh_version/node_version/dsh_engine_node/built_at/components`（:96）；`upgrade.sh --check` 消费（`upgrade.sh:46-54`）。

#### 6.7.5 healthcheck 与探测契约

| 探测 | 判定 | 证据 |
|---|---|---|
| compose devbox healthcheck | `https|http://127.0.0.1:${WEB_PORT}/login` 返回 200/302 | `docker-compose.yml:71-76` |
| compose devbox-ts healthcheck | `tailscale status --peers=false` 成功 | `docker-compose.yml:46-51` |
| RUN_DIR 标记 | `dsh/enabled`（3081 HTTP 码非 000）、`magpie/enabled`（面板探测成功）、`dsh/seed-failed`（播种失败） | `60-dsh.sh:375-387`、`45-gw.sh:66-72`、`60-dsh.sh:45-50` |
| 90-smoke 自检 | 3000/8081/8082/3081 + magpie 路由逐项 ✓/✗ 打点 | `90-smoke.sh:40-46` |

## 7 测试方法

### 7.1 方案内测试资产（实存清单）

- bats：`tests/{smoke,entry-matrix,policy,vpn,dsh,gw,mounts,ts-lan,v13-seeding-watermark,v14-ts-sidecar,v17-dsh-bridge}.bats` 共 11 个容器内用例文件（`layers.yaml:34`、`tests/` 实存）；另有 `tests/ts/`（mock-tailscale-api + 2 用例 + run 脚本）。
- 入口：`tests/run-tests.sh`（docs/规范/16 §7.1 红线：CI 一律经固定入口）；`tests/MATRIX.md` 为服务×入口 1v1 矩阵（每格要么有断言用例号、要么显式 SKIP 注明缺失 env，`MATRIX.md:2-4`）；`tests/REAL-HOST.md` 承载真机逐项勾选。
- 浏览器 E2E：`tools/runtime/e2e-browser.mjs`（Playwright，tools 层烘焙运行时）；构建期冒烟 `tools/build/smoke-browser.mjs`（`Dockerfile.tools:32`）。
- 注：`MATRIX.md:31-33` 用例计数（13 文件/147 例）与部分路径沿自 devbox 拆分前口径（含 `solutions/devbox/tests` 旧路径引用与 9999 端口入口清单，`MATRIX.md:32-35,38`），devbox-dsh 域内精确用例数以 `run-tests.sh` 实跑输出为准——刷新待执行（GAP-004-07/11）。

### 7.2 分层内容验证

`layered/verify.sh`（§5.1）：tools 层 5 项 + dsh 层 14 项断言；CI 侧由引擎 `verify.sh devbox-dsh all` 调用（`devbox-dsh-build.yml:75-76`）。

### 7.3 CI 门禁（devbox-dsh-build）

`.github/workflows/devbox-dsh-build.yml` 两 job：

- `validate`（:41-53）：全量 `bash -n` 语法检查（:43）→ 引擎单测 `engine.bats`（:47）→ compose config 校验（:49-52）。
- `build`（:55-81）：wait-digest 上游就绪（:67）→ ALIAS_PUSH 门禁构建（:72-74）→ 谱系校验 `verify.sh devbox-dsh all`（:75-76）→ tag retention `KEEP=3`（:77-81）。
- 触发：paths 监听本方案目录 + 上游 `solutions/devbox-ssh/**`（:13 及触发段）。
- 改造清单引用 docs/规范/10.4 §6 W3（C-301 触发改造 / C-302 KEEP 迁 config / C-303 wait-digest 包名核查 / C-304 缓存与产物落地），docs/规范/16 G-20（CI bats 直调核对）——细节登记 GAP 文档，本文引用不重复。

## 8 部署方式

### 8.1 镜像产物与构建

- 镜像：`ghcr.io/<owner>/devbox-dsh:{dsh-<hash12>, tools, latest, <yyyyMMdd-HHmm>}`（`README.md:18`；rolling 别名仅 main 抢占，`devbox-dsh-build.yml:72-74` ALIAS_PUSH 门禁）。
- 本地构建：`bash scripts/build.sh`（`LAYER=dsh` 单层 / 默认全链，`scripts/build.sh:19-24`）；构建前注入宿主企业私有 CA 到 `layered/context/ca/`（:12-17）。
- 校验：`bash layered/verify.sh dsh <tag>`（`README.md:20`；断言集见 §7.2）。
- 容器内部署自包含：compose/钩子/工具随镜像（`docker-compose.yml:115-118` E4 策略；`Dockerfile.dsh:110` `COPY docker-compose.yml /opt/devbox/compose.yaml`）。

### 8.2 deploy-up 栈编排与 depends_on 链

- **deploy-up（基座部署面，v21）**：`solutions/devbox-ssh/deploy-up.sh` 读取 deploy state 清单 → compose env 注入（`config/mirrors.lock.json` 锁镜像 digest）→ `docker compose -p devbox` 拉起本方案 compose 栈 → up 后自动设置 tailscale serve（勘查依据 `docs/规范/15:277`；v21 `init --backup-repo` 产出 deploy state 见 `docs/规范/15:274`）。该编排面归 REQ-003 devbox-ssh，本方案只消费其产物。
- **depends_on 链**：`devbox depends_on: devbox-ts (condition: service_healthy)`（`docker-compose.yml:68-70`）——devbox-ts healthcheck（`tailscale status`，:46-51）通过后 devbox 才启动；devbox 自身 healthcheck（`/login` 200/302，:71-76）为栈就绪判据。共享 netns 模式下网络栈由 devbox-ts 持有（`network_mode: "service:devbox-ts"`，:67），故顺序链不可倒置。
- 启动顺序总览：devbox-ts（healthy）→ devbox（`start_dsh()` 12 步启动链，§5.4）→ 前台 Caddy 守护；magpie 由 magpie-gw 独立栈另行拉起（不在本栈 depends_on 链内）。

### 8.3 本地一键部署壳（develop/devbox/local）

部署编排面归基座仓 `develop/devbox/local/`（AGENTS.md §2.1 develop 行：v19 起编排 devbox-dsh 栈，v20 D2 起为两容器 ts+devbox）：

- 叠加式 compose：`docker compose -p devbox -f solutions/devbox-dsh/docker-compose.yml -f develop/devbox/local/compose.local.yml up -d`（`develop/devbox/local/compose.local.yml:4-7`；`develop/devbox/local/scripts/start.sh:43-48`）。
- 宿主侧差量：`ports: !override` 强制 `WEB_PORT` 显式指定（`:?` 缺失即报错不静默）、SSH 回环绑定（`compose.local.yml:16-18`）；工作区/浏览目录挂载 `!override`（`WB_WORKSPACE_DIR`/`WB_HOST_BROWSE_DIR` 禁止 `/`，`compose.local.yml:21-24`）。
- 一键入口：`./scripts/start.sh`（DL-003 v1.0）——.env 缺失时由 `detect-env.sh` 渲染（:15）→ 等待 dockerd（:23-27）→ 拉镜像（失败回落本地镜像并记录降级，:32-39）→ compose up（:43-48）→ 完成提示（:51-52）→ **DL-009 P2 异步凭证备份**（sleep 20 后 `backup-credentials.sh --push`，失败不阻断，:54-59）。
- 停止：`./scripts/stop.sh`——默认 `compose down` 保留数据卷；`REMOVE_VOLUMES=1` 时 `down --volumes`（命名卷 tailscale-state 随删，`stop.sh:4-6,18-24`；详见 §9.5）。
- 多机部署编排口径：docs/规范/18 移除 devbox-stack 后该口径空缺（Q4，`docs/规范/18:72,275`），承接口径待需求方确认（GAP-004-04）。

## 9 备份方式（勘查规范节）

> 口径：本方案为两容器应用栈，备份方式按四个域写实——①栈数据与卷（compose volumes）；②凭证与部署态（develop/devbox/local 备份链）；③插件市场 profile（gist 备份）；④基座 v21 配置备份链（config 备份仓 path `devbox-ssh/config.yaml` 口径）。代码与配置随镜像交付（E4 自包含），镜像 tag 即配置版本基线，故无独立的「配置文件备份」需求；运行期动态产物（.dsh 档案、令牌、部署态）才是备份对象。各域缺口一律登记 GAP 文档（§9.6）。

### 9.1 备份对象盘点（compose volumes 与宿主 bind）

| # | 对象 | 载体 | 持久性 | 现行备份机制 | 证据 |
|---|---|---|---|---|---|
| 1 | Tailscale 身份（节点密钥） | 命名卷 `tailscale-state` → `/var/lib/tailscale` | 命名卷：`down` 保留、`down -v/--volumes` **销毁**（销毁后节点重注册、100.x 地址变更） | **无备份** | `docker-compose.yml:37,148-149`；`stop.sh:6,18-24`（GAP-004-16） |
| 2 | DSH 运行档案（`.dsh` 全树） | 宿主 bind `./data/.dsh`（v17 P0 home 共享） | bind：随宿主目录存续，`down -v` 不影响 | 宿主文件系统自管；未纳入自动备份链 | `60-dsh.sh:63-78`；`docker-compose.yml:112` |
| 3 | 运行数据与媒体 | 宿主 bind `./data:/home/dev/data`、`${MEDIA_DIR:-./data/media}` | bind | 同上（数据域是否需要备份归需求方口径，**待确认**） | `docker-compose.yml:112-113` |
| 4 | MCP stdio 持久安装目录 | 宿主 bind `./mcp-servers:/opt/mcp-servers` | bind | 同上 | `docker-compose.yml:119` |
| 5 | 配置渲染源 | 宿主 `${DEVBOX_CONFIG_DIR:-./config}:/run/wb-config:ro` | bind（叠加层强制 ro） | 仓库种子随镜像（E4）；宿主目录为渲染源，非备份对象 | `docker-compose.yml:114`；`compose.local.yml:24` |
| 6 | 凭证/令牌/部署态 | 容器 env、`/run/devbox/*`、deploy state 文件 | 容器生命周期 | **backup-credentials.sh / backup-deploy-values.sh**（§9.2） | `start.sh:54-59` |
| 7 | dsh-market profile | 容器 `/home/dev/.dsh/profiles/*`（随 data bind） | bind | **gist JSON 备份 + dshmarket-restore.sh 还原**（§9.3） | `dshmarket-restore.sh:2-6` |

### 9.2 凭证与部署态备份链（develop/devbox/local 三件套，现行机制）

#### 9.2.1 backup-credentials.sh（单文件全量备份，v6.4/v6.5）

- **触发**：`start.sh` DL-009 P2 部署成功后异步执行 `--push`（sleep 20 等健康检查/凭证生成，失败不阻断部署）；亦可手动重跑（`start.sh:54-59`；脚本头 `backup-credentials.sh:2-3`）。**无周期性自动备份**（GAP-004-15）。
- **收集**：`docker exec` 运行中 devbox 容器，自 PID1 environ 与 `/run/devbox/*` 以 base64 传输，收集门户口令与 session cookie、dev/root 口令、系统视图口令、magpie web/gateway key、GH token、Tailscale api/auth key、TS 主机名与 IP、DSH 免登链接、SERVICES.md 服务清单（:29-53）。
- **产物**：`develop/devbox/local/backup/<host>.yaml`（600，umask 077；host 取 deploy state `meta.host` 回落宿主短名，:23-27,63,120），六节结构：`meta`（host/generated/container/profile）/ `services`（services_md）/ `credentials`（portal/devbox/views/magpie/git）/ `tokens`（gh_token/tailscale）/ `runtime_links`（ts_domain/ts_ipv4/dsh_login_url）/ `sites`（tsipv/tsipv4/upstreams，解析 `solutions/devbox-ssh/config/vpn/Caddyfile` 全部路由，:64-114,77-119）。
- **deploy_state 内嵌**：`solutions/devbox-ssh` 侧 deploy state 清单全文并入第六节（:115-118）。
- **推送**：`--push` 时经 `backup-lib.backup_push_file` 写入 backup 私有仓 `devbox-local/<host>.yaml` 并提交推送；同时清理仓内旧双文件制产物（values.local.yaml / deploy state 散件，:123-131）。备份私仓定位与 token 链登记见 `docs/规范/19:170,173-177`，值零出现。
- **还原口径**：部署新环境时把该文件 `credentials/tokens/deploy_state` 段回填本地凭证库与 `config/values.yaml`；链接/DSH token 为动态项由启动时自动生成（脚本头注释 :10-11）。

#### 9.2.2 backup-deploy-values.sh（部署值异地副本与栈字段索引）

- values.yaml 推送至 backup 私有仓 `<env>/<sharecode>.yaml`（env 默认 `devbox-workbuddy`，兼容旧单实例另写 `values.yaml`）并 push main（:5-6,56-58,97）。
- 维护 `index.yaml` 索引，逐机 upsert **栈字段**：`sharecode / host / deployed_at / image_digest / profile / ts_hostname`（:73-86）——即「哪台机器、何时、以哪个镜像 digest、什么 profile、什么 TS 主机名部署了哪个 sharecode」的检索清单。
- sharecode 解析链：env > values `gateway.sharecode` > `/var/lib/devbox/sharecode`（:26-40）；token 链：GH_TOKEN env > 门户凭证库 devbox.tokens（:44-52），值零出现。
- 命名口径注记：env 默认 `devbox-workbuddy` 沿用 devbox 系旧名，未按 devbox-dsh 栈单独命名（GAP-004-18，待确认）。

#### 9.2.3 backup-lib.sh（本地 git 链路函数库）

- 提供 `backup_indent4 / backup_collect_routes / backup_git_push / backup_push_file`（v6.5），以本地 git 命令链（blob→commit→push）写备份仓。
- 与共享引擎 `common/backup-lib.sh` 的 `bk_*` REST 链路（docs/规范/13.1 §6.1）**平行并存**：本方案部署壳走本地 git 实现，未走统一收编函数族——收编缺口登记 GAP-004-14。

### 9.3 插件市场 profile 备份与还原（gist 链）

- 备份对象：dsh-market profile JSON（files[].path 相对 profile 根、lines[] 即内容、profile 字段定根目录，`dshmarket-restore.sh:7`）。
- 还原：`tools/runtime/dshmarket-restore.sh [--gist USER/GIST_ID] [--no-restart]`，gist 标识默认内嵌于脚本（`DSH_MARKET_GIST` 可经 .env 覆盖，:4-5）；路径越权（`..`）拒绝（:40）。默认 gist 标识硬编码未走 config 单一来源（GAP-004-09，待评估）。
- 备份侧开关：`ENABLE_MARKET_BACKUP` / `MARKET_BACKUP_INTERVAL` env（附录 C；备份执行体在容器内，脚本级证据待勘查——与还原链配套登记 GAP-004-09 展开项）。

### 9.4 基座 v21 配置备份链（config 备份仓 path devbox-ssh/config.yaml 口径）

- **备份链**：v21 `init --backup-repo --backup-branch --backup-path` 拉取 / 本地生成后 `config-push`（推送 + sha256 回读比对，不一致 exit 4）保证本地 ≡ 远端；`config-fetch` 按退出码 0/1/2/3 拉取并 yq 轻校验（`docs/规范/13.1` §6.2-6.3；`docs/规范/15:274-275`）。
- **备份仓定位栈字段**：`CONFIG_REPO=<owner>/devbox-backup`、`CONFIG_PATH=devbox-ssh/config.yaml`（登记于 `docs/规范/19:176`）——即「config 备份仓 path `devbox-ssh/config.yaml`」口径；配置唯一源 `/etc/devbox/config.yaml`（`docs/规范/15:274`）。
- **配置内容五节**：identity / network / auth / services / backup（`backup` 节即备份仓 repo/branch/path 栈字段，契约归 REQ-003 §4.4，本文不重复）。
- **游离文件警示**：仓库根 `devbox-ssh-v21/config.yaml`（861B，v21 init 生成的历史配置源）含真实凭证；删除前置 = 确认 config-push 备份链已覆盖，随后 git rm 并清理空目录（`docs/规范/14:86,102,112-114`）——**待执行**（GAP 文档登记，本文档仅指涉，不复制其内容）。

### 9.5 还原与 reset 口径

| 动作 | 命令/入口 | 卷语义 | 适用场景 | 证据 |
|---|---|---|---|---|
| 停止（保留态） | `./scripts/stop.sh` | 保留命名卷与 bind | 日常停机 | `stop.sh:18-24` |
| 停止并清卷 | `REMOVE_VOLUMES=1 ./scripts/stop.sh` | **命名卷销毁**（tailscale-state 丢，节点重注册）；bind 不受影响 | 谨慎操作（脚本头自警） | `stop.sh:4-6,18-24` |
| reset 全删重建 | `docker compose -p devbox --env-file .env down -v --remove-orphans`（`solutions/devbox-ssh/tools/runtime/redeploy-clean.sh:15`） | 同上（L3 语义） | 环境重置；流程=down -v→镜像清理→缓存重置（凭证保留，REQ-003 口径） | `redeploy-clean.sh:15` |
| 重建拉起 | 重跑 `./scripts/start.sh` 或基座 `deploy-up.sh` | 沿用现有卷/bind | 升级镜像后重建 | `start.sh:43-48`；`docs/规范/15:277` |
| 还原分级 | docs/规范/15 §4 契约：L1 restart / L2 up --force-recreate / L3 down -v+配置重拉（破坏性需确认） | 逐级加重 | **devbox-dsh 无统一 restore.sh，适配矩阵无本方案行** | `docs/规范/15:97,22,241-246`（GAP-004-13） |
| 插件市场还原 | `dshmarket-restore.sh`（§9.3） | 仅 profile 文件 | 插件市场丢失/换机 | `dshmarket-restore.sh:3-5` |

- **down -v 语义口径（规范）**：`-v` 只删命名卷（本栈仅 `tailscale-state` 一个），宿主 bind（./data、./config、./mcp-servers）不受影响；故「reset 后数据仍在、TS 身份丢失」是现行语义——TS 身份重注册成本与规避（如卷快照）登记 GAP-004-16。
- **还原通道缺口**：本方案两容器栈未提供 docs/规范/15 §4 契约的 `restore.sh`（L1/L2/L3、--dry-run/--json、verify 门槛），docs/规范/15 §4.9 适配矩阵亦无本方案行——待补齐（GAP-004-13；先例与模板见 devbox-ssh `tools/v21/restore.sh` 规划，`docs/规范/15:244`）。

### 9.6 备份域缺口汇总（→GAP 文档）

| 缺口 | 编号 | 状态 |
|---|---|---|
| 无统一 restore.sh，docs/规范/15 §4.9 无本方案行 | GAP-004-13 | 待执行 |
| 备份三件套未入 docs/规范/13.1 收编清单（平行 git 链路） | GAP-004-14 | 待执行 |
| 备份为部署时一次性 + 手动，无周期任务 | GAP-004-15 | 待确认 |
| tailscale-state 命名卷在 down -v 语义下销毁、无备份 | GAP-004-16 | 待评估 |
| start/stop.sh 旧路径与旧端口口径残留（旧仓名兜底镜像、8080 自检提示、BASE_DIR 指向已退役 solutions/devbox） | GAP-004-17 | 待执行 |
| backup-deploy-values env 默认名 devbox-workbuddy 未按本栈命名 | GAP-004-18 | 待确认 |

## 10 规范符合性

本章依据 `docs/规范/20-解决方案统一设计规范.md` v1.0 §5「符合性检查单」（六域 37 项）对本方案逐项判定，判定日期 2026-12-14。判定口径：**符合**＝查得实现证据（`file:line`）；**差距**＝现状与条款冲突（引 `docs/GAP-REQ-004-devbox-dsh-差距与待办.md` 编号）；**待整改**＝无法判定或依赖未拍板事项（挂最近任务号或标注待评估）。真实密钥零出现，凭证仅以 docs/规范/19 登记名或环境变量名指代。

### 10.1 镜像命名与 tag 通道

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 镜像名＝方案 ID（devbox-dsh） | 符合 | layers image devbox-dsh（`layered/config/layers.yaml`）＋registry 登记（`config/images-registry.yaml:258-260`） |
| kit 镜像＝<方案名>-kit | 符合 | 本方案无 kit 形态，不涉及 |
| 业务 tag 走 stable / stable-<yyyymmdd> 通道，禁 latest/时间戳/分支名 tag | 差距 | compose 默认 :latest 悬空＋:dsh/:tools 层别名混装＋无 stable（`registry:260-267`）→ GAP-004-19（本版新增） |
| PR 构建不推正式 tag | 符合 | PR 仅推内容 tag dsh-<hash12>（非正式 tag；零 registry 写违例并入 GAP-004-20 判定） |
| 推送在测试之后（先测后推） | 差距 | 谱系校验 verify.sh 于 push 后执行（`devbox-dsh-build.yml:71-76`）→ GAP-004-20（本版新增） |
| GC 已挂接且参数与 registry 登记一致 | 差距 | tag-retention KEEP=3 硬编码未与 registry 参数化口径对齐（`:77-81`）→ GAP-004-05 |

### 10.2 一键部署与还原

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 部署面单入口 deploy-up.sh（init→up→verify→backup 四阶段） | 差距 | 本方案无独立部署单入口；生产编排归基座 deploy-up.sh/develop/devbox/local（本文 §8.2-8.3，本方案仅消费）→ GAP-004-13 |
| init 双模式（--backup-repo / --local） | 待整改 | init 渲染归基座 v21 init（REQ-003 §8.1），方案级 init 适用性待 T-16 验收域核定 |
| restore.sh L1~L4 契约（--dry-run/--json/退出码/锁/回滚） | 差距 | 无方案级 restore.sh；docs/规范/15 §4.9 矩阵无 devbox-dsh 行 → GAP-004-13 |
| 配置来源链三层（显式 > 现配置 → 备份仓 → fresh） | 待整改 | 无来源链实现，随 T-16 验收域核定 |
| 备份 path 固定契约（<方案>/config.yaml） | 待整改 | 无固定 path 契约实现，随 T-16 验收域核定 |
| 方案文档族最小集＋验收闭环 | 差距 | docs/ 最小集（01/03/04）缺失 → GAP-004-01（T-18）＋T-16 |

### 10.3 流水线

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 一目录一工作流，文件名 <方案ID>-build.yml | 符合 | `.github/workflows/devbox-dsh-build.yml` |
| 触发白名单（branches 白名单＋paths 过滤） | 符合 | branches 白名单＋paths 过滤（`:8-21`） |
| 红不入库（测试先于 push，PR 构建零 registry 写） | 差距 | PR 构建推内容 tag＋主链 verify 于 push 后（ALIAS_PUSH 仅门别名 `:71-74`）→ GAP-004-20 |
| 正式通道仅 stable（registry ci_read 三读取点） | 差距 | 无 stable 通道 → GAP-004-19 |
| buildx registry cache（layer-<层名>-<hash12>） | 差距 | 无 buildx registry cache＋无 artifact 产物出口 → GAP-004-21（本版新增） |
| bats 统一入口 tests/run-tests.sh | 待整改 | 方案 11 个 bats 文件未纳入 CI 门禁 → T-16 |
| 构建统一走分层引擎 common/layered-image-build（不复制引擎） | 符合 | `scripts/build.sh:19-24` 薄壳委托引擎＋engine.bats 门禁（`:47`） |

### 10.4 基础库

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| tools 三分区 build/ops/runtime | 符合 | `tools/{build,ops,runtime}` 三分区实存（gen-dsh-plugin-list.sh/upgrade.sh/dsh-plugin-doctor.sh） |
| 渲染/校验库唯一来源 common/config-lib.sh＋render-config.py | 符合 | 渲染归基座 REQ-003，本方案无自有第二实现 |
| TS 宿主提取唯一 common/ts/extract-hosts.sh | 符合 | 不涉及自有实现（消费 ts-hosts 产物） |
| 公共库引用候选链＋缺库 FATAL | 符合 | 本方案无自有公共库引用，不涉及 |
| 公共库唯一实现（方案内无副本） | 符合 | 方案内无公共库副本 |
| 公共库版本化（版本号＋变更记录） | 差距 | 无方案 docs 族记录公共库消费版本与教训 → GAP-004-01＋GAP-004-12 |

### 10.5 共享备份

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 统一备份仓 <owner>/backup 单仓分支分目录 | 差距 | env 默认名 devbox-workbuddy 违分目录命名（`backup-deploy-values.sh:56`）→ GAP-004-18 |
| 备份操作统一 bk_* 函数族 | 差距 | `backup-lib.sh:26-36` 本地 git 直推，未收编 bk_* → GAP-004-14 |
| 备份内容校验（哈希/syntax） | 差距 | 推送无内容校验门（无 sha/syntax）→ GAP-004-14 |
| 恢复定位 bk_pick_latest 单一 | 待整改 | 恢复定位散点（gist 默认内嵌 GAP-004-09＋deploy-values index）→ T-16 |
| 双库＝common/＋方案 lib/ 同源同目录 | 差距 | 备份三件套独立实现，非 common 同源 → GAP-004-14 |
| 备份链文档化并纳入收敛清单 | 差距 | 无周期备份＋tailscale-state 卷无备份（`docker-compose.yml:37`）→ GAP-004-15＋GAP-004-16 |

### 10.6 Key 管理

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 密钥登记 docs/规范/19 §5（先登记后部署） | 符合 | `docs/规范/19:115-131` 行 10/11/12；`docs/规范/19:149-150` |
| 密钥注入统一 manifest 渲染器＋credentials-lib/credentials.sh | 符合 | kit values magpie_gw.* 渲染（README:15-16）＋基座 credentials-lib 通道 |
| 仓库零真实密钥（.gitignore 拦截＋占位样例） | 符合 | `settings.yaml:7-9` {{MAGPIE_GW_URL}} 占位入库＋compose 值零出现（`:97-98`） |
| 渲染产物 0600＋密钥零日志纪律 | 符合 | 600/664 权限矩阵守卫（`60-dsh.sh:341-373`） |
| 运行时注入走 docs/规范/19 §7 通道 | 符合 | docs/规范/19 §7 通道 |
| 轮换流程 docs/规范/19 §8（周期待批示） | 待整改 | key 治理周期待确认 → GAP-004-03＋docs/规范/19:247 |

### 10.7 小结

37 项判定：**符合 16 ／ 差距 15 ／ 待整改 6**（4.1：3/3/0；4.2：0/3/3；4.3：3/3/1；4.4：5/1/0；4.5：0/5/1；4.6：5/0/1）。本轮新增差距登记 GAP-004-19~GAP-004-21（见 `docs/GAP-REQ-004-devbox-dsh-差距与待办.md` §2）。

## 11 工程遗留问题

本章内容已于 v1.1 整体迁出至 `docs/GAP-REQ-004-devbox-dsh-差距与待办.md`（其 §2 差距总表 + §3 迁入遗留问题展开 + §4 弥补路线），本文档不再保留遗留问题正文；此后新增勘查发现直接登记 GAP 文档并在其修订历史追加行。

## 附录 A 勘查取证清单（file:line 索引）

| 主题 | 证据点 |
|---|---|
| 镜像依赖链 | `solutions/devbox-dsh/README.md:5-11`；`layered/config/layers.yaml:3-9,19-22`；`dockerfiles/Dockerfile.dsh:9-14,67-68`；`dockerfiles/Dockerfile.tools:4,8-10` |
| DSH 版本解析 | `dockerfiles/Dockerfile.dsh:29-39,94-99`；`layers.yaml:23-25` |
| 插件链 | `tools/build/gen-dsh-plugin-list.sh:3-23,50-59,95-123,126-130,139-158`；`tools/build/plugin-version-match.sh:15-21,70-103`；`config/dsh/plugin-sources.yaml:17-45`；`Dockerfile.dsh:41-59` |
| 启动链 | `entrypoint.d/60-dsh.sh:12-54,61-123,125-133,136-201,202-223,224-297,298-337,341-387` |
| 网关接入 | `entrypoint.d/45-gw.sh:17-48,50-90`；`docker-compose.yml:94-100` |
| compose 栈 | `docker-compose.yml:17,21-51,53-54,57-119,123-142,144-149` |
| smoke/TS | `entrypoint.d/90-smoke.sh:11-51`；`entrypoint.d/70-tailscale.sh:1-12` |
| 配置契约 | `config/dsh/settings.yaml:1-9,42-46`；`config/dsh/cordis.patch.yml:1-13`；`config/dsh/cordis.yml:1-4`；`config/vpn/Caddyfile`（随层 COPY，`Dockerfile.dsh:104-106`） |
| 构建/校验 | `scripts/build.sh:12-24`；`layered/verify.sh:14-36` |
| CI | `.github/workflows/devbox-dsh-build.yml:7-21,41-53,55-81`；`docs/规范/10.4:85-96`（W3 C-301~C-304） |
| 部署壳 | `develop/devbox/local/compose.local.yml:4-7,16-18,21-24`；`develop/devbox/local/scripts/start.sh:5-8,15,29,32-39,43-48,51-59`；`develop/devbox/local/scripts/stop.sh:4-6,18-24` |
| 备份链 | `develop/devbox/local/scripts/backup-credentials.sh:2-11,23-27,29-53,64-119,123-131`；`develop/devbox/local/scripts/backup-deploy-values.sh:5-6,26-40,44-52,56-58,73-86,97`；`develop/devbox/local/scripts/backup-lib.sh`（v6.5 四函数）；`docs/规范/13.1` §6.1-6.3、§8；`docs/规范/15:22,97,241-246,274-277`；`docs/规范/19:160,170,173-177`；`docs/规范/14:86,102,112-114`；`solutions/devbox-ssh/tools/runtime/redeploy-clean.sh:15` |
| key 链 | `docs/规范/19:115-131,149-150,252,318-323,366` |
| 遗留项（迁出） | `docs/GAP-REQ-004-devbox-dsh-差距与待办.md`（原 §11 全部证据点随之迁移） |

## 附录 B 插件清单源现状（config/dsh/plugin-sources.yaml，2026-12-14 勘查）

- npm 名单（20）：`@deepseek-ai/dsh-experimental-voice-input-bundle`、`@deepseek-harness-tui/dsh-tui`、`@liustack/modlens`、`@liustack/modsearch`、`@michengai/dsh-automation`、`@michengai/dsh-skills-manager`、`@y1x1n/dsh-prompt-optimizer`、`@zilliz/memsearch-dsh`、`billion-context`、`ds-bot`、`ds-harness-remote`、`dsh-context`、`dsh-genui`、`dsh-image-gen`、`dsh-remote`、`dsh-rtk-workbench`、`dsh-session-manager`、`dsh-voice-mode`、`dsh-wsl-suite`、`dshmarket`。
- URL 型（2）：`dsh-bot-toggle`（GitHub release tgz，:33-34）、`dsh-web-notification`（`github:2h0n/dsh-web-notification`，:44-45）。
- 注释停用（1）：`dsh-at-file`（私有 rc peer 无法安装，:30-32）。
- 内置核心 bundle（7，生成时固定前置于 bundles，`gen-dsh-plugin-list.sh:126-130`）：`dsh-base / dsh-web-app / dsh-experimental-plugin-market-bundle / dsh-experimental-auto-review / dsh-personalized-recommendations / dsh-experimental-terminal-bundle / dsh-experimental-forge-bundle`。

## 附录 C env 契约全集（docker-compose.yml devbox 服务 environment 段，:77-110）

`HOST_UID/HOST_GID/DEV_USER`（属主基准）· dev/root 密码变量（值零出现，登记见 docs/规范/19 表行 11/12）· `PUBLIC_URL/DSH_PUBLIC_URL`（对外地址）· `WEB_PORT/SSH_PORT/TZ` · `ENABLE_TLS/ENABLE_TAILSCALE/ENABLE_DSH/ENABLE_MAGPIE`（功能开关）· `LAN_IP/TS_HOSTNAME/MAGICDNS_SUFFIX`（渲染与信任来源）· `WB_CONFIG_DIR`（渲染根，默认 `/run/wb-config`）· `MAGPIE_GW_URL/MAGPIE_API_BASE/MAGPIE_PANEL_BASE`（网关三地址）· `MAGPIE_GW_USAGE_KEY/MAGPIE_WEB_KEY`（key，值零出现）· `ENABLE_MARKET_BACKUP/MARKET_BACKUP_INTERVAL`（市场备份开关）· `NPM_REGISTRY/SOURCE_POLICY/GH_PROXY_PREFIX/GH_PROXY/HTTP_PROXY/HTTPS_PROXY/NO_PROXY`（源策略与代理）。

---

## 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：REQ-004 devbox-dsh 方案独立设计文档；定位/边界/架构/关系/部署/接口/测试/序号映射/工程遗留问题全章按仓库 2026-12-14 实况勘查撰写（附录 A 取证清单）；T-19/T-18 整改归属口径差异、多机部署口径（docs/规范/18 Q4）等标注待确认 |
| v1.1 | 2026-12-14 | zeek.zhao | 文档拆分重构：按拍板六要素重排为原始需求（§4）/实现方式（§5）/架构设计（§6）/测试方法（§7）/部署方式（§8，补 deploy-up 栈编排与 depends_on 链）/备份方式（§9 新增规范节：备份对象盘点、凭证与部署态备份链、gist 插件市场链、v21 配置备份链 devbox-ssh/config.yaml 口径、还原与 reset 口径）；原 §11 工程遗留问题整体迁出至新建 docs/GAP-REQ-004-devbox-dsh-差距与待办.md（§10 改一行引用），新增备份域勘查发现 GAP-004-13~18 一并登记；行号按 2026-12-14 复核校正（start.sh/compose.local.yml/dshmarket-restore.sh 等） |
| v1.2 | 2026-12-14 | zeek.zhao | 新增「10 规范符合性」章：依据 docs/规范/20-解决方案统一设计规范.md v1.0 §5 检查单（六域 37 项）逐项取证判定（符合 16/差距 15/待整改 6），新增差距 GAP-004-19~GAP-004-21 登记于 GAP 文档；原「工程遗留问题」章顺延为第 11 章；头部版本与 §1.2/规范性引用表章节引用同步更新 |
