# GAP-REQ-003 · devbox-ssh 差距与待办
> v23 路径注记（2026-12-15）：本件为历史勘查/登记文档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）；未改写的简写引用以行文语境为准。

> 来源：原 docs/GAP-REQ-003-devbox-ssh-差距与待办.md（v22 整改阶段一迁移并更名，2026-12-15）

> **版本**：v1.2 · **日期**：2026-12-14 · **作者**：zeek.zhao · **状态**：v1.2（2026-12-14 需求方拍板回填：GAP-03/04/09/18/19/25 状态更新，取证正文未动）
> **配套文档**：`docs/REQ-003-devbox-ssh-设计文档.md` v1.1（本文「设计要求」列的条款号均指向该文档）
> **取证口径**：现状一律附 `file:line`（相对 `solutions/devbox-ssh/`，另注明者除外）；未获需求方拍板事项标「待确认」，未执行事项标「待执行」；真实密钥零出现。

---

## 1 范围

本文档登记 devbox-ssh 方案（REQ-003）**设计要求与仓库现状之间的差距**及**弥补待办**，承接设计文档 v1.0「工程遗留问题」章的全部内容（docs/规范/16 G 项、docs/规范/14 D 项、docs/规范/18/19/15 衔接项、v1.0 §11.6 十一项勘查发现）并展开。弥补动作只做登记与路线排布，**本文不含任何代码实现**；实现归属 docs/tasks/ 对应任务。

不在范围：其他方案（REQ-001/002/004/005）的内部差距（跨方案接口项只在本方案侧登记）。

## 2 差距总表

状态口径：全部为**待执行**（需先拍板的标**待确认**）；任何项在实现落地并验证前不得改为「已完成」。

