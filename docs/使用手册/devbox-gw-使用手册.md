# devbox-ts 使用手册（刀口版）

> **v22 阶段二注记（2026-12-15）**：本手册按 `docs/24-使用手册编写规范.md` 七章大纲自骨架版整体重写为刀口版：读者只拿部署产物（安装器镜像），不接触代码仓库。问卷项终稿口径与 installer 代理共享（逐字一致）；安装器未实装细节一律标注 **<待 installer 对齐>**，禁止虚构。

| 项目 | 内容 |
|---|---|
| 方案 | `devbox-ts`（Tailscale sidecar 一键部署） |
| 刀口形态 | 安装器镜像 `ghcr.io/zeek-zhao/devbox-ts:kit`（宿主零克隆、零构建） |
| 版本 / 日期 | v2.0（刀口版）/ 2026-12-15 |
| 读者 | from-zero 新运维（零基础按章照做即可部署、验证、运维） |
| 事实源 | `docs/devbox-ts-01-方案总览.md`；`solutions/devbox-ts/`（离线测试 29 用例实跑 pass=29 fail=0）；`common/ts/`（ts-cli 十一子命令）；真机 213 现役部署核对 |
| 红线 | 凭证一律占位符（本文 `<你的authkey>` 等），真实密钥只进安装器交互或本机 `.env`，绝不入库 |

---

## 1 你将得到什么

### 1.1 服务清单

跑完第 2 章的一条命令后，宿主机上将得到：

| 交付物 | 说明 |
|---|---|
| `devbox-ts` 容器 | Tailscale sidecar，**netns 持有者**：内嵌 `tailscaled`/`tailscale` CLI 与 `ts-cli` 运维工具链，负责把整栈接入你的 tailnet |
| `devbox` 主容器 | 挂接 devbox-ts 的共享 netns（同一网络栈），承载 Web 面板与业务服务 |
| 1 个 tailnet 节点 | 以 `DEPLOY_TS_NODE_NAME`（默认 `devbox-ts`）注册进你的 Tailscale 私有网络 |
| Web 面板入口 | 宿主 `8000` 端口（`DEPLOY_WEB_PORT`）发布的 HTTPS 服务，局域网与 tailnet 双链路可达 |

### 1.2 sidecar 角色与共享 netns（为什么这么设计）

- **角色分工**：`devbox-ts` 持有网络命名空间（netns），主容器以 `network_mode` 挂接进来——两个容器看到**同一份**网络接口与端口。Tailscale 虚拟网卡 `tailscale0`（100.x 地址）与 Web 服务（Caddy，监听 `8000`）因此共处一个栈。
- **收益**：`8000` 一个端口同时服务两类访问——**局域网**走宿主发布（`0.0.0.0:8000` 由 devbox-ts 发布），**tailnet** 走 `tailscale0` 同端口直达。无需两份端口发布，也无需为主容器单独配置回源。
- **边界**：共享的只是网络栈，文件系统互不共享；端口发布统一写在 devbox-ts 侧。

### 1.3 端口表

| 端口 | 协议 | 监听方（共享 netns 内） | 发布位置 | 用途 |
|---|---|---|---|---|
| `8000`（`DEPLOY_WEB_PORT` 可改） | HTTPS | Caddy | 宿主 `0.0.0.0:8000`（由 devbox-ts 发布）＋ tailnet `100.x.y.z:8000`（tailscale0 直达） | Web 面板 |
| `22` | TCP | 主容器 sshd | 宿主发布端口以安装器编排产物为准 <待 installer 对齐> | SSH（devbox 基座能力） |

> 证书说明：`8000` 上的 HTTPS 证书为 Caddy 自签，浏览器/curl 访问需 `-k`（跳过校验）或信任自签证书。

### 1.4 Tailscale 节点注册说明

- 注册靠 **auth key**（`DEPLOY_TS_AUTHKEY`，必填）：容器启动后用它免交互登录 Tailscale，控制面随即出现以 `DEPLOY_TS_NODE_NAME` 命名的节点。
- 节点 FQDN 形如 `devbox-<节点名>.<tailnet名>.ts.net`（MagicDNS 域）。`<tailnet名>` 在 Tailscale 管理台（login.tailscale.com）可见；部署完成后也可用第 5 章的 `extract-hosts.sh` 直接取回本节点 FQDN 与 100.x 地址。
- auth key 获取：管理台 → Settings → Keys → Generate auth key。一次性部署勾选 **Single-use** 即可；需反复重建容器时选 **Reusable**。
- 节点身份（`tailscaled.state`）随安装器编排持久化，重建容器不掉登录 <待 installer 对齐>（身份卷挂载以安装器产物为准）。

