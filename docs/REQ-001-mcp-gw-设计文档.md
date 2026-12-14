# REQ-001 · mcp-gw 方案设计文档

| 条目 | 内容 |
|---|---|
| 文档编号 | REQ-001 |
| 对应方案 | mcp-gw（`solutions/mcp-gw/`） |
| 版本 | v1.0 |
| 日期 | 2026-12-14 |
| 状态 | 定稿（设计基线） |
| 编制 | zeek.zhao |
| 文档性质 | 方案独立设计文档（全局需求序号视角，规划层） |

> 本文档是全局需求序号体系下 mcp-gw 方案的独立设计文档：固化方案定位、边界、方案间关系与接口契约，与方案内文档族（`solutions/mcp-gw/docs/01-方案总览.md`、`docs/03-验证记录.md`、`README.md`）互补、引用不重复。勘查事实以 `file:line` 取证（除特别注明外，行号相对 `solutions/mcp-gw/` 内对应文件；跨仓引用标注完整路径）。设计性内容（边界界定、调用矩阵、需求映射）以需求方 2026-12-14 拍板口径为准，并与现状不自相矛盾。本文档不承担代码实现与测试执行；**本轮仅完成勘查与撰写，未执行测试、未部署、未变更任何配置**，执行类事项一律标注状态（待执行/已执行，属勘查记录的注明出处时点）。全文真实密钥零出现，凭证仅以字段名与登记册引用表达。

---

## 1 范围

### 1.1 本文档规定 mcp-gw 方案的以下内容

a) 方案定位与边界（第 4 章）；
b) 架构与组件（第 5 章，勘查实况）；
c) 与其他方案的关系及调用矩阵（第 6 章）；
d) 部署与一键部署能力（第 7 章）；
e) 接口契约（第 8 章）；
f) 全局需求序号映射（第 9 章）；
g) 测试与验证口径（第 10 章）；
h) 工程遗留问题（第 11 章）。

### 1.2 适用对象

mcp-gw 方案的维护者、演进与整改排期（T-02/T-19 等任务域）、跨方案协同评审（magpie-gw、devbox 族方案）。

### 1.3 不包含的内容

代码实现、测试执行记录、真实凭证与凭证值（见 `docs/19-Key统一管理规范.md`）；公网入口能力设计（见 4.3 边界界定）。

---

## 2 规范性引用文件

下列文件中的条款通过本文件的引用而成为本文档的条款。凡是不注日期的引用文件，其最新版本（含全部的修改单）适用于本文档。

| 引用文件 | 性质 | 本文用途 |
|---|---|---|
| `AGENTS.md`（仓库根） | 入库规范 | 全局工作规范、仓库地图、硬性约束 |
| `docs/01-镜像管理规范.md` | 入库 | 镜像 tag 通道现状与改造走向（§5.5、§11） |
| `docs/10-CI流水线设计.md`（含 `docs/10.4-各workflow改造清单.md`） | 入库 | CI 门禁现状与 W7 改造设计 C-701~C-705（§10.4、§11） |
| `docs/13-基础库共享.md` | 入库 | backup-lib/config-lib 副本收敛走向（§5.2、§11） |
| `docs/14-重复代码清理方案.md` | 入库 | mcp-suite 退役、副本清理、D6 解除跟踪（§6.4、§11） |
| `docs/15-通用一键还原设计规范.md` | 入库 | 统一还原管线与 L1~L4 等级（§7.3） |
| `docs/16-代码解决方案设计规范.md` | 入库 | 方案目录规范、G 清单（§9、§11） |
| `docs/18-devbox-stack移除方案.md` | 入库 | 部署壳薄壳化走向、W7 名册（§5、§11） |
| `docs/19-Key统一管理规范.md` | 入库 | 凭证登记与轮换口径（§6.5、§11，本文不载其值） |
| `config/images-registry.yaml` | 入库 | 镜像登记册（mcp-gw 条目 :193-207） |
| `docs/tasks/T-19-rectify-magpie-mcpgw.md` | 入库 | G 清单整改任务域（§9.2） |
| `solutions/mcp-gw/README.md`、`solutions/mcp-gw/docs/01-方案总览.md`、`solutions/mcp-gw/docs/03-验证记录.md` | 入库 | 方案内事实来源（架构、验证记录） |
| `.github/workflows/mcp-gw-build.yml` | 入库 | CI 现状（§10.4） |

---

## 3 术语和定义

