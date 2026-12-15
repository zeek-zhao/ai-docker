# T-07 · docs/10 P0 设计定稿 + 勘查补齐 + AGENTS 名册对齐

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

| 字段 | 内容 |
|---|---|
| 目标 | docs/10 P0 收口：在 docs/10.x（拆分后目标路径）完成设计定稿；补齐全部待勘查项结论（E1~E5、AN-05 修复方案）；`AGENTS.md` §2.1 工作流名册与实存 workflows 对齐（补登 W7；W4 按 docs/18 批示走向登记移除注记或补登） |
| 来源 | `docs/10-CI流水线设计.md`（拆分中，目标 docs/10.1~10.5）P0、AN-05/AN-09/AN-11；`docs/01` §13.2 E1~E5；`AGENTS.md` §2.1 |
| 前置依赖 | 无（勘查类，Batch 1 即可启动）；AGENTS.md 编辑与 T-02 协调（一次编辑含补登与移除行） |
| 并发组 | Batch 1（与 T-01/T-11/T-15/T-16/T-20 可并发） |
| 建议执行方式 | 子代理并发可（勘查为主，写入面小） |
| 涉及文件范围 | `docs/10.x`（拆分后新文档族）、`AGENTS.md`（§2.1 名册，与 T-02 协调）、`docs/01`（§13.2 E 项结论回填）、`docs/13.5`（遗留 #4/#5 条目号核对与 mirror-sync 勘查结论回填） |
| 状态 | 已执行（2026-12-14 T-07，P0 勘查与基线固化完成，见文末附录A/附录B/附录C；代码改造未实施——本任务不含实施） |

## 任务内容（全部待执行）

1. docs/10.x 拆分载体确认：按本轮拆分计划（10.1~10.5）确认 P0 设计定稿落点文档；本任务产出引用一律写 docs/10.x 目标路径。
2. E1：weekly patrol 工作流勘查——落点（独立 `ghcr-gc-patrol.yml` 或并入某工作流 schedule）、形态（gc-tags.sh 全包巡检 + KEEP 校验）定稿。
3. E2：`devbox` 包 GHCR 存量 tag 清单核对（v20 冻结层 + v21 通道 + 别名）；E4：包↔repo link 关系与改名/退役权限评估；E5：`magpie-gw-deploy-kit` run_number 存量数量。
4. E3：各环境 deploy-state 真身镜像引用勘查（本地不入库件，逐环境登记引用形态与迁移窗口需求）。
5. AN-05 修复方案定稿：`mirror-sync.yml` update-lock 段 `git push origin HEAD:refactor/ts-magpie-arch` 目标分支不存在必败——定稿为回写 main 或删除该步，给验收口径。
6. AGENTS.md §2.1 名册补登 `mcp-gw-build`（W7）；W4（devbox-stack-ci）按 docs/18 D-1 批示走向处理：已批示移除则登记移除注记（不补登），未批示则补登并在 T-03 后回改。
7. docs/13.5 遗留 #4（docs/10、docs/01 条目号核对）与 #5（mirror-sync.yml 逐行复核）随本勘查闭合回填。

## 验收标准

- [ ] docs/01 §13.2 E1~E5 逐项有勘查结论行（含日期与证据），状态从「待勘查」转「已勘查/已定稿」。
- [ ] AN-05 修复方案在 docs/10.x 定稿且含可检验验收口径。
- [ ] `AGENTS.md` §2.1 名册与 `.github/workflows/` 实存文件集逐一对照一致（diff 为空）。
- [ ] docs/13.5 遗留 #4/#5 回填闭合。
- [ ] docs/10.x P0 章节状态更新为定稿。


## 附录A 基线快照（T-07 复核固化，2026-12-14，HEAD feade0b；T-08/T-09 改造对照基线）

9 个 workflow 触发/命名/tag 产出/权限现状（与 docs/10.4 §4~§12「改造前」逐行比对：W1~W3/W5~W9 零差异，W4 按 HEAD 留档）：

