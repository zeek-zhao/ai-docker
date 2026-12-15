# devbox-ssh 使用手册（刀口版）

> ⚠ **v22-draft（网关化目标态，待阶段三实施验收）**
>
> 本手册按 v22-GW 网关化决议修订：本方案部署 **devbox-ssh 基座容器（＋可选 devbox-gw 网关）**；DSH 与 Magpie 为独立方案（devbox-dsh / magpie-gw），见各自使用手册。阶段三实施验收通过前，本标注不得撤销。
>
> **读者与目标**：你只拿到一个 kit 部署镜像（`ghcr.io/zeek-zhao/devbox-ssh:kit`）和一台 Linux 宿主机，目标是在半小时内得到一个可用的工作台栈：SSH 一个端口进容器、浏览器一个端口进全部面板。
>
> **阅读约定**：
> - 所有凭证一律 `<尖括号>` 占位符（紧邻说明取值来源），本手册与任何文档、仓库中都不允许出现真实凭证。
> - `<待 installer 对齐>` 表示该项以一键部署安装器的最终实现为准——本手册按「手册先行、按手册开发验收」流程编写（docs/tasks/整改方案-20261215b.md §8）。安装器已实装合入（feat/v23-installer-final，2026-12-15），本章标注已逐条销账为实装口径，逐章实测走查按第 4 章验证链进行。
> - 命令均为独立代码块，可逐块直接复制执行。

| 项目 | 内容 |
|---|---|
| 文档版本 | 3.1（七章刀口版；v22-GW 网关化决议修订） |
| 发布日期 | 2026-12-15 |
| 适用镜像 | 部署器 `ghcr.io/zeek-zhao/devbox-ssh:kit` ＋ 方案本体 `ghcr.io/zeek-zhao/devbox-ssh:<tag>` |
| 编写依据 | docs/规范/24-使用手册编写规范.md · docs/tasks/整改方案-20261215b.md §7/§8 |
| 事实来源 | docs/方案/devbox-ssh-01-方案.md · docs/规范/01-镜像管理规范.md（v3.4）· solutions/devbox-ssh/（tests 119 ok 基线）· docs/agent/环境-213.md（213 现役栈实测） |

## 1 你将得到什么

### 1.1 一句话

DevBox SSH 把「容器内 Linux 工作台」收敛成两个入口：**SSH 一个端口（默认 2222）进容器**，**Web 一个端口（默认 8000）进全部面板**；其余服务全部收进容器内回环，由 Caddy 统一入口分流，全站 https（自签证书）。

### 1.2 容器清单

部署完成的容器栈形态由问卷功能开关（`DEPLOY_ENABLE_*`，见第 2 章）决定：

| 容器 | 角色 | 出现条件 | 说明 |
|---|---|---|---|
| `devbox` | 方案本体：Caddy 统一入口、sshd、文件共享、终端、导航页 | 常驻 | `DEPLOY_ENABLE_VPN=1` 时内置 Xray 代理进程（默认关） |
| `devbox-gw` | 网关容器（tailscaled＋Caddy＋代理生成器；sidecar 模式挂 devbox netns） | `DEPLOY_ENABLE_TAILSCALE=1`（默认开） | userspace networking，无需宿主 TUN 设备 |

> 本方案部署 **devbox-ssh 基座容器（＋可选 devbox-gw 网关）**；DSH 与 Magpie 为独立方案，见各自手册（5.6 相关方案速查表）。上表为 v22 目标态形态，213 现役栈仍含 devbox-magpie（独立方案迁移前），栈切换待实施验收；容器名为 compose 模板固定值 `devbox-ssh`（`container_name` 显式声明，不随项目名派生）。

### 1.3 端口表

宿主面——对外只发布这两个端口：

| 端口 | 用途 | 问卷项 | 默认值 |
|---|---|---|---|
| 8000/tcp | 全站唯一 Web 入口（Caddy，https 自签） | `DEPLOY_WEB_PORT` | 8000 |
| 2222/tcp | SSH 入口（sshd 22 的宿主映射） | `DEPLOY_SSH_PORT` | 2222 |

