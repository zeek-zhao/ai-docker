# T-15 · layered-image-build → common 迁移衔接（docs/10.5 / docs/13.5 CI-4）

| 字段 | 内容 |
|---|---|
| 目标 | 登记 `layered-image-build` 引擎脚本向 `common/` 迁移的衔接与收口：按 docs/10.5（本轮拆分产出中）计划路径验收迁移落地后的引用点切换——`wait-digest.sh`→`common/ci/wait-image.sh` 薄壳（CI-4）、compute-tag 四口径单源、三处 workflow 调用点收口、docs/13.5 引用方清单更新。**迁移执行本身由进行中工作承担，本任务只做落地后的衔接验收与文档收口** |
| 来源 | `docs/10.x`（拆分中，目标 docs/10.5）、`docs/13.5-CI流水线封装库.md` CI-4（wait-image 默认 2400、compute-tag.sh 四口径单源）、`docs/13.5` §7 引用方清单 |
| 前置依赖 | 无硬依赖（跟进型任务）；迁移主体进行中，本任务在其落地后执行 |
| 并发组 | Batch 1 起跟进登记，收口动作归 Batch 4 |
| 建议执行方式 | 主智能体串行（跟进验收型） |
| 涉及文件范围 | `solutions/devbox/common/ci/{compute-tag.sh,wait-image.sh}`、`.github/workflows/`（3 处 wait-digest 调用点）、`solutions/layered-image-build/scripts/wait-digest.sh`（按 docs/10.5 计划去留）、`docs/13.5`（CI-4 状态 + §7 清单）、`docs/10.x`（勘查/收口注记） |
| 状态 | pending（迁移进行中，衔接未开始） |

## 任务内容（全部待执行）

1. 核对 docs/10.5 计划路径与实际迁移产出一致：引擎脚本去留形态（迁移 or 保留+薄壳）与 docs/10.5 声明一致。
2. CI-4 收口：`common/ci/wait-image.sh` 超时统一默认 2400（收敛现 2400/2400/1800 三口径）；3 处 workflow `wait-digest` 调用点改指薄壳并验证。
3. CI-4 compute-tag：四口径（方案内部 tag / kit tag / 层内容 tag / mirror tag）单源化在 `common/ci/compute-tag.sh` 落位，各 workflow 构建段调用行替换。
4. docs/13.5 §7 引用方清单与 CI-4 条目状态回填；docs/10.x 注记收口结论。

## 验收标准

- [ ] 3 处 workflow 内 `wait-digest` 直调零残留（grep 断言），均经 `common/ci/wait-image.sh`。
- [ ] wait-image 超时口径统一 2400，无 1800 残留。
- [ ] compute-tag 四口径全部出自单源（各构建段 grep 调用行断言）。
- [ ] docs/13.5 CI-4 与 docs/10.5 计划路径状态一致，无两套声明。
