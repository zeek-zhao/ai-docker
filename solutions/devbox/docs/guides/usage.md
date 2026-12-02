# DevBox 整体使用指南

> 文档编号：GD-001 · 版本：v1.2 · 日期：2026-11-29 · 作者：zeek.zhao · 状态：已发布 · 维护章节：使用方法

## 1 范围

本文档描述 DevBox（devbox 全栈随身开发容器）的获取、启动、访问与日常使用。

## 2 规范性引用文件

- `docs/architecture/design.md`（AD-001，架构设计）
- `docs/guides/upgrade.md`（GD-002，升级流程）
- `docs/guides/maintenance.md`（GD-003，维护指南）

## 3 术语和定义

| 术语 | 含义 |
|---|---|
| DevBox | 本工程交付的多阶段 Ubuntu 容器镜像及其运行实例 |
| 鉴权网关 | auth-gate（Go），为全部 Web 服务提供统一 Cookie 登录态 |
| fence | DSH/Magpie 自带的浏览器信任校验（Origin/X-Forwarded-Host），由 Caddy header_up 同源化解决 |

## 3. 安装（install.sh 交互流程，M28 起强制交互）

所有选项必须人工交互确认；无可用终端（curl|sh 管道、CI）或读取 /dev/tty 失败时**明确报错并退出**，绝不静默回落默认值。`--yes/-y` 已移除（显式拒绝）。

交互问答（回车=确认默认值）：
1. WEB/SSH 端口（回车=8080/2222，占用自动 +1）
2. DEV_PASSWORD / ROOT_PASSWORD（回车=留空，启动生成 24 位随机，见 SERVICES.md；输入不回显）
3. PUBLIC_URL（默认 http://<宿主局域网IP>:<WEB_PORT>；NAT/远程环境必配）
4. ENABLE_TLS / ENABLE_DSH / ENABLE_MAGPIE / ENABLE_TAILSCALE（y/n，默认 1）
5. TS_HOSTNAME（多实例须唯一）/ MAGPIE_WEB_KEY（默认自动随机 16 位）/ TAILSCALE_API_KEY（回车=用镜像内置密文）/ TZ
6. **age 私钥 key.txt 的完整路径（必答，M28）**：输入文件完整路径即启用加密功能；输入 `skip` 跳过（后续可用 `cp <key.txt> ~/.devbox/secrets/key.txt && docker restart <实例名>` 或 `install.sh --enable-key` 启用）。安装器不搜索、不猜测路径。

完成后输出**配置摘要**：回车=开始、`e`=逐项重改、`q`=退出。跳问覆盖：`--env-key KEY=VAL`。
完成提示（M28/M29）：显示登录密码（DEV_PASSWORD，标注来源 自设/随机生成，写入 .env 固定不变）、DSH 登录链接、Magpie 链接、全部 HTTP/HTTPS 访问链接，以及**DSH 绑定信任来源清单**（探测到的 IP/域名逐个列举）。
Tailscale 自适应信任（M33/TD-021）：ENABLE_TAILSCALE=1 时启动后台探测：等待登录（最长 30s，不阻塞主流程）→ `tailscale status --json` 经 `ts-extract-hosts.sh`（jq）提取本机 Tailscale IP 与 MagicDNS 域名（去尾点）→ 写入 `/run/devbox/dsh/ts-hosts` 并持久化缓存 `/var/lib/devbox/ts-hosts.cache`（结束写 `.done` 标记）；DSH 启动等待探测落盘（非空或 done，上限 30s）后读取并入信任清单（为空回落缓存，再回落 100.x 网卡探测）。出口节点广播默认关闭（`ENABLE_TS_EXIT_NODE=1` 开启，须管理台 approve）。排查：`docker exec <实例名> cat /run/devbox/dsh/ts-hosts /var/lib/devbox/ts-hosts.cache`。
DSH 信任来源（M29）：容器启动自动收集 DSH_PUBLIC_URL/PUBLIC_URL host、容器全部 IPv4、tailscale0 的 100.x 地址、`DEVBOX_EXTRA_TRUSTED_HOSTS`（.env 可配，空格分隔，用于域名/公网 IP/ts.net FQDN/经代理访问的 Host），逐个以 `--trusted-host` 传给 dsh web（禁通配符/0.0.0.0）；清单落盘 `/run/devbox/dsh/trusted-hosts.txt`（宿主可见：docker exec <实例名> cat /run/devbox/dsh/trusted-hosts.txt）。检测到代理环境变量时启动日志提示将代理后地址加入额外信任项。
验证测试：`docker exec <实例名> bats /usr/local/share/devbox/tests/smoke.bats`（32 项）与 `docker logs <实例名> | grep entrypoint`。

