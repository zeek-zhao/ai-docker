# 18-devbox-stack 移除方案

> v23 整理注记（2026-12-15）：本件自顶层 docs/ 迁入 docs/规范/（原名与编号保留，git mv 保历史）。

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

| 条目 | 内容 |
|---|---|
| 文档编号 | 18 |
| 版本 | v1.0 |
| 日期 | 2026-12-14 |
| 作者 | zeek.zhao |
| 状态 | **设计方案（未执行）**——本文全部移除动作均为「待执行」，须经需求方批准后按 §8 步骤实施 |
| 结论先行 | `solutions/devbox-stack/`（8 文件）与 `.github/workflows/devbox-stack-ci.yml` 为冗余编排层，建议整目录移除；部署职责按「各解决方案部署各自对应内容」原则由各方案自带部署壳承接 |

## 1 范围

1.1 本文档规定 `solutions/devbox-stack/`（一栈式部署套件，v0.4 · IMG-LAYER-002 · E2-A3）及其 CI 工作流 `.github/workflows/devbox-stack-ci.yml` 的**移除设计方案**，包括：背景与移除理由（§4）、职责重划（§5）、移除范围清单（§6）、需同步修正的文档清单（§7）、执行步骤与验收标准（§8）、风险与回滚（§9）。

1.2 本文档**只产出设计，不执行移除**：不删除任何目录/文件、不修改任何 workflow、不做 git 提交；§6 全部条目标注「待执行」。

1.3 适用对象：本仓库全部 AI/人类协作者；执行本方案前须先由需求方对 §4.4 所列决策项（含 docs/规范/16 §10.1 K-1 的拍板）给出批示。

1.4 勘查口径：本文全部证据取得于 2026-12-14（rw_read_file 逐文件 + rw_search 全仓检索 `devbox-stack`），引用一律标注 `文件:行号`；引用点全清单见附录 A。

## 2 规范性引用文件

- 仓库根 `AGENTS.md`（§2 仓库地图、§3 硬性约束、§4 文档规范、§6 变更管理）
- `docs/规范/00-文档管理规范.md`（§5 ISO 格式、§9 文档归档：归档 `git mv` + 登记 + 「设计正文 + 末章《工程遗留问题》」分离式）
- `docs/规范/01-镜像管理规范.md`（§6.2 通道、§9 镜像引用自检、§10 CI 通道表）
- `docs/规范/02-网络方案.md`（§7 各方案网络细则、§8 决策记录）
- `docs/规范/10-CI流水线设计.md`（§4.1 工作流清单、§6.3 命名映射 C-403、§8.4 W4 改造详案、§12 AN-09/AN-11）
- `docs/规范/12-分支与合入流程.md`（分支与合入）
- `docs/规范/13-基础库共享.md`（§9.2 部署入口候选链红线、遗留项 #10）
- `docs/规范/14-重复代码清理方案.md`（§4.3 部署壳四份盘点、§8 deploy-up.sh 模板化）
- `docs/规范/16-代码解决方案设计规范.md`（§3 部署外壳/deploy-kit 术语、§4.2.5 部署入口位置、§5.5 单一渲染器、§10.1 K-1 待确认项）
- 根 `README.md`（§0 归档 tag 先例 `archive/repo-mirror-sync-20261206`）

## 3 术语和定义

| 术语 | 定义 |
|---|---|
| 编排层 / kit | `solutions/devbox-stack` 产出的 `devbox-stack:kit` 镜像及其 manifest + 两阶段 installer（config → deploy）+ Stack 页形态（`solutions/devbox-stack/README.md:3-4`） |
| 部署外壳（deploy 壳） | 方案自带的一键部署入口，覆盖配置→安装→启动→验证（`docs/规范/16:53`）；标准位置为方案根或方案 deploy/ 内 `deploy-up.sh`（`docs/规范/16:78`、`docs/规范/16:108`） |
| deploy-kit | 方案级一键部署套件镜像（如 `magpie-gw-deploy-kit`、`devbox-ssh:kit`，`docs/规范/16:57`） |
| 部署配套目录 | `develop/<方案ID>/<子域>/`，与 `solutions/<方案ID>/` 一一对应（`AGENTS.md:31`） |
| values 契约 | stack `manifest.yaml` 声明的必填/可选部署参数集（`solutions/devbox-stack/manifest.yaml:13-25`） |
| 内容锚点 | `GATEWAY_IMAGE_DIGEST` 形式的镜像 digest 固定引用（`solutions/devbox-stack/manifest.yaml:25`；现状为悬空引用，`docs/规范/01:234`） |
| Stack 页 | kit deploy 后起于 :8090 的静态展示容器 `devbox-stack-page`（`solutions/devbox-stack/installer/deploy.sh:113-119`） |
| archive tag | 移除前在删除点打 `archive/<主题>-<日期>` git tag 保留整树快照的回滚手段（先例 `README.md:9-10`） |
| 历史留痕 | 按 `docs/规范/00 §9` 不回改的记录类文本：`docs/archive/**`、`issues/**`、`*/docs/过程记录.md`、各文档修订历史行与勘查记录章节 |

## 4 背景与移除理由

### 4.1 devbox-stack 现状

