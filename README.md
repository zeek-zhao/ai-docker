# ai-docker · 多方案仓库

> 现行五个解决方案：`devbox-ssh`（基座镜像）、`devbox-gw`（Tailscale sidecar）、
> `devbox-dsh`（DSH 应用层）、`magpie-gw`（Magpie 独立网关）、`mcp-gw`（MCP 网关）。
> 旧 `solutions/devbox` 一体方案已退役（由上述分容器方案取代）。

## 1. 全局规范与目录约定

- Agent 协作规范：[AGENTS.md](AGENTS.md)
- 文档体系（顶层集中管理）：[docs/00-文档管理规范](docs/00-文档管理规范.md)、
  [docs/22-解决方案命名与布局规范](docs/22-解决方案命名与布局规范.md)、
  [docs/23-方案文档管理规范](docs/23-方案文档管理规范.md)、
  [docs/24-使用手册编写规范](docs/24-使用手册编写规范.md)
- 目录约定：方案设计文档收顶层 `docs/<方案ID>-<序号>-<名称>.md`；使用手册集中
  `docs/使用手册/`；需求 `docs/需求/`；差距 `docs/GAP/`；问题 `docs/问题/`；
  任务执行记录 `docs/tasks/`。

## 2. 仓库地图

| 路径 | 说明 |
|---|---|
| `solutions/<方案ID>/` | 方案目录：dockerfiles/ tools/ config/ tests/ deploy/（布局见 22 号规范） |
| `common/` | 共享库：backup/config/render/version/build lib、`ts/`（TS 运维脚本）、`layered-image-build/`（分层构建引擎）、`deploy/`（部署安装器框架） |
| `docs/` | 顶层文档区（规范/方案设计/使用手册/需求/GAP/问题/tasks） |
| `.github/workflows/` | 流水线：devbox-ssh/ts/dsh/magpie-gw/mcp-gw-build + mirror-sync |
| `.github/config/` | 流水线配置（images-registry.yaml） |
| `develop/` | 部署配套目录（develop/devbox/workbuddy 等） |

## 3. 怎么用（面向使用者/刀口）

使用者无需克隆本仓库，直接拉镜像即可部署——入口是各方案的使用手册：

| 方案 | 使用手册（部署/配置/验证/升级/排障） | 一键部署 |
|---|---|---|
| devbox-ssh | [docs/使用手册/devbox-ssh-使用手册.md](docs/使用手册/devbox-ssh-使用手册.md) | `docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock ghcr.io/zeek-zhao/devbox-ssh:kit`（v22 方案五实施中） |
| devbox-gw | [docs/使用手册/devbox-gw-使用手册.md](docs/使用手册/devbox-gw-使用手册.md) | 同上（kit 镜像） |
| devbox-dsh | [docs/使用手册/devbox-dsh-使用手册.md](docs/使用手册/devbox-dsh-使用手册.md) | 同上（kit 镜像） |
| magpie-gw | [docs/使用手册/magpie-gw-使用手册.md](docs/使用手册/magpie-gw-使用手册.md) | 同上（kit 镜像） |
| mcp-gw | [docs/使用手册/mcp-gw-使用手册.md](docs/使用手册/mcp-gw-使用手册.md) | 同上（kit 镜像） |

## 4. 方案索引

| 方案 | 目录 | 定位 | 设计文档 |
|---|---|---|---|
| devbox-ssh | `solutions/devbox-ssh/` | 基座镜像（core→toolchain→base→ssh 分层）+ 部署编排面 | [devbox-ssh-01-方案总览](docs/devbox-ssh-01-方案总览.md) |
| devbox-gw | `solutions/devbox-gw/` | Tailscale sidecar（共享 netns） | [devbox-gw-01-方案总览](docs/devbox-gw-01-方案总览.md) |
| devbox-dsh | `solutions/devbox-dsh/` | DSH 应用层（深度求索 Harness 运行时） | [devbox-dsh-01-方案总览](docs/devbox-dsh-01-方案总览.md) |
| magpie-gw | `solutions/magpie-gw/` | Magpie 独立网关（模型/MCP/hub） | [magpie-gw-01-方案总览](docs/magpie-gw-01-方案总览.md) |
| mcp-gw | `solutions/mcp-gw/` | MCP 独立网关（四站 MCP 统一） | [mcp-gw-01-方案总览](docs/mcp-gw-01-方案总览.md) |
