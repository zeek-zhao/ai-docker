# DevBox 文档总索引（受控）

> 文档编号：DC-002 · 版本：v3.2 · 日期：2026-12-05 · 作者：zeek.zhao（AI 维护） · 评审：需求方已确认（M33 归档/归类） · 状态：已发布
> 修订历史
> | 版本 | 日期 | 变更 | 批准 |
> |---|---|---|---|
> | v3.3 | 2026-12-06 | v10 D5/D6：归档上移 docs/archive/plans/（新增 DC-004 归档说明）；wb 侧重叠主题收敛为指针文档，权威正文统一 guides/ | zeek.zhao |
| v3.2 | 2026-12-05 | S4：索引收敛为「受控/归档」两级，已归档文档移出清单并修正断链路径 | zeek.zhao |
> | v3.1 | 2026-12-03 | 登记 WP-001~003 部署文档 + 交叉索引说明 | zeek.zhao |
> | v3.0 | 2026-12-01 | M32 重构：登记全部受控文档+三条阅读路径 | zeek.zhao |
> | v2.0 | 2026-11-28 | M12 目录重组 | zeek.zhao |
> | v1.0 | 2026-11-27 | 初版 | zeek.zhao |

编号与受控规则见 `00-文档控制程序.md`（DC-001）。历史任务书（docs/archive/plans/，v10 上移）为归档记录，不回溯改造。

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
| WP-001 | ../../develop/devbox/workbuddy/docs/部署问题与解法.md | 部署实踩问题与解法 | v1.0 | 已发布 |
| WP-002 | ../../develop/devbox/workbuddy/docs/从零部署指南.md | 从零部署 SOP | v1.0 | 已发布 |

## 归档（历史记录，不回溯改造）
| 归档项 | 位置 | 说明 |
|---|---|---|
| 缺陷记录 / 历史任务书 | issues/、archive/plans/ | R 编号排障报告与 TD/PL 系列任务书（v10 D5 归档上移） |
| 重构方案 / 历史文件清理清单 | ../../develop/devbox/workbuddy/docs/archive/ | 归位与去加密方案、历史文件清单（原 WP-003，已归档） |

> **交叉索引（v10 D6 已去重）**：重叠主题（凭证/安全、配置渲染、VPN-Xray、文件共享、Tailscale）的**权威正文统一在本目录 `guides/`**；`develop/devbox/workbuddy/docs/` 的《认证与凭证管理方案》《配置渲染与镜像整合方案》已收敛为指针文档（保留编号与门户侧一行结论），《从零部署指南》《部署问题与解法》为部署专属正文继续维护。

## 三条阅读路径
- **新用户上手**：工程 README §0 最小使用路径 → usage.md → 需要时 troubleshooting.md
- **运维/安全**：security-ops.md → backup-secrets.md → maintenance.md → upgrade.md → tailscale-access.md
- **开发者**：development.md（DV-001）→ testing.md（TS-001）→ design.md（AD-001）→ FM-001（改功能前先查矩阵）