1. 目录 `solutions/devbox-stack/` 共 8 个文件（全部最后修改 2026-12-13 02:00）：`manifest.yaml`（编排清单 + values 契约 + 健康门禁 + Stack 页 URL 模板）、`Dockerfile`（kit 镜像，FROM docker:27-cli）、`installer/{entry,config,deploy}.sh`（两阶段安装器）、`stack-page/index.html`（展示页）、`tests/config.bats`（S1–S5）、`README.md`（v0.4，`solutions/devbox-stack/README.md:58-62`）。
2. CI 工作流 `.github/workflows/devbox-stack-ci.yml`（6539 B，2026-12-13）：validate（bash -n / manifest 解析 / bats S1，`:29-35`）→ build-kit（`:44-46`）→ e2e-kit（bats S2–S5 + 真实两阶段部署临时栈 + 网关/Stack 页探针，`:74-100`）→ push-kit（main/dispatch 推 `kit-<short7>`/`kit-<时间>`/`kit` 三 tag + GC KEEP=3，`:111-144`）。触发 paths 监听 `solutions/devbox-stack/**` + `solutions/magpie-gw/docker-compose.yml` + `solutions/magpie-gw/caddy/**` + 自身（`:9,:12`）。
3. 编排面实际只收编**一个**服务：`manifest.yaml:27-47` `services` 仅有 `magpie-gw`（`solution: magpie-gw`，引用其 compose/caddy，`:29-32`）；「一栈式」当前实为 magpie-gw 单方案部署。

### 4.2 移除理由（逐条证据）

1. **职责已被各方案部署壳覆盖（功能超集）**：kit deploy 的全部实质能力在 `solutions/magpie-gw/deploy/deploy-up.sh`（v3 · 2026-12-13，428 行，`docs/规范/14:76`）中均有对应或更强实现，且 kit 版多为复制品：
   - Caddyfile 模板渲染：kit 侧自认与 deploy-up.sh「同源 sed」（`solutions/devbox-stack/installer/config.sh:57-60`）；deploy-up.sh 侧渲染段见 `docs/规范/13:156`（`:198-227` `{{LAN_IP}}/{{TS_IPV4}}/{{TS_HOST}}`）。
   - HELP_PW/HELP_HASH 兜底链：kit 侧注释自证「magpie-gw 的 deploy-up.sh 有此链……kit deploy 直跑 compose 需自带兜底」（`solutions/devbox-stack/installer/deploy.sh:22-35`）。
   - TLS 证书兜底、健康门禁、幂等重建：deploy-up.sh 皆备（`solutions/devbox-stack/installer/deploy.sh:37-45` 为 kit 侧对应物的注释自证；`docs/规范/13:199` TS 段能力清单）。
2. **生产部署不经 kit**：213 生产实栈由各方案自有部署链管理——devbox 侧为 `develop/devbox/local`（两容器 ts+devbox，Magpie 由 magpie-gw 栈承担，`AGENTS.md:31`）与 `solutions/devbox-ssh/deploy-up.sh`（STATE → mirrors.lock digest 注入 → compose up，`solutions/devbox-ssh/deploy-up.sh:2-3`）；magpie-gw 侧为 `deploy/deploy-up.sh`（恢复实录：`solutions/devbox-ssh/docs/过程记录.md:141`）。过程记录并实锤 kit 与方案部署壳**共用 compose 项目名与容器名**、曾把生产容器整组停旧建新（`solutions/devbox-ssh/docs/过程记录.md:139`）——同一栈两套管理入口并存本身即事故源。
3. **kit 分发形态已有方案级承接**：`solutions/magpie-gw/deploy-kit/`（installer/install.sh 调用自有 deploy-up.sh，`:123,:487,:532-533,:573`）与 `solutions/devbox-ssh/deploy-kit/`（v21 · 2026-12-13 批示，`deploy-kit/Dockerfile:2`）已将「部署机免编译」形态落在方案目录内（`docs/规范/16:57` deploy-kit 术语）。
4. **违反既定架构原则**：`docs/规范/16:53`/`docs/规范/16:78` 确立部署外壳随方案自带；`AGENTS.md:31` 确立部署配套目录与方案一一对应。全仓唯一编排 kit 是 v20 期历史产物（`docs/archive/v20-自底向上重构验收计划书.md:23,:97-102`），其存续依赖的 docs/规范/16 §10.1 K-1「方案级 deploy-kit 与全仓唯一编排 kit 收敛关系」至今**未拍板**（`docs/规范/16:330`、`docs/规范/13:158`、`docs/规范/13:373`）。
5. **持续产生治理成本**：docs/规范/16 对 devbox-stack 已登记 3 项整改（G-09 无 run-tests.sh 入口、G-10 config.bats 依赖 BATS_TEST_FILENAME、G-11 无 docs/ 文档族，`docs/规范/16:309-311`）；docs/规范/10 登记 AN-09（KEEP=3 硬编码违反 AGENTS §3.3，证据点 `devbox-stack-ci.yml:143`，`docs/规范/10:677`）与 AN-11（AGENTS §2.1 名册缺 W4，`docs/规范/10:679`）；docs/规范/01 登记 §9-17 manifest `GATEWAY_IMAGE=…/magpie-gw:gw` 悬空引用待改（`docs/规范/01:234`）。移除可一次性关闭上述 6 项挂账。

