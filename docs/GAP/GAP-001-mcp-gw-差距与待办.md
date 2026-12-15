# GAP-REQ-001 · mcp-gw 差距与待办
> v23 路径注记（2026-12-15）：本件为历史勘查/登记文档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）；未改写的简写引用以行文语境为准。

> 来源：原 docs/GAP-REQ-001-mcp-gw-差距与待办.md（v22 整改阶段一迁移并更名，2026-12-15）

| 条目 | 内容 |
|---|---|
| 文档编号 | GAP-REQ-001 |
| 对应设计文档 | `docs/需求/REQ-001-mcp-gw-设计文档.md`（v1.1） |
| 版本 | v1.2 |
| 日期 | 2026-12-14 |
| 状态 | 生效（差距登记基线；2026-12-14 拍板回填见 v1.2） |
| 编制 | zeek.zhao |
| 文档性质 | 历史/差距文档（工程现状与设计差距 + 弥补待办） |

---

## 1 范围

本文档记录 **REQ-001（mcp-gw 方案）设计文档与工程现状的差距**，以及为弥补差距还需做哪些事情（待办/遗留问题/待勘查）。原 `docs/需求/REQ-001-mcp-gw-设计文档.md` v1.0 第 11 章「工程遗留问题」（LE-01~LE-17）与 §5.6/§6.6 待勘查项（TBD-1~TBD-3）按需求方 2026-12-14 拍板的拆分规范全部迁入本文档（第 2/3 章迁移对照与展开），并补充 v1.1 复勘发现的开放项（GAP-20~GAP-22）。

本文档不承载设计内容（六要素设计见设计文档）；不复述设计文档已定结论；真实密钥零出现。所有「待执行」均为撰写时点状态，非已完成事实。

## 2 差距总表

编号规则：GAP-01~GAP-17 对应原设计文档 LE-01~LE-17（§3.1 逐条对照）；GAP-18/GAP-19 对应原 TBD-1/TBD-2，TBD-3 并入 GAP-17（§3.2）；GAP-20~GAP-22 为 v1.1 复勘新增。

