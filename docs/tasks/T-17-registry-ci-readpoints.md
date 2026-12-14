# T-17 · config/images-registry.yaml CI 三读取点接入

| 字段 | 内容 |
|---|---|
| 目标 | 按 docs/01 §14.3 接入登记册三大 CI 消费点：①name-check——CI 镜像命名校验（新步骤/新工作流，读 `images[].tags` 白名单 + §4.3 命名空间互斥校验）；②gc——`gc-tags.sh`/`tag-retention.sh` KEEP 与保留参数源改读 `defaults.*_retention`（env 覆盖优先的双轨）；③release-publish——push 步骤按 `tags.target` 通道产出（仅 main 门禁矩阵） |
| 来源 | `docs/01-镜像管理规范.md` §14.3、§4.3 命名空间互斥、§6.2 通道矩阵、§11 GC；`config/images-registry.yaml` `defaults.ci_read` 待接入点 |
| 前置依赖 | name-check 段依赖 T-07（工作流名册定稿后挂接）；gc/release-publish 段依赖 T-09（通道统一后接入才有意义）；registry 数据面依赖 T-05/T-06 回填真实通道 |
| 并发组 | Batch 4（收尾批，与 T-10/T-14 可并发） |
| 建议执行方式 | 主智能体串行（三读取点有先后：name-check → gc → release-publish） |
| 涉及文件范围 | `.github/workflows/`（name-check 挂接步）、`solutions/layered-image-build/scripts/gc-tags.sh`、`solutions/layered-image-build/scripts/tag-retention.sh`（参数源）、`config/images-registry.yaml`（如需补接入注记字段）、`docs/01`（§14.3 状态回填） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. name-check：新建命名校验步骤（或独立 workflow job）：产出 tag 前解析 `images[].tags` 登记，未登记镜像产正式通道 tag 即失败；校验 §4.3 命名空间互斥（cache/solution 前缀边界）。挂接点：各 build 工作流 push 段前。
2. gc：`gc-tags.sh` 与 `tag-retention.sh` 的 KEEP 值、GC_PROTECT_REGEX、保留天数参数源改为 registry `defaults.solution_retention` / `snapshot_retention` / `cache_retention`；双轨期 env 显式覆盖优先于 registry，稳定后反向收敛。
3. release-publish：push 步骤按 `images[].tags.target` 决定通道产出集合，main 门禁矩阵（仅 main 推 stable 类通道）以 registry 为准；消除 push 段与 registry 的第二套通道定义。
4. docs/01 §14.3 三读取点状态回填（接入日期 + 验证记录）。

## 验收标准

- [ ] 负例验证：向未登记镜像产正式 tag 的 PR 被 name-check 拦截（拦截记录留痕）。
- [ ] gc 运行日志显示参数源自 registry defaults 且与 `config/images-registry.yaml` 数值一致。
- [ ] release-push 段 grep 无第二套硬编码通道清单，仅读 registry。
- [ ] docs/01 §14.3 三行状态回填完成。