### 4.3 反面考量（保留论的回应）

1. Stack 页（:8090 服务导航）为 kit 独有能力，但属展示性功能、无运行依赖；服务入口 URL 模板能力已由 magpie-gw deploy-up.sh 渲染链与帮助页（gen-help.sh）承接，跨方案导航属使用方编排范畴（§5）。
2. kit e2e 是当前 CI 中唯一「真实起栈 + 探针」用例；移除后 magpie-gw-build 仍保留 bats（compose/render/backup 离线用例，`magpie-gw-build.yml:59-79`）与 dispatch 部署冒烟（`:36-57`），但 CI 内真实起栈 e2e 确有缺口——作为遗留问题 Q1（§11）交需求方决策，不构成否决移除的理由（该缺口可通过 W5 补 job 关闭，与 kit 存废解耦）。
3. devbox-dsh 多机部署设计口径原依托 kit（`docs/规范/02:87`）；该口径本就未落生产（生产 devbox 栈由 develop/devbox/local 承担，`AGENTS.md:31`），移除后作为遗留问题 Q4 重定口径。

### 4.4 决策项（须需求方批示后方可执行 §8）

| 编号 | 决策项 | 关联 |
|---|---|---|
| D-1 | 批准移除 `solutions/devbox-stack/` + `.github/workflows/devbox-stack-ci.yml`（§6 清单） | 本文档 |
| D-2 | 对 docs/规范/16 §10.1 K-1 拍板：确认**放弃**全仓唯一编排 kit，收敛为「方案级 deploy-kit / 方案部署壳」 | `docs/规范/16:330`、`docs/规范/13:373` |
| D-3 | GHCR `devbox-stack` 包处置时点与保留窗口（§9 R4） | `issues/v20/E2-阶段A.md:39` 孤儿版本 |
| D-4 | Q1（CI 真实起栈 e2e 缺口的承接方式）与 Q4（devbox-dsh 多机部署编排口径） | §11 |

## 5 职责重划说明

### 5.1 「各解决方案部署各自对应内容」原则（移除后的部署职责表述）

1. **部署职责随方案封闭**：每个解决方案自带部署壳，覆盖配置→安装→启动→验证全链（`docs/规范/16:53`），仓库不设全仓唯一编排层；部署配套一律落 `solutions/<方案ID>/`（deploy-up.sh / deploy/ / deploy-kit/）或一一对应的 `develop/<方案ID>/<子域>/`（`AGENTS.md:31`）。
2. **三型部署壳现状**（勘查实况）：
   - `devbox-ssh`：compose + deploy-up.sh（STATE/mirrors.lock digest → env 注入 → compose up，`solutions/devbox-ssh/deploy-up.sh:2-3`、`docker-compose.yml`）+ deploy-kit/（v21 套件镜像）。
   - `magpie-gw`：`deploy/` 自包含部署目录（`deploy-up.sh` v3 渲染器+启动器、`config.yaml.example` 唯一源模板，`solutions/magpie-gw/README.md:14`）+ 根 `docker-compose.yml` + `caddy/` + `deploy-kit/`。
   - `mcp-gw`：镜像内置 supervisord 部署链（容器入口 `entrypoint.sh:40` `exec /usr/bin/supervisord -n`，`tools/render-config.py:2` 渲染 supervisor 编排，`README.md:5`「容器启动即按配置全量初始化」）+ 方案根 `deploy-up.sh` 四阶段外壳（`solutions/mcp-gw/deploy-up.sh:3`）。
3. **跨方案组合由使用方编排**：多方案同机组合（如 devbox 栈 + magpie-gw 栈）由使用方按 `docs/规范/16` 方案规范自行编排（分项目名 compose、各自部署壳、端口矩阵按 `docs/规范/02 §6`）；仓库文档只记录端口矩阵与网络细则，不再维护编排器。
4. **部署壳工程约束不变**：候选链落空必须 FATAL（`docs/规范/13:307`）；部署壳模板化继续按 `docs/规范/14 §8` 推进（mcp-gw → devbox-ssh → magpie-gw 薄壳化），本移除不改变该计划。

### 5.2 迁移对照表（原 stack 提供的能力 → 承接方）

