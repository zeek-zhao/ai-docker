# GAP-REQ-004 · devbox-dsh 差距与待办
> v23 路径注记（2026-12-15）：本件为历史勘查/登记文档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）；未改写的简写引用以行文语境为准。

> 来源：原 docs/GAP-REQ-004-devbox-dsh-差距与待办.md（v22 整改阶段一迁移并更名，2026-12-15）

> 文档编号：GAP-REQ-004 · 版本：v1.1 · 2026-12-14 · 维护人：zeek.zhao
> 方案目录：`solutions/devbox-dsh/`（仓库 `ai-docker-main`）；配套设计文档：`docs/REQ-004-devbox-dsh-设计文档.md`（v1.1，设计六要素：原始需求/实现方式/架构设计/测试方法/部署方式/备份方式）
> 写作口径：勘查实况取证（一律给 `file:line`）；状态只允许「待执行 / 待确认 / 待评估」，完成须回填并在修订历史追加行（仓库根 `AGENTS.md` §3.5 诚实性红线）。真实密钥零出现。
> 编号口径：本文档条目编号 `GAP-004-NN`，与 docs/规范/16 的 `G-NN` 整改编号空间**相互独立**；引用 docs/规范/16 条目时原文写法照录（如 G-04）。

---

## 1 范围

1. 本文档承载 devbox-dsh 方案的**现状与设计差距**及**弥补待办**，是 REQ-004 v1.0「工程遗留问题」章的唯一迁入载体（REQ-004 v1.1 §10 改为一行引用）；
2. 内容三类来源：①REQ-004 v1.0 §11 原有登记（§3.1~§3.4 迁入展开）；②v1.1 备份方式章勘查新增发现（§3.5，GAP-004-13~18）；③行号按 2026-12-14 复核校正（如 `upgrade.sh` 实际路径 `tools/ops/upgrade.sh`、`dshmarket-restore.sh` 默认 gist 行 :4-5）；
3. 不在范围：设计内容本身（见 REQ-004 v1.1 §4~§9）、代码实现（本批铁律：只产出文档）、未勘查域的臆断条目；
4. 弥补路线与治理任务的对齐关系见 §4（docs/tasks T-16/T-18、docs/规范/10.4 W3、docs/规范/13.1 收编清单、docs/规范/14/15/16/18/19）。

## 2 差距总表