容器内回环——仅在容器/栈网络内可见，不占用宿主端口面（按 213 现役栈实测，端口面收敛原则：`ss -ltnp | grep -E ':8000|:2222'` 之外宿主无本方案端口）：

| 端口 | 服务 |
|---|---|
| 3000 | HomePage 导航页（`/`） |
| 8081 | FileBrowser 数据视图（`/file-share/`，读写） |
| 8082 | FileBrowser 系统视图（`/sys-share/`，只读） |
| 7681 | ttyd 终端（`/term/`） |
| 9090 | portal 认证门 |
| 10000 / 10001 | Xray VLESS-WS / VLESS-XHTTP（默认未启用，启用才有监听） |

### 1.4 资源要求

| 项 | 要求 |
|---|---|
| 宿主系统 | Linux ＋ Docker Engine（含 compose v2 插件，`docker info` 可用） |
| 出网 | 可拉取 ghcr.io 镜像（部署器与方案本体） |
| 磁盘 | 预留 ≥10 GB（方案镜像约 5 GB，另留数据卷与文件区） |
| 内存 | 无实测门槛登记（销账：安装器不设资源门槛问卷项与校验；213 现役栈未见实测标定，手册作为验收标准时以本节实测回填） |
| 端口 | 宿主 8000、2222 未被占用 |

### 1.5 数据卷落点

| 落点 | 内容 | 说明 |
|---|---|---|
| `~/devbox-ssh/`（问卷项 `DEPLOY_DIR`） | 安装器产物：`.env`（600）、`config.yaml`（600）、验证/日志产物 | 问卷默认值，可改 |
| 命名卷（如 `devbox_tailscale-state`） | Tailscale 节点状态 | 卷名随 compose 项目名派生（`<项目名>_ts-state` 形态；升级/回滚/重置均不动卷）；213 现役栈同构实测 |
| 容器内 `/home/dev/data` | FileBrowser 数据视图根 | 通过 `/file-share/` 读写，SSH/SFTP 同路径可达 |

> `.env` 与 `config.yaml` 权限 600、内容含真实凭证，**严禁提交仓库或贴入文档**；手册与沟通中一律占位符。

## 2 一键部署

### 2.1 前置条件

1. Linux 宿主机装有 Docker Engine，`docker info` 正常（含 compose v2 插件）。
2. 宿主 8000、2222 端口空闲：

```bash
ss -ltnp | grep -E ':8000|:2222'
# 预期：无输出（被占用则先腾出端口，或改用第 3 章环境变量换端口）
```

3. 能拉取 ghcr.io 镜像（出网不畅时配置镜像加速后重试）。
4. （可选）GitHub Token 需 `Contents: Read` 权限——仅「从备份仓取既有配置」路径需要，环境变量 `GH_TOKEN` 方式传入，不落盘。

### 2.2 一条命令启动安装器

```bash
mkdir -p ~/devbox-ssh

docker run -it --rm \
  --network host \
  --pull always \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/devbox-ssh:/work \
  -e DEVBOX_UID="$(id -u)" \
  -e DEVBOX_GID="$(id -g)" \
  ghcr.io/zeek-zhao/devbox-ssh:kit
```

逐参数讲解：

| 参数 | 作用 | 缺省会怎样 |
|---|---|---|
| `-it` | 前台交互，问卷需要 TTY | 无 TTY 时安装器进入非交互模式（第 3 章） |
| `--rm` | 安装器退出即清理自身容器 | 宿主残留 exited 状态的安装器容器 |
| `--network host` | 安装器用宿主网络，直接探测端口与栈健康 | 端口探测/健康检查不可靠 |
| `--pull always` | 每次运行拉取最新 kit（`kit` 为 rolling tag） | 可能用到本地旧版安装器 |
| `-v /var/run/docker.sock:/var/run/docker.sock` | 安装器直接操作宿主 Docker（起停/检查方案容器） | 安装器无法部署，前置检查即报错退出 |
| `-v ~/devbox-ssh:/work` | 部署产物落点挂载（左值即 `DEPLOY_DIR`） | 问卷默认目录落不了盘 |
| `-e DEVBOX_UID="$(id -u)"` / `-e DEVBOX_GID="$(id -g)"` | 产物文件属主对齐当前用户 | 产物属 root，后续编辑不便 |
| `-e GH_TOKEN=<ghp_xxxx>`（可选，见 2.1-4） | 备份仓取配置路径的凭证 | 仅本地新装可用，备份仓路径报错 |