| # | 原 devbox-stack 能力 | 移除前实现位置 | 承接方（移除后） | 说明 |
|---|---|---|---|---|
| 1 | magpie-gw 编排部署（compose up -d） | `installer/deploy.sh` + `manifest.yaml:27-47` | `solutions/magpie-gw/deploy/deploy-up.sh` | 功能超集（渲染/证书/健康/幂等/HELP_PW 链） |
| 2 | values → .env 渲染 | `installer/config.sh`（`config.sh:37-60`） | magpie-gw `deploy-up.sh` 渲染段；devbox-ssh `deploy-up.sh` STATE 渲染；mcp-gw `tools/render-config.py` | 各方案自渲染，符合 docs/规范/16 §5.5 单一渲染器 |
| 3 | Caddyfile 模板渲染 | `config.sh:57-60`（自认同源 sed） | `magpie-gw/deploy/deploy-up.sh` 渲染段（`docs/规范/13:156`） | 本就同源，纯去重 |
| 4 | HELP_PW/HELP_HASH 兜底链 | `deploy.sh:22-35` | `magpie-gw/deploy/deploy-up.sh`（原生实现） | kit 版为复制品（`deploy.sh:23` 注释自证） |
| 5 | 健康门禁（retries/interval） | `manifest.yaml:34-37` + `deploy.sh` | 各方案部署壳验证阶段（docs/规范/16:53）+ docs/规范/13 §9.2 红线 | 门禁语义已在部署壳规范内 |
| 6 | Stack 展示页 :8090 + stack-state.json | `stack-page/` + `deploy.sh:103-119` | 无直接承接：入口 URL 模板由 magpie-gw 渲染链/帮助页承接；跨方案导航属使用方 | 展示性能力，无运行依赖（§4.3-1） |
| 7 | kit 镜像分发形态（部署机免编译） | `Dockerfile` + CI push-kit | `magpie-gw/deploy-kit/`、`devbox-ssh/deploy-kit/`（v21） | 方案级 deploy-kit 已成惯例（docs/规范/16:57） |
| 8 | values URL 模板（LAN/TS 三入口） | `manifest.yaml:38-46` | `magpie-gw/deploy-up.sh` 渲染段（`{{LAN_IP}}/{{TS_IPV4}}/{{TS_HOST}}`，`docs/规范/13:156`） | 同名占位符渲染已在方案侧 |
| 9 | CI 跨方案真实起栈 e2e | `devbox-stack-ci.yml:86-100` | **缺口**：见遗留问题 Q1（W5 补 job 或维持部署面抽查，待 D-4） | 唯一非即时可承接项 |
| 10 | `GATEWAY_IMAGE_DIGEST` 内容锚点 | `manifest.yaml:25` | 随移除关闭（该引用为悬空待整改项，`docs/规范/01:234` §9-17） | 悬空引用本无生效方 |

## 6 移除范围清单（全部「待执行」，未执行任何删除）

| # | 路径 | 大小 | 最后修改 | 用途 | 状态 |
|---|---|---|---|---|---|
| R-1 | `solutions/devbox-stack/`（整目录，R-1.1～R-1.8） | — | 2026-12-13 02:00 | 一栈式部署套件 | **待执行**（git rm -r） |
| R-1.1 | `solutions/devbox-stack/README.md` | 2805 B | 同上 | kit 用法说明 v0.4 | 待执行 |
| R-1.2 | `solutions/devbox-stack/manifest.yaml` | 2492 B | 同上 | 编排清单/values 契约/健康门禁 | 待执行 |
| R-1.3 | `solutions/devbox-stack/Dockerfile` | 1157 B | 同上 | kit 镜像定义（COPY magpie-gw 材料，`:11-13`） | 待执行 |
| R-1.4 | `solutions/devbox-stack/installer/entry.sh` | 832 B | 同上 | config/deploy 分发入口 | 待执行 |
| R-1.5 | `solutions/devbox-stack/installer/config.sh` | 6243 B | 同上 | 阶段①配置渲染 | 待执行 |
| R-1.6 | `solutions/devbox-stack/installer/deploy.sh` | 9053 B | 同上 | 阶段②部署 + Stack 页 | 待执行 |
| R-1.7 | `solutions/devbox-stack/stack-page/index.html` | 2500 B | 同上 | Stack 展示页 | 待执行 |
| R-1.8 | `solutions/devbox-stack/tests/config.bats` | 3020 B | 同上 | S1–S5 测试 | 待执行 |
| R-2 | `.github/workflows/devbox-stack-ci.yml` | 6539 B | 2026-12-13 02:00 | W4 工作流（validate→build-kit→e2e-kit→push-kit） | **待执行**（git rm） |
| R-3 | GHCR 包 `ghcr.io/<owner>/devbox-stack`（`kit`/`kit-<short7>`/`kit-<时间>` tag；含 1 个无 tag 孤儿版本 `issues/v20/E2-阶段A.md:39`） | — | — | 镜像制品 | **待执行（需求方批示 D-3）**，回滚窗口内保留样本（§9 R4） |

1. 移除合计 **9 个仓库文件**（R-1.1～R-1.8 + R-2）。
2. 被删文件的唯一仓库内消费方是 `devbox-stack-ci.yml` 自身（Dockerfile COPY 的 `solutions/magpie-gw/` 材料为构建期只读副本，删除不影响 magpie-gw 本体）。
3. `solutions/devbox-stack/**` 的 paths 监听方仅 `devbox-stack-ci.yml:9,:12` 一处；移除后无任何工作流 paths 悬挂（grep 实证，附录 A）。

## 7 需同步修正的文档清单（全部「待执行」）

7.1 命中口径：全仓 `grep -rn devbox-stack` 命中 **153 处 / 21 个文件**（附录 A）；下表按「活跃文档须改 / 零命中注记 / 历史留痕不改」三分。

### 7.2 活跃文档（5 份，必修）