| 编号 | 设计要求（出处） | 现状（勘查 file:line） | 差距 | 弥补动作 | 归属任务 | 状态 |
|---|---|---|---|---|---|---|
| GAP-004-01 | devbox-dsh 建立方案 docs/ 最小集（docs/规范/16 G-04，`docs/规范/16:298`） | 仅 REQ/GAP 两份跨方案文档，无方案内 01/03/04 文档族 | docs/ 最小集缺失 | 新建方案 docs/（01 总览/03 需求规格/04 文档规范）最小集 | T-18 | 待执行 |
| GAP-004-02 | `config/{vpn,dsh}` 契约文档化：核查真实值、补 example 占位与 schema 说明（docs/规范/16 G-05，`docs/规范/16:299`） | 契约语义仅散见 REQ-004 §5.5/§6.7.3（settings.yaml/cordis.patch.yml/cordis.yml/Caddyfile） | 无 example 模板与 schema 说明 | 以 REQ-004 §6.7.3 为输入产出 example+schema（随 G-05 整改） | T-18 | 待执行 |
| GAP-004-03 | docs/规范/19 key 治理完备：轮换周期无空洞、usage key 一致性巡检建立 | `docs/规范/19:115,117,124`（多处「[待补充：轮换周期]」）、`docs/规范/19:252`（服务间 key 建议 180 天）、`docs/规范/19:366`（devbox-dsh 侧 usage key 与备份快照 usage 值一致性巡检缺失） | 周期待补充、巡检未建立 | 需求方确认周期后补全；建立一致性巡检 | docs/规范/19 维护 + 需求方 | 待确认 |
| GAP-004-04 | 多机部署编排口径明确（docs/规范/18 Q4：devbox-dsh 多机口径原依托 kit，未落生产） | `docs/规范/18:72,275`（移除后口径空缺）；现行单机两容器壳 `develop/devbox/local/`（`compose.local.yml:4-7`、`start.sh:43-48`） | 多机承接口径空缺 | 需求方拍板承接口径后修订 docs/规范/02 §7.2 与本表 | 需求方 | 待确认 |
| GAP-004-05 | tag retention 参数化（docs/规范/18 Q7/AN-09 残余；改造项 C-302） | `KEEP=3` 硬编码 `.github/workflows/devbox-dsh-build.yml:81`（`docs/规范/18:278`） | 策略硬编码于 workflow，违背 config 单一来源口径 | 按 docs/规范/10.4 §6 W3 C-302 迁入 config | docs/规范/10.4 W3（C-302） | 待执行 |
| GAP-004-06 | wait-digest 目标包名名址一致（docs/规范/10.4 §6 C-303/AN-10；关联 G-24） | workflow 写 `ghcr.io/<owner>/devbox:ssh`（`devbox-dsh-build.yml:67`）vs README 镜像链口径 `devbox-ssh:ssh`（`README.md:8`）；引擎 `from_external: devbox:ssh`（`layers.yaml:12`）与 `Dockerfile.tools:4` 注释同口径 | 名址差未核查收口 | 核查实际包名并在 docs/规范/10.4 C-303 记录结论，统一口径 | docs/规范/10.4 W3（C-303） | 待执行 |
| GAP-004-07 | tests/MATRIX.md 与 v19 拆分后目录/端口口径一致 | `tests/MATRIX.md:32-35` 仍引 `solutions/devbox/tests`、`solutions/devbox/install/tests` 旧路径；:38 入口清单 9999 端口口径（现行 WEB_PORT 默认 8000，`docker-compose.yml:44`） | 旧路径与旧端口口径残留 | 按拆分后实况刷新 MATRIX.md 路径与入口清单 | T-18（建议） | 待执行 |
| GAP-004-08 | `tools/ops/upgrade.sh` 自描述与实况一致 | 头注释 :2-3 仍写「solutions/devbox/tools/ops/upgrade.sh」「分支 deploy/workbuddy」；:86 Magpie 升级提示指向 `solutions/devbox` 旧构建链（v19 拆分后该目录退役中） | 注释级旧署与旧链提示 | 修正头注释与 :86 提示为现路径/现构建链 | T-18（建议） | 待执行 |
| GAP-004-09 | 备份定位走 config 单一来源（AGENTS.md §3.3 口径） | dsh-market gist 标识默认内嵌脚本 `tools/runtime/dshmarket-restore.sh:4-5`（`DSH_MARKET_GIST` 可 .env 覆盖）；市场备份执行体脚本级证据待勘查（env 开关 `ENABLE_MARKET_BACKUP`，REQ-004 附录 C） | 契约化候选未评估 | 评估迁入 config 契约并补勘查备份侧执行体 | 本方案（评估项） | 待评估 |
| GAP-004-10 | `cordis.patch.yml` 种子的回环字面量设计语义显式声明 | `config/dsh/cordis.patch.yml:13` 含 `http://127.0.0.1:3425/v1` 字面量入库；正确性依赖启动期迁移 `60-dsh.sh:97-107`（仅网关模式） | 语义未契约化（属首播种子+运行期渲染设计，非缺陷） | 随 GAP-004-02（G-05 契约文档）显式声明该迁移语义 | T-18 | 待执行 |
| GAP-004-11 | MATRIX.md 用例计数反映拆分后实况 | `tests/MATRIX.md:31-33` 计数（13 文件/147 例）沿拆分前口径；devbox-dsh 域现 11 个容器内 bats 文件（REQ-004 §7.1） | 计数未刷新 | `run-tests.sh` 实跑后按输出刷新 | 本方案 | 待执行 |
| GAP-004-12 | 方案教训沉淀入 docs/规范/14 清理方案 | `docs/规范/14` 无 devbox-dsh 直接条目（grep 无命中）；DL-009/R38/RF-007 等教训以代码注释形态存续（`60-dsh.sh:79-83,142-155,186-201`） | 教训未沉淀为方案条目 | 评估补录 docs/规范/14 条目 | docs/规范/14 维护 | 待评估 |
| GAP-004-13 | 两容器栈具备统一还原通道（docs/规范/15 §4 契约：L1/L2/L3、--dry-run/--json、verify 门槛） | 无 restore.sh；docs/规范/15 §4.9 适配矩阵仅 magpie-gw/devbox-ssh/mcp-gw/未来方案行，无 devbox-dsh 行（`docs/规范/15:241-246`）；devbox-ssh 侧亦仅规划（`docs/规范/15:244`） | 还原能力缺失且矩阵未登记 | 按 docs/规范/15 §4 落地 restore.sh 并回填 §4.9 矩阵行（对齐 T-16 三方案 restore.sh 形态） | T-16 + 本方案 | 待执行 |
| GAP-004-14 | 备份实现统一收编入 docs/规范/13.1 素材/清单 | 备份三件套（`develop/devbox/local/scripts/{backup-credentials.sh,backup-deploy-values.sh,backup-lib.sh}`）走本地 git 链路（backup-lib.sh 四函数），与共享引擎 `common/backup-lib.sh` bk_* REST 链路平行；docs/规范/13.1 §8 收编清单 BK-1~BK-5 均不含三件套 | 平行实现未收编 | 评估收编（统一走 bk_* 或登记为认可例外），补 BK-6 条目 | docs/规范/13.1 维护 | 待执行 |
| GAP-004-15 | 备份具备周期性保障 | 备份仅部署时一次性（`start.sh:54-59` DL-009 P2 异步，失败不阻断）+ 手动重跑；无定时触发 | 周期性缺失 | 需求方确认是否需要周期备份及口径 | 需求方 | 待确认 |
| GAP-004-16 | Tailscale 身份有备份/快照策略 | 身份仅存命名卷 `tailscale-state`（`docker-compose.yml:37,148-149`）；`down -v` 语义销毁后节点重注册、100.x 变更（`stop.sh:6,18-24`、`redeploy-clean.sh:15`） | 身份无备份，reset 语义损失点 | 评估卷快照/导出方案；至少在还原规范中显式声明该语义 | 本方案（交叉 REQ-005/REQ-003） | 待评估 |
| GAP-004-17 | 部署壳脚本与现栈名址一致 | `start.sh:29` 兜底镜像 `ghcr.io/<owner>/devbox:latest`（DEVBOX_IMAGE 未设时回落旧仓名，非 devbox-dsh）；`start.sh:52` 自检提示「期望 8080/tcp」（现行容器内 Caddy 监听 =WEB_PORT，`compose.local.yml:17`）；`stop.sh:13` `BASE_DIR="$REPO_ROOT/solutions/devbox"`（目录退役中） | 旧仓名兜底、旧端口提示、退役路径引用 | 修正兜底镜像名、自检提示与 BASE_DIR 取值 | T-18（建议） | 待执行 |
| GAP-004-18 | 部署值备份命名与本栈一致 | `backup-deploy-values.sh:56` env 默认 `devbox-workbuddy`（沿 devbox 系旧名，未按 devbox-dsh 栈命名；兼容逻辑另写 values.yaml） | 备份目录命名口径待确认 | 需求方确认命名口径（沿用/拆分）后调整 | 需求方 | 待确认 |
| GAP-004-19 | tag 通道矩阵：业务 tag 走 stable/stable-<yyyymmdd>，禁 latest 悬空与层别名业务引用（docs/规范/20 §4.1-03） | compose 默认 :latest 悬空＋:dsh/:tools 层别名混装＋无 stable 通道（registry:260-267） | 下游取镜像名址不可控（latest 悬空） | 按 docs/规范/10.4 改造清单收敛 stable 通道并消除层别名业务引用 | T-07/T-08（CI 改造域） | 待执行 |
| GAP-004-20 | 红不入库：PR 构建零 registry 写、测试先于 push（docs/规范/20 §4.3-03） | PR 构建推内容 tag（ALIAS_PUSH 仅门别名，devbox-dsh-build.yml:16-20,54-76）；主链谱系校验 verify.sh 于 push 后（:71-76） | PR 写 registry＋先推后测 | 改造：PR 改 load:true；verify 前置为 push 门禁 | T-07（CI 改造域） | 待执行 |
| GAP-004-21 | buildx registry cache 与 artifact 规范（docs/规范/20 §4.3-05、§13-K4） | 引擎与工作流均无 buildx cache-to/cache-from，无 artifact 产物出口（devbox-dsh-build.yml 全文） | 构建无层缓存复用；测试结果不可追溯 | 引擎侧补 registry cache 参数与 artifact 出口 | T-07（CI 改造域） | 待执行 |

