# devbox-gw 使用手册（刀口版 · 通用网关）

> ⚠ **v22-draft（网关化目标态，待阶段三实施验收）**
>
> 本手册为 v22-GW 网关化决议的**目标态终稿＝开发验收标准**（手册先行）：通用网关容器（devbox-gw）集中代理各方案对外入口。阶段三实施完成并逐章走查通过前，本标注不得撤销；实施验收通过后改为生效版。现役 213 旧形态（devbox-ts sidecar）与本文目标态的差异以本手册为准（文档面引用已随 devbox-ts→devbox-gw 改名同步）。

| 项目 | 内容 |
|---|---|
| 方案 | `devbox-gw`（通用网关一键部署） |
| 刀口形态 | 安装器镜像 `ghcr.io/zeek-zhao/devbox-gw:kit`（宿主零克隆、零构建） |
| 版本 / 日期 | v3.0（网关化目标态）/ 2026-12-15 |
| 读者 | from-zero 新运维（零基础按章照做即可部署、验证、运维） |
| 事实源 | 本文即目标态契约（与 contract 代理共享 DEPLOY_* 口径）；`docs/方案/devbox-gw-01-方案.md`；`common/ts/`（ts-cli 十一子命令）；真机 213 现役栈核对 |
| 红线 | 凭证一律占位符（本文 `<你的authkey>` 等），真实密钥只进安装器交互或本机 `.env`，绝不入库 |

---

## 1 你将得到什么

### 1.1 服务清单

跑完第 2 章的一条命令后，宿主机上将得到：

| 交付物 | 说明 |
|---|---|
| `devbox-gw` 网关容器 | 通用网关：**supervisord 单容器管理三件套**——`tailscaled`（可选开关）＋ `Caddy` ＋ 代理生成器 |
| 1 个 tailnet 节点 | `DEPLOY_ENABLE_TAILSCALE=1` 时以 `DEPLOY_TS_NODE_NAME`（默认 `devbox-gw`）注册进你的 Tailscale 私有网络；`=0` 时为纯代理模式，不接 tailnet，网关功能不受影响 |
| 一份集中代理配置 | 部署目录 `proxies.yaml`：跨方案全服务条目，每条 feature 开关门控，**条目关→代理不生成**（见 1.6 / 2.5） |
| Web 代理入口 | `8000`（`DEPLOY_WEB_PORT`）：LAN 与 TS 双链路**共用同一端口**（TS 侧由 tailscale serve 443 复用，见 1.4） |

### 1.2 网关容器内部（supervisord 三件套）

| 进程 | 角色 | 出现条件 |
|---|---|---|
| `tailscaled` | Tailscale 守护进程，把网关所在网络栈接入 tailnet | 仅 `DEPLOY_ENABLE_TAILSCALE=1` |
| `caddy` | 唯一入口反代：按代理生成器渲染的多站点配置分流 | 常驻 |
| 代理生成器 | 读 `proxies.yaml` ＋ `.env` 开关，渲染 Caddy 多站点配置并触发 reload | 渲染任务（`gw-reload` 触发）<待 contract 对齐：常驻或按需以实现为准> |

容器内统一管理入口：`docker exec devbox-gw supervisorctl status`。

### 1.3 双模式（sidecar / 独立）

| 模式 | 问卷 `DEPLOY_MODE` | 形态 | 端口发布 |
|---|---|---|---|
| sidecar（默认） | `sidecar` | 网关以 `network_mode` 挂**主容器** netns（`DEPLOY_UPSTREAM_CONTAINER` 指定主容器名），与主容器同一网络栈 | 网关自身不发布端口；`8000` 由主容器栈编排发布 |
| 独立 | `standalone`（取值字面 <待 contract 对齐>） | 网关自持 netns，独立成栈 | 网关容器自身发布 `0.0.0.0:8000` |

两种模式下 Caddy 都监听 `8000` 并按同一份 `proxies.yaml` 分流；差异只在「端口由谁发布」。

### 1.4 端口表

| 端口 | 协议 | 链路 | 说明 |
|---|---|---|---|
| `8000`（`DEPLOY_WEB_PORT` 可改） | HTTP | LAN：`http://<LAN_IP>:8000/` | Caddy 直达；LAN 侧明文为内网边界取舍 <待 contract 对齐：LAN 侧是否终结 https> |
| `443` | HTTPS | TS：`https://<TS_IP>/` | tailscale serve 443 → `127.0.0.1:8000` 复用（`DEPLOY_ENABLE_TS_SERVE=1`；serve 配置文件轨 `ts-serve.json`，AllowFunnel=false） |
| `443` | HTTPS | TS 短域名：`https://<服务短名>/` | 同上；MagicDNS 名解析到 TS IP（100.x） |

