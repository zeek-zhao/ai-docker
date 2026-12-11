# DV-001 开发指南

> 文档编号：DV-001 · 版本：v1.0 · 日期：2026-12-01 · 作者：zeek.zhao（AI 维护） · 评审：需求方已确认（M32 全案） · 状态：已发布
> 修订历史
> | 版本 | 日期 | 变更 | 批准 |
> |---|---|---|---|
> | v1.0 | 2026-12-01 | 初版（M32 任务 3） | zeek.zhao |

## 1. 仓库与分支流
- 仓库 `zeek-zhao/ai-docker`，本方案位于 `solutions/devbox/`；开发分支 `ai-devbox`，经 PR 合入 `main`（merge 提交人必须为 zeek.zhao / zeek.zhao@foxmail.com，见根目录 AGENTS.md）。
- 分支后缀变体（如 `ai-devbox-<feature>`）允许；不得跨方案分支操作。
- 问题走 Issue（标注所属分支），缺陷登记 R 编号（DC-001 §5）。

## 2. 目录职责
| 路径 | 职责 |
|---|---|
| `Dockerfile` | 五阶段构建；final 段预装 Playwright chromium-headless-shell 依赖 |
| `docker-compose.yml` | 参数化运行时（同时是 Dockerfile COPY 源，勿删） |
| `entrypoint.sh` | 容器启动编排（set -euo pipefail：管道/条件表达式必须加 `|| 兜底`，M31 教训） |
| `install.sh` | 交互式安装器（无 TTY 必须报错退出，禁止回落默认值） |
| `config/` | auth-gate / Caddyfile / zsh / homepage / vim / tmux / DSH manifest |
| `tools/` | upgrade.sh / env-check.sh / ts-cleanup.sh 等 |
| `tests/` | Bats 套件（见 TS-001） |
| `config/values.yaml` | 本部署凭证值（gitignore，严禁入库；异地副本存私有 backup 仓） |

## 3. 配置项契约
所有运行时配置一律经 `.env`（模板 `.env.example`），键清单见 FM-001 配置列；新增键必须三处同步：`.env.example`、`docker-compose.yml`、FM-001。

## 4. 修改要点（高频踩坑）
- **POSIX 兼容**：容器内脚本为 dash（sh）；password 提示用 stty/IFS read（B8.6 静态门禁禁 `read -s/-t`）。
- **set -euo pipefail**：entrypoint.sh 顶部开启——`[ ] && cmd` 无匹配即退出；ip/grep 管道需 `|| 兜底`（M31 D 系教训）。
- **fs.protected_regular**：以 root 写他人属主的 /tmp 文件会被拒——重启分支先 `rm -f` 旧日志（M31 D1）。
- **compose YAML 是 COPY 源**：删除/改名会断镜像构建。
- **文档同步**：行为变更必须同步 usage.md、FM-001、变更记录（DC-001 §4）。

## 5. 交付流程（强制顺序）
1. 制定落地计划（PL）→ 与需求方确认；
2. 文档先行：任务书（TD）+ 变更记录登记；
3. 实现 + 本地验证（`sh -n` + Bats 子集，见 TS-001 §2）；
4. commit/push `ai-devbox` → CI 全绿（build/scan/smoke）；
5. PR 合入 `main` → 更新 TR-001 里程碑表 → 临时脚本/容器清理。