| # | 文档 | 命中行 | 修正要点 | 状态 |
|---|---|---|---|---|
| D-01 | `docs/规范/01-镜像管理规范.md` | `:25,:26,:88,:134,:194,:218,:234,:257,:284,:310,:331,:378`（12 行） | §3 工作流清单去 `devbox-stack-ci.yml`（9→8）；§3 部署引用面去 `solutions/devbox-stack/manifest.yaml`；:88 magpie 行用途列「devbox-stack manifest」改 deploy/ 唯一源；§6.2 kit 条款（:134）与通道表 devbox-stack 行（:194）删除；§8 自检 #6（:218）删除；§9-17（:234）标「随 devbox-stack 移除关闭」；§10 CI 通道表行（:257）删除；:284 GC 现状去 stack；:331 L3 风险更新；修订历史行（:310,:378）保留原文并追加新行 | 待执行 |
| D-02 | `docs/规范/02-网络方案.md` | `:56,:87,:97,:99`（4 行） | :56 架构图注去「devbox-stack-kit 两阶段一键部署」；§7.2（:87）部署口径改「devbox-dsh 部署壳/使用方按 docs/规范/16 编排」；§7.3（:97）去「devbox-stack-kit 按需编排」；§7.4（:99-101）整节删除；§8 决策表视需补记移除决策 | 待执行 |
| D-03 | `docs/规范/10-CI流水线设计.md` | `:97,:111,:123,:126,:238,:312,:349,:407,:411,:417,:418,:479,:509,:522,:536,:578,:609,:677,:679,:690,:714,:715`（22 行） | §4.1 W4 行（:97）删除（9→8 工作流）；§4.2 W4 行（:111）删除；§6.3 命名映射 W4 行（:312，C-403 改名 `devbox-stack-ci.yml→devbox-stack-build.yml` 计划）**回改关闭**；§7 表 W4 行（:349）删除；§8.4「W4 devbox-stack-ci.yml → devbox-stack-build.yml」整节（:407-418）删除并注记随移除关闭；§9/§10/§11 散点（:479,:509,:522,:536,:578,:609,:123,:126,:690）随删或改写；:238 dispatch 语义「W1/W4」改「W1」；AN-09（:677）证据点更新；AN-11（:679）W4 诉求消解（W7 仍缺）；§13 勘查记录（:714-715）保留原文并补三轮勘查注记；修订历史追加 | 待执行 |
| D-04 | `docs/规范/13-基础库共享.md` | `:18,:158,:221,:373`（4 行） | §1.2 适用方案列表去 devbox-stack（:18）；编排 kit 决策行（:158）按 D-2 拍板结论更新；artifact「3 对」改「2 对」（:221）；遗留 #10 K-1 行（:373）关闭 | 待执行 |
| D-05 | `docs/规范/16-代码解决方案设计规范.md` | `:22,:57,:130,:140,:176,:223,:232,:248,:258,:289,:309,:310,:311,:330,:341`（15 行） | §2 方案类型表 devbox-stack 行（:22）标注退役或删除；deploy-kit 术语（:57）去「与全仓唯一编排 kit 关系见 K-1」；§4.2 编排套件行（:130）、§4.3 盘点行（:140）、§5.5 表行（:176）、§7.4 违规清单 `config.bats:5`（:223）与表行（:232）、§8.3 样板句（:248）、§8 表行（:258）、§9.1 表行（:289）、附录现状表行（:341）删除/改写；G-09/G-10/G-11（:309-311）标「随 devbox-stack 移除关闭」；K-1（:330）按 D-2 关闭；修订历史追加 | 待执行 |

### 7.3 零命中注记（2 份，无需回改；如实记录）

| # | 文档 | grep 结果 | 说明 | 状态 |
|---|---|---|---|---|
| D-06 | `AGENTS.md` | **零字面命中** | §2.1 工作流名册（`AGENTS.md:29`）本就未列 `devbox-stack-ci`（`docs/规范/10:679` AN-11 实锤「名册滞后」），移除后 AN-11 的「W4 补登」诉求自动消解（W7 仍缺）；「v19 devbox 拆分」注记（`AGENTS.md:38-43`）未含 devbox-stack，无需回改。可选动作：§2.1 名册行加「devbox-stack-ci 已移除（见 docs/规范/18）」注记 | 待执行（可选） |
| D-07 | `README.md` | **零字面命中** | 方案索引未含 devbox-stack，无行可改；README 索引自身滞后（仅列 devbox/workbuddy 主线）不属本方案范围 | 无需修改 |

### 7.4 历史留痕（不改，按 `docs/规范/00 §9` 归档纪律保留原文）

| 文档 | 命中行 | 保留理由 |
|---|---|---|
| `docs/archive/v20-P1-手动验收方案.md:80`、`docs/archive/v20-执行验收手册.md:34,38,39,40,43,58,79,109`、`docs/archive/v20-自底向上重构验收计划书.md:17,23,42,48,67,73,77,90,97,99,100,111,117,130,162,189` | 25 行 | 归档件不回改（docs/规范/00 §9.1）；如需回溯经 `docs/archive/README.md` 检索 |
| `issues/v20/E2-阶段A.md:1,7,8,16,18,25,32,33,39`、`issues/v20/E4-devbox-dsh.md:17` | 10 行 | 任务记录留痕（docs/规范/00 §7） |
| `solutions/magpie-gw/docs/过程记录.md:97`、`solutions/devbox-ssh/docs/过程记录.md:125,127,128,145,177` | 6 行 | 流水记录留痕 |
| `docs/规范/10:714-715`（勘查记录章节）、`docs/规范/01:310,:378`（修订历史行） | — | 文档内历史记录行保留原文，随 D-01/D-03 修订以追加方式记载 |

