# magpie-gw 使用手册（Tailscale 网关 + Magpie 独立网关 · 两容器栈）

| 项 | 值 |
|---|---|
| 文档编号 | 按《使用手册编写规范》（`docs/规范/24-使用手册编写规范.md` v1.1.0） |
| 版本 | v2.2 |
| 日期 | 2026-12-16 |
| 适用形态 | GW-6 真机切换后的两容器 compose 栈（project `magpie-gw`） |
| 上游事实源 | `docs/部署方案集/部署拓扑与依赖总览.md`（服务用途表）、`solutions/magpie-gw/deploy/questions.yaml`（schema v1）、`deploy/templates/`、`bin/svc.d/magpie.sh` 插件、`docs/tasks/执行记录.md` GW-6 段、`docs/部署方案集/magpie-gw/部署方案.md`（BD-DEPLOYSET-004 v1.0） |

## 1 你将得到什么

### 1.1 服务清单

| 容器名 | 镜像 | 职责 | 健康面 |
|---|---|---|---|
| `magpie-gw-gateway` | 与 devbox-gw 复用同一镜像（`DEPLOY_GW_IMAGE`） | Tailscale 网关（standalone）：TS serve 443→8000、`GATEWAY_KEYS` Bearer 门、`/help` 密码门 | healthcheck 探 `https://127.0.0.1:8000/` |
| `magpie-gw` | `ghcr.io/zeek-zhao/magpie:stable`（`DEPLOY_IMAGE_TAG` 定版） | Magpie 面板（3430）与 gateway API（3425） | healthcheck 探 `127.0.0.1:3430` |

Tailscale 侧注册节点名固定 **`magpie-gw`**（模板写死，问卷不可改）。

### 1.2 端口与访问面

| 入口 | 地址 | 说明 |
|---|---|---|
| LAN | `https://<宿主IP>:8443`（`DEPLOY_GW_PORT` 可改） | 网关容器宿主发布端口 |
| Tailscale 短域名 | `https://magpie-gw.<tailnet>.ts.net` | serve 443；无内网 DNS 时以 `https://<TS IPv4>` 直连 |
| Magpie 面板 | `https://<入口>/magpie/` → 303 → `?k=<web_key>` | **经网关路由，不设直连面** |
| LLM API | `https://<入口>/v1/models`、`/v1/chat/completions` | Bearer caller/usage key |
| MCP hub | `https://<入口>/mcp/magpie/hub` | Bearer caller key |
| /help 帮助页 | `https://<入口>/help/` | help_user + help 密码 |
| 栈内（仅排障） | `magpie:3425`、`magpie:3430` | **expose-only，无宿主发布，仅 compose 网内可达** |

### 1.3 数据与持久化

| 落点 | 类型 | 内容 |
|---|---|---|
| `magpie-gw_magpie-gw-ts-state` | 外部固定名卷 → `/var/lib/tailscale` | TS 节点身份（重建容器节点不漂移） |
| `magpie-gw_magpie-gw-data` | 外部固定名卷 → `/data` | magpie HOME：state、插件、caller-keys |
| `magpie-gw_magpie-gw-config` | 外部固定名卷 → `/config` | magpie 配置 |
| `${DEPLOY_DIR}/proxies.yaml` | bind ro | 网关路由唯一输入 |
| `${DEPLOY_DIR}/help/` | bind ro | /help 页面内容 |
| `${DEPLOY_DIR}/glue/docker-entrypoint.sh` | bind ro | magpie 容器入口 glue |

三个卷为 `external` 固定名卷：`docker compose down --volumes` 不删除它们，升级/回滚/重建容器数据全保留；彻底清除需显式 `docker volume rm`（见 §6.3）。

### 1.4 网络与资源

compose 内网 `magpie-gw_default` 钉扎 `172.28.16.0/24`（GW-6 批次教训：默认池网段可能落在 magpie `MAGPIE_ALLOW_IPS`（`172.16/12`）之外导致面板被拒，故钉扎）。资源基线：两容器约 0.5 GB 内存、2 GB 磁盘；需 `/dev/net/tun` 与 `NET_ADMIN`。

## 2 一键部署

### 2.1 前置条件

