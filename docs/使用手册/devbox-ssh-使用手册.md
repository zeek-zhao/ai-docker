# devbox-ssh 使用手册

> 版本：v2.0（v22 骨架版） · 日期：2026-12-15 · 作者：zeek.zhao（AI 执行）
> 读者定位：拿到镜像/容器的使用者（刀口原则，见 docs/24-使用手册编写规范）。
>
> **待阶段二按 docs/24-使用手册编写规范 重写完善**：本版为 v22 结构骨架迁移——7 章刀口大纲已就位，原 10 章内容与原 guides/ 各篇**原样归入**对应章（整篇并入、未逐句改写，章节内编号沿旧文）；方案内路径引用（如 `tools/v21/verify`）待阶段二统一按「读者只有镜像/容器」口径改写。

## 章节映射（v21 → v22）

| v22 章 | 来源 |
|---|---|
| 1 你将得到什么 | 原 §1 方案是什么 + §2 前置条件 |
| 2 一键部署 | 原 §3 获取部署脚本 + §4.1~4.3 oneclick |
| 3 非交互部署 | 原 §4.4~4.5 compose 手动/遗留入口 + §5 配置详解 |
| 4 部署后验证 | 原 §6 + 原 guides/testing.md |
| 5 日常使用 | 原 §7 + 原 guides usage / caddy-proxy / development / file-share / maintenance / security-ops / tailscale-access / vpn-xray |
| 6 升级与回滚 | 原 §8 + 原 guides/upgrade.md |
| 7 故障排查 | 原 §9 + docs/问题/ 四篇 |
| 附录A 需求项验收对照表 | 原 §10 |

---

## 1 你将得到什么


### 1.1 定位

devbox-ssh（代号 IMG-V21）是一个**单容器 SSH 基座方案**：一个容器里装齐

- Caddy 统一页面入口（https 自签）
- File Browser 文件共享（数据视图 `/file-share/` + 只读系统视图 `/sys-share/`）
- ttyd Web 终端（`/term/`）
- HomePage 导航首页（`/`）
- VPN：Xray VLESS-WS / VLESS-XHTTP（`/vless`、`/vws`）
- sshd（SSH 登录，可选对外发布）
- 各服务的登录凭证（UI 登录即各服务凭证，v21 无独立会话门，m25967）

**明确不含**：Magpie、Tailscale、DSH——它们归 devbox-dsh / devbox-ts / magpie-gw 方案。

### 1.2 形态

- 单服务 docker compose 编排（项目名 `-p devbox-ssh`，容器名默认 `devbox-ssh`，`DEVBOX_NAME` 可覆写）。
- **镜像内嵌全部方案文件**（配置模板、入口 `entrypoint`、工具 `tools/v21/`、测试 `tests/`），宿主侧部署面只有一个 compose 文件 + 一个生成的配置文件。
- **唯一配置源**：`/etc/devbox/config.yaml`（容器内路径，宿主侧默认 `deploy/generated/config.yaml`，只读挂载）。一切启动只读该文件，重建即重初始化。
- **最小暴露**：默认只发布 Caddy 页面端口 8443；SSH 可选发布。备份仓模式零挂载（仅配置文件 ro 挂载）。

### 1.3 端口表

| 层次 | 端口 | 用途 | 发布策略 |
|---|---|---|---|
| 宿主发布 | **8443**（`WEB_PORT` 默认值） | Caddy 统一页面入口（https 自签） | 唯一必开 |
| 宿主发布 | 22 → 宿主 `SSH_PUBLISH`（如 `0.0.0.0:2222`） | SSH 登录 | 可选，默认不发布 |
| 容器内回环 | 8443 | Caddy（单端口反代全部页面服务） | 不直接发布 |
| 容器内回环 | 3000 | HomePage（`/` 兜底路由） | 仅回环 |
| 容器内回环 | 8081 | FileBrowser 数据视图（`/file-share/`，读写） | 仅回环 |
| 容器内回环 | 8082 | FileBrowser 系统视图（`/sys-share/`，只读） | 仅回环 |
| 容器内回环 | 7681 | ttyd Web 终端（`/term/`） | 仅回环 |
| 容器内 | 22 | sshd | 经 `SSH_PUBLISH` 可选发布 |
| 容器内回环 | 10000 | Xray VLESS-WS（`/vless`） | 仅回环 |
| 容器内回环 | 10001 | Xray VLESS-XHTTP（`/vws`） | 仅回环 |

> 端口避让口径（方案书 D4）：默认 8443，因为 8000 已被 magpie-gw 占用、8080 是旧两容器栈。改端口用 `--web-port`（oneclick）或 `network.web_port`（config.yaml），宿主发布与容器监听同端口（compose `"${WEB_PORT:-8443}:${WEB_PORT:-8443}"`）。

---


### 2.1 宿主要求

| 项目 | 要求 |
|---|---|
| 操作系统 | Linux 宿主（oneclick/verify 薄壳为 bash 脚本，依赖 `docker`、`curl`、`awk` 等常规工具，无其他依赖——见 `docs/人工验收指引.md` 口径） |
| Docker | Docker Engine + docker compose v2 插件（compose 命令形态 `docker compose`） |
| 网络 | 能拉取 ghcr.io 镜像；使用备份仓模式时能访问 api.github.com |
| 端口 | 8443（或自定义 `--web-port`）未被占用；如发布 SSH，目标宿主端口空闲 |
| bash / curl / git | bash 运行一键脚本；curl 供宿主冒烟；git 仅供 clone 本仓库 |

### 2.2 依赖镜像

| 镜像 | 用途 | 取值依据 |
|---|---|---|
| `ghcr.io/zeek-zhao/devbox-ssh:latest` | 部署主镜像（compose 默认 `DEVBOX_IMAGE`，`pull_policy` 默认 `always` 自动拉新） | `docker-compose.yml` / `config/images-registry.yaml` |
| `ghcr.io/zeek-zhao/devbox-ssh-kit:latest` | 离线分发 kit（仅分发形态，生产链不经 kit——docs/18 拍板） | `deploy-kit/Dockerfile` / images-registry |
| `ghcr.io/zeek-zhao/devbox@sha256:0f460c9717f4112b5e7532045d40088aba838000735194fed0fa91825d8cb5fa` | 构建 app 层的 base 层（digest 冻结，**仅自建镜像时需要**） | `layered/config/layers.yaml` BASE_LAYER_TAG |

镜像 tag 系（`config/images-registry.yaml` 现状）：`latest`（main，当前 stable 口径）、`YYYYMMDD` 快照、`dev-<分支>`（分支 push）、`dev-<编号>-merge`（PR 通道）。自建镜像内容 tag 形如 `devbox-ssh:app-<hash12>`，滚动别名 `devbox-ssh:app`（`layered/config/layers.yaml`）。

### 2.3 凭证清单及放置路径

| 凭证 | 何时需要 | 放置方式 |
|---|---|---|
| `GH_TOKEN`（GitHub PAT） | 备份仓模式拉取配置、或本地模式推送备份仓时 | `-e GH_TOKEN=…` 挂入 `docker run` / compose 环境变量；**不落盘**。需对备份仓私有仓有 Contents 读（拉取）/读写（推送）权限 |
| config.yaml 本体 | 所有模式 | 含全部明文凭据（dev/root 密码、VPN UUID）。宿主侧落位 `deploy/generated/config.yaml`（init 生成，权限 600），容器内只读挂载为 `/etc/devbox/config.yaml`。**严禁提交入库**（方案 `.gitignore` 已排除相关路径；`config.example.yaml` 仅占位） |

token 缺省时的四级解析（`common/backup-lib.sh` `bk_token`，镜像内经 `lib/backup-lib.sh` 薄壳转发）：环境变量 `GH_TOKEN` → `GITHUB_TOKEN` → `deploy.gh_token` 配置项 → `deploy/gw-deploy.env` 的 `GH_TOKEN=` → `BK_TOKEN_FILE` 文件。常规部署只依赖 `-e GH_TOKEN` 挂入即可。

---


---

## 2 一键部署


```bash
git clone https://github.com/zeek-zhao/ai-docker.git
cd ai-docker/solutions/devbox-ssh
```

部署入口都在本目录内（`deploy/oneclick.sh`、`deploy/verify.sh`、`docker-compose.yml`），无需额外安装步骤。

---


### 4.1 首选入口：`deploy/oneclick.sh`

v21 单容器生产链的一键部署+自动验收入口（交互选模式；宿主运行）：

```bash
cd solutions/devbox-ssh

# 方式 A：本地随机密码（推荐首次部署；init 自动生成并逐项确认，可选推送备份仓）
bash deploy/oneclick.sh --mode local --stop-old

# 方式 B：备份仓配置（从 <owner>/<repo> 拉取既有唯一配置源）
GH_TOKEN=ghp_xxx bash deploy/oneclick.sh --mode backup \
  --backup-repo owner/devbox-backup --backup-path devbox-ssh/config.yaml --stop-old

# 非交互（CI/无人值守）：环境变量 NONINTERACTIVE=1（local 模式补 --yes 全随机）
NONINTERACTIVE=1 GH_TOKEN=ghp_xxx bash deploy/oneclick.sh --mode local
```

脚本内部流程：停旧栈（仅 `--stop-old`）→ `docker run` 镜像内 `tools/v21/init` 生成/拉取配置到 `deploy/generated/config.yaml` → `docker compose -p devbox-ssh up -d --force-recreate` → 轮询等待 healthy（60 次 × 2 秒，超时即失败退出）→ 容器内 `verify` 分服务自检 → 宿主冒烟（`https://127.0.0.1:<WEB_PORT>/login` 期望 200/302）→ 打印访问清单（面板 URL、打码凭证、SSH 状态、回滚提示）。

### 4.2 oneclick 参数表

| 参数 | 默认 | 含义 |
|---|---|---|
| `--mode local\|backup` | 交互询问；非交互缺省 `local` | 部署模式：本地随机密码生成 / 备份仓拉取配置 |
| `--backup-repo <owner/repo>` | 无（backup 模式必填） | 备份仓库（不填即退出，方案书 D5 口径） |
| `--backup-path <path>` | 无（backup 模式必填） | 仓内配置文件路径，惯例 `devbox-ssh/config.yaml` |
| `--backup-branch <branch>` | `main` | 备份仓分支 |
| `--web-port <port>` | `8443` | 对外页面端口（宿主发布=容器监听） |
| `--ssh-publish <host:port>` | 空（不发布） | SSH 对外发布，如 `0.0.0.0:2222` |
| `--stop-old` | 关 | 先移除旧栈容器（devbox / devbox-ts / devbox-magpie / devbox-ts-cleanup）与 `devbox*` 网络 |

### 4.3 oneclick 环境变量表

| 变量 | 默认 | 含义 |
|---|---|---|
| `GH_TOKEN` | 空 | 备份仓模式/推送必需；容器经 `-e` 挂入 |
| `NONINTERACTIVE` | `0` | `=1` 非交互（local 模式追加 `--yes` 全随机） |
| `DEVBOX_IMAGE` | `ghcr.io/zeek-zhao/devbox-ssh:latest`（可被 `REG_OWNER` 推导覆盖 owner 段） | 部署镜像 |
| `DEVBOX_NAME` | `devbox-ssh` | 容器名（compose `container_name`/`hostname` 同源） |


---

## 3 非交互部署

### 4.4 备选：docker compose 手动部署

```bash
cd solutions/devbox-ssh

# 备份仓模式（README 口径）：先 init 拉取配置，或直接让 compose 传参
CONFIG_REPO=owner/backup CONFIG_PATH=devbox-ssh/config.yaml GH_TOKEN=xxx \
  docker compose -p devbox-ssh up -d

# 本地模式：先在容器里 init 生成本地配置，再挂载启动
docker run --rm -it -e GH_TOKEN=xxx ghcr.io/zeek-zhao/devbox-ssh:latest init
CONFIG_FILE=/绝对路径/devbox-config.yaml docker compose -p devbox-ssh up -d
```

compose 消费的环境变量（`docker-compose.yml` 实况）：

| 变量 | 默认 | 含义 |
|---|---|---|
| `DEVBOX_IMAGE` | `ghcr.io/zeek-zhao/devbox-ssh:latest` | 主镜像 |
| `PULL_POLICY` | `always`（本地/CI 覆盖镜像时 install 渲染 `missing`） | 拉取策略 |
| `DEVBOX_NAME` | `devbox-ssh` | 容器名与主机名 |
| `WEB_PORT` | `8443` | 唯一必开页面端口 |
| `SSH_PUBLISH` | 空（不发布） | SSH 发布映射（`<host:port>:22`） |
| `CONFIG_FILE` | `./deploy/generated/config.yaml` | 宿主侧配置文件（ro 挂到 `/etc/devbox/config.yaml`） |
| `DEVBOX_CONFIG` | `/etc/devbox/config.yaml` | 容器内配置路径 |
| `GH_TOKEN` | 空 | 备份仓拉取/推送 |
| `CONFIG_REPO` / `CONFIG_PATH` / `CONFIG_BRANCH` | 空 / `devbox-ssh/config.yaml` / `main` | 备份仓定位（init 交互同样读取） |
| `CONFIG_FROM_BACKUP` | 空 | compose 注释口径「=repo 时启动前先拉取」；当前树的拉取通道是镜像内 `init`/`config-fetch`（04-config 提示文本引用此变量），预留开关 |
| `TZ` | `Asia/Shanghai`（compose 固定） | 时区 |

