# tailscale 节点管理工具（magpie-gw 移植版）

> **来源**：移植自 zeek-zhao/ai-tools `tailscale/`（scripts 6 件 + tests 15 用例；2026-12-12 v20-P3 方案四）。
> **与原仓差异**：① `.dev.vars` 可选——部署形态下 `TS_API_KEY`/`TS_AUTHKEY` 由 deploy-up.sh 从备份 state 渲染注入环境变量，独立调试才需本目录 `.dev.vars`；② 未移植 `docker-compose.yml`/`www`（本方案有自己的 compose 栈）；③ tests 为 live 用例（真实 tailnet），不进 CI，手动 `tests/run-tests.sh` 执行。
> **create-node.sh 语义（方案三批示）**：固定名注册；同名冲突时**非本机同名 → Admin API 删除占用后重建**（控制面延迟重试 1–60s），本机同名 → 直接复用身份。
> **迁移说明（2026-12-14 Wave-0 W0-2，见 docs/tasks/实施计划-v2-20261214.md §5.5）**：六件实现已迁至仓库 `common/ts/`，本目录 `scripts/` 六件改为薄壳（仅转发到 `common/ts/` 对应文件，参数原样透传，函数签名与调用约定不变）。统一命令行入口为 `common/ts/ts-cli`（up/down/status/list-devices/expire/authorize/rename/routes/create-node/find-device/remove-node）；离线测试在 `common/ts/tests/`（`bash run-tests.sh`）。

# tailscale

Tailscale 节点全生命周期管理工具：指定名称注册、同名冲突处理、状态/IP/在线查询、上线、下线、删除，附 docker sidecar 部署件与 bats 集成测试。

> 适用环境：Linux（Ubuntu/systemd）与 Docker（`tailscale/tailscale` 镜像 + sidecar 模式）；Windows 方案见 `docs` 章节附录（暂挂起）。
> 重要前提：Tailscale 控制面存在传播延迟（1~60s，极端数分钟），所有查询/删除后重建的脚本均内置重试等待。

## 目录导览

| 位置 | 内容 |
| --- | --- |
| `README.md` | 本文件：方案、用法、测试（完整文档） |
| `scripts/lib.sh` | 公共函数：`.dev.vars` 加载、Admin API 封装、重试 |
| `scripts/create-node.sh` | 创建节点（指定名称），含同名冲突处理：非本机同名 → API 删除后重建 |
| `scripts/find-device.sh` | 按名称查节点 ID（带控制面延迟重试） |
| `scripts/up.sh` / `down.sh` | 节点上线 / 下线 |
| `scripts/remove-node.sh` | 从 tailnet 删除节点（释放名称） |
| `scripts/deploy-compose.sh` | docker compose 启停封装 |
| `docker-compose.yml` | 部署件：tailscale 容器（sidecar 持有身份）+ ubuntu-app 网页测试服务 |
| `www/index.html` | Web 连通性测试页（:8080） |
| `tests/tailscale.bats` | 15 个集成测试用例（bats） |
| `tests/run-tests.sh` | 多轮回归入口：`./run-tests.sh [轮数]` |
| `.dev.vars` | 密钥与测试常量（遵循仓库 AGENTS.md 密钥约定） |

## .dev.vars

```text
TS_API_KEY=<admin api token>      # Admin API（跨机器查询/删除节点）
TS_AUTHKEY=<auth key>             # 注册免交互
TS_TEST_CONTAINER=ts-docker-node  # bats: 被测容器名
TS_TEST_PEER_NAME=RSZ-ED-SVR146   # bats: peer 节点名（如宿主机节点）
```

## 快速开始

### 1. Docker 部署（sidecar 模式）

```bash
cd tailscale
# 编辑 .dev.vars 填入 TS_AUTHKEY
./scripts/deploy-compose.sh up
# 验证
docker exec ts-docker-node tailscale ip -4
# 网页测试（tailnet 内任意机器）
# http://<容器100.x IP>:8080
```

架构：`ts-docker-node` 持有 `ts_state` 卷维护节点身份；`ubuntu-app` 通过
`network_mode: "service:ts-docker-node"` 共享网络栈（业务容器不装 tailscale，
重建不影响节点身份；`ports` 必须写在 ts-docker-node 上）。

### 2. Linux 主机（systemd）

```bash
sudo ./scripts/create-node.sh --name <节点名>            # 注册/同名冲突处理
./scripts/find-device.sh <节点名>
sudo ./scripts/up.sh / down.sh
./scripts/remove-node.sh <节点名>                        # API 删除释放名称
```

## 节点创建与同名冲突处理（核心流程）

1. 本机已注册且同名 → 直接复用，不重建；
2. 查询 tailnet 中同名节点（带重试规避控制面延迟）；
3. 排除本机 ID 后，其余同名节点走 Admin API `DELETE /device/<id>`；
4. 等待删除传播（15s）后重新注册。

名称约束：仅字母、数字、连字符。

## 获取机器信息

```bash
tailscale ip -4                                   # 本节点 100.x IP
tailscale status --json | jq '.Self'              # 名称/ID/Online/IP/KeyExpiry
tailscale status --json | jq '.Peer[] | {HostName, Online, TailscaleIPs}'
tailscale ping <对端IP>                            # 真实连通性（Online≠可达）
```

> `Online` 状态受控制面延迟影响，判断真实连通性以 `tailscale ping` 为准。

## 上线 / 下线 / 删除

| 操作 | 命令 | 说明 |
| --- | --- | --- |
| 上线 | `sudo tailscale up`（或 `scripts/up.sh`） | down 后恢复；`systemctl enable --now tailscaled` 自启 |
| 下线 | `sudo tailscale down`（或 `scripts/down.sh`） | 保留身份可随时 up |
| 注销 | `sudo tailscale logout` | 本机退出，网络侧条目仍在 |
| 删除 | `scripts/remove-node.sh <名称>` | Admin API 删除，释放名称；Console 亦可手动删 |

## 运维注意事项

1. **控制面延迟**：注册/删除/改名后 API 与 peer 列表刷新有 1~60s 延迟，自动化必须带重试；
2. **IP 不保证稳定**：删除重建同名节点会分配新 100.x 地址，服务依赖请用 MagicDNS 名称；
3. **密钥过期**：`Self.KeyExpiry` 临近会自动掉线，巡检需覆盖；
4. **Docker 垃圾节点**：未持久化 state 的容器每次重建产生新节点，须用 API 定期清理；
5. **升级窗口**：apt/镜像升级会重启守护进程短暂掉线。

## 测试（bats 集成测试）

前提：docker 容器已按上节部署且在线；`.dev.vars` 已配置；`bats`、`jq`、`curl` 可用。

```bash
cd tailscale/tests
./run-tests.sh        # 单轮 15 用例
./run-tests.sh 3      # 多轮回归
```

用例覆盖：在线状态、IP 格式、双向 peer 可见性、双向 `tailscale ping`（含延迟重试）、
find-device.sh、Admin API 列表、KeyExpiry、down/up 循环、容器重启持久化（ID+IP 不变）、
临时节点创建→API 删除→名称释放闭环、同名排除逻辑。

回归记录：2026-12-07 连跑 3 轮 45/45 通过（见 git 历史）。已修复的坑：
API 设备名为小写 DNS 名，`startswith` 匹配需 `ascii_downcase`。

## Windows（挂起）

CLI 与 Linux 一致（管理员 PowerShell），无 `--operator` 机制；服务名 `Tailscale`；
JSON 解析用 `ConvertFrom-Json`。完整差异说明待后续任务补充。