1. Docker + `docker compose` v2；`/dev/net/tun` 存在；
2. `8443`（或自选端口）空闲；`172.28.16.0/24` 未被占用；
3. tailnet 级 `DEPLOY_TS_AUTHKEY`（与 devbox-gw、mcp-gw 沿用同一把，拍板 a）；
4. 依赖顺序：devbox-gw 先行（镜像复用其出产物；devbox-dsh 若部署在其后消费 magpie hub——跨栈连通性 **<待实勘②>**）。

### 2.2 安装命令（宿主机）

五方案共用单一**套件镜像** `ghcr.io/zeek-zhao/deploy-suite:kit`（每方案不再各有部署器镜像，交付形态详见《部署方案集》README §6）。标准调用命令（契约 §1 逐字）：

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work [-v <宿主>/.secrets/ts_token:/run/secrets/ts_token:ro] ghcr.io/zeek-zhao/deploy-suite:kit [--scheme <ID>]
```

本方案即 `--scheme magpie-gw`（省略 `--scheme` 进入交互选单 `==== 一键部署 · 请选择方案 ====`）：

```bash
# 示例：部署根 ~/my-deploy；TS=1 形态建议追加 ts_token 只读挂载（两键 TS_AUTHKEY / TS_API_KEY）
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/my-deploy:/work \
  -v /home/jenkins/zeek_work/.secrets/ts_token:/run/secrets/ts_token:ro \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme magpie-gw
