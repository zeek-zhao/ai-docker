# DevBox 文档总索引（受控）

> 文档编号：DC-002 · 版本：v3.0 · 日期：2026-12-01 · 作者：zeek.zhao（AI 维护） · 评审：需求方已确认（M32 全案） · 状态：已发布
> 修订历史
> | 版本 | 日期 | 变更 | 批准 |
> |---|---|---|---|
> | v3.0 | 2026-12-01 | M32 重构：登记全部受控文档+三条阅读路径 | zeek.zhao |
> | v2.0 | 2026-11-28 | M12 目录重组 | zeek.zhao |
> | v1.0 | 2026-11-27 | 初版 | zeek.zhao |

编号与受控规则见 `00-文档控制程序.md`（DC-001）。历史任务书（docs/plans/）为归档记录，不回溯改造。

## 受控文档清单
| 编号 | 文件 | 标题 | 版本 | 状态 |
|---|---|---|---|---|
| DC-001 | 00-文档控制程序.md | 文档控制程序（ISO 对齐） | v1.0 | 已发布 |
| FM-001 | 01-功能全景矩阵.md | 功能全景矩阵（追溯唯一登记处） | v1.0 | 已发布 |
| TR-001 | 02-里程碑与任务跟踪.md | 里程碑与任务跟踪 | v2.1 | 跟踪中 |
| RK-001 | 03-风险登记.md | 风险登记 | v1.x | 跟踪中 |
| CH-001 | 04-变更记录.md | 变更记录 | v4.4 | 跟踪中 |
| DC-002 | README.md（本文件） | 文档总索引 | v3.0 | 已发布 |
| AD-001 | architecture/design.md | 总体架构与决策索引 | v1.x | 已发布 |
| GD-001 | guides/usage.md | 整体使用方法 | v4.x | 已发布 |
| GD-002 | guides/upgrade.md | 升级流程 | v1.x | 已发布 |
| GD-003 | guides/maintenance.md | 维护指南 | v1.x | 已发布 |
| GD-006 | guides/security-ops.md | 密钥/备份/安全运维 | v1.x | 已发布 |
| — | guides/backup-secrets.md | 密钥备份与灾备 | v1.x | 已发布 |
| — | guides/tailscale-access.md | Tailscale 异地访问 | v1.x | 已发布 |
| — | guides/troubleshooting.md | 故障排查 | v1.x | 已发布 |
| DV-001 | guides/development.md | 开发指南 | v1.0 | 已发布 |
| TS-001 | guides/testing.md | 测试指南（Bats+E2E） | v1.0 | 已发布 |
| RD-001 | ../README.md | 工程总说明书 | v1.4 | 已发布 |
| 归档 | issues/、plans/ | 缺陷记录与历史任务书 | — | 归档 |

## 三条阅读路径
- **新用户上手**：工程 README §0 最小使用路径 → usage.md → 需要时 troubleshooting.md
- **运维/安全**：security-ops.md → backup-secrets.md → maintenance.md → upgrade.md → tailscale-access.md
- **开发者**：development.md（DV-001）→ testing.md（TS-001）→ design.md（AD-001）→ FM-001（改功能前先查矩阵）