| 编号 | 设计要求（设计文档出处） | 现状（file:line） | 差距 | 弥补动作 | 归属任务 | 状态 |
|---|---|---|---|---|---|---|
| GAP-01 | 方案目录应有 build/ 分区（docs/规范/16 G-01） | scripts/build.sh:17-36 薄入口 + layered/ 分层声明 | 无独立构建分区 | 按 docs/规范/16 G-01 整改方案归位 | T-18 | 待执行 |
| GAP-02 | 部署入口应收敛为拍板形态：生产=develop/devbox/local + deploy-up.sh，kit 仅分发形态（§8.2、docs/规范/18） | deploy/oneclick.sh + deploy-kit/ + deploy-up.sh 三入口并存；kit 与部署壳曾共用 compose 项目名/容器名致生产整组停旧建新（docs/规范/18:63 引过程记录:139 事故源） | 入口多形态、事故源未消除 | 按拍板形态收敛并记录事故源处置结论 | T-13/T-18 | 待执行 |
| GAP-03 | 方案文档族应具备总览性文档（v1.0 §2 曾误引「docs/01-方案总览.md」——该名目不存在；根 docs/规范/01 为镜像管理规范） | v1.1 已改引方案内 docs/00-v21方案书.md（§2） | 方案是否需要独立总览文档未拍板 | 需求方确认后补建或维持现状引用【已拍板 2026-12-14 B-4：维持现状（引用方案内 00-v21方案书.md，不另建独立总览）】 | T-18（实施计划-v2 域 A） | 已拍板：维持现状（2026-12-14 B-4）；待执行 |
| GAP-04 | 镜像名应统一（docs/规范/16 G-24 族） | 三形态并存：layered/config/layers.yaml:11（devbox）/ .github/workflows/devbox-ssh-build.yml:21（devbox-ssh）/ README.md:22,32 + deploy/oneclick.sh:13（devbox:v21）；与下游 wait-digest 名址差同源（docs/规范/18 C-303） | 名称不统一致 CI/部署面名址差 | 需求方拍板统一名后批量改写【已拍板 2026-12-14 B-5：统一 devbox-ssh（批量改写 + wait-digest 名址同步）】 | T-18（实施计划-v2 Wave-IMG IMG-01） | 已拍板：统一 devbox-ssh（2026-12-14 B-5）；待执行 |
| GAP-05 | layered/README 应与 layers.yaml 一致（§6.1） | layered/README.md 描述四层链旧稿，实况 chain=[app] 单层（layers.yaml:11-12） | 文档漂移 | 刷新 README 对齐 layers.yaml | T-18 | 待执行 |
| GAP-06 | HomePage VPN 卡片应可达（§6.5） | tools/runtime/gen-homepage-yaml.sh:44-48 href 指向 ${BASE}/vpn-sub/，Caddyfile 路由表（10-base.sh 内嵌 :11-61）无该路由 → 点击 404 | 路由缺口 | 补 Caddy /vpn-sub/ 路由或改卡片为「容器内文件交付」语义（二选一待实现任务拍板） | T-18 | 待执行 |
| GAP-07 | TS 渲染目标应随 REQ-005 归位（§4.4 拍板） | config/manifest.yaml:65-86、config/values.default.yaml:27-32 残留 Tailscale 渲染目标 | 纯化边界未闭环 | 随 REQ-005 归位删除/迁移 | REQ-005 承接任务 | 待确认 |
| GAP-08 | 仓库不得存游离真实配置（§9.5；docs/规范/14 D5） | 仓库根 devbox-ssh-v21/config.yaml（861B，2026-12-13，含真实凭证，本文不复述值） | 游离件含敏感数据 | 备份链确认（config-push+config-fetch 回读 sha256 双向比对一致）后 git rm -r 并随删空目录，证据记 docs/规范/14 修订历史 | T-01 | 待执行 |
| GAP-09 | bk_* 应以 common 正源为唯一实现（docs/规范/13.1 §8 下沉清单；docs/规范/14 D2/D3） | lib/backup-lib.sh 为分叉副本（含 v21-M6 git 链路、local-snapshot 失败语义、devbox-v21@local 固定提交身份，docs/规范/13.1 附录 A）；lib/config-lib.sh 为旧版副本（缺 v20-P4.2k 修复，docs/规范/14:69） | 双副本漂移 | BK-1/BK-2 下沉 + 副本-2 和解；git 通道是否上游化待拍板【已拍板 2026-12-14 B-6：上游化——backup-lib 加 --git 模式开关，v21 改调 common，消除分叉副本】 | T-12（实施计划-v2 Wave-BK BK-04） | 待执行（git 通道已拍板：上游化，2026-12-14 B-6） |
| GAP-10 | runtime 工具应随 v21 适配（§5.4） | tools/runtime/redeploy-clean.sh:8-12 头注释仍指向已退役 solutions/devbox 与 gw-deploy.env | 适配缺失 | 随 v21 适配或声明退役 | T-18 | 待执行 |
| GAP-11 | 纯化边界：方案内不得残留 Magpie/DSH/TS 渲染与文案（§4.3） | deploy-up.sh:20-21,24-31,48,51-56,60,73-81 残留 MAGPIE_*/TS_*/ts serve 钩子；10-base.sh:267 日志文案「启动 DSH/Magpie」 | 遗留段未清理 | 清理遗留渲染段与文案 | T-18 | 待执行 |
| GAP-12 | 环境样例应与 v21 键位一致（§8.2 compose 契约） | .env.example:9-10,27-29,35,38,47-61 为 v20 旧键（WEB_PORT=8080/SSH_PORT=2222/ENABLE_DSH/ENABLE_MAGPIE/ENABLE_TAILSCALE/MAGPIE_*/MAGPIE_BACKUP_* 等）；tools/ops/env-check.sh:27 同旧键口径 | 样例误导部署 | 刷新为 v21 键位（WEB_PORT 8443/SSH_PUBLISH/CONFIG_*）或退役 env-check.sh | T-18 | 待执行 |
| GAP-13 | web 端口默认应统一 8443（§4.3 拍板 D4） | 10-base.sh:9 裸跑兜底默认 WEB_PORT:-8000，与配置默认 8443（config.example.yaml:9）不一致 | 双默认值并存 | 统一兜底默认并复验 | T-18 | 待执行 |
| GAP-14 | 方案文档族应与 v21 实况一致（§1 范围） | docs/04-变更记录.md 末行停 v6.5；docs/01-功能全景矩阵.md FM-001 为 v20 全案（含 DSH/Magpie/TS 行）；docs/03-风险登记.md RK-001 v1.9 R4 auth-gate「待验证」与无统一会话门实况冲突；docs/00-v21方案书.md §4「bats 三套」vs 实况单文件 v21.bats+restore.bats | 文档族漂移 | 逐份刷新并在修订历史记录 | T-18 | 待执行 |
| GAP-15 | CI 测试门应覆盖方案全部 bats（§7.2） | .github/workflows/devbox-ssh-build.yml:40-44 仅对 tests/v21.bats 计数（≥3），restore.bats 未纳入 | 门禁覆盖不全 | 计数门扩为 tests 目录全集 | T-18 | 待执行 |
| GAP-16 | restore 在役验证与规范回填（§7.5、§9.7；docs/规范/15 §4.9/§4.10） | tests/restore.bats 8 活 + 6 skip（待在役验证：:86,:89,:92,:95,:98,:101）；docs/规范/15 §4.9 适配矩阵 devbox-ssh 行仍标「restore.sh 待补、锁与执行宿主待勘查」未回填（restore.sh 已落盘 689 行） | 在役证据缺失、规范行滞后 | 在役环境跑通 6 例 + 回填 docs/规范/15 §4.9 行 | T-16 | 待执行 |
| GAP-17 | 部署壳模板化薄壳化（docs/规范/14 §8、docs/规范/18:93） | deploy-up.sh/deploy-kit 仍为方案特化实现 | 三方案部署壳未统一 | 按既定顺序 mcp-gw→devbox-ssh→magpie-gw 模板化 | T-13 | 待执行 |
| GAP-18 | 密钥应具备轮换周期（docs/规范/19） | 行 11（dev 密码）/14（SSH 三算法密钥对）/15（GH_TOKEN 拆分）/16-18（TS/DSH session）/19-20（vpn.uuid/sharecode）/GIT_PUSH_CRED（:160）/CONFIG_REPO 三元组（:176）均已登记，轮换周期多处「[待补充]」 | 周期未定 | 需求方拍板周期后回填【已拍板 2026-12-14 B-7：三档制——SSH/密码类 90d、API key 类（GH/TS）180d、会话类随登出轮换；docs/规范/19 v1.1 已回填】 | T-20（实施计划-v2 Wave-KEY） | 已拍板：三档制（2026-12-14 B-7）；待执行 |
| GAP-19 | 简报口径应与实况对账（§4.3、§7.1、§8.3 备案） | 五项差异：①「tests 119 用例」无出处 ②「T-19 域」实况 devbox 系归属 T-18（docs/tasks/README.md:37-38）③「面板 8000」实况 8443（D4）④「init --from-backup」实况为 --backup-repo 旗标族 + compose CONFIG_FROM_BACKUP 语义 ⑤「95-config-sync 段」不存在 | 口径错位 | 需求方逐项确认后关闭备案【已拍板 2026-12-14 B-9：五项均按实况修正】 | lead（实施计划-v2 域内备案修正） | 已拍板：按实况修正（2026-12-14 B-9）；待执行 |
| GAP-20 | tag 通道矩阵：业务 tag 走 stable/stable-<yyyymmdd>，停发 latest/时间戳/分支名 tag（docs/规范/20 §4.1-03） | latest 主通道未停发＋PR dev-<编号>-merge＋快照 YYYYMMDD（devbox-ssh-build.yml:73-85；registry:100-109,15-16） | 正式通道缺位，下游按 latest 取镜像不可控 | 按 docs/规范/10.4 改造清单收敛 stable 通道并停发 latest | T-07/T-08（CI 改造域） | 待执行 |
| GAP-21 | GC 已挂接且与 registry 登记一致（docs/规范/20 §4.1-06） | kit GC 仅注释挂 weekly patrol 且 patrol 不存在（devbox-ssh-build.yml:134-136；registry:119,139 记 gc=注释/无） | GC 能力实际缺位 | 补实挂 GC 尾步（registry cleanup）并对齐登记册 | T-07（CI 改造域） | 待执行 |
| GAP-22 | 红不入库：测试先于 push，PR 构建零 registry 写（docs/规范/20 §4.3-03） | 镜像内 bats 于 push 后执行（devbox-ssh-build.yml:84-88）＋PR 亦推 tag（dev-<编号>-merge） | 先推后测：坏镜像已入库 | 顺序改为测试门先于 push；PR 改 load:true | T-07（CI 改造域） | 待执行 |
| GAP-23 | buildx registry cache 与 artifact 规范（docs/规范/20 §4.3-05、§13-K4） | 无 buildx cache-to/cache-from（devbox-ssh-build.yml:81-84,114-127）＋无 bats 报告 artifact | 构建无层缓存复用；测试结果不可追溯 | 补 buildx registry cache 与测试报告 artifact（retention 规范） | T-07（CI 改造域） | 待执行 |
| GAP-24 | bats 统一入口 tests/run-tests.sh（docs/规范/20 §4.3-06） | CI 直呼 bats -c tests/v21.bats（devbox-ssh-build.yml:40-44）＋镜像内 bats（:86-88），未走统一入口 | 测试入口分裂，ROOT 注入口径不一 | 建 tests/run-tests.sh 统一入口并改造 CI 与镜像内调用 | T-11（CI 门禁固化域） | 待执行 |
| GAP-25 | 统一备份仓 <owner>/backup 单仓分支分目录（docs/规范/20 §4.5-01；docs/规范/13.1 §3） | 备份仓为独立仓 owner/devbox-backup（config.example.yaml:34；docs/规范/19:176；docs/规范/13.1 §3 收敛清单） | 违统一单仓分目录制，备份库多仓分裂 | 需求方拍板迁移至 <owner>/backup 分目录或登记认可例外【已拍板 2026-12-14 B-8：统一 <owner>/backup 单仓分目录（推翻 v21 期「独立 path」拍板，docs/规范/20 §4.5 为准；独立仓 owner/devbox-backup 须迁移适配，数据迁移步骤见实施计划-v2 Wave-BK 风险节）】 | T-12/T-20（实施计划-v2 Wave-BK BK-05） | 已拍板：统一单仓分目录（2026-12-14 B-8）；待执行 |
| GAP-26 | tools/ 分区语义归一（W1 实施观察项，无设计文档强制要求——G-01 归位后余项） | tools/v21/ 为镜像内路径契约：Dockerfile.app:24-26 软链 devbox-verify、deploy/oneclick.sh:62,85、entrypoint.d/90-verify.sh:4-5、tools/v21/restore.sh:220-221,256,586、deploy-kit/installer/install.sh:76-87,139 硬引用，与 tools/runtime/（宿主运行时）并存 | v21/ 命名分区与 runtime/ 语义并存，新人易混淆 | lead 评估是否并入 runtime（并入属路径契约迁移：镜像内软链兼容期→逐引用切换→tests 复验）或维持现状并注记边界 | lead 排期评估 | 待评估（2026-12-15 W1 登记） |

