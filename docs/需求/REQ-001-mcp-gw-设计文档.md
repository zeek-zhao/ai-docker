# REQ-001 · mcp-gw 方案设计文档
> v23 路径注记（2026-12-15）：本件为历史勘查/登记文档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）；未改写的简写引用以行文语境为准。


| 条目 | 内容 |
|---|---|
| 文档编号 | REQ-001 |
| 对应方案 | mcp-gw（`solutions/mcp-gw/`） |
| 版本 | v1.2 |
| 日期 | 2026-12-14 |
| 状态 | 定稿（设计基线；v1.1 起按拆分规范只承载设计内容；v1.2 新增规范符合性章，对齐 docs/20 统一设计规范） |
| 编制 | zeek.zhao |
| 文档性质 | 方案独立设计文档（全局需求序号视角，规划层） |
| 姊妹篇 | `docs/GAP/GAP-001-mcp-gw-差距与待办.md`（工程差距、遗留问题、待勘查与弥补待办） |

> 本文档是全局需求序号体系下 mcp-gw 方案的独立设计文档：按需求方 2026-12-14 拍板的文档拆分规范，本文档**只承载设计内容**，六要素齐备（原始需求、实现方式、架构设计、测试方法、部署方式、备份方式）；工程现状与设计的差距、遗留问题、待勘查事项全部迁至姊妹篇 `docs/GAP/GAP-001-mcp-gw-差距与待办.md`（第 12 章一行引用），两文档交叉引用、不重复承载。勘查事实以 `file:line` 取证（除特别注明外，行号相对 `solutions/mcp-gw/` 内对应文件；跨仓引用标注完整路径）。设计性内容（边界界定、调用矩阵、需求映射）以需求方 2026-12-14 拍板口径为准，并与现状不自相矛盾。本文档不承担代码实现与测试执行；**本轮仅完成勘查与撰写，未执行测试、未部署、未变更任何配置**，执行类事项一律标注状态（待执行/已执行，属勘查记录的注明出处时点）。全文真实密钥零出现，凭证仅以字段名与登记册引用表达。

---

## 1 范围

### 1.1 本文档规定 mcp-gw 方案的以下内容（六要素）

a) 原始需求与方案边界（第 4 章，用户口径照录）；
b) 实现方式（第 5 章，勘查实况）；
c) 架构设计（第 6 章，勘查实况）；
d) 测试方法（第 7 章，勘查实况）；
e) 部署方式（第 8 章）；
f) 备份方式（第 9 章，勘查实况）；
g) 全局需求序号映射（第 10 章）。

工程差距、遗留问题与待勘查事项**不在本文档承载**，见 `docs/GAP/GAP-001-mcp-gw-差距与待办.md`（GAP-01~GAP-24；第 12 章引用）。

### 1.2 适用对象

mcp-gw 方案的维护者、演进与整改排期（T-02/T-16/T-19/T-20 等任务域）、跨方案协同评审（magpie-gw、devbox 族方案）。

### 1.3 不包含的内容

代码实现、测试执行记录、真实凭证与凭证值（见 `docs/规范/19-Key统一管理规范.md`）；公网入口能力设计（见 4.3 边界界定）；工程差距与遗留问题（见 `docs/GAP/GAP-001-mcp-gw-差距与待办.md`）。

---

## 2 规范性引用文件

下列文件中的条款通过本文件的引用而成为本文档的条款。凡是不注日期的引用文件，其最新版本（含全部的修改单）适用于本文档。

| 引用文件 | 性质 | 本文用途 |
|---|---|---|
| `AGENTS.md`（仓库根） | 入库规范 | 全局工作规范、仓库地图、硬性约束 |
| `docs/GAP/GAP-001-mcp-gw-差距与待办.md` | 入库 | 姊妹篇：差距总表、遗留问题迁移、弥补路线（§5.4、§8.3、§9.3、§9.7、§12） |
| `docs/规范/01-镜像管理规范.md` | 入库 | 镜像 tag 通道现状与改造走向（§5.3、§9.3） |
| `docs/规范/10-CI流水线设计.md`（含 `docs/规范/10.4-各workflow改造清单.md`） | 入库 | CI 门禁现状与 W7 改造设计 C-701~C-705（§7.4） |
| `docs/规范/13-基础库共享.md` | 入库 | backup-lib/config-lib 副本收敛走向（§5.2） |
| `docs/规范/14-重复代码清理方案.md` | 入库 | mcp-suite 退役、副本清理、D6 解除跟踪（§6.4） |
| `docs/规范/15-通用一键还原设计规范.md` | 入库 | 统一还原管线、L1~L4 等级与 restore.sh 契约（§8.3、§9.5） |
| `docs/规范/16-代码解决方案设计规范.md` | 入库 | 方案目录规范、G 清单（§10） |
| `docs/规范/18-devbox-stack移除方案.md` | 入库 | 部署壳薄壳化走向、W7 名册（§6.4） |
| `docs/规范/19-Key统一管理规范.md` | 入库 | 凭证登记与轮换口径（§6.5、§9.6，本文不载其值） |
| `config/images-registry.yaml` | 入库 | 镜像登记册（mcp-gw 条目 :193-207） |
| `docs/tasks/T-19-rectify-magpie-mcpgw.md`、`docs/tasks/README.md` | 入库 | G 清单整改任务域与批次索引（§10.2；弥补路线见 GAP 文档 §4） |
| `solutions/mcp-gw/README.md`、`docs/方案/mcp-gw-01-方案.md`、`docs/方案/mcp-gw-03-验证记录.md` | 入库 | 方案内事实来源（架构、验证记录） |
| `.github/workflows/mcp-gw-build.yml` | 入库 | CI 现状（§7.4） |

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
| 备份仓快照 | 经 `tools/make-backup.sh` 推送至 `<owner>/backup` 仓 `mcp-gw/` 目录的配置快照（`<prefix>-<host>-<stamp>.yaml`） |
| 快照链 | 备份仓中同前缀快照按时间戳排序形成的配置版本序列（make-backup.sh:34-35；拉取取最新 bk_pick_latest，fetch-config.sh:43） |
| 数据继承 | 从旧 mcp-suite（schema 2.0）快照迁移生成 v3 配置：`init-config.py --from-legacy` |
| 还原等级（L1~L4） | `docs/规范/15-通用一键还原设计规范.md` §4 定义的统一还原等级：L1 重启服务容器 / L2 原位重建（保留数据卷）/ L3 全栈重建（删除数据卷，破坏性）/ L4 从备份仓全新重建（含 schema 迁移） |
| restore.sh 适配层 | 方案按 docs/15 §4.9 契约实现的统一还原入口 `tools/restore.sh`（--dry-run/--json/--yes、还原锁、pre-restore 备份、verify 未过回滚），退出码映射 docs/15 §4.3 |
| 全局需求序号（REQ-xxx） | 2026-12-14 新增的全局需求编号体系：REQ-001 mcp-gw / REQ-002 magpie-gw / REQ-003 devbox-ssh / REQ-004 devbox-dsh / REQ-005 devbox-gw（预留，见第 10 章） |