### 2.3 问卷逐项讲解（终稿口径）

问卷共 8 项（v22-GW 网关化决议：删除 DEPLOY_ENABLE_DSH 与 DEPLOY_ENABLE_MAGPIE 两项，DSH 与 Magpie 能力移入独立方案）；共享终稿口径如下（与安装器 questions.yaml 一一对应，逐字一致）：

```text
DEPLOY_DIR=~/devbox-ssh
DEPLOY_WEB_PORT=8000
DEPLOY_SSH_PORT=2222
DEPLOY_IMAGE_TAG=latest（建议 digest）
DEPLOY_ENABLE_VPN=0
DEPLOY_ENABLE_TLS=1
DEPLOY_ENABLE_TAILSCALE=1
DEPLOY_ADMIN_PASSWORD=自动生成
```

逐项说明（实装问卷 8 项顺序：部署目录 → Web 端口 → SSH 宿主端口 → 镜像 tag → VPN → TLS → Tailscale → 管理员密码；提示文案以 `questions.yaml` 为准；全部直接回车即采用默认值完成部署）：

| 问卷项 | 默认值 | 说明 |
|---|---|---|
| `DEPLOY_DIR` | `~/devbox-ssh` | 部署目录：`.env`、`config.yaml`、日志产物都落这里；与 2.2 命令中 `-v` 挂载左值一致 |
| `DEPLOY_WEB_PORT` | `8000` | 全站唯一 Web 入口；被占则换一个（如 8443）并同步改 2.2 命令 `-v` 之外的访问地址 |
| `DEPLOY_SSH_PORT` | `2222` | SSH 宿主端口，映射容器内 22 |
| `DEPLOY_IMAGE_TAG` | `latest`（建议 digest） | 方案本体镜像 tag；`latest` 为 rolling 更新源，生产建议 `stable-<yyyymmdd>` 或 digest 锚点（docs/规范/01-镜像管理规范.md §6.5） |
| `DEPLOY_ENABLE_VPN` | `0` | Xray 代理链路开关；默认关，`1` 时容器内起 Xray 并开放 `/vless`、`/vws` 路由 |
| `DEPLOY_ENABLE_TLS` | `1` | `1`＝Caddy 自签证书、全站 https；`0`＝明文 http（仅内网排查用） |
| `DEPLOY_ENABLE_TAILSCALE` | `1` | `devbox-gw` sidecar，三链路访问（5.4 节） |
| `DEPLOY_ADMIN_PASSWORD` | 自动生成 | 回车留空＝安装器生成强管理密码并在完成输出中给出（5.2 节凭证获取）；也可显式传入自定义值 |

### 2.4 安装完成后你会看到

安装器完成输出应包含以下要素（实装摘要三段式：部署目录与栈状态 → 访问入口与凭证（secret 前 2 后 2 打码，`--show-secrets` 全显）→ 部署产物清单）：

- 面板地址：`https://<宿主IP>:8000`
- 管理密码：`<ADMIN_PASSWORD>`（自动生成时随输出给出）
- SSH：`ssh -p 2222 dev@<宿主IP>`
- 配置文件路径：`<DEPLOY_DIR>/config.yaml`
- 验证结果：`PASS=<N> FAIL=0`（verify 全绿，见第 4 章）

> 本命令部署产物＝**devbox-ssh 基座容器（＋可选 devbox-gw 网关）**；DSH 与 Magpie 为独立方案，见各自使用手册（5.6 相关方案速查表）。

## 3 非交互部署

所有问卷项都可用 `DEPLOY_*` 环境变量覆盖；安装器检测到无 TTY（管道、CI、`docker run -i`）时自动进入非交互模式，不再提问，全部按显式环境变量（未给则默认值）执行。

