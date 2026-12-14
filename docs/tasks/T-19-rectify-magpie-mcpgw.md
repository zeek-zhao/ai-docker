# T-19 · docs/16 整改·magpie-gw + mcp-gw + 渲染归属迁移（域 C+D）【已拍板四域拆分】

> **拍板注记（2026-12-14 B-10，docs/tasks/待确认清单-20261214.md 拍板记录问答⑤）**：
> 本任务按四域拆分重组为 **域 C（magpie-gw）+ 域 D（mcp-gw + 渲染归属迁移）**；
> 域 A/B 归 T-18。渲染归属迁移（分层构建引擎引用修正遗留项）划入本任务域 D。
> 本任务书改写为边界重组，**全部子项仍待执行（本轮只计划未实施）**。

| 字段 | 内容 |
|---|---|
| 目标 | docs/16 §10 网关双方案整改 + 渲染归属迁移：**域 C（magpie-gw）** G-14（5+1 bats 红线改造）、G-15（tools 三分区）、G-16（docs 编号化）、G-17（deploy/ 与 deploy-kit/ 口径收敛，挂外部 K-1/D-2）；**域 D（mcp-gw + 渲染归属迁移）** G-18（04-变更记录 回溯）、G-19（tools 三分区）、渲染归属迁移（docs/10.5 引用修正清单中指向旧 `solutions/layered-image-build/` 路径的引用改写与归属声明落点） |
| 来源 | `docs/16-代码解决方案设计规范.md` §10 G-14~G-19；docs/10.5 引用修正清单（引擎归属自 `solutions/layered-image-build/` 调整至 `common/layered-image-build/`，2026-12-14 已迁移，引用修正余量归本任务）；样板：mcp-gw `tests/run-tests.sh:9-11` ROOT 入口注入 |
| 前置依赖 | G-14 与 T-11（CI-2 setup-bats 强制 run-tests.sh 入口）联动；G-17 依赖 T-04（K-1/D-2 拍板回填后）；G-19 与 T-12（tools/lib 删除同批协调）；本任务建议排 T-12 之后；渲染归属迁移以 common/layered-image-build 物理迁移（已完成）为前置；引擎接入（B-2 两者都接入）与实施计划-v2 Wave-IMG IMG-02 同批联动 |
| 并发组 | Batch 3（与 T-06/T-14/T-17 前段可并发；与 T-12/T-13 同方案文件需先后）；域 C / 域 D 两路子代理 |
| 建议执行方式 | 子代理并发（域 C magpie-gw 与域 D mcp-gw+渲染归属各一子代理） |
| 涉及文件范围 | 域 C：`solutions/magpie-gw/tests/**`（5+1 bats 改造）、`solutions/magpie-gw/tests/run-tests.sh`、`solutions/magpie-gw/tools/**`（分区）、`solutions/magpie-gw/docs/`（编号化 + 散页归位）、`solutions/magpie-gw/deploy/**`（G-17）；域 D：`solutions/mcp-gw/docs/04-变更记录.md`（新建回溯）、`solutions/mcp-gw/tools/**`（分区）、`solutions/mcp-gw/docs/**` 与 `config/images-registry.yaml` 等指向旧引擎路径的引用件、`docs/01`（§13-K5、:352 E6 引用修正落点）、`docs/16`（§10 回填） |
| 状态 | pending（未开始；2026-12-14 已拍板四域拆分，边界如上） |

## 任务内容（按域组织，全部待执行）

### 域 C · magpie-gw

1. G-14：5 个测试文件 + tailscale.bats 红线改造——`BATS_TEST_FILENAME` 类绝对路径判据改为经 `tests/run-tests.sh` 的 ROOT 变量入口注入（样板 `solutions/mcp-gw/tests/run-tests.sh:9-11`）。
2. G-15：`tools/` 三分区（runtime / build / ops）归位；`verify-gw.sh` 更名或映射为 `verify.sh` 并保留旧名兼容说明。
3. G-16：docs 编号化——`01-方案总览.md` 补齐、`04-变更记录.md` 建立，散页归位或并入编号族。
4. G-17：`deploy/` 与 `deploy-kit/` 双口径收敛（挂 K-1/D-2 拍板；拍板前仅登记方案不动手）。
5. 联动注记：magpie-gw 接入分层构建引擎（B-2 拍板「两者都接入」）与 G-15/G-16 同窗口执行——引擎接入编排归实施计划-v2 Wave-IMG IMG-02，本域负责方案侧 docs/16 整改回填与引擎接入后的文档口径一致。

### 域 D · mcp-gw + 渲染归属迁移

6. G-18：mcp-gw `docs/04-变更记录.md` 新建并回溯 v1.0 起历次变更。
7. G-19：mcp-gw `tools/` 三分区——runtime（render / verify / supervisord 相关）、ops（init / fetch / make-backup / fetch-legacy）、build（validate），与 T-12 的 tools/lib 删除同批协调避免路径二次搬家。
8. **渲染归属迁移（域 D 新增承载）**：按 docs/10.5 引用修正清单，清理仍指向旧 `solutions/layered-image-build/` 路径的引用——mcp-gw docs 与 `config/images-registry.yaml` 相关行、`docs/01` §13-K5 与 :352 E6 的引擎归属表述落点，统一改指 `common/layered-image-build/`；grep 断言零残留（豁免：历史修订记录类表述）。
9. 联动注记：mcp-gw 接入分层构建引擎（B-2 拍板，推翻「暂缓」推荐）与 G-19 build 分区同窗口执行——引擎接入编排归实施计划-v2 Wave-IMG IMG-02；部署台账（B-1）归实施计划-v2 Wave-BK BK-01，G-18 变更记录回溯时补记拍板结论。

## 验收标准

- [ ] 域 C：`grep -rn "BATS_TEST_FILENAME" solutions/magpie-gw/tests/` 违规判据零命中（改造后经 ROOT 注入）。
- [ ] 域 C：magpie-gw `tools/` 目录结构与 §3.2 分区一致；verify 映射说明在位。
- [ ] 域 C：magpie-gw docs 编号族（01/04 + 归位说明）在位。
- [ ] 域 C：G-17 状态与 T-04 的 K-1 结论一致（已收敛或挂拍板注记）。
- [ ] 域 D：mcp-gw `tools/` 目录结构与 §3.2 分区一致；04-变更记录含 v1.0 回溯。
- [ ] 域 D：旧引擎路径引用 grep 断言零命中（`rg -l "solutions/layered-image-build" solutions/mcp-gw docs/01`，豁免历史记录类）；`docs/01` §13-K5/:352 E6 归属表述指向 common/。
- [ ] docs/16 §10 G-14~G-19 逐条回填。

## 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：magpie-gw + mcp-gw 整改任务书（G-14~G-19） |
| v1.1 | 2026-12-14 | zeek.zhao | 需求方拍板 B-10 四域拆分重组：本任务承担域 C（magpie-gw）+ 域 D（mcp-gw + 渲染归属迁移——docs/10.5 引用修正余量划入本任务）；域 A/B 移交 T-18；补联动注记（B-2 两者都接入归 Wave-IMG IMG-02、B-1 部署台账归 Wave-BK BK-01）；状态 pending（已拍板拆分，全部子项待执行） |
