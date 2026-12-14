# T-16 · docs/15 三方案 restore.sh 适配与还原测试

| 字段 | 内容 |
|---|---|
| 目标 | 按 docs/15 §4.9 三方案适配矩阵补齐/修复 restore.sh 适配层：magpie-gw（L1 补齐+fresh 收紧）、devbox-ssh v21（L1/L2/L3+锁与宿主形态，先勘查）、mcp-gw（L2/L3+verify all 门槛确认）；三方案各配 `tests/restore.bats`（必测面 8 项）；4 项待勘查结论回填 docs/15 |
| 来源 | `docs/15-通用一键还原设计规范.md` §4.3 退出码、§4.9 适配矩阵、§4.10 bats 模板与必测面、附录（待勘查 4 项） |
| 前置依赖 | 无硬依赖（适配层可先行）；可选优化：T-12 完成后快照取用直接调 `common/backup/fetch`，未完成前先按方案内现行工具 |
| 并发组 | Batch 1（与 T-01/T-07/T-11/T-15/T-20 可并发；三方案之间亦互可并发） |
| 建议执行方式 | 子代理并发（三方案各一子代理，互不同目录） |
| 涉及文件范围 | `solutions/magpie-gw/tools/restore.sh`、`solutions/devbox-ssh/tools/v21/restore.sh`、`solutions/mcp-gw/tools/restore.sh`、三方案 `tests/restore.bats`（新建）、`docs/15`（§4.9 状态回填 + 待勘查 4 项结论） |
| 状态 | done（2026-12-14 完成适配与离线验证；真实还原与在役验证项移交在役环境执行） |

## 任务内容（2026-12-14 完成，执行记录见验收标准）

1. ✅ magpie-gw：L1 `compose restart` 补齐；fresh 收紧为显式 `--config fresh`；`--dry-run` 全阶段零副作用；退出码表符合 §4.3。
2. ✅ devbox-ssh（v21）：`tools/v21/restore.sh` L1/L2/L3 落地与锁语义；两项勘查已结案（宿主=kit 容器化形态、宿主侧执行；`init --from-backup` 生产宿主可行，restore.sh L4 复用之），结论已回填 docs/15 附录 A。
3. ✅ mcp-gw：L1 restart / L2 up --force-recreate / L3 down -v 重建链落地；`verify all` 全绿为 L3 唯一完成判据且失败自动回滚（4/5）已实现。
4. ✅ 三方案 `tests/restore.bats`：必测面 8 项覆盖（离线可跑项实跑全绿；容器依赖面为 `待在役验证` skip 占位）。注意：任务书原文「非法参数 64」与 docs/15 §4.3 冲突（§4.3：非法等级→1，64=非交互缺 `--yes`），**已按 docs/15 为准实现**并在验收项 2 声明。
5. ✅ docs/15 §4.9 三行状态回填 + 待勘查 4 项结论登记（附录 A 全部结案）+ 修订历史 v1.1。

## 验收标准

- [x] ✅ 三方案 `restore.sh --dry-run` 输出计划且零实际变更（执行记录：bats「dry-run 零变更」用例配置 sha256 前后一致断言通过；人工冒烟 magpie L2/L3/L4、mcp L2/L3/L4、devbox L2/L3/L4 dry-run 均退出 0 且无容器操作）。
- [x] ✅ 退出码逐项对照 §4.3 无偏差（三脚本 finish 分支覆盖 0/1/2/3/4/5/6/64/130 与文档表 diff 为空；偏差声明：任务书「非法参数 64」按 docs/15 §4.3 修正为非法等级→1、64 保留给非交互缺 --yes；130=SIGINT 中止）。
- [x] ✅ 三份 `tests/restore.bats` 在位且本地离线跑通（运行记录 2026-12-14：magpie-gw 13 ok/0 fail、mcp-gw 11 ok/0 fail、devbox-ssh 14 ok/0 fail；其中容器依赖面用例为 skip 占位，离线可跑项全部实跑）。
- [x] ✅ devbox-ssh 宿主形态勘查结论回填 docs/15（kit 容器化形态+宿主侧执行+锁回落 /tmp）；fresh/init --from-backup 结论：**可行**（在役即由 kit init 拉起，restore.sh L4 复用同一链路，仅需 GH_TOKEN 与备份仓可达）。
- [x] ✅ docs/15 §4.9 三方案行状态更新（pending→✅ 已适配+日期；附「真实还原待在役验证」边界声明）。

**待在役验证项**（离线无法覆盖，需容器在役环境）：L1 restart 卷语义；L2 重建保卷；L3 down -v 全删重建+快照回放；verify all 全绿门槛与失败自动回滚（4/5）；真实执行幂等 no-op；magpie L4 deploy-kit install 链；devbox/mcp L4 `init --from-backup` 生产宿主全流程（需 GH_TOKEN）。
