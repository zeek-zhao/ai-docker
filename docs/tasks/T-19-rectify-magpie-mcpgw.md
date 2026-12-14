# T-19 · docs/16 整改·magpie-gw + mcp-gw（G-14~G-19）

| 字段 | 内容 |
|---|---|
| 目标 | docs/16 §10 网关双方案整改：magpie-gw G-14（5+1 bats 红线改造）、G-15（tools 三分区）、G-16（docs 编号化）、G-17（deploy/ 与 deploy-kit/ 口径收敛，挂外部 K-1/D-2）；mcp-gw G-18（04-变更记录 回溯）、G-19（tools 三分区） |
| 来源 | `docs/16-代码解决方案设计规范.md` §10 G-14~G-19（对应 §3.2/§4.3/§5.1/§6/§9.4 条款）；样板：mcp-gw `tests/run-tests.sh:9-11` ROOT 入口注入 |
| 前置依赖 | G-14 与 T-11（CI-2 setup-bats 强制 run-tests.sh 入口）联动；G-17 依赖 T-04（K-1/D-2 拍板回填后）；G-19 与 T-12（tools/lib 删除同批协调）；本任务建议排 T-12 之后 |
| 并发组 | Batch 3（与 T-06/T-14/T-17 前段可并发；与 T-12/T-13 同方案文件需先后） |
| 建议执行方式 | 子代理并发（magpie-gw 与 mcp-gw 各一子代理） |
| 涉及文件范围 | `solutions/magpie-gw/tests/**`（5+1 bats 改造）、`solutions/magpie-gw/tests/run-tests.sh`、`solutions/magpie-gw/tools/**`（分区）、`solutions/magpie-gw/docs/`（编号化 01 总览/04 变更记录 + 散页归位）、`solutions/magpie-gw/deploy/**`（G-17）、`solutions/mcp-gw/docs/04-变更记录.md`（新建回溯）、`solutions/mcp-gw/tools/**`（分区）、`docs/16`（§10 回填） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. G-14：5 个测试文件 + tailscale.bats 红线改造——`BATS_TEST_FILENAME` 类绝对路径判据改为经 `tests/run-tests.sh` 的 ROOT 变量入口注入（样板 `solutions/mcp-gw/tests/run-tests.sh:9-11`）。
2. G-15：magpie-gw `tools/` 三分区（runtime / build / ops）归位；`verify-gw.sh` 更名或映射为 `verify.sh` 并保留旧名兼容说明。
3. G-16：docs 编号化——`01-方案总览.md` 补齐、`04-变更记录.md` 建立，散页（devbox-部署说明.md、容器化部署.md 等）归位或并入编号族。
4. G-17：`deploy/` 与 `deploy-kit/` 双口径收敛（挂 K-1/D-2 拍板；拍板前仅登记方案不动手）。
5. G-18：mcp-gw `docs/04-变更记录.md` 新建并回溯 v1.0 起历次变更。
6. G-19：mcp-gw `tools/` 三分区——runtime（render / verify / supervisord 相关）、ops（init / fetch / make-backup / fetch-legacy）、build（validate），与 T-12 的 tools/lib 删除同批协调避免路径二次搬家。

## 验收标准

- [ ] `grep -rn "BATS_TEST_FILENAME" solutions/magpie-gw/tests/` 违规判据零命中（改造后经 ROOT 注入）。
- [ ] 两方案 `tools/` 目录结构与 §3.2 分区一致；magpie verify 映射说明在位。
- [ ] magpie-gw docs 编号族（01/04 + 归位说明）在位；mcp-gw 04-变更记录含 v1.0 回溯。
- [ ] G-17 状态与 T-04 的 K-1 结论一致（已收敛或挂拍板注记）。
- [ ] docs/16 §10 G-14~G-19 逐条回填。