### 1.5 三组 host（单 Caddy 多站点块）

代理生成器为每条 `proxies.yaml` 条目渲染**单 Caddy 多站点块**，三组 host 同栈互备：

| host 组 | 形态 | 示例 |
|---|---|---|
| LAN IP | `http://<LAN_IP>:8000/<路径>` | `http://192.168.1.10:8000/term/` |
| TS IP | `https://<TS_IP>/<路径>` | `https://100.101.102.103/term/` |
| 短域名 | `https://<服务短名>.<TS短名>/`（每服务一主机，免路径前缀） | `https://term.<TS短名>/`（现役 magpie 栈即此形态） |

### 1.6 proxies.yaml（代理唯一输入）

位置：部署目录 `<DEPLOY_DIR>/proxies.yaml`，是网关代理的**唯一输入**。schema 契约：`proxies[]`，每条 `{name, port, feature, scheme, note}`：

| 字段 | 含义 |
|---|---|
| `name` | 服务短名＝短域名主机段（`<name>.<TS短名>`） |
| `port` | 上游服务端口（网关所在网络栈内可达） |
| `feature` | 开关门控：`always`＝常驻生成；或部署目录 `.env` 的开关名（如 `ENABLE_FILES`）——开关=0 时该条目代理不生成 |
| `scheme` | 上游协议：`http` / `https` |
| `note` | 备注（人读，不参与渲染） |

完整示例见 2.5。条目增删改后执行 `gw-reload` 生效（见 5.1）。

### 1.7 Tailscale 节点注册说明（仅 `DEPLOY_ENABLE_TAILSCALE=1`）

- 注册靠 **auth key**（`DEPLOY_TS_AUTHKEY`，TS=1 时必填）：容器启动后免交互登录 Tailscale，控制面随即出现以 `DEPLOY_TS_NODE_NAME` 命名的节点。
- 节点 FQDN 形如 `devbox-gw.<tailnet名>.ts.net`（MagicDNS 域）。`<TS短名>`／`<tailnet名>` 在 Tailscale 管理台（login.tailscale.com）可见；部署完成后也可用 5.4 的 `extract-hosts.sh` 直接取回本节点 FQDN 与 100.x 地址。
- auth key 获取：管理台 → Settings → Keys → Generate auth key。一次性部署勾选 **Single-use**；需反复重建容器时选 **Reusable**。
- 节点身份（`tailscaled.state`）随 `ts-state` 卷持久化，重建容器不掉登录（见第 6 章）。

### 1.8 资源要求与依赖

| 项 | 要求 |
|---|---|
| 主机 | Linux，已装 Docker（含 compose v2 插件），`/var/run/docker.sock` 可用 |
| 内存 / 磁盘 | 网关容器约 100MB 量级内存；建议 ≥ 1GB 空闲内存、≥ 5GB 磁盘（参考值 <待 contract 对齐>） |
| 网络 | 拉取镜像需可达 `ghcr.io`；`DEPLOY_ENABLE_TAILSCALE=1` 时节点注册与保活需可达 Tailscale 控制面（login.tailscale.com）；`api.tailscale.com` 仅 ts-cli API 类子命令需要（可选） |
| 权限 | 安装器经挂载的 docker.sock 操作宿主 Docker，执行账号需有 docker 权限；sidecar 模式需能操作 `DEPLOY_UPSTREAM_CONTAINER` 指定的主容器 |

---

## 2 一键部署

### 2.1 前置条件

1. 宿主机 Docker 正常运行：`docker info` 无报错。
2. 宿主 `8000`（或自定义 `DEPLOY_WEB_PORT`）端口未被占用——**独立模式**必查；sidecar 模式该端口由主容器栈发布，以主方案手册为准。
3. `DEPLOY_ENABLE_TAILSCALE=1` 时已生成 auth key（见 1.7）。
4. sidecar 模式：主容器已在运行（`DEPLOY_UPSTREAM_CONTAINER` 填它的容器名，如 `devbox`）。

### 2.2 安装命令（宿主机任意目录执行）

统一入口为 `install.sh`（GW-4 一键部署统一入口，五方案共用）。两种形态：

