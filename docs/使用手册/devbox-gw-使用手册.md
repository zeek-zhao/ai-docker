# devbox-gw 使用手册（通用网关 · GW-6 真机形态）

> 本手册为**现状生效版**（GW-6 真机切换后对齐，2026-12-16）。部署细节与非交互契约见
> 《部署方案集/devbox-gw/部署方案》，测试分层见同目录《测试方案》；端口矩阵/部署顺序/
> 数据卷/凭证链/服务用途表以《部署拓扑与依赖总览》为唯一事实源。

| 项目 | 内容 |
|---|---|
| 方案 | `devbox-gw`（全机唯一网关一键部署） |
| 版本 / 日期 | v4.0（GW-6 真机形态）/ 2026-12-16 |
| 读者 | from-zero 新运维（零基础按章照做即可部署、验证、运维） |
| 事实源 | `docs/部署方案集/部署拓扑与依赖总览.md`（用途表/端口矩阵/避让规则）；本手册与 `solutions/devbox-gw/`、`common/deploy/` 仓内实现逐字对齐 |
| 红线 | 凭证一律占位符（本文 `<你的authkey>` 等），真实密钥只进安装器交互或本机 `.env`，绝不入库 |

---

## 1 你将得到什么（服务用途与使用方法）

**各服务用途速览见《部署拓扑与依赖总览》§服务用途表**（用途/上游端口/入口形态以该表为准），本章只讲网关自身。

### 1.1 交付物清单

跑完第 2 章一条命令后，宿主机上将得到：

| 交付物 | 说明 |
|---|---|
| `devbox-gw` 网关容器 | supervisord 单容器托管四进程（见 1.2）；`8000` 唯一主入口，HTTPS 自签 TLS 终结 |
| 1 个 tailnet 节点（可选） | `DEPLOY_ENABLE_TAILSCALE=1` 时以 `DEPLOY_TS_NODE_NAME`（默认 `devbox-gw`）入网；`=0` 时纯 LAN 面，网关功能不受影响 |
| 集中路由表 | 部署目录 `proxies.yaml`（六条目，见 1.6）：跨方案全服务条目，gw-render 渲染、gw-reload 热加载 |
| 自检状态页 | 部署目录 `selftest/` 只读挂载，经 `https://<入口>:8000/selftest` 发布，30s 自动刷新 |
| svc 服务面 | 部署目录 `bin/svc` 八动作统一管理（见 5.2） |

### 1.2 网关容器内部（supervisord 四进程）

| 进程 | priority | 角色 | 说明 |
|---|---|---|---|
| `gw-render` | 10 | 一次性首渲染 | 启动即读 `proxies.yaml` 生成 `/run/devbox-gw/Caddyfile`；exit 3（全条目被开关关闭）属正常告警态 |
| `caddy` | 20 | 唯一入口反代 | 经 `gw-caddy.sh` 包装：等首渲染产物就绪再启动，消除时序竞态 |
| `gw-reload` | 30 | 热加载守护 | 轮询 `proxies.yaml`（默认 5s，`GW_RELOAD_INTERVAL` 可调），变更即渲染 + `caddy reload`（不中断） |
| `tailscaled` | 40 | TS 入网（可选） | env 哨兵：`DEPLOY_ENABLE_TAILSCALE!=1` 时 `sleep infinity` 占位——TS=0 零 tailscaled 进程、零 TS 残留 |

进程统一查看：`docker exec devbox-gw supervisorctl status`；日志：`/var/log/devbox-gw/{gw-render,caddy,gw-reload,tailscaled,supervisord}.log`。

### 1.3 双模式（sidecar / standalone）

| 模式 | 问卷 `DEPLOY_MODE` | 形态 | 端口发布 |
|---|---|---|---|
| sidecar（默认） | `sidecar` | 网关挂上游主容器 netns（`DEPLOY_UPSTREAM_CONTAINER`），同一网络栈 | 网关自身不发布；`8000` 由上游栈侧发布 |
| standalone | `standalone` | 独立 netns 自持发布；容器固定命名 `devbox-gw` | 网关自持发布 `8000`（HTTPS 主入口）+ `2222`（SSH，`DEPLOY_SSH_PORT` 默认 2222）；上游容器需 `docker network connect <上游容器名>-gw-net <上游容器名>` 接入 |