> 状态分布：待执行 ×11（01/02/05/06/07/08/10/11/13/14/17）、待确认 ×4（03/04/15/18）、待评估 ×3（09/12/16）。

## 3 迁入遗留问题展开（原 REQ-004 v1.0 §11，v1.1 迁出）

### 3.1 docs/规范/16 相关（原 §11.1）

| 编号 | 内容（docs/规范/16 原文摘录） | 状态 | 展开说明 |
|---|---|---|---|
| G-04 | devbox-dsh 无 docs/ 文档族（§9.1），新建 docs/ 最小集（01/03/04） | 待执行 | REQ-004 设计文档**不视为** G-04 完成凭证；01/03/04 最小集仍待执行（GAP-004-01）。REQ/GAP 两文档属跨方案 REQ 系，不计入方案内文档族 |
| G-05 | `config/{vpn,dsh}` 契约不明（§5）：核查真实值、补 example 占位模板与 schema 说明 | 待执行 | REQ-004 §5.5/§6.7.3 已写实契约语义，可作输入；example/schema 产物待执行（GAP-004-02）；`cordis.patch.yml:13` 回环字面量语义一并声明（GAP-004-10） |

### 3.2 docs/规范/19 相关（原 §11.2）

- 多处轮换周期标「[待补充：轮换周期]」（如 `docs/规范/19:115,117,124`）；服务间 key 建议 180 天（`docs/规范/19:252`）——待需求方确认后收敛（GAP-004-03）。
- 一致性巡检缺失：devbox-dsh 侧 usage key 与备份快照 usage 值的一致性巡检未建立（`docs/规范/19:366`）——待执行（GAP-004-03）。
- key 登记唯一权威仍是 docs/规范/19；本表不重复登记 key 值或新增 key。