## 3 迁入遗留问题展开

> 本章承接设计文档 v1.0「工程遗留问题」章全部条目；与 §2 差距总表一一对应（括注编号）。

### 3.1 docs/规范/16 方案设计规范 G 项

- **G-01**：方案目录缺 build/ 分区（→GAP-01）。
- **G-02**：部署入口多处并存（oneclick / deploy-kit / deploy-up.sh）（→GAP-02）。
- **G-03**：原 v1.0 §2 误引「docs/01-方案总览.md」名目（→GAP-03；v1.1 已改引 00-v21方案书.md）。
- **G-22**：备份面收敛——配置备份统一走 bk_* 单链路，禁散落第二套实现（§9.2 契约即收敛目标；现状分叉副本见 GAP-09）。
- **G-24**：镜像名 ≠ 方案名（→GAP-04）。

### 3.2 docs/规范/14 重复代码清理 D 项

- **D2**：backup-lib 副本 ×2——mcp-gw 与本方案 ~95% 同源；本方案副本含 v21-M6 git 读增强（213 出站代理对 api.github.com 写路径 404，git 读免凭证），回流正源后删副本（docs/规范/14:65,99）（→GAP-09）。
- **D3**：config-lib 副本旧版，以 common 正源（13967B，含 v20-P4.2k 修复）替换（docs/规范/14:69,100）（→GAP-09）。
- **D5**：游离配置 devbox-ssh-v21/config.yaml 含真实凭证，备份链覆盖确认后 git rm（docs/规范/14:86,110-113）（→GAP-08）。
- 部署壳模板化顺序 mcp-gw→devbox-ssh→magpie-gw（docs/规范/14 §8；docs/规范/18:93）（→GAP-17）。