健康检查（compose 内建）：`curl -sk https://127.0.0.1:<WEB_PORT>/login` 期望 `200|302`；间隔 30s、超时 5s、重试 3 次；`restart: unless-stopped`。

### 4.5 遗留入口说明（勿用于 v21）

`solutions/devbox-ssh/deploy-up.sh` 是 v17–v20 **旧两容器栈**编排（消费 `deploy-state.yaml`、引用 MAGPIE_*/TS_* 变量），登记 GAP-11；v21 单容器生产链**不经此入口**。三入口职责对照见 `README.md`「部署入口与自检」节：`deploy/oneclick.sh`=一键部署首选，`deploy-kit/`=离线分发形态（`installer/install.sh`，生产=部署壳、kit 仅分发），`deploy-up.sh`=遗留。

---


### 5.1 唯一配置源原则

- 运行时一切配置只读 `/etc/devbox/config.yaml`（入口 `entrypoint` 第一段 `load_config` 04-config 加载；缺文件直接报错退出并提示 `docker run --rm -it <image> init`）。
- 配置来源二选一（`tools/v21/init`）：**备份仓**（确认 repo/path，不给即退出；`config-fetch` 拉取）或**本地**（随机密码逐项确认可改 → 生成 600 权限文件 → 可选 `config-push` 推送，推送后回读 sha256 比对保证本地 ≡ 远端）。
- 变更配置后用 `config-push` 同步备份仓（哈希比对）；换机/重建走 `init` 备份仓模式或 restore L4。

### 5.2 config.yaml 字段表（schema 见 `config/config.example.yaml`，读取实况见 `entrypoint.d/04-config.sh`）

| 字段 | 默认/示例 | 含义 |
|---|---|---|
| `identity.name` | `devbox` | 实例身份名 |
| `network.web_port` | `8443` | 对外唯一页面端口（宿主发布 = 容器同端口） |
| `network.ssh_bind` | `""`（空） | SSH 对外绑定 `"0.0.0.0:2222"`；**空=不发布** |
| `network.hosts` | 列表（如 LAN IP、主机名、域名通配） | Caddy 多站点地址列表；空=端口通配回落。列表并入证书 SAN（IP 项→IP:、域名项→DNS:），变更即幂等重签 |
| `network.tls.mode` | `self-signed` | `self-signed`（自签固定证书，SAN 幂等）或 `none` |
| `auth.users[0]` | name=`dev` | dev 用户：`password`（面板/FileBrowser/SSH 密码登录共用）；`ssh_pubkey` 可选——**给了则 SSH 关闭密码登录（推荐）** |
| `auth.users[1]` | name=`root` | root 用户 `password` |
| `auth.portal_password` | 模板占位 `CHANGE_ME_portal` | 门户密码（示例模板字段；init 本地生成形态未写此项） |
| `services.filebrowser` | `true` | 文件共享开关 |
| `services.homepage` | `true` | 导航首页开关 |
| `services.terminal` | `true` | Web 终端开关 |
| `services.portal_auth` | `true` | 门户认证开关 |
| `services.vpn.enabled` | 模板 `true`；运行兜底 `false` | VPN（Xray）开关 |
| `services.vpn.uuid` | init 自动生成 UUID | VLESS 身份 |
| `services.vpn.sharecode` | `""` | 订阅分享码（可空） |
| `backup.repo` / `backup.branch` / `backup.path` | 空 / `main` / 空 | 备份仓定位（`config-fetch`/`config-push` 消费；可留空仅本地使用） |

init 本地生成的默认值实况（`tools/v21/init`）：密码用 `openssl rand -base64 18` 去符号取 20 位；`hosts` 默认探测出口 IP（`ip -4 route get 1.1.1.1` 的 src）；端口默认 8443（非数字回退 8443）；输出文件默认 `./devbox-config.yaml`、权限 600；SSH 绑定默认空。

### 5.3 配置相关文件清单

| 文件 | 角色 |
|---|---|
| `config/config.example.yaml` | 唯一配置源模板（入库仅占位，无真实凭据） |
| `config/values.default.yaml` | 镜像内置最小默认值（供渲染器在「无挂载配置」时兜底渲染 Xray/Caddy；敏感字段留空跳过） |
| `config/values.example.yaml` | 旧值文件模板（`cp` 成 values.yaml 填真值；含明文凭据禁止入库） |
| `config/manifest.yaml` | 系统配置落位声明（`entrypoint.d/20-render.sh` 经 render-config 消费；target 相对路径 + image/home 根基准） |
| `config/templates/`、`config/vpn/`、`config/homepage/` 等 | Caddy/Xray/Homepage 生成模板（gen-all 产物来源） |

> v21 口径：方案配置**只认 `/etc/devbox/config.yaml`**；values/manifest 属系统配置渲染链的清单与兜底，不承载方案部署参数。

---


---

## 4 部署后验证


### 6.1 一键脚本内建验证

`oneclick.sh` 已串完整验证链，尾部预期输出：

```text
healthy ✓
== verify（容器内分服务自检）
[verify] PASS caddy:入口直达
...
---------------- verify 汇总 ----------------
PASS=<n> FAIL=0
== 宿主冒烟
https /login → 200 ✓
== 部署完成 · 访问清单
  面板:   https://<宿主IP>:8443
  ...
```

任一 verify 项 FAIL → 汇总退出码 1、oneclick 失败退出（健康检查 60×2s 未 healthy 同样失败退出）。

### 6.2 手动自检命令

```bash
# 宿主薄壳（等价于 docker exec devbox-ssh /usr/local/share/devbox/tools/v21/verify）
bash deploy/verify.sh all

# 容器内直接调（Dockerfile.app 已软链 /usr/local/bin/devbox-verify；entrypoint 亦路由 verify）
docker exec devbox-ssh devbox-verify all

# 健康状态
docker inspect -f '{{.State.Health.Status}}' devbox-ssh      # 期望 healthy

# 宿主冒烟（与 oneclick/healthcheck 同口径）
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8443/login   # 期望 200 或 302
```

### 6.3 verify 子命令（`tools/v21/verify` 实况）

| 子命令 | 检查内容 |
|---|---|
| `caddy` | 入口 `https://127.0.0.1:<WEB_PORT>/` 返回 200；`network.hosts` 每项经 `curl --resolve` 多站点检查（200/302） |
| `direct` | 无会话门直达：`/` 200；`/file-share/` 200/302；`/term/` 200 |
| `filebrowser` | `127.0.0.1:8081` 在线；用 dev 密码打 JWT 登录接口验证 |
| `homepage` | `127.0.0.1:3000` 渲染 200；`services.yaml` 两层结构；href 非 127.0.0.1；页面含 DevBox 组名 |
| `terminal` | ttyd `127.0.0.1:7681/term/` 在线（200） |
| `ssh` | sshd 进程在；容器 22 端口 banner 为 `SSH-2.0` |
| `vpn` | config 未启用打印 `SKIP vpn`；启用则查 xray 进程 + 10000 监听 |
| `all` | 以上全部；任一 FAIL → 退出码 1 |

### 6.4 镜像内 bats 测试

测试随镜像（方案 AGENTS.md 口径）：镜像内 `tests/run-tests.sh` 即 `bats tests/`（宿主仓库内为 `solutions/devbox-ssh/tests/run-tests.sh`）。启动末尾 `verify_all` 结果写容器内 `/run/devbox/verify.log`。

---


> **原 guides/testing.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### TS-001 测试指南

> 文档编号：TS-001 · 版本：v1.0 · 日期：2026-12-01 · 作者：zeek.zhao（AI 维护） · 评审：需求方已确认（M32 全案） · 状态：已发布
> 修订历史
> | 版本 | 日期 | 变更 | 批准 |
> |---|---|---|---|
> | v1.0 | 2026-12-01 | 初版：Bats 33 项 + E2E 固化（M32 任务 3，承 BTS-001） | zeek.zhao |

