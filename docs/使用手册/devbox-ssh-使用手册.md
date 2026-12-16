# devbox-ssh 使用手册（刀口版）

> **v3.2（GW-6 收口对齐版，真机现状定稿）**
>
> 本手册按 v26 方案集批次对齐真机现状（GW-6 切换已收口，2026-12-16）：本方案部署 **devbox-ssh
> 基座容器（单容器，standalone）**；通用网关为独立方案 devbox-gw（先装先占 8000，本方案避让实装
> **8001**）；DSH 与 Magpie 为独立方案（devbox-dsh / magpie-gw），见各自使用手册。
> 跨方案拓扑/端口/卷/顺序唯一事实源：[docs/部署方案集/部署拓扑与依赖总览.md](../部署方案集/部署拓扑与依赖总览.md)。
>
> **读者与目标**：拿到一台 Linux 宿主机（devbox-gw 已在役），目标是在半小时内得到一个可用的基座工作台：
> SSH 一个端口（2222）进容器、Web 一个端口（8001）进全部面板。
>
> **阅读约定**：
> - 所有凭证一律 `<尖括号>` 占位符（紧邻说明取值来源），本手册与任何文档、仓库中都不允许出现真实凭证。
> - `<待实勘>` 表示该项以实际环境/镜像实现为准；「待执行」表示功能未实装（不得写成已完成）。
> - 命令均为独立代码块，可逐块直接复制执行。

| 项目 | 内容 |
|---|---|
| 文档版本 | 3.2（七章刀口版；v26 GW-6 收口对齐修订） |
| 发布日期 | 2026-12-16 |
| 适用镜像 | 方案本体 `ghcr.io/zeek-zhao/devbox-ssh:<tag>`；部署器＝五方案共用套件镜像 `ghcr.io/zeek-zhao/deploy-suite:kit`（标准命令见 §2.2） |
| 编写依据 | docs/规范/24-使用手册编写规范.md · docs/部署方案集/README.md |
| 事实来源 | docs/部署方案集/部署拓扑与依赖总览.md（唯一事实源）· solutions/devbox-ssh/deploy/{questions.yaml,templates/,svc.d/}（实读）· common/deploy/{install.sh,installer-lib.sh,svc-lib.sh,selftest-lib.sh}（实读）· docs/tasks/执行记录.md（GW-6 S5 真机实勘 2026-12-16）· docs/agent/环境-213.md |
| 配套文档 | docs/部署方案集/devbox-ssh/部署方案.md（七章部署）· docs/部署方案集/devbox-ssh/测试方案.md（L1/L2/bats/e2e） |

## 1 你将得到什么

### 1.1 一句话

DevBox SSH 把「容器内 Linux 工作台」收敛成两个入口：**SSH 一个端口（2222）进容器**，**Web 一个端口
（真机现状 8001）进全部面板**；其余服务全部收进容器内回环，由 Caddy 统一入口分流，全站 https（自签证书）。

> **端口避让规则（总览 §4.3）**：8000＝全机主入口锚点，devbox-gw 先装先占；此后任何方案不得用 8000 作
> 宿主发布端口。本方案问卷默认值仍是 8000（questions.yaml 未改），**真机实装 8001**（GW-6 S5，
> `DEPLOY_WEB_PORT=8001`）；全机端口矩阵以总览 §4 为准。

### 1.2 容器清单

| 容器 | 角色 | 说明 |
|---|---|---|
| `devbox-ssh`（`container_name` 固定，不随项目名派生） | 方案本体单容器：Caddy 统一入口、HomePage、sshd、FileBrowser 双视图、ttyd 终端 | standalone 自持 netns（独立 bridge 网络）；健康门＝容器内 `curl -sk https://127.0.0.1:$WEB_PORT/` 200/302；`DEPLOY_ENABLE_VPN=1` 时内置 Xray 代理进程（默认关） |

GW-6 收口后本方案为**单容器**形态；devbox-gw 为独立栈（不在本方案 compose 内），经容器网络反向代理本方案的
`sshd / ttyd / files` 路由上游。DSH 与 Magpie 能力见独立方案手册（5.6 相关方案速查表）。

### 1.3 端口表

宿主面——对外只发布这两个端口（真机实装值）：

| 端口 | 用途 | 问卷项 | 问卷默认 | 真机实装 |
|---|---|---|---|---|
| **8001**/tcp | 全站唯一 Web 入口（Caddy，https 自签） | `DEPLOY_WEB_PORT` | 8000 | **8001**（避让 gw=8000，总览 §4.3） |
| 2222/tcp | SSH 入口（sshd 22 的宿主映射）；`0`＝不发布 | `DEPLOY_SSH_PORT` | 2222 | 2222 |

容器内回环——仅在容器/栈网络内可见，不占用宿主端口面（网关路由上游）：

| 端口 | 服务 |
|---|---|
| 3000 | HomePage 导航页（`/`） |
| 8081 | FileBrowser 数据视图（`/file-share/`，读写） |
| 8082 | FileBrowser 系统视图（`/sys-share/`，只读） |
| 7681 | ttyd 终端（`/term/`；v21 起基路径为 `/term`） |
| 22 | sshd |
| 9090 | portal 认证门 |
| 10000 / 10001 | Xray VLESS-WS / VLESS-XHTTP（默认未启用，启用才有监听） |

### 1.4 资源要求

