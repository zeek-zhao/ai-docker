# T-18 · docs/16 整改·devbox 系 + 引擎 + 全局（G-01~08 / G-12 / G-13 / G-20 / G-23 / G-24）

| 字段 | 内容 |
|---|---|
| 目标 | docs/16 §10 中 devbox 系方案、layered-image-build 引擎与全局 CI 类整改：devbox-ssh G-01~03/G-24、devbox-dsh G-04~05、devbox-ts G-06~08（挂外部 K-2）、引擎 G-12/G-13、全局 G-20/G-23 |
| 来源 | `docs/16-代码解决方案设计规范.md` §10 G 项各条（对应 §3.2/§4.3/§5.1/§7.2/§9 整改条款） |
| 前置依赖 | 无硬依赖（Batch 1 可并发）；联动：G-20 与 T-11（CI-2 setup-bats 入口）、T-08/T-09（workflow 改造窗口）协调；G-23 与 T-09/T-17（main 门禁）协调；G-08 挂外部 K-2（devbox-ts 文档归并）拍板 |
| 并发组 | Batch 1（与 T-01/T-07/T-11/T-15/T-16/T-20 可并发） |
| 建议执行方式 | 子代理并发（按方案分派：devbox-ssh / devbox-dsh+ts / 引擎+全局 三路） |
| 涉及文件范围 | `solutions/devbox-ssh/tools/**`（build 分区）、`solutions/devbox-ssh/docs/01-方案总览.md`、`solutions/devbox-ssh/layered/config/layers.yaml`（G-24 注释）、`solutions/devbox-dsh/docs/`（01/03/04 最小集）、`solutions/devbox-dsh/config/{vpn,dsh}/values.example.yaml`、`solutions/devbox-ts/{README.md,tests/,tools,docs}`、`solutions/devbox-ts/docs/*`（挂 K-2）、`solutions/layered-image-build/tests/run-tests.sh`、`solutions/layered-image-build/README.md`、`.github/workflows/devbox-dsh-build.yml`（G-20 前置固化）、`docs/16`（§10 回填） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. G-01：devbox-ssh `tools/` 三分区归位（runtime / build / ops），构建期脚本移 build/；G-02：部署入口三处职责 README 固定 + `verify.sh` 映射说明；G-03：`docs/01-方案总览.md` 补齐方案名目/里程碑/风险登记/变更记录/修订历史五件套。
2. G-04：devbox-dsh docs 最小集补齐（01 总览/03 需求/04 变更记录）；G-05：`config/vpn`、`config/dsh` 真实值逐键核查，example 全部占位化（值以 `<` 开头占位）。
3. G-06：devbox-ts `tests/` 入口 run-tests.sh + 冒烟 bats（ts-lan.bats 阳性基线）；G-07：`README.md`（五要素：定位/构建/部署/验证/维护）+ `ts-serve.example.json` 占位化；G-08：devbox-ts 文档归并处置（K-2 拍板：并入 devbox-ssh 文档族互引 or 维持独立，先按互引预案准备，拍板后执行）。
4. G-12：`layered-image-build/tests/run-tests.sh` 薄壳入口建立；G-13：README 声明「引擎非独立方案、属共享构建库」+ docs 方向性最小集。
5. G-20：逐工作流核查 bats 直调残留（预期残留在 devbox-dsh-build.yml），改经 `tests/run-tests.sh`；devbox-dsh 容器前置条件在 workflow 显式固化。
6. G-23：main 门禁显式化（main 才推正式 tag 在各 workflow 显式表达——与 T-09/T-17 落点协调，避免三处各写一套）；G-24：layers.yaml 注释固定「devbox 为镜像名 ≠ 方案名 devbox-ssh」历史缘由。

## 验收标准

- [ ] devbox-ssh `tools/` 目录结构与 §3.2 分区一致；verify.sh 映射说明在位。
- [ ] devbox-dsh 01/03/04 三件在位；两 example 文件无真实值残留（grep 抽验）。
- [ ] devbox-ts run-tests.sh + 冒烟 bats 本地可跑；README 五要素齐全。
- [ ] `layered-image-build/tests/run-tests.sh` 可执行；README 含共享库声明。
- [ ] G-20：`.github/workflows/` 内 `bats` 直调零命中（grep 断言，豁免件除外）。
- [ ] docs/16 §10 对应 G 行逐条回填（含日期与验证结论）。
