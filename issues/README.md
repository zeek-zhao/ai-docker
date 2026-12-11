# issues/ — 任务记录目录

任务（task）记录的唯一存放位置。格式与纪律依据 docs/00-文档管理规范.md §任务记录。

## 目录结构（归类规则）

| 位置 | 用途 |
|---|---|
| `issues/v20/` | **进行中**：v20 自底向上重构各环节任务（E1–E5，对应 docs/v20-执行验收手册.md） |
| `issues/archive/` | **已完结**：全部落地/合入/闭环的任务方案，头部带归档注记（承接关系） |
| 根目录 | 空（新任务一律先进 `issues/<epic>/`，完结后移入 `archive/`） |

## 任务文件命名

`issues/<epic>/<环节>-<主题>.md`，如 `issues/v20/E1-分支整备与清理.md`。

## 任务记录格式（强制）

每个任务文件必须包含：

```markdown
# <环节> <主题>
| 条目 | 内容 |
| 状态 | in-progress / done / blocked |
| 验收标准 | 对应手册条目 |
## 执行记录
| 时间 | 内容 | 结果 |
```

- **执行记录一行一动作**：内容写做了什么（命令/文件/决策），结果写结论（绿/红/数字证据）；失败也必须记录（内容+现象+处置）。
- 环节完结：状态改 done，移入 `issues/archive/`（E5 收尾时统一归档）。

## 当前任务索引（v20）

| 任务 | 手册步骤 | 状态 |
|---|---|---|
| [E1 分支整备与清理](v20/E1-分支整备与清理.md) | E1 | in-progress |
| [E2 阶段A magpie-gw+ts+stack](v20/E2-阶段A.md) | E2 | pending |
| [E3 devbox-ssh 重建](v20/E3-devbox-ssh.md) | E3 | pending |
| [E4 devbox-dsh+全栈](v20/E4-devbox-dsh.md) | E4 | pending |
| [E5 收尾](v20/E5-收尾.md) | E5 | pending |

## GitHub Issues 纪律

- 巡检类 issue（deps-drift / mirror 失败告警）由 CI 自动建/关。
- 任务类工作以本目录为准，GitHub issue 仅用于跨会话告警与专项追踪；完结后关闭并注明承接。
- 已关闭（2026-12-11）：#13 #14（repo-mirror-sync 时代遗留，机制已废弃，见归档注记）。

## 待办池（非任务，勿开文件）

- R4 pi CLI 的 MCP 深测扩展（magpie-gw phase1 §10 遗留，低优）。
- GHCR 包权限治理：被软删除包名占用的清理（dvbox-ssh 旧包名）。