两种模式下 Caddy 都监听 `8000` 并按同一份 `proxies.yaml` 分流；差异只在「端口由谁发布」。

### 1.4 端口表（8000 主入口锚点）

| 端口 | 协议 | 链路 | 说明 |
|---|---|---|---|
| `8000`（`DEPLOY_WEB_PORT` 可改） | HTTPS | LAN：`https://<LAN_IP>:8000/` | **全机主入口锚点**；gw-certgen 自签 TLS；端口被占用时按《部署拓扑与依赖总览》先到先得避让规则改答问卷或调整占用方 |
| `8000` | HTTPS | TS：`https://<TS_IP>:8000/` 与 `https://<服务短名>.<TS短名>:8000/` | TS 面与 LAN 面共用 8000（决议 D6）；短域名组经集中路由表条目生成 |
| `443` | HTTPS | TS serve 复用 | `DEPLOY_ENABLE_TS_SERVE=1` 时 `tailscale serve` 443 → `127.0.0.1:8000`（文件轨 `ts-serve.json`，AllowFunnel=false），TS 设备亦可 `https://<TS_IP>/` 直入 |
| `2222`（`DEPLOY_SSH_PORT` 可改） | TCP | SSH | 仅 standalone 模式发布（`22 → 2222` 映射） |
| `/selftest` | — | 自检状态页 | 随主入口同端口发布，无需额外端口 |

### 1.5 TLS 自签面（gw-certgen）

- 证书对：`/var/lib/devbox/tls/{cert,key}.pem`，gw-render 的 Caddyfile `tls` 文件指令固定消费（对任意 host 生效）。
- 有效期 **3650 天**（`openssl -days 3650` 自签，SAN=127.0.0.1/localhost/LAN_IP/TS_IP/TS_NAME）；**默认不自动轮换**——已存在且非空即跳过。
- 重签触发：① ts-entry 运行期 FQDN 收敛（TS 节点真名 up 后以 `GW_TS_NAME_RUNTIME` 重签 SAN，`gw-certgen.sh --force`）；② 人工 `docker exec devbox-gw /opt/devbox/gw/bin/gw-certgen.sh --force` 后 `gw-reload` 收敛。
- 与旧口径「90d 轮换」差异：代码实况为 3650 天不复签 <待实勘：如需 90d 轮换策略属后续批次>。浏览器访问需信任该自签证书（或 `-k` 跳过校验）。

### 1.6 proxies.yaml（代理唯一输入，六条目现状）

位置：部署目录 `<DEPLOY_DIR>/proxies.yaml`。schema：每条 `{name, port, feature, scheme, note}`；`feature: always` 常驻渲染，或取 env 开关名 `ENABLE_X`（**缺省 0＝条目不渲染**）；`scheme: https` 表示上游自身 TLS（gw-render 生成 skip-verify 反代）。**GW-6 真机六条目**：

| 条目 | 上游端口 | feature 门控 | scheme | 用途 |
|---|---|---|---|---|
| `ssh` | 22 | `always` | http | webssh 类路由占位（组件未定，gw-render 暂跳过 https 外壳） |
| `ttyd` | 7681 | `always` | http | Web 终端 |
| `files` | 8081 | `ENABLE_FILES` | http | 文件共享（filebrowser） |
| `dsh` | 8000 | `ENABLE_DSH` | https | DSH 面板（上游容器内 8000 自身 TLS） |
| `magpie` | 3430 | `ENABLE_MAGPIE` | http | Magpie hub web（gateway 3425 由客户端直连不经网关） |
| `mcp-gw` | 8888 | `ENABLE_MCPGW` | http | MCP 网关 |

> 条目访问路径：LAN/TS IP 变体为 `https://<入口>:8000/<条目名>/`；TS 短域名变体为 `https://<条目名>.<TS短名>/`。开关现值以真机部署目录 `.env`/compose 注入为准 <待实勘：四开关当前缺省 0，启用需显式注入 ENABLE_X=1>。

### 1.7 资源要求与依赖

