# T-16 · docs/15 三方案 restore.sh 适配与还原测试

| 字段 | 内容 |
|---|---|
| 目标 | 按 docs/15 §4.9 三方案适配矩阵补齐/修复 restore.sh 适配层：magpie-gw（L1 补齐+fresh 收紧）、devbox-ssh v21（L1/L2/L3+锁与宿主形态，先勘查）、mcp-gw（L2/L3+verify all 门槛确认）；三方案各配 `tests/restore.bats`（必测面 8 项）；4 项待勘查结论回填 docs/15 |
| 来源 | `docs/15-通用一键还原设计规范.md` §4.3 退出码、§4.9 适配矩阵、§4.10 bats 模板与必测面、附录（待勘查 4 项） |
| 前置依赖 | 无硬依赖（适配层可先行）；可选优化：T-12 完成后快照取用直接调 `common/backup/fetch`，未完成前先按方案内现行工具 |
| 并发组 | Batch 1（与 T-01/T-07/T-11/T-15/T-20 可并发；三方案之间亦互可并发） |
| 建议执行方式 | 子代理并发（三方案各一子代理，互不同目录） |
| 涉及文件范围 | `solutions/magpie-gw/tools/restore.sh`、`solutions/devbox-ssh/tools/v21/restore.sh`、`solutions/mcp-gw/tools/restore.sh`、三方案 `tests/restore.bats`（新建）、`docs/15`（§4.9 状态回填 + 待勘查 4 项结论） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. magpie-gw：L1 `compose restart` 补齐；`docker compose down -v --remove-orphans` fresh 面收紧（v 滥用禁令）；`--dry-run` 全阶段零副作用；退出码表符合 §4.3（0/1/2/3/4/5/6/64/130）。
2. devbox-ssh（v21）：L1/L2/L3 落地与锁语义；**先勘查**两项：宿主部署形态（v2 直接 compose 部署 vs kit 容器化）与 `fresh` / `init --from-backup` 生产宿主可行性，结论回填 docs/15 附录。
3. mcp-gw：L2/L3 已达标项核对；确认 `verify all` 全绿是 L3 完成唯一判据且失败自动回滚（判据 4/5）已实现或列入待补。
4. 三方案 `tests/restore.bats`：按 docs/15 §4.10 模板覆盖必测面 8 项（含 --dry-run 零变更、退出码映射、非法参数 64、L4 前置检查缺 fail-backup → 3 等），离线测试集可本地跑。
5. docs/15 §4.9 三行状态回填 + 待勘查 4 项结论登记。

## 验收标准

- [ ] 三方案 `restore.sh --dry-run` 输出计划且零实际变更（执行记录留痕）。
- [ ] 退出码逐项对照 §4.3 无偏差（脚本内 case 表与文档表 diff 为空或差异已声明）。
- [ ] 三份 `tests/restore.bats` 必测面 8 项用例在位且本地离线可跑通（运行记录）。
- [ ] devbox-ssh 宿主形态勘查结论回填 docs/15；fresh/init --from-backup 可行性有明确结论（可行/不可行+依据）。
- [ ] docs/15 §4.9 三方案行状态更新（pending→部分/全部完成+日期）。