**形态 A：kit 镜像（宿主零克隆，推荐）**

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/devbox-gw:/work ghcr.io/zeek-zhao/devbox-gw:kit
```

安装器在 kit 镜像内自动启动（内部即执行 `install.sh --scheme devbox-gw`），经 docker.sock 操作宿主 Docker；产物落盘到挂载的宿主 `DEPLOY_DIR`。

**形态 B：仓内直跑（有仓环境）**

```bash
bash common/deploy/install.sh --scheme devbox-gw            # 交互问卷
bash common/deploy/install.sh --list                        # 列出可装方案
```

**常用参数（透传 installer）：**

| 参数 | 作用 |
|---|---|
| `--deploy-dir <目录>` | 覆盖落位目录（缺省走问卷默认 `~/devbox-gw`） |
| `--non-interactive` / `--yes` | 非交互（配 `-e DEPLOY_*` 全量注入，缺项取默认值） |
| `--upgrade` / `--reset` / `--rollback` / `--view` | 既有部署动作（非交互检测到既有部署时必选其一） |
| `--dry-run` | 只渲染产物不拉栈 |
| `--show-secrets` | 摘要凭证全显（默认前 2 后 2 打码） |

非交互 fresh 示例：

```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v ~/devbox-gw:/work \
  -e DEPLOY_NONINTERACTIVE=1 -e DEPLOY_ENABLE_TAILSCALE=0 -e DEPLOY_MODE=sidecar \
  -e DEPLOY_UPSTREAM_CONTAINER=devbox ghcr.io/zeek-zhao/devbox-gw:kit
```

### 2.3 交互问卷逐项讲解（终稿口径，与 contract 逐字一致）

问卷共 9 项；**`DEPLOY_ENABLE_TAILSCALE=0` 时跳过 TS_AUTHKEY、DEPLOY_TS_NODE_NAME、DEPLOY_ENABLE_TS_SERVE 三个 TS 相关问项，实际问 6 项**。

| # | 问卷项（环境变量名） | 默认值 | 怎么填 |
|---|---|---|---|
| 1 | `DEPLOY_DIR` | `~/devbox-gw` | 部署产物目录（宿主路径）。`.env`、`proxies.yaml` 等编排产物落盘于此，升级/回滚/卸载均以它为基准。直接回车接受默认 |
| 2 | `DEPLOY_WEB_PORT` | `8000` | Web 代理端口（LAN/TS 共用）。冲突时改（如 `8443`），后续所有访问地址随动 |
| 3 | `DEPLOY_ENABLE_TAILSCALE` | `1` | Tailscale 开关。`0`＝纯代理模式（不接 tailnet，问卷跳过 TS 三问项） |
| 4 | `DEPLOY_TS_AUTHKEY` | 无（**TS=1 必填**；secret，输入不回显） | 粘贴 1.7 生成的 auth key 后回车。缺失时安装器拒绝继续、不会带空凭证拉起 |
| 5 | `DEPLOY_TS_NODE_NAME` | `devbox-gw` | tailnet 节点名，决定 FQDN（`devbox-gw.<tailnet名>.ts.net`）。仅字母、数字、连字符 |
| 6 | `DEPLOY_ENABLE_TS_SERVE` | `1` | tailscale serve 开关：`1`＝TS 侧 443 反代到 8000（`https://<TS_IP>/` 链路）；`0`＝仅 8000 直达 |
| 7 | `DEPLOY_MODE` | `sidecar` | 网关双模式（见 1.3）：`sidecar`＝挂主容器 netns；独立＝自持 netns 发布端口 |
| 8 | `DEPLOY_UPSTREAM_CONTAINER` | 无（**sidecar 模式必填**） | 主容器名（如 `devbox`、`devbox-dsh` 的主容器）。独立模式不问 |
| 9 | `DEPLOY_IMAGE_TAG` | `latest` | 部署镜像 tag。生产建议锁内容 tag 或 digest（见第 6 章） |

### 2.4 问卷结束后的自动流程

安装器依次：按问卷渲染部署产物到 `DEPLOY_DIR`（compose / `.env` / `proxies.yaml` 骨架）→ 经 docker.sock 拉起网关容器 → supervisord 拉起三件套 → 代理生成器渲染 Caddy 多站点配置并 reload →（TS=1）authkey 登录注册节点 →（TS_SERVE=1）配置 serve → 收尾打印部署完成摘要（访问地址、节点名、产物目录）。

> 摘要版式与产物文件清单 <待 contract 对齐>：以安装器实际输出为准；部署是否成功按第 4 章逐项验证判定。

### 2.5 proxies.yaml 完整示例（schema 契约）

部署目录 `<DEPLOY_DIR>/proxies.yaml`（跨方案全服务条目；feature 开关取自部署目录 `.env`）：