### 3.1 DEPLOY_* 环境变量表

| 环境变量 | 默认值 | 对应问卷项 |
|---|---|---|
| `DEPLOY_DIR` | `~/devbox-ssh` | 部署目录 |
| `DEPLOY_WEB_PORT` | `8000` | Web 端口 |
| `DEPLOY_SSH_PORT` | `2222` | SSH 端口 |
| `DEPLOY_IMAGE_TAG` | `latest`（建议 digest） | 方案本体镜像 tag |
| `DEPLOY_ENABLE_VPN` | `0` | Xray 代理链路 |
| `DEPLOY_ENABLE_TLS` | `1` | 全站 https |
| `DEPLOY_ENABLE_TAILSCALE` | `1` | Tailscale sidecar |
| `DEPLOY_ADMIN_PASSWORD` | 自动生成（留空/不设） | 管理密码 |

### 3.2 一条示例命令（显式声明全部默认值）

```bash
mkdir -p ~/devbox-ssh

docker run -i --rm \
  --network host \
  --pull always \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/devbox-ssh:/work \
  -e DEVBOX_UID="$(id -u)" \
  -e DEVBOX_GID="$(id -g)" \
  -e DEPLOY_DIR=~/devbox-ssh \
  -e DEPLOY_WEB_PORT=8000 \
  -e DEPLOY_SSH_PORT=2222 \
  -e DEPLOY_IMAGE_TAG=latest \
  -e DEPLOY_ENABLE_VPN=0 \
  -e DEPLOY_ENABLE_TLS=1 \
  -e DEPLOY_ENABLE_TAILSCALE=1 \
  ghcr.io/zeek-zhao/devbox-ssh:kit
```

> 注意：`DEPLOY_DIR` 的值必须与 `-v` 挂载左值一致（安装器经 `/work` 访问该宿主目录）。非交互完成判据与交互模式相同：`PASS=<N> FAIL=0` 且 2.4 节要素齐备。

## 4 部署后验证

### 4.1 容器状态

```bash
docker ps --filter name=devbox
```

预期输出（形态，容器名/镜像 tag 以实际部署为准）：

```text
CONTAINER ID   IMAGE                                        STATUS         PORTS                                          NAMES
xxxxxxxxxxxx   ghcr.io/zeek-zhao/devbox-ssh:<tag>   Up 2 minutes   0.0.0.0:8000->8000/tcp, 0.0.0.0:2222->2222/tcp   devbox
xxxxxxxxxxxx   <tailscale 镜像>                             Up 2 minutes   （与 devbox 共享网络栈）                        devbox-gw
```

判据：上表容器 STATUS 均为 `Up`；主容器健康检查 healthy：

```bash
docker inspect -f '{{.State.Health.Status}}' devbox
# 预期：healthy
```

### 4.2 Web 入口连通性（宿主上执行）

```bash
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8000/
# 预期：200 或 302

curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8000/login
# 预期：200 或 302（栈健康检查同款目标）

curl -skI https://127.0.0.1:8000/file-share/ | head -1
# 预期：HTTP/2 308（补斜杠重定向）或 200/302
```

LAN 实测参考（213 现役栈）：浏览器直接打开 `https://10.22.67.213:8000`，自签证书接受一次后进入入口页。

### 4.3 verify.sh 全绿

verify 按服务分项检查，`all` 汇总任一 FAIL 退出码 1。宿主薄壳与容器内两条等价路径：

```bash
# 方式一：宿主薄壳（部署产物内：`<DEPLOY_DIR>/verify.sh`——安装器自动从方案 deploy 目录复制落位并 +x，可 `bash <DEPLOY_DIR>/verify.sh [服务]` 直跑）
bash ~/devbox-ssh/verify.sh all

# 方式二：容器内直接执行（与 CI、验证记录同一口径）
docker exec devbox /usr/local/share/devbox/tools/v21/verify all
```

子命令与通过判据：

