# ai-docker · 多方案仓库

> 本仓库承载独立问题方案的规划、实现与测试，每个方案在
> `solutions/<方案ID>/` 下**目录隔离**。当前包含两条主线：
>
> - `devbox`（`solutions/devbox/`）：全栈随身开发容器镜像（产品目录）。
> - `workbuddy`（`develop/devbox/workbuddy/`）：基于 devbox 的沙箱托管部署外壳（Node 门户 + 启动/supervisor 脚本）。
>
> 历史方案 `repo-mirror-sync` 已于 2026-12-06 归档删除（本地归档 tag：
> `archive/repo-mirror-sync-20261206`），不再维护。

## 1. 全局规范与目录约定

- [`AGENTS.md`](AGENTS.md)：Agent 全局工作规范（脚本边界、临时脚本治理、策略唯一来源、诚实性约束）。
- [`.gitignore`](.gitignore)：版本控制边界（任意深度 `out/`、`local/`、`tmp/`、密钥永不入库）。
- **目录约定**：`solutions/<方案ID>/` 为产品/方案目录；`develop/<方案ID>/<子域>/` 为与之**一一对应**的部署配套目录。旧 `deploy/` 目录已废弃不再使用。测试一律随方案/部署目录（v10 起仓库根无测试文件）。
- **⚠ 安全提示**：devbox 容器内 `dev` 用户可免密 sudo（`NOPASSWD:ALL`），等同容器 root；勿在不可信环境运行。

## 2. 仓库地图（东西在哪）

| 目录 | 职责 | 关键入口 |
|---|---|---|
| `solutions/devbox/` | devbox 镜像方案：Dockerfile + 配置 + 工具 + 测试 + 安装器 | [README](solutions/devbox/README.md) |
| `solutions/devbox/install/` | 一键安装器（免克隆仓库，拉 GHCR 镜像即用；local/workbuddy 双形态） | `install.sh`、示例 [install.env.example](solutions/devbox/install/install.env.example)、契约测试 `install/tests/install.bats` |
| `solutions/devbox/config/` | 配置唯一来源：`values*.yaml`（凭证）、`manifest.yaml`（渲染清单）、`profiles/*.env`（场景开关）、`plugin-sources.yaml`（插件权威源） | 凭证渲染见 [security-ops](solutions/devbox/docs/guides/security-ops.md) |
| `solutions/devbox/tools/` | 脚本区，三层：`runtime/`（容器运行时）、`build/`（构建期插件清单生成）、`ops/`（升级/巡检） | [maintenance](solutions/devbox/docs/guides/maintenance.md) |
| `solutions/devbox/tests/` | 容器内测试：`run-tests.sh` + smoke/vpn/ts-lan/mounts.bats + `ts/`（TS 隔离测试） | [testing](solutions/devbox/docs/guides/testing.md) |
| `solutions/devbox/docs/` | 方案文档族（ISO 受控）+ [archive/plans](solutions/devbox/docs/archive/README.md) 历史任务书归档 | [文档总索引](solutions/devbox/docs/README.md) |
| `develop/devbox/workbuddy/` | WorkBuddy 托管部署外壳：portal 门户 + 启动/supervisor 脚本 + 部署测试 | [README](develop/devbox/workbuddy/README.md) |
| `develop/devbox/local/` | 本地部署外壳（compose/env/start/stop + 契约测试） | [README](develop/devbox/local/README.md) |
| `.github/workflows/devbox-build.yml` | CI：构建推送 GHCR + 扫描门禁 + 冒烟/E2E + 周维护 | 触发 main push / 手动 / 每周 schedule |

## 3. 怎么用（三张速查表）

### 3.1 安装

| 方式 | 命令 | 说明 |
|---|---|---|
| 交互安装 | `curl -fsSL https://raw.githubusercontent.com/zeek-zhao/ai-docker/main/solutions/devbox/install/install.sh \| sh` | 免克隆仓库；有 TTY 走向导 |
| 非交互 | `cp solutions/devbox/install/install.env.example install.env && sh install.sh -f install.env --non-interactive` | CI/自动化；`--profile local\|workbuddy` 选形态 |
| 本地外壳 | `develop/devbox/local/scripts/start.sh` | compose 拉镜像直起，`DEVBOX_IMAGE` 可锁 digest |

### 3.2 镜像与升级