### 1.5 资源要求与依赖

| 项 | 要求 |
|---|---|
| 主机 | Linux，已装 Docker（含 compose v2 插件），`/var/run/docker.sock` 可用 |
| 内存 / 磁盘 | devbox-ts sidecar 本身约 50MB 量级内存；整栈（含 devbox 主容器）建议 ≥ 2GB 内存、≥ 10GB 磁盘（参考值） |
| 网络 | 拉取镜像需可达 `ghcr.io`；节点注册与保活需可达 Tailscale 控制面（login.tailscale.com / 控制协调服务器）；`api.tailscale.com` 仅 `ts-cli` API 类子命令与孤儿清理需要（可选） |
| 权限 | 安装器经挂载的 docker.sock 操作宿主 Docker，执行账号需有 docker 权限 |

---

## 2 一键部署

### 2.1 前置条件

1. 宿主机 Docker 正常运行：`docker info` 无报错。
2. 已生成 Tailscale auth key（见 1.4）。
3. 宿主 `8000` 端口未被占用（占用则问卷里改 `DEPLOY_WEB_PORT`）。

### 2.2 安装命令（宿主机任意目录执行）

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock ghcr.io/zeek-zhao/devbox-ts:kit
```

安装器在 kit 镜像内自动启动，经 docker.sock 操作宿主 Docker；产物落盘到宿主 `DEPLOY_DIR`。

### 2.3 交互问卷逐项讲解（终稿口径，与安装器逐字一致）

| # | 问卷项（环境变量名） | 终稿口径 | 怎么填 |
|---|---|---|---|
| 1 | `DEPLOY_DIR` | `~/devbox-ts` | 部署产物目录（宿主路径）。`.env` 等编排产物落盘于此，升级/回滚/卸载均以它为基准。直接回车接受默认 |
| 2 | `DEPLOY_TS_AUTHKEY` | **必填**（无默认；占位符 `<你的authkey>`） | 粘贴 1.4 生成的 auth key 后回车。缺失时安装器拒绝继续、不会带空凭证拉起 |
| 3 | `DEPLOY_TS_NODE_NAME` | `devbox-ts`（默认自动生成） | tailnet 节点名，决定 FQDN（`devbox-ts.<tailnet名>.ts.net`）。名称约束：仅字母、数字、连字符。回车留空由安装器自动生成，或显式填 `devbox-ts` |
| 4 | `DEPLOY_WEB_PORT` | `8000` | 宿主发布的 Web HTTPS 端口。冲突时改（如 `8443`），后续所有访问地址随动 |
| 5 | `DEPLOY_IMAGE_TAG` | `latest` | 部署镜像 tag。生产建议锁内容 tag 或 digest（见第 6 章） |

### 2.4 问卷结束后的自动流程

安装器依次：按问卷渲染部署产物到 `DEPLOY_DIR` → 经 docker.sock 拉起 devbox-ts 与主容器 → 容器内自动完成 tailscaled 启动、authkey 登录、节点注册。收尾打印部署完成摘要（访问地址、节点名、产物目录）。

> 摘要版式与产物文件清单 <待 installer 对齐>：以安装器实际输出为准；部署是否成功按第 4 章逐项验证判定。

---

## 3 非交互部署

问卷 5 项全部经 `-e` 注入时安装器全程无交互；`DEPLOY_TS_AUTHKEY` 缺失仍会拒绝继续（必填项）。

### 3.1 DEPLOY_* 环境变量表

| 参数名 | 默认值 | 含义 | 示例 |
|---|---|---|---|
| `DEPLOY_DIR` | `~/devbox-ts` | 部署产物目录（宿主路径） | `DEPLOY_DIR="$HOME/devbox-ts"` |
| `DEPLOY_TS_AUTHKEY` | 无（**必填**） | Tailscale auth key，节点注册凭证 | `DEPLOY_TS_AUTHKEY="<你的authkey>"` |
| `DEPLOY_TS_NODE_NAME` | `devbox-ts`（默认自动生成） | tailnet 节点名 | `DEPLOY_TS_NODE_NAME=devbox-ts` |
| `DEPLOY_WEB_PORT` | `8000` | 宿主发布的 Web HTTPS 端口 | `DEPLOY_WEB_PORT=8000` |
| `DEPLOY_IMAGE_TAG` | `latest` | 部署镜像 tag | `DEPLOY_IMAGE_TAG=latest` |

### 3.2 非交互示例

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -e DEPLOY_DIR="$HOME/devbox-ts" \
  -e DEPLOY_TS_AUTHKEY="<你的authkey>" \
  -e DEPLOY_TS_NODE_NAME=devbox-ts \
  -e DEPLOY_WEB_PORT=8000 \
  -e DEPLOY_IMAGE_TAG=latest \
  ghcr.io/zeek-zhao/devbox-ts:kit
```