### 3.3 docs/规范/18 devbox-stack 移除衔接

- 生产部署链归属拍板：develop/devbox/local + deploy-up.sh；kit 仅分发形态、生产不经 kit（docs/规范/18:63-64）（→GAP-02）。
- 事故源登记：kit 与部署壳共用 compose 项目名/容器名曾致生产整组停旧建新（docs/规范/18:63 引过程记录:139）（→GAP-02）。
- wait-digest 名址差（C-303）与镜像名三形态同源（→GAP-04）。

### 3.4 docs/规范/19 密钥登记衔接

- 行 11（dev 密码）、14（SSH host key 三算法密钥对）、15（GH_TOKEN 拆分存储）、16-17（TS 归属随 REQ-005 复核）、18（session.secret）、19（vpn.uuid）、20（sharecode）、GIT_PUSH_CRED（:160）、CONFIG_REPO=<owner>/devbox-backup + CONFIG_PATH=devbox-ssh/config.yaml（:176）均已登记；轮换周期多处「[待补充]」（→GAP-18）。本文遵守真实密钥零出现。

### 3.5 docs/规范/15 一键还原衔接

- restore.sh L1~L4 已落盘（设计文档 §9.6），docs/规范/15 §4.9 适配矩阵 devbox-ssh 行未回填（→GAP-16）。
- restore.bats 6 例在役验证未执行（→GAP-16）；CI 计数门未纳入 restore.bats（→GAP-15）。

