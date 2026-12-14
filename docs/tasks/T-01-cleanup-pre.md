# T-01 · docs/14 P0 退役前置删除（__pycache__ 解除跟踪 + 根级 devbox-ssh-v21/ 删除）

| 字段 | 内容 |
|---|---|
| 目标 | 完成 docs/14-重复代码清理方案 §9.1 P0 两项删除类动作：①`solutions/mcp-gw/**/__pycache__` 6 个 `.pyc` 解除 git 跟踪并补 `.gitignore` 拦截；②删除仓库根级 `devbox-ssh-v21/` 遗留目录（含 `config.yaml` 真实凭证件），删除前完成备份链核对 |
| 来源 | `docs/14-重复代码清理方案.md` §6.1、§6.4、§9.1（P0）；仓库根 `AGENTS.md` §3.6（凭证不入库）、`.gitignore` |
| 前置依赖 | 无（docs/14 P0 为全清理方案第一步）；内部子序：先做备份链核对，再删目录 |
| 并发组 | Batch 1（与 T-07 / T-11 / T-15 / T-16 / T-20 可并发，write scope 不重叠） |
| 建议执行方式 | 主智能体串行（涉凭证件删除与 git 跟踪变更，敏感操作不宜并发） |
| 涉及文件范围 | 根级 `devbox-ssh-v21/**`（删除）、`solutions/mcp-gw/**/__pycache__`（解除跟踪）、`.gitignore`（追加 `__pycache__/`、`*.pyc`）、`docs/14`（修订历史追加） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. 备份链核对（删除前置，docs/14 §6.1）：根级 `devbox-ssh-v21/config.yaml` 若未被 `solutions/devbox-ssh` v21 工具链覆盖，先经 `solutions/devbox-ssh/tools/v21/config-push` 推送备份仓并 `config-fetch` 回读做 sha256 双向比对，一致后方可行删除；比对证据记入 docs/14 修订历史。
2. `git rm -r --cached solutions/mcp-gw` 下全部 `__pycache__/*.pyc`（docs/14 §6.4 盘点 6 个），工作区文件一并删除；`.gitignore` 追加对应拦截规则。
3. `git rm -r devbox-ssh-v21/`（根级遗留目录，含真实凭证 `config.yaml`）。
4. docs/14 修订历史追加一行记录本批删除与备份链核对结论（诚实性：未执行项不得写「已删除」）。

## 验收标准

- [ ] `git ls-files | grep -i '\.pyc$'` 输出为空。
- [ ] 仓库根不存在 `devbox-ssh-v21/` 目录。
- [ ] `.gitignore` 含 `__pycache__/`（或 `*.pyc`）拦截规则。
- [ ] docs/14 修订历史含本批动作行，且含备份链回读 sha256 一致的证据描述。
- [ ] 删除动作所在 PR 的 CI 全绿（红不入库）。