> CI/脚本化部署建议：`DEPLOY_TS_AUTHKEY` 由 CI 凭证库注入，不落命令行历史；部署完成后按第 4 章验证再判定成功。

---

## 4 部署后验证

按 4.1 → 4.4 顺序执行，每步附预期输出；任一步不符即转第 7 章。

### 4.1 容器状态与端口发布

```bash
docker ps --filter name=devbox-ts
```

预期：`devbox-ts` 行 STATUS 为 `Up ...`，PORTS 列含 `0.0.0.0:8000->8000/tcp`（端口发布在 devbox-ts 身上）。示例格式（端口/版本以实机为准）：

```
NAMES       IMAGE                                        PORTS                    STATUS
devbox-ts   ghcr.io/zeek-zhao/devbox-ts:latest   0.0.0.0:8000->8000/tcp   Up 2 minutes
```

### 4.2 tailscale 状态（容器内）

```bash
docker exec devbox-ts tailscale status
docker exec devbox-ts tailscale ip -4
```

预期：`status` **首行为本节点（Self）**，含节点名与 `100.x.y.z` 形式地址，且首行**无 `offline` 标记**；`ip -4` 输出同一个 `100.x.y.z`。示例格式：

```
100.101.102.103   devbox-ts   you@example.com   linux   -
```

> 若首行带 `offline` 或 `ip -4` 无输出 → 节点未上线，见 7.1。

### 4.3 宿主端口映射检查

```bash
docker port devbox-ts
```

预期输出（`DEPLOY_WEB_PORT` 非 8000 时按实际值）：

```
8000/tcp -> 0.0.0.0:8000
```

### 4.4 curl 三链路验证

`-k` 用于跳过 Caddy 自签证书校验。三条链路全部非 `000`（拿到任意 HTTP 状态码，如 `200` 面板页 / `401` 未登录鉴权 / `302` 重定向）即链路打通；`000`/连接拒绝为不通。

| # | 链路 | 执行位置 | 命令 | 预期 |
|---|---|---|---|---|
| 1 | LAN `https://IP:8000` | 同局域网任意机器（或宿主本机，`IP` 换 `127.0.0.1`） | `curl -k -o /dev/null -w '%{http_code}\n' https://<宿主IP>:8000` | 非 `000` |
| 2 | TS FQDN `https://<FQDN>:8000` | tailnet 内**另一台**装有 Tailscale 的设备 | `curl -k -o /dev/null -w '%{http_code}\n' https://devbox-ts.<tailnet名>.ts.net:8000` | 非 `000` |
| 3 | TS IPv4 `https://100.x:8000` | 同上 | `curl -k -o /dev/null -w '%{http_code}\n' https://<100.x.y.z>:8000` | 非 `000` |

取值来源：`<宿主IP>`＝宿主局域网地址（`ip -4 route get 1.1.1.1` 的 `src`）；`<100.x.y.z>`＝4.2 的 `tailscale ip -4` 输出；`<tailnet名>`＝管理台可见，或第 5 章 `extract-hosts.sh` 输出的 FQDN 去头取尾。

> 链路 2/3 必须从 **tailnet 内其他设备**执行；在宿主本机执行只能证明 LAN 链路。FQDN 解析失败（DNS 不解析）见 7.1 第 4 条。

---

## 5 日常使用

### 5.1 访问入口

| 入口 | 地址 | 说明 |
|---|---|---|
| Web 面板（LAN） | `https://<宿主IP>:8000` | 同局域网直接访问 |
| Web 面板（tailnet） | `https://devbox-ts.<tailnet名>.ts.net:8000` 或 `https://<100.x.y.z>:8000` | tailnet 内设备访问，出差/居家均可达 |

面板登录凭证由 devbox 主容器栈管理（首登密码见部署完成摘要或 `DEPLOY_DIR` 内产物 <待 installer 对齐>）。

### 5.2 ts-cli 子命令速查（十一子命令）

工具链内置于镜像（`/opt/devbox/common/ts/`，PATH 已注入），容器内统一入口：

```bash
docker exec devbox-ts ts-cli <子命令> [参数]     # 推荐
docker exec devbox-ts ts-cli <子命令> --help     # 每个子命令有独立用法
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
docker exec devbox-ts ts-cli down

# 上线（复用身份；重建容器后带身份上线同此命令）
docker exec devbox-ts ts-cli up

# 改节点名（已注册节点直接改名，不必重建）
docker exec devbox-ts ts-cli up --hostname devbox-ts-new
```