| 子命令 | 检查内容 | 通过判据 |
|---|---|---|
| `caddy` | Caddy 入口 https 直达 ＋ `network.hosts` 多站点 | 全部 200/302 |
| `direct` | `/`、`/file-share/`、`/term/` 直达 | 200 或 302 |
| `filebrowser` | 8081 在线 ＋ dev 凭证可登录 | JWT 登录成功 |
| `homepage` | 3000 渲染 ＋ services.yaml 两层导航 | 校验通过 |
| `terminal` | ttyd `/term/` | 200 |
| `ssh` | sshd 进程 ＋ 22 端口 banner | 出现 `SSH-2.0` banner |
| `vpn` | Xray 进程 ＋ 10000 监听 | `DEPLOY_ENABLE_VPN=0` 时打印 `SKIP vpn`（预期，非失败） |
| `all` | 全部汇总 | 任一 FAIL → 退出码 1 |

预期全绿输出（形态）：

```text
[verify] PASS caddy:入口直达
[verify] PASS direct:根路径 200
...
[verify] 汇总 PASS=<N> FAIL=0
```

明细日志：容器内 `/run/devbox/verify.log`。

### 4.4 bats 测试（可选，方案开发者）

```bash
cd solutions/devbox-ssh
./tests/run-tests.sh        # 内部即 bats .
# 基线：119 ok（v22 阶段二 tests/ 全套基线；docs/方案/devbox-ssh-01-方案.md 旧口径 111 用例以本基线为准）
```

### 4.5 浏览器访问点汇总

| 入口 | URL | 说明 |
|---|---|---|
| 全站入口 | `https://<宿主IP>:8000` | 自签证书，首次需接受 |
| LAN 实测参考 | `https://10.22.67.213:8000` | 213 现役栈 |

## 5 日常使用

### 5.1 服务入口一览

统一入口为 `https://<宿主IP>:8000`，路径分流：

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
| Tailscale | `DEPLOY_ENABLE_TAILSCALE=1` 时 sidecar 加入 tailnet；authkey 在 Tailscale 管理台 `login.tailscale.com/admin/settings/keys`（Auth keys 区）申请；注入方式与节点名详见 devbox-gw 使用手册（销账：本方案问卷不含 authkey 问，节点入网经 devbox-gw 方案问卷或既有 ts-state 卷身份，authkey 管理以 devbox-gw 手册为准） |

> 真实凭证永不入库：`.env`/`config.yaml` 均 600 且不入版本控制；文档与沟通一律占位符。

### 5.3 文件共享

- `/file-share/`（读写）：放进 `/home/dev/data` 的文件，Web、SSH/SFTP、TS 链路三侧可达：

```bash
scp -P 2222 <本地文件> dev@<宿主IP>:/home/dev/data/
```

- `/sys-share/`（只读）：系统侧视图，只看不改。
- 不要把宿主敏感目录（docker.sock、`~/.ssh`、凭证目录）挂进数据视图。

### 5.4 Tailscale 三链路

`DEPLOY_ENABLE_TAILSCALE=1` 时，同一入口有三种访问链路（213 现役栈同构形态）：

| 链路 | 形态 | 示例 |
|---|---|---|
| ① 局域网 | `https://<LAN-IP>:8000` | `https://10.22.67.213:8000` |
| ② Tailscale IP | 经 tailnet 直达入口端口 | `http://100.x.y.z:8000`（节点上线后 `tailscale ip` 可查） |
| ③ MagicDNS | `https://<节点名>.<tailnet>.ts.net` | 多站点 SAN 见 `config.yaml` 的 `network.hosts` |

> v22 目标态：三链路由 devbox-gw 网关统一提供——LAN `http://<LAN_IP>:8000/`、TS `https://<TS_IP>/`（tailscale serve 443 复用 8000）、短域名 `https://<服务短名>.<TS短名>/`；终结形态以 devbox-gw 使用手册为准（销账：三链路由属 devbox-gw 方案——其安装器渲染 `proxies.yaml` 落位部署目录，LAN_IP/TS_IP 由 derive 写入；本方案侧不在渲染范围）。sidecar 为 userspace networking，无需宿主 TUN。跨网访问、节点命名与孤儿设备清理详见 devbox-gw 使用手册与 docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md。

### 5.5 SSH 使用

