# T-03 · docs/18 devbox-stack 移除主链（S1~S6，含 S4 五份必修文档同步）

| 字段 | 内容 |
|---|---|
| 目标 | 按 docs/18 §8.1 执行移除主链：打 archive tag → 建分支 → 删 9 个文件（R-1 整目录 8 文件 + R-2 工作流）→ 同步修订 5 份必修文档（D-01~D-05）→ PR 全绿 → main 合入并复核 grep 残留 |
| 来源 | `docs/18-devbox-stack移除方案.md` §6（R-1/R-2）、§7.2（D-01~D-05）、§8.1 S1~S6、§8.2 A1/A2/A3/A5；先例 `README.md` §0 archive tag |
| 前置依赖 | **外部批示 D-1~D-4**（docs/18 §4.4，须需求方批准后方可启动，含 docs/16 §10.1 K-1 拍板=D-2）；S0 属外部前置，非本任务动作 |
| 并发组 | Batch 2（批示到位后与 T-02/T-05/T-12/T-13 可并发；docs/10、docs/16、docs/13 的写入与 T-07/T-18/T-19 需窗口协调） |
| 建议执行方式 | 主智能体串行（跨 5 份文档 + 删码 + 合入，单链敏感） |
| 涉及文件范围 | `solutions/devbox-stack/**`（删除）、`.github/workflows/devbox-stack-ci.yml`（删除）、`docs/01`（12 行）、`docs/02`（4 行）、`docs/10`/`docs/10.x`（22 行，C-403 W4 计划回改关闭）、`docs/13`（4 行）、`docs/16`（15 行）、git tag `archive/devbox-stack-20261214`、分支 `feat/devbox-stack-removal` |
| 状态 | pending（未开始，待 D-1~D-4 批示） |

## 任务内容（全部待执行）

1. S1：`git tag archive/devbox-stack-20261214` 并推送远端（回滚锚点，先例 `archive/repo-mirror-sync-20261206`）。
2. S2：自 main 建 `feat/devbox-stack-removal`（docs/12 分支规范）。
3. S3：`git rm -r solutions/devbox-stack` + `git rm .github/workflows/devbox-stack-ci.yml`（R-1/R-2 待执行→已执行转化点）。
4. S4：按 docs/18 §7.2 修订 D-01（docs/01，12 行：§3 清单 9→8、§6.2 kit 条款删、§8 自检 #6 删、§10 通道表行删等）；D-02（docs/02，4 行：§7.4 整节删）；D-03（docs/10，22 行：W4 行删、§8.4 整节删并注记随移除关闭、AN-09/AN-11 更新）；D-04（docs/13，4 行）；D-05（docs/16，15 行：G-09/G-10/G-11 标「随 devbox-stack 移除关闭」、§9-17 同）；D-06（AGENTS.md 注记，可选）；各文档修订历史追加。
5. S5：PR 触发剩余 8 工作流（W1/W2/W3/W5/W6/W7/W8/W9 按当期实存清单）全绿。
6. S6：main 合入；`git grep -in devbox-stack` 命中集 ⊆ {docs/archive/**、issues/**、*/docs/过程记录.md、docs/18、docs/10 勘查记录、docs/01 修订历史、D-06 注记}（A2 口径）。

## 验收标准（对齐 docs/18 §8.2）

- [ ] A1：main 上 Actions 仅剩移除后工作流且全绿。
- [ ] A2：活跃正文 `git grep -in devbox-stack` 零残留（命中集符合上述白名单）。
- [ ] A3：`archive/devbox-stack-20261214` 可检出移除前完整目录树（8 文件 + workflow）。
- [ ] A5：全仓无任何 workflow 监听 `solutions/devbox-stack/**`。
- [ ] 五份必修文档各自修订历史含本批修订行。
