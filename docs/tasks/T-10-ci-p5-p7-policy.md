# T-10 · docs/10 P5+P7 缓存与产物治理（ci-policy.yaml / buildx / artifact 矩阵 / ghcr-gc 工作流）+ 全量观察

| 字段 | 内容 |
|---|---|
| 目标 | ①P5：新建 `ci-policy.yaml` 策略单一来源并全仓消费改造；构建段 buildx 化；统一 artifact 产出矩阵；新建 `ghcr-gc` 兜底工作流（§10.4 先 dry-run 后 APPLY）；②P7：全量改造完成后全仓观察 1 周收口 |
| 来源 | `docs/10-CI流水线设计.md`（目标 docs/10.x）P5、P7、§10.4（ghcr-gc dry-run→APPLY）；`AGENTS.md` §3.3（策略只进 config）；`docs/01` §11（GC 机制） |
| 前置依赖 | T-09（P3 触发下线完成）；外部 K6（mirror 类是否纳 GC）仅影响 ghcr-gc 范围，不阻塞新建 |
| 并发组 | Batch 4（P3 稳定后；与 T-14/T-17 收尾批可并发） |
| 建议执行方式 | 主智能体串行（策略文件影响面全仓） |
| 涉及文件范围 | `config/ci-policy.yaml`（新建）、`.github/workflows/ghcr-gc.yml`（新建）、`.github/workflows/*.yml`（KEEP/env 与构建段改造）、各方案 workflow 构建段（buildx 化）、`docs/10.x`（P5/P7 记录） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. P5-a：新建 `config/ci-policy.yaml`：集中 KEEP 值、超时、artifact 保留矩阵、分支白名单等现散落硬编码参数（AGENTS §3.3 单一来源）；各 workflow 改为读取该文件（action 层 yq 读取或 env 注入，二选一定稿）。
2. P5-b：构建段 buildx 化（替换逐层 docker build 调用，保留 FROM digest 锁定与 verify 门禁语义不变，红不入库红线不动）。
3. P5-c：artifact 产出矩阵统一（命名/路径/保留天数/`if: always()`），对齐 docs/13.5 CI-4 工件上传约定（与 T-15 衔接）。
4. P5-d：新建 `.github/workflows/ghcr-gc.yml` 兜底 GC：首期 `dry-run` 模式运行并输出回收清单；核对无误后切 `APPLY=1`（§10.4 两段式）；mirror 类包范围按 K6 裁定，未裁定前排除。
5. P7：全部 CI 改造（T-08/T-09/本任务）落地后全仓观察 1 周：记录各工作流成功率、时长、GC 回收量；docs/10.x 观察结论收口。

## 验收标准

- [ ] `config/ci-policy.yaml` 存在且各 workflow 无散落 KEEP/超时硬编码（grep 抽验断言）。
- [ ] ghcr-gc 工作流完成 dry-run→APPLY 两段切换，APPLY 首跑回收清单与 dry-run 一致。
- [ ] buildx 化后各方案构建成功且镜像 digest 与改造前同输入同输出（抽样比对）。
- [ ] P7 全量观察 ≥1 周记录表完整，docs/10.x 状态收口。