```

安装器启动行为（契约 §2 行为锚点）：

- **/work 强制挂载**：`<部署根>` 缺失时打印 `未检测到 /work 挂载`（含正确 `-v` 命令）并以非 0 退出。
- **HOST_WORK 三级自动探测（用户零传参）**：env `HOST_WORK` 显式指定 → 部署目录 ancestor 反查 → mountinfo；成功打印 `宿主 WORK=<绝对路径>`，三级全失败打印 `无法定位宿主 WORK` 退出非 0。问卷 `DEPLOY_DIR` 建议答 `/work/magpie-gw`（宿主侧产物落 `<部署根>/magpie-gw`；套件自动按宿主 UID/GID 归还产物归属）。
- **端口占用检测**：questions.yaml 全部 `validate:port` 问项（`DEPLOY_GW_PORT` 等）渲染前经 `/dev/tcp` 试探＋`ss -tln` 双口径探测宿主侧占用，命中打印 `端口 <N> 已被占用` 并重新提问该项；确需跳过检测可加 `--force-port`（高级）。
- **ts_token 挂载**（TS=1 形态建议）：宿主 `/home/jenkins/zeek_work/.secrets/ts_token` 只读挂载为 `/run/secrets/ts_token`；文件不打包入镜像、不入仓；TS 工具链经 `TS_TOKEN_FILE` 读取（默认 `/run/secrets/ts_token`）。
- **部署完成**：打印 `部署完成` 摘要，产物清单含 `reports/` 行；部署报告自动生成于 `<部署根>/reports/部署报告-<时间戳>.md`。

**仓内直跑形态**（已克隆仓库时的等价入口，安装器同源）：

```bash
./common/deploy/install.sh --scheme magpie-gw        # 交互问卷，部署目录缺省 ~/magpie-gw
bash common/deploy/install.sh --list                 # 列出可装方案
```

### 2.3 交互问卷逐项讲解（与 questions.yaml schema v1 逐字一致）

| # | 变量 | 默认 | 填写指引 |
|---|---|---|---|
| 1 | `DEPLOY_DIR` | `~/magpie-gw` | 部署目录，产物落位处 |
| 2 | `DEPLOY_ENABLE_TAILSCALE` | `1` | 0 = 纯 LAN 面，跳过第 3 项 |
| 3 | `DEPLOY_TS_AUTHKEY` | （空） | tailnet 级共用 authkey；TS=1 必填；**可从 ts_token 文件取值**（§2.2 挂载行；文件两键 `TS_AUTHKEY` / `TS_API_KEY`） |
| 4 | `DEPLOY_GW_IMAGE` | `ghcr.io/zeek-zhao/devbox-gw:latest` | 生产建议日期形态 tag（如 `gw-20261216-0920`） |
| 5 | `DEPLOY_GW_PORT` | `8443` | 宿主发布端口 |
| 6 | `DEPLOY_MAGPIE_WEB_KEY` | auto | 面板登录 key，回车自动生成 |
| 7 | `DEPLOY_MAGPIE_GATEWAY_KEY` | auto | 网关 caller key（网关 Bearer 门 + magpie 内部 `/v1` 校验同源） |
| 8 | `DEPLOY_HELP_PASSWORD` | auto | `/help` 页密码（自动生成 bcrypt 哈希） |
| 9 | `DEPLOY_BACKUP_REPO` | （空） | `owner/repo`；留空跳过备份标记通道 |
| 10 | `DEPLOY_IMAGE_TAG` | `latest` | magpie 应用镜像 tag（现役 stable 通道） |

### 2.4 问卷结束后的自动流程

派生 LAN/TS 三件与 glue 落位 → 渲染 `compose.yml`+`.env`(0600)+`proxies.yaml` → 生成 `services.yaml` → 落位 `bin/svc` 与 `bin/svc.d/magpie.sh` → 拍快照（镜像 digest+env 哈希）→ `up -d` 等 healthy → 输出摘要（产物清单含 `reports/` 行/访问地址/快照数）；部署报告自动生成于 `<DEPLOY_DIR>/reports/部署报告-<时间戳>.md`（`ins_write_report`，已实装，问卷摘要凭证脱敏）。

## 3 非交互部署

### 3.1 DEPLOY_* 环境变量表

与 §2.3 十项同名同义；另有：`DEPLOY_GH_TOKEN`（可选，备份仓凭证）、`DEPLOY_TS_NODE_NAME`（固定 `magpie-gw`）、`DEPLOY_LAN_IP`/`DEPLOY_TS_IP`/`DEPLOY_TS_NAME`（自动探测）、`DEPLOY_GLUE_MOUNT`、`DEPLOY_CADDY_GATEWAY_KEYS`、`DEPLOY_HELP_HASH_BCRYPT`（均为框架派生，无需手填）。

### 3.2 非交互示例

> 套件镜像形态等价命令：`docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work -e DEPLOY_NONINTERACTIVE=1 ghcr.io/zeek-zhao/deploy-suite:kit --scheme magpie-gw`（env 随 `-e`/`--env-file` 注入）。`DEPLOY_*` env 注入仅建议高级用途（自动化回归/CI 场景），常规部署走交互问卷。

```bash
DEPLOY_DIR=~/magpie-gw DEPLOY_ENABLE_TAILSCALE=1 \
DEPLOY_TS_AUTHKEY=tskey-auth-xxxx \
DEPLOY_GW_PORT=8443 DEPLOY_MAGPIE_WEB_KEY=auto \
DEPLOY_MAGPIE_GATEWAY_KEY=auto DEPLOY_HELP_PASSWORD=auto \
DEPLOY_BACKUP_REPO='zeek-zhao/dev-magpie-backup' DEPLOY_IMAGE_TAG=latest \
./common/deploy/install.sh --scheme magpie-gw --non-interactive
```

`auto` = 安装器生成；`DEPLOY_ENABLE_TAILSCALE=0` 时省略 authkey（自动跳过）。

## 4 部署后验证

### 4.1 容器状态

```bash
cd ~/magpie-gw && docker compose ps
# 预期：magpie-gw-gateway、magpie-gw 两行 STATUS 均含 (healthy)
```

### 4.2 浏览器访问点

| 检查 | 地址 | 预期 |
|---|---|---|
| 网关根页 | `https://<宿主IP>:8443/` | 200 |
| TS 短域名 | `https://magpie-gw.<tailnet>.ts.net/` | 200/401（节点名 magpie-gw） |
| 面板 | `…/magpie/` → 带 `?k=<web_key>` | 303 → 登录后 200，管理页可见网关 status=connected（GW-6 已录） |
| /help | `…/help/` | 401 → 输入 help_user+密码后 200（含「常用直达」） |

### 4.3 curl 验证

```bash
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8443/magpie/                # 预期 303
curl -sk https://127.0.0.1:8443/v1/models -H "Authorization: Bearer <caller-key>"      # 预期 200 含 "data"
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8443/help/                  # 预期 401
docker exec magpie-gw curl -s -o /dev/null -w '%{http_code}\n' \
  "http://127.0.0.1:3425/v1/models?k=<caller-key>"                                      # 栈内探针，预期 200
```