```bash
ssh -p 2222 dev@<宿主IP>
```

- 首次密码登录后建议在 `config.yaml` 的 `auth.users[0].ssh_pubkey` 配置公钥——配置公钥后 SSH 关闭密码登录（推荐收敛口）。
- 容器内长会话用 `tmuxs`（方案内置入口）。
- 文件传输见 5.3 节 SFTP/scp。

### 5.6 相关方案速查表

v22-GW 网关化决议后，以下能力拆分为独立方案，以各自手册为准：

| 能力 | 方案 / 手册 | 一句话定位 |
|---|---|---|
| DSH 应用层容器（基座＋DSH 组件＋Magpie 上游接线） | docs/使用手册/devbox-dsh-使用手册.md | DSH 面板宿主；对外入口由 devbox-gw 网关代理，本容器不自持对外入口 |
| Magpie 面板与 `/v1` 网关、MCP hub | docs/使用手册/magpie-gw-使用手册.md | 网关容器＋magpie 应用两容器目标态 |
| MCP 四站网关与 hub 注册 | docs/使用手册/mcp-gw-使用手册.md | mcp-gw.yaml 一处定义四站；端点注册进 Magpie hub |
| 通用网关（tailscaled＋Caddy＋代理生成器、proxies.yaml） | docs/使用手册/devbox-gw-使用手册.md | 各方案对外入口统一代理 |

## 6 升级与回滚

### 6.1 升级

重跑第 2 章安装命令（`--pull always` 保证 kit 本体最新）；安装器检测到既有部署后进入幂等菜单（口径＝docs/tasks/整改方案-20261215b.md §7；实装菜单字面：`[U]升级（拉新镜像，数据/配置不动） [R]重置（重新问卷，数据卷保留） [V]查看 [Q]退出`——交互单键选择、无回车默认项；非交互需显式 `--upgrade` / `--reset` / `--rollback` / `--view`）：

```text
检测到既有部署
[U] 升级  [R] 重置  [V] 查看
```

- 选 `[U]` 升级：拉取 `DEPLOY_IMAGE_TAG` 新镜像 → 重组栈；**数据卷与 `<DEPLOY_DIR>` 配置产物不动** → 自动 verify → 输出变更摘要。
- 升级后按第 4 章重跑验证。
- 镜像 tag 建议：生产环境把 `DEPLOY_IMAGE_TAG` 定到 `stable-<yyyymmdd>` 或 digest 锚点后再升级（docs/规范/01-镜像管理规范.md §6.5），`latest` 是 rolling 更新源，不保证内容不变。

### 6.2 回滚

```bash
docker run -it --rm \
  --network host \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/devbox-ssh:/work \
  ghcr.io/zeek-zhao/devbox-ssh:kit --rollback
```

- 回滚基于安装器的部署快照（升级前记录的镜像 digest ＋ 配置 hash），恢复到上一个可用形态；回滚完成后重跑第 4 章验证。
- 快照文件位置 `<DEPLOY_DIR>/installer-snapshots/<时间戳>/`（`digest` / `env.bak`[0600] / `env.hash` / `compose.yml`）；回滚输出样例：`回滚目标镜像：<digest>（快照 <路径>）`（口径＝整改方案-20261215b.md §7；`--rollback` 单级回最新一份，digest 固定重组栈并还原 .env）。

### 6.3 数据卷说明

- 升级与回滚都**不动**：命名卷（Tailscale state 等，卷名随 compose 项目名派生，`<项目名>_ts-state` 形态）与 `<DEPLOY_DIR>` 下配置产物。
- 删除卷＝数据丢失；执行 `[R]` 重置前先备份 `<DEPLOY_DIR>` 与确认卷清单（`docker volume ls`）。
- `[R]` 重置**不清理**数据卷：重新问卷 + 快照留存 + `--force-recreate` 重组栈，命名卷原样保留（实装口径；菜单文案已明示「数据卷保留」）。

## 7 故障排查

### 7.1 现象 → 原因 → 处置