## 8 执行步骤与验收标准

### 8.1 执行步骤（按序，全部待执行）

| 步 | 动作 | 依据/说明 |
|---|---|---|
| S0 | 取得需求方批示 D-1～D-4（§4.4） | AGENTS §6 重大变更先文档后实现 |
| S1 | 打快照 tag：`git tag archive/devbox-stack-20261214` 并推送远端 | 先例 `README.md:9-10`（archive/repo-mirror-sync-20261206）；回滚锚点（§9） |
| S2 | 建功能分支 `feat/devbox-stack-removal`（自 main） | `docs/规范/12-分支与合入流程.md` |
| S3 | 删除代码：`git rm -r solutions/devbox-stack` + `git rm .github/workflows/devbox-stack-ci.yml` | §6 R-1/R-2；本步即 R-1/R-2 的「待执行→已执行」转化点 |
| S4 | 文档同步：按 §7.2 修订 D-01～D-05（D-06 可选），各文档修订历史追加 | §7 |
| S5 | PR → CI：剩余 8 个工作流全绿（W1 devbox-ssh / W2 devbox-ts / W3 devbox-dsh / W5 magpie-gw / W6 mcp-suite / W7 mcp-gw / W8 mirror-sync / W9 local-ci） | docs/规范/10 §4.1 清单减 W4 |
| S6 | main 合入；复核 `git grep -in devbox-stack` 命中集（见 A2 口径） | 附录 A 对照 |
| S7 | GHCR 包处置（按 D-3）：窗口期保留 `kit` rolling 别名 + 最新 1 个时间 tag，窗口关闭后 GC 至删除 | §9 R4；GC 工具沿用 `common/layered-image-build/scripts/gc-tags.sh` 惯例 |
| S8 | 登记 `docs/过程记录.md` 与需求方批复回填（D-2 结论回填 docs/规范/16:330、docs/规范/13:373） | docs/规范/00 §6.1 |

### 8.2 验收标准（全部满足方可关闭本方案）

| 编号 | 标准 | 验证方式 |
|---|---|---|
| A1 | main 上 Actions 仅 8 个工作流且全绿 | GitHub Actions 运行列表 |
| A2 | 活跃正文零残留：`git grep -in devbox-stack` 命中集 ⊆ {`docs/archive/**`、`issues/**`、`*/docs/过程记录.md`、`docs/规范/18` 本文档、`docs/规范/10` 勘查记录章节、`docs/规范/01` 修订历史行、D-06 注记} | git grep 对照附录 A |
| A3 | `archive/devbox-stack-20261214` tag 可检出移除前完整目录树（8 文件 + workflow） | `git checkout <tag> -- …` 抽验 |
| A4 | 承接方回归：`solutions/magpie-gw/deploy/deploy-up.sh` 在部署宿主独立起栈成功（SKIP_UP=1 渲染 + up -d + 探针） | 部署宿主执行/需求方抽查 |
| A5 | 无 paths 悬挂：全仓无任何 workflow 监听 `solutions/devbox-stack/**` | grep `.github/workflows/` |

## 9 风险与回滚

| 编号 | 风险 | 缓解/回滚 |
|---|---|---|
| R1 | 仍有部署机在使用 kit（仓库内无生产使用证据，但无法排除仓外使用） | S0 前向需求方确认；遗留运行容器清理指引：`docker rm -f devbox-stack-page`（容器名 `deploy.sh:113,:119`） |
| R2 | CI 真实起栈 e2e 覆盖缺口（§4.3-2） | 遗留问题 Q1：按 D-4 在 `magpie-gw-build.yml` 补真实起栈 e2e job，或维持部署面人工抽查并记录 |
| R3 | 误删/决策反转（K-1 重引入编排层） | `git checkout archive/devbox-stack-20261214 -- solutions/devbox-stack .github/workflows/devbox-stack-ci.yml` 整树恢复 + `git revert` 文档 commit；恢复后需重跑 §8.2 A1/A2 |
| R4 | GHCR 删除不可逆 | 窗口期（建议 ≥2 周，D-3 定）保留 `kit` 别名 + 最新时间 tag；孤儿版本 1 个随包处置（`issues/v20/E2-阶段A.md:39`） |
| R5 | 文档修订遗漏 | 以附录 A 清单为核对底稿；A2 grep 门禁兜底 |

## 附录 A 全仓引用点清单（勘查 2026-12-14，`grep -rn "devbox-stack"`，153 处 / 21 文件）

### A.1 活跃文档引用（须随移除修订，§7.2）