### 4.4 svc 自检与 verify.sh

```bash
cd ~/magpie-gw
./bin/svc all status                 # 容器状态 + 面板探针（期望 303/200）
./bin/svc all test                   # L1+L2 自检；结果落 selftest/results.json
```

仓内 `verify.sh`（六模式 reach/panel/gateway/model/mcp/help）**需先落位 `deploy/config.yaml`**（v24 安装器不生成；`tools/ops/fetch-config.sh` 自备份仓拉取或手工落位），否则 FATAL 退出——如实标注，配置来源自动化为待办批次。

## 5 日常使用

### 5.1 svc 服务清单与常用动作

**服务清单**（`services.yaml` 派生面）：

| 服务 | 容器 | 端口/健康面 | 自检层级 |
|---|---|---|---|
| gw（gateway） | magpie-gw-gateway | 容器内 https://127.0.0.1:8000 | L1（容器内直探） |
| magpie | magpie-gw | 容器内 http://127.0.0.1:3430（面板探针收紧判 303/200） | L1 |
| hub | magpie-gw | 容器内 tcp 127.0.0.1:3425 | L1（expose-only 特例） |

**常用动作**（部署目录内 `./bin/svc`）：

```bash
./bin/svc all status          # 状态：容器 + 面板探针
./bin/svc all test            # 自检；--level L1|L2|all（默认 all）
./bin/svc all logs --tail 100 # 日志（默认 -f 跟随，--no-follow 取消）
./bin/svc help                # 帮助（magpie 插件含专用说明）
./bin/svc all undeploy --yes  # 拆除（外部卷保留）
```

退出码：0 成功；1 动作失败；2 用法/未知服务；3 标记通道/快照缺失。

**selftest**：`svc test` 结果写 `<部署目录>/selftest/results.json`；L1 有失败则 L2 整级 SKIP 且 rc=1。

### 5.2 入口与凭证获取

| 凭证 | 用途 | 获取 |
|---|---|---|
| `DEPLOY_MAGPIE_WEB_KEY` | 面板登录 `?k=` | 部署目录 `.env`（0600）；问卷 auto 生成 |
| caller/usage key | `/v1` `/mcp` Bearer | `.env` `DEPLOY_MAGPIE_GATEWAY_KEY`；magpie 侧副本在卷内 `/data caller-keys` |
| help_user + help 密码 | `/help` 门 | `.env` 对应变量 |
| TS 短域名/IPv4 | 远端入口 | `docker exec magpie-gw-gateway tailscale ip -4` |

### 5.3 magpie hub 与消费关系

Magpie 供应商池（上游账号 OAuth、模型聚合）**经面板配置**（`…/magpie/` 登录后操作），`/v1` 与 `/mcp` 由网关 Bearer 门 + magpie 内部校验双层把关。消费方：

- **devbox-dsh**：经 `DEPLOY_MAGPIE_UPSTREAM`（默认 `http://magpie:3425`）接入 hub；MCP 客户端 id `magpie-mcp-magpie` → `http://127.0.0.1:3425/mcp/magpie/hub/dsh`。**<待实勘②：跨栈连通性与注册落位待真机核录>**；
- **mcp-gw**：与 magpie hub 的注册关系未见显式核录，**<待实勘②>** 同批核录；
- 依赖顺序与失败影响见总览 §5/§6（magpie 不可用 → 面板/API 不可用 + devbox-dsh 上游落空）。

### 5.4 日常操作示例

```bash
# 换 magpie 镜像 tag（stable 通道跟进）
sed -i 's/^DEPLOY_IMAGE_TAG=.*/DEPLOY_IMAGE_TAG=<新tag>/' .env && \
  ./common/deploy/install.sh --scheme magpie-gw --non-interactive
# 备份标记通道检查（需 DEPLOY_GH_TOKEN；svc upgrade (SV-4) 在役）
./bin/svc all upgrade --check
```

## 6 升级与回滚

### 6.1 升级

