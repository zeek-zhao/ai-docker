# T-18 · docs/16 整改·devbox 系 + 引擎 + 全局（域 A+B）【已拍板四域拆分】

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

> **拍板注记（2026-12-14 B-10，docs/tasks/待确认清单-20261214.md 拍板记录问答⑤）**：
> 本任务按四域拆分重组为 **域 A（devbox-ssh）+ 域 B（devbox-dsh+devbox-ts）**；
> 域 C/D 归 T-19，渲染归属迁移入 T-19 域 D。域 A 新增拍板项：GAP-03 维持现状
> （B-4，无动作）、GAP-04 镜像名统一 devbox-ssh（B-5，与实施计划-v2 Wave-IMG IMG-01 同批）。
> 本任务书改写为边界重组，**全部子项仍待执行（本轮只计划未实施）**。

| 字段 | 内容 |
|---|---|
| 目标 | docs/16 §10 中 devbox 系方案、layered-image-build 引擎与全局 CI 类整改，按四域拆分后承担：**域 A（devbox-ssh）** G-01~03/G-24 + 拍板项 GAP-03/GAP-04；**域 B（devbox-dsh+devbox-ts）** G-04~05/G-06~08（挂外部 K-2）；**引擎+全局** G-12/G-13/G-20/G-23（维持本任务承载，拆分仅重组 devbox 系边界） |
| 来源 | `docs/16-代码解决方案设计规范.md` §10 G 项各条；docs/GAP-REQ-003 GAP-03/04（2026-12-14 B-4/B-5 拍板） |
| 前置依赖 | 无硬依赖（Batch 1 可并发）；联动：G-20 与 T-11、T-08/T-09 协调；G-23 与 T-09/T-17 协调；G-08 挂外部 K-2（devbox-ts 文档归并）拍板；GAP-04 改写与实施计划-v2 Wave-IMG IMG-01 同批（wait-digest 名址同步） |
| 并发组 | Batch 1（与 T-01/T-07/T-11/T-15/T-16/T-20 可并发）；域 A / 域 B / 引擎+全局 三路子代理 |
| 建议执行方式 | 子代理并发（按域分派：域 A devbox-ssh / 域 B devbox-dsh+ts / 引擎+全局） |
| 涉及文件范围 | 域 A：`solutions/devbox-ssh/tools/**`（build 分区）、`solutions/devbox-ssh/docs/01-方案总览.md`、`solutions/devbox-ssh/layered/config/layers.yaml`（G-24 注释）、镜像名三形态改写点（layered/config/layers.yaml:11、.github/workflows/devbox-ssh-build.yml:21、README.md:22,32、deploy/oneclick.sh:13）；域 B：`solutions/devbox-dsh/docs/`（01/03/04 最小集）、`solutions/devbox-dsh/config/{vpn,dsh}/values.example.yaml`、`solutions/devbox-ts/{README.md,tests/,tools,docs}`；引擎+全局：`common/layered-image-build/tests/run-tests.sh`、`common/layered-image-build/README.md`、`.github/workflows/devbox-dsh-build.yml`（G-20 前置固化）、`docs/16`（§10 回填） |
| 状态 | pending（未开始；2026-12-14 已拍板四域拆分，边界如上） |

## 任务内容（按域组织，全部待执行）

### 域 A · devbox-ssh

1. G-01：`tools/` 三分区归位（runtime / build / ops），构建期脚本移 build/。
2. G-02：部署入口三处职责 README 固定 + `verify.sh` 映射说明。
3. G-03：`docs/01-方案总览.md` 补齐五件套（方案名目/里程碑/风险登记/变更记录/修订历史）。
4. G-24：layers.yaml 注释固定「devbox 为镜像名 ≠ 方案名 devbox-ssh」历史缘由——**与 GAP-04 统一 devbox-ssh 同批执行**（统一后注释改记「镜像名已统一 devbox-ssh（2026-12-14 B-5）」）。
5. **拍板项 GAP-03（B-4）**：独立总览文档维持现状——无动作，仅在本任务回填记录「维持现状（引用方案内 00-v21方案书.md）」结论。
6. **拍板项 GAP-04（B-5）**：镜像名三形态统一 devbox-ssh——与实施计划-v2 Wave-IMG IMG-01 同批（改写 layered/config/layers.yaml:11、devbox-ssh-build.yml:21、README.md:22,32、deploy/oneclick.sh:13 及下游 wait-digest 名址同步）。

### 域 B · devbox-dsh + devbox-ts

7. G-04：devbox-dsh docs 最小集补齐（01 总览/03 需求/04 变更记录）。
8. G-05：`config/vpn`、`config/dsh` 真实值逐键核查，example 全部占位化（值以 `<` 开头占位）。
9. G-06：devbox-ts `tests/` 入口 run-tests.sh + 冒烟 bats（ts-lan.bats 阳性基线）。
10. G-07：`README.md` 五要素 + `ts-serve.example.json` 占位化。
11. G-08：devbox-ts 文档归并处置（K-2 拍板：并入 devbox-ssh 文档族互引 or 维持独立，先按互引预案准备，拍板后执行）。
12. 联动注记：devbox-ts 接入 common/ts 薄壳（实施计划-v2 Wave-TS TS-04）与 G-07 README 维护节同步表述，避免两处文档口径漂移。

### 引擎 + 全局（维持本任务承载）

13. G-12：`common/layered-image-build/tests/run-tests.sh` 薄壳入口建立。
14. G-13：README 声明「引擎非独立方案、属共享构建库」+ docs 方向性最小集。
15. G-20：逐工作流核查 bats 直调残留（预期残留在 devbox-dsh-build.yml），改经 `tests/run-tests.sh`；devbox-dsh 容器前置条件在 workflow 显式固化。
16. G-23：main 门禁显式化（与 T-09/T-17 落点协调，避免三处各写一套）。

## 验收标准

- [ ] 域 A：devbox-ssh `tools/` 目录结构与 §3.2 分区一致；verify.sh 映射说明在位。
- [ ] 域 A：镜像名三形态 grep 断言仅存 devbox-ssh（layers.yaml/workflow/README/oneclick 四处改写 + 下游名址同步完成，与 IMG-01 合并验收）。
- [ ] 域 B：devbox-dsh 01/03/04 三件在位；两 example 文件无真实值残留（grep 抽验）。
- [ ] 域 B：devbox-ts run-tests.sh + 冒烟 bats 本地可跑；README 五要素齐全。
- [ ] 引擎+全局：`common/layered-image-build/tests/run-tests.sh` 可执行；README 含共享库声明。
- [ ] G-20：`.github/workflows/` 内 `bats` 直调零命中（grep 断言，豁免件除外）。
- [ ] docs/16 §10 对应 G 行逐条回填（含日期与验证结论）；GAP-03/GAP-04 结论同步回填 GAP-REQ-003（拍板注记已于 2026-12-14 完成，执行结论待本任务完成后回填）。

## 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：devbox 系 + 引擎 + 全局整改任务书（G-01~08/12/13/20/23/24） |
| v1.1 | 2026-12-14 | zeek.zhao | 需求方拍板 B-10 四域拆分重组：本任务承担域 A（devbox-ssh，含拍板项 GAP-03 维持现状/GAP-04 统一 devbox-ssh）+ 域 B（devbox-dsh+devbox-ts）+ 引擎/全局；域 C/D 移交 T-19，渲染归属迁移入 T-19 域 D；涉改文件范围按域重列；状态 pending（已拍板拆分，全部子项待执行） |