| 项 | 要求 |
|---|---|
| 宿主系统 | Linux ＋ Docker Engine（含 compose v2 插件，`docker info` 可用） |
| 依赖栈 | **devbox-gw 已部署并在役**（部署顺序链第②步，总览 §3：gw 先装，本方案后装） |
| 出网 | 可拉取 ghcr.io 镜像 |
| 磁盘 | 预留 ≥10 GB（方案镜像约 5 GB，另留文件区） |
| 端口 | 宿主 8001、2222 未被占用（避让 8000） |
| 内存 | 无实测门槛登记（213 现役栈未见实测标定，手册作为验收标准时以本节实测回填） |

### 1.5 数据落点（零命名卷）

| 落点 | 内容 | 说明 |
|---|---|---|
| `~/devbox-ssh/`（问卷项 `DEPLOY_DIR`） | 安装器产物：`.env`（600）、`config.yaml`（600，唯一配置源）、`compose.yml`、`verify.sh`、`bin/svc`、`selftest/results.json`、`installer-snapshots/` | bind 面：随部署目录存亡 |
| `/etc/devbox/config.yaml`（容器内） | 唯一配置源 | 以 **`:ro` 单文件 bind** 挂载自 `<DEPLOY_DIR>/config.yaml`，容器内不可改 |
| 容器内 `/home/dev/data` | FileBrowser 数据视图根 | 通过 `/file-share/` 读写，SSH/SFTP 同路径可达 |

> **零命名卷特性（总览 §5.2）**：本方案**不创建任何 docker 命名卷**（v3.1 记载的 `<项目名>_ts-state`
> 命名卷口径已随 GW-6 形态作废）——升级/回滚/重置天然不动卷；完全重置只需 `docker compose down
> --volumes` ＋ 删部署目录，是五方案中**重置最简**的一个。`.env` 与 `config.yaml` 权限 600、内容含真实凭证，
> **严禁提交仓库或贴入文档**。

## 2 一键部署

### 2.1 前置条件

1. Linux 宿主机装有 Docker Engine，`docker info` 正常（含 compose v2 插件）。
2. **devbox-gw 已在役**（本方案部署顺序在第②步）：

```bash
docker ps --filter name=devbox-gw --format '{{.Names}} {{.Status}}'
# 预期：devbox-gw ... (healthy)
```

3. 宿主 8001、2222 端口空闲（注意避让 8000＝网关锚点）：

```bash
ss -ltnp | grep -E ':8001|:2222'
# 预期：无输出（被占用则先腾出端口，或改用第 3 章环境变量换端口）
```

4. 能拉取 ghcr.io 镜像（出网不畅时配置镜像加速后重试）。
5. （可选）GitHub Token 需 `Contents: Read` 权限——仅「从备份仓取既有配置」路径需要，环境变量 `GH_TOKEN`
   方式传入，不落盘。

### 2.2 一条命令启动安装器（统一入口 install.sh）