## 3.5 零仓库一键安装（M22，推荐形态）

```sh
curl -fsSL https://raw.githubusercontent.com/zeek-zhao/ai-docker/main/install.sh | sh
```

或从 [Release devbox-1.0.0](https://github.com/zeek-zhao/ai-docker/releases/tag/devbox-1.0.0) 下载 install.sh 离线运行。

- 自动推断：UID/GID、WEB/SSH 端口（占用自动 +1）、TS 主机名；密码留空=容器自动生成 24 位随机
- 可用环境变量覆盖：`HOST_UID/HOST_GID/WEB_PORT/SSH_PORT/ENABLE_TLS(默认 1)/ENABLE_DSH/ENABLE_MAGPIE/ENABLE_TAILSCALE/TS_HOSTNAME/ENABLE_TS_EXIT_NODE(默认 0)/DEVBOX_NAME`
- key.txt 放 `~/.devbox/key.txt`（或 `DEVBOX_KEY_FILE=` 指定）重跑即启用加密相关功能；缺 key 启动时容器会醒目提醒受影响功能
- 装完凭证唯一视图：安装完成提示与容器启动日志均打印 `/run/devbox/SERVICES.md` 全文（TD-022/T1）；内含 Magpie `?k=`、DSH token 即用链接与 MagicDNS 完整链接；重跑 `docker exec devbox /usr/local/share/devbox/tools/gen-services-md.sh` 可刷新。代理/出口说明：docs/guides/caddy-proxy.md。
- 卸载：`./install.sh --uninstall`（仅卸载本脚本安装的实例，防误伤手工部署）

## 4 快速开始（.env 集中配置，M15+）

```bash
git clone https://github.com/zeek-zhao/ai-docker && cd ai-docker/solutions/devbox
cp .env.example .env && vi .env     # 一次编辑全部参数（端口/开关/Tailscale/PUBLIC_URL…）
docker compose -p devbox up -d
```

`.env` 主要参数：`WEB_PORT`/`SSH_PORT`/`HOST_UID`(=id -u)/`HOST_GID`/`DEV_PASSWORD`(留空=自动生成 24 位随机)/`ENABLE_DSH`/`ENABLE_MAGPIE`/`ENABLE_TAILSCALE`/`ENABLE_TS_EXIT_NODE`(默认 0)/`PUBLIC_URL`/`MAGPIE_WEB_KEY`(留空=随机生成并持久化，TD-022/O2)。环境变量前缀传参（`WEB_PORT=9090 docker compose -p devbox up -d`）仍兼容且优先于 .env。

## 5 访问入口（登录账号 dev / 密码见服务汇总文件）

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

## 6 Tailscale 首启自动登录（D29，免重登录）

原理：auth key 以 age 密文随镜像分发（公开镜像只含密文），私钥仅在启动时挂载进容器解密；机器身份存命名卷，重建免重登录。

**一次性准备（构建/部署机）**：

1. 管理台生成 **reusable auth key**；
2. 生成 age 私钥并加密 auth key（私钥 `secrets/key.txt` **严禁入库/入镜像**，密文允许入库）：

```bash
bash scripts/age-keygen.sh                                  # 生成 secrets/key.txt（0600）与 key.pub
printf '%s' "<你的 auth key>" | age -R secrets/key.pub -o secrets/tailscale-authkey.age
# 或用封装脚本：TS_KEY="<auth key>" bash scripts/encrypt.sh（详见 docs/guides/maintenance.md §2）
```

**启用（部署机）**：

3. `.env` 设 `ENABLE_TAILSCALE=1`（模板默认已开）；
4. 编辑 `docker-compose.yml` volumes，取消 key.txt 挂载注释：`- ./secrets/key.txt:/run/devbox/key.txt:ro`；
5. `docker compose -p devbox up -d`。

**验证与行为**：

- 首启日志出现「Tailscale 首启：使用解密 auth key 登录」→「Tailscale 已连接（首次登录）」（`docker logs devbox | grep -i tailscale`）；
- 固定机器名 `TS_HOSTNAME`（默认 devbox，重名自动 -1 后缀）；自动广播出口节点（`--advertise-exit-node`，需管理台 approve 才生效）；
- 此后容器重启/重建：state 命名卷命中即免登录保持连接（日志「Tailscale 已连接（免登录）」）；state 失效自动回退 authkey 重登（R21）；
- 管理台访问：`http://<tailscale-ip>:8080/`，或 `tailscale status` 查看 IP；轮换流程见 `docs/guides/maintenance.md` §2。

### 6.1 防重名自动清理（M17/T17.1）

`.env` 配置 `TAILSCALE_API_KEY`（管理台 → Settings → Keys → API access token）后，`docker compose up` 会先运行 `ts-cleanup` init 服务：调 Tailscale API 删除与 `TS_HOSTNAME` 同名（含 `-N` 后缀变体）的旧设备，再启动 devbox——重名后缀（devbox-1/devbox-2）不再累积。未配置 key 时跳过清理并警告，不阻塞启动。

### 6.2 Magpie 配置还原（M17/T17.5）

Magpie 的插件/配置备份由其 auto-backups 自动完成并加密上传至备份仓；本工程提供**还原**：

```bash
docker exec devbox tools/magpie-restore.sh          # 从 MAGPIE_BACKUP_REPO（.env，默认 zeek-zhao/backup）取最新密文
                                                    # 以 MAGPIE_BACKUP_PASSPHRASE（.env）解密 → 还原 ~/.config/magpie → 自动重启 magpie
docker exec devbox tools/magpie-restore.sh --repo 您/备份仓 --no-restart
```

### 6.3 dsh-market 数据还原（M17/T17.6）

```bash
docker exec devbox tools/dshmarket-restore.sh       # 从 DSH_MARKET_GIST（.env，默认 gist d827b23db…）拉 tar.gz
                                                    # → 还原 ~/.dsh/profiles/web/.dsh-market/ → 重登 DSH Web 生效
```

## 7 冒烟测试（Bats，BTS-001）

```bash
./tests/run-tests.sh            # 20 用例：软件版本/服务连通登录/凭证有效/动态文件真实可用
```

镜像内置 bats；测试计划见 `docs/plans/21-测试计划-BTS-001.md`，用例 `tests/smoke.bats`（BDD：B1 软件/B2 服务/B3 凭证/B4 动态文件）。

## 8 容器内预置能力速览

zsh(ys)+oh-my-zsh / tmux(oh-my-tmux+`tmuxs` 四预设 dev/ops/ai/write+临时 N 窗) / vim 9.1(websimple+中文帮助) / nvim(LazyVim) / node LTS+pnpm+bats / Go / rg / lf / yq / hadolint / repo / age / dsh CLI / magpie CLI / bun / `tools/upgrade.sh`（运行期升级）与 `tools/plugin-version-match.sh`。

## 9 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.2 | 2026-11-29 | §6.1 Tailscale 防重名自动清理（TAILSCALE_API_KEY）；§6.2 Magpie 还原；§6.3 dsh-market 还原（M17） |
| v1.1 | 2026-11-29 | 快速开始改 .env 集中配置流程；凭证改随机密码+SERVICES.md 查询；Tailscale 首启五步细化+验证；新增 Bats 测试节（M16） |
| v1.0 | 2026-11-28 | 首版发布（M12 文档体系重组） |