### 3.6 设计文档 v1.0 §11.6 十一项勘查发现展开

| # | 发现（file:line） | 对应编号 |
|---|---|---|
| 1 | 镜像名三形态并存：layers.yaml:11 / workflow:21 / README.md:22,32+oneclick.sh:13；与 wait-digest 名址差同源（docs/规范/18 C-303） | GAP-04 |
| 2 | layered/README.md 四层链旧稿 vs layers.yaml 单层 app | GAP-05 |
| 3 | HomePage VPN 卡片 404：gen-homepage-yaml.sh:44-48 vs Caddyfile:11-61 无 /vpn-sub/ 路由 | GAP-06 |
| 4 | config 层 TS 渲染目标残留：manifest.yaml:65-86、values.default.yaml:27-32 | GAP-07 |
| 5 | 游离配置含真实凭证：仓库根 devbox-ssh-v21/config.yaml（861B） | GAP-08 |
| 6 | redeploy-clean.sh 未随 v21 适配：tools/runtime/redeploy-clean.sh:8-12 | GAP-10 |
| 7 | deploy-up.sh 遗留段 MAGPIE_*/TS_*/ts serve（deploy-up.sh:24-26,60,73-81）+ 10-base.sh:267 文案 | GAP-11 |
| 8 | .env.example / env-check.sh 旧键（.env.example:9-10,27-61；env-check.sh:27） | GAP-12 |
| 9 | 10-base.sh:9 裸跑双默认 WEB_PORT:-8000 vs 8443 | GAP-13 |
| 10 | 方案文档族漂移：04-变更记录 / 01-功能全景矩阵 / 03-风险登记 / 00-方案书 §4 bats 口径 | GAP-14 |
| 11 | 简报口径五项差异备案（119 用例 / T-19 域 / 8000 / init --from-backup / 95-config-sync） | GAP-19 |