```yaml
# devbox-gw 代理唯一输入：条目关（feature 对应开关=0）→ 代理不生成
proxies:
  - name: ssh          # 服务短名＝短域名主机段 <name>.<TS短名>
    port: 22           # 上游端口（网络栈内可达）
    feature: always    # 开关门控：always=常驻生成
    scheme: http       # 上游协议 http|https
    note: devbox 基座 SSH/SFTP 通道
  - name: ttyd
    port: 7681
    feature: always
    scheme: http
    note: Web 终端
  - name: files
    port: 8081
    feature: ENABLE_FILES   # .env 的 ENABLE_FILES=1 才生成
    scheme: http
    note: 文件共享（filebrowser）
  - name: dsh
    port: 3081
    feature: ENABLE_DSH
    scheme: http
    note: DSH 面板（devbox-dsh 方案）
  - name: magpie
    port: 3425
    feature: ENABLE_MAGPIE
    scheme: http
    note: Magpie 网关 /v1 与 MCP hub（magpie 方案）
  - name: mcp-gw
    port: 8888
    feature: ENABLE_MCPGW
    scheme: http
    note: MCP 四站网关（mcp-gw 方案）
```

> 上表六条为**形态示例**（覆盖基座/DSH/Magpie/mcp-gw 四类上游）；实际条目按你的部署组合增删。`ENABLE_FILES/ENABLE_DSH/ENABLE_MAGPIE/ENABLE_MCPGW` 等开关名与取值来源（部署目录 `.env`）<待 contract 对齐>。

---

## 3 非交互部署

问卷 9 项全部经 `-e` 注入时安装器全程无交互；`DEPLOY_ENABLE_TAILSCALE=0` 时按 6 项提供即可；`DEPLOY_TS_AUTHKEY` 在 TS=1 时缺失仍会拒绝继续（必填项）。

### 3.1 DEPLOY_* 环境变量表

| 参数名 | 默认值 | 含义 | 示例 |
|---|---|---|---|
| `DEPLOY_DIR` | `~/devbox-gw` | 部署产物目录（宿主路径） | `DEPLOY_DIR="$HOME/devbox-gw"` |
| `DEPLOY_WEB_PORT` | `8000` | Web 代理端口（LAN/TS 共用） | `DEPLOY_WEB_PORT=8000` |
| `DEPLOY_ENABLE_TAILSCALE` | `1` | Tailscale 开关（0=纯代理模式） | `DEPLOY_ENABLE_TAILSCALE=1` |
| `DEPLOY_TS_AUTHKEY` | 无（TS=1 必填，secret） | Tailscale auth key，节点注册凭证 | `DEPLOY_TS_AUTHKEY="<你的authkey>"` |
| `DEPLOY_TS_NODE_NAME` | `devbox-gw` | tailnet 节点名 | `DEPLOY_TS_NODE_NAME=devbox-gw` |
| `DEPLOY_ENABLE_TS_SERVE` | `1` | tailscale serve 443→8000 复用开关 | `DEPLOY_ENABLE_TS_SERVE=1` |
| `DEPLOY_MODE` | `sidecar` | sidecar / 独立双模式 | `DEPLOY_MODE=sidecar` |
| `DEPLOY_UPSTREAM_CONTAINER` | 无（sidecar 必填） | 主容器名（挂其 netns） | `DEPLOY_UPSTREAM_CONTAINER=devbox` |
| `DEPLOY_IMAGE_TAG` | `latest` | 部署镜像 tag | `DEPLOY_IMAGE_TAG=latest` |

### 3.2 非交互示例

```bash
# TS=1 sidecar 全量 9 项
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -e DEPLOY_DIR="$HOME/devbox-gw" \
  -e DEPLOY_WEB_PORT=8000 \
  -e DEPLOY_ENABLE_TAILSCALE=1 \
  -e DEPLOY_TS_AUTHKEY="<你的authkey>" \
  -e DEPLOY_TS_NODE_NAME=devbox-gw \
  -e DEPLOY_ENABLE_TS_SERVE=1 \
  -e DEPLOY_MODE=sidecar \
  -e DEPLOY_UPSTREAM_CONTAINER=devbox \
  -e DEPLOY_IMAGE_TAG=latest \
  ghcr.io/zeek-zhao/devbox-gw:kit

# TS=0 纯代理模式（6 项，无 TS 三问项）
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -e DEPLOY_DIR="$HOME/devbox-gw" \
  -e DEPLOY_WEB_PORT=8000 \
  -e DEPLOY_ENABLE_TAILSCALE=0 \
  -e DEPLOY_MODE=sidecar \
  -e DEPLOY_UPSTREAM_CONTAINER=devbox \
  -e DEPLOY_IMAGE_TAG=latest \
  ghcr.io/zeek-zhao/devbox-gw:kit
```

> CI/脚本化部署建议：`DEPLOY_TS_AUTHKEY` 由 CI 凭证库注入，不落命令行历史；部署完成后按第 4 章验证再判定成功。

---

## 4 部署后验证