其余术语沿用 `AGENTS.md` §7 及 `docs/方案/mcp-gw-01-方案.md` §3。

---

## 4 原始需求与方案边界

### 4.1 需求方口径（2026-12-14 拍板，照录）

> **起一个 MCP 服务，暴露一个端口给局域网内的 magpie 或 DSH 使用；承载 magpie/DSH 上没有的定制化 MCP 服务，并提供一键部署功能。**

### 4.2 定位解读（与现状逐条对齐）

| 口径要点 | 现状对应（勘查实况） |
|---|---|
| 「一个 MCP 服务、暴露一个端口」 | 单容器唯一暴露面：`ports: "${MCP_GW_LISTEN:?}:8888"`（docker-compose.yml:10-11）+ `EXPOSE 8888`（Dockerfile:118）；四站服务端口仅容器内回环、无宿主映射、无卷挂载（docs/01:47-53） |
| 「局域网内的 magpie 或 DSH 使用」 | 消费面为局域网 MCP 客户端（第 6 章）；网关路由层无鉴权，安全边界为局域网暴露面最小化（docs/01 §4；`docs/规范/19-Key`:141-142） |
| 「承载 magpie/DSH 上没有的定制化 MCP 服务」 | 首批定制化 MCP 服务集即四站（Gerrit/Atlassian/GitHub/Jenkins，README.md:1-5）；新增定制服务沿「sites/ launcher + 路由渲染」链扩展（6.3、6.6，演进方向） |
| 「提供一键部署功能」 | `deploy-up.sh` 四阶段外壳（README.md:22-24；deploy-up.sh:5-14），第 8 章 |

### 4.3 边界界定（设计性内容，需求方拍板）

a) mcp-gw **只服务局域网 MCP 消费方**；**不做公网入口**——公网入口归 magpie-gw / devbox-gw 域（magpie-gw 为 Tailscale+Magpie+Caddy 三容器栈并承载 Tailscale 域名多路径入口，`docs/16` §1.1 与 `solutions/magpie-gw/docs/过程记录.md:34`；devbox-gw 为 Tailscale sidecar 方案，`docs/16` §1.1）。

b) 现状与本边界一致：Caddy 仅监听 8888 单端口、tls internal 自签、无公网证书与 Tailscale 组件（render-config.py:129-131；docs/01:14-23）。

c) 演进约束：mcp-gw 不得自行引入公网入口能力；如需跨网访问，由消费侧（magpie-gw / devbox-gw 域）承载入口，mcp-gw 保持局域网服务面（§6.6）。网关路由层无鉴权为该边界内的设计取舍，公网化前置条件（补网关门禁+重大变更评审）登记于 GAP-16（`docs/GAP/GAP-001-mcp-gw-差距与待办.md`）。

### 4.4 不做清单

身份网关与多租户管理、公网 TLS 终结与域名运营、非 MCP 的通用流量代理、计费配额。

---

## 5 实现方式

### 5.1 实现路径总述

mcp-gw 以「**配置唯一输入 + 全量重初始化 + 无状态容器**」为总实现路径，由六件机制构成：