| ID | 文件 | name | 触发 | tag 产出 | permissions | 复核结论 |
|---|---|---|---|---|---|---|
| W1 | devbox-ssh-build.yml | devbox-ssh-v21-build | push `[main,'feat/**']`+paths；PR paths；dispatch | app 层 `latest`+日期/`dev-<分支>`（:68）；kit 镜像 `devbox-ssh-v21:{latest,dev-<分支>}`（kit 冒烟 :130 区段） | contents:read+packages:write | 与 docs/10.4 §4 一致；引擎引用已随迁移批改指 common/（1:1 行替换）；kit 冒烟步骤演进为 `bash /kit/common/deploy/smoke.sh /kit`（触发/命名/tag/权限未变） |
| W2 | devbox-ts-build.yml | devbox-ts-build | push `[main,'feat/**']`+paths（含上游 devbox-ssh、common/layered-image-build）；PR paths；dispatch | `ts`、`ts-<hash12>`、`ts-<yyyymmdd>-<hhmm>` | contents:read+packages:write | 与 §5 一致；仅路径替换随迁移批（行号不变，基线行号仍有效） |
| W3 | devbox-dsh-build.yml | devbox-dsh-build | push `[main,'feat/**']`+paths（含上游 devbox-ssh、引擎）；PR paths；dispatch | `dsh`、`dsh-<hash12>`、`dsh-<yyyymmdd>-<hhmm>`、`tools`、`tools-<hash12>` | contents:read+packages:write | 与 §6 一致；同 W2 |
| W4 | devbox-stack-ci.yml（工作区 D 暂存删除，未提交） | devbox-stack-ci | push `[main]`+paths；PR paths；dispatch；concurrency devbox-stack-`ref` cancel true | kit：`kit-<sha7>`/`kit-<ts>`/`kit`；Tag GC KEEP=3（REGISTRY_PAT） | contents:read | HEAD 基线留档；C-401~404 随移除**作废**（docs/18 §8 走向，D-1 批示待需求方确认） |
| W5 | magpie-gw-build.yml | 解决方案 · magpie-gw 构建 | push `[main,'feat/**']`+paths；PR paths；dispatch（inputs.smoke_url 门禁 deploy-smoke job） | deploy kit：`latest`+`run_number`（AN-04 属实）；bats 报告 artifact `magpie-gw-ci-report`（无 retention） | contents:read+packages:write（deploy-kit job 级再声明） | 与 §8 行号零差异；C-502/C-504 属实、C-503 取向待确认 |
| W6 | mcp-suite-build.yml | mcp-suite-build | push `[main, feat/mcp-suite]`+paths；dispatch（ai_mcp_ref/force） | 七层链层镜像+`final`（PAT 推送的私有包，:50 注释） | contents:read+packages:write | 与 §9 一致；AN-03 build(:33-63) 先推后测 test(:64) 属实；引擎引用 paths :16 / hash.sh :62 在迁移批未更新=悬挂引用，随 docs/14 退役删除消除（不修复） |
| W7 | mcp-gw-build.yml | mcp-gw-build | push `branches:["**"]`+paths（AN-01 属实）；dispatch；无 PR | `final-<UTC>`（:31）；tests-log artifact retention 14 | contents:read+packages:write | 与 §10 行号零差异；仅 roster 尺寸 2731→2705 B（陈旧注记）；AN-02 build(:39-43) 先推后测属实 |
| W8 | mirror-sync.yml | mirror-sync | schedule `20 2 * * *`（=北京每日 10:20）；push `[main]`+paths（:21 覆盖 :18-20 冗余=AN-06 属实）；dispatch（skip_magpie/skip_tailscale） | 上游别名+`buildcache/*`；update-lock 推 `refactor/ts-magpie-arch`（分支不存在，该步必然失败——AN-05，C-802 已定稿） | contents:write+packages:write（notify-failure job issues:write） | 与 §11 行号零差异 |
| W9 | local-ci.yml | local-ci | push `[local]`；PR `[local]`；dispatch（AN-07 属实：local 分支不存在） | 无 tag 产出（validate 静态校验单 job） | contents:read | 与 §12 行号零差异 |