按 4.1 → 4.4 顺序执行，每步附预期输出；任一步不符即转第 7 章。

### 4.1 容器状态与端口发布

```bash
docker ps --filter name=devbox-gw
```

预期（形态，端口/版本以实机为准）：

- **独立模式**：PORTS 列含 `0.0.0.0:8000->8000/tcp`（端口发布在网关身上）：

```
NAMES       IMAGE                                          PORTS                    STATUS
devbox-gw   ghcr.io/zeek-zhao/devbox-gw:latest   0.0.0.0:8000->8000/tcp   Up 2 minutes
```

- **sidecar 模式**：PORTS 列为空或显示「与主容器共享网络栈」（网关不发布端口，8000 由主容器发布）。

### 4.2 容器内 supervisorctl status 预期

```bash
docker exec devbox-gw supervisorctl status
```

预期输出（形态）：

```
caddy                           RUNNING
tailscaled                      RUNNING        # 仅 DEPLOY_ENABLE_TAILSCALE=1，TS=0 无此行
proxy-gen                       EXITED         # 一次性渲染任务退出属预期 <待 contract 对齐：进程名/常驻形态以实现为准>
```

### 4.3 三链路 curl 验证

LAN 链路 `-w '%{http_code}'` 取状态码，非 `000`（拿到任意 HTTP 状态码，如 `200` 面板页 / `401` 未登录鉴权 / `302` 重定向）即链路打通；`000`/连接拒绝为不通。TS 两条链路 https 自签（tailscale serve 证书），curl 需 `-k`。

| # | 链路 | 执行位置 | 命令 | 预期 |
|---|---|---|---|---|
| 1 | LAN `http://<LAN_IP>:8000/` | 同局域网任意机器（或宿主本机，`IP` 换 `127.0.0.1`） | `curl -o /dev/null -w '%{http_code}\n' http://<LAN_IP>:8000/` | 非 `000` |
| 2 | TS `https://<TS_IP>/` | tailnet 内**另一台**装有 Tailscale 的设备 | `curl -k -o /dev/null -w '%{http_code}\n' https://<TS_IP>/` | 非 `000`（仅 TS=1） |
| 3 | 短域名 `https://<服务短名>/` | 同上 | `curl -k -o /dev/null -w '%{http_code}\n' https://<服务短名>/` | 非 `000`（仅 TS=1 且 MagicDNS 启用） |

- **无 TS 模式（`DEPLOY_ENABLE_TAILSCALE=0`）仅验证链路 1**。
- 取值来源：`<LAN_IP>`＝宿主局域网地址（`ip -4 route get 1.1.1.1` 的 `src`）；`<TS_IP>`＝`docker exec devbox-gw tailscale ip -4` 输出；`<服务短名>`＝`proxies.yaml` 条目 `name`＋`.<TS短名>`（FQDN/短名可用 5.4 `extract-hosts.sh` 取回）。

> 链路 2/3 必须从 **tailnet 内其他设备**执行；在宿主本机执行只能证明 LAN 链路。FQDN 解析失败见 7.1 第 4 条。

### 4.4 Caddy 渲染产物与 proxies.yaml 对照检查法

```bash
# 查看渲染产物（路径 <待 contract 对齐：以代理生成器实现为准，mcp-gw 同构先例为 /run/<方案>/rendered/caddy/Caddyfile>）
docker exec devbox-gw cat <渲染产物路径>
```

对照方法：

1. `proxies.yaml` 中每条 feature 开（`always` 或对应开关=1）的条目 → 渲染产物中应有对应**站点块**，`name`/`port` 与条目一致；
2. feature 关（开关=0）的条目 → 渲染产物中**不出现**对应站点块；
3. 数量核对：条目开/关统计与站点块数量一致。不一致即代理生成器渲染异常，见 7.2。

---

## 5 日常使用

### 5.1 代理条目变更（加 / 改 / 关）

```bash
# 1) 编辑部署目录的 proxies.yaml（宿主机）
vi ~/devbox-gw/proxies.yaml

# 2) 触发重新渲染与 reload
docker exec devbox-gw gw-reload

# 3) 按第 4 章复核（渲染产物对照 + 链路 curl）
```

- 加条目：`proxies[]` 追加一条（name/port 全局唯一）→ `gw-reload` → 新链路即通。
- 关条目：对应 `feature` 开关置 0（或删条目）→ `gw-reload` → 站点块移除，不再对外暴露。
- 改端口/协议：改条目后 `gw-reload`。语法错或端口冲突时 `gw-reload` 报错退出、旧配置继续在役（见 7.2）。

### 5.2 ts-cli 子命令速查（十一子命令；仅 `DEPLOY_ENABLE_TAILSCALE=1`）