| 项 | 要求 |
|---|---|
| 主机 | Linux，已装 Docker（compose v2），执行账号有 docker 权限 |
| 内核/权限 | `NET_ADMIN` capability + `/dev/net/tun` 设备（缺任一 tailscaled CreateTUN 失败、节点不在线） |
| 网络 | 拉镜像可达镜像仓；TS=1 时可达 Tailscale 控制面（login.tailscale.com） |
| 工具 | bash、python3 + PyYAML、curl、openssl（容器内已具备；宿主侧首轮自检需要前四者） |

---

## 2 一键部署

### 2.1 前置条件

1. 宿主 Docker 正常（`docker info` 无报错）；`8000` 未被占用且防火墙放行（standalone 必查；sidecar 由上游栈发布）。
2. 上游容器（`devbox-ssh` 或 `devbox-dsh`）其一在役；**双在役时问卷强制二选一**，非交互部署必须显式 `DEPLOY_UPSTREAM_CONTAINER`。
3. `DEPLOY_ENABLE_TAILSCALE=1` 时已备 authkey（沿用既有 TS_AUTHKEY 拍板口径；管理台 → Settings → Keys → Generate auth key）。

### 2.2 安装命令

五方案共用单一**套件镜像** `ghcr.io/zeek-zhao/deploy-suite:kit`（每方案不再各有部署器镜像，交付形态详见《部署方案集》README §6）。标准调用命令（契约 §1 逐字）：

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work [-v <宿主>/.secrets/ts_token:/run/secrets/ts_token:ro] ghcr.io/zeek-zhao/deploy-suite:kit [--scheme <ID>]
```

本方案即 `--scheme devbox-gw`（省略 `--scheme` 进入交互选单 `==== 一键部署 · 请选择方案 ====`）：

```bash
# 示例：部署根 ~/my-deploy；TS 场景追加 ts_token 只读挂载
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/my-deploy:/work \
  -v /home/jenkins/zeek_work/.secrets/ts_token:/run/secrets/ts_token:ro \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme devbox-gw