| 文件 | 命中行号 | 处数 |
|---|---|---|
| `docs/规范/01-镜像管理规范.md` | 25,26,88,134,194,218,234,257,284,310,331,378 | 12 |
| `docs/规范/02-网络方案.md` | 56,87,97,99 | 4 |
| `docs/规范/10-CI流水线设计.md` | 97,111,123,126,238,312,349,407,411,417,418,479,509,522,536,578,609,677,679,690,714,715 | 22 |
| `docs/规范/13-基础库共享.md` | 18,158,221,373 | 4 |
| `docs/规范/16-代码解决方案设计规范.md` | 22,57,130,140,176,223,232,248,258,289,309,310,311,330,341 | 15 |

### A.2 代码/配置引用（随移除一并消失）

| 文件 | 命中行号 | 处数 |
|---|---|---|
| `.github/workflows/devbox-stack-ci.yml` | 2,6,9,12,16,29,31,35,44,46,74,83,91,100,106,132,136,137,138,142 | 20 |
| `solutions/devbox-stack/manifest.yaml` | 2,11 | 2 |
| `solutions/devbox-stack/Dockerfile` | 3,5,14,15,16 | 5 |
| `solutions/devbox-stack/README.md` | 1,26,30,32,52 | 5 |
| `solutions/devbox-stack/installer/entry.sh` | 2,9,11,14 | 4 |
| `solutions/devbox-stack/installer/config.sh` | 3,6,75,91,103 | 5 |
| `solutions/devbox-stack/installer/deploy.sh` | 3,7,103,113,119 | 5 |
| `solutions/devbox-stack/stack-page/index.html` | 6,25,30 | 3 |
| `solutions/devbox-stack/tests/config.bats` | 2,19,23,38,51,69,77 | 7 |

### A.3 历史留痕引用（保留不改，§7.4）

| 文件 | 命中行号 | 处数 |
|---|---|---|
| `docs/archive/v20-P1-手动验收方案.md` | 80 | 1 |
| `docs/archive/v20-执行验收手册.md` | 34,38,39,40,43,58,79,109 | 8 |
| `docs/archive/v20-自底向上重构验收计划书.md` | 17,23,42,48,67,73,77,90,97,99,100,111,117,130,162,189 | 16 |
| `issues/v20/E2-阶段A.md` | 1,7,8,16,18,25,32,33,39 | 9 |
| `issues/v20/E4-devbox-dsh.md` | 17 | 1 |
| `solutions/magpie-gw/docs/过程记录.md` | 97 | 1 |
| `solutions/devbox-ssh/docs/过程记录.md` | 125,127,128,145,177 | 5 |

### A.4 零命中核对（grep 实证无字面引用）

`AGENTS.md`、`README.md`、`docs/规范/00`、`docs/规范/12`、`docs/规范/14`、`docs/规范/15`、`docs/规范/17`、`docs/规范/25-Key管理.md`、`develop/**`、`solutions/mcp-gw/**`、`solutions/mcp-suite/**`、`solutions/devbox-ts/**`、`solutions/devbox-dsh/**`、`common/layered-image-build/**`、`common/**`、`solutions/devbox-ssh/**`（除 docs/过程记录.md）、`solutions/magpie-gw/**`（除 docs/过程记录.md）。

## 附录 B 关键勘查证据索引

| 证据 | 位置 |
|---|---|
| manifest 仅收编 magpie-gw 单服务 | `solutions/devbox-stack/manifest.yaml:27-47`（`solution: magpie-gw`，:29） |
| kit 渲染/兜底链与 deploy-up.sh 同源/复制的自证 | `solutions/devbox-stack/installer/config.sh:57-60`、`installer/deploy.sh:22-35` |
| 生产由方案自有部署链管理与恢复（kit 误停生产实录） | `solutions/devbox-ssh/docs/过程记录.md:139-141` |
| devbox 生产栈归属 develop/devbox/local（两容器，Magpie 归 magpie-gw 栈） | `AGENTS.md:31` |
| magpie-gw 部署壳能力面（渲染段/TS 段/候选链） | `docs/规范/13:156,:199,:307`；`solutions/magpie-gw/deploy/deploy-up.sh:3`（v3） |
| mcp-gw 镜像内置 supervisord 链 | `solutions/mcp-gw/entrypoint.sh:40`、`tools/render-config.py:2`、`README.md:5` |
| 方案级 deploy-kit 既有样板 | `solutions/magpie-gw/deploy-kit/installer/install.sh:123,:487`；`solutions/devbox-ssh/deploy-kit/Dockerfile:2`（v21） |
| 部署外壳规范条款 | `docs/规范/16:53,:78,:108`；部署壳模板化计划 `docs/规范/14:161,:164` |
| K-1 未拍板 | `docs/规范/16:330`、`docs/规范/13:158,:373` |
| devbox-stack-ci 触发/jobs/推 tag/GC | `.github/workflows/devbox-stack-ci.yml:8-13,:24-106,:108-144` |
| W4 在 docs/规范/10 的命名映射与改造详案（移除后回改关闭） | `docs/规范/10:312`（C-403）、`docs/规范/10:407-418`（§8.4） |
| AN-09 / AN-11 | `docs/规范/10:677`、`docs/规范/10:679` |
| 悬空引用待整改 §9-17 | `docs/规范/01:234` |
| archive tag 先例 | `README.md:9-10`；归档纪律 `docs/规范/00:78-82` |

