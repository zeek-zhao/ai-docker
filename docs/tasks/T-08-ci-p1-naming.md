# T-08 · docs/10 P1 工作流命名规范化

| 字段 | 内容 |
|---|---|
| 目标 | 按 docs/10 §6.3 命名映射完成 9 个 workflow 的文件名规范化与引用同步：W1 `devbox-ssh-v21-build.yml`→`devbox-ssh-build.yml`（去 v21）、W5 `magpie-gw-build.yml` 中文名规范化、W4 `devbox-stack-ci.yml`→`devbox-stack-build.yml`（条件子项）、W9 `local-ci.yml`（随 T-02 删除，条件子项） |
| 来源 | `docs/10-CI流水线设计.md`（目标 docs/10.x）P1、§6.3 命名映射 C-403 等全表、AN-11 |
| 前置依赖 | T-07（P0 设计定稿 + 名册对齐后实施）；条件子项依赖：W4 若 docs/18 D-1 已批示且 T-03 已执行则关闭；W9 随 T-02 关闭 |
| 并发组 | Batch 2（T-07 完成后；与 T-02/T-03/T-05 准备段可并发，workflow 文件级互斥需窗口协调） |
| 建议执行方式 | 主智能体串行（workflow 文件改名涉及 paths 监听链与镜像依赖关系核对） |
| 涉及文件范围 | `.github/workflows/devbox-ssh-v21-build.yml`（改名）、`.github/workflows/magpie-gw-build.yml`（内名规范化）、`.github/workflows/devbox-stack-ci.yml`（条件改名/随 T-03 删）、`docs/10.x`（§6.3 映射行状态更新）、`AGENTS.md` §2.1（改名后名册复核） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. W1：`git mv .github/workflows/devbox-ssh-v21-build.yml .github/workflows/devbox-ssh-build.yml`；核对 `solutions/devbox-ssh` 及部署面文档中对旧文件名的引用并同步。
2. W5：`magpie-gw-build.yml` 工作流 `name:` 中文描述规范化为英文标识口径（docs/10 §6.3 对应行）。
3. W4（条件）：若 T-03 未先行且 D-1 未批示移除，按 C-403 改名 `devbox-stack-build.yml`；若移除已执行，本子项标「随 docs/18 关闭」并回改 C-403 行。
4. W9（条件）：若 T-02 未先行删除 local-ci.yml，则随本任务归档删除并注记。
5. 改名后核对：各 workflow `paths` 监听是否引用旧文件名、镜像依赖链（FROM digest 固定 + paths 监听上游方案目录）不受影响。
6. docs/10.x §6.3 映射表逐行状态更新；AGENTS.md §2.1 名册复核同步。

## 验收标准

- [ ] `.github/workflows/` 文件名集合与 docs/10.x §6.3 目标名完全一致（`<方案ID>-build.yml` 口径；mirror-sync 例外按映射表）。
- [ ] 全仓 grep 旧文件名（`devbox-ssh-v21-build` 等）零活性命中（历史留痕除外）。
- [ ] 全部 workflow 触发一次成功（dispatch 或 PR），无 paths 悬挂告警。
- [ ] AN-11（名册缺登）对应项状态更新。