| 事项 | 说明 |
|---|---|
| 唯一镜像来源 | `ghcr.io/zeek-zhao/devbox`（CI 构建推送；标签 `<YYYYMMDD-HHmm>` + `latest`） |
| 生产部署 | 建议 `DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox@sha256:<digest>` 锁 digest（安装完成会打印实际 digest） |
| 升级 | 真升级须重建镜像（CI 手动触发）；容器内 `upgrade.sh` 仅运行期探测，**重建即回滚**，见 [upgrade](solutions/devbox/docs/guides/upgrade.md) |
| 版本查询 | 镜像内 `/opt/devbox/versions.json`（DSH/Node/Magpie + 构建时间），LABEL `org.opencontainers.image.revision` 反查 commit |
| 本地构建调试 | `solutions/devbox/scripts/build.sh`（仅调试用） |

### 3.3 配置与测试

| 事项 | 位置 |
|---|---|
| 凭证唯一事实源 | `solutions/devbox/config/values.yaml`（不入库；异地备份见 [security-ops](solutions/devbox/docs/guides/security-ops.md)） |
| 场景开关 | `solutions/devbox/config/profiles/{local,workbuddy}.env` |
| 插件清单权威源 | `solutions/devbox/config/{dsh,magpie}/plugin-sources.yaml`（生成物不入库，构建期动态生成） |
| 容器内测试 | `cd solutions/devbox && ./tests/run-tests.sh devbox`（冒烟 + VPN + TS 局域网 + 挂载） |
| TS 隔离测试 | `solutions/devbox/tests/ts/run-ts-tests.sh --offline`（未接真实 tailnet） |
| 真机验收清单 | `solutions/devbox/tests/REAL-HOST.md` |
| 门户侧 E2E | `develop/devbox/workbuddy/tests/browser-e2e.py`（CI main 触发） |

## 4. 方案索引

| 方案 ID | 路径 | 主题 | 状态 | 入口 |
|---|---|---|---|---|
| `devbox` | `solutions/devbox/` | 全栈随身开发容器镜像（产品目录） | 已发布（RD-001 v1.5）：Dockerfile 多阶段构建，预装 Node/Go/Python/DSH/Magpie/Tailscale/Xray/Caddy 等 | [solutions/devbox/README.md](solutions/devbox/README.md) |
| `workbuddy` | `develop/devbox/workbuddy/` | DevBox 沙箱托管部署外壳（Node 门户 + 启动/supervisor 脚本） | 门户统一鉴权 + 导航页 + 反代 DevBox + 监控 + VPN 订阅；脚本按 `config/profiles/*.env` 加载开关默认值 | [develop/devbox/workbuddy/README.md](develop/devbox/workbuddy/README.md) |

### DevBox 两种部署形态对照

devbox 镜像支持两种形态，由 `install.sh --profile <name>` 选择（默认 `local`）：

| 维度 | `local`（本地直连） | `workbuddy`（沙箱托管） |
|---|---|---|
| 入口 | Caddy `:8080` 直连，`http://<LAN IP>:8080/` | 反向代理 + Node 门户（portal） |
| 鉴权 | auth-gate 登录（容器内 Go authgate，仅 `/login` `/verify`） | portal L2 登录 + sharecode L1 网关双层 |
| portal | 无 | 有（导航页 + 监控 + VPN 订阅） |
| sharecode | 无 | 有（公网分享码） |
| VPN | 开（`ENABLE_VPN=1`，本地保留 Xray 代理） | 开（`ENABLE_VPN=1`） |
| profile 文件 | `config/profiles/local.env` | `config/profiles/workbuddy.env` |
| 宿主挂载 | 仅 data/config/tailscale，无宿主根 | 可选 `compose.workbuddy.yml` 叠加浏览目录（禁止 `/`） |

workbuddy 沙箱托管部署见 [`develop/devbox/workbuddy/docs/从零部署指南.md`](develop/devbox/workbuddy/docs/从零部署指南.md)。

## 5. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| 1.0.0 | 2026-11-27 | 初版：方案拆解、架构设计、需求规格、仓库规划、AGENTS.md、配置基线 |
| 1.1.0 | 2026-11-27 | 重构为多方案仓库：新增 manifest、tests、reports、AGENT.md |
| 1.2.0 | 2026-12-06 | 归档删除 `repo-mirror-sync` 方案；仓库收敛至 devbox/workbuddy 两条主线；v8 凭证分场景/HomePage 三链接/VPN 测试 |
| 1.3.0 | 2026-12-06 | v10 重写为仓库地图（D11）：目录职责表 + 安装/镜像/配置测试三张速查表；测试随方案目录无例外（D1）；安装器归位 `solutions/devbox/install/`（D1~D3） |