```

安装器启动行为（契约 §2 行为锚点）：

- **/work 强制挂载**：`<部署根>` 缺失时打印 `未检测到 /work 挂载`（含正确 `-v` 命令）并以非 0 退出。
- **HOST_WORK 三级自动探测（用户零传参）**：env `HOST_WORK` 显式指定 → 部署目录 ancestor 反查 → mountinfo；成功打印 `宿主 WORK=<绝对路径>`，三级全失败打印 `无法定位宿主 WORK` 退出非 0。问卷 `DEPLOY_DIR` 建议答 `/work/devbox-gw`（宿主侧产物落 `<部署根>/devbox-gw`；套件自动按宿主 UID/GID 归还产物归属，无需手工传 UID/GID）。
- **端口占用检测**：questions.yaml 全部 `validate:port` 问项（含多实例端口段）渲染前经 `/dev/tcp` 试探＋`ss -tln` 双口径探测宿主侧占用，命中打印 `端口 <N> 已被占用` 并重新提问该项；确需跳过检测可加 `--force-port`（高级）。
- **ts_token 挂载**（TS=1 形态建议）：宿主 `/home/jenkins/zeek_work/.secrets/ts_token`（两键 `TS_AUTHKEY` / `TS_API_KEY`）只读挂载为 `/run/secrets/ts_token`；文件不打包入镜像、不入仓；TS 工具链经 `TS_TOKEN_FILE` 读取（默认 `/run/secrets/ts_token`）。
- **部署完成**：打印 `部署完成` 摘要，产物清单含 `reports/` 行；部署报告自动生成于 `<部署根>/reports/部署报告-<时间戳>.md`。

**仓内直跑形态**（已克隆仓库时的等价入口，安装器同源）：

```bash
bash solutions/devbox-gw/install.sh                 # 方案一键入口（交互问卷）
bash common/deploy/install.sh --scheme devbox-gw    # 统一入口（交互问卷）
bash common/deploy/install.sh --list                # 列出可装方案
```

安装器参数（两种形态同源，参数直传生效）：

| 参数 | 作用 |
|---|---|
| `--scheme <方案ID>` | 直选方案（套件形态经镜像参数直传） |
| `--deploy-dir <目录>` | 覆盖落位目录（缺省 `~/devbox-gw`） |
| `--non-interactive` / `--yes` | 非交互（配 `-e DEPLOY_*` 注入，缺项取默认值） |
| `--upgrade` / `--reset` / `--rollback` / `--view` | 既有部署动作（见第 6 章） |
| `--dry-run` | 只渲染 `.env`/`compose.yml` 不拉栈 |
| `--show-secrets` | 摘要凭证全显（默认打码） |

### 2.3 交互问卷逐项讲解（与《部署方案》§三同表）

问卷共 9 项；`DEPLOY_ENABLE_TAILSCALE=0`（默认 1）时跳过 TS 三问，实问 6 项：

| # | 问卷项（变量） | 默认 | 怎么填 |
|---|---|---|---|
| 1 | `DEPLOY_DIR` | `~/devbox-gw` | 部署产物目录；`.env`/`compose.yml`/`proxies.yaml`/`selftest/` 落盘于此，升级/回滚/卸载以它为基准 |
| 2 | `DEPLOY_WEB_PORT` | `8000` | Web 入口端口（LAN/TS 变体共用）；standalone=宿主发布端口，sidecar 不发布；冲突按总览避让规则 |
| 3 | `DEPLOY_ENABLE_TAILSCALE` | `1` | 启用 Tailscale（TS IP + 短域名变体入口）；0=纯 LAN 面（跳过 4-6 问） |
| 4 | `DEPLOY_TS_AUTHKEY` | 无（TS=1 必填，输入不回显） | 粘贴 authkey；缺失时安装器拒绝继续；**可从 ts_token 文件取值**（§2.2 挂载行；文件两键 `TS_AUTHKEY` / `TS_API_KEY`） |
| 5 | `DEPLOY_TS_NODE_NAME` | `devbox-gw` | TS 网内主机名（首启生成后随 ts-state 卷持久化） |
| 6 | `DEPLOY_ENABLE_TS_SERVE` | `1` | TS serve 域名入口（443→8000 复用）；0=仅 8000 直达 |
| 7 | `DEPLOY_MODE` | `sidecar` | sidecar=共享上游 netns；standalone=独立栈自持发布 8000+SSH |
| 8 | `DEPLOY_UPSTREAM_CONTAINER` | `devbox`（sidecar 必填） | 上游主容器名；devbox-ssh/devbox-dsh 双在役时安装器强制二选一 |
| 9 | `DEPLOY_IMAGE_TAG` | `latest` | 镜像 tag；生产建议锁内容 tag 或 digest（见 6.2） |

> `DEPLOY_LAN_IP`/`DEPLOY_TS_IP` 不入问卷：由安装器 `derive.sh` 派生（LAN_IP=宿主主 IP；TS_IP=100 前缀自选；TS=0 归零兜底，宿主无 TS IP 仅告警）。与《部署方案》§三问卷表逐字一致，口径以 questions.yaml 实义为准。

### 2.4 问卷结束后的自动流程

渲染 `.env`/`compose.yml`（MODE 分支二选一；`DEPLOY_TS_AUTHKEY` 只落 `.env` 不进渲染产物）→ `proxies.yaml` 落位 → `docker compose up -d` → `services.yaml` 派生（gen-services.py）→ **首轮自检**（`st_run_all --level all`，结果落 `selftest/results.json` 并经 `/selftest` 页发布；失败不阻断部署完成态但必须按 §7 处置）→ 收尾摘要。

> 部署报告由安装器**自动生成**（`ins_write_report`，已实装）：`部署完成` 摘要产物清单含 `reports/` 行，报告落 `<部署根>/reports/部署报告-<时间戳>.md`（问卷答案/镜像 digest/自检结果，凭证脱敏）；`selftest/results.json` 与 `--view` 摘要仍可作过程留痕。

---

## 3 非交互部署

### 3.1 DEPLOY_* 环境变量表

| 参数名 | 默认值 | 含义 |
|---|---|---|
| `DEPLOY_MODE` | `sidecar` | sidecar / standalone |
| `DEPLOY_UPSTREAM_CONTAINER` | `devbox`（问卷默认） | 上游主容器名（双在役非交互时必填） |
| `DEPLOY_ENABLE_TAILSCALE` | `1` | TS 开关 |
| `DEPLOY_TS_AUTHKEY` | 无（TS=1 必填，secret） | Tailscale authkey |
| `DEPLOY_TS_NODE_NAME` | `devbox-gw` | tailnet 节点名 |
| `DEPLOY_ENABLE_TS_SERVE` | `1` | serve 443→8000 复用开关 |
| `DEPLOY_LAN_IP` / `DEPLOY_TS_IP` | derive.sh 派生 | LAN=宿主主 IP；TS=100 前缀自选（可 env 预置覆盖 <待实勘>） |
| `DEPLOY_WEB_PORT` | `8000` | 主入口端口 |
| `DEPLOY_SSH_PORT` | `2222` | 仅 standalone 消费 |
| `DEPLOY_IMAGE_TAG` | `latest` | 镜像 tag（问卷第 9 问） |
| `DEPLOY_IMAGE` | installer 派生 `<repo>:<IMAGE_TAG>` | 镜像引用整体覆盖（digest 回锚用，见 6.2） |

### 3.2 非交互示例

> 套件镜像形态等价命令：`docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work -e DEPLOY_NONINTERACTIVE=1 ghcr.io/zeek-zhao/deploy-suite:kit --scheme devbox-gw`（env 随 `-e`/`--env-file` 注入）。`DEPLOY_*` env 注入仅建议高级用途（自动化回归/CI 场景），常规部署走交互问卷。

```bash
# TS=1 sidecar（9 项全量）
DEPLOY_MODE=sidecar DEPLOY_UPSTREAM_CONTAINER=devbox-ssh \
DEPLOY_ENABLE_TAILSCALE=1 DEPLOY_TS_AUTHKEY="<你的authkey>" \
DEPLOY_TS_NODE_NAME=devbox-gw DEPLOY_ENABLE_TS_SERVE=1 \
bash solutions/devbox-gw/install.sh --scheme devbox-gw --non-interactive

