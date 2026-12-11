# E3 devbox-ssh 四层重建

| 条目 | 内容 |
|---|---|
| 状态 | pending（E1 合入后并发开工，分支 feat/v20-ssh-rebuild） |
| 手册步骤 | E3（docs/v20-执行验收手册.md §3） |
| 并发说明 | 与 E2 并发：独立分支、独立目录（solutions/devbox-ssh、layered-image-build）；互改文件：无（lock 回写走各自提交） |
| 验收标准 | ① devbox-ssh-build 全绿；② 四个 rolling 别名更新且时间 tag 保留 3；③ 下游（devbox-ts/devbox-dsh）paths 联动触发全绿；④ kit 模式冒烟栈健康、无 magpie 残留 |

## 任务拆解

| # | 任务 | 说明 |
|---|---|---|
| S1 | 更名后四层链全量重建（core→toolchain→base→ssh 新 hash） | 引擎内容寻址 tag，命中即 SKIP（缓存） |
| S2 | 下游 lock 回写 | mirrors.lock digest 更新，下游 from_external 解析新 digest |
| S3 | kit 模式起栈冒烟 | 钩子序列完整 + B1.4 无 magpie 残留断言 |
| S4 | CI 全绿确认（verify 4 段 + bats ≥100 例） | devbox-ssh-build 工作流 |

## 执行记录

| 时间 | 内容 | 结果 |
|---|---|---|