### 3.3 docs/规范/18 / docs/规范/10.4 相关（原 §11.3）

- **Q4**：devbox-dsh 多机部署编排口径空缺（原依托 kit，未落生产；移除后与 develop/devbox/local 单机两容器的关系须需求方确认承接口径并修订 docs/规范/02 §7.2）（`docs/规范/18:72,275`）——**待确认**（GAP-004-04）。
- **Q7 / AN-09 残余**：`KEEP=3` 硬编码证据点 `devbox-dsh-build.yml:81` 仍开放（`docs/规范/18:278`；改造项 C-302，docs/规范/10.4 §6）——**待执行**（GAP-004-05）。
- **C-303 / AN-10**：wait-digest 目标包名核查——workflow 现写 `ghcr.io/<owner>/devbox:ssh`（`devbox-dsh-build.yml:67`），与 README 镜像链口径 `devbox-ssh:ssh`（`README.md:8`）存在名址差；引擎 `from_external: devbox:ssh`（`layers.yaml:12`）与 tools 层注释 `FROM devbox:ssh`（`Dockerfile.tools:4`）同口径；历史原因见 G-24（devbox-ssh 镜像名沿用 `devbox`）——核查结论挂 docs/规范/10.4 C-303，**待执行**（GAP-004-06）。

### 3.4 勘查发现（原 §11.4，v1.1 复核校正后）