# TS=0 standalone（6 项）
DEPLOY_MODE=standalone DEPLOY_UPSTREAM_CONTAINER=devbox-ssh \
DEPLOY_ENABLE_TAILSCALE=0 DEPLOY_WEB_PORT=8000 DEPLOY_SSH_PORT=2222 \
bash solutions/devbox-gw/install.sh --scheme devbox-gw \
  --deploy-dir "$HOME/devbox-gw" --non-interactive
```

> CI 注入 `DEPLOY_TS_AUTHKEY` 走凭证库，不落命令行历史；部署成败按第 4 章验证判定。套件形态下 `DEPLOY_*` env 注入仅限高级用途（框架自检类「非交互回归」场景），常规部署走交互问卷。

---

## 4 部署后验证

按 4.1 → 4.5 顺序执行；任一步不符即转第 7 章。

### 4.1 容器状态与端口发布

```bash
docker ps --filter name=devbox-gw     # standalone 固定名；sidecar 随上游栈命名，改 filter name=gw
```

- **standalone**：STATUS `Up (healthy)`（healthcheck=容器内自探 `https://127.0.0.1:8000/healthz` 期望 200，30s 间隔/20s 启动宽限）；PORTS 含 `0.0.0.0:8000->8000/tcp`、`0.0.0.0:2222->2222/tcp`。
- **sidecar**：PORTS 为空（端口发布在上游栈侧，以总览为准）。

### 4.2 容器内 supervisorctl status 预期

```bash
docker exec devbox-gw supervisorctl status
```

```
gw-render                        EXITED          # 一次性首渲染，退出属预期（exit 0 正常 / 3 全条目关闭告警态）
caddy                            RUNNING
gw-reload                        RUNNING
tailscaled                       RUNNING         # 仅 TS=1；TS=0 时该行为 sleep infinity 占位（无实际进程）
```

### 4.3 三链路 curl 验证（HTTPS 自签，curl 需 `-k`）

| # | 链路 | 命令 | 预期 |
|---|---|---|---|
| 1 | LAN 主入口 | `curl -sk -o /dev/null -w '%{http_code}\n' https://<LAN_IP>:8000/healthz` | `200` |
| 2 | TS IP（仅 TS=1） | `curl -sk -o /dev/null -w '%{http_code}\n' https://<TS_IP>/healthz`（或 `:8000`） | `200` |
| 3 | TS 短域名（仅 TS=1） | `curl -sk -o /dev/null -w '%{http_code}\n' https://devbox-gw.<TS短名>/healthz` | `200` |