| 编号 | 设计要求 | 现状实现（file:line 取证） | 差距描述 | 弥补动作 | 归属任务 | 状态 |
|---|---|---|---|---|---|---|
| GAP-01 | 方案文档族含 `docs/方案/mcp-gw-04-变更记录.md`（docs/16 §6 G-18：方案目录文档族四件套） | `solutions/mcp-gw/docs/` 仅 `01-方案总览.md`、`03-验证记录.md`，无 04（git ls-files 复核） | 变更记录缺位，FR/ADR 追溯断链（违反 docs/16 §6） | 按 `docs/16` §6 模板补 `docs/方案/mcp-gw-04-变更记录.md`，回溯录入提交链（设计文档附录 A.2） | T-19（docs/tasks/T-19-rectify-magpie-mcpgw.md，G-18） | 已执行（2026-12-15 T-19 域 C：docs/方案/mcp-gw-04-变更记录.md v1.0 建立，回溯 v1.0 至 T-19 里程碑） |
| GAP-02 | tools/ 按用途三分区 `runtime/`、`build/`、`ops/`（AGENTS §2.2、docs/16 §10 G-19） | `solutions/mcp-gw/tools/` 平铺：四件套 + 备份链三脚本 + lib/（git ls-files 复核） | 未分区，与仓库规范不符 | 按 docs/16 §10 分区迁移并同步引用（docs/03、CI、restore.sh、deploy-up.sh 内路径） | T-19（G-19） | 已执行（2026-12-15 T-19 域 C：runtime/ops/build 三分区+全引用同步（tests/Dockerfile/layered/verify.sh/docs/README），映射登记 tools/README.md） |
| GAP-03 | 退役方案 mcp-suite 整目录删除（docs/14 §6.2 :116-119：T-02 完成后删 `solutions/mcp-suite/`） | 原状：`solutions/mcp-suite/` 在、registry 双条目并存——已收口（2026-12-15 退役批：目录已删、registry 条目已删 v1.0.2） | 退役未收口风险已消除（AGENTS 名册已同步改写，mcp-gw 取代） | mcp-suite 退役（T-02）后删目录并同步 registry/名册 | T-02（docs/tasks/README.md Batch2） | 已执行（2026-12-15 退役批：目录已删 16ea764、registry 条目已删、AGENTS 名册已改写，mcp-gw 取代） |
| GAP-04 | 公共库单一来源：备份公共库正源 `common/backup-lib.sh`，方案不持副本（docs/13 §备份公共库 :169） | `tools/lib/backup-lib.sh` 为 magpie-gw 公共库副本（backup-lib.sh:1-12 自述「本文件为 `solutions/magpie-gw/tools/lib/backup-lib.sh` 的副本」；docs/14:99） | 双源漂移风险 | 按收敛走向改引用 `common/`（docs/13:169），删除方案内副本 | T-12（Batch2） | 待执行 |
| GAP-05 | 配置读取公共库正源 `common/config-lib.sh`（含 v20-P4.2k 修复）（docs/14:100） | `tools/lib/config-lib.sh` 为 magpie-gw 旧版副本（缺 v20-P4.2k 修复；docs/14:100） | 旧版副本行为不一致 | 同步 v20-P4.2k 后按收敛走向改引用，删除副本 | T-12（Batch2） | 待执行 |
| GAP-06 | `__pycache__` 等构建产物不入库（根 .gitignore:27-28） | v1.0 记录 tools/__pycache__ 被跟踪；2026-12-14 复核已解除跟踪并入库 .gitignore 修正（T-01 批，commit 16ea764） | 无（已闭合） | 无 | T-01（已完成） | 已闭合 |
| GAP-07 | CI 触发白名单按 docs/01 §通道收紧（docs/10.4 §10 W7 C-701；docs/10:266 AN-01） | `mcp-gw-build.yml:8-10` 触发 `branches: ["**"]` 全分支 | 全分支即构建推 GHCR，无白名单 | 落地 C-701（push 白名单/路径过滤），回填 docs/03 V6 依据 | T-07（Batch1，CI 批） | 待执行 |
| GAP-08 | CI 先测后推：镜像过门禁才入 GHCR；tag 走正式通道（docs/10.4 C-702/C-703；docs/10:267 AN-02） | build job 先 `push: true`（:39-43）后跑 test job（:45-47）；tag `final-<UTC 时间戳>`（:30-31） | 红测试镜像已入库；tag 非正式通道 | 落地 C-702（test 前置/独立 build 无推）与 C-703（stable + stable-<yyyymmdd>） | T-07/T-08（Batch1→2） | 待执行 |
| GAP-09 | 统一还原入口按 docs/15 §4.9 契约落地（设计文档 §8.3） | `tools/restore.sh` 已入库（commit 24a0088，2026-12-14）：L1~L4、--dry-run/--json/--yes、退出码 0/1/2/3/4/5/6/64/130、flock 锁、pre-restore 备份、verify 未过回滚 | 主体已落地；验收与在役验证未执行 | T-16 验收逐项执行并回填 docs/15 §4.9 mcp-gw 行（docs/15:243-245 仍为目标态） | T-16（Batch1） | 部分闭合 |
| GAP-10 | 部署产物管理符合「不入库 + 登记册溯源」（AGENTS §3.6：产物不入库；`docs/规范/19-Key`统一管理规范） | `deploy/` 三件不入库（compose 拦截生效）；但 `deploy/mcp-gw.yaml` 生产配置无 registry 登记，溯源靠部署现场 | 生产配置溯源弱 | 生产配置元信息（host/stamp/快照名）入 `config/images-registry.yaml` 或部署台账（方式待需求方确认）【已拍板 2026-12-14 B-1：部署台账（registry 只管镜像）】 | T-19 或新登记 | 已拍板：部署台账（2026-12-14）；待执行 |
| GAP-11 | 方案文档与 docs/10.4 CI 改造清单状态一致（docs/10.4 §10 W7 C-701~C-705 全部待执行） | mcp-gw 文档族未引用 C-701~C-705 编号，CI 现状与改造设计脱节 | 文档间追溯缺引用 | 方案 docs/01/03 补 C-701~C-705 引用与执行状态栏 | T-19 或新登记 | 已执行（2026-12-15 T-19 域 C：docs/01 §5 新增 CI 通道行、docs/03 V6 行补挂 C-701~C-705 引用；执行归 T-07 Batch1） |
| GAP-12 | 密钥文件拦截出处记载准确（docs/19:334-335 记「solutions/mcp-gw/.gitignore」） | 实况为根 `.gitignore:92-95`（注释 :93 指明 deploy/** 覆盖 mcp-gw）；方案内无 .gitignore 文件（git ls-files 复核） | 出处记载勘误 | 回写 `docs/规范/19-Key统一管理规范.md`:334-335 与 `docs/16`:96-97 出处为根 .gitignore:92-95 | T-20（Batch1） | 待执行 |
| GAP-13 | 文档与实况一致（AGENTS §3.5 诚实性） | 原状：`AGENTS.md:44` 仓库地图引「mcp-suite 七层链」作现行示例——已改写（2026-12-15：§2.1 标注 mcp-suite 已退役，mcp-gw 取代） | 名册与退役走向脱节已消除 | 随 T-02 退役同步改写 AGENTS §2.1 名册 | T-02 联动 | 已执行（2026-12-15 方案三清理批改写） |
| GAP-14 | 验证记录表列状态与回填段一致（docs/03 §1 :15-18 表列 V6~V9 待执行 vs :47-49 回填段 V7/V8 全绿、:49 V6 以 run 49070676731(57b437b) 待回填） | 同左 | 表列与回填段时点差 | 统一刷新 docs/03 §1 状态列；V6 以 run 49070676731 回填后置 PASS | T-19 或新登记 | 已执行（2026-12-15 T-19 域 C：V6/V7/V8 表列刷新为 PASS（依据既有回填段与 run 49070676731）；V9 仍待执行（在役依赖，诚实口径）） |
| GAP-15 | verify 探针协议版本随规范演进（docs/15 §4 探针契约精神） | `tools/verify.py:82` protocolVersion 硬编码 "2024-11-05" | 版本漂移风险（备忘级） | 探针协议版本可配置化或随上游演进登记（非阻塞） | 新登记 | 备忘 |
| GAP-16 | 局域网边界保持（设计文档 §4.3：网关路由层无鉴权为边界内取舍） | Caddy 无鉴权中间件（render-config.py:113-139 无 basic_auth/forward_auth）；`docs/规范/19-Key`:141-142 | 公网化前置条件未登记 | 登记「公网化前置条件=补网关门禁+重大变更评审」于本文档（备案），不改实现 | —（边界备案） | 边界备案 |
| GAP-17 | 镜像构建通道决策：分层引擎（`common/layered-image-build/`）接入与否（docs/01:181 §13-K5、:352 E6；docs/10.5 关联） | 现状单文件多阶段直构，Dockerfile:2 不依赖旧镜像，registry 标直构无 layers.yaml（`config/images-registry.yaml`:206） | 决策未拍板（原 TBD-3 并入） | 需求方拍板接入/不接入；接入则按 docs/10.5 流程迁移【已拍板 2026-12-14 B-2：两者都接入——mcp-gw 与 magpie-gw 均入 common/layered-image-build 清单，推翻「mcp-gw 暂缓」推荐】 | 待需求方拍板（关联 T-04 域）；实施归实施计划-v2 Wave-IMG IMG-02 | 已拍板：两者都接入（2026-12-14 B-2）；已执行（2026-12-15 IMG-02：layered/ 双层 chain 接入，layered-schema.bats 7 例绿，commit 8b73173） |
| GAP-18 | mcp-hub→mcp-gw 消费登记配置面可用（设计文档 §6.4 被依赖方表） | magpie-gw 侧 mcp-hub 端点形态可参照（`solutions/magpie-gw/deploy-kit/installer/install.sh:168,:371`）；mcp-hub→mcp-gw 具体登记配置不入仓 | 原 TBD-1：登记面待勘查 | 勘查 mcp-hub 登记 mcp-gw 路由的配置形态与可维护性，结论回填设计文档 §6.4 | 新登记（勘查项） | 待勘查 |
| GAP-19 | DSH 直连 mcp-gw 配置面可用（设计文档 §6.4 被依赖方表） | DSH 运行环境 MCP 客户端配置不入仓 | 原 TBD-2：直连面待勘查 | 勘查 DSH 侧直连 `https://<宿主IP>:8888/mcp/<route>` 的配置形态，结论回填设计文档 §6.4 | 新登记（勘查项） | 待勘查 |
| GAP-20 | restore.bats 接入测试入口与 CI 门禁（docs/15 §4.10 还原验收必测面；设计文档 §7.1） | `tests/restore.bats:1-5` 独立入口；`run-tests.sh:13-16` 仅 py_compile+config-gov.bats；CI `mcp-gw-build.yml:55-58` 跑 run-tests.sh | 还原验收不受 CI 门禁保护 | run-tests.sh 追加 restore.bats；随 T-16 验收在役 3 用例转 PASS | T-16（Batch1） | 部分闭合（2026-12-15 T-19 域 C：run-tests.sh 已接入 restore.bats+backup-chain.bats，离线 35/35 绿；在役 3 用例转 PASS 待 T-16） |
| GAP-21 | T-16 验收闭环：dry-run 零变更留痕、退出码对照、restore.bats 8 项离线跑通、docs/15 §4.9 mcp-gw 行回填（docs/tasks/T-16 验收标准；docs/15:243-245） | 工作区未收口物：`tests/restore.bats` 未提交改动（M，+9/-3）、`tests/fixtures/restore-config.yaml`、`tests/fixtures/restore-json-check.py` 未跟踪（git status 2026-12-14）；在役 3 用例 skip（restore.bats:106-115） | 验收材料与结论未收口 | 收口工作区改动与 fixtures；执行 T-16 四项验收并回填 | T-16（Batch1，卡状态 pending） | 部分闭合（2026-12-15：fixtures 四件与 restore.bats 改动已收口入库（本链 commit）；T-16 四项验收与 docs/15 §4.9 回填仍待执行，归 T-16） |
| GAP-22 | 快照保留策略与无人值守定时快照（设计文档 §9.7 留待拍板项） | 快照链无保留份数/周期与清理机制（bk_push_file 仅同 sha 覆盖探测，backup-lib.sh:53-64）；无定时触发（仅部署④阶段提示 deploy-up.sh:113-117 或手动） | 备份保留与自动化缺位 | 需求方拍板保留份数/周期与是否补定时快照；拍板后补实现与文档【已拍板 2026-12-14 B-3：保留 5 份 + weekly patrol 定时快照】 | 待需求方拍板；实施归实施计划-v2 Wave-BK BK-03 | 已拍板：保留 5 份 + weekly patrol（2026-12-14 B-3）；待执行 |
| GAP-23 | CI 尾步镜像 GC 与保留参数一致（docs/20 §4.1-06：GC 已挂接且与 registry 登记一致） | mcp-gw-build.yml 全文无 GC 步（工作流止于 artifact 上传 :55-60）；registry 记 gc=无（config/images-registry.yaml:207） | 镜像累积无清理，清理能力缺位 | 按 docs/10.4 改造清单为工作流补 GC 尾步（registry cleanup 挂接，KEEP 口径参数化） | T-07/T-08（CI 改造域） | 待执行 |
| GAP-24 | buildx registry cache 与 artifact 规范（docs/20 §4.3-05、§13-K4） | build job 无 buildx cache-to/cache-from（mcp-gw-build.yml:39-43 直构推镜像）；artifact 命名缺 run 编号且无 retention-days 显式例外（:55-60） | 构建无层缓存复用；产物可追溯性与保留口径不合规范 | 改造清单补 buildx registry cache（layer-<层名>-<hash12>）与 artifact 命名/retention 规范 | T-07（CI 改造域） | 待执行 |

> 归属任务说明：T-01（__pycache__/.gitignore 修正，已完成）、T-02（mcp-suite 退役，Batch2）、T-07/T-08（CI 批）、T-12（公共库收敛，Batch2）、T-16（还原适配层验收，Batch1）、T-19（magpie/mcp-gw 整改，G-18/G-19，Batch3）、T-20（密钥治理，Batch1）；批次与串行链见 `docs/tasks/README.md`。「新登记」= 现任务域未覆盖，需在 docs/tasks 补登或在 T-19 扩围，登记动作待执行。

## 3 迁入的遗留问题逐条展开

### 3.1 LE → GAP 对照与展开（原设计文档 §11 LE-01~LE-17）

**GAP-01（原 LE-01）· 方案 docs 缺 04-变更记录**：现状无 `solutions/mcp-gw/docs/04-变更记录.md`（G-18，docs/16:312），方案级变更追溯依赖 git log 与本 GAP 文档。弥补：T-19 补 04 并回溯录入。状态：待执行。

**GAP-02（原 LE-02）· tools/ 未三分区**：现状平铺（G-19，docs/16:313），违反 AGENTS §2.2 分区规范。弥补：T-19 分区迁移 + 全量引用同步（docs/03、CI workflow、restore.sh、deploy-up.sh 内相对路径）。状态：待执行。

**GAP-03（原 LE-03）· mcp-suite 退役**：原 `solutions/mcp-suite/` 整目录在（docs/14:98,:116-119）、registry 双条目并存——已收口（2026-12-15 退役批：目录已删 16ea764、registry mcp-suite 条目已删 v1.0.2）。弥补：T-02 退役删目录 + registry/名册同步（联动 GAP-13）——已执行。状态：已执行（2026-12-15 退役批，mcp-gw 取代）。

**GAP-04（原 LE-04）· backup-lib.sh 为副本**：`tools/lib/backup-lib.sh` 自述为 magpie-gw 公共库副本（backup-lib.sh:1-12；docs/14:99），双源漂移。弥补：T-12 收敛至 `common/backup-lib.sh`（docs/13:169）。状态：待执行。

**GAP-05（原 LE-05）· config-lib.sh 为旧版副本**：缺 v20-P4.2k 修复（docs/14:100）。弥补：T-12 同步修复并收敛引用。状态：待执行。

**GAP-06（原 LE-06）· tools/__pycache__ 被跟踪**：v1.0 记录为遗留；**2026-12-14 复核已解除跟踪**（T-01 批，commit 16ea764），根 .gitignore:27-28 生效。状态：**已闭合**。

**GAP-07（原 LE-07）· CI 触发无白名单**：`mcp-gw-build.yml:8-10` 全分支触发（AN-01/C-701，docs/10:266）。弥补：T-07 落地 C-701。状态：待执行。

**GAP-08（原 LE-08）· CI 先推后测 + tag 非正式通道**：build 先 push（:39-43）后 test（:45-47）；tag `final-<时间戳>`（:30-31）（AN-02/C-702/C-703，docs/10:267）。弥补：T-07/T-08 落地改造。状态：待执行。

**GAP-09（原 LE-09）· 统一还原入口**：v1.0 时为「待实现」；**tools/restore.sh 已于 24a0088 入库**，L1~L4 + dry-run/json/锁/回滚齐备；剩余为验收闭环（并入 GAP-21）。状态：部分闭合。

**GAP-10（原 LE-10）· 生产配置无 registry 登记**：`deploy/mcp-gw.yaml` 不入库且无台账，溯源靠现场。弥补：登记方式待需求方确认（yaml 补登记或部署台账）。**已拍板（2026-12-14 B-1）：部署台账**（registry 只管镜像）。状态：已拍板（部署台账）；待执行。

**GAP-11（原 LE-11）· 文档族未引 CI 改造编号**：方案文档未引用 C-701~C-705（docs/10.4 §10 W7）。弥补：T-19 补引用与状态栏。状态：待执行。

**GAP-12（原 LE-12）· 密钥拦截出处记载勘误**：docs/19:334-335 与 docs/16:96-97 记「方案内 .gitignore」，实况根 `.gitignore:92-95`（方案内无该文件）。弥补：T-20 回写出处。状态：待执行。

**GAP-13（原 LE-13）· AGENTS 名册仍引 mcp-suite 七层链**：原 AGENTS.md:44（docs/01 关联段）作现行示例——已改写（2026-12-15 方案三清理批：§2.1 标注 mcp-suite 已退役，mcp-gw 取代）。状态：已执行。

**GAP-14（原 LE-14）· docs/03 表列与回填段时点差**：§1 表列 V6~V9 待执行（:15-18,:36）vs 回填段 V7/V8 全绿（:47-48）、V6 待以 run 49070676731（57b437b）回填（:49）。弥补：统一刷新表列。状态：待执行。

**GAP-15（原 LE-15）· verify protocolVersion 硬编码**：verify.py:82 "2024-11-05"，备忘级非阻塞。状态：备忘。

**GAP-16（原 LE-16）· 网关路由层无鉴权**：与设计边界（局域网面，设计文档 §4.3）一致，非违规；登记「公网化前置条件=补网关门禁+重大变更评审」备案（`docs/规范/19-Key`:141-142）。状态：边界备案。

**GAP-17（原 LE-17 + 原 TBD-3）· 分层构建引擎接入决策**：现状直构自治（Dockerfile:2；registry:206）；接入与否待需求方拍板（docs/01:181 §13-K5、:352 E6）。TBD-3 并入本条。**已拍板（2026-12-14 B-2）：两者都接入**——mcp-gw 与 magpie-gw 均入 common/layered-image-build 清单（实施见 docs/tasks/实施计划-v2-20261214.md Wave-IMG）。状态：已拍板（两者都接入）；待执行。

### 3.2 TBD → GAP 对照（原设计文档 §5.6/§6.6）

**GAP-18（原 TBD-1）· mcp-hub→mcp-gw 登记配置面待勘查**：消费证据链已有（install.sh:168,:371），具体登记配置不入仓，勘查后回填设计文档 §6.4。状态：待勘查。

**GAP-19（原 TBD-2）· DSH 直连配置面待勘查**：DSH 侧 MCP 客户端配置不入仓，勘查后回填设计文档 §6.4。状态：待勘查。

**原 TBD-3（分层引擎接入）→ 并入 GAP-17**，不再单列。

### 3.3 v1.1 复勘新增（GAP-20~GAP-22）

**GAP-20 · restore.bats 未入测试入口与 CI**：见 §2 表。弥补：T-16 接入 run-tests.sh 与门禁。状态：待执行。

**GAP-21 · T-16 验收与工作区收口**：restore.bats 未提交改动 + fixtures 未跟踪（git status 2026-12-14）；四项验收（dry-run 留痕/退出码对照/8 离线用例/docs/15 §4.9 回填）待执行（docs/15:243-245）。状态：待执行。

**GAP-22 · 快照保留策略与定时快照缺位**：见 §2 表；待需求方拍板（设计文档 §9.7 留白项）。**已拍板（2026-12-14 B-3）：保留 5 份 + weekly patrol 定时快照**（注：待确认清单 B-3 原引「GAP-REQ-002 GAP-22」为本条之误引，本文为快照条目正源）。状态：已拍板；待执行。

## 4 弥补路线

按 `docs/tasks/README.md` 批次与串行链对齐（T-01→T-02；T-07→T-08→T-09→T-10；T-11→T-12/T-13→T-14；T-05→T-06；T-09/T-10→T-17）：

| 批次 | 覆盖 GAP | 说明 |
|---|---|---|
| Batch1（治理执行，进行中） | GAP-06（已闭合）、GAP-09（部分闭合）、GAP-20、GAP-21 | T-01 已完成；T-16 验收闭环 + restore.bats 门禁接入为本方案当前最近待办 |
| Batch2（退役与收敛） | GAP-03、GAP-04、GAP-05、GAP-13 | T-02 mcp-suite 退役（含 registry/AGENTS 名册同步）；T-12 公共库收敛（docs/13/14 §副本清理） |
| Batch1 CI 域（T-07/T-08） | GAP-07、GAP-08、GAP-11（引用侧） | C-701/C-702/C-703 落地（docs/10.4 §10 W7；docs/10 AN-01/AN-02） |
| Batch3（方案整改） | GAP-01、GAP-02、GAP-10、GAP-11、GAP-14 | T-19（G-18/G-19 及扩围项）；docs/16 §10 相关条目（:312,:313,:96-97） |
| Batch1 密钥域（T-20） | GAP-12 | 出处勘误回写（docs/19:334-335、docs/16:96-97 → 根 .gitignore:92-95） |
| 已拍板转执行（2026-12-14） | GAP-10、GAP-17、GAP-22 | B-1 部署台账 / B-2 两者都接入 / B-3 保留 5 份+weekly patrol（拍板记录见 docs/tasks/待确认清单-20261214.md；实施排期见 docs/tasks/实施计划-v2-20261214.md） |
| 备忘/备案（无需拍板） | GAP-15、GAP-16 | 维持备忘与边界备案，不涉拍板（AGENTS §3.5 口径不变） |
| 待勘查 | GAP-18、GAP-19 | 勘查结论回填设计文档 §6.4 后本表关闭 |

与 docs/14/16 对齐关系：GAP-03/GAP-13 = docs/14 §6.2 退役走向（:116-119）；GAP-04/GAP-05 = docs/14 §副本清理（:99-100）与 docs/13 收敛走向（:169）；GAP-01/GAP-02 = docs/16 §10 G-18/G-19（:312-313）；GAP-12 = docs/16:96-97 与 docs/19:334-335 勘误；GAP-07/GAP-08 = docs/10.4 §10 W7（C-701~C-705）。

## 5 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：按需求方拆分规范自 `docs/需求/REQ-001-mcp-gw-设计文档.md` v1.0 §11 迁入 LE-01~LE-17（转 GAP-01~GAP-17）与 TBD-1~TBD-3（GAP-18/GAP-19，TBD-3 并入 GAP-17）；v1.1 复勘新增 GAP-20~GAP-22；GAP-06 复核闭合、GAP-09 部分闭合（tools/restore.sh 已入库）；建立差距总表、逐条展开与按 docs/tasks 批次的弥补路线。 |
| v1.1 | 2026-12-14 | zeek.zhao | 规范符合性判定新增：GAP-23（CI 无镜像 GC 尾步）、GAP-24（无 buildx registry cache/artifact 规范），总表 22→24 项；随 docs/需求/REQ-001-mcp-gw-设计文档.md v1.2「11 规范符合性」章产出 |
| v1.2 | 2026-12-14 | zeek.zhao | 需求方拍板回填（docs/tasks/待确认清单-20261214.md）：GAP-10 已拍板部署台账（B-1）、GAP-17 已拍板两者都接入（B-2，推翻 mcp-gw 暂缓推荐）、GAP-22 已拍板保留 5 份+weekly patrol（B-3，并备案清单误引「GAP-REQ-002 GAP-22」之勘误）；状态列待确认→已拍板（待执行），取证正文未动 |
| v1.3 | 2026-12-15 | zeek.zhao | 方案三工程清理批：GAP-03/GAP-13 总表行与详情段状态收敛为已执行（2026-12-15 退役批：mcp-suite 目录删除 16ea764、registry 条目删除 v1.0.2、AGENTS §2.1 名册改写，mcp-gw 取代）；其余 mcp-suite 提及为历史批次登记（保留） |