1. **任务口径与实况名差**：`Dockerfile.app`（实况 `Dockerfile.tools`+`Dockerfile.dsh` 两段）、`gen-magpie-plugin-list`（实况 `gen-dsh-plugin-list.sh`）、`dsh-build 段 NVMTAG`（实况 `layers.yaml` `DSH_NODE_VERSION` ARG）——REQ-004 v1.0 起已按实况撰写；来源口径建议在后续 REV 中对齐（本条为记录性，不单列 GAP 行）。
2. **tests/MATRIX.md 旧路径残留**：`tests/MATRIX.md:32-35` 仍引 `solutions/devbox/tests`、`solutions/devbox/install/tests`、`develop/devbox/local/tests` 与入口清单（9999 端口口径），与 v19 拆分后 devbox-dsh 域（WEB_PORT 默认 8000）不一致——文档刷新待执行（GAP-004-07）。
3. **upgrade.sh 头注释旧署**：`tools/ops/upgrade.sh:2-3` 仍写「solutions/devbox/tools/ops/upgrade.sh」「分支 deploy/workbuddy」（v1.1 复核：实路径 `tools/ops/upgrade.sh`），且 Magpie 升级提示仍指向 `solutions/devbox` 构建链（:86）——注释级修正待执行（GAP-004-08）。
4. **dshmarket-restore.sh 默认 gist 内嵌**：默认备份 gist 标识写死于脚本（v1.1 复核精确定位 `tools/runtime/dshmarket-restore.sh:4-5`；原记 :8 为头注释行），未走 config 单一来源（AGENTS.md §3.3 口径下的契约化候选）——待评估（GAP-004-09）。
5. **cordis.patch.yml 回环字面量入库**：仓库种子含 `http://127.0.0.1:3425/v1` 字面量（`cordis.patch.yml:13`），依赖启动期迁移（`60-dsh.sh:97-107`，v1.1 复核自 :99-107 扩至完整块）保证网关模式正确——属设计语义（首播种子+运行期渲染），建议随 G-05 契约文档显式声明（GAP-004-10）。
6. **MATRIX.md 用例计数未随拆分刷新**（REQ-004 §7.1 注）——`run-tests.sh` 实跑后刷新，待执行（GAP-004-11）。
7. **docs/规范/14 无 devbox-dsh 直接条目**：grep `devbox-dsh` 于 `docs/规范/14-重复代码清理方案.md` 无命中；方案内 DL-009/R38/RF-007 等教训以代码注释形态存续（`60-dsh.sh:79-83,142-155,186-201`），未沉淀为清理方案条目——待评估是否补录（GAP-004-12）。

### 3.5 备份域勘查发现（v1.1 新增，配套 REQ-004 §9 备份方式章）

1. **无统一还原通道**：两容器栈无 docs/规范/15 §4 契约的 restore.sh（L1/L2/L3、--dry-run/--json、verify 门槛、回滚闭环），docs/规范/15 §4.9 适配矩阵无本方案行（`docs/规范/15:241-246`）——GAP-004-13。
2. **备份三件套平行实现**：`develop/devbox/local/scripts/backup-{credentials,deploy-values}.sh` + `backup-lib.sh` 走本地 git 链路，未入 docs/规范/13.1 §8 收编清单（BK-1~BK-5 不含），与 `common/backup-lib.sh` bk_* REST 链路并存——GAP-004-14。
3. **备份触发一次性**：仅 `start.sh:54-59` DL-009 P2 部署后异步一次（失败不阻断）+ 手动重跑，无周期任务——GAP-004-15（待确认）。
4. **Tailscale 身份卷无备份**：`tailscale-state` 命名卷（`docker-compose.yml:37,148-149`）在 `down -v`/`REMOVE_VOLUMES=1` 语义下销毁（`stop.sh:6,18-24`、`redeploy-clean.sh:15`），销毁后节点重注册、100.x 地址变更；宿主 bind（./data、./config、./mcp-servers）不受影响——GAP-004-16（待评估）。
5. **部署壳旧口径残留**：`start.sh:29` 兜底镜像旧仓名 `ghcr.io/<owner>/devbox:latest`、`start.sh:52` 自检提示 8080（现行 Caddy 监听 =WEB_PORT）、`stop.sh:13` BASE_DIR 指向退役中 `solutions/devbox`——GAP-004-17。
6. **部署值备份命名旧口径**：`backup-deploy-values.sh:56` env 默认 `devbox-workbuddy`，未按 devbox-dsh 栈命名——GAP-004-18（待确认）。

## 4 弥补路线（对齐治理任务与规范文档）

### 4.1 路线 A · 文档整改线（对齐 docs/tasks T-18，docs/规范/16 G 系）