取值：`<LAN_IP>`=`ip -4 route get 1.1.1.1` 的 src；`<TS_IP>`=`docker exec devbox-gw tailscale ip -4`；FQDN 见 5.4。链路 2/3 须经 tailnet 内其他设备。`/healthz` 返回 `000`/空＝gw-render 未完成首渲（见 7.2）。

### 4.4 自检状态页

浏览器打开 `https://<LAN_IP>:8000/selftest`（30s 自动刷新读 `results.json`）：首轮自检全部用例 PASS（SKIP 不计失败）。复跑：`svc selftest`（或部署目录 `bin/svc`）。

### 4.5 渲染产物对照法

```bash
docker exec devbox-gw cat /run/devbox-gw/Caddyfile
```

1. `proxies.yaml` 中 feature 开的条目 → Caddyfile 有对应站点块（三变体组：LAN IP / TS IP / TS 短域名），`name`/`port` 与条目一致；
2. feature 关（缺省 0 或显式 0）的条目 → 不出现对应站点块；
3. 数量核对一致；不一致即渲染异常（见 7.2）。TLS 证书核对：`/var/lib/devbox/tls/`（见 1.5）。

---

## 5 日常使用

### 5.1 路由条目变更（加 / 改 / 关）

```bash
vi ~/devbox-gw/proxies.yaml                                # 1) 编辑集中路由表
docker exec devbox-gw /opt/devbox/gw/bin/gw-reload.sh      # 2) 立即收敛（不等 5s 轮询）
svc test gateway                                           # 3) 复核（L1 自检；刚改过表可通过 reload 提示）
```

- 加条目：`proxies[]` 追加（name/port 唯一）→ gw-reload → 新路由即通。
- 关条目：`feature` 开关置 0（或删条目）→ 站点块移除，不再对外暴露。
- 语法错/端口冲突时 gw-reload 报错退出、**旧配置继续在役**（服务不中断）。
- 开关条目（`ENABLE_FILES` 等）启用 = 部署目录 `.env`/compose 注入 `ENABLE_X=1` 后重渲染 <待实勘：开关注入通道以部署目录实际形态为准>。

### 5.2 svc 八动作速查（部署目录 `bin/svc`）

```bash
svc gateway status        # 状态（compose ps + 容器内 /healthz 双检）
svc gateway logs [-f]     # 日志（--tail N / --no-follow）
svc gateway test          # 服务级自检（st_run_all --service gateway，--level L1|L2|all）
svc selftest              # 全量自检重跑（/selftest 页随动刷新）
svc all deploy --yes      # 拉起/重组部署栈
svc gateway upgrade --check   # 查 available-upgrade 标记（落部署目录，selftest 页升级横幅）
svc gateway upgrade       # 升级（L1 门槛失败自动回滚，见 6.1）
svc gateway rollback      # 回滚上一快照
svc gateway undeploy --yes    # 下线
svc help gateway          # 帮助
```

### 5.3 proxies.yaml 六条目（现状表）

见 1.6。变更走 5.1 流程；`ssh` 条目为占位（组件未定，不产生实际路由）。

### 5.4 ts-cli 子命令速查（十一子命令；仅 TS=1）

```bash
docker exec devbox-gw ts-cli <子命令> [--container <容器名>]
```

| 类别 | 子命令 | 说明 |
|---|---|---|
| CLI | `up` / `down` / `status` | 节点上线（可 `--hostname` 改名）/ 下线（保留身份）/ 状态（`--json`） |
| API | `list-devices` / `expire` / `authorize` / `rename` / `routes` | tailnet 设备管理（需 `TS_API_KEY`，见 5.5） |
| 生命周期 | `create-node` / `find-device` / `remove-node` | 创建注册 / 按名查 ID（重试上限 120s）/ 删除释放名称 |

FQDN/100.x 取回：

```bash
docker exec devbox-gw bash -c 'tailscale status --json | extract-hosts.sh'        # 本机 100.x + FQDN
docker exec devbox-gw bash -c 'tailscale status --json | extract-hosts.sh --peers' # 追加在线 peer
```

### 5.5 API Key 准备（API 类子命令前一次性操作）

管理台 → Settings → Keys → Generate **API key**。注入通道（先到先得）：env `TS_API_KEY` → `TS_API_KEY_FILE` → `~/.config/devbox/tailscale-api-key`。容器内临时使用：`docker exec -e TS_API_KEY="<你的apikey>" devbox-gw ts-cli list-devices`。

