# T-02 · docs/14 P1+P4 与 docs/10 P6 退役主体（mcp-suite 整目录 + 死工作流 + local-ci 归档）

| 字段 | 内容 |
|---|---|
| 目标 | ①整目录删除退役方案 `solutions/mcp-suite/`（docs/16 G-21）；②删除死工作流 `.github/workflows/mcp-suite-build.yml` 与 `.github/workflows/local-ci.yml`（归档留痕）；③`AGENTS.md` §2.1 名册联动移除两工作流条目、v19 段改指 mcp-gw；④docs/10 P6 对应工作流行清理（W6/W9） |
| 来源 | `docs/14` §6.2、§6.3、§6.5、§6.6、§9.1（P1/P4）；`docs/10-CI流水线设计.md`（拆分中，目标 docs/10.x）P6、§6.3 W6/W9；`docs/16` §10 G-21；`AGENTS.md` §2.1 |
| 前置依赖 | T-01（docs/14 顺序 P0→P1）；AGENTS.md §2.1 编辑与 T-07 协调（同批一次编辑，避免并发双写） |
| 并发组 | Batch 2（T-01 完成后启动；与 T-03/T-08/T-12/T-13 可并发） |
| 建议执行方式 | 子代理并发可（删除边界清晰）；AGENTS.md 行须与 T-07 协调后统一编辑 |
| 涉及文件范围 | `solutions/mcp-suite/**`（删除）、`.github/workflows/mcp-suite-build.yml`（删除）、`.github/workflows/local-ci.yml`（删除）、`AGENTS.md`（§2.1 两行 + §2 v19 段注记，与 T-07 协调）、`docs/14`（修订历史）、`docs/10.x`（W6/W9 行与 AN 关闭注记）、`issues/`（退役记录，docs/00 §7 记录纪律） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. docs/14 §6.2：`git rm -r solutions/mcp-suite`（删除前保留反例引用口径见 docs/16 §4.3/§7.4——退役豁免件仅作反例参考，删除动作记过程记录）。
2. docs/14 §6.3：`git rm .github/workflows/mcp-suite-build.yml`；全仓 grep 确认无 paths 悬挂监听 `solutions/mcp-suite/**`。
3. docs/14 §6.5 + docs/10 P6：`.github/workflows/local-ci.yml` 归档删除（P4 建议 local-ci 放本任务最后一步）；docs/10.x 同步删除 W6/W9 相关行并注记 AN 关闭。
4. docs/14 §6.6：`AGENTS.md` §2.1 移除 `mcp-suite-build`、`local-ci` 条目，v19 段落四站 MCP 表述改指 mcp-gw（与 T-07 名册补登同批一次编辑）。
5. docs/16 §10 G-21 标注「随本任务关闭」；issues/ 追加退役执行记录。

## 验收标准

- [ ] `solutions/mcp-suite/`、`.github/workflows/mcp-suite-build.yml`、`.github/workflows/local-ci.yml` 在 main 上不存在。
- [ ] 全仓 `grep -rn "mcp-suite-build\|local-ci" .github/ AGENTS.md` 零活性命中（历史留痕目录除外）。
- [ ] `AGENTS.md` §2.1 名册与 `.github/workflows/` 实际文件集一致。
- [ ] docs/14、docs/10.x、docs/16（G-21）状态回填完成；issues/ 含退役记录。
- [ ] 所在 PR CI 全绿（剩余工作流）。