| # | 现象 | 原因 | 处置 |
|---|---|---|---|
| 1 | `docker run` 报 docker.sock 权限/未挂载 | 漏挂 `-v /var/run/docker.sock` 或当前用户不在 docker 组 | 补挂载；或 `sudo usermod -aG docker $USER` 后重新登录再试 |
| 2 | 端口冲突（8000/2222 被占） | 宿主已有服务占端口 | `ss -ltnp | grep -E ':8000|:2222'` 定位占用者；换 `DEPLOY_WEB_PORT`/`DEPLOY_SSH_PORT` 重跑 |
| 3 | 容器反复重启 / 不 healthy | 配置缺失或非法；镜像拉取失败 | `docker logs devbox`；出现「唯一配置源 /etc/devbox/config.yaml 不存在」→ 重跑安装器本地新装 |
| 4 | 页面 503 | HomePage 未就绪（过渡态）或崩溃 | 等待约 2 分钟；持续 503 看 `docker logs devbox` |
| 5 | verify 某项 FAIL | 对应服务未起或凭证不符 | `docker exec devbox /usr/local/share/devbox/tools/v21/verify <子命令>`；明细看容器内 `/run/devbox/verify.log` |
| 6 | 备份仓路径 401 | `GH_TOKEN` 缺 `Contents: Read` 或过期 | 换有效 fine-grained token；仅本地新装路径可不用 token |
| 7 | 拉镜像超时 | 出网不畅（ghcr.io 慢/断） | 配置镜像加速或代理后重试；213 实测出海链路需重试 |
| 8 | Tailscale 节点不上线 | authkey 无效/过期；同名牌孤儿设备 | `/term/` 内 `tailscale status`；孤儿设备清理与 API key 用法见 devbox-gw 使用手册 |
| 9 | https 证书告警 | 自签证书（`DEPLOY_ENABLE_TLS=1` 默认） | 浏览器接受一次；或在 `config.yaml` `network.hosts` 加站点 SAN 后重启栈 |

### 7.2 日志与产物位置

| 位置 | 内容 |
|---|---|
| `docker logs devbox` | 启动序列与入口报错（ERR trap 打印文件/行/命令/退出码） |
| 容器内 `/run/devbox/verify.log` | verify 分项明细 |
| 容器内 `/run/devbox/SERVICES.md` | 服务与凭证摘要 |
| `<DEPLOY_DIR>/`（安装器产物，600） | `.env`（0600）、`compose.yml`、`verify.sh`（0755）、`installer-snapshots/`（升级/重置自动留存）；安装器不落日志文件，需留痕时重定向（`bash install.sh … 2>&1 | tee install.log`） |

### 7.3 深度排查

- 手册内问题先对照 docs/问题/troubleshooting-异常处理手册.md。
- 相关案例：docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md。
- 本手册未覆盖且安装器已实现的行为，以安装器实际输出为准并在验证走查时回填本手册。

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| 3.1 | 2026-12-15 | 网关化决议修订（v22-GW）：问卷 10→8 项（删 DEPLOY_ENABLE_DSH/DEPLOY_ENABLE_MAGPIE，DSH 与 Magpie 改独立方案）；容器清单删 devbox-magpie；端口表/验证/日常使用删全部 DSH/Magpie 断言；新增 5.6 相关方案速查表；对外入口统一由 devbox-gw 网关代理（目标态见 devbox-gw 使用手册） |
| 3.1 | 2026-12-15 | installer 对齐销账（feat/v23-installer-final）：实装问卷 8 项顺序、幂等菜单字面、快照落位与 `--rollback`、verify 薄壳随产物落位（`<DEPLOY_DIR>/verify.sh`）、摘要三段式与打码、容器名/卷名派生口径按实装核销；TS_AUTHKEY 不属本方案问卷 |
| 3.0 | 2026-12-15 | 七章刀口版重写（docs/规范/24 规范），替代 v2.0 骨架版；问卷 10 项终稿口径（DEPLOY_* 对照表）与安装器共享；`<待 installer 对齐>` 条目按手册先行流程待安装器实现后逐章实测回填 |
| 2.0 | 2026-12-15 | 骨架版：七章大纲＋原 10 章与 guides 11 篇整篇并入（已被本版替代） |