### 5.6 serve 开关（TS 侧 443 复用）

`DEPLOY_ENABLE_TS_SERVE=1`（默认）时 `tailscale serve` 443→`127.0.0.1:8000`（文件轨 `ts-serve.json`，AllowFunnel=false）；`=0` 时仅 `:8000` 直达。变更后重建容器生效；serve 阶段失败不影响 8000 直达链路（见 7.4 日志标志）。

---

## 6 升级与回滚

### 6.1 升级（svc upgrade / install.sh --upgrade）

```bash
svc gateway upgrade --check    # ① 比对 available-upgrade 标记
svc gateway upgrade            # ② 执行：重渲染 → force-recreate → services.yaml 重派生 → L1 自检门槛
```

- **L1 失败自动回滚**旧栈（selftest 缺失亦视为失败回滚）——升级安全性由 L1 门槛保证，勿带病推进。
- 仓内侧：`bash solutions/devbox-gw/install.sh --scheme devbox-gw --upgrade`（交互检测到既有部署时菜单 `[U]升级` 等价）；套件形态等价：重跑 §2.2 标准命令选 `[U]升级`，非交互显式 `--upgrade`。
- `ts-state` 卷持久化节点身份，升级/重建不掉登录。

### 6.2 digest 回锚

镜像 digest 以发布批次通知为准；升级前先留锚：`docker inspect --format '{{index .RepoDigests 0}}' <gw镜像>`。回锚到指定批次：

```bash
docker pull <repo>/devbox-gw@sha256:<digest>
DEPLOY_IMAGE="<repo>/devbox-gw@sha256:<digest>" \
  bash solutions/devbox-gw/install.sh --scheme devbox-gw --upgrade
```

回锚后 `docker inspect --format '{{.Image}}'` 与批次通知比对，并按第 4 章复验。

### 6.3 --rollback（部署快照回滚）

安装器每次部署前留存快照；`install.sh ... --rollback`（或 `svc gateway rollback`）回退上一快照并重组拉起，回滚后再跑 L1 自检确认。套件形态：`docker run ... deploy-suite:kit --scheme devbox-gw --rollback`（`--rollback` 短选项与交互菜单 `[R]回滚` 均支持）。

### 6.4 TS_AUTHKEY 更换

key 过期（日志持续 `tailscale up 失败（n/30）`）时：管理台生成新 key → 重跑安装器填新 key（推荐）→ `docker exec devbox-gw ts-cli up` 重认证 → 按 4.3 链路 2/3 复验。节点身份未损坏时 FQDN 与 100.x 不变；换名用 `ts-cli up --hostname <新名>`。

---

## 7 故障排查

### 7.1 网关本体四类

| # | 现象 | 首查 | 处置 |
|---|---|---|---|
| 1 | 容器 unhealthy / 重启循环 | `docker logs <gw容器>`；`supervisorctl status` 看 caddy/gw-render 段 | 确认 `NET_ADMIN`+`/dev/net/tun` 未被裁剪（TS 面）；渲染产物缺失按 #3 |
| 2 | `:8000` 连接拒绝 | 端口占用（总览先到先得避让规则）；standalone 防火墙 | standalone 改 `DEPLOY_WEB_PORT` 或清占用方；sidecar 查上游栈发布 |
| 3 | `/healthz` 返回 `000`/空 | gw-render 未完成首渲 | `cat /var/log/devbox-gw/gw-render.log`：exit 1/2=proxies.yaml 或配置缺失（修正后 `gw-reload`）；exit 3=全条目被开关关闭（注入 ENABLE_X 或置 always） |
| 4 | 改 proxies.yaml 不生效 | gw-reload 5s 轮询未到 / reload 失败 | `docker exec devbox-gw /opt/devbox/gw/bin/gw-reload.sh --once` 立即收敛；报错期间旧配置在役 |

### 7.2 Tailscale 四类（仅 TS=1）