### 5.4 查设备与 FQDN

```bash
docker exec devbox-ts ts-cli status                       # 本机简要状态
docker exec devbox-ts ts-cli find-device devbox-ts        # 按名查 ID（最多重试 120s）
docker exec devbox-ts ts-cli list-devices                 # 全 tailnet 设备表（需 API Key）
docker exec devbox-ts bash -c 'tailscale status --json | extract-hosts.sh'        # 本机 100.x IPv4 + MagicDNS FQDN
docker exec devbox-ts bash -c 'tailscale status --json | extract-hosts.sh --peers' # 追加在线 peer
```

`extract-hosts.sh` 逐行输出本机 100.x IPv4 与 MagicDNS FQDN（FQDN 已去尾点），示例：

```
100.101.102.103
devbox-ts.<tailnet名>.ts.net
```

解析失败输出空、不阻塞调用方。4.4 的 `<FQDN>`/`<100.x.y.z>` 可由此取回。

### 5.5 API Key 准备（API 类子命令前一次性操作）

`ts-cli` 的 `list-devices`/`expire`/`authorize`/`rename`/`routes`/`find-device`/`remove-node` 走 Tailscale Admin API，需要 API Key：管理台 → Settings → Keys → Generate API key。注入通道（先到先得）：env `TS_API_KEY` → env `TS_API_KEY_FILE` 指向的文件 → `~/.config/devbox/tailscale-api-key` 文件。容器内临时使用：

```bash
docker exec -e TS_API_KEY="<你的apikey>" devbox-ts ts-cli list-devices
```

### 5.6 重建节点 / 释放名称

```bash
# 创建节点（同名冲突自动处理：本机同名→复用；非本机同名→删旧重建）
docker exec devbox-ts ts-cli create-node --name devbox-ts --authkey <你的authkey>

# 删除节点释放名称（⚠ 按“裸前缀”匹配：remove-node web 会命中 web/web-2/webapp；先 list-devices 核对）
docker exec devbox-ts ts-cli remove-node devbox-ts
```

`remove-node` 仅删网络侧条目，本机注销需另行 `docker exec devbox-ts tailscale logout`。

---

## 6 升级与回滚

### 6.1 升级（重复运行安装器即升级）

再次运行第 2/3 章同一条安装命令即完成升级：安装器按 `DEPLOY_*` 重新渲染产物并原地重建容器；`DEPLOY_IMAGE_TAG=latest` 时自动拉取最新镜像。节点身份持久化，升级不掉登录 <待 installer 对齐>（身份卷与重建策略以安装器产物为准）。

升级前建议记录当前镜像 digest（回滚锚点，见 6.2）：

```bash
docker inspect --format '{{index .RepoDigests 0}}' "ghcr.io/zeek-zhao/devbox-ts:${DEPLOY_IMAGE_TAG:-latest}"
```

### 6.2 镜像 digest 回滚

原则：镜像内容 tag/digest **不可变**，回滚 = 把部署指针指回旧版本，不重 build 旧版本（上游基座与下载源都在前移，旧内容不可复现）。

1. **升级前留锚**：记录 6.1 的 digest 输出；GHCR 包页面的时间版本 tag 由 CI 保留最近 3 个，更早版本以本地记录为准。
2. **执行回滚**：取得旧 digest 后，以旧版本重跑安装器。digest 指针是否可直接填入 `DEPLOY_IMAGE_TAG` <待 installer 对齐>；通用兜底做法——先把旧 digest 拉回本地并打上旧内容 tag，再把 `DEPLOY_IMAGE_TAG` 指向该 tag 重跑：

```bash
docker pull ghcr.io/zeek-zhao/devbox-ts@sha256:<旧digest>
docker tag  ghcr.io/zeek-zhao/devbox-ts@sha256:<旧digest> ghcr.io/zeek-zhao/devbox-ts:<旧内容tag>
# 随后 DEPLOY_IMAGE_TAG=<旧内容tag> 重跑第 3 章安装命令
```

3. **验证**：回滚后按第 4 章全量复验。

### 6.3 TS_AUTHKEY 更换

何时需要：auth key 过期/失效（日志持续 `tailscale up 失败（n/30）`）、节点被移除后重注、安全轮换。