五方案共用单一**套件镜像** `ghcr.io/zeek-zhao/deploy-suite:kit`（每方案不再各有部署器镜像，交付形态详见《部署方案集》README §6）。标准调用命令（契约 §1 逐字）：

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work [-v <宿主>/.secrets/ts_token:/run/secrets/ts_token:ro] ghcr.io/zeek-zhao/deploy-suite:kit [--scheme <ID>]
```

本方案即 `--scheme devbox-ssh`（省略 `--scheme` 进入交互选单 `==== 一键部署 · 请选择方案 ====`）：

```bash
# 示例：部署根 ~/my-deploy
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/my-deploy:/work \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme devbox-ssh
```

安装器启动行为（契约 §2 行为锚点）：

- **/work 强制挂载**：`<部署根>` 缺失时打印 `未检测到 /work 挂载`（含正确 `-v` 命令）并以非 0 退出。
- **HOST_WORK 三级自动探测（用户零传参）**：env `HOST_WORK` 显式指定 → 部署目录 ancestor 反查 → mountinfo；成功打印 `宿主 WORK=<绝对路径>`，三级全失败打印 `无法定位宿主 WORK` 退出非 0。问卷 `DEPLOY_DIR` 建议答 `/work/devbox-ssh`（宿主侧产物落 `<部署根>/devbox-ssh`；套件自动按宿主 UID/GID 归还产物归属，无需再传 `DEVBOX_UID`/`DEVBOX_GID`）。
- **端口占用检测**：questions.yaml 全部 `validate:port` 问项渲染前经 `/dev/tcp` 试探＋`ss -tln` 双口径探测宿主侧占用，命中打印 `端口 <N> 已被占用` 并重新提问该项（本方案 Web 端口默认 8000 恒被 devbox-gw 占用——按 §2.3 应输 8001）；确需跳过检测可加 `--force-port`（高级）。
- **部署完成**：打印 `部署完成` 摘要，产物清单含 `reports/` 行；部署报告自动生成于 `<部署根>/reports/部署报告-<时间戳>.md`。

**仓内直跑形态**（已克隆仓库时的等价入口，安装器同源；GW-6 真机 S5 即此口径）：

```bash
cd ai-docker
bash common/deploy/install.sh --scheme devbox-ssh     # 交互问卷
bash common/deploy/install.sh --list                  # 列出可装方案（自查用）
```

逐参数讲解（套件镜像形态，两种形态安装器同源）：

| 参数 | 作用 | 缺省会怎样 |
|---|---|---|
| `-it` | 前台交互，问卷需要 TTY | 无 TTY 时安装器进入非交互模式（第 3 章） |
| `--rm` | 安装器退出即清理自身容器 | 宿主残留 exited 状态的安装器容器 |
| `-v /var/run/docker.sock:/var/run/docker.sock` | 安装器直接操作宿主 Docker（起停/检查方案容器） | 安装器无法部署，前置检查即报错退出 |
| `-v <部署根>:/work` | 部署产物落点挂载；缺省落位 `<部署根>/devbox-ssh`（问卷 `DEPLOY_DIR` 可改） | 打印 `未检测到 /work 挂载` 退出 |
| `-v …/.secrets/ts_token:/run/secrets/ts_token:ro`（可选） | TS 凭证文件挂载（两键 `TS_AUTHKEY` / `TS_API_KEY`；本方案 TS 入网主路径归 devbox-gw，5.4 节） | TS 凭证走 devbox-gw 侧处理 |
| `-e GH_TOKEN=<ghp_xxxx>`（可选，见 2.1-5） | 备份仓取配置路径的凭证 | 仅本地新装可用，备份仓路径报错 |

### 2.3 问卷逐项讲解（与 questions.yaml 逐字一致）

问卷共 8 项（v22-GW 网关化决议：删除 DEPLOY_ENABLE_DSH 与 DEPLOY_ENABLE_MAGPIE 两项，DSH 与 Magpie
能力移入独立方案）。**本版已与 `deploy/questions.yaml` 现行 8 项逐字核对一致**（顺序：部署目录 → Web 端口
→ SSH 宿主端口 → 镜像 tag → VPN → TLS → Tailscale → 管理员密码；提示文案以 `questions.yaml` 为准；
全部直接回车即采用默认值——但 Web 端口默认 8000 会被网关占用，**真机口径应显式输 8001**）：

```text
DEPLOY_DIR=~/devbox-ssh
DEPLOY_WEB_PORT=8000（真机避让实装 8001）
DEPLOY_SSH_PORT=2222
DEPLOY_IMAGE_TAG=latest（建议 digest）
DEPLOY_ENABLE_VPN=0
DEPLOY_ENABLE_TLS=1
DEPLOY_ENABLE_TAILSCALE=1
ADMIN_PASSWORD=自动生成
```

| 问卷项 | 默认值 | 说明 |
|---|---|---|
| `DEPLOY_DIR` | `~/devbox-ssh` | 部署目录：`.env`、`config.yaml`、`bin/svc`、`selftest/`、快照都落这里；与 2.2 命令中 `-v` 挂载左值一致 |
| `DEPLOY_WEB_PORT` | `8000` | 全站唯一 Web 入口；**8000 已被 devbox-gw 占用（总览 §4.3 避让规则）——本方案实装输 `8001`**；被占则换其他空闲端口并同步改访问地址 |
| `DEPLOY_SSH_PORT` | `2222` | SSH 宿主端口，映射容器内 22；`0`＝不发布（仅容器内/exec 访问） |
| `DEPLOY_IMAGE_TAG` | `latest`（建议 digest） | 方案本体镜像 tag；`latest` 为 rolling 更新源，生产建议 `stable-<yyyymmdd>` 或 digest 锚点（docs/规范/01-镜像管理规范.md §6.5） |
| `DEPLOY_ENABLE_VPN` | `0` | Xray 代理链路开关；默认关，`1` 时容器内起 Xray 并开放 `/vless`、`/vws` 路由 |
| `DEPLOY_ENABLE_TLS` | `1` | `1`＝Caddy 自签证书、全站 https；`0`＝明文 http（仅内网排查用） |
| `DEPLOY_ENABLE_TAILSCALE` | `1` | 容器内 Tailscale 开关（默认 1；GW-6 真机部署未显式设置即用默认。TS 入网主路径已归 devbox-gw 方案，总览 §6） |
| 管理员密码 | 自动生成 | 回车留空＝安装器生成 ≥16 位强管理密码并在完成输出中给出（5.2 节凭证获取）；也可显式传入自定义值 |

### 2.4 安装完成后你会看到

安装器完成输出应包含以下要素（实装摘要三段式：部署目录与栈状态 → 访问入口与凭证（secret 前 2 后 2 打码，
`--show-secrets` 全显）→ 部署产物清单）：

- 面板地址：`https://<宿主IP>:8001`（真机端口口径）
- 管理密码：`<ADMIN_PASSWORD>`（自动生成时随输出给出）
- SSH：`ssh -p 2222 dev@<宿主IP>`
- 配置文件路径：`<DEPLOY_DIR>/config.yaml`
- 验证结果：`PASS=<N> FAIL=0`（verify 全绿，见第 4 章）

并自动完成：

- **首轮部署自检**（L1→L2 两级，selftest-lib 引擎）：结果写 `<DEPLOY_DIR>/selftest/results.json`，
  失败仅展示不阻断安装（判读见《测试方案》§1/§2）；
- **svc 运维入口落位**：`<DEPLOY_DIR>/bin/svc`（八动作，见 5.7 节）；
- **部署报告** `<DEPLOY_DIR>/reports/部署报告-<时间戳>.md`——安装器**自动生成**（`ins_write_report` 已实装；
  问卷摘要凭证脱敏/各步结果/容器状态表/验证清单结果）；归档规则见 docs/部署方案集/README.md §4
  （人工复制进 `docs/部署方案集/devbox-ssh/reports/` 入库）。