| 术语 | 定义 |
|---|---|
| mcp-gw | 本方案：局域网 MCP 统一网关。单容器、唯一暴露端口（Caddy :8888），承载多个 MCP 服务站点并经 supergateway 以 streamableHttp 对外提供 |
| MCP 消费方 | 通过 MCP 协议（streamableHttp）调用 mcp-gw 路由的客户端。本方案界定的消费方仅两类：局域网内的 magpie（经 mcp-hub/MCP 配置消费）与 DSH（MCP 客户端直连） |
| 四站 | mcp-gw 当前承载的四个 MCP 服务站点：Gerrit、Atlassian（Jira/Confluence）、GitHub、Jenkins（README.md:1-5） |
| supergateway | stdio→streamableHttp 协议桥（runtime 层 `npm -g supergateway`，Dockerfile:27-42）；每个 MCP 实例经一个 supergateway 进程暴露容器内回环端口 |
| 配置唯一输入 | `mcp-gw.yaml`（schema 3.0）：容器启动全量初始化的唯一事实源（README.md:5；`docs/01:25-28`） |
| 四件套 | 配置治理四工具：render（渲染）、init（初始化/迁移）、validate（校验）、verify（验证），即 `tools/render-config.py`、`tools/init-config.py`、`tools/validate-config.sh`、`tools/verify.py` |
| launcher | 站点适配器（`sites/<svc>/launcher.*`）：读取实例配置合成上游服务端所需启动参数，按需 stdio 拉起上游 MCP 进程 |
| 一键部署 | `deploy-up.sh` 四阶段部署外壳：配置→安装→启动→测试（README.md:22-24） |
| 备份仓快照 | 经 `make-backup.sh` 推送至 `<owner>/backup` 仓 `mcp-gw/` 目录的配置快照（`<prefix>-<host>-<stamp>.yaml`） |
| 数据继承 | 从旧 mcp-suite（schema 2.0）快照迁移生成 v3 配置：`init-config.py --from-legacy` |
| 全局需求序号（REQ-xxx） | 2026-12-14 新增的全局需求编号体系：REQ-001 mcp-gw / REQ-002 magpie-gw / REQ-003 devbox-ssh / REQ-004 devbox-dsh / REQ-005 devbox-ts（预留，见第 9 章） |

其余术语沿用 `AGENTS.md` §7 及 `docs/01-方案总览.md` §3。

---

## 4 方案定位与边界

### 4.1 需求方口径（2026-12-14 拍板，照录）

> **起一个 MCP 服务，暴露一个端口给局域网内的 magpie 或 DSH 使用；承载 magpie/DSH 上没有的定制化 MCP 服务，并提供一键部署功能。**

### 4.2 定位解读（与现状逐条对齐）

| 口径要点 | 现状对应（勘查实况） |
|---|---|
| 「一个 MCP 服务、暴露一个端口」 | 单容器唯一暴露面：`ports: "${MCP_GW_LISTEN:?}:8888"`（docker-compose.yml:10）+ `EXPOSE 8888`（Dockerfile:118）；四站服务端口仅容器内回环、无宿主映射、无卷挂载（docs/01:47-53） |
| 「局域网内的 magpie 或 DSH 使用」 | 消费面为局域网 MCP 客户端（第 6 章）；网关路由层无鉴权，安全边界为局域网暴露面最小化（docs/01 §4；`docs/19-Key`:141-142） |
| 「承载 magpie/DSH 上没有的定制化 MCP 服务」 | 首批定制化 MCP 服务集即四站（Gerrit/Atlassian/GitHub/Jenkins，README.md:1-5）；新增定制服务沿「sites/ launcher + 路由渲染」链扩展（5.4、8.2，演进方向） |
| 「提供一键部署功能」 | `deploy-up.sh` 四阶段外壳（README.md:22-24；deploy-up.sh:5-14），第 7 章 |

### 4.3 边界界定（设计性内容，需求方拍板）

a) mcp-gw **只服务局域网 MCP 消费方**；**不做公网入口**——公网入口归 magpie-gw / devbox-ts 域（magpie-gw 为 Tailscale+Magpie+Caddy 三容器栈并承载 Tailscale 域名多路径入口，`docs/16` §1.1 与 `solutions/magpie-gw/docs/过程记录.md:34`；devbox-ts 为 Tailscale sidecar 方案，`docs/16` §1.1）。

b) 现状与本边界一致：Caddy 仅监听 8888 单端口、tls internal 自签、无公网证书与 Tailscale 组件（render-config.py:129-130；docs/01:14-23）。

c) 演进约束：mcp-gw 不得自行引入公网入口能力；如需跨网访问，由消费侧（magpie-gw / devbox-ts 域）承载入口，mcp-gw 保持局域网服务面（§8.5）。

### 4.4 不做清单

身份网关与多租户管理、公网 TLS 终结与域名运营、非 MCP 的通用流量代理、计费配额。

---

## 5 架构与组件（勘查实况）

### 5.1 总体形态

```
宿主 :8888 (${MCP_GW_LISTEN})
   │  唯一暴露面
   ▼
mcp-gw 容器（USER 10001）
   Caddy :8888（tls internal，可配 http）
   ├─ /healthz                → 200 "ok"（render-config.py:136）
   ├─ /mcp/<route>(/*)        → rewrite * /mcp → reverse_proxy 127.0.0.1:<port>（:113-115）
   └─ 其余路径                 → 404 "mcp-gw: unknown route"（:137）
        │
        ▼
   supergateway（--outputTransport streamableHttp，容器内回环 :9101 起）
        │  stdio（MCP_SUITE_CONFIG 注入实例配置，:100-111）
        ▼
   站点 MCP 进程 ×4（gerrit venv / atlassian venv / github 二进制 / jenkins npm）
   supervisord（nodaemon）：caddy + [program:mcp-<svc>-<inst>] ×N（supervisord.conf:1-7）
```