1. **配置唯一输入**：`mcp-gw.yaml`（schema 3.0）是容器启动全量初始化的唯一事实源；渲染产物（Caddyfile/实例配置/supervisor conf.d）落在 `/run/mcp-gw/rendered/`（entrypoint.sh.sh:36）。
2. **配置治理四件套**：render（render-config.py）/init（init-config.py，三模式）/validate（validate-config.sh，schema 门禁）/verify（verify.py，探针引擎），见 §5.2。
3. **站点适配**：`sites/<svc>/launcher.*` 读取实例配置合成上游启动参数，经 supergateway（stdio→streamableHttp）暴露容器内回环端口；实例配置经 env `MCP_SUITE_CONFIG` 注入（render-config.py:100-111）。
4. **镜像直构**：单文件多阶段直构（Dockerfile:2 不依赖任何旧镜像），镜像自治（§5.3）。
5. **一键部署外壳**：`deploy-up.sh` 四阶段（配置→安装→启动→测试），第 8 章。
6. **备份链与还原适配层**：`tools/make-backup.sh`/`fetch-config.sh`/`fetch-legacy.sh` + `tools/lib/backup-lib.sh`（副本，收敛走向 GAP-04）；`tools/restore.sh` 为 docs/15 契约适配层（§8.3、§9.5）。凭证仅注入容器内实例（instances/*.json chmod 600，render-config.py:94-97）。

### 5.2 组件清单

| 组件 | 位置 | 职责 | 关键证据 |
|---|---|---|---|
| 容器主入口 | `entrypoint.sh.sh` | 配置定位（挂载文件→备份仓拉取）→validate→render→`exec supervisord -n` | :6-10（YAML_FILE 默认 /run/config/mcp-gw.yaml）；:15-27（无挂载走备份仓通道；无配置 FATAL exit 2）；:31,:36,:40 |
| Caddy | base 层（Dockerfile:12-24） | 唯一暴露面：路由/健康检查/404 | render-config.py:112-139 |
| supervisord | base 层 | 进程编排：caddy + 每实例一个 program | tools/supervisord.conf:6-7（include /run/mcp-gw/rendered/supervisor/conf.d/*.conf） |
| render（四件套之一） | `tools/render-config.py` | mcp-gw.yaml → Caddyfile + 实例配置（instances/<svc>-<inst>/mcp.config.json，chmod 600）+ supervisor conf.d | :49-140；LAUNCHERS 注册表 :17-22 |
| init（四件套之一） | `tools/init-config.py`（`.sh` 薄壳） | 交互式生成 / --from-legacy 迁移 / --from-backup 拉取迁移；生成后自动 validate | :5-11；:94-139（交互）；:142-189（迁移）；:210-216（backup 模式调 fetch-legacy + migrate） |
| validate（四件套之一） | `tools/validate-config.sh` | schema 3.0 门禁：白名单/端口路由全局唯一/transport/占位符指纹/凭证字段必填 | :19-107；凭证字段必填 :99-107；FAIL 列表 exit 1（:112-116） |
| verify（四件套之一） | `tools/verify.py`（`.sh` 薄壳，容器内 `verify` 命令 Dockerfile:109） | 测试引擎：内置 /healthz 自检 + 每实例 http/mcp 探针；FAIL>0 exit 1 | verify.py:5-11,:120-125,:177-207 |
| 备份链 | `tools/fetch-config.sh`、`tools/make-backup.sh`、`tools/fetch-legacy.sh` | 备份仓快照拉取/推送；旧 mcp-suite 快照拉取 | fetch-config.sh:35-49；make-backup.sh:13-40（分支显式 main :38-39）；fetch-legacy.sh:13,:24-28 |
| 备份公共库 | `tools/lib/backup-lib.sh` | 备份仓公共函数库（bk_push_file 原子提交 :53-64；token 五级链 :14-23）；**为副本**（正源 `common/backup-lib.sh`，收敛走向 GAP-04） | backup-lib.sh:1-12（自称 magpie-gw 公共库副本）；docs/13:169；docs/14:99 |
| 还原适配层 | `tools/restore.sh` | docs/15 §4 契约：L1~L4、--dry-run/--json/--yes/--config、flock 还原锁、pre-restore 备份、verify 未过回滚 | restore.sh:1-38（用法/退出码/幂等/注入 seam）；tests/restore.bats（8 离线用例，验收 GAP-21） |
| tools/lib（config） | `tools/lib/config-lib.sh` | 配置读取公共库；**为 magpie-gw 旧版副本**（缺 v20-P4.2k 修复，收敛走向 GAP-05） | docs/14:100 |
| sites/ launchers | `sites/github/launcher.mjs`、`sites/gerrit/launcher.py` | 实例配置→上游进程启动参数；stdout 只留 MCP 协议、诊断写 stderr 且不得含令牌明文；占位/空值拒绝启动 | launcher.mjs:1-17；launcher.py:1-25 |
| 部署外壳 | `deploy-up.sh` + `docker-compose.yml` | 一键部署四阶段；容器编排 | 第 8 章；compose :5-21 |

### 5.3 镜像分层链（实况）

- 构建形态：**单文件多阶段直构**（base→runtime→gerrit/atlassian/github/jenkins→final，Dockerfile:12-120）；`:2` 声明不依赖任何旧镜像——**镜像自治**，不依赖任何其他方案的镜像产物；registry 登记为直构单镜像、无 layers.yaml（`config/images-registry.yaml`:206）。
- 登记册条目：`ghcr.io/<owner>/mcp-gw`，produced_by `.github/workflows/mcp-gw-build.yml`，来源 `solutions/mcp-gw/`（`config/images-registry.yaml`:193-207）。
- 与分层构建引擎（`common/layered-image-build/`）的关系：**是否接入待确认**（`docs/01:181` §13-K5、:352 E6；docs/10.5 关联登记）——本方案现状不接入，接入与否不影响第 6 章「镜像自治」结论（GAP-17）。
- tag 通道现状：`final-<UTC 时间>`（CI 产）与本地构建 tag 并存；正式通道改造走向见 docs/01:199-225 与 docs/10.4 C-703（GAP-08）。

### 5.4 待勘查事项

原 v1.0 §5.6 待勘查项（TBD-1 mcp-hub→mcp-gw 登记配置面、TBD-2 DSH 直连客户端配置面、TBD-3 分层构建引擎接入确认）已迁至 `docs/GAP/GAP-001-mcp-gw-差距与待办.md`（TBD-1→GAP-18、TBD-2→GAP-19、TBD-3 并入 GAP-17）；本文档不再承载待勘查条目。

---

## 6 架构设计

### 6.1 总体形态

```
宿主 :8888 (${MCP_GW_LISTEN})
   │  唯一暴露面
   ▼
mcp-gw 容器（USER 10001）
   Caddy :8888（tls internal，可配 http）
   ├─ /healthz                → 200 "ok"（render-config.py:136）
   ├─ /mcp/<route>(/*)        → rewrite * /mcp → reverse_proxy 127.0.0.1:<port>（:113-118）
   └─ 其余路径                 → 404 "mcp-gw: unknown route"（:137）
        │
        ▼
   supergateway（--outputTransport streamableHttp，容器内回环 :9101 起）
        │  stdio（MCP_SUITE_CONFIG 注入实例配置，:100-111）
        ▼
   站点 MCP 进程 ×4（gerrit venv / atlassian venv / github 二进制 / jenkins npm）
   supervisord（nodaemon）：caddy + [program:mcp-<svc>-<inst>] ×N（supervisord.conf:1-7）
```

容器**无状态**：所有运行面由启动时全量初始化（渲染→supervisord）生成，重建即全量重初始化；数据面在备份仓快照（README.md:5；docs/01:47-53；备份方式见第 9 章）。

### 6.2 四站服务与版本锁定（勘查实况）

| 站点 | 服务端 | 版本锁定 | 运行形态 | 证据（Dockerfile） |
|---|---|---|---|---|
| Gerrit | gerrit-mcp-server | `==1.0.8` + `mcp==1.30.0` | python venv + launcher.py（合成上游 `--config` 嵌套 JSON） | :45-57；launcher.py:1-25 |
| Atlassian | mcp-atlassian | `==0.23.1` | python venv + launcher.py | :60-71 |
| GitHub | github-mcp-server（官方） | `v2.1.0` + checksums SHA256 校验 | 官方二进制 + launcher.mjs（env 适配 GITHUB_PERSONAL_ACCESS_TOKEN/GITHUB_HOST） | :74-88（校验 :83）；launcher.mjs:1-17 |
| Jenkins | jenkins-mcp-server | `@1.0.3`（`--omit=dev`） | npm 全局 + launcher.mjs | :91-100 |

> 说明：任务来源口径曾记「github/deepwiki 等」，**实勘无 deepwiki 站点**，四站以上表为准（README.md:1-5；docs/01:14-23）。

### 6.3 配置流与渲染链

`mcp-gw.yaml`（schema 3.0，唯一输入）→ `render-config.py` → 三类产物：Caddyfile（路由/tls/healthz）、`instances/<svc>-<inst>/mcp.config.json`（实例凭证与契约，chmod 600，:94-97）、supervisor conf.d（caddy + mcp-<svc>-<inst>）。launcher 契约：实例配置经环境变量 `MCP_SUITE_CONFIG`（沿用旧资产 env 名，:100-111 注释；docs/03 部署链修复项）注入 launcher。schema 关键约束：`meta.schema_version` 恒 "3.0"；`config.listen` 与 compose `${MCP_GW_LISTEN}` 联动；`tests` 内嵌于 service/instance、不设顶层（v3 与 2.0 差异）；transport 白名单 `streamable-http/sse/ws/stdio`，默认 streamable-http 映射 streamableHttp（:24-25）；`port`/`route` 全局唯一（validate-config.sh:83-95）；占位符指纹：字符串值以 `<` 开头即 FAIL（:38-39，骨架预期形态）。默认路由命名 `/mcp/<name>` 或 `/mcp/<name>-<inst>`（init-config.py:70-71）；endpoint 端口默认自 9101 递增（:108,:123）。

### 6.4 方案间关系

**关系总述**：在全局需求序号体系下，REQ-001（mcp-gw）处于「局域网 MCP 服务承载层」：向上被局域网 MCP 消费方调用，向下直连各上游平台（上游凭据由实例配置注入）；**无上游方案镜像依赖**（§5.3），与 mcp-suite 为功能承接关系（本节末）。

**被依赖方（谁消费 mcp-gw）**：

| 消费方 | 消费方式 | 依据 |
|---|---|---|
| 局域网 magpie | 经其 mcp-hub / MCP 配置汇聚 mcp-gw 路由（需求方拍板口径） | magpie-gw 栈内 mcp-hub 端点形态可参照 `solutions/magpie-gw/deploy-kit/installer/install.sh:168,:371`（id: mcp-hub，Bearer 网关 Key）；**mcp-hub→mcp-gw 的具体登记配置不入仓，待勘查（GAP-18）** |
| 局域网 DSH | MCP 客户端直连 `https://<宿主IP>:8888/mcp/<route>`（需求方拍板口径） | DSH 运行环境配置，不入仓（GAP-19） |

**依赖方（mcp-gw 依赖谁）**：无上游方案依赖，镜像自治（§5.3）。对上游平台（Gerrit/Atlassian Cloud/GitHub/Jenkins）为运行时网络依赖，非方案依赖。文档与工程规范依赖（AGENTS.md、docs/16、docs/15）不构成运行时依赖。

**与退役方案 mcp-suite 的关系**：功能承接——mcp-gw 为 mcp-suite（schema 2.0）的 schema v3.0 演进替代（docs/14:18）；退役走向为删除 `solutions/mcp-suite/` 整目录（docs/14 §6.2，T-02 域；已执行，2026-12-15 退役批，GAP-03 收口）。部署面已衔接：deploy-up.sh ②阶段自动下线旧 mcp-suite 容器与卷（deploy-up.sh:78-86），可 `--skip-legacy-off` 跳过；数据继承经 `--init-from-legacy`（§8.2）。registry 中 mcp-suite 条目已随退役删除（2026-12-15 退役批），现仅存 mcp-gw 条目（T-02/T-05 联动完成）。

### 6.5 调用矩阵

| # | 调用方 | 被调方 | 协议 | 端口 | 凭证 |
|---|---|---|---|---|---|
| 1 | 局域网 magpie（mcp-hub 汇聚） | mcp-gw Caddy | HTTPS streamableHttp（可配 http） | 宿主 8888（`${MCP_GW_LISTEN}` 映射） | 网关路由层无鉴权（局域网信任边界，docs/01 §4；`docs/规范/19-Key`:141-142） |
| 2 | 局域网 DSH（MCP 客户端） | mcp-gw Caddy | HTTPS streamableHttp | 宿主 8888 | 同上（无网关鉴权） |
| 3 | mcp-gw supergateway | 站点 MCP 进程（stdio 桥） | stdio（桥接为容器内 streamableHttp 回环端口 9101 起） | 容器内 | 上游凭证经实例配置文件注入（MCP_GW_CONFIG_FILE 挂载，compose :12-13；launcher 契约） |
| 4 | mcp-gw | Gerrit 上游 | HTTPS（Gerrit API） | 仓内未登记，随 `base_url` 配置 | username + http_password（validate-config.sh:100-101） |
| 5 | mcp-gw | Atlassian Cloud | HTTPS（Jira/Confluence REST） | 同上 | email + pat（+confluence pat 可选）（:102-104） |
| 6 | mcp-gw | GitHub API | HTTPS | 同上 | pat（launcher 改写 api.github.com，launcher.mjs） |
| 7 | mcp-gw | Jenkins 上游 | HTTPS | 同上 | username + api_token（:105-107） |
| 8 | deploy-up / init / fetch / restore（备份通道） | 备份仓 `<owner>/backup`（GitHub） | HTTPS api.github.com | 443 | 备份仓 token 五级链：GH_TOKEN>GITHUB_TOKEN>cfg_get deploy.gh_token>deploy/gw-deploy.env>BK_TOKEN_FILE（backup-lib.sh:14-23；`docs/规范/19-Key`:170） |
| 9 | deploy-up | GHCR（镜像拉取） | HTTPS | 443 | 镜像公开或宿主已登录；CI 推送凭据走 secrets 不入仓（mcp-gw-build.yml 注释） |

> 矩阵中「凭证」列均为字段名/通道名引用，值见 `docs/规范/19-Key统一管理规范.md` 登记 #8/#9（本文不载值）。原 v1.0 §6.6「待勘查」（mcp-hub 登记、DSH 直连配置面）迁 GAP-18/GAP-19。

### 6.6 接口契约

**端口与暴露面**：唯一对外端口：宿主 `${MCP_GW_LISTEN}` → 容器 8888（docker-compose.yml:10-11；EXPOSE 8888，Dockerfile:118）。scheme 默认 https（tls internal 自签，可配 http；render-config.py:129-131）。四站端口（9101 起）仅容器内回环。

**MCP 路由表（现状基线 + 扩展规则）**：

| 路由 | 站点/实例 | 容器内端口 | transport | 模板出处 |
|---|---|---|---|---|
| `/mcp/gerrit` | gerrit / main | 9101 | streamable-http→streamableHttp | config/mcp-gw.example.yaml:41 |
| `/mcp/atlassian` | atlassian / main | 9102 | 同上 | :58 |
| `/mcp/github` | github / main | 9103 | 同上 | :72 |
| `/mcp/jenkins-site-a` | jenkins / site-a | 9104 | 同上 | :87 |

路由为全局唯一可配置项（validate-config.sh:83-89）；上表为模板默认，实部署以 `deploy/mcp-gw.yaml` 渲染结果为准。扩展规则（设计性，沿现状机制）：新增定制化 MCP 服务 = 在 `render-config.py` LAUNCHERS 注册表登记 launcher + 配置 `services.<svc>.instances[]` + validate/渲染自动生成路由，网关侧无代码改动（render-config.py:17-22）。超文本转义说明：路径前缀由 Caddy `rewrite * /mcp` 剥除后转交 supergateway（supergateway 端点固定挂 `/mcp`，:113-118 注释）。

**健康检查**：`GET /healthz` → 200 "ok"（render-config.py:136）；compose healthcheck `curl -skf https://127.0.0.1:8888/healthz || curl -sf http://...`，interval 30s / timeout 5s / retries 5 / start_period 40s（docker-compose.yml:15-21）；verify 全量模式内置 gateway/healthz 记录（verify.py:120-125）。

**verify 验证模式**：

- 全量：`verify /run/config/mcp-gw.yaml` → 内置 /healthz 自检 + 按 `services.*.instances[*].tests` 与服务级 `tests`（tag `<svc>.tests[i]@<iid>`）逐探针执行；汇总 PASS/FAIL，FAIL>0 exit 1（verify.py:177-207）。
- 单探针：`--probe-file <JSON>`（跳过内置自检，:120-125）。
- 探针类型：http（GET + expect_status/expect_contains）；mcp（streamableHttp JSON-RPC：initialize → `Mcp-Session-Id` → tools_list / tools_call；initialize error 判 FAIL 防假绿，docs/03 部署链修复项；protocolVersion 硬编码备忘见 GAP-15）。
- 判绿口径：部署完成以 verify 全绿为唯一判据（deploy-up.sh:113-117）。

**鉴权与安全边界**：网关路由层**无鉴权**（现状，`docs/规范/19-Key`:141-142；docs/19 基本澄清）；安全边界 = 局域网暴露面最小化（单端口）+ 上游凭证仅注入容器内实例（MCP_GW_CONFIG_FILE:ro 挂载，tmpfs 渲染进程退出即消失）。该形态与 §4.3 边界（只做局域网面）一致；**如未来出现公网化诉求，前置条件为补网关门禁并另行重大变更评审**（GAP-16 备案）。

---

## 7 测试方法

### 7.1 测试入口与用例集（勘查实况）

- **`tests/run-tests.sh`**（AGENTS「测试随方案目录」约束；run-tests.sh:1-17）：`python3 -m py_compile` 三件 Python（render/init/verify，:13-14）+ `bats tests/config-gov.bats`（:16）；纯本地、不触网、不依赖容器。ROOT/FIX 由入口注入（:9-11，bats 1.2.1/1.11 版本无关兜底）。
- **`tests/restore.bats`**（restore.bats:1-5 独立入口）：`tools/restore.sh` 验收用例（docs/15 §4.10 必测面）——8 个离线用例（--dry-run 零变更/非法等级 exit 1/非交互 L3 exit 64/来源链全落空 exit 2/并发锁 exit 6/--json schema/幂等/落位配置过 validate）+ 3 个在役验证用例（skip 待容器在役环境，:106-115）。**未接入 run-tests.sh 与 CI test job**，还原验收不受 CI 门禁保护（GAP-20）。
- **`tests/fixtures/`**：config-gov 与 restore 用例夹具（restore-config.yaml、restore-json-check.py 为工作区未收口物，GAP-21）。

### 7.2 用例矩阵（config-gov.bats，11 用例）

| 分组 | 数量 | 覆盖 | 证据 |
|---|---|---|---|
| b1 渲染 | 3 | fixture→实例目录/handle 路由/program/supergateway --stdio/config.json；实例配置含凭证且 JSON 可解析；https tls internal | config-gov.bats:23-40 |
| b2 校验 | 3 | 占位符拦截 exit 1；真实形态 PASS；双实例同 port 拦截 | :43-68 |
| b3 迁移 | 1 | 2.0→v3：schema 3.0、port 重分配 9101、route/transport 保真、tests 非空 | :71-80 |
| b4 备份 | 1 | bk_pick_latest 快照排序取最新 | :83-87 |
| b5 verify | 2 | http 探针 200→PASS；expect 不符→FAIL exit 1 | :90-107 |
| b6 语法 | 1 | bash -n 入口与外壳 | :110-115 |

### 7.3 执行结论（引自 `docs/方案/mcp-gw-03-验证记录.md`，本文不重复执行）

V1 bats 11/11（2026-12-13）；V2 渲染冒烟 4 实例 4 路由 PASS；V3 占位拦截 7 项 FAIL 预期；V4 数据继承 4 站 5 路由凭证完整 PASS；V5 备份仓读取 PASS；V7 部署四阶段全绿（mcp-gw:local-12131233 healthy，verify PASS=6 FAIL=0，四站 mcp initialize 返回合法 serverInfo）；V8 备份链回环（commit 3fbfbd5，拉回一致）。**V6（CI 构建）待回填**：以 run 49070676731（57b437b）为准（docs/03:15,:36,:49）。注意：docs/03 §1 状态列（V6~V9 待执行）与末尾回填段存在时点差，以回填段为准（GAP-14）。

### 7.4 CI 门禁（勘查实况）

- workflow `.github/workflows/mcp-gw-build.yml`：push 触发 `branches: ["**"]` + paths `solutions/mcp-gw/**` 与工作流自身（:8-10，全分支即构建推 GHCR——白名单改造 C-701 待执行，GAP-07）；concurrency 按 ref 分组、不取消进行中（:13-15）。
- **build job**：产 `final-<UTC 时间戳>` tag（:30-31）→ ghcr login-action v3（:33-37）→ build-push `push: true`（:39-43）——**先推后测**（test 后置，红镜像已入库，C-702 待执行，GAP-08）。
- **test job**（`needs: build`，:45-47）：安装 bats@1.11.0（:52-53）→ 跑 `tests/run-tests.sh` 并 tee 日志（:55-58）→ 日志 artifact 14 天、成功也留档（:59-65）→ 门禁 `! grep -q "not ok"`（:66-67）→ **镜像冒烟**：拉取 build 产物镜像，跑 render-config.py（example 渲染冒烟）与 `verify.py --help`（:69-75）。
- 改造设计 C-701~C-705（触发白名单/消除先推后测/tag 正式通道 stable+stable-<yyyymmdd>/concurrency/缓存与产物规范化）全部**待执行**，见 `docs/规范/10.4-各workflow改造清单.md` §10 W7；对应总表 AN-01/AN-02（docs/10:266-267）→ GAP-07/GAP-08。

### 7.5 本文档声明

本文档（含 v1.0/v1.1 两轮）仅完成勘查（§附录 A 取证清单），**未执行任何测试、构建、部署**；上节执行结论均为引用 docs/03 的历史记录，非撰写动作。

---

## 8 部署方式

### 8.1 一键部署入口：`deploy-up.sh`（四阶段）

| 阶段 | 行为 | 证据 |
|---|---|---|
| ① 配置 | 三通道择一：`--init-from-legacy`（init-config.sh --from-backup → 生成 deploy/mcp-gw.yaml）；`--from-backup`（fetch-config.sh 拉最新快照 → validate → 询问使用）；本地探测 `deploy/mcp-gw.yaml`（validate → 询问使用；不过可强制或退出并提示三通道） | deploy-up.sh:40-67 |
| ② 安装 | 下线旧 mcp-suite 容器与卷（`--skip-legacy-off` 可跳过，:78-86）；镜像解析 config.image > `MCP_GW_IMAGE` > 默认 `ghcr.io/<owner>/mcp-gw:final`（:75）；inspect/pull；compose config --quiet 校验（:93-94） | :76-98 |
| ③ 启动 | `compose up -d`，等 healthy（30 次 × 5s） | :100-109 |
| ④ 测试 | `docker exec mcp-gw verify /run/config/mcp-gw.yaml` 全绿方判定部署完成；失败 exit 1；成功提示推快照（make-backup.sh） | :111-118 |

参数：`--yes` 免交互；token 取 `GH_TOKEN>GITHUB_TOKEN>MCP_GW_TOKEN_FILE`（:26-28）。

### 8.2 配置初始化与数据继承（`init-config.py` 三模式）

- **交互式**：逐项采集 host/ip/listen（默认 8888）/scheme（默认 https）/image/备份三元组（默认 `<owner>/backup`、`mcp-gw`、`MCPGW`）→ 逐服务逐实例；endpoint 端口自 9101 递增，路由默认 `/mcp/<name>`（或 `-<inst>`），并自动生成默认探针 `tests=[{type:mcp,path:<route>,op:initialize}]`（initialize 为版本无关功能探针；GET 对 streamableHttp 返回 405 且随版本漂移，:74-76）；产物 `deploy/mcp-gw.yaml`，生成后自动 validate。
- **`--from-legacy`**：旧 schema 2.0 快照 → v3 迁移（instances dict/list 双形态兼容；端口全局递增不保真，route/transport 保真；服务级 tests 置空、实例级补 initialize 探针）。
- **`--from-backup`**：fetch-legacy.sh 拉备份仓 `mcp/` 目录 RSZ-* 最新旧快照 → 走迁移（init-config.py:210-216）。

容器侧等效通道：无挂载配置时主入口按 `MCP_GW_MODE=legacy` 或备份仓模式自动拉取（entrypoint.sh.sh:15-27）。

### 8.3 还原能力与 docs/15 衔接

- 统一还原入口 **`tools/restore.sh` 已落地并入库**（commit 24a0088，2026-12-14；v1.0 时为待执行项，GAP-09 记录其演进）：按 docs/15 §4.9 契约实现 L1~L4（§3 术语）、`--dry-run`（零变更预检）/`--json`（restore-report/1 报告）/`--yes`（L3/L4 非交互必需）、退出码 0/1/2/3/4/5/6/64/130（docs/15 §4.3）、flock 还原锁、还原前 pre-restore 备份（out/pre-restore-<ts>.yaml）、verify 未过自动回滚（restore.sh:1-38）。
- 现状链路与契约的对应（勘查实况）：`deploy-up.sh --from-backup` = 备份仓拉快照→validate→重建容器→verify 全绿，语义等价 docs/15 L2/L3「重建级」；`init-config.sh --from-backup`（含旧 schema→v3 迁移）为 L4「迁移级」（docs/15:78,:243-245）。
- 验收闭环待执行：T-16 验收标准逐项回填（dry-run 零变更留痕、退出码对照、docs/15 §4.9 mcp-gw 行状态回填）与 restore.bats 门禁接入（GAP-20/GAP-21，归属 T-16）。
- 衔接原则：mcp-gw 适配 restore.sh 契约时沿用既有四件套与备份链，不重复实现第二套拉取/校验逻辑（docs/15:65,:82-85）。

### 8.4 升级与快照运维

升级 = 改 `config.image`（或 `MCP_GW_IMAGE`）→ `deploy-up.sh` 重建（容器无状态，重建即全量重初始化）；例行快照 = `tools/make-backup.sh`（部署④阶段全绿后提示，deploy-up.sh:113-117；详见第 9 章）。健康探测 = 容器内 `verify`（全量）或 `--probe-file`（单探针）。

---

## 9 备份方式

### 9.1 备份对象与快照链

备份对象 = **配置唯一输入 `mcp-gw.yaml`**（容器无状态、重建即全量重初始化，§6.1；运行面不落盘、无容器内持久数据需备份）。快照链形态：`<prefix>-<host>-<YYYYMMDD-HHMM>.yaml`（make-backup.sh:34-35），host 取 yaml `meta.host`；同前缀快照按时间戳构成版本序列，恢复取最新（bk_pick_latest，fetch-config.sh:43）。

### 9.2 备份仓与三元组

备份仓 = GitHub `<owner>/backup` 仓。仓/目录/前缀三元组**优先读 yaml `config.backup.*`（单一来源）**，回落 env `BACKUP_REPO/BACKUP_DIR/BACKUP_PREFIX`，默认 `<owner>/backup`、`mcp-gw`、`MCPGW`（fetch-config.sh:26-37；make-backup.sh:21-33）。写入经 GitHub Git Data API（blob→tree→commit→ref 原子提交，不动仓内其他文件；backup-lib.sh:53-64）。旧 mcp-suite 数据继承快照在同仓 `mcp/` 目录、`RSZ-*` 前缀（fetch-legacy.sh:24-25）。

### 9.3 推送链（备份写入）

`tools/make-backup.sh`：① 校验——validate-config.sh 通过才推送，未过拒绝（:18-19）；② 命名——`<prefix>-<host>-<stamp>.yaml`（:34-35）；③ 推送——`bk_push_file` 分支**显式 main**（:38-39；空分支串曾致 branches API 404→curl -f 静默→JSONDecodeError，V8 修复项，docs/03 回填段）。触发时机 = 部署④阶段 verify 全绿后提示（deploy-up.sh:113-117）或手动执行；**现状无无人值守定时快照、无快照保留期/清理机制**（bk_push_file 仅同 sha 覆盖探测）——待需求方拍板，登记 GAP-22。

### 9.4 拉取链（备份读出）

- `tools/fetch-config.sh`（部署通道 B）：bk_list_dir 列目录 → bk_pick_latest 按前缀取最新 → bk_download_file 下载 → chmod 600 → **使用前须 validate-config.sh 校验通过**（:40-49）；支持 `--yaml/--out/--host/--file`（--file 为本地文件通道，:20-22）。产物默认 `deploy/config-from-backup.yaml`。
- `tools/fetch-legacy.sh`：拉 `mcp/` 目录 `RSZ-*` 最新旧快照至 `deploy/.legacy-snapshot.yaml`（:13,:26-28），供 `init-config.py --from-backup` 迁移为 v3（init-config.py:210-216）。
- 容器启动备份通道：容器无挂载配置时主入口自动按备份仓模式拉取（entrypoint.sh.sh:15-27；无配置 FATAL exit 2）。

### 9.5 还原链

统一还原入口 `tools/restore.sh` L1~L4（契约与现状对应见 §8.3）；其中 **L4 = 从备份仓全新重建**（fetch-config/init --from-backup 全量拉取 + schema 迁移 + 重建 + verify 全绿判据），与 §9.4 拉取链共用同一备份通道，不重复实现第二套拉取/校验逻辑。还原执行前自动备份现配置（out/pre-restore-<ts>.yaml），verify 未过自动回滚（restore.sh:1-38）。

### 9.6 凭证链（零密钥）

备份仓 token 解析顺序：`GH_TOKEN` > `GITHUB_TOKEN` > `cfg_get deploy.gh_token`（yaml-only 唯一来源）> `deploy/gw-deploy.env` 内 GH_TOKEN 行 > `BK_TOKEN_FILE` 文件（backup-lib.sh:14-23；`docs/规范/19-Key`:170）；deploy-up 通道为 `GH_TOKEN>GITHUB_TOKEN>MCP_GW_TOKEN_FILE`（deploy-up.sh:26-28）。token 与真实配置不入仓：`solutions/mcp-gw/deploy/**` 由根 `.gitignore` 拦截（.gitignore:92-95；出处记载勘误见 GAP-12）。本文档不载任何密钥值。

### 9.7 保留策略与恢复演练

- 保留策略：现状快照链**无保留份数/周期约束与清理动作**，是否补齐（保留 N 份/周期裁剪）待需求方拍板（GAP-22）；拍板前不预设结论。
- 恢复演练（已实测，docs/03 回填段引用）：V8 备份链回环——make-backup 推送 `MCPGW-RSZ-ED-SVR146-20261213-1318.yaml`（备份仓 commit 3fbfbd5）→ fetch-config 拉回 → 服务集（atlassian/gerrit/github/jenkins）与探针数（5）一致。
- 无人值守定时快照机制：现状不存在（9.3），弥补动作随 GAP-22 一并拍板。

---

## 10 与需求序号映射

### 10.1 全局需求序号总表

| 需求序号 | 方案 | 定位 | 设计文档 | 状态 |
|---|---|---|---|---|
| REQ-001 | mcp-gw | 局域网 MCP 统一网关（四站承载 + 一键部署） | **本文档**（`docs/需求/REQ-001-mcp-gw-设计文档.md`，v1.1） | 设计定稿 |
| REQ-002 | magpie-gw | Magpie 独立纯网关（Tailscale+Magpie+Caddy，含公网/跨网入口域） | 预留 | 待立项撰写 |
| REQ-003 | devbox-ssh | SSH 基座镜像 + 部署编排面 | 预留 | 待立项撰写 |
| REQ-004 | devbox-dsh | DSH 应用层（FROM devbox-ssh:ssh） | 预留 | 待立项撰写 |
| REQ-005 | devbox-gw | Tailscale sidecar | 预留 | 待立项撰写 |

> REQ-002~REQ-005 为 2026-12-14 本轮新增的全局序号预留；对应方案的独立设计文档立项后顺延补齐，编号一经分配不复用。

### 10.2 与 docs/16 G 清单整改的关系

`docs/16` §10 G 清单中涉及 mcp-gw 的整改项（G-18 缺 `docs/方案/mcp-gw-04-变更记录.md`、G-19 tools 未三分区）**统一归 T-19 任务域执行**（`docs/tasks/T-19-rectify-magpie-mcpgw.md`，状态 pending，未开始）；差距登记与弥补动作见 GAP-01/GAP-02（`docs/GAP/GAP-001-mcp-gw-差距与待办.md`），本文仅引用登记，不重复列执行步骤，也不因本文撰写而视为整改已完成。

### 10.3 与方案内文档的关系

`docs/方案/mcp-gw-01-方案.md` 为方案层总览（架构与安全边界细则），`docs/方案/mcp-gw-03-验证记录.md` 为执行记录；本文为全局序号视角的设计文档（六要素设计），事实引用自前二者，重复内容以出处为准。

---

## 11 规范符合性

本章依据 `docs/规范/20-解决方案统一设计规范.md` v1.0 §5「符合性检查单」（六域 37 项）对本方案逐项判定，判定日期 2026-12-14。判定口径：**符合**＝查得实现证据（`file:line`）；**差距**＝现状与条款冲突（引 `docs/GAP/GAP-001-mcp-gw-差距与待办.md` 编号）；**待整改**＝无法判定或依赖未拍板事项（挂最近任务号或标注待评估）。真实密钥零出现，凭证仅以 docs/19 登记名指代。

### 11.1 镜像命名与 tag 通道

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 镜像名＝方案 ID（mcp-gw） | 符合 | 镜像名 mcp-gw（`.github/workflows/mcp-gw-build.yml:31,39-43`）；登记册 `config/images-registry.yaml:193-195` |
| kit 镜像＝<方案名>-kit | 符合 | 本方案无 kit 形态，不涉及 |
| 业务 tag 走 stable / stable-<yyyymmdd> 通道，禁 latest/时间戳/分支名 tag | 差距 | 现 final-<UTC> 时间戳 tag（`mcp-gw-build.yml:31`；`registry:203-206`）→ GAP-08 |
| PR 构建不推正式 tag | 符合 | 工作流无 PR 触发通道，PR 零推送（`mcp-gw-build.yml:8-10`） |
| 推送在测试之后（先测后推） | 差距 | build job push:true 先推、verify 后置（`mcp-gw-build.yml:39-47`）→ GAP-08 |
| GC 已挂接且参数与 registry 登记一致 | 差距 | 全文件无 GC 步；registry 记 gc=无（`registry:207`）→ GAP-23（本版新增） |

### 11.2 一键部署与还原

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 部署面单入口 deploy-up.sh（init→up→verify→backup 四阶段） | 符合 | `deploy-up.sh:40-118` 四阶段 |
| init 双模式（--backup-repo / --local） | 符合 | deploy-up 阶段① 配置定位（本地→备份仓 fetch-config 回退双源）＋`tools/fetch-config.sh` |
| restore.sh L1~L4 契约（--dry-run/--json/退出码/锁/回滚） | 符合 | `tools/restore.sh:6-38`（--dry-run/--json/锁/pre-restore/回滚全契约） |
| 配置来源链三层（显式 > 现配置 → 备份仓 → fresh） | 符合 | `restore.sh:13`（--config backup\|fresh\|<file>）、`:16` 来源链 |
| 备份 path 固定契约（<方案>/config.yaml） | 符合 | `fetch-config.sh:35` REPO 固定＋`make-backup.sh:39` |
| 方案文档族最小集＋验收闭环 | 差距 | 缺 docs/04（GAP-01，T-19）；T-16 验收闭环未启动（GAP-21） |

### 11.3 流水线

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 一目录一工作流，文件名 <方案ID>-build.yml | 符合 | `.github/workflows/mcp-gw-build.yml` |
| 触发白名单（branches 白名单＋paths 过滤） | 差距 | branches ["**"] 全放行（`mcp-gw-build.yml:8-10`）→ GAP-07 |
| 红不入库（测试先于 push，PR 构建零 registry 写） | 差距 | push:true 无条件（`:39-43`）→ GAP-08 |
| 正式通道仅 stable（registry ci_read 三读取点） | 差距 | final-<UTC> 非正式通道（`registry:203-206`）→ GAP-08 |
| buildx registry cache（layer-<层名>-<hash12>） | 差距 | 无 buildx cache；artifact 命名缺 run 编号且无 retention-days 显式例外（`:55-60`）→ GAP-24（本版新增） |
| bats 统一入口 tests/run-tests.sh | 符合 | `bash tests/run-tests.sh`（`:52-54`） |
| 构建统一走分层引擎 common/layered-image-build（不复制引擎） | 待整改 | 直构 multi-stage（`Dockerfile:2`，不依赖旧镜像）；是否接入引擎待需求方拍板 → GAP-17 |

### 11.4 基础库

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| tools 三分区 build/ops/runtime | 差距 | tools/ 平铺＋lib/ 副本（`solutions/mcp-gw/tools/` 实况）→ GAP-02（T-19） |
| 渲染/校验库唯一来源 common/config-lib.sh＋render-config.py | 差距 | 方案内 `tools/lib/config-lib.sh` 旧版副本并存 → GAP-05（T-12） |
| TS 宿主提取唯一 common/ts/extract-hosts.sh | 符合 | 本方案不涉及 TS 宿主提取 |
| 公共库引用候选链＋缺库 FATAL | 待整改 | tools/lib 内嵌直 source，无候选链＋FATAL → T-12 |
| 公共库唯一实现（方案内无副本） | 差距 | `tools/lib/{backup-lib,config-lib}.sh` 双副本 → GAP-04/GAP-05（T-12） |
| 公共库版本化（版本号＋变更记录） | 待整改 | common/ 版本化机制未建 → T-12 |

### 11.5 共享备份

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 统一备份仓 <owner>/backup 单仓分支分目录 | 符合 | `make-backup.sh:35`（REPO <owner>/backup）＋`fetch-legacy.sh:20`（mcp/ 目录） |
| 备份操作统一 bk_* 函数族 | 符合 | bk_* 经 `tools/lib/backup-lib.sh` 同源副本调用（副本分叉另记 GAP-04） |
| 备份内容校验（哈希/syntax） | 符合 | `validate-config.sh` 校验＋`make-backup.sh:76-78` 占位符检查 |
| 恢复定位 bk_pick_latest 单一 | 符合 | `tools/lib/backup-lib.sh:43` |
| 双库＝common/＋方案 lib/ 同源同目录 | 符合 | tools/lib/ 与 common/ 同源同目录（副本形态，收敛归 GAP-04） |
| 备份链文档化并纳入收敛清单 | 差距 | 保留策略/定时自动化缺位待拍板 → GAP-22 |

### 11.6 Key 管理

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 密钥登记 docs/19 §5（先登记后部署） | 符合 | `docs/19:122-123` 表行 #8/#9；`docs/19:170` |
| 密钥注入统一 manifest 渲染器＋credentials-lib/credentials.sh | 符合 | render tmpfs 注入通道（`docs/19:229`）＋render-config.py 唯一渲染器 |
| 仓库零真实密钥（.gitignore 拦截＋占位样例） | 符合 | 根 `.gitignore:92-95` deploy/** 拦截＋validate 占位符拦截 |
| 渲染产物 0600＋密钥零日志纪律 | 符合 | launcher stderr 纪律＋SERVICES.md 600（本文 §5.2；docs/19 §6.2 红线） |
| 运行时注入走 docs/19 §7 通道 | 符合 | docs/19 §7 通道表（`:220-230`） |
| 轮换流程 docs/19 §8（周期待批示） | 待整改 | 轮换周期待需求方批示（`docs/19:247`，T-20 域） |

### 11.7 小结

37 项判定：**符合 21 ／ 差距 12 ／ 待整改 4**（4.1：3/3/0；4.2：5/1/0；4.3：2/4/1；4.4：1/3/2；4.5：5/1/0；4.6：5/1/1）。本轮新增差距登记 GAP-23/GAP-24（见 `docs/GAP/GAP-001-mcp-gw-差距与待办.md` §2）。

## 12 工程遗留问题

按需求方 2026-12-14 拍板的文档拆分规范（「方案设计」与「历史/差距」两类分离），本章自 v1.1 起**不再承载条目**：原 LE-01~LE-17、TBD-1~TBD-3 已全部迁至 **`docs/GAP/GAP-001-mcp-gw-差距与待办.md`**（GAP-01~GAP-22，含 LE/TBD→GAP 迁移对照表），其现状取证（file:line）、差距描述、弥补动作、归属任务与状态以该文档为准。

---

## 附录 A 勘查取证清单

### A.1 取证范围（v1.0 勘查 2026-12-14 + v1.1 复勘同日）

方案内：`README.md`、`docs/方案/mcp-gw-01-方案.md`、`docs/方案/mcp-gw-03-验证记录.md`、`Dockerfile`、`docker-compose.yml`、`entrypoint.sh.sh`、`tools/`（render/init/validate/verify 四件套、fetch-config/make-backup/fetch-legacy 备份链、restore.sh 还原适配层、lib/backup-lib、lib/config-lib、supervisord.conf）、`sites/`（github/gerrit launcher）、`config/mcp-gw.example.yaml`、`tests/`（run-tests.sh、config-gov.bats、restore.bats、fixtures）、`deploy-up.sh`、`deploy/`（git ls-files 仅 .gitkeep）。

跨仓引用：`.github/workflows/mcp-gw-build.yml`、根 `.gitignore`、`config/images-registry.yaml`、`docs/01/10/10.4/13/14/15/16/18`、`docs/规范/19-Key统一管理规范.md`、`docs/tasks/`（README、T-16、T-19）、`AGENTS.md`、magpie-gw 侧消费证据（install.sh、过程记录）。

v1.1 复勘补充（相对 v1.0 的新事实）：`tools/restore.sh` 已入库（commit 24a0088）、`tests/restore.bats` 首版入库（16ea764）且工作区存在未提交改动与未跟踪 fixtures（GAP-21）、`tools/__pycache__/` 已解除跟踪（16ea764 T-01 批，GAP-06 闭合）、CI test job 新增镜像冒烟步骤（mcp-gw-build.yml:69-75）、`docs/03` §1 表列 V6~V9 待执行与末尾回填段时点差复核（GAP-14）。

### A.2 mcp-gw 提交链（git log 摘录）

a7432b6（v3 全案落地）→ 7c24dba（docs v1.0）→ 57b437b（部署链修复七项）→ a993683（make-backup 分支显式 main）→ e9696e2（CI ghcr 登录修正 + docs/03 回填）→ 138bc73（ROOT 注入 bats 兼容）→ 1fdd51d（用例 7 端口语义断言对齐）→ 908ea27/e90a174（治理文档批）→ feade0b（CI 文档拆分 + tasks 拆分）→ 16ea764（治理执行批 T-01/03/07/11/15：__pycache__ 解除跟踪、CI P0 基线、restore.bats 首版等）→ 24a0088（五方案独立设计文档 REQ-001~005 + tools/restore.sh 入库）。勘查时点分支：`feat/devbox-stack-removal`（git log 复核 2026-12-14）。

### A.3 证据约定

本文 `file:line` 引用为勘查时点快照；后续演进以对应文件现行版本为准。凡标注「待勘查」「待执行」「待确认」「GAP-xx」者均为开放事项，以 `docs/GAP/GAP-001-mcp-gw-差距与待办.md` 为准，本文不预设结论。

---

## 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：固化 mcp-gw 方案定位与边界（局域网面，公网入口归 magpie-gw/devbox-ts 域）、勘查实况架构与组件、方案间调用矩阵、一键部署与还原衔接、接口契约、REQ-001~005 序号映射、测试与 CI 门禁口径、工程遗留问题 LE-01~LE-17。 |
| v1.1 | 2026-12-14 | zeek.zhao | 按需求方拍板规范拆分「设计」与「差距」两类：章结构重排为六要素（原始需求/实现方式/架构设计/测试方法/部署方式/备份方式）；遗留问题章（LE-01~LE-17）与待勘查项（TBD-1~TBD-3）全部迁出至 docs/GAP/GAP-001-mcp-gw-差距与待办.md（GAP-01~GAP-22），本章改为引用；新增第 9 章备份方式（备份仓快照链/推拉链/还原链/凭证链/保留策略勘查）；第 7 章按 tests/ 与 CI 门禁实况补强（restore.bats、镜像冒烟步骤）；第 8.3 节更新统一还原入口已落地实况。 |
| v1.2 | 2026-12-14 | zeek.zhao | 新增「11 规范符合性」章：依据 docs/规范/20-解决方案统一设计规范.md v1.0 §5 检查单（六域 37 项）逐项取证判定（符合 21/差距 12/待整改 4），新增差距 GAP-23/GAP-24 登记于 GAP 文档；原「工程遗留问题」章顺延为第 12 章；头部版本与章节引用同步更新 |
| v1.3 | 2026-12-15 | zeek.zhao | 方案三工程清理批：§6.4 mcp-suite 关系段两处状态收敛——目录删除标已执行（2026-12-15 退役批，GAP-03 收口）、registry 双条目并存改已删单条目；其余 mcp-suite 提及为迁移/承接语境（保留） |