| # | 现象 | 处置 |
|---|---|---|
| 1 | 管理台「待授权」 | 管理台批准；或 `ts-cli authorize <id\|节点名>` |
| 2 | 日志持续 `tailscale up 失败（n/30）` | key 失效/同名残留：按 6.4 换 key；残留先 `ts-cli remove-node <名>` |
| 3 | netns 无 tailscale0（`tailscale status` 连不上本地） | `supervisorctl status` 看 tailscaled 段（TS=0 时为 sleep 占位属正常）；确认 tun 设备与 NET_ADMIN |
| 4 | 短域名 DNS 不解析（TS IP 可达） | tailnet 未启用 MagicDNS 或 curl 侧设备未入网；过渡期用 TS IP 直入 |

### 7.3 日志标志一览（`docker exec devbox-gw` + `/var/log/devbox-gw/*.log`）

| 日志片段 | 含义 |
|---|---|
| `[gw-certgen] TLS 自签对已生成/刷新：/var/lib/devbox/tls/` | 证书对就绪（SAN 见 1.5） |
| `[gw-certgen] 警告：TLS 自签对生成失败（openssl 缺席？）` | Caddyfile tls 指令缺文件——挂载证书或修镜像 |
| `gw-reload` 渲染/reload 成功或失败标志 | 变更收敛结果；失败时旧配置在役 |
| `未设置 TS_AUTHKEY——仅启动 tailscaled，等待外部登录` | 凭证通道空，容器存活不入网 → 6.4 补 key |
| `警告：serve 配置失败，可登录后手动重跑` | serve 阶段失败，8000 直达不受影响 |

### 7.4 深度条目（docs/问题/）

- `docs/问题/troubleshooting-异常处理手册.md`——GD-005 异常处理手册（容器启动类、端口冲突已知故障模式总表）。
- `docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md`——R35 访问入口故障实例。
- 部署面故障（问卷/渲染/首轮自检）另见《部署方案集/devbox-gw/部署方案》§七。

---

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v4.1 | 2026-12-16 | T-S4 套件镜像形态：§2.2 安装命令改五方案共用套件镜像 `deploy-suite:kit` 标准调用（契约 §1 逐字；旧 `devbox-gw:kit` 用法段删除），补 /work 强制挂载、HOST_WORK 三级探测（零传参）、端口占用检测（占用重问/`--force-port`）、ts_token 挂载与部署报告自动生成行为说明（契约 §2 锚点）；问卷 AUTHKEY 项注明可从 ts_token 文件取值；§2.4 部署报告改自动生成口径（ins_write_report 已实装）；§3.2/§6 补套件等价命令与 env 注入仅高级用途注 |
| v4.0 | 2026-12-16 | **GW-6 真机切换现状对齐**：8000 HTTPS 主入口锚点（先到先得避让引总览）；TLS 面改为 gw-certgen 自签对实况（3650 天不复签，SAN 三变体，运行期 FQDN 收敛重签；与旧 90d 轮换口径差异标 <待实勘>）；TS 短域名经集中路由三变体组（LAN IP/TS IP/TS 短域名同 8000）；supervisord 四进程实表（gw-caddy 时序包装/tailscaled env 哨兵）；svc 八动作新形态（deploy/undeploy/status/test/upgrade/rollback/logs/help，upgrade --check + L1 失败自动回滚）；proxies.yaml 六条目实表（ssh 占位/ttyd/files/dsh:8000 https/magpie:3430/mcp-gw:8888，ENABLE_X 缺省 0 不渲染）；首轮自检 /selftest 状态页入验证链；部署报告机制（ins_write_report→reports/）标注 T-D3 待执行；问卷 9 项与 questions.yaml 实义逐字对齐（DEPLOY_DIR/WEB_PORT/TS 三问/MODE/UPSTREAM/IMAGE_TAG；LAN_IP/TS_IP 改为 derive.sh 派生不入问卷）+ DEPLOY_* 全表补 DEPLOY_IMAGE_TAG/DEPLOY_IMAGE；服务用途章引用总览用途表 |
| v3.1 | 2026-12-15 | GW-4 安装器实装对齐（install.sh 双形态、动作参数表） |
| v3.0 | 2026-12-15 | 网关化决议目标态重写（v22-GW，手册先行） |
| v2.0 | 2026-12-15 | 刀口版（devbox-ts sidecar 口径） |
| v1.0 | 2026-12-15 | 首版（自 solutions/devbox-ts/docs/使用手册.md 上收） |