容器**无状态**：所有运行面由启动时全量初始化（渲染→supervisord）生成，重建即全量重初始化；数据面在备份仓快照（README.md:5；docs/01:47-53）。渲染产物落在 `/run/mcp-gw/rendered/{caddy,supervisor,instances}`（entrypoint.sh:36）。

### 5.2 组件清单

| 组件 | 位置 | 职责 | 关键证据 |
|---|---|---|---|
| 容器主入口 | `entrypoint.sh` | 配置定位（挂载文件→备份仓拉取）→validate→render→`exec supervisord -n` | :6-10（YAML_FILE 默认 /run/config/mcp-gw.yaml）；:15-27（无挂载走备份仓通道；无配置 FATAL exit 2）；:31,:36,:40 |
| Caddy | base 层（Dockerfile:12-24） | 唯一暴露面：路由/健康检查/404 | render-config.py:112-137 |
| supervisord | base 层 | 进程编排：caddy + 每实例一个 program | tools/supervisord.conf:6-7（include /run/mcp-gw/rendered/supervisor/conf.d/*.conf） |
| render（四件套之一） | `tools/render-config.py` | mcp-gw.yaml → Caddyfile + 实例配置（instances/<svc>-<inst>/mcp.config.json，chmod 600）+ supervisor conf.d | :49-142；LAUNCHERS 注册表 :17-22 |
| init（四件套之一） | `tools/init-config.py`（`.sh` 薄壳） | 交互式生成 / --from-legacy 迁移 / --from-backup 拉取迁移；生成后自动 validate | :5-11；:94-139（交互）；:142-189（迁移） |
| validate（四件套之一） | `tools/validate-config.sh` | schema 3.0 门禁：白名单/端口路由全局唯一/transport/占位符指纹/凭证字段必填 | :19-107；FAIL 列表 exit 1（:112-116） |
| verify（四件套之一） | `tools/verify.py`（`.sh` 薄壳，容器内 `verify` 命令 Dockerfile:109） | 测试引擎：内置 /healthz 自检 + 每实例 http/mcp 探针；FAIL>0 exit 1 | verify.py:5-11,:120-123,:177-207 |
| 备份链 | `tools/fetch-config.sh`、`tools/make-backup.sh`、`tools/fetch-legacy.sh` | 备份仓快照拉取/推送；旧 mcp-suite 快照拉取 | fetch-config.sh:35-49；make-backup.sh:13-39（分支显式 main :38-39）；fetch-legacy.sh:13,:25-28 |
| tools/lib | `tools/lib/backup-lib.sh`、`tools/lib/config-lib.sh` | 备份仓公共函数库（bk_push_file 原子提交 :53-64；token 四级链 :14-22）；**均为副本**（正源与收敛走向见 §11 LE-04/LE-05） | backup-lib.sh:1-12（自称 magpie-gw 公共库副本）；docs/13:169；docs/14:64,:69 |
| sites/ launchers | `sites/github/launcher.mjs`、`sites/gerrit/launcher.py` | 实例配置→上游进程启动参数；stdout 只留 MCP 协议、诊断写 stderr 且不得含令牌明文；占位/空值拒绝启动 | launcher.mjs:1-17；launcher.py:1-25 |
| 部署外壳 | `deploy-up.sh` + `docker-compose.yml` | 一键部署四阶段；容器编排 | 第 7 章；compose :5-21 |

### 5.3 四站服务与版本锁定（勘查实况）

| 站点 | 服务端 | 版本锁定 | 运行形态 | 证据（Dockerfile） |
|---|---|---|---|---|
| Gerrit | gerrit-mcp-server | `==1.0.8` + `mcp==1.30.0` | python venv + launcher.py（合成上游 `--config` 嵌套 JSON） | :45-57；launcher.py:1-25 |
| Atlassian | mcp-atlassian | `==0.23.1` | python venv + launcher.py | :60-71 |
| GitHub | github-mcp-server（官方） | `v2.1.0` + checksums SHA256 校验 | 官方二进制 + launcher.mjs（env 适配 GITHUB_PERSONAL_ACCESS_TOKEN/GITHUB_HOST） | :74-88（校验 :83）；launcher.mjs:1-17 |
| Jenkins | jenkins-mcp-server | `@1.0.3`（`--omit=dev`） | npm 全局 + launcher.mjs | :91-100 |

> 说明：任务来源口径曾记「github/deepwiki 等」，**实勘无 deepwiki 站点**，四站以上表为准（README.md:1-5；docs/01:14-23）。

### 5.4 配置流与渲染链

`mcp-gw.yaml`（schema 3.0，唯一输入）→ `render-config.py` → 三类产物：Caddyfile（路由/tls/healthz）、`instances/<svc>-<inst>/mcp.config.json`（实例凭证与契约，chmod 600，:94-97）、supervisor conf.d（caddy + mcp-<svc>-<inst>）。launcher 契约：实例配置经环境变量 `MCP_SUITE_CONFIG`（沿用旧资产 env 名，:100-111 注释；docs/03 部署链修复项）注入 launcher。schema 关键约束：`meta.schema_version` 恒 "3.0"；`config.listen` 与 compose `${MCP_GW_LISTEN}` 联动；`tests` 内嵌于 service/instance、不设顶层（v3 与 2.0 差异）；transport 白名单 `streamable-http/sse/ws/stdio`，默认 streamable-http 映射 streamableHttp（:24-25）；`port`/`route` 全局唯一（validate-config.sh:83-95）；占位符指纹：字符串值以 `<` 开头即 FAIL（:38-39，骨架预期形态）。默认路由命名 `/mcp/<name>` 或 `/mcp/<name>-<inst>`（init-config.py:70-71）；endpoint 端口默认自 9101 递增（:108,:123）。

### 5.5 镜像分层链（实况）

- 构建形态：**单文件多阶段直构**（base→runtime→gerrit/atlassian/github/jenkins→final，Dockerfile:12-120）；`:2` 声明不依赖任何旧镜像——**镜像自治**，不依赖任何其他方案的镜像产物；registry 登记为直构单镜像、无 layers.yaml（`config/images-registry.yaml`:206）。
- 登记册条目：`ghcr.io/<owner>/mcp-gw`，produced_by `.github/workflows/mcp-gw-build.yml`，来源 `solutions/mcp-gw/`（`config/images-registry.yaml`:193-207）。
- 与分层构建引擎（`common/layered-image-build/`）的关系：**是否接入待确认**（`docs/01:181` §13-K5、:352 E6；docs/10.5 关联登记）——本方案现状不接入，接入与否不影响第 6 章「镜像自治」结论。
- tag 通道现状：`final-<UTC 时间>`（CI 产）与本地构建 tag 并存；正式通道改造走向见 docs/01:199-225 与 docs/10.4 C-703（§11 LE-08）。

### 5.6 待勘查项

| 编号 | 事项 | 说明 |
|---|---|---|
| TBD-1 | magpie 侧对 mcp-gw 路由的登记配置面 | mcp-hub→mcp-gw 的上游注册属部署侧配置，仓内未见（§6.6）；以 magpie-gw 部署宿主配置为准 |
| TBD-2 | DSH 直连的客户端配置面 | 存于 DSH 运行环境，不入仓 |
| TBD-3 | 分层构建引擎接入确认 | docs/01 §13-K5/E6 待需求方排期确认 |

---

## 6 方案间关系

### 6.1 关系总述

在全局需求序号体系下，REQ-001（mcp-gw）处于「局域网 MCP 服务承载层」：向上被局域网 MCP 消费方调用，向下直连各上游平台（上游凭据由实例配置注入）；**无上游方案镜像依赖**（§5.5），与 mcp-suite 为功能承接关系（§6.4）。

### 6.2 被依赖方（谁消费 mcp-gw）

| 消费方 | 消费方式 | 依据 |
|---|---|---|
| 局域网 magpie | 经其 mcp-hub / MCP 配置汇聚 mcp-gw 路由（需求方拍板口径） | magpie-gw 栈内 mcp-hub 端点形态可参照 `solutions/magpie-gw/deploy-kit/installer/install.sh:168,:371`（id: mcp-hub，Bearer 网关 Key）；**mcp-hub→mcp-gw 的具体登记配置不入仓，待勘查（TBD-1）** |
| 局域网 DSH | MCP 客户端直连 `https://<宿主IP>:8888/mcp/<route>`（需求方拍板口径） | DSH 运行环境配置，不入仓（TBD-2） |

### 6.3 依赖方（mcp-gw 依赖谁）

**无上游方案依赖，镜像自治**：Dockerfile:2 完全构建（Ubuntu 24.04 base，不引用任何方案镜像）；`config/images-registry.yaml`:206 登记无 layers.yaml。对上游平台（Gerrit/Atlassian Cloud/GitHub/Jenkins）为运行时网络依赖，非方案依赖。文档与工程规范依赖（AGENTS.md、docs/16、docs/15）不构成运行时依赖。

### 6.4 与退役方案 mcp-suite 的关系

功能承接：mcp-gw 为 mcp-suite（schema 2.0）的 schema v3.0 演进替代（docs/14:18）；退役走向为删除 `solutions/mcp-suite/` 整目录（docs/14:118-119 §6.2，T-02 域，待执行）。部署面已衔接：deploy-up.sh ②阶段自动下线旧 mcp-suite 容器与卷（deploy-up.sh:79-84），可 `--skip-legacy-off` 跳过；数据继承经 `--init-from-legacy`（§7.2）。registry 中两方案条目并存（`config/images-registry.yaml`:193-207 与 :210-228），mcp-suite 条目随退役处置（T-02/T-05 联动）。

### 6.5 调用矩阵

| # | 调用方 | 被调方 | 协议 | 端口 | 凭证 |
|---|---|---|---|---|---|
| 1 | 局域网 magpie（mcp-hub 汇聚） | mcp-gw Caddy | HTTPS streamableHttp（可配 http） | 宿主 8888（`${MCP_GW_LISTEN}` 映射） | 网关路由层无鉴权（局域网信任边界，docs/01 §4；`docs/19-Key`:141-142） |
| 2 | 局域网 DSH（MCP 客户端） | mcp-gw Caddy | HTTPS streamableHttp | 宿主 8888 | 同上（无网关鉴权） |
| 3 | mcp-gw supergateway | 站点 MCP 进程（stdio 桥） | stdio（桥接为容器内 streamableHttp 回环端口 9101 起） | 容器内 | 上游凭证经实例配置文件注入（MCP_GW_CONFIG_FILE 挂载，compose :12；launcher 契约） |
| 4 | mcp-gw | Gerrit 上游 | HTTPS（Gerrit API） | 仓内未登记，随 `base_url` 配置 | username + http_password（validate-config.sh:99-101） |
| 5 | mcp-gw | Atlassian Cloud | HTTPS（Jira/Confluence REST） | 同上 | email + pat（+confluence pat 可选）（:102-104） |
| 6 | mcp-gw | GitHub API | HTTPS | 同上 | pat（launcher 改写 api.github.com，launcher.mjs） |
| 7 | mcp-gw | Jenkins 上游 | HTTPS | 同上 | username + api_token（:105-107） |
| 8 | deploy-up / init / fetch（备份通道） | 备份仓 `<owner>/backup`（GitHub） | HTTPS api.github.com | 443 | 备份仓 token 四级链：GH_TOKEN>GITHUB_TOKEN>cfg_get deploy.gh_token>BK_TOKEN_FILE（backup-lib.sh:14-22；`docs/19-Key`:170） |
| 9 | deploy-up | GHCR（镜像拉取） | HTTPS | 443 | 镜像公开或宿主已登录；CI 推送凭据走 secrets 不入仓（mcp-gw-build.yml 注释） |

> 矩阵中「凭证」列均为字段名/通道名引用，值见 `docs/19-Key统一管理规范.md` 登记 #8/#9（本文不载值）。

### 6.6 待勘查

TBD-1（mcp-hub→mcp-gw 登记配置）、TBD-2（DSH 直连配置面）见 §5.6；二者为部署侧配置，不影响本章关系界定。

---

## 7 部署与一键部署能力

### 7.1 一键部署入口：`deploy-up.sh`（四阶段）

| 阶段 | 行为 | 证据 |
|---|---|---|
| ① 配置 | 三通道择一：`--init-from-legacy`（init-config.sh --from-backup → 生成 deploy/mcp-gw.yaml）；`--from-backup`（fetch-config.sh 拉最新快照 → validate → 询问使用）；本地探测 `deploy/mcp-gw.yaml`（validate → 询问使用；不过可强制或退出并提示三通道） | deploy-up.sh:40-67 |
| ② 安装 | 下线旧 mcp-suite 容器与卷（`--skip-legacy-off` 可跳过）；镜像解析 config.image > `MCP_GW_IMAGE` > 默认 `ghcr.io/<owner>/mcp-gw:final`；inspect/pull；compose config --quiet 校验 | :69-98 |
| ③ 启动 | `compose up -d`，等 healthy（30 次 × 5s） | :100-109 |
| ④ 测试 | `docker exec mcp-gw verify /run/config/mcp-gw.yaml` 全绿方判定部署完成；失败 exit 1；成功提示推快照 | :111-118 |

参数：`--yes` 免交互；token 取 `GH_TOKEN>GITHUB_TOKEN>MCP_GW_TOKEN_FILE`（:26-28）。

### 7.2 配置初始化与数据继承（`init-config.py` 三模式）

- **交互式**：逐项采集 host/ip/listen（默认 8888）/scheme（默认 https）/image/备份三元组（默认 `<owner>/backup`、`mcp-gw`、`MCPGW`）→ 逐服务逐实例；endpoint 端口自 9101 递增，路由默认 `/mcp/<name>`（或 `-<inst>`），并自动生成默认探针 `tests=[{type:mcp,path:<route>,op:initialize}]`（initialize 为版本无关功能探针；GET 对 streamableHttp 返回 405 且随版本漂移，:74-76）；产物 `deploy/mcp-gw.yaml`，生成后自动 validate。
- **`--from-legacy`**：旧 schema 2.0 快照 → v3 迁移（instances dict/list 双形态兼容；端口全局递增不保真，route/transport 保真；服务级 tests 置空、实例级补 initialize 探针）。
- **`--from-backup`**：fetch-legacy.sh 拉备份仓 `mcp/` 目录 RSZ-* 最新旧快照 → 走迁移（:210-215）。

容器侧等效通道：无挂载配置时主入口按 `MCP_GW_MODE=legacy` 或备份仓模式自动拉取（entrypoint.sh:15-27）。

### 7.3 还原能力与 docs/15 衔接

- 现状链路（勘查实况）：`deploy-up.sh --from-backup` = 备份仓拉快照（fetch-config.sh）→ validate → 询问使用 → 重建容器 → verify 全绿，语义上等价 docs/15 L2/L3「重建级」还原；`init-config.sh --from-backup`（含旧 schema→v3 迁移）为 docs/15 L4「迁移级」的已有雏形（docs/15:78）。
- 按统一还原规范，方案仍缺统一入口 `tools/restore.sh`（L1~L4 契约），现状链路不得充数（docs/15:82-85）——**统一还原入口待执行**（§11 LE-09）。
- 衔接原则：mcp-gw 适配 restore.sh 契约时沿用既有四件套与备份链，不重复实现第二套拉取/校验逻辑。

### 7.4 升级与快照运维

升级 = 改 `config.image`（或 `MCP_GW_IMAGE`）→ `deploy-up.sh` 重建（容器无状态，重建即全量重初始化）；例行快照 = `tools/make-backup.sh`（validate 通过才推送；快照名 `<prefix>-<host>-<YYYYMMDD-HHMM>.yaml`；分支显式 main）。健康探测 = 容器内 `verify`（全量）或 `--probe-file`（单探针）。

---

## 8 接口契约

### 8.1 端口与暴露面

唯一对外端口：宿主 `${MCP_GW_LISTEN}` → 容器 8888（docker-compose.yml:10；EXPOSE 8888，Dockerfile:118）。scheme 默认 https（tls internal 自签，可配 http；render-config.py:129-130）。四站端口（9101 起）仅容器内回环。

### 8.2 MCP 路由表（现状基线 + 扩展规则）

| 路由 | 站点/实例 | 容器内端口 | transport | 模板出处 |
|---|---|---|---|---|
| `/mcp/gerrit` | gerrit / main | 9101 | streamable-http→streamableHttp | config/mcp-gw.example.yaml:41 |
| `/mcp/atlassian` | atlassian / main | 9102 | 同上 | :58 |
| `/mcp/github` | github / main | 9103 | 同上 | :72 |
| `/mcp/jenkins-site-a` | jenkins / site-a | 9104 | 同上 | :87 |

路由为全局唯一可配置项（validate-config.sh:83-89）；上表为模板默认，实部署以 `deploy/mcp-gw.yaml` 渲染结果为准。扩展规则（设计性，沿现状机制）：新增定制化 MCP 服务 = 在 `render-config.py` LAUNCHERS 注册表登记 launcher + 配置 `services.<svc>.instances[]` + validate/渲染自动生成路由，网关侧无代码改动（render-config.py:17-22）。超文本转义说明：路径前缀由 Caddy `rewrite * /mcp` 剥除后转交 supergateway（supergateway 端点固定挂 `/mcp`，:113-115 注释）。

### 8.3 健康检查

`GET /healthz` → 200 "ok"（render-config.py:136）；compose healthcheck `curl -skf https://127.0.0.1:8888/healthz || curl -sf http://...`，interval 30s / timeout 5s / retries 5 / start_period 40s（docker-compose.yml:16-21）；verify 全量模式内置 gateway/healthz 记录（verify.py:120-123）。

### 8.4 verify 验证模式

- 全量：`verify /run/config/mcp-gw.yaml` → 内置 /healthz 自检 + 按 `services.*.instances[*].tests` 与服务级 `tests`（tag `<svc>.tests[i]@<iid>`）逐探针执行；汇总 PASS/FAIL，FAIL>0 exit 1（verify.py:177-207）。
- 单探针：`--probe-file <JSON>`（跳过内置自检，:120-123）。
- 探针类型：http（GET + expect_status/expect_contains）；mcp（streamableHttp JSON-RPC：initialize → `Mcp-Session-Id` → tools_list / tools_call；initialize error 判 FAIL 防假绿，docs/03 部署链修复项）。
- 判绿口径：部署完成以 verify 全绿为唯一判据（deploy-up.sh:113-117）。

### 8.5 鉴权与安全边界

网关路由层**无鉴权**（现状，`docs/19-Key`:141-142；docs/19 基本澄清）；安全边界 = 局域网暴露面最小化（单端口）+ 上游凭证仅注入容器内实例（MCP_GW_CONFIG_FILE:ro 挂载，tmpfs 渲染进程退出即消失）。该形态与 §4.3 边界（只做局域网面）一致；**如未来出现公网化诉求，前置条件为补网关门禁并另行重大变更评审**（§11 LE-16 备案）。

---

## 9 与需求序号映射

### 9.1 全局需求序号总表

| 需求序号 | 方案 | 定位 | 设计文档 | 状态 |
|---|---|---|---|---|
| REQ-001 | mcp-gw | 局域网 MCP 统一网关（四站承载 + 一键部署） | **本文档**（`docs/REQ-001-mcp-gw-设计文档.md`） | 设计定稿（v1.0） |
| REQ-002 | magpie-gw | Magpie 独立纯网关（Tailscale+Magpie+Caddy，含公网/跨网入口域） | 预留 | 待立项撰写 |
| REQ-003 | devbox-ssh | SSH 基座镜像 + 部署编排面 | 预留 | 待立项撰写 |
| REQ-004 | devbox-dsh | DSH 应用层（FROM devbox-ssh:ssh） | 预留 | 待立项撰写 |
| REQ-005 | devbox-ts | Tailscale sidecar | 预留 | 待立项撰写 |

> REQ-002~REQ-005 为 2026-12-14 本轮新增的全局序号预留；对应方案的独立设计文档立项后顺延补齐，编号一经分配不复用。

### 9.2 与 docs/16 G 清单整改的关系

`docs/16` §10 G 清单中涉及 mcp-gw 的整改项（G-18 缺 `docs/04-变更记录.md`、G-19 tools 未三分区）**统一归 T-19 任务域执行**（`docs/tasks/T-19-rectify-magpie-mcpgw.md`，状态 pending，未开始）；本文仅引用登记（§11 LE-01/LE-02），不重复列执行步骤，也不因本文撰写而视为整改已完成。

### 9.3 与方案内文档的关系

`solutions/mcp-gw/docs/01-方案总览.md` 为方案层总览（架构与安全边界细则），`docs/03-验证记录.md` 为执行记录；本文为全局序号视角的设计文档（定位/边界/方案间关系/遗留收敛），事实引用自前二者，重复内容以出处为准。

---

## 10 测试与验证

### 10.1 测试入口

`tests/run-tests.sh`（AGENTS「测试随方案目录」约束）：py_compile 四件套 Python 件 + `bats tests/config-gov.bats`；纯本地、不触网、不依赖容器（run-tests.sh:1-17）。

### 10.2 用例矩阵（config-gov.bats，11 用例）

| 分组 | 数量 | 覆盖 | 证据 |
|---|---|---|---|
| b1 渲染 | 3 | fixture→实例目录/handle 路由/program/supergateway --stdio/config.json；实例配置含凭证且 JSON 可解析；https tls internal | config-gov.bats:23-40 |
| b2 校验 | 3 | 占位符拦截 exit 1；真实形态 PASS；双实例同 port 拦截 | :43-68 |
| b3 迁移 | 1 | 2.0→v3：schema 3.0、port 重分配 9101、route/transport 保真、tests 非空 | :71-80 |
| b4 备份 | 1 | bk_pick_latest 快照排序取最新 | :83-87 |
| b5 verify | 2 | http 探针 200→PASS；expect 不符→FAIL exit 1 | :90-107 |
| b6 语法 | 1 | bash -n 入口与外壳 | :110-115 |

### 10.3 执行结论（引自 `solutions/mcp-gw/docs/03-验证记录.md`，本文不重复执行）

V1 bats 11/11（2026-12-13）；V2 渲染冒烟 4 实例 4 路由 PASS；V3 占位拦截 7 项 FAIL 预期；V4 数据继承 4 站 5 路由凭证完整 PASS；V5 备份仓读取 PASS；V7 部署四阶段全绿（mcp-gw:local-12131233 healthy，verify PASS=6 FAIL=0，四站 mcp initialize 返回合法 serverInfo）；V8 备份链回环（commit 3fbfbd5，拉回一致）。**V6（CI 构建）待回填**：以 run 49070676731（57b437b）为准（docs/03:49）。注意：docs/03 §1 状态列与末尾回填段存在时点差（V7/V8 表列滞后），以回填段为准（§11 LE-14）。

### 10.4 CI 门禁（引用 docs/10.4，不重复设计）

现状门禁 = `mcp-gw-build.yml` build→test 两 job（build 推 `final-<ts>`；test 安装 bats@1.11.0 跑 run-tests.sh，日志 artifact 14 天，:59-65）。改造设计 C-701~C-705（触发白名单/消除先推后测/tag 正式通道 stable+stable-<yyyymmdd>/concurrency/缓存与产物规范化）全部**待执行**，见 `docs/10.4-各workflow改造清单.md` §10 W7；对应总表 AN-01/AN-02（docs/10:266-267）。

### 10.5 本文档声明

本轮撰写仅完成勘查（§附录 A 取证清单），**未执行任何测试、构建、部署**；上表执行结论均为引用 docs/03 的历史记录，非本轮动作。

---

## 11 工程遗留问题

以下条目汇总自 docs/14/16/18 相关登记与本文档勘查发现；「域」指处置归属任务域。**全部条目处置动作均为待执行或待确认，本文档撰写不改变其状态。**

| 编号 | 来源 | 事项 | 证据 | 处置域/走向 | 状态 |
|---|---|---|---|---|---|
| LE-01 | docs/16 G-18 | 方案 docs 缺 `04-变更记录.md` | docs/16:312 | T-19 新建回溯 | 待执行 |
| LE-02 | docs/16 G-19 | tools 未按 runtime/ops/build 三分区 | docs/16:313 | T-19（与 T-12 tools/lib 删除同批协调） | 待执行 |
| LE-03 | docs/14 D1 | mcp-suite 与 mcp-gw 七对工具重复，suite 整目录待删 | docs/14:98,:118-119 | T-02 退役（deploy-up 已含下线逻辑 :79-84） | 待执行 |
| LE-04 | docs/14 D2 / docs/13 | `tools/lib/backup-lib.sh` 为副本（与正源仅 2 行差异：BK_TOKEN_FILE 默认路径），4 消费点待改候选链直连后删副本 | docs/14:64；docs/13:169 | 基础库收敛批次二 | 待执行 |
| LE-05 | docs/14 D3 | `tools/lib/config-lib.sh` 为 magpie-gw 旧版副本（正源已含 v20-P4.2k 修复） | docs/14:69 | 正源替换后删副本 | 待执行 |
| LE-06 | docs/14 D6 | `tools/__pycache__/` 6 个 .pyc 误入库未解除跟踪（本文勘查核实仍被跟踪） | docs/14:87,:126-128 | git rm -r --cached | 待执行 |
| LE-07 | docs/10 AN-01 | W7 push 触发 `branches:["**"]` 全分支即构建推 GHCR | docs/10:266；mcp-gw-build.yml:8-10 | C-701 白名单 | 待执行 |
| LE-08 | docs/10 AN-02 / docs/01 L1 | 先推后测（红镜像入库）+ tag 无通道/无保留/分支污染 | docs/10:267；docs/01:225,:333 | C-702/C-703 | 待执行 |
| LE-09 | docs/15 | 统一还原入口 `tools/restore.sh` 未建（现状 --from-backup 链路不得充数；L4 迁移雏形已有） | docs/15:75-78,:82-85,:89-100 | 按统一还原契约实现 | 待执行 |
| LE-10 | docs/19 登记#8 | 遗留 gw-state 凭证集（迁移自 magpie deploy-state 兼容字段，config-lib.sh:170）仅供存量渲染，去留待确认 | `docs/19-Key`:122,:353 | 需求方确认退役时间点后注销 | 待确认 |
| LE-11 | docs/19 登记#9 | MCP 上游实例凭证轮换周期（建议 ≤180 天）未正式补充 | `docs/19-Key`:123,:258 | 登记册补全 | 待补充 |
| LE-12 | 本文勘查发现 | docs/19:335 与 docs/16:96 记拦截规则为「方案内 .gitignore」，实况为根 `.gitignore:93`（`git check-ignore -v` 证实；方案目录内无 .gitignore 文件）——机制在位，出处记载勘误待回写 | 根 .gitignore:93 | 随 docs/19/docs/16 升版勘误 | 待执行 |
| LE-13 | 本文勘查发现 | AGENTS.md §2.1 仍存「mcp-suite 七层链见 solutions/mcp-suite/docs/01」旧引用；AN-11 名册滞后经 2026-12-14 T-07 名册补登（现含 mcp-gw-build）后实质闭合，docs/10:276 与 docs/18:276 的滞后表述待回填 | AGENTS.md §2.1；docs/14:137 | T-02/T-07 联动 | 待执行 |
| LE-14 | 本文勘查发现 | docs/03 §1 状态列与末尾回填段时点差（V6 run 49070676731 回填待执行） | docs/03:49 | 随 CI 绿 run 回填 | 待执行 |
| LE-15 | 本文勘查发现 | verify 的 mcp initialize 探针 protocolVersion 硬编码 "2024-11-05"（verify.py:82）——MCP 协议版本演进时探针需跟进（低危备忘） | verify.py:82-84 | 随上游协议升级同步 | 备忘 |
| LE-16 | 本文勘查发现 | 网关路由层无鉴权为设计边界（局域网信任）；公网化前置条件=补网关门禁并走重大变更 | docs/01 §4；`docs/19-Key`:141-142 | 与 §4.3 边界绑定 | 边界约束 |
| LE-17 | docs/01 §13-K5/E6 | mcp-gw 是否接入分层构建引擎待确认（现状直构无 layers.yaml） | docs/01:181,:352；registry:206 | 需求方排期确认 | 待确认 |

---

## 附录 A 勘查取证清单

### A.1 取证范围（本轮勘查，2026-12-14）

方案内：`README.md`、`docs/01-方案总览.md`、`docs/03-验证记录.md`、`Dockerfile`、`docker-compose.yml`、`entrypoint.sh`、`tools/`（render/init/validate/verify 四件套、fetch-config/make-backup/fetch-legacy 备份链、lib/backup-lib、lib/config-lib、supervisord.conf）、`sites/`（github/gerrit launcher）、`config/mcp-gw.example.yaml`、`tests/`（run-tests.sh、config-gov.bats、fixtures）、`deploy-up.sh`、`deploy/`（git ls-files 仅 .gitkeep）。

跨仓引用：`.github/workflows/mcp-gw-build.yml`、根 `.gitignore`、`config/images-registry.yaml`、`docs/01/10/10.4/13/14/15/16/18`、`docs/19-Key`、`docs/tasks/T-19-rectify-magpie-mcpgw.md`、`AGENTS.md`、magpie-gw 侧消费证据（install.sh、过程记录）。

### A.2 mcp-gw 提交链（git log 摘录）

a7432b6（v3 全案落地）→ 7c24dba（docs v1.0）→ 57b437b（部署链修复七项）→ a993683（make-backup 分支显式 main）→ e9696e2（CI ghcr 登录修正 + docs/03 回填）→ 138bc73（ROOT 注入 bats 兼容）→ 1fdd51d（用例 7 端口语义断言对齐）。勘查时点分支：`feat/devbox-stack-removal`。

### A.3 证据约定

本文 `file:line` 引用为勘查时点快照；后续演进以对应文件现行版本为准。凡标注「待勘查（TBD-x）」「待执行」「待确认」者均为开放事项，本文不预设结论。

---

## 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：固化 mcp-gw 方案定位与边界（局域网面，公网入口归 magpie-gw/devbox-ts 域）、勘查实况架构与组件、方案间调用矩阵、一键部署与还原衔接、接口契约、REQ-001~005 序号映射、测试与 CI 门禁口径、工程遗留问题 LE-01~LE-17。 |