#### 1. 测试分层
| 层 | 载体 | 运行环境 | 门禁 |
|---|---|---|---|
| 静态 | `sh -n` / B8.4/B8.6 静态断言 | 本地 | CI |
| 冒烟 | tests/*.bats 33 项 | CI 容器（非交互子集）+ pty 子集 LOCAL-ONLY | CI 非交互项 |
| E2E | agent-browser + Chrome 真实浏览器 E1~E8 | 本地远端终端 | 人工（TD-020） |

#### 2. 本地运行
```bash
# 前置：本地需有 docker + bats；pty 用例需 script 命令
cd solutions/devbox
bats tests/install.bats --filter "B7.4|B7.5|B8.4|B8.6"   # 非交互/静态项
bats tests/smoke.bats                                     # 需先起冒烟容器（CI 同款命令见 workflow）
# 注意：bats 文件不能用 bash -n 验证（@test 语法），直接跑 bats（M31 教训）
```
冒烟用例清单（33 项）与断言详见 `tests/smoke.bats` 的 @test 标题（B1.x 工具链 / B2.x 路由 / B3.x 凭证 / B4.x 服务编排 / B5.x tmuxs / B6.x 运维）。

#### 3. CI 门禁
`.github/workflows/devbox-build.yml`：push `ai-devbox`/`main` 触发 → build-and-push → scan → smoke-test（**前置校验镜像 digest，防旧 latest**，M31 教训）→ cleanup-ghcr；weekly-maintenance 周触发。失败先看 `Wait for web ready` 步骤（容器 Exited 多为 set -e 陷阱，见 DV-001 §4）。

#### 4. E2E 浏览器套件（E1~E8，M31 固化）
前置：远端终端 `nvm use v22.23.5` + agent-browser 0.45.0（`npm i -g agent-browser`）；冒烟实例 `devbox-e2e`（CI 同款 docker run 命令，端口 18080/12222）。

```bash
# E1 认证门：浏览器开 https://127.0.0.1:18080/login（--ignore-https-errors）
agent-browser open "https://127.0.0.1:18080/login" --session $S --ignore-https-errors
agent-browser snapshot -i --session $S          # 取表单 ref → fill dev / $DEV_PASSWORD → click 登录
# E3 DSH：token 取自容器 /run/devbox/dsh/url.txt → 开 /dsh/?token=…
#   断言：title=Chief — DeepSeek Harness，模型路由组可见（Magpie 集成）
# E4 Magpie：开 /magpie/ → Agents/Sessions/Library/Routing/Gateway 全导航
# E5 信任链：trusted-hosts.txt 行数 == /proc/$(pgrep -f 'dsh web')/cmdline 按 \0 分隔的 --trusted-host 个数
# E6 SSH：sshpass -p $DEV_PASSWORD ssh dev@127.0.0.1 -p 12222 'tmuxs dev; tmux ls'（zsh+四窗）
# E7 upgrade：容器内 upgrade.sh --check 双版本探测；重启分支日志写入成功（D1 修复验证）
# E8：SERVICES.md 凭证与实际登录一致
```
LOCAL-ONLY 原因：pty 用例（script/python pty）回放对位不稳定（TD-018 §5、TD-019 复验），CI 不可靠。

#### 5. 缺陷记录联动
E2E/冒烟发现缺陷 → 登记 `docs/issues/` R 编号 → 修复后在本文件补验证记录 → CH-001 同步。

#### 6. WP-004 双测试体系补充（2026-12-03）

| 测试 | 位置 | 覆盖 | 运行 |
|---|---|---|---|
| 反代 Location 单测（11 例） | `develop/devbox/workbuddy/tests/portal-location-rewrite.test.js` | Magpie settings/about 3xx 根路径 query/hash 改写（F1 回归） | `node develop/devbox/workbuddy/tests/portal-location-rewrite.test.js`（仓库根） |
| profile 加载（4 例） | `develop/devbox/workbuddy/tests/profile-load.test.sh` | profile 路径/默认值/显式优先/行尾注释 | `bash develop/devbox/workbuddy/tests/profile-load.test.sh`（仓库根） |
| 浏览器 E2E（CDP） | `develop/devbox/workbuddy/tests/browser-e2e.py` | 登录 + 8 页面渲染截图 + settings/about 专项（无浏览器 MCP 时的等价替代） | `python3 develop/devbox/workbuddy/tests/browser-e2e.py --base <URL> --sharecode <CODE> --password <PW> --magpie-key <KEY>` |
| 容器内冒烟（新增 B10×5） | `solutions/devbox/tests/smoke.bats` | Magpie 版本一致/插件清单合法/profile 内置/DSH bundles 防回归/`--magpie` 独立模式 | `tests/run-tests.sh`（容器内，共 44 例） |

> 关系：bats + Node/Shell 单测做构建/容器内快速自检；browser-e2e.py 做公网端到端（部署后）。

---

## 5 日常使用


### 7.1 入口与路由

浏览器访问 **`https://<宿主IP>:8443`**（自签证书，首次需信任/忽略告警）。Caddy 单端口路由（`config/vpn/Caddyfile` 实况）：

| 路径 | 服务 | 说明 |
|---|---|---|
| `/` | HomePage 导航首页 | 兜底路由（上游未起时 2s 重试后 503） |
| `/file-share/` | FileBrowser 数据视图 | 读写文件共享（`/file-share` 308 补斜杠） |
| `/sys-share/` | FileBrowser 系统视图 | 只读快照/只读 bind（容器根目录子集） |
| `/term/` | ttyd Web 终端 | https 自签 → secure context → tmux 拖选 OSC52 直进浏览器剪贴板 |
| `/vless`、`/vless/*` | Xray VLESS-WS | VPN 入口（容器内 10000） |
| `/vws`、`/vws/*` | Xray VLESS-XHTTP | VPN 入口（容器内 10001；XHTTP 仅 auto/默认模式可用） |
| `/login` | 健康检查目标 | healthcheck/冒烟用（期望 200/302） |

### 7.2 账号与凭证

- 账号：`dev` 与 `root`，密码在 `deploy/generated/config.yaml`（宿主）/ `/etc/devbox/config.yaml`（容器内）的 `auth.users` 段。oneclick 完成时打印凭证（末 4 位打码）。
- 各页面服务用各自凭证登录（v21 无独立会话门）。
- 容器内 `/run/devbox/SERVICES.md` 为启动生成的服务/凭证摘要产物（`80-services` 段渲染）。
- SSH：默认不对外发布；经 `--ssh-publish 0.0.0.0:2222` 发布后 `ssh -p 2222 dev@<IP>`；配置了 `ssh_pubkey` 则仅密钥登录。

### 7.3 常用操作

```bash
CN=devbox-ssh

# 看启动/运行日志
docker logs "$CN"

# 分服务自检（单个或全部）
bash solutions/devbox-ssh/deploy/verify.sh caddy
docker exec "$CN" devbox-verify all

# 改配置：编辑宿主侧 deploy/generated/config.yaml → 重建容器（ro 挂载改文件需重建/重启策略见 §8）
# 同步配置到备份仓（容器内执行；需 GH_TOKEN；回读 sha256 比对）
docker exec "$CN" config-push -r owner/backup -b main -p devbox-ssh/config.yaml

# 从备份仓拉配置（容器内或镜像一次性容器）
docker run --rm -e GH_TOKEN=xxx "$IMAGE" config-fetch -r owner/backup -b main -p devbox-ssh/config.yaml -o /etc/devbox/config.yaml

# 配置回环自证（人工验收 §2#7 口径）：push 后改一字段再 fetch，拉取内容与推送一致
```

VPN 客户端：VLESS 导入参数取 config.yaml 的 `services.vpn.uuid`，路径 `/vless`（WS）或 `/vws`（XHTTP），经 `https://<IP>:8443` 复用同一端口。

---


> **原 guides/usage.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### DevBox 整体使用指南

> 文档编号：GD-001 · 版本：v1.2 · 日期：2026-11-29 · 作者：zeek.zhao · 状态：已发布 · 维护章节：使用方法

#### 1 范围

本文档描述 DevBox（devbox 全栈随身开发容器）的获取、启动、访问与日常使用。

#### 2 规范性引用文件

- `docs/architecture/design.md`（AD-001，架构设计）
- `docs/guides/upgrade.md`（GD-002，升级流程）
- `docs/guides/maintenance.md`（GD-003，维护指南）

#### 3 术语和定义

| 术语 | 含义 |
|---|---|
| DevBox | 本工程交付的多阶段 Ubuntu 容器镜像及其运行实例 |
| 鉴权网关 | auth-gate（Go），为全部 Web 服务提供统一 Cookie 登录态 |
| fence | DSH/Magpie 自带的浏览器信任校验（Origin/X-Forwarded-Host），由 Caddy header_up 同源化解决 |

#### 3. 安装（install.sh 交互流程，M28 起强制交互）

所有选项必须人工交互确认；无可用终端（curl|sh 管道、CI）或读取 /dev/tty 失败时**明确报错并退出**，绝不静默回落默认值。`--yes/-y` 已移除（显式拒绝）。

交互问答（回车=确认默认值）：
1. WEB/SSH 端口（回车=8080/2222，占用自动 +1）
2. DEV_PASSWORD / ROOT_PASSWORD（回车=留空，启动生成 24 位随机，见 SERVICES.md；输入不回显）
3. PUBLIC_URL（默认 http://<宿主局域网IP>:<WEB_PORT>；NAT/远程环境必配）
4. ENABLE_TLS / ENABLE_DSH / ENABLE_MAGPIE / ENABLE_TAILSCALE（y/n，默认 1）
5. TS_HOSTNAME（多实例须唯一）/ MAGPIE_WEB_KEY（默认自动随机 16 位）/ TAILSCALE_API_KEY（回车=启动时读渲染产物）/ TZ

> 凭证类配置统一写在 `config/values.yaml`（唯一事实源），容器启动时由 `render-config` 渲染落位；不再需要 age 私钥。

完成后输出**配置摘要**：回车=开始、`e`=逐项重改、`q`=退出。跳问覆盖：`--env-key KEY=VAL`。
完成提示（M28/M29）：显示登录密码（DEV_PASSWORD，标注来源 自设/随机生成，写入 .env 固定不变）、DSH 登录链接、Magpie 链接、全部 HTTP/HTTPS 访问链接，以及**DSH 绑定信任来源清单**（探测到的 IP/域名逐个列举）。
Tailscale 自适应信任（M33/TD-021）：ENABLE_TAILSCALE=1 时启动后台探测：等待登录（最长 30s，不阻塞主流程）→ `tailscale status --json` 经 `ts-extract-hosts.sh`（jq）提取本机 Tailscale IP 与 MagicDNS 域名（去尾点）→ 写入 `/run/devbox/dsh/ts-hosts` 并持久化缓存 `/var/lib/devbox/ts-hosts.cache`（结束写 `.done` 标记）；DSH 启动等待探测落盘（非空或 done，上限 30s）后读取并入信任清单（为空回落缓存，再回落 100.x 网卡探测）。userspace 模式不支持 exit node 服务端（W5 已移除相关开关）。排查：`docker exec <实例名> cat /run/devbox/dsh/ts-hosts /var/lib/devbox/ts-hosts.cache`。
DSH 信任来源（M29）：容器启动自动收集 DSH_PUBLIC_URL/PUBLIC_URL host、容器全部 IPv4、tailscale0 的 100.x 地址、`DEVBOX_EXTRA_TRUSTED_HOSTS`（.env 可配，空格分隔，用于域名/公网 IP/ts.net FQDN/经代理访问的 Host），逐个以 `--trusted-host` 传给 dsh web（禁通配符/0.0.0.0）；清单落盘 `/run/devbox/dsh/trusted-hosts.txt`（宿主可见：docker exec <实例名> cat /run/devbox/dsh/trusted-hosts.txt）。检测到代理环境变量时启动日志提示将代理后地址加入额外信任项。
验证测试：`docker exec <实例名> bats /usr/local/share/devbox/tests/smoke.bats`（32 项）与 `docker logs <实例名> | grep entrypoint`。

#### 3.5 零仓库一键安装（M22，推荐形态）

```sh
curl -fsSL https://raw.githubusercontent.com/zeek-zhao/ai-docker/main/install.sh | sh
```

或从 [Release devbox-1.0.0](https://github.com/zeek-zhao/ai-docker/releases/tag/devbox-1.0.0) 下载 install.sh 离线运行。

- 自动推断：UID/GID、WEB/SSH 端口（占用自动 +1）、TS 主机名；密码留空=容器自动生成 24 位随机
- 可用环境变量覆盖：`HOST_UID/HOST_GID/WEB_PORT/SSH_PORT/ENABLE_TLS(默认 1)/ENABLE_DSH/ENABLE_MAGPIE/ENABLE_TAILSCALE/TS_HOSTNAME/DEVBOX_NAME`
- 凭证走 `config/values.yaml`（不入库，异地备份在 backup 仓 `devbox-workbuddy/`）；未提供时用镜像内置 `values.default.yaml`，VPN 开箱可用、家目录凭证跳过
- 装完凭证唯一视图：安装完成提示与容器启动日志均打印 `/run/devbox/SERVICES.md` 全文（TD-022/T1）；内含 Magpie `?k=`、DSH token 即用链接与 MagicDNS 完整链接；重跑 `docker exec devbox /usr/local/share/devbox/tools/runtime/gen-services-md.sh` 可刷新。代理/出口说明：docs/guides/caddy-proxy.md。
- 卸载：`./install.sh --uninstall`（仅卸载本脚本安装的实例，防误伤手工部署）

#### 4 快速开始（.env 集中配置，M15+）

```bash
git clone https://github.com/zeek-zhao/ai-docker && cd ai-docker/solutions/devbox
cp .env.example .env && vi .env     # 一次编辑全部参数（端口/开关/Tailscale/PUBLIC_URL…）
docker compose -p devbox up -d
```

`.env` 主要参数：`WEB_PORT`/`SSH_PORT`/`HOST_UID`(=id -u)/`HOST_GID`/`DEV_PASSWORD`(留空=自动生成 24 位随机)/`ENABLE_DSH`/`ENABLE_MAGPIE`/`ENABLE_TAILSCALE`/`PUBLIC_URL`/`MAGPIE_WEB_KEY`(留空=随机生成并持久化，TD-022/O2)。环境变量前缀传参（`WEB_PORT=9090 docker compose -p devbox up -d`）仍兼容且优先于 .env。

#### 5 访问入口（登录账号 dev / 密码见服务汇总文件）

| 入口 | 地址 | 说明 |
|---|---|---|
| 首页仪表盘 | `http://<宿主>:8080/` | 服务卡片导航 |
| Web 终端 | `http://<宿主>:8080/term/` | ttyd zsh（自动进入 tmux 田字格会话） |
| 文件共享 | `http://<宿主>:8080/file-share/` | filebrowser（scope=/home/dev/data） |
| DSH | `http://<宿主>:8080/dsh/` | 镜像内置，`ENABLE_DSH=1` 启用 |
| Magpie | `http://<宿主>:8080/magpie/` | 面板+网关，`ENABLE_MAGPIE=1` 启用；Magpie API 网关经 `/v1/*` 直通 |
| SSH | `ssh -p <SSH_PORT> dev@<宿主>` | dev 免密 sudo，root 禁登 |

首次访问任意网页入口会被重定向到 `/login`（统一登录态，Cookie 7 天）。

**凭证查询（密码随机生成，M15+）**：

```bash
docker exec devbox cat /run/devbox/SERVICES.md   # dev/root 密码、Magpie key、全部入口与密钥位置
docker exec devbox cat /run/devbox/dsh/url.txt   # DSH 免登 token 链接
```

注意：`DEV_PASSWORD` 留空时**每次容器重建都会重新生成随机密码**；固定密码请在 `.env` 显式设置。DSH/Magpie 的登录链接含 token/key。

#### 6 Tailscale 首启自动登录（D29，免重登录）

原理：auth key 明文写在 `config/values.yaml` 的 `devbox.tailscale.authKey`，容器启动时渲染到
`~/.config/devbox/tailscale-authkey`（0600），entrypoint 首启读取它登录；机器身份存命名卷，重建免重登录。

**一次性准备**：

1. 管理台生成 **reusable auth key**；
2. 写入 `config/values.yaml`：

```yaml
devbox:
  tailscale:
    authKey: "tskey-auth-xxxx"
    apiKey:  "tskey-api-xxxx"
```

**启用**：

3. `.env` 设 `ENABLE_TAILSCALE=1`（模板默认已开）；
4. `docker compose -p devbox up -d`（启动时自动渲染 authkey 落位，无需额外挂载任何密钥文件）。

**验证与行为**：

- 首启日志出现「Tailscale 首启：使用 auth key 登录」→「Tailscale 已连接（首次登录）」（`docker logs devbox | grep -i tailscale`）；
- 固定机器名 `TS_HOSTNAME`（默认 devbox，重名自动 -1 后缀）；自动广播出口节点（`--advertise-exit-node`，需管理台 approve 才生效）；
- 此后容器重启/重建：state 命名卷命中即免登录保持连接（日志「Tailscale 已连接（免登录）」）；state 失效自动回退 authkey 重登（R21）；
- 管理台访问：`http://<tailscale-ip>:8080/`，或 `tailscale status` 查看 IP；轮换流程见 `docs/guides/maintenance.md` §2。

##### 6.1 防重名自动清理（M17/T17.1）

`.env` 配置 `TAILSCALE_API_KEY`（管理台 → Settings → Keys → API access token）后，`docker compose up` 会先运行 `ts-cleanup` init 服务：调 Tailscale API 删除与 `TS_HOSTNAME` 同名（含 `-N` 后缀变体）的旧设备，再启动 devbox——重名后缀（devbox-1/devbox-2）不再累积。未配置 key 时跳过清理并警告，不阻塞启动。

##### 6.2 Magpie 配置还原（M17/T17.5）

Magpie 的插件/配置备份由其 auto-backups 自动完成并加密上传至备份仓；本工程提供**还原**：

```bash
docker exec devbox magpie-restore.sh          # 从 MAGPIE_BACKUP_REPO（.env，默认 zeek-zhao/backup）取最新密文
                                                    # 以 MAGPIE_BACKUP_PASSPHRASE（.env）解密 → 还原 ~/.config/magpie → 自动重启 magpie
docker exec devbox magpie-restore.sh --repo 您/备份仓 --no-restart
```

##### 6.3 dsh-market 数据还原（M17/T17.6）

```bash
docker exec devbox dshmarket-restore.sh       # 从 DSH_MARKET_GIST（.env，默认 gist d827b23db…）拉 tar.gz
                                                    # → 还原 ~/.dsh/profiles/web/.dsh-market/ → 重登 DSH Web 生效
```

#### 7 冒烟测试（Bats，BTS-001）

```bash
./tests/run-tests.sh            # 20 用例：软件版本/服务连通登录/凭证有效/动态文件真实可用
```

镜像内置 bats；测试计划见 `docs/plans/archive/21-测试计划-BTS-001.md`，用例 `tests/smoke.bats`（BDD：B1 软件/B2 服务/B3 凭证/B4 动态文件）。

#### 8 容器内预置能力速览

zsh(ys)+oh-my-zsh / tmux(oh-my-tmux+`tmuxs` 四预设 dev/ops/ai/write+临时 N 窗) / vim 9.1(websimple+中文帮助) / nvim(LazyVim) / node LTS+pnpm+bats / Go / rg / lf / yq / hadolint / repo / dsh CLI / magpie CLI / bun / `tools/upgrade.sh`（运行期升级）与 `tools/plugin-version-match.sh`。

#### 9 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.2 | 2026-11-29 | §6.1 Tailscale 防重名自动清理（TAILSCALE_API_KEY）；§6.2 Magpie 还原；§6.3 dsh-market 还原（M17） |
| v1.1 | 2026-11-29 | 快速开始改 .env 集中配置流程；凭证改随机密码+SERVICES.md 查询；Tailscale 首启五步细化+验证；新增 Bats 测试节（M16） |
| v1.0 | 2026-11-28 | 首版发布（M12 文档体系重组） |

> **原 guides/caddy-proxy.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### GD-006 Caddy 代理梳理：入口路由与出口形态

> 文档编号：GD-006 · 版本：v1.0 · 日期：2026-12-02 · 维护人：zeek.zhao
> 对应任务：TD-022/T2、O4。现状梳理，不改代理行为。

#### 1. 范围

说明 DevBox 内 Caddy 对各服务的代理配置、容器出站（出口）流量形态，以及各服务的推荐访问方式。

#### 2. 入口形态（单端口统一反代）

- 单容器单端口：宿主 `WEB_PORT`（默认 8080）→ Caddy `:8080`；`ENABLE_TLS=1` 时启动脚本向生成的 Caddyfile 注入自签证书对（`/var/lib/devbox/tls/`），**TLS 终结点就是 Caddy 自身、同端口**（O4 结论：`https://IP:8080`，证书 CN=devbox 需手动信任一次；自签证书 restart 间持久化）。
- 鉴权：`/_auth|/login|/logout` 免鉴权；其余路径经 `forward_auth 127.0.0.1:9090 /verify` 统一会话校验。
- 路由表（`config/caddy/Caddyfile`，后端全部只绑 127.0.0.1）：

| 前缀/匹配 | 后端 | 特殊处理 |
|---|---|---|
| `/v1/*` | 3425（Magpie 网关 API） | 免网页登录，认证交 Magpie |
| `/term/*` | 7681 ttyd | WebSocket 透传 |
| `/file-share/*` | 8081 filebrowser | — |
| `/dsh/*` | 3081 dsh web | handle_path 剥前缀；Host/Origin 同源化（D17 fence） |
| `/magpie/*` 及 `@magpie_api`（Referer 归属） | 3430 magpie 面板 | Origin/Referer 同源化（D18） |
| `@dsh_xhr`（绝对路径 + Referer=/dsh） | 3081 | M27 插件 XHR 分流 |
| 兜底 `/` | 3000 homepage | Host 改写 upstream 本址 |

#### 3. 出口形态（出站流量）

- **Caddy 只做入口反代，不配置任何出口代理**。
- 容器出站 = docker 桥接网络经宿主 NAT 直连外网：DSH 模型调用、Magpie 上游、npm/GitHub 拉取、CI 拉镜像均此路径。
- Tailscale 为 userspace-networking：仅接管 tailnet（100.x / MagicDNS）流量，不影响默认出站；不支持 exit node 服务端与子网路由（W5 能力边界）。

#### 4. 推荐访问方式

| 场景 | 入口 | 说明 |
|---|---|---|
| 局域网 | `${SCHEME}://${宿主IP}:${WEB_PORT}/…` | 配 `PUBLIC_URL` 可让 DSH/Magpie 链接精确生成 |
| Tailscale 网（主推） | `${SCHEME}://<MagicDNS名>:${WEB_PORT}/…` | 同一 Caddy，路径不变；完整即用链接见 `/run/devbox/SERVICES.md` |
| OpenAI 兼容 API | 任一入口的 `/v1/*` | 免网页登录，Magpie 自身认证 |
| SSH | `ssh -p ${SSH_PORT} dev@宿主IP`（tailnet 内 `-p 22 dev@<TS_IP>`） | 密码同网页登录 |

> Cookie 绑定访问 Host：跨入口切换时若 DSH/Magpie 401，按 tailscale-access.md §2 注释设置对应 env 或从对应入口兑换一次 token。

#### 5. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-02 | 首版：入口路由/出口形态/访问方式表（TD-022/T2、O4） |

> **原 guides/development.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### DV-001 开发指南

> 文档编号：DV-001 · 版本：v1.0 · 日期：2026-12-01 · 作者：zeek.zhao（AI 维护） · 评审：需求方已确认（M32 全案） · 状态：已发布
> 修订历史
> | 版本 | 日期 | 变更 | 批准 |
> |---|---|---|---|
> | v1.0 | 2026-12-01 | 初版（M32 任务 3） | zeek.zhao |

#### 1. 仓库与分支流
- 仓库 `zeek-zhao/ai-docker`，本方案位于 `solutions/devbox/`；开发分支 `ai-devbox`，经 PR 合入 `main`（merge 提交人必须为 zeek.zhao / zeek.zhao@foxmail.com，见根目录 AGENTS.md）。
- 分支后缀变体（如 `ai-devbox-<feature>`）允许；不得跨方案分支操作。
- 问题走 Issue（标注所属分支），缺陷登记 R 编号（DC-001 §5）。

#### 2. 目录职责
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

#### 3. 配置项契约
所有运行时配置一律经 `.env`（模板 `.env.example`），键清单见 FM-001 配置列；新增键必须三处同步：`.env.example`、`docker-compose.yml`、FM-001。

#### 4. 修改要点（高频踩坑）
- **POSIX 兼容**：容器内脚本为 dash（sh）；password 提示用 stty/IFS read（B8.6 静态门禁禁 `read -s/-t`）。
- **set -euo pipefail**：entrypoint.sh 顶部开启——`[ ] && cmd` 无匹配即退出；ip/grep 管道需 `|| 兜底`（M31 D 系教训）。
- **fs.protected_regular**：以 root 写他人属主的 /tmp 文件会被拒——重启分支先 `rm -f` 旧日志（M31 D1）。
- **compose YAML 是 COPY 源**：删除/改名会断镜像构建。
- **文档同步**：行为变更必须同步 usage.md、FM-001、变更记录（DC-001 §4）。

#### 5. 交付流程（强制顺序）
1. 制定落地计划（PL）→ 与需求方确认；
2. 文档先行：任务书（TD）+ 变更记录登记；
3. 实现 + 本地验证（`sh -n` + Bats 子集，见 TS-001 §2）；
4. commit/push `ai-devbox` → CI 全绿（build/scan/smoke）；
5. PR 合入 `main` → 更新 TR-001 里程碑表 → 临时脚本/容器清理。

> **原 guides/file-share.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### 文件浏览器挂载 / 目录方案（v9 已落地口径）

> 分支：`deploy/workbuddy` · 适用服务：DevBox 内置 **filebrowser**（导航页「文件共享」卡片）
> 更新：2026-12-06（v9 迭代：三类挂载 + 聚合视图落地，删除旧的"建议做法"章节）· 维护人：zeek.zhao

#### 1. 现状（v9 已落地，不再是建议）

filebrowser 以**单实例聚合根**暴露三类目录，网页内一眼可见、权限标注清晰：

| 聚合子目录 | 容器内实际路径 | 宿主来源 | 权限 |
|----|----|----|----|
| `data/` | `/home/dev/data` | `start-devbox.sh` 的 `DATA_DIR`（默认 `solutions/devbox/data`） | **可写** |
| `workspace/` | `/workspace` | `WB_WORKSPACE_DIR` 显式指定；空值不挂载（Q4） | **可写** |
| `workbuddy/` | `/home/dev/workbuddy` | `WB_HOST_BROWSE_DIR` 显式指定；空值不挂载（Q4） | **只读**（Q2） |

- 服务进程：`filebrowser -d /home/dev/.filebrowser/filebrowser.db -a 127.0.0.1 -p 8081 -b /file-share -r <聚合根>`
- 聚合根：`FILEBROWSER_ROOT` 可配（默认 `/home/dev/files`），entrypoint 启动时按实际存在的目录 **bind mount** 落位
  （实测：filebrowser 对逃逸根目录的软链一律 403，软链聚合不可用；bind 需 CAP_SYS_ADMIN，本部署具备，
  失败时软链占位并告警）
- 网关路由：Caddy `handle /file-share/*` → `127.0.0.1:8081`；公网入口 `https://<域名>/file-share/`（同域复用登录态）
- **只读双保险**：第一道=挂载层 `:ro`（start-devbox.sh / compose.workbuddy.yml）；第二道=entrypoint `mount -o remount,ro,bind`（需 CAP_SYS_ADMIN，失败由挂载层兜底）

#### 2. 挂载配置（两条启动链路同源，v9 O2 收敛）

`docker run`（`start-devbox.sh`）与 compose 叠加（`compose.workbuddy.yml` / `compose.workspace.yml`）使用**同一组变量名**：

```bash
# workspace 工作目录（rw）——空值 = 不生成挂载行
WB_WORKSPACE_DIR=/abs/host/workdir

# 宿主浏览目录（ro，严禁 /）——空值 = 不挂载
WB_HOST_BROWSE_DIR=/abs/host/browse-dir

# 重启容器生效（宿主侧脚本改动无需等镜像）
./scripts/start-devbox.sh
```

- local 场景（Q4）：默认只挂 `data`；`compose.local.yml` 末尾提供可选叠加示例（注释形式）
- entrypoint 启动时为挂载点建目录、对齐属主（`mountpoint -q` 判断，已挂载则跳过 chown，绝不递归扫宿主）

#### 3. 关键约束与注意事项

1. **权限对齐**：容器 `dev` 用户与宿主 `HOST_UID/HOST_GID` 对齐（`start-devbox.sh` 自动传 `id -u/-g`，可覆盖）。宿主目录属主即容器内属主，无需手动 chown。
2. **不要挂载敏感目录**：宿主 `/root`、`/etc`、`.ssh`、`*.key`、`.env`、git 凭据等**绝不可**挂进可被网页访问的 filebrowser，即便只读——分享链接持有者可浏览。
3. **公网暴露面**：filebrowser 与导航页同域、共用登录态。把它当作「公网可达的文件入口」对待，**只放可公开的文件**。
4. **容器重建持久化**：只有被 `-v` 挂载的目录会持久（`data` 必挂；`workspace`/`workbuddy` 按需）。
5. **聚合视图验证**：容器内 `ls -la /home/dev/files/` 应看到与实际挂载一致的软链；写入探测见 `tests/mounts.bats`（MV3/MV4/MV5）。

#### 4. 快速命令参考

```bash
# 宿主 → 数据目录写文件
echo hi > <DATA_DIR>/hello.txt

# 容器内查看聚合视图
docker exec -u dev workbuddy-devbox ls -la /home/dev/files

# 挂载断言（容器内 bats）
solutions/devbox/tests/run-tests.sh workbuddy-devbox mounts.bats

# 重启 devbox（挂载变更后，宿主侧）
supervisorctl restart workbuddy-devbox

# 浏览器入口
https://<PUBLIC_HOST>/file-share/
```

#### 5. 历史方案归档说明

v9 之前的 §3/§4/§5「方案 A/B/C 建议做法」与 §7「推荐落地步骤」已删除：其内容分别对应现在的
「直接写 data」「WB_HOST_BROWSE_DIR 挂载 + :ro」「聚合根软链」，均已落地为默认行为，无需手动操作。

> **原 guides/maintenance.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### DevBox 维护指南（含 Tailscale 密钥管理与取舍）

> 文档编号：GD-003 · 版本：v1.0 · 日期：2026-11-28 · 作者：zeek.zhao · 状态：已发布 · 维护章节：维护

#### 1 范围

日常维护操作、凭证/密钥管理方案与取舍、故障排查入口。

#### 2 Tailscale 密钥管理：建议与取舍（D29）

##### 2.1 采用方案（本工程落地）

**reusable Auth Key 写在 values.yaml（不入库）+ 启动渲染 + state 命名卷持久化**。

| 层 | 物件 | 位置 | 保护 |
|---|---|---|---|
| 凭证 | Tailscale auth key（明文） | `config/values.yaml → devbox.tailscale.authKey` | gitignore；异地备份在私有 backup 仓 |
| 渲染产物 | `~/.config/devbox/tailscale-authkey`（0600） | 容器内，启动时生成 | 仅容器内可见 |
| 状态 | `tailscaled.state`（机器身份/节点密钥） | 命名卷 `devbox-tailscale` | 不入镜像；卷即持久 |

##### 2.2 取舍说明

| 方案 | 优点 | 缺点 | 结论 |
|---|---|---|---|
| **Auth Key+values 渲染（采用）** | 单容器最简；轮换=改一行值并重启；无密钥丢失风险 | auth key 明文在 values.yaml（不入库，靠私有备份仓保护） | ✔ 推荐 |
| OAuth Client | 自动化批量发 key，适合多实例 | 单容器过重；secret 同样需加密，链路更长 | 多实例再评估 |
| 已登录 state 迁移 | 最接近"免登录"（含机器身份） | state 含节点私钥，泄漏影响面最大；换宿主/网卡漂移易失效 | ✘ 不采用 |
| 明文 key 环境变量（现状 TS_AUTHKEY） | 零改造 | 明文进 compose/日志风险 | 保留为兼容入口，非默认 |

##### 2.3 轮换与吊销

1. Tailscale 管理台 revoke 旧 auth key（并按需移除旧设备）；
2. 生成新 key → 改 `config/values.yaml` 的 `devbox.tailscale.authKey`；
3. 重启容器（启动时自动渲染）；`docker volume rm devbox-tailscale` 可强制走首启链路（同时获得新机器身份）；
4. `develop/devbox/workbuddy/scripts/backup-values.sh` 推回备份仓。

#### 3 日常维护

| 事项 | 命令/位置 |
|---|---|
| 服务健康 | `docker logs devbox`（entrypoint 六步日志）＋六端口 LISTEN（22/3000/3081/3430/8080/9090） |
| 鉴权网关 | auth-gate cookie secret 持久于 `/var/lib/devbox/cookie-secret`（重建后登录态保留需挂载或接受重新登录） |
| DSH 登录链接 | `docker exec devbox cat /run/devbox/dsh/url.txt` |
| 插件版本匹配 | `/usr/local/share/devbox/tools/build/plugin-version-match.sh` |
| 备份 | `data/`（bind）+ `docker volume`（tailscale state）＋ `config/values.yaml`（私有 backup 仓 `devbox-workbuddy/`） |

#### 4 故障排查入口

- Web 路由/反代问题 → `config/caddy/Caddyfile`（D15/D16/D17/D18 fence 同源化注释）
- DSH/Magpie 启动 → `entrypoint.sh` start_dsh/start_magpie（D12 时序、D26 web-profile 播种）
- 构建失败 → `docs/issues/`（R1~R18 排障记录索引）＋ CI 日志
- 插件不加载 → dsh-web.log（profile bundles/依赖校验，TD-006/TD-007 结论）

#### 5 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-11-28 | 首版发布（M12，含 D29 密钥方案） |


#### 插件兼容口径（v11 C7/U2，如实标注）

`plugin-version-match.sh` 对**未声明 peerDeps 兼容范围**的插件走 `fallback-minor`（取最新 + 假定兼容）——这是「未被证明兼容」的乐观策略，不是兼容性背书。风险与对策：

- **关键插件**（核心工作流依赖）应在 `config/dsh/plugin-sources.yaml` / `config/magpie/plugin-sources.yaml` 写显式 `range` 约束（如 `^2.1.0`），匹配器优先尊重显式范围；
- 更新后如果插件行为异常，先回退 plugin-sources.yaml 到已知良好版本并重建镜像（运行期升级不持久，见 upgrade.sh 口径）；
- 面板单插件更新失败时按 troubleshooting.md《面板更新插件》四步归因，不要笼统重试。

#### github: 源插件运行期边界（v12-2，如实标注）

`github:` 依赖在**构建期**由生成器固化为「`GH_PROXY_PREFIX`（可空）+ `https://codeload.github.com/<repo>/tar.gz/<ref>`」tarball spec 写进插件清单。该形态对运行期意味着：

- **运行期不可原地改源**：清单 spec 是构建期固化产物，运行期没有"重新解析 github: 并应用新前缀"的路径；
- GitHub 直连不可达且未配置 `GH_PROXY_PREFIX` 构建时，此类插件**在构建期就被跳过**（生成器告警，单点失败不拖垮整批）；已固化进清单的插件，运行期 GitHub 不通时面板点更新会失败——**需配置 `GH_PROXY_PREFIX` 重建镜像**，不是"点一下就成"；
- 生效环境的边界状态见 SERVICES.md「依赖源策略」段的自动标注（GH 直连不通 + 无前缀 + 清单含 github tarball spec 时输出提示）。


> **原 guides/security-ops.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### GD-006：凭证与配置管理指南

> 文档编号：GD-006 · 版本：v2.0 · 日期：2026-12-02 · 维护人：zeek.zhao
> v2.0 变更：**age 静态凭证加密体系已废弃**，改为「values.yaml 单一事实源 + render-config 启动渲染」。

#### 1. 总览

> **⚠ 提权风险（W3-2）**：容器内 `dev` 用户配置了 `NOPASSWD:ALL`，可免密 sudo，**等同于容器 root**。
> 请勿在不可信环境运行本镜像；容器内进程/用户一旦被攻破即获得容器内全部权限。

DevBox 的凭证管理 = **一份值文件（values.yaml）** + **一份落位声明（manifest.yaml）** + **一个渲染器（render-config）**。

```
solutions/devbox/config/
├── values.yaml          # 唯一事实源（明文，不入库；异地备份在 backup 仓 devbox-workbuddy/）
├── values.default.yaml  # 镜像内置默认值（无凭证，保证 VPN 开箱可用）
├── manifest.yaml        # 声明：写到哪 / 什么权限 / 归谁 / 怎么校验
├── vpn/                 # xray 配置模板 + Caddyfile（含 /vless /vws 路由）
└── devbox/              # gitconfig / tokens.env 模板
        │
        ▼ 容器启动时 render-config --mode apply
   /etc/devbox/xray/config.json      /etc/devbox/caddy/Caddyfile
   ~/.gitconfig                      ~/.config/devbox/tokens.env
   ~/.config/devbox/tailscale-*      ~/.ssh/id_{rsa,ed25519,ecdsa}(+.pub)
```

**为什么废弃 age**：原方案用 age 把凭证加密入库/入镜像，运行时用 `key.txt` 解密还原。
问题有三：① 私钥丢失即全部凭证不可解，单点风险高；② 多一层手工加密步骤，轮换易漏；
③ 镜像内密文与仓库密文需保持同步，实际维护中反复不一致。
现在改为「值文件不入库 + 私有备份仓 + 启动渲染」，链路更短、状态更少。

#### 2. 凭证清单

| 条目 | 作用 | 存放 | 能否提交仓库 | 更新时机 | 生效方式 |
|---|---|---|---|---|---|
| `config/values.yaml` | **唯一事实源**（全部凭证） | 本地 + backup 仓 `devbox-workbuddy/` | **严禁**（gitignore） | 任一凭证变更 | 重启容器（自动渲染） |
| `config/values.default.yaml` | 镜像默认值（无凭证） | 仓库 + 镜像 | ✅ | 默认 UUID/path 变化时 | 重建镜像 |
| `config/manifest.yaml` | 落位声明 | 仓库 + 镜像 | ✅ | 新增/调整落位项 | 重建镜像或挂载覆盖 |
| `devbox.git.*` | git 署名 | values.yaml | 严禁 | 换身份 | 重启容器 |
| `devbox.ssh.*` | SSH 三算法密钥对 | values.yaml | 严禁 | 轮换密钥 | 重启容器 |
| `devbox.tokens.GH_TOKEN` | GitHub 操作 | values.yaml（拆分存储） | 严禁 | 过期/泄露 | 重启容器 |
| `devbox.tailscale.*` | 节点登录 / API 清理 | values.yaml | 严禁 | 90 天过期前 | 重启容器 |
| `devbox.password` / `rootPassword` | 容器登录 | values.yaml + `start-devbox.sh` 默认值 | 严禁 | 换口令 | 重启容器 |
| `session.secret` | 门户会话签名 + 订阅 token 派生 | values.yaml | 严禁 | 强制全员重登 | 重启 portal |
| `vpn.uuid` | VLESS 客户端身份 | values.yaml | 严禁 | 泄露/轮换 | 重启容器 + 客户端重扫码 |
| `gateway.sharecode` | L1 发布网关分享码 | values.yaml | 严禁 | 重新发布 | 重启 portal + 重导订阅 |
| `.env`（compose） | 端口/开关/面板 key | 本地 | 严禁（模板 `.env.example`） | 按需 | `docker compose up -d` |
| `MAGPIE_BACKUP_PASSPHRASE` | Magpie 备份包口令 | .env | 严禁 | 换口令（旧备份需保留旧口令） | magpie-backup/restore |

#### 3. 能提交 / 不能提交（速查）

- ✅ **可提交**：`config/values.default.yaml`、`config/manifest.yaml`、`config/vpn/`、`config/devbox/*.tpl`、`.env.example`、渲染器源码
- ❌ **严禁提交**：`config/values.yaml`、`portal/credentials.json`、`.env`、一切明文 token/口令/私钥、`local/`、`data/`、`run/`

#### 4. 标准流程

##### 4.1 新机器部署

1. `git clone` 仓库 → `cd solutions/devbox && ./scripts/build-render.sh`
2. 从 backup 仓 `devbox-workbuddy/values.yaml` 取回 → 放到 `solutions/devbox/config/values.yaml`（0600）
3. 校验：`./scripts/render-config/bin/render-config --manifest config/manifest.yaml --values config/values.yaml --config-root config --mode check`
4. `cp .env.example .env` → 填端口/UID；`docker compose -p devbox up -d`
5. `docker logs devbox | grep entrypoint-vpn` 确认 12 项渲染 OK；`docker exec devbox cat /run/devbox/SERVICES.md` 取入口

##### 4.2 轮换某一项凭证

```bash
# 例：轮换 Tailscale API Key
vi solutions/devbox/config/values.yaml          # 改 devbox.tailscale.apiKey
docker rm -f devbox                             # supervisor/compose 重启 → 启动时自动渲染
cd develop/devbox/workbuddy && ./scripts/backup-values.sh   # 推回备份仓
```

无需重加密、无需重建镜像。SSH 密钥成对替换 `private`/`public` 后重启即可。

##### 4.3 灾备还原（新机/误删）

- 配置与凭证：从 backup 仓 `devbox-workbuddy/values.yaml` 取回 → 重启容器（见 4.1）
- Magpie 配置：`docker exec devbox magpie-restore.sh`（取 backup 仓最新 .enc → 口令解密 → 还原 → 重启）

##### 4.4 手动备份 / 定时备份

- values.yaml：`cd develop/devbox/workbuddy && ./scripts/backup-values.sh`（内容未变自动跳过）
- Magpie：`docker exec -e GH_TOKEN=... devbox magpie-backup.sh`；定时用 `.env` 的 `ENABLE_MAGPIE_BACKUP=1`

#### 5. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-11-29 | 初稿（M19/T19.3：密钥清单总表+四流程，age 体系） |
| v2.0 | 2026-12-02 | **age 加密体系废弃**：改为 values.yaml + render-config；删除 secrets/、加解密脚本与备份密文；凭证异地备份改存 backup 仓 `devbox-workbuddy/` |

#### 6. 面板 key 与 .env 权限

- `MAGPIE_WEB_KEY`：install.sh 默认自动生成 16 位随机串写入 .env；手工部署请同样随机化（`head -c12 /dev/urandom | base64 | tr -d '+/=' | cut -c1-16`）。
- `.env` 含 dev/root 密码与面板 key，install.sh 生成时即 `chmod 600`；手工 `cp .env.example .env` 后请同样收紧权限。

> **原 guides/tailscale-access.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### GD-004 Tailscale 访问各服务说明

> 文档编号：GD-004 · 版本：v1.0 · 日期：2026-11-28 · 适用：ENABLE_TAILSCALE=1 且设备已连接

#### 1. 前提

1. 容器以 `-e ENABLE_TAILSCALE=1` 启动，启动日志出现「Tailscale 已连接」或 `tailscale status` 含本机 IP（100.x.x.x）。
2. 管理台已 approve 本设备（hostname 固定为 `devbox`，可用 `TS_HOSTNAME` 覆盖）。
3. 客户端设备（手机/笔记本）已登录**同一 tailnet**。

#### 2. 服务访问入口（`<TS_IP>` 为容器设备的 100.x.x.x 地址）

| 服务 | Tailscale 入口（Caddy 监听 :8080） | 与宿主端口入口的差别 |
|------|----------------------|
| 首页 | `http://<TS_IP>:8080/` | 同一 Caddy 入口，全部路由一致 |
| Web 终端 | `http://<TS_IP>:8080/term/` | 不经宿主端口映射，出网即可用 |
| 文件共享 | `http://<TS_IP>:8080/file-share/` | 同上 |
| DSH | `http://<TS_IP>:8080/dsh/` | token 链接以首次登录输出为准；`DSH_PUBLIC_URL` 需设置为 `http://<TS_IP>:8080/dsh/` 才能免 401 |
| Magpie | `http://<TS_IP>:8080/magpie/?k=<key>` | `MAGPIE_WEB_URL` 同理设 `http://<TS_IP>:8080/magpie/` |
| SSH | `ssh -p 2222 dev@<TS_IP>` | 走容器 22 端口（tailnet 内无需宿主映射） |

> W5-2：Tailscale 入口统一带 `:8080`（Caddy 监听容器 :8080；`<TS_IP>/` 无端口写法仅宿主网络模式成立）。完整即用链接由 gen-services-md.sh 写入 SERVICES.md。

##### 能力边界（W5-2）

> userspace-networking 模式下 **不支持** exit node **服务端**与**子网路由**（已移除 `ENABLE_TS_EXIT_NODE` 开关及 `--advertise-exit-node` 参数）。本容器仅支持：
> - tailnet 内访问本机服务（上表 `:8080` 入口）；
> - 作为**客户端**使用他人提供的 exit node。
>
> 如需把本容器作为 exit node 服务端，须改用 kernel networking（本镜像不含该能力，属预期边界）。

> TD-021：MagicDNS 信任探测结果持久化于 `/var/lib/devbox/ts-hosts.cache`，重启首启窗口直接复用；探测/信任收集均有 ≤30s 上限，Tailscale 不可用时不阻塞核心服务。

> 注意：`DSH_PUBLIC_URL`/`MAGPIE_WEB_URL` 决定 fence 信任域与回跳链接。经 Tailscale 入口访问时请把这两个 env 设为 `<TS_IP>` 形态（或保留宿主形态并从宿主入口兑换一次 token）。Cookie 均绑定当前访问的 Host。

#### 3. 常用操作

```bash
docker exec devbox tailscale status          # 连接状态与设备列表
docker exec devbox tailscale ip -4           # 本机 tailnet IP
docker exec devbox tailscale ping <对端>      # 连通性
```

#### 4. 免重登录机制（D29）

- state 持久化于命名卷 `devbox-tailscale` → 重启容器免登录；
- 认证 Key 明文写在 `config/values.yaml` 的 `devbox.tailscale.authKey`，启动时渲染到 `~/.config/devbox/tailscale-authkey`（0600）；
- 换机部署：复制私钥文件+启动容器即可自动登录。

#### 5. API Key 获取（TAILSCALE_API_KEY，M17 防重名清理用）

`TAILSCALE_API_KEY` 是 **Tailscale 管理 API 的访问令牌**，供容器启动前 `ts-cleanup` 服务删除同名旧设备（§6.1/usage.md）。它与节点登录用的 **auth key**（`devbox.tailscale.authKey`）是两种不同凭证，互不通用。

##### 5.0 零配置形态（M18 默认）

API Key 写在 `config/values.yaml` 的 `devbox.tailscale.apiKey`，启动时渲染到 `~/.config/devbox/tailscale-api-key`：
`.env` **无需配置** `TAILSCALE_API_KEY`，`ts-cleanup` 自动「读渲染文件→调 API」。轮换时只改 values.yaml 并重启：

```yaml
devbox:
  tailscale:
    apiKey: "tskey-api-xxxx"
```

##### 5.1 获取步骤

1. 浏览器登录 Tailscale 管理台：<https://login.tailscale.com/admin/settings/keys>（需 tailnet 管理员身份）；
2. 页面分两区：**Auth keys**（节点认证用，勿混用）与 **API access tokens**——在后者点 **Generate API access token**；
3. 弹窗内设置：
   - **Expiration**：建议 90 days（到期自动失效，需再生成）；
   - **Scopes**（可选）：最小权限可只勾设备读写相关 scope；留默认全量亦可；
4. 点 **Generate**，复制显示的令牌（形如 `tskey-api-xxxx-yyyy…`，**仅此一次显示**，关闭后不可再查看）；
5. 写入 DevBox 工程的 `.env`（compose 同目录）：

```bash
# .env
TAILSCALE_API_KEY=tskey-api-xxxxxxxxxxxx-xxxxxxxxxxxxxxxxxxxxxxxx
```

6. 之后 `docker compose -p devbox up -d`，`ts-cleanup` init 服务即持该 key 调 API 清理同名设备。

##### 5.2 安全与管理

- 该 key 等同 tailnet 管理权限，**严禁提交仓库/写进镜像/贴到文档**；泄露立即在管理台 **Revoke**；
- 令牌到期后 `ts-cleanup` 会打印 API 不可达并跳过清理（不阻塞启动），重新生成并更新 `.env` 即可；
- 验证是否生效：`docker logs devbox-ts-cleanup` 应出现「无同名设备」或「删除设备 → HTTP 204」。

#### 6. WorkBuddy 部署启用记录（WP-004 v1.1，2026-12-03）

需求方确认在 workbuddy 部署**实际启用** Tailscale。落地要点：

- **开关来源**：`start-devbox.sh` 从硬编码 `ENABLE_TAILSCALE=0` 改为配置驱动，加载
  `config/profiles/workbuddy.env`（`ENABLE_TAILSCALE=1`）；普通机器用 `local.env`（可按需 0/1）。
  调用者显式 `export ENABLE_TAILSCALE=` 优先于 profile。
- **authkey 实测有效**：2026-12-03 在运行容器内用渲染产物
  `~/.config/devbox/tailscale-authkey` 实测 `tailscale up --authkey` 成功，
  本机获 100.95.232.5、可见 tailnet 其余节点（探针节点已 logout 清理）。
- **首启链**：authkey 由 `render-config` 从 `values.yaml` 渲染落位；`entrypoint.sh` 的
  `ts_resolve_authkey()` 读取该文件；state 由命名卷持久化，重启走免登录路径。
- **验证命令**：`docker exec workbuddy-devbox tailscale --socket=/run/devbox/tailscaled.sock status`。

#### 7. 修订历史

| 版本 | 日期 | 说明 |

#### 7. TS 机制说明（v10 C7）

##### 7.1 命名规则

```
devbox-<宿主短名清洗≤20字符>-<6位随机>
```

- 宿主短名取 `hostname -s`，转小写；剥离 mDNS `.local` 后缀；非 `[a-z0-9-]` 字符替换为 `-`，
  连续 `-` 合并，去首尾 `-`，最长 20 字符（例：`Mac Mini.local` → `mac-mini`）。
- 随机段 6 位小写字母数字，字符集剔除易混字符 `0 o 1 l`（32 字符集）。
- 总长 ≤63；超长截断宿主段，**随机段永远完整保留**。示例：`devbox-macmini-4k7w2p`。

##### 7.2 读取与生成优先级

```
1) 显式 env / compose 传入 TS_HOSTNAME          （人工强制，最高）
2) values.yaml → devbox.tailscale.hostname 渲染产物 ~/.config/devbox/tailscale-hostname (0600)
3) 容器持久化 /var/lib/devbox/tailscale-hostname (0600)   （重启沿用）
4) 都没有 → 按场景生成（§9.8）：
   · workbuddy：自动生成 → 写持久化 → 汇总进 values.generated.yaml → 随备份走
   · local：非交互默认随机生成并持久化；STRICT_SECRETS=1 报错退出
```

**一旦生成不再变**：重建容器、升级镜像、恢复备份后名字不变（生成走带锁写入，并发安全）。
安装器 `install.sh` 的 TS_HOSTNAME 默认留空=自动生成；显式赋值仍为最高优先。

##### 7.3 备份与还原

- `ensure-generated-values.sh` 把机器名汇总到 `values.generated.yaml` 的 `devbox.tailscale.hostname`；
- `backup-values.sh` 仍只推 `<sharecode>.yaml`（机器名包含在内），`index.yaml` 新增 `ts_hostname` 列便于对账；
- 还原：把备份 values.yaml 放回 config 目录重启容器，渲染产物恢复，机器名沿用。

##### 7.4 孤儿设备清理（ts-cleanup v2）

删除必须**四条同时满足**：① 名字以 `devbox` 开头；② 名字 ≠ 当前目标名；③ 不是 Self；
④ `connected=false` 且 `lastSeen` 超过阈值（默认 **24h**，防误删刚重启机器）。
每次删除打印设备名/id/lastSeen/命中规则；`connected=true` 设备即使同名也不删只告警。
API 401/5xx/超时本轮跳过不误删；`TS_API_BASE`/`TS_ORPHAN_MAX_AGE_H`/`TS_SELF_ID` 可注入（隔离测试用）。
compose 中 ts-cleanup 为**一次性 init 容器**：清理完成后（service_completed_successfully）才启动 devbox。

##### 7.5 如何改名

1. 改 values.yaml 的 `devbox.tailscale.hostname`（或显式 env TS_HOSTNAME）→ 重启容器；
2. 旧名设备由 ts-cleanup 按 §7.4 规则自动清理（离线超 24h）；
3. 手工立即清理：`docker exec <实例> ts-cleanup.sh <新名字>`。

|------|------|------|
| v1.4 | 2026-12-06 | v10 C7：新增 §7 TS 机制说明（命名规则/优先级/备份/孤儿清理/改名） |
| v1.3 | 2026-12-03 | 新增 §6：WorkBuddy 部署启用 Tailscale（profile 驱动 + authkey 实测有效） |
| v1.2 | 2026-11-29 | §5.0 API Key 已加密内置（ts-cleanup 免 .env 配置）；§5.1 轮换重加密指引 |
| v1.1 | 2026-11-29 | 新增 §5 API Key 获取（TAILSCALE_API_KEY 管理台步骤/安全/验证） |
| v1.0 | 2026-11-28 | 首版 |

> **原 guides/vpn-xray.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### VPN（Xray VLESS-XHTTP）集成说明

> 分支：`deploy/workbuddy` · 更新：2026-12-02 · 维护人：zeek.zhao
> 来源：参考 `zeek-zhao/ai-server` 分支 `deploy/workbuddy-subdomain` 的 Xray VLESS-XHTTP 实现。

#### 1. 概述

把 AI DevBox 原本独立的 Xray VPN 服务，集成进 devbox 镜像，形成单一容器同时提供
终端 / 文件 / DSH / Magpie / **VPN**。做法采用**增量镜像**，不重建 devbox 的 4.88GB 工具链。

| 项 | 值 |
|----|----|
| 协议 | VLESS over XHTTP |
| Xray 版本 | 26.11.9（从 `ghcr.io/xtls/xray-core:latest` 提取静态二进制） |
| 容器内监听 | `0.0.0.0:10000` |
| 公网入口 | `https://<PUBLIC_HOST>/vless/`（PUBLIC_HOST 由部署环境注入） |
| 网关路径 | Caddy `/vless/*` → `127.0.0.1:10000`（置于 `forward_auth` 之前，免网页登录鉴权） |
| UUID | 由凭证库按场景生成并持久化（不内置固定值，重启沿用）；可用 `VLESS_UUID` 或 values.yaml 覆盖 |
| XHTTP path | `/vless`（可用 `VLESS_PATH` 覆盖） |
| 鉴权 | 仅 UUID；routing 阻断私网段（内联 CIDR，不依赖 geoip.dat） |

#### 2. 目录结构

```
solutions/devbox/
├── Dockerfile                  # 唯一镜像定义：源码链 final + 快速 deploy（含 xray + render-config）
└── entrypoint-vpn.sh           # 入口：渲染配置 → 起 Xray → exec 原 entrypoint
solutions/devbox/config/        # 配置源（只读挂载到 /run/wb-config）
├── values.yaml                 # 唯一事实源（uuid/path 等，敏感不入库）
├── values.default.yaml         # 镜像内置默认值（VPN 开箱可用）
├── manifest.yaml               # 声明 xray config / Caddyfile 的落位与权限
├── vpn/{xray-config.json.tpl,Caddyfile}   # 配置模板（启动时渲染，不再构建期写入镜像）
└── devbox/{gitconfig,tokens.env}.tpl
develop/devbox/workbuddy/scripts/
├── build-workbuddy.sh          # 构建 + 时间戳 tag 轮转
└── start-devbox.sh             # supervisor 拉起，默认 workbuddy:latest + 配置只读挂载
```

> **变化（2026-12-02）**：`docker/xray/config.json` 与 `docker/caddy/Caddyfile` 已迁为
> `solutions/devbox/config/vpn/` 下的模板，容器启动时由 `render-config` 渲染到 `/etc/devbox/...`。
> 改 UUID/path 只需改 `values.yaml` 并重启容器，**无需重建镜像**。

#### 3. 为什么是增量镜像（体积优化）

- 原 devbox 镜像含 Node/Go/Bun/Chrome/playwright 等 4.88GB 工具链，完整重建耗时且易因外网下载失败。
- 增量方案：`FROM ghcr.io/zeek-zhao/devbox:latest`，多阶段从 xray 官方镜像 COPY 静态二进制。
- 实测最终镜像 `4.95GB`，比基座仅 **+67MB**（34MB Xray 二进制 + 层元数据），构建耗时数秒。
- Xray 为静态链接 ELF，无需 apt 安装任何依赖；routing 规则改用内联私网 CIDR，去掉对 `geoip.dat` 数据文件的依赖（精简镜像无该文件）。

#### 4. 构建与 tag 策略

```bash
cd /workspace/ai-docker/develop/devbox/workbuddy
./scripts/build-workbuddy.sh
```

规则（`build-workbuddy.sh`）：
1. 每次构建打两个 tag：`workbuddy:YYYYMMDD-HHMM`（精确到分，如 `20261202-1711`）+ `workbuddy:latest`。
2. 只保留最近 **3** 个时间戳 tag，更早的自动删除。
3. `workbuddy:latest` 始终指向本次最新镜像。
4. 构建清单追加到 `/run/devbox/workbuddy-builds.log`（时间 / tag / digest）。

环境变量：`WB_IMAGE`（镜像名，默认 workbuddy）、`WB_KEEP`（保留数，默认 3）、`WB_BUILD_LOG`。

#### 5. 启动与运行

- supervisor `program:workbuddy-devbox` 调用 `start-devbox.sh`，默认 `DEVBOX_IMAGE=workbuddy:latest`。
- 回退原镜像：`DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox:latest`（此时无 VPN）。
- `entrypoint-vpn.sh` 流程：渲染 Xray 配置 → `xray -test` 校验 → 后台启动 → 写 `/run/devbox/xray/status.json` → exec 原 entrypoint。
- 状态文件 `status.json` 供门户 `/vpn` 页与 `/vpn/api/status` 动态读取。

#### 6. 验证记录（2026-12-02，公网域名实测）

- 容器内 Xray 进程运行，监听 `*:10000`；`status.json` = running:true。
- Caddy：`/login` 200、`/term/` 302、`/file-share/` 302（原有服务不受影响）。
- `/vless/` 经 Caddy 返回 **400**，与直连 `127.0.0.1:10000` 响应完全一致（含特征头 `X-Padding`、`Access-Control-Allow-Origin: *`），
  证明请求正确反代到 Xray、forward_auth 已绕过、协议栈工作正常（400 = 拒绝非法握手，符合预期）。
- Caddyfile `caddy validate` = Valid；Xray `-test` = Configuration OK。
- 门户 `/vpn` 页无占位符残留，状态「服务运行中」；`/vless/` 经门户透传返回 400。

#### 7. 客户端接入

见门户 `/vpn` 页（连接参数 + 单一二维码 + 导入步骤）。要点：
- 地址 `https://<PUBLIC_HOST>`（PUBLIC_HOST 由部署环境注入），端口 `443`，TLS 开，UUID 见上。
- **传输以 WebSocket 为主**（`network: ws`，path `/vws?sharecode=…`，Xray inbound :10001），
  v2rayN / Clash Meta / Clash Verge / NekoRay / Shadowrocket 全版本原生支持。
- **XHTTP 回退**（`network: xhttp`，path `/vless/?sharecode=…`，:10000）：仅 `auto`/默认模式可用；
  `stream-up`/`stream-down` 经本发布网关会超时。独立端点 `/vpn/sub/vless-xhttp.txt` 供需要的客户端取用。
- 公网域名由发布网关终结 TLS；门户把 `/vws` 直连容器 Xray WS（bridge IP，绕过 Caddy），`/vless` 经 Caddy 反代；两路径均免网页登录鉴权。
- **单一二维码**：全局/局部合并为一个 Clash 订阅（`/vpn/sub/clash.yaml`，默认 `mode: rule`，含 `GLOBAL`/`PROXY` 策略组），
  订阅含两个节点：`AI-DevBox-WS`（默认，WS）+ `AI-DevBox-XHTTP`（回退）。导入后在客户端顶部「模式」切换
  `Global`（全局）/ `Rule`（智能分流），无需二次扫码。旧 `clash-global.yaml` / `clash-rule.yaml` 保留为同内容别名。

> 为什么从 XHTTP 改 WS：实测 v2rayN 默认 XHTTP 模式会 "net/http TLS 超时"，旧版 Clash Meta 无法识别 `network: xhttp`；
> XHTTP 把 `?sharecode=` 塞进 path 后客户端拼接 session id 的处理也各不相同。WS 把 sharecode 放在 query、path 固定 `/vws`，兼容性最佳。

##### 7.1 订阅鉴权（重要）

Xray 隧道本身一直可用（真实客户端实测握手/转发正常），此前"VPN 无法正常使用"的根因在**订阅导入**：
订阅端点原位于 L2 登录守卫之后，Clash/v2rayN 抓取时拿到 `302 → /login` 的 HTML，导入失败。
现改为：

| 项 | 说明 |
|---|---|
| 订阅路径 | `/vpn/sub/*`，**前移到 L2 守卫之前**，不做网页会话校验 |
| 鉴权方式 | URL 携带 `?sub=<SUB_TOKEN>&sharecode=<分享码>`；SUB_TOKEN 由 `session.secret` 派生，随二维码下发 |
| 无 token 请求 | 返回 403（公网实测确认） |
| sharecode | 穿过发布网关 L1 鉴权；WS 用 query（`/vws?sharecode=…`），XHTTP 用 path（`/vless/?sharecode=…`） |

因此订阅链接 = 凭证本身，请勿公开转发。轮换会话密钥/分享码/UUID 后需重新扫码导入。

#### 6b. 订阅修复验证（2026-12-02，真实客户端 + 浏览器 MCP）

##### 6b.2 WS 传输修复 v2rayN/Clash（2026-12-02（二），公网实测）

- **症状/根因**：v2rayN 可导入、TCP 测试通但 `net/http TLS 超时`；Clash Meta 无法导入。
  实测 XHTTP `stream-up`/`stream-down` 经发布网关超时（仅 `auto`/默认可用），旧 Clash Meta 不支持 `network: xhttp`。
- **WS 端到端**：公网订阅取回 `vless://…type=ws#AI-DevBox-WS`，真实 Xray 26.11.9 客户端经公网网关连 `ipinfo.io`
  → 返回合法 JSON（SG 出口 AS132203），日志 `accepted tcp:ipinfo.io:443 [proxy]`。
- **XHTTP 回退 E2E**：`vless-xhttp.txt` 的 auto 模式客户端同样连通。
- **订阅/页面**：公网 `clash.yaml` → 200，2 节点（WS 主 + XHTTP 回退）、23 条规则、YAML 合法；sing-box `transport.type=ws`；
  Playwright 渲染 `/vpn` 显示 `VLESS-WS / VLESS-XHTTP`、路径含 `/vws`、两枚二维码、无占位符。

##### 6b.1 订阅鉴权修复验证（2026-12-02）

- **根因复现**：无网页会话抓取 `/vpn/sub/clash-global.yaml` → `302 → /login`（HTML），Clash 无法导入；
  `/vless/?sharecode=` 经公网网关返回 400 + X-Padding（Xray 协议层拒绝非法握手，证明隧道路径正常）。
- **修复后（公网实测）**：带 `?sub=<token>&sharecode=` 抓取 `/vpn/sub/clash.yaml` → **HTTP 200 + 合法 YAML**；
  不带 token → **403**；`vless.txt` → 正确的 `vless://` 链接。
- **真实 Xray 客户端 E2E**：从容器提取 Xray 26.11.9 二进制作客户端，导入公网订阅里的 vless URI，
  经 socks 入口请求 `ipinfo.io` → 日志 `accepted tcp:ipinfo.io:443 [socks >> proxy]`，返回合法 JSON，隧道转发正常。
- **浏览器验证（Playwright MCP）**：`/vpn` 页状态「服务运行中」、单个 Clash 二维码 + 单 vless 节点二维码、
  无旧 Global/Rule 切换按钮、订阅 URL 含 token、YAML 校验含 `GLOBAL`+`PROXY` 组与 23 条分流规则。

##### 6b.3 Clash Meta 导入后报 xhttp-opts 类型错误（2026-12-02（三））

- **症状**：Clash Meta 能导入订阅，但报错 `proxy 1: 'xhttp-opts.path' expected type 'string', got unconvertible type '[]interface {}','xhttp-opts.headers[Host]' expected type 'string', got unconvertible type '[]interface {}'`。
- **根因**：`clashYaml()` 里 XHTTP 回退节点的 `xhttp-opts.path` 与 `headers.Host` 写成了 YAML 数组（`- value`），
  Mihomo 内核要求它们是**字符串标量**。用真实 Mihomo v1.19.34 内核 `-t` 复现：仅把这两项改回数组即复现同样报错，改回字符串即通过。
- **修复**（`portal/server.js` 的 `clashYaml()`）：`path: "<xpath>"`、`headers: { Host: <host> }` 均为标量字符串。
- **验证**：下载真实 Mihomo v1.19.34 内核，对公网网关返回的 `clash.yaml` 跑 `mihomo -t -f` → `test is successful`；
  旧数组格式 → 复现原报错 `test failed`。WS 主节点与 XHTTP 回退节点均校验通过。

##### 6b.2 Clash Meta 扫码「不支持的 URL」修复（2026-12-02（二））

- **症状**：v2rayN 扫码导入正常；Clash Meta / Clash Verge 扫 Clash 码提示「不支持的 URL」，无法下载订阅。
- **根因**：Clash 二维码原编码 `clash://install-config?url=<编码后的订阅URL>`。该 scheme 是 Clash for Windows
  私有安装深链，Clash Meta（Mihomo）内核的「扫描订阅码」只识别**纯 http(s) 订阅 URL**，扫到 `clash://` 即判为不支持。
- **修复**（`portal/vpn.html`）：Clash 二维码改为直接编码**纯 https 订阅链接**（`SUB_INSTALL = SUB_URL`）；
  另保留 `clashmeta://install-config?url=` 深链作为「复制 Meta 安装链接」备选按钮，兼容需在客户端内深链打开的场景。
- **验证（Playwright）**：渲染后 `SUB_INSTALL` = `https://…/vpn/sub/clash.yaml?sub=…&sharecode=…`（纯 https，无 `clash://` 前缀）；
  两枚二维码均正常渲染、无占位符残留；公网带 token 抓订阅 200、无 token 403。

#### 8. 变更安全提示

- UUID 为联调默认值，长期/公网使用请用 `VLESS_UUID` 环境变量注入随机 UUID 后重建并重新发布。
- 本说明与导航页 `/vpn` 页均不暴露 web 登录口令；DevBox 口令仍见 `start-devbox.sh`（建议改为 env 注入强口令）。

---

## 6 升级与回滚


### 8.1 升级（拉新镜像重建）

```bash
cd solutions/devbox-ssh
docker compose -f docker-compose.yml -p devbox-ssh up -d --force-recreate
```

`pull_policy: always`（默认）会自动拉 `latest` 再重建；配置文件不动（备份仓模式零挂载 / 本地模式仅单文件 ro），**升级不碰配置**。重建后入口自动重跑启动序列并 `verify all`。

### 8.2 版本锁定

按 `config/images-registry.yaml` 的 tag 系锁定：`DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox-ssh:YYYYMMDD`（快照）或 `dev-<分支>`；compose `PULL_POLICY=missing` 避免强拉。

### 8.3 分级还原（`tools/v21/restore.sh`）

```bash
bash tools/v21/restore.sh L2 --dry-run          # 预演：零变更，打印计划与前置检查
bash tools/v21/restore.sh L2                    # 默认：原位重建（保留数据卷）
bash tools/v21/restore.sh L3 --yes              # 全栈重建（删数据卷，破坏性，非交互必须 --yes）
bash tools/v21/restore.sh L4                    # 从备份仓全新重建（走镜像 init 入口）
bash tools/v21/restore.sh L2 --json             # 机器可读报告（restore-report/1）
```

| 等级 | 行为 | 数据卷 |
|---|---|---|
| L1 | 重启服务容器 | 保留 |
| L2（默认） | 原位重建 | 保留 |
| L3 | 全栈重建（删卷后重建） | **删除（破坏性）** |
| L4 | 备份仓全新重建（init） | 重建 |

关键约定（脚本头实况）：配置来源链 现配置 → 备份仓最新 → （fresh 仅显式 `--config fresh`）；链全落空退出 2。还原前自动备份现配置到 `out/pre-restore-<时间戳>.yaml`；verify 未过即自动回滚（还原 pre-restore 配置+重建+复 verify），回滚失败退出 5。退出码：0 成功/no-op、1 用法、2 配置链落空、3 容器动作失败、4 verify 未过已回滚、5 回滚失败、6 还原锁冲突（flock `/run/devbox/restore.lock`）、64 非交互 L3/L4 未 `--yes`、130 中止。日志：`out/restore-<时间戳>.log`。

### 8.4 回退旧栈（应急）

```bash
docker compose -f solutions/devbox-ssh/docker-compose.yml -p devbox-ssh down
```

旧两容器栈镜像仍在 ghcr（`ghcr.io/<owner>/devbox:ssh-<hash>` 系），经遗留 `deploy-up.sh` 链可随时重建（见 `docs/人工验收指引.md` §3）。

---


> **原 guides/upgrade.md 整篇并入（v22 骨架迁移，待阶段二重写完善）。**

### DevBox 升级流程（DSH / Magpie / 基础组件）

> 文档编号：GD-002 · 版本：v1.0 · 日期：2026-11-28 · 作者：zeek.zhao · 状态：已发布 · 维护章节：升级

#### 1 范围

说明 DSH、Magpie 及基础工具链的版本升级方法：**全部升级只改构建参数（ARG），CI 自动出镜像**。

#### 2 版本参数一览（solutions/devbox/Dockerfile ARG）

| 组件 | ARG | 默认值 | 说明 |
|---|---|---|---|
| DSH CLI | `DSH_VERSION` | `latest`（构建期解析成具体版本） | M33：跟 latest 但自动锁定具体版本写进镜像 tag/LABEL/versions.json；`DSH_NPM_SPEC` 兼容保留但不再主导 |
| Node（DSH 运行时） | `DSH_NODE_VERSION` | `lts`（官方 node:lts-bookworm-slim） | DSH 在独立 `dsh-build` 阶段基于官方 node 镜像构建后 COPY；必须满足 DSH `engines.node` |
| Node（devbox 主工具链） | `NVM_VERSION` / 内部 `--lts` | v0.40.3 + LTS | nvm 安装的 Node，与 DSH 运行时同为 v26.x（ABI 一致，DSH CLI 可 COPY 合入） |
| Magpie | `MAGPIE_VERSION` | 自动（GitHub latest） | 置为 `v0.1.xxxx` 可锁版本 |
| Bun | `BUN_VERSION` | v1.3.4 | |
| Go | `GO_VERSION` | `auto`（跟随官方最新稳定） | 显式如 `1.27.4` |
| ttyd / filebrowser / homepage / caddy / tailscale | 自动 | latest | 各自 ARG 可覆盖，详见 Dockerfile services 阶段 |
| DSH 插件 | `config/dsh/plugin-sources.yaml` | 仅包名/链接（版本动态生成） | M33：`gen-dsh-plugin-list.sh` 结合 `plugin-version-match.sh` 自动选兼容最新版，见 §4 |

##### 2.1 DSH ↔ Node 版本对应关系（必须满足 engines）

| DSH 版本 | 要求 Node | 核心 cordis | 采用 Node | 状态 |
|---|---|---|---|---|
| 0.2.2-rc.5（当前 latest） | `>=24.9.0` | ~4.1.0 | v26.14.0（lts） | 已验证 |
| 后续 | 以 `npm view @deepseek-ai/dsh@<v> engines.node` 为准 | 以 DSH dependencies 为准 | `DSH_NODE_VERSION=lts` 自动跟随 | 构建期校验 |

> DSH 插件的 peer 目标是 **cordis**（核心库），不是 DSH 版本号本身；生成器自动从 DSH 依赖解析 cordis 版本并传给匹配脚本。

#### 3 标准升级三步（DSH 跟 latest，无需改 Dockerfile）

```bash
# DSH 默认跟 latest：直接重新构建即可自动解析最新 DSH + 生成兼容的最新插件清单
cd develop/devbox/workbuddy && ./scripts/build-workbuddy.sh --no-cache
# 若需锁定某版本：DSH_VERSION=0.2.2-rc.5 ./scripts/build-workbuddy.sh --no-cache
# 产物 tag：workbuddy:dsh-<版本>-<时间戳> / workbuddy:dsh-<版本> / workbuddy:latest
# 每个 dsh 版本仅保留最近 3 个时间戳 tag（WB_KEEP 可覆盖）

# 拉取并重建容器
docker pull ghcr.io/zeek-zhao/devbox:latest
docker compose -p devbox up -d --no-build
```

> 数据不受影响：`/home/dev/data`（bind）与 `devbox-tailscale`（named volume）独立于镜像生命周期；家目录其余内容（插件档案等）随镜像版本重置，升级前如有自定义请先备份或纳入 `config/` 管理。

#### 4 DSH 插件升级（动态生成，无需手工改版本）

插件清单只需维护 `config/dsh/plugin-sources.yaml`（包名 / 可选 url / 可选 range）：

```yaml
plugins:
  - name: dsh-session-manager
  - name: dsh-bot-toggle
    url: "https://github.com/.../dsh-bot-toggle-0.4.1.tgz"
  - name: dsh-remote
    range: "^1.6"
```

构建期 `gen-dsh-plugin-list.sh` 自动完成：解析 DSH 的 cordis 版本 → 对每个包调 `plugin-version-match.sh` 取兼容最新版 → 生成 package.json + bundles + 版本矩阵（`plugin-versions.tsv`）。手工排障仍可用：

```bash
plugin-version-match.sh dsh-voice-mode --dsh 0.2.2-rc.5 --cordis 4.1.0   # 输出推荐版本
gen-dsh-plugin-list.sh --dsh-version 0.2.2-rc.5 --out /tmp/dsh --strict  # 预演生成
```

兼容性判定规则（核心库 range / 宿主白名单 / 无 peer fallback-latest）见 `plugin-version-match.sh` 与 `gen-dsh-plugin-list.sh` 头注释。

#### 5 回滚

镜像按日期时间 tag 保留于 GHCR（`ghcr.io/zeek-zhao/devbox:YYYYMMDD-HHmm`，`latest` 恒指最新）：

```bash
docker run -d --name devbox ghcr.io/zeek-zhao/devbox:20261128-1919 …   # 用旧 tag 重建即可
```

#### 6 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-11-28 | 首版发布（M12） |

---

## 7 故障排查


### 9.1 常见错误

| 现象 | 原因 | 处理 |
|---|---|---|
| oneclick 报 `60×2s 未 healthy` | 启动序列失败 | `docker logs devbox-ssh` 看启动序列；入口带 ERR trap，会打印失败位置（文件/行/命令/退出码） |
| 容器退出并提示「唯一配置源 /etc/devbox/config.yaml 不存在」 | 未生成/未挂载配置 | 先 `docker run --rm -it -e GH_TOKEN=… <image> init`，或 oneclick 重跑 |
| 备份仓拉取失败（config-fetch 退出 2） | 网络/API 或 token 失效 | 确认 `GH_TOKEN` 对该私有仓有 Contents:Read；确认能出网 api.github.com |
| config-fetch 退出 3 | 拉到的文件非合法 YAML 或缺 network 段 | 检查备份仓内 config.yaml 内容 |
| config-push 退出 4（推送后回读不一致） | 远端被并发改动 | 重新拉取合并后再推 |
| verify 某项 FAIL | 对应服务异常 | `docker exec devbox-ssh devbox-verify <服务名>` 单项复测；详情 `/run/devbox/verify.log` |
| 页面 503 | HomePage 上游未起完 | 等启动完成（Caddy 2s 重试后返回 503 属预期过渡态） |
| 端口被占 | 8443/发布端口冲突 | `--web-port` 换端口；SSH 冲突换 `--ssh-publish 0.0.0.0:2223`（人工验收 §4 口径） |
| healthy 卡住但页面正常 | healthcheck 目标 `/login` 未返回 200/302 | `curl -sk https://127.0.0.1:<WEB_PORT>/login` 实测；查 Caddy 日志（`docker logs`） |

### 9.2 日志位置表

| 位置 | 内容 |
|---|---|
| `docker logs devbox-ssh` | 入口启动序列 + ERR trap 失败定位 |
| 容器内 `/run/devbox/verify.log` | 启动末尾 `verify all` 的 PASS/FAIL 明细 |
| 容器内 `/run/devbox/SERVICES.md` | 启动生成的服务/凭证摘要 |
| 宿主 `out/restore-<ts>.log` | restore.sh 执行日志（方案目录下 out/） |
| 宿主 `out/pre-restore-<ts>.yaml` | 每次还原前的配置备份（回滚源） |
| 宿主 `deploy/generated/config.yaml` | 当前生效配置本体（600） |

---


### 7.3 相关问题复盘与手册（docs/问题/）

- docs/问题/troubleshooting-异常处理手册.md —— 异常处理手册（原 guides/troubleshooting.md）
- docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md —— 三入口访问故障复盘
- docs/问题/20261209-skel-settings种子链与e2e-B11闭环-R38C.md —— skel 种子链复盘
- docs/问题/20261209-v65九项整改与crash-loop根因-magpie统一身份.md —— v65 整改复盘

---

## 附录A 需求项验收对照表（原 §10）


测试命令入口取自 `tests/run-tests.sh` 实况（内容即 `exec bats .`，跑 `tests/` 全部用例）；运行态验收命令取自 `deploy/verify.sh`、`tools/v21/verify`、`docs/人工验收指引.md` 实况。

| # | 需求项 | 测试命令 | 预期结果 |
|---|---|---|---|
| 1 | 唯一配置源关键字段可解析 | `bash tests/run-tests.sh`（tests/v21.bats「v21-config: /etc/devbox/config.yaml 关键字段可解析」） | 用例 ok；整体 0 failed |
| 2 | Caddyfile 校验通过（含 tls 指令） | `bash tests/run-tests.sh`（tests/v21.bats「v21-caddy…」） | 用例 ok |
| 3 | 分服务自检 FAIL=0（镜像内） | `bash tests/run-tests.sh`（tests/v21.bats「v21-verify: 分服务自检 FAIL=0」）；运行态 `docker exec devbox-ssh devbox-verify all` | 汇总 `PASS=<n> FAIL=0`（vpn 未启用打印 SKIP） |
| 4 | 入口与分段脚本语法全通过 | `bash tests/run-tests.sh`（tests/v21.bats「v21-entrypoint: 入口与分段脚本语法全通过」） | 用例 ok |
| 5 | 备份仓薄壳转发正源 + BK_KEEP 默认 5（BK-05/BK-03 单仓收敛） | `bash tests/run-tests.sh`（tests/backup-lib.bats 3 用例） | 3 用例全部 ok |
| 6 | 还原分级契约（L1–L4、dry-run 零变更、非法等级→1、非交互 L3 无 --yes→64、来源链落空→2、并发锁→6、--json、幂等、verify 失败回滚→4） | `bash tests/run-tests.sh`（tests/restore.bats） | 全部用例 ok |
| 7 | 凭证巡检零凭证值+零网络依赖（KEY-02） | `bash tests/run-tests.sh`（tests/credential-patrol.bats 2 用例） | 2 用例 ok |
| 8 | init 两模式跑通（备份仓/本地随机密码） | `bash deploy/oneclick.sh --mode local --stop-old`；`GH_TOKEN=… bash deploy/oneclick.sh --mode backup --backup-repo <o>/<r> --backup-path devbox-ssh/config.yaml --stop-old`（人工验收 §1） | 部署完成并打印访问清单 |
| 9 | 本地 ≡ 远端（推送哈希比对） | 容器内 `config-push`（回读 sha256 比对，见 §7.3） | 输出「一致性校验通过（sha256=…）——本地文件 ≡ 远端文件」 |
| 10 | 配置回环：push→改字段→fetch 一致 | 人工验收 §2#7（config-push 后 config-fetch） | 拉取内容与推送一致 |
| 11 | 端口面收敛：仅 8443 + 可选 SSH | `ss -ltnp \| grep -E '8000\|2222'`（人工验收 §2#8） | 仅 oneclick 指定端口；无 9999/3425 等旧端口 |
| 12 | 面板登录门 + 各服务可用 | 人工验收 §2 #1–#5（浏览器逐项：登录、FileBrowser 上传下载往返、Web 终端 shell、SSH banner/登录） | 各项符合预期 |
| 13 | 坏配置拒绝启动 | 破坏/移除 `deploy/generated/config.yaml` 后 `docker compose -p devbox-ssh up -d` | 容器报「唯一配置源…不存在」退出（04-config exit 1），不半启动 |

---


## 修订历史


| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | 首版：10 章模板；全部命令/参数/端口/镜像 tag 按 solutions/devbox-ssh/ 实况核对（基线 main@2f66b32） |

| v2.0 | 2026-12-15 | v22 骨架版：重排为 7 章刀口结构（docs/24），原 10 章内容与 guides 11 篇归位并入；待阶段二按 docs/24 重写完善 |
