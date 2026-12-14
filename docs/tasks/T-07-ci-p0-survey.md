# T-07 · docs/10 P0 设计定稿 + 勘查补齐 + AGENTS 名册对齐

| 字段 | 内容 |
|---|---|
| 目标 | docs/10 P0 收口：在 docs/10.x（拆分后目标路径）完成设计定稿；补齐全部待勘查项结论（E1~E5、AN-05 修复方案）；`AGENTS.md` §2.1 工作流名册与实存 workflows 对齐（补登 W7；W4 按 docs/18 批示走向登记移除注记或补登） |
| 来源 | `docs/10-CI流水线设计.md`（拆分中，目标 docs/10.1~10.5）P0、AN-05/AN-09/AN-11；`docs/01` §13.2 E1~E5；`AGENTS.md` §2.1 |
| 前置依赖 | 无（勘查类，Batch 1 即可启动）；AGENTS.md 编辑与 T-02 协调（一次编辑含补登与移除行） |
| 并发组 | Batch 1（与 T-01/T-11/T-15/T-16/T-20 可并发） |
| 建议执行方式 | 子代理并发可（勘查为主，写入面小） |
| 涉及文件范围 | `docs/10.x`（拆分后新文档族）、`AGENTS.md`（§2.1 名册，与 T-02 协调）、`docs/01`（§13.2 E 项结论回填）、`docs/13.5`（遗留 #4/#5 条目号核对与 mirror-sync 勘查结论回填） |
| 状态 | pending（未开始） |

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