## 4 弥补路线

> 依赖与并行纪律以 docs/tasks/README.md 为准（Batch1：T-16 与 T-18 同在 solutions/devbox-ssh，子路径不重叠否则 T-16 先行）。

1. **T-01（cleanup-pre）**：GAP-08 游离件处置——备份链 sha256 双向比对确认后 git rm，证据记 docs/规范/14 修订历史。
2. **T-16（restore-sh-adaptation）**：GAP-16 在役验证 6 例 + 回填 docs/规范/15 §4.9；联动 GAP-15（若 CI 门随本任务顺手扩，需与 T-18 划界）。
3. **T-18（rectify-devbox-family）**：GAP-01/02(部分)/05/06/10/11/12/13/14/15 批量整改；GAP-03/04 已拍板（2026-12-14：B-4 维持现状、B-5 统一 devbox-ssh），纳入实施计划-v2 域 A/Wave-IMG 同批。
4. **T-13（deploy-shell-templating，T-11 后）**：GAP-02/17 部署入口收敛与模板化（含事故源处置结论）。
5. **T-12（commonlib-batch2-copy）**：GAP-09 bk_*/config-lib 下沉与副本和解；git 通道上游化已拍板（2026-12-14 B-6：--git 模式开关）。
6. **T-20（key-rotation）**：GAP-18 轮换周期已拍板（2026-12-14 B-7 三档制；docs/规范/19 v1.1 已回填，余下为落地实施）。
7. **REQ-005 承接任务**：GAP-07 TS 渲染目标归位。
8. **拍板窗口（lead）**：GAP-03/04/18/19 已拍板（2026-12-14，见 docs/tasks/待确认清单-20261214.md 拍板记录），转入对应任务待执行；GAP-07 仍待 REQ-005 归位拍板。

每项完成后：对应行状态更新为「已完成」须附实现证据（file:line 或测试输出），并在本文修订历史与设计文档修订历史各记一行。

## 5 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：承接 REQ-003 设计文档 v1.0「工程遗留问题」章拆分迁入（19 项差距：11 项勘查发现 + docs/规范/16/14/18/19/15 衔接项），建差距总表、迁入展开、弥补路线；与设计文档 v1.1 同批产出 |
| v1.1 | 2026-12-14 | zeek.zhao | 规范符合性判定新增：GAP-20（tag 通道矩阵未落地）、GAP-21（GC 无实挂）、GAP-22（红不入库违例）、GAP-23（无 buildx cache/artifact）、GAP-24（bats 未统一入口）、GAP-25（备份仓独立 owner/devbox-backup 违统一分目录制），总表 19→25 项；随 docs/REQ-003-devbox-ssh-设计文档.md v1.2「10 规范符合性」章产出 |
| v1.2 | 2026-12-14 | zeek.zhao | 需求方拍板回填（docs/tasks/待确认清单-20261214.md）：GAP-03 维持现状（B-4）、GAP-04 统一 devbox-ssh（B-5）、GAP-09 git 通道上游化 --git 模式（B-6）、GAP-18 三档制轮换周期（B-7）、GAP-19 五项按实况修正（B-9）、GAP-25 统一 <owner>/backup 单仓分目录（B-8，推翻 v21 期独立 path 拍板，独立仓须迁移适配）；状态列待确认→已拍板（待执行）；取证正文未动 |
| v1.3 | 2026-12-15 | zeek.zhao | W1（plan-ssh）登记观察项 GAP-26（tools/v21 与 runtime 分区语义并存，G-01 归位后余项；无设计文档强制要求，待 lead 评估）；总表 25→26 项。IMG-01/DOM-01/部署五项修正执行证据见 docs/tasks/执行记录-W1-SSH.md v1.0-v1.2（commit 27c0126/8eb30ee/e133c37） |