GHCR 存量（E2/E5，匿名探测 2026-12-14）：devbox ≥100 tag（20261206-* 系列、ssh-/ssh-<hash>、toolchain-*、`ssh` 别名；最新时间类 2026-12-11）；devbox-ssh 12（含当日新 tag 20261214、dev-feat-devbox-ssh-v21）；devbox-ssh-kit 3；devbox-ts 17；devbox-dsh 59；devbox-stack 9（KEEP=3 实效存疑）；magpie 59（stable/latest/ci-src/0.1.x-*）；magpie-gw-deploy-kit 99（run_number 数字 tag ≈97）；mcp-gw 23（dev/final-*×19/kit/latest/stable）；tailscale 93；caddy 71；mcp-suite 私有包（匿名不可读）。

deploy 真身（E3，213 host）：devbox-ssh=`devbox-ssh:local`（本地 tag）；magpie-gw-ts=`tailscale:latest`（digest 锁定未生效）；magpie-gw 按 image ID 运行；mcp-gw=`final-20261213-0637`；compose 默认 `devbox-dsh:latest`/`tailscale:latest`。

## 附录B T-08 改造就绪清单（2026-12-14 勘查结论）

- **可立即改造（无运行中风险）**：W7 mcp-gw-build（无 schedule、无外部 artifact 消费方；C-101/102/103）；W9 local-ci（死分支场景，C-901 随 docs/14 删除）；W5 magpie-gw-build（C-501/502/504；C-503 tag 取向待需求方确认后先行）。
- **需观察窗（有活跃 CI 依赖）**：W1/W2/W3 devbox 链——v21 迁移活跃（devbox-ssh 当日新 tag 20261214、feat/devbox-ssh-v21 分支在跑、引擎迁移单提交未落库），改造避开其 CI 窗口；W8 mirror-sync——nightly 每日北京 10:20 运行，改造避开窗口并须处理 update-lock 与新 PR 通道（C-802 定稿）的自动提交竞争。
- **随移除作废**：W4（C-401~404，待移除提交后名册对齐）。
- **随 docs/14 退役删除**：W6 C-604（mcp-suite 退役）、W9 C-901。

## 附录C 验收标准自检（✅/❌）

| # | 验收标准 | 结论 | 证据 |
|---|---|---|---|
| 1 | E1~E5 勘查结论行落 docs/01 §13.2（含日期证据） | ✅ | docs/01 §13.2 五行已回填并标注「2026-12-14 T-07」（E3/E4 如实标「部分勘查」），修订史 v3.3 |
| 2 | AN-05 定稿含可检验验收口径 | ✅ | docs/10.4 §11 C-802 尾注：PR 通道口径+验收三条（main 可见 locks PR/merge、grep 零命中、连续 3 次 nightly 无失败告警），修订史 v1.2 |
| 3 | AGENTS.md 名册与实况一致（计划外 diff 为空） | ✅ | §2.1 仅按任务书第 6 条补登 `mcp-gw-build` + `devbox-stack-ci` 移除注记（8 文件实况+移除中说明，T-02 协调项），无计划外差异 |
| 4 | docs/13.5 遗留 #4/#5 闭合 | ✅ | #4 条目号核对闭合（docs/01 §8.2-2 ↔ docs/16 §8.2-2 口径一致）、#5 mirror-sync.yml 逐行复核零差异；§5.2/§7/头部注记同步更新，修订史 v1.1 |
| 5 | docs/10.x P0 状态定稿 | ✅ | docs/10.4 v1.2（复核注记+W4 作废+C-802 定稿）、docs/10 v2.3（附录A-7+AN-10 已勘查）、docs/10.3 v1.2（§9 E1 定稿）、docs/01 v3.3、docs/13.5 v1.1 |

**复核结论**：docs/10.4 清单与实况不一致共 **2 条**（W7 roster 尺寸 2731→2705 B 陈旧、W4 暂存删除未反映），均已注记；9 个 workflow「改造前」file:line 与 HEAD 实况**零不一致**。基线固化：本附录A + docs/10.4 v1.2 复核注记 + docs/10 附录A-7。未实施任何代码改造；未 git commit（文档改动保留工作区，与并发迁移批共存）。
