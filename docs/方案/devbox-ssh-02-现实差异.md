# devbox-ssh 现实差异

> 定位：本件登记**现实与方案（devbox-ssh-01-方案.md）的出入**：仍有效的遗留风险、差距索引与现实待办；方案理想态见 devbox-ssh-01-方案.md。
> v23 整理注记（2026-12-15）：本件自顶层 docs/ 由 devbox-ssh-05-差距与待办 迁入改名 devbox-ssh-02-现实差异.md（git mv 保历史）；定位由「差距与待办」改为「现实与方案的出入」，编号 DVBOX-SSH-05 → DVBOX-SSH-02。

> 文档编号：DVBOX-SSH-02 · 版本：v1.1 · 日期：2026-12-15 · 作者：zeek.zhao（AI 执行） · 状态：v22 上收首版

## 1 范围

登记 devbox-ssh 方案仍有效的遗留风险与差距。原方案内 docs/03-风险登记.md（RK-001 v1.9）经复核，仅下列 2 条仍待处理，其余条目均已闭环/缓解/关闭；原文随方案目录内 docs/ 上收取消而删除，已闭环条目的处置过程见 docs/方案/devbox-ssh-04-变更记录.md 与 docs/tasks/执行记录.md。本文件同时承接 docs/GAP/ 中各差距登记的索引。

## 2 仍有效的遗留风险（原 RK-001 复核摘录）

| # | 风险 | 等级 | 对策 | 状态 |
|---|------|------|------|------|
| R36 | weekly-maintenance deps-drift 检出 lazygit major 漂移（2.43.0→0.67.0，疑似版本字段错位）exit 2 → 该 job 恒红，CI 总览噪音 | 低 | 待核查 deps-drift.sh 版本比对来源；漂移属工具设计告警（提 issue），不阻断 build 链路 | 待处理 |
| R37 | IMG5 size-gate 读 attestation manifest 层数/体积为 0.0MB/0 层（判定恒过，数值失真） | 低 | 需改解析：从 index 中取 linux/amd64 非 attestation manifest 再计层 | 待处理 |

## 3 差距登记索引（docs/GAP/）

| 登记文件 | 方案 | 说明 |
|---|---|---|
| docs/GAP/GAP-001-mcp-gw-差距与待办.md | mcp-gw | 原 docs/GAP-REQ-001 |
| docs/GAP/GAP-002-magpie-gw-差距与待办.md | magpie-gw | 原 docs/GAP-REQ-002 |
| docs/GAP/GAP-003-devbox-ssh-差距与待办.md | devbox-ssh | 原 docs/GAP-REQ-003 |
| docs/GAP/GAP-004-devbox-dsh-差距与待办.md | devbox-dsh | 原 docs/GAP-REQ-004 |
| docs/GAP/GAP-005-devbox-gw-差距与待办.md | devbox-gw | 原 docs/GAP-REQ-005；文件名随 v22-GW 契约轮改名（2026-12-15） |

## 4 修订历史

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-15 | v22 上收首版：承接原 03-风险登记.md 仍有效条目（R36/R37）与 docs/GAP/ 索引 |
| v1.1 | 2026-12-15 | v23 整理：自顶层 docs/ 由 05-差距与待办 迁改 02-现实差异（定位改为现实与方案的出入），编号 DVBOX-SSH-05 → 02 |
