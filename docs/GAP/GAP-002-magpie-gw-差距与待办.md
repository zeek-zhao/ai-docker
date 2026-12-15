# GAP-REQ-002 · magpie-gw 差距与待办
> v23 路径注记（2026-12-15）：本件为历史勘查/登记文档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）；未改写的简写引用以行文语境为准。

> 来源：原 docs/GAP-REQ-002-magpie-gw-差距与待办.md（v22 整改阶段一迁移并更名，2026-12-15）

| 项目 | 值 |
| --- | --- |
| 文档编号 | GAP-REQ-002 |
| 版本 | v1.2 |
| 日期 | 2026-12-14 |
| 编写 | zeek.zhao |
| 配套 | `docs/需求/REQ-002-magpie-gw-设计文档.md` v1.1（六要素拆分后，本文为差距/待办唯一正源） |
| 状态口径 | 「待执行」= 未发生；「进行中」= 有在途任务卡承接；「已固化/已消解」= 已发生事实（保留取证） |

## 1 范围

本文记录 REQ-002（magpie-gw）设计要求与现状的差距、迁入自原设计文档 §10 的全部遗留问题，以及弥补动作、归属任务与状态。范围仅限 magpie-gw 方案（`solutions/magpie-gw/`）及其部署/备份链路；跨方案共享库事项仅在归属任务中引用（docs/规范/14、docs/规范/16）。

## 2 差距总表