> 本命令部署产物＝**devbox-ssh 基座容器（单容器）**；通用网关与 DSH/Magpie 为独立方案，见各自使用手册
> （5.6 相关方案速查表）。

## 3 非交互部署

所有问卷项都可用 `DEPLOY_*` 环境变量覆盖；安装器检测到无 TTY（管道、CI、`docker run -i`）时自动进入非交互
模式，不再提问，全部按显式环境变量（未给则默认值）执行。检测到既有部署时，非交互必须显式选动作：
`--upgrade` / `--reset` / `--rollback` / `--view`。

### 3.1 DEPLOY_* 环境变量表

| 环境变量 | 默认值 | 对应问卷项 |
|---|---|---|
| `DEPLOY_DIR` | `~/devbox-ssh` | 部署目录 |
| `DEPLOY_WEB_PORT` | `8000`（真机实装 8001） | Web 端口 |
| `DEPLOY_SSH_PORT` | `2222` | SSH 端口（`0`=不发布） |
| `DEPLOY_IMAGE_TAG` | `latest`（建议 digest） | 方案本体镜像 tag |
| `DEPLOY_ENABLE_VPN` | `0` | Xray 代理链路 |
| `DEPLOY_ENABLE_TLS` | `1` | 全站 https |
| `DEPLOY_ENABLE_TAILSCALE` | `1` | 容器内 Tailscale 开关 |
| 管理员密码 | 自动生成（留空/不设） | 管理密码 |

框架派生变量（安装器自动写入 `.env`，不由用户填写）：`DEPLOY_HOST_DIR` / `DEPLOY_IMAGE` /
`PULL_POLICY`（ghcr=always 保新；本地/CI 覆盖镜像=missing）/ `DEPLOY_CONFIG_FILE`
（默认 `<DEPLOY_DIR>/config.yaml`）。全量提供 `DEPLOY_*` 时不再询问；仅提供部分时缺失项取默认值
（无 TTY 需 `DEPLOY_NONINTERACTIVE=1` 或显式 `--non-interactive`，缺项自动取默认值与 TTY 回车等效）。

### 3.2 一条示例命令（GW-6 真机 S5 实跑复刻）

> 套件镜像形态等价命令：`docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work -e DEPLOY_NONINTERACTIVE=1 ghcr.io/zeek-zhao/deploy-suite:kit --scheme devbox-ssh`（env 随 `-e`/`--env-file` 注入）。`DEPLOY_*` env 注入仅建议高级用途（自动化回归/CI 场景），常规部署走交互问卷。

```bash
cd ai-docker

DEPLOY_DIR=/home/jenkins/devbox-ssh \
DEPLOY_WEB_PORT=8001 \
DEPLOY_SSH_PORT=2222 \
DEPLOY_ENABLE_VPN=0 \
bash common/deploy/install.sh --scheme devbox-ssh --non-interactive
```

（管理员密码未提供＝自动生成；GW-6 实跑随机 20 位。）答案落盘 `<DEPLOY_DIR>/.env`（0600），
后续升级沿用。非交互完成判据与交互模式相同：容器 healthy ＋ `PASS=<N> FAIL=0` ＋ 2.4 节要素齐备。

## 4 部署后验证

### 4.1 容器状态

```bash
docker ps --filter name=devbox-ssh
```

预期输出（形态，镜像 tag 以实际部署为准）：

```text
CONTAINER ID   IMAGE                                        STATUS         PORTS                                          NAMES
xxxxxxxxxxxx   ghcr.io/zeek-zhao/devbox-ssh:<tag>   Up 2 minutes   0.0.0.0:8001->8001/tcp, 0.0.0.0:2222->22/tcp   devbox-ssh
```

判据：STATUS 为 `Up` 且健康检查 healthy（容器名固定 `devbox-ssh`）：

```bash
docker inspect -f '{{.State.Health.Status}}' devbox-ssh
# 预期：healthy
```

### 4.2 Web 入口连通性（宿主上执行）

```bash
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8001/
# 预期：200 或 302（栈健康检查同款目标；v21 起无 /login 会话门路由，勿再探 /login）

curl -skI https://127.0.0.1:8001/file-share/ | head -1
# 预期：HTTP/2 308（补斜杠重定向）或 200/302

curl -skI https://127.0.0.1:8001/sys-share/ | head -1
# 预期：30x（只读视图）

curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8001/term/
# 预期：200
```

LAN 实测参考（213 真机现状）：浏览器直接打开 `https://10.22.67.213:8001`，自签证书接受一次后
进入入口页（GW-6 门槛记录：root/term/file-share 均 200）。

### 4.3 verify.sh 全绿

verify 按服务分项检查，`all` 汇总任一 FAIL 退出码 1。宿主薄壳与容器内两条等价路径：

```bash
# 方式一：宿主薄壳（部署产物内：`<DEPLOY_DIR>/verify.sh`——安装器自动从方案 deploy 目录复制落位并 +x）
bash ~/devbox-ssh/verify.sh all

# 方式二：容器内直接执行（与 CI、验证记录同一口径；镜像内 tools/v21/verify 为唯一实现）
docker exec devbox-ssh /usr/local/share/devbox/tools/v21/verify all
```

子命令（薄壳 usage 字面：`[caddy|auth|filebrowser|homepage|terminal|ssh|vpn|all]`；v3.1 记载组名 `direct`
与现 usage `auth` 存在出入，以镜像内实现为准 <待实勘>）与通过判据：