1. 管理台生成新 auth key。
2. 更新部署侧凭证并重注节点：重跑安装器填新 key（推荐，产物同步刷新）；或按 `DEPLOY_DIR` 内产物的凭证注入方式更新后重注 <待 installer 对齐>（凭证落点以安装器产物为准）。
3. 重注/重认证：`docker exec devbox-ts ts-cli up`，随后按 4.2 验证。
4. 节点身份（state）未损坏时 FQDN 与 100.x 地址不变；若需换节点名，用 `ts-cli up --hostname <新名>` 或 `ts-cli rename`。

---

## 7 故障排查

### 7.1 Tailscale 常见故障四类

| # | 现象 | 原因 | 处置 |
|---|---|---|---|
| 1 | **未授权**：管理台设备列表节点旁有「待授权/Approve」标记；`tailscale status` 可见但访问被拒 | tailnet 开启了设备审批（device approval） | 管理台批准该设备；或有 API Key 时 `docker exec devbox-ts ts-cli authorize <id\|节点名>` |
| 2 | **过期 key**：`docker logs devbox-ts` 持续刷 `tailscale up 失败（n/30）` | authkey 失效/过期/已被用过；或节点名被管理台残留同名设备占用 | 按第 6 章更换新 authkey 重跑安装器；同名残留先 `ts-cli remove-node <名>` 释放后重试 |
| 3 | **netns 无 tailscale0**：`docker exec devbox-ts tailscale status` 报连不上本地 tailscaled / `tailscale ip -4` 无输出 | `tailscaled` 未起来（容器重启循环、权限/镜像异常） | `docker logs devbox-ts` 看入口日志（7.2 标志表）；确认容器 `Up`；仍异常按 7.4 深度条目排查 |
| 4 | **DNS 不解析**：链路 1（LAN IP）通、链路 2（FQDN）报 `Could not resolve host` | tailnet 未启用 MagicDNS，或执行 curl 的设备未登录 Tailscale | 管理台 DNS 页启用 MagicDNS；确认 curl 侧设备在线；过渡期用链路 3（100.x IPv4）替代 |

### 7.2 入口日志标志一览（`docker logs devbox-ts 2>&1 | grep ...` 用）

| 日志片段 | 含义 |
|---|---|
| `启动 tailscaled（state=...）` | tailscaled 已拉起 |
| `tailscale up 完成（node=...）` | 登录注册成功 |
| `tailscale up 失败（n/30），10s 后重试` | 注册失败自动重试（默认间隔 10s，上限 30 次） |
| `未设置 TS_AUTHKEY（...均空）——仅启动 tailscaled，等待外部登录` | 凭证通道均空，容器存活但不入网 → 补 key（第 6 章更换口径） |
| `serve 已生效：...（443 → 127.0.0.1:8000）` | 镜像内置 serve 文件轨生效（可选机制） |
| `警告：serve 配置失败，可登录后手动重跑` | serve 阶段失败（Web 面板 8000 直达链路不受影响） |

### 7.3 其他常见问题

| 现象 | 处置 |
|---|---|
| 容器内命令加 `sudo` 挂死 | 真机 213 实证容器内 sudo 会挂死：容器内是 root，**不要加 sudo**；`ts-cli` 已按身份自动处理 |
| `find-device` 120s 超时 | 控制面传播慢属正常，重试；或 `ts-cli list-devices` 人工核对（API 匹配为小写前缀） |
| `remove-node` 删多了 | 裸前缀匹配副作用（5.6 ⚠）；用 `ts-cli create-node` 重建被误删节点 |
| `8000` 端口被占 | 部署前 `DEPLOY_WEB_PORT` 改为空闲端口；已部署则改后重跑安装器 |
| LAN 链路通、面板打不开且返回异常页 | 见 7.4 深度条目（历史上发生过 Tailscale 未启用与网关回源错配的同类故障） |

### 7.4 深度排查条目（docs/问题/）

- `docs/问题/troubleshooting-异常处理手册.md`——GD-005 异常处理手册（容器启动类、端口冲突等已知故障模式总表）。
- `docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md`——R35 访问入口故障实例：Tailscale 未启用与域名/回源错配的现象定位与处置。

---

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v2.0 | 2026-12-15 | 刀口版重写（v22 阶段二）：按 docs/24 规范七章收敛为部署产物口径——kit 一键部署问卷/DEPLOY_* 对照（与 installer 代理逐字一致）、三链路验证（LAN/TS FQDN/TS IPv4）、ts-cli 十一子命令速查、digest 回滚与 authkey 更换、tailscale 四类故障；事实源经真机 213 现役核对；<待 installer 对齐> 项如实标注 |
| v1.0 | 2026-12-15 | 首版（自 solutions/devbox-ts/docs/使用手册.md 上收，骨架版；内容未改写） |