工具链内置于镜像（PATH 已注入），容器内统一入口：

```bash
docker exec devbox-gw ts-cli <子命令> [参数]     # 推荐
docker exec devbox-gw ts-cli <子命令> --help     # 每个子命令有独立用法
```

| 类别 | 子命令 | 用法 | 说明 |
|---|---|---|---|
| CLI | `up` | `up [--hostname <名称>] [--container <容器名>]` | 节点上线（保留身份直接上线，可改节点名） |
| CLI | `down` | `down [--container <容器名>]` | 节点下线（**保留身份**，随时 `up` 恢复；不删 tailnet 设备） |
| CLI | `status` | `status [--container <容器名>] [--json] [原生参数...]` | 查看节点状态（`--json` 可接 jq） |
| API | `list-devices` | `list-devices` | 列 tailnet 全部设备（NAME/ID/ADDRESSES/LASTSEEN） |
| API | `expire` | `expire <id\|节点名>` | 使设备密钥过期（掉线直至重新认证） |
| API | `authorize` | `authorize <id\|节点名>` | 授权设备接入 |
| API | `rename` | `rename <id\|节点名> <新名>` | 设备改名 |
| API | `routes` | `routes` | 列 tailnet 子网路由（ID/PREFIX/NODE/APPROVED/ADVERTISED） |
| 生命周期 | `create-node` | `create-node --name <节点名> [--authkey <KEY>] [--container <容器名>]` | 创建/注册节点（含同名冲突处理） |
| 生命周期 | `find-device` | `find-device <节点名>` | 按名查设备 ID（控制面延迟重试，上限 120s） |
| 生命周期 | `remove-node` | `remove-node <节点名>` | 从 tailnet 删除节点（释放名称） |

> API 类子命令需要 `TS_API_KEY`（见 5.5）。`--container <容器名>` 表示经 `docker exec` 在指定容器内执行，省略则操作执行处本机；数字参数视为设备 ID 直接用，节点名则查 ID。

### 5.3 节点上下线操作

```bash
# 下线（保留身份，管理台设备仍在）
docker exec devbox-gw ts-cli down

# 上线（复用身份；重建容器后带身份上线同此命令）
docker exec devbox-gw ts-cli up

# 改节点名（已注册节点直接改名，不必重建）
docker exec devbox-gw ts-cli up --hostname devbox-gw-new
```

### 5.4 查设备与 FQDN

```bash
docker exec devbox-gw ts-cli status                       # 本机简要状态
docker exec devbox-gw ts-cli find-device devbox-gw        # 按名查 ID（最多重试 120s）
docker exec devbox-gw ts-cli list-devices                 # 全 tailnet 设备表（需 API Key）
docker exec devbox-gw bash -c 'tailscale status --json | extract-hosts.sh'        # 本机 100.x IPv4 + MagicDNS FQDN
docker exec devbox-gw bash -c 'tailscale status --json | extract-hosts.sh --peers' # 追加在线 peer
```

`extract-hosts.sh` 逐行输出本机 100.x IPv4 与 MagicDNS FQDN（FQDN 已去尾点），示例：

```
100.101.102.103
devbox-gw.<tailnet名>.ts.net
```

解析失败输出空、不阻塞调用方。4.3 的 `<TS_IP>`／`<服务短名>` 可由此取回。

### 5.5 API Key 准备（API 类子命令前一次性操作）

`ts-cli` 的 `list-devices`/`expire`/`authorize`/`rename`/`routes`/`find-device`/`remove-node` 走 Tailscale Admin API，需要 API Key：管理台 → Settings → Keys → Generate API key。注入通道（先到先得）：env `TS_API_KEY` → env `TS_API_KEY_FILE` 指向的文件 → `~/.config/devbox/tailscale-api-key` 文件。容器内临时使用：

```bash
docker exec -e TS_API_KEY="<你的apikey>" devbox-gw ts-cli list-devices
```

### 5.6 serve 开关（TS 侧 443 复用）

- `DEPLOY_ENABLE_TS_SERVE=1`（默认）：tailscale serve 把 `443` 反代到 `127.0.0.1:8000`（文件轨 `ts-serve.json`，AllowFunnel=false），TS 链路走 `https://<TS_IP>/` 与 `https://<服务短名>/`。
- `=0`：仅 `8000` 直达链路（`http://<LAN_IP>:8000/`、`http://<TS_IP>:8000/`）。
- 变更方式：改部署目录 `.env` 后重建容器（或重跑安装器）<待 contract 对齐：运行期在线切换入口以实现为准>。
- serve 阶段失败不影响 8000 直达链路（见 7.4 日志标志）。

