# ai-docker · 多方案仓库

> 本仓库承载独立问题方案的规划、实现与测试，每个方案在
> `solutions/<方案ID>/` 下**目录隔离**。当前包含两条主线：
>
> - `devbox`（`solutions/devbox/`）：全栈随身开发容器镜像（产品目录）。
> - `workbuddy`（`develop/devbox/workbuddy/`）：基于 devbox 的沙箱托管部署外壳（Node 门户 + 启动/supervisor 脚本）。
>
> 历史方案 `repo-mirror-sync` 已于 2026-12-06 归档删除（本地归档 tag：
> `archive/repo-mirror-sync-20261206`），不再维护。

## 1. 全局规范

- [`AGENTS.md`](AGENTS.md)：Agent 全局工作规范，对本仓库所有 AI 会话生效（脚本边界、临时脚本治理、策略唯一来源、诚实性约束等）。
- [`.gitignore`](.gitignore)：版本控制边界（任意深度 `out/`、`local/`、`tmp/`、密钥永不入库）。
- **目录约定**：`solutions/<方案ID>/` 为产品/方案目录；`develop/<方案ID>/<子域>/` 为与之**一一对应**的部署配套目录（现例 `develop/devbox/workbuddy/`，即 devbox 方案的 WorkBuddy 托管外壳）。旧 `deploy/` 目录已废弃不再使用。测试一律随方案/部署目录（v10 起仓库根无测试文件；安装器测试见 `solutions/devbox/install/tests/`）。
- **⚠ 安全提示**：devbox 容器内 `dev` 用户可免密 sudo（`NOPASSWD:ALL`），等同容器 root；勿在不可信环境运行。

## 2. 方案索引

| 方案 ID | 路径 | 主题 | 状态 | 入口 |
|---|---|---|---|---|
| `devbox` | `solutions/devbox/` | 全栈随身开发容器镜像（产品目录） | 已发布（RD-001 v1.5）：Dockerfile 多阶段构建，预装 Node/Go/Python/DSH/Magpie/Tailscale/Xray/Caddy 等；`config/values.yaml` 为凭证唯一事实源；冒烟测试 `tests/{smoke,vpn,ts-lan}.bats` + 浏览器 E2E | [solutions/devbox/README.md](solutions/devbox/README.md) |
| `workbuddy` | `develop/devbox/workbuddy/` | DevBox 沙箱托管部署外壳（Node 门户 + 启动/supervisor 脚本） | 分支 `deploy/workbuddy` → 合并 main：门户统一鉴权 + 导航页 + 反代 DevBox + 监控 + VPN 订阅；脚本按 `config/profiles/*.env` 加载开关默认值。v8：凭证分场景、HomePage 三链接、DSH 默认信任 | [develop/devbox/workbuddy/README.md](develop/devbox/workbuddy/README.md) |

### DevBox 两种部署形态对照（W2-7）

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

每个方案目录内的固定结构（详细规则见该方案 `docs/04`）：

```
solutions/<方案ID>/
├── manifest.yaml        # 方案清单：全部文件与产物
├── docs/                # ISO 规划文档族
├── config/              # 策略唯一来源
├── tools/               # 脚本区（runtime/ 运行时 · build/ 构建 · ops/ 运维）
├── tests/               # 测试用例与测试入口
├── local/               # 临时脚本区（不入库，7 天到期删除）
└── out/                 # 运行产物区（不入库）
```

## 3. 快速开始

```bash
cd solutions/devbox
docker compose -p devbox up -d          # local profile 起容器
./tests/run-tests.sh devbox             # 冒烟 + VPN(VP1~VP4) + TS 局域网(TL1~TL5)
```

workbuddy 沙箱托管部署见 [`develop/devbox/workbuddy/docs/从零部署指南.md`](develop/devbox/workbuddy/docs/从零部署指南.md)。

## 4. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| 1.0.0 | 2026-11-27 | 初版：方案拆解、架构设计、需求规格、仓库规划、AGENTS.md、配置基线 |
| 1.1.0 | 2026-11-27 | 重构为多方案仓库：新增 manifest、tests、reports、AGENT.md |
| 1.2.0 | 2026-12-06 | 归档删除 `repo-mirror-sync` 方案（本地 tag `archive/repo-mirror-sync-20261206`）；仓库收敛至 devbox/workbuddy 两条主线；v8 凭证分场景/HomePage 三链接/VPN 测试 |