| 子命令 | 检查内容 | 通过判据 |
|---|---|---|
| `caddy` | Caddy 入口 https 直达 ＋ `network.hosts` 多站点 | 全部 200/302 |
| `auth` | `/`、`/file-share/`、`/term/` 直达 | 200 或 302 |
| `filebrowser` | 8081 在线 ＋ dev 凭证可登录 | JWT 登录成功 |
| `homepage` | 3000 渲染 ＋ services.yaml 两层导航 | 校验通过 |
| `terminal` | ttyd `/term/` | 200 |
| `ssh` | sshd 进程 ＋ 22 端口 banner | 出现 `SSH-2.0` banner |
| `vpn` | Xray 进程 ＋ 10000 监听 | `DEPLOY_ENABLE_VPN=0` 时打印 `SKIP vpn`（预期，非失败） |
| `all` | 全部汇总 | 任一 FAIL → 退出码 1 |

预期全绿输出（形态）：

```text
[verify] PASS caddy:入口直达
[verify] PASS auth:根路径 200
...
[verify] 汇总 PASS=<N> FAIL=0
```

明细日志：容器内 `/run/devbox/verify.log`。

### 4.4 bats 测试（可选，方案开发者）

```bash
cd solutions/devbox-ssh
bash tests/run-tests.sh     # 内部 exec bats tests/；必须从方案根调用（GW-6 修复 cwd 口径）
```

基线口径：**119 ok**＝v22 阶段二 tests/ 全套基线（docs/方案/devbox-ssh-01-方案.md 旧口径 111 用例作废，
以本基线为准；逐用例组成明细仓内无备案 <待实勘>）。GW-6 终态仓内现行 23 用例实跑记录与分层映射详见
[测试方案](../部署方案集/devbox-ssh/测试方案.md) §3。

### 4.5 浏览器访问点汇总

| 入口 | URL | 说明 |
|---|---|---|
| 全站入口 | `https://<宿主IP>:8001` | 自签证书，首次需接受 |
| LAN 实测参考 | `https://10.22.67.213:8001` | 213 真机现状（GW-6 后 8001） |
| 自检状态页（经网关） | `https://<宿主IP>:8000/selftest` | 本方案无独立网关，/selftest 页归 devbox-gw 栈（30s 刷新；判读见测试方案 §2） |

### 4.6 svc 验证门槛（v24 svc 新形态）

```bash
cd ~/devbox-ssh
bin/svc devbox-ssh status             # 主容器 healthy
bin/svc files status                  # 8081/8082 双视图 HTTP 可达
bin/svc sshd status                   # 容器内 sshd 进程 ＋ 22 监听双检
bin/svc ttyd status                   # 容器内 7681 可达（先探 /term/ 再回退 /）
bin/svc devbox-ssh test --level all   # L1 全过才跑 L2；退出码 0=全绿
```

（真机 R6 部署即以 §4 全清单过门槛；R7 一致性验证复跑。）

## 5 日常使用

### 5.0 服务用途与使用方法总览

四个服务面「是什么、从哪进、怎么用」（跨方案用途表唯一事实源＝总览 §2.2 服务用途表）：

| 服务 | 用途 | 入口 | 使用方法 |
|---|---|---|---|
| HomePage | 登录导航页 | `https://<宿主IP>:8001/` | 服务索引与快捷入口 |
| FileBrowser（files） | 文件双视图：数据视图读写 ＋ 系统视图只读 | `/file-share/`（读写）、`/sys-share/`（只读）；SSH/SFTP 同路径 `/home/dev/data` 可达 | 5.3 节 |
| sshd | SSH/SFTP 终端 | `ssh -p 2222 dev@<宿主IP>`（未发布时 `docker exec -it devbox-ssh bash`） | 5.5 节 |
| ttyd | Web 终端（OSC52 剪贴板透传） | `/term/` | 浏览器直开；长会话用 `tmuxs` |
| Xray（可选） | VPN 链路 | `/vless`、`/vws` | `DEPLOY_ENABLE_VPN=1` 才启用（默认关） |

### 5.1 服务入口一览

统一入口为 `https://<宿主IP>:8001`，路径分流：

| 服务 | 入口路径 | 条件 | 说明 |
|---|---|---|---|
| HomePage 导航页 | `/` | 常驻 | 服务索引与快捷入口 |
| FileBrowser 数据视图 | `/file-share/` | 常驻 | 读写，对应容器 `/home/dev/data` |
| FileBrowser 系统视图 | `/sys-share/` | 常驻 | 只读，排查用 |
| ttyd 终端 | `/term/` | 常驻 | https 下的 secure context，tmux 拖选经 OSC52 直进浏览器剪贴板 |
| Xray 订阅/链路 | `/vless`、`/vws` | `DEPLOY_ENABLE_VPN=1` | 默认关 |

### 5.2 凭证获取

| 凭证 | 获取方式 |
|---|---|
| 管理密码 `<ADMIN_PASSWORD>` | 问卷留空时安装器自动生成，完成输出中给出（2.4 节） |
| dev / root 密码 | `<DEPLOY_DIR>/config.yaml` 的 `auth.users` 段（文件 600） |
| FileBrowser / 终端等服务登录凭证 | 随 `config.yaml` 生成；服务/凭证摘要另见容器内 `/run/devbox/SERVICES.md` |
| Tailscale | TS 入网主路径归 devbox-gw 方案（GW-6 后总览 §6）；authkey 在 Tailscale 管理台申请，注入方式与节点名详见 devbox-gw 使用手册 |