---

## 6 升级与回滚

### 6.1 升级（重跑安装器即升级，换 tag 重建）

再次运行第 2/3 章同一条安装命令（或改 `DEPLOY_IMAGE_TAG` 后重跑）即完成升级：安装器按 `DEPLOY_*` 重新渲染产物并原地重建网关容器；`DEPLOY_IMAGE_TAG=latest` 时自动拉取最新镜像。**`ts-state` 卷持久化节点身份，升级/重建不掉登录** <待 contract 对齐：卷名以编排产物为准>。代理配置（`proxies.yaml`）与渲染产物随升级重新生成，人工追加条目注意先备份。

升级前建议记录当前镜像 digest（回滚锚点，见 6.2）：

```bash
docker inspect --format '{{index .RepoDigests 0}}' "ghcr.io/zeek-zhao/devbox-gw:${DEPLOY_IMAGE_TAG:-latest}"
```

### 6.2 镜像 digest 回滚

原则：镜像内容 tag/digest **不可变**，回滚 = 把部署指针指回旧版本，不重 build 旧版本（上游基座与下载源都在前移，旧内容不可复现）。

1. **升级前留锚**：记录 6.1 的 digest 输出；GHCR 包页面的时间版本 tag 由 CI 保留最近 3 个，更早版本以本地记录为准。
2. **执行回滚**：取得旧 digest 后，把旧内容拉回本地打上旧内容 tag，再以 `DEPLOY_IMAGE_TAG=<旧内容tag>` 重跑安装器：

```bash
docker pull ghcr.io/zeek-zhao/devbox-gw@sha256:<旧digest>
docker tag  ghcr.io/zeek-zhao/devbox-gw@sha256:<旧digest> ghcr.io/zeek-zhao/devbox-gw:<旧内容tag>
# 随后 DEPLOY_IMAGE_TAG=<旧内容tag> 重跑第 3 章安装命令
```

3. **验证**：回滚后按第 4 章全量复验。

### 6.3 --rollback（部署快照回滚）