## 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：勘查（153 处引用 / 21 文件，附录 A）+ 移除方案设计（职责重划 / 移除范围 9 文件 / 文档修正 7 项 / 执行验收 / 风险回滚 / 遗留问题 7 项）；本文档为设计方案，未执行任何移除 |
| v1.1 | 2026-12-14 | zeek.zhao | 引擎路径引用修正：S7 GC 工具行与可写文件清单行随 common/layered-image-build 物理迁移批改指新路径（docs/规范/10.5 §6-C11） |
| v1.2 | 2026-12-14 | zeek.zhao | **执行记录（T-03，用户已批准，工作区改动未提交）**：S1 本地快照 tag `archive/devbox-stack-20261214` 已打（指向 feade0b 移除前树，可检出 8 文件+workflow）；推送远端**未执行**（随提交批一并 push）；S2 分支 feat/devbox-stack-removal 已建于工作区；S3 已执行（git rm -r solutions/devbox-stack/ 8 文件 + git rm .github/workflows/devbox-stack-ci.yml，均在工作区暂存，未 commit）；S4 已执行（D-01 docs/规范/01 11 处编辑+修订历史 v3.3；D-02 docs/规范/02 6 处+v1.4；D-03 docs/规范/10 8 处+v2.3，W4 行标已删除归档、C-403/§8.4 随移除关闭；D-04 docs/规范/13 :18 修正（其余 3 行已随 v2.1 拆分迁移至子文档：artifact 行=docs/规范/13.5:54 已修，K-1 行=docs/规范/13.3 无字面命中、按 D-2 保守默认关闭留待回填）；D-05 docs/规范/16 15 处+v1.2；另加修 docs/规范/10.1/10.2/10.3/10.4/10.5/13.5/19/REQ-002 共 20 余处退役口径，详见各文档修订历史 2026-12-14「移除执行同步」行）；S5 验收 grep 已由 T-03 在工作区完成（统计见执行报告；S5 的正式验收动作随提交批）；S6 未执行（main 合入待提交批）；S7 未执行（ghcr-gc 新建属 P5 待执行）。**保守默认（D-1~D-4）**：D-1 移除按用户会话批准执行（批示留痕待需求方补签）；D-2 K-1 编排 kit 不回补（已关闭留待回填）；D-3 GHCR devbox-stack 镜像包**保留不删**（仅文档退役标注，Q3 挂起）；D-4 e2e 缺口与多机承接口径不新增实现（Q1/Q4 待确认）。Q6（仓外 kit 消费确认）未阻塞执行（用户已批准） |
| — | 2026-12-15 | zeek.zhao | v23 整理：自顶层 docs/ 迁入 docs/规范/（原名与编号保留），文首加迁移注记 |

---

## 工程遗留问题

> 按 `docs/规范/00 §9.5` 与正文分离；下列各项均为开放项，不随本方案正文完成而自动关闭。

| 编号 | 问题 | 关联 | 状态 |
|---|---|---|---|
| Q1 | CI 跨方案真实起栈 e2e 覆盖缺口：`devbox-stack-ci.yml` e2e-kit（真实 compose 起栈 + 网关/Stack 页探针，`:86-100`）为全仓唯一该类用例；移除后 W5 仅有 bats 离线用例与 dispatch 冒烟（`magpie-gw-build.yml:36-79`） | D-4 | 待决策（W5 补 job 或维持部署面抽查） |
| Q2 | K-1 拍板结论回填：docs/规范/16 §10.1（`:330`）与 docs/规范/13（`:158,:373`）须在移除执行后按 D-2 结论更新并关闭 | D-2 | 待执行（随 S8） |
| Q3 | GHCR `devbox-stack` 包处置（kit 三通道 tag + 1 个无 tag 孤儿版本，`issues/v20/E2-阶段A.md:39`） | D-3 | 待执行（需求方批示；沿用 packages 清理批示挂起惯例，`solutions/devbox-ssh/docs/过程记录.md:127`） |
| Q4 | devbox-dsh 多机部署编排口径空缺：`docs/规范/02:87` 原依托 kit 两阶段；移除后多机形态（与 develop/devbox/local 单机两容器的关系）须需求方确认承接口径并修订 docs/规范/02 §7.2 | D-4 | 待确认 |
| Q5 | AN-11 残余：AGENTS §2.1 名册仍缺 W7（mcp-gw-build），与 W4 无关的既有挂账（`docs/规范/10:679`） | docs/规范/10 | 待执行 |
| Q6 | 213 生产实栈运行形态复核：本仓库证据显示生产由 magpie-gw deploy-up.sh 与 develop/devbox/local 管理（`solutions/devbox-ssh/docs/过程记录.md:139-141`、`AGENTS.md:31`），无 kit 生产部署证据；执行 S3 前向需求方确认一次仓外无 kit 消费 | §9 R1 | 待确认（S0 前置） |
| Q7 | AN-09 残余：KEEP=3 硬编码专项在 `devbox-stack-ci.yml:143` 的证据点随移除消失，其余两点（`devbox-ts-build.yml:77`、`devbox-dsh-build.yml:81`）仍开放（`docs/规范/10:677`） | docs/规范/10 | 待执行 |