> 真实凭证永不入库：`.env`/`config.yaml` 均 600 且不入版本控制；文档与沟通一律占位符。

### 5.3 文件共享（files）

- `/file-share/`（读写）：放进 `/home/dev/data` 的文件，Web、SSH/SFTP、TS 链路三侧可达：

```bash
scp -P 2222 <本地文件> dev@<宿主IP>:/home/dev/data/
```

- `/sys-share/`（只读）：系统侧视图，只看不改。
- 不要把宿主敏感目录（docker.sock、`~/.ssh`、凭证目录）挂进数据视图。

### 5.4 Tailscale 链路

GW-6 后 TS 入网主路径由 **devbox-gw 网关统一提供**（总览 §6 凭证链与部署顺序链）：LAN
`https://<LAN_IP>:8001/`、TS `https://<TS_IP>/`（tailscale serve 443 复用网关 8000）、短域名
`https://<服务短名>.<TS短名>/`——终结形态以 devbox-gw 使用手册为准（其安装器渲染 `proxies.yaml` 落位
部署目录，LAN_IP/TS_IP 由 derive 写入；本方案侧不在渲染范围）。

| 链路 | 形态 | 示例 |
|---|---|---|
| ① 局域网 | `https://<LAN-IP>:8001` | `https://10.22.67.213:8001` |
| ② Tailscale IP | 经 tailnet 直达网关入口 | `http://100.x.y.z`（节点上线后 `tailscale ip` 可查） |
| ③ MagicDNS | `https://<节点名>.<tailnet>.ts.net` | 短域名路由见 devbox-gw 手册 |

> 本方案问卷 `DEPLOY_ENABLE_TAILSCALE=1`（默认）只控制容器内 tailscaled 开关；跨网访问、节点命名与孤儿
> 设备清理详见 devbox-gw 使用手册与 docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md。

### 5.5 SSH 使用（sshd）

```bash
ssh -p 2222 dev@<宿主IP>
```

- 首次密码登录后建议在 `config.yaml` 的 `auth.users[0].ssh_pubkey` 配置公钥——配置公钥后 SSH
  关闭密码登录（推荐收敛口）。
- 容器内长会话用 `tmuxs`（方案内置入口）。
- 文件传输见 5.3 节 SFTP/scp。

### 5.6 相关方案速查表

v22-GW 网关化决议后，以下能力拆分为独立方案，以各自手册为准：

| 能力 | 方案 / 手册 | 一句话定位 |
|---|---|---|
| 通用网关（tailscaled＋Caddy＋代理生成器、proxies.yaml、8000 锚点） | docs/使用手册/devbox-gw-使用手册.md | 各方案对外入口统一代理 |
| DSH 应用层容器（基座＋DSH 组件＋Magpie 上游接线） | docs/使用手册/devbox-dsh-使用手册.md | DSH 面板宿主；对外入口由 devbox-gw 网关代理 |
| Magpie 面板与 `/v1` 网关、MCP hub | docs/使用手册/magpie-gw-使用手册.md | 网关容器＋magpie 应用两容器目标态 |
| MCP 四站网关与 hub 注册 | docs/使用手册/mcp-gw-使用手册.md | mcp-gw.yaml 一处定义四站；端点注册进 Magpie hub |

### 5.7 svc 运维入口（部署目录 `bin/svc`）

v24 svc 框架：安装器在 `<DEPLOY_DIR>/bin/svc` 落位唯一运维入口（八动作），服务清单由 services.yaml 派生
（本方案：`devbox-ssh` 主服务 ＋ 插件专属服务 `files` / `sshd` / `ttyd`）。在部署目录内执行：

```bash
cd ~/devbox-ssh
bin/svc devbox-ssh status                 # 状态（compose ps ＋ 容器健康）
bin/svc files status                      # 插件专属探针（8081/8082 双视图可达性）
bin/svc devbox-ssh test --level all       # 两级自检（L1 容器内 → L2 经网关）
bin/svc devbox-ssh logs --tail 100        # 日志（默认跟随；--no-follow 关闭）
bin/svc files help                        # 服务配置说明（插件正文）
bin/svc devbox-ssh undeploy --yes         # 危险动作需 --yes（或 SVC_YES=1）
```

| 动作 | 说明 |
|---|---|
| `deploy` / `undeploy` | 拉起 / 拆除（undeploy 需 `--yes`；数据不动——本方案零命名卷） |
| `status` | compose ps ＋ 容器健康（healthy 门） |
| `test [--level L1|L2|all]` | 两级自检；结果写 `selftest/results.json` |
| `upgrade` / `rollback` | 升级标记驱动升级 / 基于安装器快照 digest 回锚（§6） |
| `logs` / `help` | compose 日志 / 服务清单与配置说明 |

退出码契约：`0` 成功；`1` 动作失败；`2` 用法/未知服务或动作；`3` 标记通道/快照缺失。
两级自检语义与判读详见[测试方案](../部署方案集/devbox-ssh/测试方案.md) §1/§2。

## 6 升级与回滚

### 6.1 升级