重复运行安装器（同参数或 `--upgrade`）即原地升级：重渲染产物、拉新镜像、重建容器；**三个外部固定名卷不动，数据与 TS 节点身份全保留**。`svc upgrade`（SV-4 标记通道）绿=升级+L1，红=自动回滚；`--check` 需备份仓凭证。套件形态等价：重跑 §2.2 标准命令选 `[U]升级`，非交互显式 `--upgrade`。

### 6.2 回滚

```bash
# 套件镜像形态：docker run ... deploy-suite:kit --scheme magpie-gw --rollback
./common/deploy/install.sh --scheme magpie-gw --rollback   # 或 ./bin/svc all rollback
```

取最近快照（`installer-snapshots/<时间戳>/`：镜像 digest + env 哈希）回锚重建，回滚后自动 L1。

### 6.3 拆除与数据边界

```bash
./bin/svc all undeploy --yes    # down --volumes；外部固定名卷不删除，重部署自动复用
# 彻底清除（完全重置 R2/R3 口径，慎用）：
docker compose down --volumes --remove-orphans
docker volume rm magpie-gw_magpie-gw-ts-state magpie-gw_magpie-gw-data magpie-gw_magpie-gw-config
# 并在 TS 管理台移除 magpie-gw 节点、清理部署目录
```

## 7 故障排查

| 现象 | 处置 |
|---|---|
| 两容器有 unhealthy | `docker compose ps` → `docker logs <容器> --tail 100`；对照部署方案 §7 表 |
| `refused … not on the allow list` | compose 网段钉扎被改；恢复 `172.28.16.0/24` 或并入 `172.16/12` |
| `/v1` 全 401 | `.env` caller key 与容器 `MAGPIE_MAGPIE_GATEWAY_KEY` 不同值；重跑安装器同步 |
| 面板 502/000 | magpie 未 healthy 或 `proxies.yaml` 上游错（`magpie:3425/3430`） |
| TS 节点离线/重名 | authkey 失效或旧节点残留；TS 管理台清理后重部署 |
| TS serve 证书告警 | serve 证书 90 天 + gw-certgen 轮换为周巡批次（GW-6 遗留） |
| 备份/升级 --check 失败 | 设 `DEPLOY_GH_TOKEN`（优先级 GH_TOKEN > GITHUB_TOKEN > 配置内 token） |
| verify.sh 报缺 config.yaml | `tools/ops/fetch-config.sh` 拉取或手工落位（待办批次） |

深度案例见 `docs/问题/`；跨栈消费待实勘项见总览 <待实勘> 表。

## 修订历史

| 日期 | 版本 | 说明 |
|---|---|---|
| 2026-12-10 | v1.0 | 初版（旧三容器形态） |
| 2026-12-15 | v2.0 | v22 网关化改版（v22-draft，目标态） |
| 2026-12-15 | v2.1 | 目录迁移至 docs/使用手册/（v22 整改） |
| 2026-12-16 | v2.3 | T-S4 套件镜像形态：§2.2 安装命令改五方案共用套件镜像 `deploy-suite:kit` 标准调用（契约 §1 逐字；旧 `magpie-gw-deploy-kit` 遗留批次用法段删除），补 /work 强制挂载、HOST_WORK 三级探测（零传参）、端口占用检测（占用重问/`--force-port`）、ts_token 挂载与部署报告自动生成行为说明（契约 §2 锚点）；问卷 AUTHKEY 项注明可从 ts_token 文件取值；§2.4 补部署报告自动生成（ins_write_report 已实装）；§3.2/§6 补套件等价命令与 env 注入仅高级用途注 |
| 2026-12-16 | v2.2 | 按 GW-6 真机切换后现役形态全量重写：两容器栈（gateway 复用 devbox-gw 镜像 + magpie expose-only 3425/3430）、宿主 8443、TS 节点 magpie-gw、外部固定名三卷持久特性；问卷与 questions.yaml schema v1 逐字对齐；§5 增 24 规范 v1.1.0 svc 章（服务清单/常用动作/退出码/selftest）；hub 消费关系（devbox-dsh/mcp-gw）标注 <待实勘②>；kit 遗留批次与 verify.sh config.yaml 依赖如实标注；移除旧三容器 caddy 内容与 v22-draft 头注 |