安装器每次部署前留存部署快照；对已有部署重跑安装器并附加 `--rollback` 即回退上一快照：

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  ghcr.io/zeek-zhao/devbox-gw:kit --rollback
```

<待 contract 对齐>：快照落位、可回退步数与输出格式以安装器实际行为为准。

### 6.4 TS_AUTHKEY 更换

何时需要：auth key 过期/失效（日志持续 `tailscale up 失败（n/30）`）、节点被移除后重注、安全轮换。

1. 管理台生成新 auth key。
2. 重跑安装器填新 key（推荐，产物同步刷新）。
3. 重注/重认证：`docker exec devbox-gw ts-cli up`，随后按 4.3 链路 2/3 复验。
4. 节点身份（ts-state）未损坏时 FQDN 与 100.x 地址不变；若需换节点名，用 `ts-cli up --hostname <新名>` 或 `ts-cli rename`。

---

## 7 故障排查

### 7.1 Tailscale 常见故障四类

| # | 现象 | 原因 | 处置 |
|---|---|---|---|
| 1 | **未授权**：管理台设备列表节点旁有「待授权/Approve」标记；`tailscale status` 可见但访问被拒 | tailnet 开启了设备审批（device approval） | 管理台批准该设备；或有 API Key 时 `docker exec devbox-gw ts-cli authorize <id\|节点名>` |
| 2 | **过期 key**：`docker logs devbox-gw` 持续刷 `tailscale up 失败（n/30）` | authkey 失效/过期/已被用过；或节点名被管理台残留同名设备占用 | 按第 6 章更换新 authkey 重跑安装器；同名残留先 `ts-cli remove-node <名>` 释放后重试 |
| 3 | **netns 无 tailscale0**：`docker exec devbox-gw tailscale status` 报连不上本地 tailscaled / `tailscale ip -4` 无输出 | `tailscaled` 未起来（supervisord 拉起失败、容器重启循环、权限/镜像异常） | `docker exec devbox-gw supervisorctl status` 看 tailscaled 段；`docker logs devbox-gw` 看入口日志（7.4 标志表）；仍异常按 7.5 深度条目排查 |
| 4 | **DNS 不解析**：链路 1（LAN）通、链路 2/3（TS IP/短域名）报 `Could not resolve host` | tailnet 未启用 MagicDNS，或执行 curl 的设备未登录 Tailscale | 管理台 DNS 页启用 MagicDNS；确认 curl 侧设备在线；过渡期用链路 2（TS IP）替代 |

### 7.2 代理生成器两类故障

| # | 现象 | 原因 | 处置 |
|---|---|---|---|
| 1 | **proxies.yaml 语法错**：`gw-reload` 报 YAML 解析错误（含行号）并退出 | 条目缩进/字段名/类型写错 | 按报错行号修正 `proxies.yaml` 后重跑 `gw-reload`；**报错期间旧配置继续在役**（服务不中断），渲染产物未更新（4.4 对照可证实） |
| 2 | **端口冲突**：生成器校验 FAIL、拒绝渲染 | 两条目 `port` 重复；或与网关自身端口（8000/443）冲突 | 改 `port`（全局唯一、避开 8000/443）后重跑 `gw-reload`；上游服务实际监听端口以各方案手册端口表为准 |

### 7.3 Caddy reload 失败

| 现象 | 处置 |
|---|---|
| `docker exec devbox-gw supervisorctl status` 中 `caddy` 非 `RUNNING`；或 `docker logs devbox-gw` 含 reload error | `docker exec devbox-gw caddy validate --config <渲染产物路径>` 看具体报错行 <待 contract 对齐：校验入口以实现为准>；多为渲染产物异常——修正 `proxies.yaml` 后重跑 `gw-reload` 重新生成；仍失败按 7.5 深度条目排查 |

### 7.4 入口日志标志一览（`docker logs devbox-gw 2>&1 | grep ...` 用）

| 日志片段 | 含义 |
|---|---|
| `启动 tailscaled（state=...）` | tailscaled 已拉起 |
| `tailscale up 完成（node=...）` | 登录注册成功 |
| `tailscale up 失败（n/30），10s 后重试` | 注册失败自动重试（默认间隔 10s，上限 30 次） |
| `未设置 TS_AUTHKEY（...均空）——仅启动 tailscaled，等待外部登录` | 凭证通道均空，容器存活但不入网 → 补 key（6.4 更换口径） |
| `serve 已生效：...（443 → 127.0.0.1:8000）` | serve 文件轨生效（`DEPLOY_ENABLE_TS_SERVE=1`） |
| `警告：serve 配置失败，可登录后手动重跑` | serve 阶段失败（8000 直达链路不受影响） |
| `gw-reload` 渲染/reload 成功或失败标志 | <待 contract 对齐：日志字面以代理生成器实现为准> |

### 7.5 其他常见问题与深度条目（docs/问题/）

| 现象 | 处置 |
|---|---|
| 容器内命令加 `sudo` 挂死 | 容器内是 root，**不要加 sudo**（213 实证）；`ts-cli` 已按身份自动处理 |
| `find-device` 120s 超时 | 控制面传播慢属正常，重试；或 `ts-cli list-devices` 人工核对（API 匹配为小写前缀） |
| `remove-node` 删多了 | 裸前缀匹配副作用（`remove-node web` 会命中 web/web-2/webapp；先 `list-devices` 核对）；用 `ts-cli create-node` 重建 |
| `8000` 端口被占 | 独立模式：部署前改 `DEPLOY_WEB_PORT`；sidecar 模式：主容器栈侧改端口后重跑安装器 |

深度排查条目：

- `docs/问题/troubleshooting-异常处理手册.md`——GD-005 异常处理手册（容器启动类、端口冲突等已知故障模式总表）。
- `docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md`——R35 访问入口故障实例：Tailscale 未启用与域名/回源错配的现象定位与处置。

---

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v3.1 | 2026-12-15 | GW-4 安装器实装对齐：2.2 安装命令章替换为 `install.sh` 用法（kit/仓内双形态、动作参数表、非交互示例）；方案 deploy 资产（questions.yaml/templates/proxies.yaml 模板）已入仓，proxies.yaml 落位渲染（LAN_IP/TS_IP derive）实装 |
| v3.0 | 2026-12-15 | **网关化决议目标态重写（v22-GW）**：通用网关容器（supervisord 管 tailscaled〔可选〕+Caddy+代理生成器）；双模式 sidecar/独立；集中代理输入 proxies.yaml（feature 门控，条目关→代理不生成）；问卷契约 9 项（TS=0 问 6 项）；三链路验证（LAN 8000 / TS serve 443 / 短域名）；gw-reload 条目变更流；ts-cli 十一子命令速查；代理生成器两类故障+Caddy reload 失败排查。目标态终稿＝阶段三开发验收标准，未实现细节标 <待 contract 对齐> |
| v2.0 | 2026-12-15 | 刀口版重写（devbox-ts sidecar 口径，已被 v3.0 网关化目标态替代）：kit 问卷 5 项、三链路验证、ts-cli 速查、digest 回滚、tailscale 四类故障 |
| v1.0 | 2026-12-15 | 首版（自 solutions/devbox-ts/docs/使用手册.md 上收，骨架版；内容未改写） |