重跑第 2/3 章安装命令（安装器检测到既有部署后进入幂等菜单；交互菜单字面：
`[U]升级（拉新镜像，数据/配置不动） [R]重置（重新问卷，数据卷保留） [V]查看 [Q]退出`——交互单键选择、
无回车默认项；非交互需显式 `--upgrade` / `--reset` / `--rollback` / `--view`）。套件形态等价：重跑 §2.2 标准命令选 `[U]升级`，非交互显式 `--upgrade`：

- 选 `[U]/--upgrade`：拉取 `DEPLOY_IMAGE_TAG` 新镜像 → 重组栈；**本方案零命名卷，`<DEPLOY_DIR>` 配置产物
  不动** → 自动 verify → 输出变更摘要（GW-4 e2e 覆盖 fresh→改端口→upgrade 重组闭环）。
- svc 路径：`bin/svc devbox-ssh upgrade`（升级标记驱动；`--check` 自备份仓拉最新标记比对，
  无凭证/快照链路时退出码 3）。
- 升级后按第 4 章重跑验证。
- 镜像 tag 建议：生产环境把 `DEPLOY_IMAGE_TAG` 定到 `stable-<yyyymmdd>` 或 digest 锚点后再升级
  （docs/规范/01-镜像管理规范.md §6.5），`latest` 是 rolling 更新源，不保证内容不变。

### 6.2 回滚（digest 回锚）

```bash
# 非交互（仓内直跑形态；套件镜像形态＝docker run ... deploy-suite:kit --scheme devbox-ssh --rollback）
bash common/deploy/install.sh --scheme devbox-ssh --rollback
# svc 路径
cd ~/devbox-ssh && bin/svc devbox-ssh rollback
```

- 回滚基于安装器的部署快照（升级前记录的镜像 digest ＋ 配置 hash），恢复到上一个可用形态；回滚完成后重跑
  第 4 章验证。
- 快照文件位置 `<DEPLOY_DIR>/installer-snapshots/<时间戳>/`（`digest` / `env.bak`[0600] / `env.hash` /
  `compose.yml`）；回滚输出样例：`回滚目标镜像：<digest>（快照 <路径>）`；`--rollback` 单级回最新一份，
  digest 固定重组栈并还原 .env。

### 6.3 数据卷说明（零命名卷口径）

- 本方案**零命名卷**（总览 §5.2；v3.1 记载的 `<项目名>_ts-state` 命名卷口径已作废）：升级/回滚/重置均无卷
  可动，数据面＝部署目录 bind ＋ 容器层 `/home/dev/data`。
- `[R]/--reset` 重新问卷 ＋ 快照留存 ＋ `--force-recreate` 重组栈，部署目录与配置原样保留。
- 完全重置（等于全新机器）＝ `docker compose down --volumes --remove-orphans` ＋ 删 `<DEPLOY_DIR>`
  （总览 R2/R4 口径）；执行前先备份部署目录内需保留的文件。

### 6.4 部署报告

安装器成功后自动写 `<DEPLOY_DIR>/reports/部署报告-<YYYYMMDD-HHMMSS>.md`（问卷摘要凭证脱敏/各步结果/
容器状态表/验证清单结果）——`ins_write_report` **已实装**（T-D3）；归档规则见
docs/部署方案集/README.md §4（人工复制进 `docs/部署方案集/devbox-ssh/reports/` 入库）。

## 7 故障排查

### 7.1 现象 → 原因 → 处置

| # | 现象 | 原因 | 处置 |
|---|---|---|---|
| 1 | `docker run` 报 docker.sock 权限/未挂载 | 漏挂 `-v /var/run/docker.sock` 或当前用户不在 docker 组 | 补挂载；或 `sudo usermod -aG docker $USER` 后重新登录再试 |
| 2 | 端口冲突（8001/2222 被占；8000 恒不可用） | 宿主已有服务占端口；8000 为网关锚点（总览 §4.3 避让规则） | `ss -ltnp \| grep -E ':8001\|:2222'` 定位占用者；换 `DEPLOY_WEB_PORT`/`DEPLOY_SSH_PORT` 重跑 `--upgrade` 重组 |
| 3 | 容器 crash loop：日志报「唯一配置源 /etc/devbox/config.yaml 不存在」 | bind 源 `config.yaml` 先于 compose 不存在，docker 误建同名目录（GW-6 S5 实勘缺陷） | 删误建目录；容器内 `devbox-init --local --yes` 生成 0600 配置；或重跑安装器 `--reset` |
| 4 | 容器反复重启 / 不 healthy | 配置非法；镜像拉取失败；入口自检退出 | `docker logs devbox-ssh`；`bin/svc devbox-ssh logs`；对照 ERR trap 输出（文件/行/退出码） |
| 5 | 页面 503 / `/file-share/` 502 | HomePage 未就绪（过渡态）；网关路由上游（8081/7681）未起 | 等待约 2 分钟；持续失败 `bin/svc files status` / `bin/svc ttyd status` |
| 6 | verify 某项 FAIL | 对应服务未起或凭证不符 | `docker exec devbox-ssh /usr/local/share/devbox/tools/v21/verify <子命令>`；明细看容器内 `/run/devbox/verify.log` |
| 7 | 备份仓路径 401 | `GH_TOKEN` 缺 `Contents: Read` 或过期 | 换有效 fine-grained token；仅本地新装路径可不用 token |
| 8 | 拉镜像超时 | 出网不畅（ghcr.io 慢/断） | 配置镜像加速或代理后重试；213 实测出海链路需重试 |
| 9 | SSH 连不上 | `DEPLOY_SSH_PORT=0` 未发布；防火墙；sshd 未起 | `bin/svc sshd status`（容器内进程＋22 监听双检）；核对端口与防火墙 |
| 10 | 首轮自检红字 | L1 探针失败（L2 整级 SKIP） | 读 `<DEPLOY_DIR>/selftest/results.json`（cases[].actual）；修复后 `bin/svc devbox-ssh test --level all` 复跑 |
| 11 | Tailscale 节点不上线 | authkey 无效/过期；同名牌孤儿设备 | TS 入网主路径归 devbox-gw（5.4 节）；孤儿设备清理与 API key 用法见 devbox-gw 使用手册 |
| 12 | https 证书告警 | 自签证书（`DEPLOY_ENABLE_TLS=1` 默认） | 浏览器接受一次；或在 `config.yaml` `network.hosts` 加站点 SAN 后重启栈 |