- 覆盖：GAP-004-01/02（G-04/G-05）+ GAP-004-07/08/10/11（方案内文档与注释刷新）。
- 依据：`docs/tasks/README.md:37`（T-18 覆盖 docs/规范/16 G-01~08/12/13/20/23/24）；REQ-004 §4.6 归属口径差异（简报「T-19 域」vs 实拆 T-18）以需求方最终拍板为准，拍板前 T-18 内相应子项不启动（`docs/tasks/README.md:125` 批示纪律）。
- 窗口纪律：T-16 与 T-18 同在 devbox 系目录（tests/ 相邻），并发须确认子路径不重叠（`docs/tasks/README.md:88`）。

### 4.2 路线 B · CI 与口径线（对齐 docs/规范/10.4 §6 W3、docs/规范/18）

- 覆盖：GAP-004-05（C-302 KEEP 迁 config）、GAP-004-06（C-303 wait-digest 包名核查）；依赖 docs/规范/10.4 W3 改造批次（`docs/规范/10.4:85-96`）。
- GAP-004-04（Q4 多机口径）：需求方拍板 → 修订 docs/规范/02 §7.2 → 回填本表 → 同步 REQ-004 §8.3。

### 4.3 路线 C · 备份与还原线（对齐 docs/规范/15、docs/规范/13.1）

- GAP-004-13：restore.sh 按 docs/规范/15 §4 契约落地（先例：devbox-ssh `tools/v21/restore.sh` 规划与 magpie-gw 现行实现，`docs/规范/15:243-244`），落地后回填 docs/规范/15 §4.9 矩阵行；对齐 T-16（三方案 restore.sh，`docs/tasks/README.md:86`）。
- GAP-004-14：docs/规范/13.1 §8 收编清单补录（评估三件套并入 bk_* 或登记认可例外，补 BK-6 条目）；统一后 §9.2 的触发/推送口径同步刷新。
- GAP-004-15/16/18：随备份链契约化评估（周期备份口径、TS 身份卷快照、备份目录命名），需求方确认后执行并回填。

### 4.4 路线 D · 教训沉淀与 key 治理线（对齐 docs/规范/14、docs/规范/19）

- GAP-004-12：评估 docs/规范/14 补录 DL-009/R38/RF-007 条目（证据点 `60-dsh.sh:79-83,142-155,186-201`）。
- GAP-004-03：docs/规范/19 轮换周期补全（需求方确认）+ usage key 一致性巡检建立（`docs/规范/19:366`）。
- GAP-004-09：gist 备份定位契约化评估（迁 config 单一来源或 .env 显式化），随备份链契约化一并处理。

### 4.5 完成口径

任一 GAP 条目完成后：①本表该行状态改「已完成」并补完成证据 file:line；②修订历史追加行；③若影响设计内容，同步 REQ-004 对应章节并按 SemVer 升版；④G-04/G-05 类 docs/规范/16 条目以 docs/规范/16 侧状态为准（本表不代替其整改凭证）。

## 5 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：承接 REQ-004 v1.1 拆分，迁入原 §11 工程遗留问题全部内容（§3.1~§3.4）；新增备份域勘查发现六项（§3.5，GAP-004-13~18）；差距总表 18 项（编号 GAP-004-01~18，含 docs/规范/16 G-04/G-05、docs/规范/19 key 治理、docs/规范/18 Q4/Q7、docs/规范/10.4 C-302/C-303、MATRIX/upgrade.sh 旧口径、备份与还原缺口）；行号按 2026-12-14 复核校正（upgrade.sh 实路径 tools/ops/、dshmarket-restore.sh :4-5 等）；弥补路线对齐 docs/tasks T-16/T-18、docs/规范/10.4 W3、docs/规范/13.1 收编清单、docs/规范/14/15/19 |
| v1.1 | 2026-12-14 | zeek.zhao | 规范符合性判定新增：GAP-004-19（tag 通道矩阵未落地）、GAP-004-20（PR 写 registry＋先推后测）、GAP-004-21（无 buildx cache/artifact），总表 18→21 项；随 docs/REQ-004-devbox-dsh-设计文档.md v1.2「10 规范符合性」章产出 |