| 编号 | 设计要求（出处） | 现状（file:line） | 差距 | 弥补动作 | 归属任务 | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| G-14 | 测试统一经 `tests/run-tests.sh` 入口注入 ROOT（AGENTS.md「测试随方案目录」红线） | render.bats:5、live.bats:6、patch.bats:6、compose.bats:5、tailscale.bats:6 等 5+1 处依赖 `BATS_TEST_FILENAME` 推断路径 | 违反入口注入红线；样板已存在（mcp-gw run-tests.sh:9-11） | 改造为入口注入 ROOT，随 run-tests.sh 统一 | T-19（联动 T-11） | 已执行（2026-12-15 T-19 域 C） | 待执行 |
| G-15 | tools 按 runtime/build/ops 三分区；verify 脚本统一口径（docs/规范/16:309） | tools/ 十件平铺；verify-gw.sh 命名与 verify 口径并存 | 分区不完整 + 命名口径不一致 | 迁移分区 + verify-gw.sh 更名或加映射 | T-19 | 已执行（2026-12-15 T-19 域 C） |
| G-16 | 方案内 docs 编号化（01-方案总览/04-变更记录），散页归位或 archive（docs/规范/16:310） | docs/ 下 access-and-keys.md、mcp-and-models.md、upgrade-strategy.md、backup-optimization-plan.md 等散页并存 | 无编号骨架、无变更记录页 | 编号化骨架 + 散页归位/存档 | T-19 | 已执行（2026-12-15 T-19 域 C，散页归位排引用面批次） |
| G-17 | deploy/ 与 deploy-kit/ 部署口径收敛，README 固定唯一形态（docs/规范/16:311） | deploy-up.sh 在 deploy/ 下，deploy-kit/ 并存 | 两处部署口径并存 | 声明唯一形态与 deploy-up.sh 位置映射（README 注记） | T-04 回填后落地 | 进行中（注记已落，收敛挂 K-1/D-2 拍板） |
| K-1 | 方案级 deploy-kit 与全仓唯一编排 kit 收敛拍板 | 已随 devbox-stack 移除关闭（docs/规范/18）；D-2 批示留痕待补签（docs/规范/16:324） | 仅差需求方批示回填 | 需求方补签 D-2 并回填 | T-04 | 待执行（拍板已关闭，回填待执行） |
| K-3 | 是否纳入 layered-image-build 分层引擎清单（docs/规范/16:326） | magpie-gw 现自行构建（magpie/Dockerfile 单镜像链）【已拍板 2026-12-14 B-2：两者都接入——mcp-gw 与 magpie-gw 均入 common/layered-image-build 清单，推翻「mcp-gw 暂缓」推荐】 | 未拍板→已拍板 | 按 docs/规范/16 §8.3 议题拍板（已拍板，实施归实施计划-v2 Wave-IMG IMG-02） | 需求方 | 已拍板：两者都接入（2026-12-14 B-2）；待执行 |
| D-1 | deploy-up.sh 模板化（薄壳化）迁移排最后：mcp-gw → devbox-ssh → magpie-gw（docs/规范/14:164、:177） | deploy-up.sh 428 行 v3 全量逻辑在方案内 | 未模板化 | ERR trap/SKIP_UP 上移骨架后薄壳化 | T-13（T-12 先行） | 待执行 |
| D-2 | backup-lib 多候选探测链回流（BK_GIT_FALLBACK=1、token 参数化）须保证本方案行为不变（docs/规范/14:154-156） | make-backup.sh/fetch-config.sh 为 backup-lib 参照实现（三级探测正源，tools/ 两文件） | 回流改造未启动 | 按文档顺序接入回流 | T-13 范畴 | 待执行 |
| D-3 | common/config-lib.sh 正源维护，方案不得私拷副本（docs/规范/14 警示） | 方案经三级定位引用正源（quality-check.sh:10-14 等） | 无私拷（合规），风险=副本漂移回潮 | 维持引用正源；复查脚本边界 | T-13 | 已消解（持续约束） |
| D-4 | docs/规范/15 引用先行、落地随 T-16 | docs/规范/15 已入库且 git 干净（2026-12-14 复核）；restore.sh 595 行已新增 | 「尚未入库」表述过时，落地进行中 | 随 T-16 验收收尾 | T-16 | 进行中 |
| P-1 | pi CLI 的 MCP 深测扩展（原 R4） | issues/README.md:51 登记，低优先级 | 未启动 | 保留池化，按优先级排期 | 待办池 | 待执行（低优） |
| P-2 | GHCR 包权限治理：dvbox-ssh 旧包名软删除占用 | issues/README.md:52 登记 | 权限治理未完成 | 治理包权限/清旧包名 | 待办池 | 待执行 |
| O-1 | model 模式实测全绿依赖上游免费额度 | 8 个 `*-free` 简名通道 2026-12-10 额度耗尽（README.md:107-110） | 额度恢复前 model 模式为 [LIMIT] | 待上游额度恢复，以 `test-models.sh` 实测为准 | 运行观察 | 待执行（外部依赖） |
| O-2 | 备份链首推成功 | develop/devbox/local/scripts/backup-deploy-values.sh 首推必跳过；magpie-gw 备份按手工约定推私有仓（README.md:107-110） | 首推通道未打通 | 按手工约定执行首推并记录 | 运维 | 待执行 |
| E-1 | 部署态模板与新 schema 一致（设计文档 8.2） | deploy/*.example 仍旧 STATE 代 schema（含 meta.debug_lan_ports 等）；deploy-up 对新键优先、旧键回落双读 | 模板代差 | 对齐模板至 cfg_resolve schema | 文档/配置组 | 已实施（2026-12-15 T-19 域 C：deploy/config.yaml.example 新 schema） |
| E-2 | compose 注释与 Caddyfile 端口口径一致（设计文档 5.3） | docker-compose.yml:7「宿主 80/443，80 仅提示页」 vs caddy/Caddyfile:7「:80 提示页已下线（复查⑦）」 | 注释漂移 | 同步 compose:7 注释 | 文档/配置组 | 已实施（2026-12-15 T-19 域 C） |
| E-3 | 文档示例与现网分离 | README.md:84 示例 IP 110.242.68.66 与现网出网口不同 | 属示例值（记录保留） | 无需动作；新文档一律用「<出网口 LAN IP>」 | — | 已固化（记录） |
| E-4 | 历史口径标注失效边界 | docs/upgrade-strategy.md 上半部仍含 gh 叠加镜像旧口径未标失效（gw 一体镜像已下线）；「升级三不原则」补遗仍有效 | 未标失效边界 | 标注旧口径失效边界 | T-19/G-16 顺带 | 已实施（2026-12-15 T-19 域 C：upgrade-strategy.md 失效边界标注框） |
| E-5 | TS 入口口径统一 :443 | verify-gw.sh:36-41 已固化踩坑注释（:8000 打 TS IP 落兜底 200 空响应致误判，2026-12-12 实测） | 无 | 无需动作 | — | 已固化 |
| E-6 | panel 验收边界明确 | verify-gw.sh:94-105 已固化（cookie 会话型 curl 无法完整模拟；真实渲染归浏览器） | 无 | 无需动作 | — | 已固化 |
| E-7 | 控制台托管自启与宿主懒启动冲突处理 | 入口脚本 :185-223 已固化修复（glue 自启占锁致宿主拒绝问题的处理） | 无 | 无需动作 | — | 已固化 |
| E-8 | 备份快照纵深防护 | make-backup.sh 快照自包含含 gh_token（:181，v20-P4② 拍板）；敏感集中；推送前占位符化检查（:76-78）+空凭据拒绝为现有防线 | 纵深防护（分段加密等）未评估 | 评估并拍板纵深防护方案 | 需求方/运维 | 待执行（评估） |
| E-9 | token 回退链文案与实链一致 | fetch-config.sh:9、make-backup.sh:53 头注仍列 deploy/gw-deploy.env、backup.token 文案，漏 `cfg_get deploy.gh_token` 主链（实链 docs/规范/14:146） | 文案漂移 | 同步两处头注文案 | 文档/配置组 | 已实施（2026-12-15 T-19 域 C：两处头注补 cfg_get deploy.gh_token 主链） |
| E-10 | 单一 config.yaml 口径全链一致（v20-P2/P4⑥） | README.md:44-47「物理两份 remote-config/local-config」表、verify-gw.sh:5、redeploy-gw.sh:112 输出文案、restore.sh:24 链尾仍带旧口径；fetch-config.sh:25 已直落 config.yaml | 口径漂移群 | 统一四处表述为一份化口径 | 文档/配置组 | 已实施（2026-12-15 T-19 域 C：README/verify/redeploy/restore 四处统一） |
| E-11 | 还原链与一份化口径对齐（docs/规范/15 §4） | redeploy-gw.sh:19/:36/:146-148 仍读旧态部署态文件与 deploy/.env；restore.sh:26-28 注记兼容现状 | 旧态输入残留 | restore.sh 落库验收时一并收口 | T-16 | 进行中 |
| E-12 | make-backup 版本标注一致 | make-backup.sh:3 头注标 v4、:135 生成横幅标 v5（服务清单式+deploy 段） | 内部标注不一致 | 统一为 v5 表述 | 文档/配置组 | 已实施（2026-12-15 T-19 域 C：头注 v5 与横幅一致） |
| E-13 | usage 主 Key env 命名记载一致 | docs/规范/19 记载名 `MAGPIE_GW_USAGE_KEY` 在现役脚本 0 命中（docker-compose.yml:62、deploy/deploy-up.sh:186、入口脚本 :225 实名本会话环境脱敏不可誊抄）；docs/规范/19 命中 2 处 | 记载名与现役实名待核对 | 在役核对 compose:62 实名并回填 docs/规范/19 与本文 | 文档/配置组 | 已核对回填（2026-12-15 T-19 域 C：docs/规范/19 括注——kit values 名≠magpie env 名，cfg 键=credentials.gateway_key_usage） |
| E-14 | kit 包名与 tag 正式通道（docs/规范/20 §4.1-02/-03；红不入库 §4.3-03） | kit 包名 magpie-gw-deploy-kit 违 <方案名>-kit（registry:160-162）；latest+run_number 非正式通道（magpie-gw-build.yml:141-148；registry:163-164）；deploy-kit-image job 无 needs 无条件 push:true（含 PR），先推无测（:129-148） | kit 命名不合规范；红不入库违例（PR 写 registry） | CI 改造：kit 包名更名＋push 挂 needs 测试门＋tag 通道收敛 stable（随 docs/规范/10.4 批次） | T-07/T-08（CI 改造域） | 待执行 |
| E-15 | CI GC 尾步与 buildx cache/artifact 规范（docs/规范/20 §4.1-06、§4.3-05） | magpie-gw-build.yml 全文无 GC 步（止于 :112-120 load:true 与 :129-148 push）；无 buildx cache；artifact 无 retention 显式（registry 记 gc=无 ：170-172） | 镜像累积无清理；构建无层缓存复用 | 按 docs/规范/10.4 改造清单补 GC 尾步＋buildx registry cache＋artifact 规范 | T-07（CI 改造域） | 待执行 |

> 状态汇总：待执行 19 项（G-14~G-17、K-1 回填、P-1、P-2、O-1、O-2、E-1/E-2/E-4/E-8/E-9/E-10/E-12/E-13/E-14/E-15）、待确认 0 项（K-3 已拍板转待执行）、进行中 2 项（D-4/E-11 → T-16）、已固化/已消解 4 项（D-3、E-3、E-5、E-6、E-7——记录性保留）。

## 3 迁入遗留问题展开

### 3.1 规范整改（原设计文档 §10.1，docs/规范/16:308-311）

- **G-14**：5+1 个 bats 文件依赖 `BATS_TEST_FILENAME` 推断路径，违反「测试统一入口注入 ROOT」红线（AGENTS.md「测试随方案目录」）。改造样板已在 mcp-gw（run-tests.sh:9-11 ROOT 注入）。随 T-19 批次处理，CI 侧由 T-11 固化 run-tests.sh 强制入口。
- **G-15**：tools/ 现十件平铺（verify-gw/quality-check/make-backup/fetch-config/validate-backup-config/redeploy-gw/restore/gen-help/test-mcp/test-models + build/ + tailscale/），未按 runtime/build/ops 三分区；verify-gw.sh 与 verify 口径需更名或映射统一。
- **G-16**：方案内 docs 为散页（access-and-keys/mcp-and-models/upgrade-strategy/backup-optimization-plan/过程记录），缺 `01-方案总览`、`04-变更记录` 编号骨架，按 AGENTS.md §4 编号规范整改，散页归位或移 archive。
- **G-17**：deploy/（deploy-up.sh）与 deploy-kit/ 两处部署口径并存；README 固定唯一形态后，deploy-up.sh 位置以注记映射声明（结构迁移或注释指引，待 T-04 拍板回填后落地）。

### 3.2 待确认（原 §10.2）

- **K-1**：方案级 deploy-kit 与全仓唯一编排 kit 的收敛——已随 devbox-stack 移除关闭（docs/规范/18），保守默认留痕 D-2 待需求方补签（docs/规范/16:324）。
- **K-3**：magpie-gw 是否纳入 layered-image-build 分层引擎清单（docs/规范/16:326，现自行构建单镜像链）；议题在 docs/规范/16 §8.3。**已拍板（2026-12-14 B-2）：两者都接入**——mcp-gw 与 magpie-gw 均入 common/layered-image-build 清单（实施排期见 docs/tasks/实施计划-v2-20261214.md Wave-IMG）。状态：已拍板；待执行。

### 3.3 模板化与共享库债务（原 §10.3，docs/规范/14）

- deploy-up.sh（428 行 v3）为部署壳模板化清单最后一站（顺序 mcp-gw → devbox-ssh → magpie-gw；ERR trap、SKIP_UP 上移进骨架后薄壳化）——D-1。
- 备份链路 tools/{make-backup,fetch-config}.sh 为 backup-lib 参照实现（`../common` → `../../common` → `/kit/common` 三级探测定位正源）；增强回流（BK_GIT_FALLBACK=1 读链路、token 参数化、mcp-gw 切换）启动时须保证本方案行为不变——D-2。
- common/config-lib.sh 为正源（其余方案副本为旧版的反向警示）：本方案维持引用正源、禁止私拷——D-3（已消解，持续约束）。
- docs/规范/15 引用先行已落地（文件入库）——D-4（进行中，随 T-16 验收）。

### 3.4 待办池（原 §10.4，issues/archive/20261210-phase1 + issues/README.md）

- **P-1**：pi CLI 的 MCP 深测扩展（issues/README.md:51，低优先级，池化）。
- **P-2**：GHCR 包权限治理，dvbox-ssh 旧包名软删除占用（issues/README.md:52）。

### 3.5 运行问题（原 §10.5，README.md:107-110）

- **O-1**：8 个 `*-free` 简名通道 2026-12-10 上游免费额度耗尽；恢复前 verify-gw model 模式按 [LIMIT] 记录不计 FAIL，恢复以 `tools/test-models.sh` 实测为准。
- **O-2**：develop/devbox/local/scripts/backup-deploy-values.sh 首推必跳过；magpie-gw 备份按手工约定推私有仓，首推动作待执行并记录。

### 3.6 勘查发现（原 §10.6 + 2026-12-14 复勘新增）

- **E-1**（部署态模板代差）：deploy/*.example 仍旧 STATE 代 schema（meta.debug_lan_ports 等）；deploy-up.sh 对新键优先、旧键回落双读兼容。动作=模板对齐 cfg_resolve schema。待执行。
- **E-2**（注释漂移）：docker-compose.yml:7 与 caddy/Caddyfile:7 端口口径注释不一致（见总表）。待执行（一行改动）。
- **E-3**（示例 IP）：README.md:84 示例 IP 与现网出网口不同，属示例值；后续文档一律泛化「<出网口 LAN IP>」。已固化（记录）。
- **E-4**（旧口径失效边界）：docs/upgrade-strategy.md 上半部未标注 gh 叠加镜像旧口径失效（gw 一体镜像已下线）；「升级三不原则」补遗仍有效。待执行（标注）。
- **E-5**（TS 入口口径踩坑固化）：verify-gw.sh:36-41 注释固化「:8000 打 TS IP → Caddy 无匹配兜底 200 空响应误判」（2026-12-12 实测），TS 入口口径统一 :443。已固化。
- **E-6**（panel 验收边界固化）：verify-gw.sh:94-105 固化 cookie 会话型 curl 无法完整模拟、仅验 303/<5xx，真实渲染归浏览器。已固化。
- **E-7**（控制台托管冲突修复固化）：入口脚本 :185-223 固化 glue 自启占锁致宿主拒绝问题的处理（MAGPIE_CONSOLE_AUTO 托管与宿主懒启动的协调）。已固化。
- **E-8**（快照纵深防护待评估）：快照自包含含 gh_token（v20-P4② 拍板）带来敏感集中与换机恢复单点；现有防线=空凭据拒绝渲染（make-backup.sh:76-78）+ 推送前占位符化检查。纵深防护待评估拍板。待执行（评估）。
- **E-9**（token 链文案漂移）：fetch-config.sh:9、make-backup.sh:53 头注文案与 docs/规范/14:146 实链不一致（漏 `cfg_get deploy.gh_token` 主链、仍列退役文件）。待执行（文案同步）。
- **E-10**（一份化口径漂移群）：README.md:44-47、verify-gw.sh:5、redeploy-gw.sh:112、restore.sh:24 四处旧口径 vs fetch-config.sh:25 直落 config.yaml 的新口径。待执行（统一表述）。
- **E-11**（旧态输入残留）：redeploy-gw.sh:19/:36/:146-148 与 restore.sh:26-28 注记；T-16 在途承接。进行中。
- **E-12**（版本标注不一致）：make-backup.sh:3 头注 v4 vs :135 横幅 v5，以 v5（服务清单式+deploy 段）为准统一。待执行。
- **E-13**（usage 主 Key env 命名核对）：docs/规范/19 记载名 `MAGPIE_GW_USAGE_KEY` 在现役脚本 0 命中（compose:62/deploy-up.sh:186/入口 :225 实名在勘查会话环境脱敏无法誊抄）；需在役核对实名并回填 docs/规范/19。待执行（核对）。

## 4 弥补路线

### 4.1 归属任务映射（对齐 docs/tasks）

| 任务 | 承接条目 | 要点 |
| --- | --- | --- |
| T-19（Batch 3） | G-14~G-17（mcp-gw G-18/G-19 同批） | docs/规范/16 整改；样板 mcp-gw run-tests.sh:9-11 ROOT 注入 |
| T-11 | G-14（CI 侧） | CI-2 固化 setup-bats 与 run-tests.sh 强制入口 |
| T-04 | K-1/D-2 拍板回填；G-17 落地前提 | 需求方补签 D-2 后 G-17 才动结构 |
| T-12 | G-15/G-16 前置排序 | 与 T-19/T-13 联动排期 |
| T-13（Batch 2） | D-1、D-2、E-10/E-9 顺带 | 部署壳模板化（deploy-lib 四函数 + DU_* 钩子；docs/规范/14 P3、docs/规范/13.3 KIT-1/3/4）；magpie-gw 428 行排最后 |
| T-16 | D-4、E-11 | restore.sh/restore.bats/mini.bats 落库验收 + docs/规范/15 §4.9 回填 |
| 需求方 | E-8 评估、O-1 外部依赖（K-3 已拍板 2026-12-14） | 拍板与外部额度 |
| 文档/配置组（零结构改动） | E-1、E-2、E-4、E-9、E-10、E-12、E-13 | 文案/注释/模板对齐，可即办 |
| 待办池 | P-1、P-2、O-2 | 低优/运维手工约定 |

### 4.2 与规划文档对齐

- docs/规范/16（风险与遗留登记册，v1.2）：G/K 系列正源，本文与其条目一一对应；回填动作后双端同步修订历史。
- docs/规范/14（共享库与备份链路）：D 系列、token 实链（:146）、模板化顺序（:164、:177）正源。
- docs/规范/15（通用一键还原设计规范）：restore 契约 L1~L4 与 §4.9 回填口径。
- docs/规范/19（19-Key统一管理规范.md）：凭证登记册正源；E-13 回填对象。

### 4.3 建议顺序

1. 即办（零结构改动）：E-2、E-9、E-10、E-12、E-13（核对+回填）、E-1、E-4。
2. 批次整改：T-19 批次（G-14~G-17，联动 T-11），样板先行。
3. 在途收口：T-16（D-4、E-11，restore 链验收 + docs/规范/15 §4.9）。
4. 拍板后动结构：T-04 回填（K-1）→ G-17；K-3 已拍板（2026-12-14 两者都接入）→ 实施计划-v2 Wave-IMG；E-8 评估。
5. 排期尾部：T-13 模板化薄壳化（D-1、D-2，T-12 先行）。
6. 池化/外部：P-1、P-2、O-1、O-2。

## 5 修订历史

| 版本 | 日期 | 作者 | 变更 |
| --- | --- | --- | --- |
| v1.0 | 2026-12-14 | zeek.zhao | 初版：承接设计文档 v1.1 拆分，迁入原 §10 全部遗留问题（G-14~G-17、K-1/K-3、D-1~D-4、P-1/P-2、O-1/O-2、E-1~E-8），复勘新增 E-9~E-13；建差距总表与弥补路线 |
| v1.1 | 2026-12-14 | zeek.zhao | 规范符合性判定新增：E-14（kit 包名/latest-run_number 非正式通道/push:true 无 needs 红不入库违例）、E-15（无 GC 尾步/buildx cache/artifact 规范），总表 13→15 项；随 docs/需求/REQ-002-magpie-gw-设计文档.md v1.2「10 规范符合性」章产出 |
| v1.2 | 2026-12-14 | zeek.zhao | 需求方拍板回填（docs/tasks/待确认清单-20261214.md B-2）：K-3 已拍板两者都接入（mcp-gw 与 magpie-gw 均入 common/layered-image-build 清单，推翻「mcp-gw 暂缓」推荐），状态列待确认→已拍板（待执行）；附勘误备案：待确认清单 B-3 曾引「本文档 GAP-22」，本文档无该编号，快照条目正源为 GAP-REQ-001 GAP-22；取证正文未动 |