### 7.2 日志与产物位置

| 位置 | 内容 |
|---|---|
| `docker logs devbox-ssh` | 启动序列与入口报错（ERR trap 打印文件/行/命令/退出码） |
| `bin/svc devbox-ssh logs [--tail N] [-f]` | compose 日志跟随（部署目录内执行） |
| 容器内 `/run/devbox/verify.log` | verify 分项明细 |
| 容器内 `/run/devbox/SERVICES.md` | 服务与凭证摘要 |
| `<DEPLOY_DIR>/selftest/results.json` | 首轮与 svc test 两级自检结果（JSON） |
| `<DEPLOY_DIR>/`（安装器产物，600） | `.env`（0600）、`config.yaml`（0600）、`compose.yml`、`verify.sh`（0755）、`bin/svc`、`installer-snapshots/`（升级/重置自动留存）；安装器不落日志文件，需留痕时重定向（`bash install.sh … 2>&1 \| tee install.log`） |

### 7.3 深度排查

- 手册内问题先对照 docs/问题/troubleshooting-异常处理手册.md。
- 相关案例：docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md。
- 跨方案端口/顺序/卷/凭证问题先对照[《部署拓扑与依赖总览》](../部署方案集/部署拓扑与依赖总览.md)；
  部署与测试细节见[部署方案](../部署方案集/devbox-ssh/部署方案.md)与[测试方案](../部署方案集/devbox-ssh/测试方案.md)。
- 本手册未覆盖且安装器已实现的行为，以安装器实际输出为准并在验证走查时回填本手册。

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| 3.3 | 2026-12-16 | T-S4 套件镜像形态：§2.2 改五方案共用套件镜像 `deploy-suite:kit` 标准调用（契约 §1 逐字；旧 `devbox-ssh:kit` 用法段与 v21 kit CMD 遗留注删除），补 /work 强制挂载、HOST_WORK 三级探测（零传参）、端口占用检测（占用重问/`--force-port`）与部署报告自动生成行为说明（契约 §2 锚点）；§2.4/§6.4 部署报告改自动生成口径（ins_write_report 已实装）；§3.2 补套件等价命令与 env 注入仅高级用途注；§6.1/§6.2 补套件等价升级/回滚命令 |
| 3.2 | 2026-12-16 | GW-6 收口对齐（v26 方案集批次）：主入口 8000→**8001** 全文对齐＋避让规则（总览 §4.3）；容器清单改单容器 standalone 现实形态（删 sidecar 目标态表）；数据落点改**零命名卷**口径（删 `_ts-state` 命名卷记载）；新增 5.0 服务用途与使用方法总览（引总览用途表）、5.7 svc 运维入口（八动作＋退出码）、6.4 部署报告标注（待执行 T-D3）；§2.2 增形态 B 仓内直跑（GW-6 实跑口径）与 kit CMD 遗留注；§2.3 问卷 8 项与 questions.yaml 现行逐字核对一致（已核对）；§3 增 GW-6 S5 实跑命令；§4 容器名 devbox→devbox-ssh、/login 探针改 /（v21 已删会话门路由）、verify 子命令 usage 字面 auth 注记、run-tests.sh 方案根口径、§4.6 svc 验证门槛；§7 增 config.yaml bind 目录坑与 selftest 排查条目 |
| 3.1 | 2026-12-15 | 网关化决议修订（v22-GW）：问卷 10→8 项（删 DEPLOY_ENABLE_DSH/DEPLOY_ENABLE_MAGPIE，DSH 与 Magpie 改独立方案）；容器清单删 devbox-magpie；端口表/验证/日常使用删全部 DSH/Magpie 断言；新增 5.6 相关方案速查表；对外入口统一由 devbox-gw 网关代理（目标态见 devbox-gw 使用手册） |
| 3.1 | 2026-12-15 | installer 对齐销账（feat/v23-installer-final）：实装问卷 8 项顺序、幂等菜单字面、快照落位与 `--rollback`、verify 薄壳随产物落位（`<DEPLOY_DIR>/verify.sh`）、摘要三段式与打码、容器名/卷名派生口径按实装核销；TS_AUTHKEY 不属本方案问卷 |
| 3.0 | 2026-12-15 | 七章刀口版重写（docs/规范/24 规范），替代 v2.0 骨架版；问卷 10 项终稿口径（DEPLOY_* 对照表）与安装器共享；`<待 installer 对齐>` 条目按手册先行流程待安装器实现后逐章实测回填 |
| 2.0 | 2026-12-15 | 骨架版：七章大纲＋原 10 章与 guides 11 篇整篇并入（已被本版替代） |
