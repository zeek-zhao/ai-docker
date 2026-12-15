# REQ-005 devbox-ts 方案独立设计文档
> v23 路径注记（2026-12-15）：本件为历史勘查/登记文档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）；未改写的简写引用以行文语境为准。


> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。
> 文件名随 v22-GW 契约轮同步改名：docs/需求/REQ-005-devbox-ts-设计文档.md → docs/需求/REQ-005-devbox-gw-设计文档.md（git mv 保历史，2026-12-15 feat/v22-gw-contract）；正文引用的 GAP 配套册已同步改名 docs/GAP/GAP-005-devbox-gw-差距与待办.md，正文旧名以本注记为准。

| 条目 | 内容 |
|---|---|
| 文档编号 | REQ-005（全局需求序号表见 §1.6） |
| 方案目录 | `solutions/devbox-ts/` |
| 版本 | v1.2 |
| 日期 | 2026-12-14 |
| 状态 | 设计文档（归属形态 A 已由需求方拍板；本版按需求方拍板拆分规范重构为六要素：原始需求 / 实现方式 / 架构设计 / 测试方法 / 部署方式 / 备份方式；差距与待办独立成册 `docs/GAP/GAP-005-devbox-ts-差距与待办.md`。文中标注「待执行 / 待勘查 / 待确认」者尚未实施或未核实；v1.2 新增「7 规范符合性」章，对齐 docs/规范/20 统一设计规范） |
| 维护人 | zeek.zhao |
| 勘查基准 | 2026-12-14，仓库 `ai-docker-main`（main 工作区），`solutions/devbox-ts/` 全量 10 文件 + 宿主栈 `solutions/devbox-dsh/`、上游 `solutions/devbox-ssh/`、部署壳 `develop/devbox/local/`、共享库 `common/ts/`、流水线 `.github/workflows/devbox-ts-build.yml` 专项勘查；v1.1 增补备份链勘查（部署壳备份脚本、deploy-state tailscale 段、还原等级规范）；证据均附 file:line |

> **诚实性声明**：本文档中「现状」均为 2026-12-14 勘查核实事实（附 file:line 证据）；「目标」「条款」为需求方已拍板的归属形态 A 设计与本文档对其的条款化，其中尚未落地的实现动作一律标注「待执行」并登记于 `docs/GAP/GAP-005-devbox-ts-差距与待办.md`（下称 GAP 文档）。全文不含任何真实密钥值。

---

## 规范性引用文件

下列文件中的条款通过本文档的引用而成为本文档的条款。凡是不注日期的引用文件，其最新版本适用于本文档。

| 引用 | 文档 | 版本/状态 | 本文引用点 |
|---|---|---|---|
| [1] | `docs/规范/00-文档管理规范.md` | ISO 文档族规范 | 文档结构（条款编号/修订历史） |
| [2] | `docs/规范/01-镜像管理规范.md` | v3.1（三类镜像模型 + 镜像登记册） | §2.1 镜像与 digest 锁定、§5 部署形态 |
| [3] | `docs/规范/02-网络方案.md` | v1.3 生效（§6 端口矩阵、§7.3 devbox-ts 细则、§8 决策记录） | §1.2 定位、§3.2 被代理方端口、§3.4 接口 |
| [4] | `docs/规范/10-CI流水线设计.md`（含 10.1～10.5 子文档） | v2.1 设计（改造项待执行） | §4.1 独立 CI 口径 |
| [5] | `docs/规范/13.4-TS运维脚本库.md` | TS 技术库（§4 现状盘点、§6 接口契约草案、§8 下沉清单） | §2.4、§3.2 上游依赖、§3.4.4 提取契约 |
| [6] | `docs/规范/16-代码解决方案设计规范.md` | v1.0 草案 | 方案目录结构与交付物自治口径 |
| [7] | `docs/规范/19-Key统一管理规范.md` | v1.0 生效 | §5.5 密钥注入面（TS_AUTHKEY 等，不入库） |
| [8] | `AGENTS.md`（仓库根） | 全局生效 | §3 术语遵循、脚本边界、测试随方案目录（§2.2 注记） |
| [9] | `docs/规范/18-devbox-stack移除方案.md` | 编排面退役背景 | §3.2 宿主编排职责回归、§5.2 开关链承接 |
| [10] | `docs/规范/13.1-备份与快照库.md` | 备份仓能力域（bk_* 库、封装契约） | §6.2 备份链归属 |
| [11] | `docs/规范/15-通用一键还原设计规范.md` | 还原等级 L1～L4 通用机制 | §6.3 redeploy/reset 对 TS 的影响 |
| [12] | `docs/GAP/GAP-005-devbox-ts-差距与待办.md` | v1.0（差距登记与弥补待办） | §7 遗留问题一行引用；全文 GAP-xx 编号 |

> 历史档：devbox-ts 组件曾隶属单体方案设计 SP-DVBOX-004（§6 章节号在其源码注释中沿用，如 `solutions/devbox-ts/dockerfiles/Dockerfile.ts:2`、`solutions/devbox-ts/docker-compose.yml:2`）；v19 拆分（IMG-LAYER-002，AGENTS.md §2.1）后 devbox-ts 独立成方案，本文档（REQ-005）为其现行设计事实源。

## 术语和定义

除遵循 AGENTS.md §7 既有术语外，本文档使用下列术语：

| 术语 | 定义 |
|---|---|
| **sidecar** | 与主容器共享网络栈（netns）的辅助容器；devbox-ts 方案的运行形态 |
| **宿主栈** | 承载编排语义的 compose 栈，本文中指 REQ-004 devbox-dsh 栈（含其部署壳 `develop/devbox/local/`） |
| **部署壳** | `develop/devbox/local/` 本地一键部署面（start/stop/detect-env/备份脚本），deploy-state 配置事实源的持有者 |
| **deploy-state** | 唯一本地部署配置事实源 `solutions/devbox-ssh/deploy-state.yaml`（真身 600 本地不入库；`.example` 为入库模板），含 `tailscale:` 配置段 |
| **features.tailscale** | 宿主栈编排开关（目标态）：`true` 时编排 devbox-ts sidecar 入栈；`false` 时栈内无任何 ts 组件（零残留）。现状等价物见 §5.2 |
| **共享 netns** | 经 `network_mode: "container:<主容器>"` 或 `"service:<sidecar>"` 使两容器共用同一网络命名空间 |
| **443 代理面** | Tailscale serve 在 tailnet 侧暴露的 `https://443` 反向代理入口（`ts-serve.json` 定义） |
| **MagicDNS 短名** | 节点 MagicDNS FQDN 去尾点后的主机名形态（如 `devbox-svr.<tailnet>.ts.net`）；短域名提示即指此名 |
| **ts-hosts 产物** | `/run/devbox/dsh/ts-hosts` 探测产物文件：首行 100.x IPv4，次行 MagicDNS FQDN（兼容旧格式，§3.4.4） |
| **镜像冒烟（独立口径）** | devbox-ts 方案 CI 在**无宿主栈在场**条件下可完成的验证：shell 语法、compose config、镜像谱系校验（verify.sh 探针） |
| **集成口径（需宿主栈在场）** | ts-lan.bats 中依赖主容器与共享 netns 实况的用例；独立 CI 不执行，标注跳过条件 |
| **上游同步副本** | 上游官方镜像（`docker.io/tailscale/tailscale:stable`）经 mirror-sync 同步到本仓 GHCR 的副本，digest 锁定于 `solutions/devbox-ssh/config/mirrors.lock.json` |

## 1 原始需求

### 1.1 需求原文（用户口径照录）

> 基于 DSH 做加强，将 DSH 与 SSH 相关的所有服务通过其 IPv4 和短域名做代理，实现公网访问。

### 1.2 条款化（需求方口径 → 方案定位）

devbox-ts 方案为其所在宿主机提供**唯一的 Tailscale 接入面**——把同一共享 netns 内 SSH 服务（REQ-003 基座提供的 sshd/终端等）与 DSH 服务（REQ-004 应用层 Caddy 后的全部路由）聚合到 Tailscale 443 代理面，使 tailnet 内客户端可经 **100.x IPv4** 或 **MagicDNS 短域名**访问上述全部服务。与 `docs/规范/02` §7.3「多台 devbox 机器各自可选拥有自己的 TS 接入（已确认）」、§8 决策「devbox-dsh 使用 devbox-ts（可选伴随部署，本机 TS 接入）」一致。

### 1.3 归属形态 A 总则（需求方拍板，2026-12-14）

需求方已拍板归属形态 **A：独立方案（交付物自治）+ 附加组件（编排语义）+ 渲染归属归位**。三句拍板结构条款化如下，为本方案归属关系的规范依据；现状与条款的差距登记于 GAP 文档 §2。

#### 1.3.1 条款一：交付物独立

devbox-ts 方案的交付物**自治**，不依附任何其他方案目录即可构建、验证、发布：

a) **镜像**：镜像定义（`dockerfiles/Dockerfile.ts`）与分层清单（`layered/config/layers.yaml`）归本方案；Tailscale 组件来源为上游同步副本 + digest 锁定（目标态，见 §2.1 与 GAP-06 双轨现状）；
b) **workflow**：仓库根流水线 `devbox-ts-build.yml` 归本方案（一目录一工作流，AGENTS.md §2.1），paths 监听本方案目录与上游基座目录（`.github/workflows/devbox-ts-build.yml:6-13`），独立完成 validate→build→verify→GC 全链；
c) **tests**：测试用例（`ts-lan.bats` 等）归本方案 `tests/`（AGENTS.md §2.2「测试随方案目录，无例外」）；集成用例标注「需宿主栈在场」，独立 CI 只跑镜像冒烟（§4）。**现状 ts-lan.bats 尚在宿主方案 `solutions/devbox-dsh/tests/ts-lan.bats`，迁移待执行（GAP-02）。**

#### 1.3.2 条款二：编排附加（optional sidecar）

devbox-ts 容器**不自带常驻编排地位**，由宿主栈（REQ-004 devbox-dsh 的 compose）以 `features.tailscale` 开关编排为 **optional sidecar**：

a) 开关开启：sidecar 与主容器共享 netns；**端口发布一律写在 devbox-ts 服务上**（共享 netns 模式下网络栈持有者发布端口——`develop/devbox/local/compose.local.yml:9-11` 注记与 `docs/规范/02` 既有口径一致）；
b) 开关关闭（`features.tailscale=false`）：宿主栈内**无 ts 零残留**——不声明 ts 服务、不注入 TS 环境变量、不渲染 TS 卡片（联动 §1.3.3 c）、不留 ts 卷；
c) devbox-ts 方案自带的 `docker-compose.yml`（`solutions/devbox-ts/docker-compose.yml`）是方案**独立部署样例/自包含交付物**，不构成宿主栈编排事实源；宿主栈编排以 REQ-004 栈 compose 为准（现状双形态漂移登记 GAP-05）。

#### 1.3.3 条款三：渲染归属归位

TS 信息卡的生成函数**所有权归 devbox-ts 方案**：

a) **owner = devbox-ts 方案 `tools/runtime/`**：TS 首页卡（HomePage services.yaml 中 TS 相关条目）、短域名提示、100.x IP 提示的生成函数归本方案；
b) **宿主方案部署时调用**：宿主栈（REQ-004）部署/入口脚本按需调用上述函数完成渲染；宿主不改写其逻辑；
c) **关闭降级**：`features.tailscale=false` 时宿主只渲染 LAN 卡（100.x/短域名提示不出现）；
d) **测试归属**：`ts-lan.bats` 留本方案，其中「需宿主栈在场」的集成用例显式标注（§4.2）；独立 CI 只跑镜像冒烟（§4.1）；
e) **现状**：渲染函数仍在 `solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh`（IMG-V21-GHP v2.0）与 `gen-services-md.sh`（IMG-V21-GSM v1.0）内（勘查 `solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh:1-10`、`gen-services-md.sh:1-10`），调用点在上游入口 `solutions/devbox-ssh/entrypoint.d/80-services.sh:11,31-40` 与宿主钩子 `solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:60-66`——**迁移待执行，挂 T-19 域（GAP-01）**。

### 1.4 归属形态 A 的判定准则

任何关于 devbox-ts 代码/配置归属的争议按下列次序判定：

| 判定问题 | 归属 |
|---|---|
| 只服务 Tailscale 网络面（镜像差量、serve、节点命名、探测/清理、TS 卡渲染） | devbox-ts（REQ-005） |
| 服务编排与开关（compose 声明、features 开关链、端口发布、依赖顺序） | 宿主栈 devbox-dsh（REQ-004） |
| 通用 TS 脚本素材（API 封装、判定纯函数、状态提取） | `common/ts/`（docs/规范/13.4，TS-1～TS-4 下沉对象） |
| 部署态配置（deploy-state）与备份通道（backup 脚本） | 部署壳 `develop/devbox/local/`（§6.2 归属判定） |

### 1.5 边界（负面清单）

devbox-ts 方案**只做 TS 网络面与代理通道**，明确不做：

| 不做 | 归属 | 依据 |
|---|---|---|
| 模型网关（模型 API/MCP hub 转发面） | REQ-002 magpie-gw（TS 域名聚合路径分流在 magpie 侧） | `docs/规范/02` §7.1 |
| MCP 供给（MCP servers stdio 安装/注册） | REQ-001 mcp-gw | 序号表 §1.6 |
| 单体环境本体（SSH 基座、Caddy、DSH 应用、首页/凭据视图本体） | REQ-003 devbox-ssh / REQ-004 devbox-dsh | AGENTS.md §2.1 v19 拆分 |
| 部署编排面（两阶段部署、manifest 开关） | 已随 devbox-stack-kit 移除退役，职责回归部署壳/使用方（`docs/规范/02` §7.3、`docs/规范/18`） | §5.2 承接 |
| 备份/还原通道本体 | 部署壳备份脚本（§6.2）+ 通用流程规范 docs/规范/15（`restore.sh` 适配 T-16 待执行） | §6.3 |

### 1.6 全局需求序号表

| 序号 | 方案 | 方案目录 | 设计文档 |
|---|---|---|---|
| REQ-001 | mcp-gw（MCP 供给网关） | `solutions/mcp-gw/` | REQ-001 设计文档（另册） |
| REQ-002 | magpie-gw（Magpie 独立网关） | `solutions/magpie-gw/` | REQ-002 设计文档（另册） |
| REQ-003 | devbox-ssh（SSH 基座 + 部署编排面） | `solutions/devbox-ssh/` | REQ-003 设计文档（另册） |
| REQ-004 | devbox-dsh（DSH 应用层，宿主栈） | `solutions/devbox-dsh/` | REQ-004 设计文档（另册） |
| **REQ-005** | **devbox-ts（Tailscale sidecar，本方案）** | `solutions/devbox-ts/` | **本文档** |

> 注：全仓 2026-12-14 勘查 `REQ-00` 前缀无既有命中——本序号表由本批设计文档族（REQ-001～REQ-005）建立，本文档为 REQ-005 的登记与事实源。方案目录与 AGENTS.md §2.1 名册一致。

## 2 实现方式（勘查实况，2026-12-14）

### 2.1 镜像（Dockerfile.ts + 分层清单）

**现状（双轨，差异登记 GAP-06）**：

a) 本方案镜像 `devbox-ts` 为单层链 `ts`（`solutions/devbox-ts/layered/config/layers.yaml:8`），`FROM ${SSH_IMAGE_REF}` 经共享引擎 `from_external: devbox:ssh` digest 固定（`layers.yaml:11-12`；`dockerfiles/Dockerfile.ts:7-8` `ARG SSH_IMAGE_REF; FROM ${SSH_IMAGE_REF}`），继承 REQ-003 ssh 内容层（含主容器检测钩子 `70-tailscale.sh`，`Dockerfile.ts:5` 注记）；
b) Tailscale 组件以官方 stable 二进制直装进内容层：`TAILSCALE_VERSION=1.106.4` 锁定（`layers.yaml:15`；`Dockerfile.ts:9`），`pkgs.tailscale.com` 下载 4 次重试失败即败（`Dockerfile.ts:12-22`）；
c) 镜像差量 COPY 四件：`ts-entrypoint.sh`、`config/ts-serve.json`（落 `/opt/devbox/ts/config/`）、`ts-cleanup.sh`、`ts-extract-hosts.sh`（落 `/usr/local/share/devbox/tools/runtime/`）（`Dockerfile.ts:24-26`），`ENTRYPOINT` 指向 sidecar 入口（`Dockerfile.ts:31`）；
d) **上游同步副本轨（宿主栈在用）**：`docker.io/tailscale/tailscale:stable` → 同步副本 `stable-20261208-1604`，digest `sha256:72c1e19e0aedca96b8533bbb0b4368564410ff20b17e53b804eb6c1f04a31be4`，登记于 `solutions/devbox-ssh/config/mirrors.lock.json:2-8`（synced_at 2026-12-08）；宿主栈 compose 内嵌 devbox-ts 服务消费该副本（`solutions/devbox-dsh/docker-compose.yml:22` 注记「digest 锁定见 mirrors.lock.json」）。

**目标态（条款 1.3.1 a）**：镜像 Tailscale 组件来源统一为上游同步副本 + digest 锁定，与本仓镜像登记册（`docs/规范/01`）联动；双轨合一待执行（GAP-06）。

### 2.2 入口与 serve（ts-entrypoint.sh + ts-serve.json）

a) sidecar 入口职责链：`tailscaled` 常驻（state 卷持久化）→ authkey 登录（30 次×10s 重试）→ `tailscale serve --config` 生效 → 可选孤儿设备清理常驻（`solutions/devbox-ts/dockerfiles/ts-entrypoint.sh:22-52`）；未设 `TS_AUTHKEY` 时仅启动 tailscaled 等待外部登录（`ts-entrypoint.sh:47`）；
b) **`TS_SERVE_CONFIG` 代理面**：默认 `/opt/devbox/ts/config/ts-serve.json`（`ts-entrypoint.sh:18`；compose 注入 `solutions/devbox-ts/docker-compose.yml:22`），配置内容 `https://443` → `Proxy: http://127.0.0.1:8000`，`AllowFunnel: https:443=false`（`solutions/devbox-ts/config/ts-serve.json:3-13`）——即 **443 → 共享 netns 内 Caddy :8000**（`WEB_PORT` 默认 8000，`solutions/devbox-dsh/config/vpn/Caddyfile:209` `:{$WEB_PORT:8000}`；证书由 Tailscale 自动管理，`ts-entrypoint.sh:37` 注记）。
   > 勘查注记：任务口径曾表述「443→8080」；实况为 443→8000（ts-serve.json 与 Caddyfile 双证据），文档以实况为准；端口基线漂移（docs/规范/02 记 9999）登记 GAP-04。

### 2.3 节点名与 dns/hostname 管理

a) 节点名 `TS_NODE_NAME` 首启由部署壳 detect-env 生成并**双重持久化**：`.ts-node-name` 文件（600，`develop/devbox/local/scripts/detect-env.sh:44-53`——已存文件优先沿用；deploy-state `tailscale.node_name` 为次选；均无时生成 `node = f"devbox-{h}-{uuid.uuid4().hex[:6]}"`（`detect-env.sh:53`，即 `devbox-<宿主短名>-<6 位随机>`）并写 `.ts-node-name`），再渲染进部署 `.env`（`detect-env.sh:70`）；
b) 容器内 MagicDNS 反查：宿主侧钩子等待共享 netns 内 `tailscale0` 就绪 → 取 100.x → 经 Resolver `100.100.100.100` PTR 反查 FQDN（5 次×3s 退避）→ 无 nslookup 时回落 `TS_HOSTNAME + MAGICDNS_SUFFIX` 拼装（`solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:20-45`）；
c) 方案独立 compose 侧：`--accept-dns=false` 上线（`ts-entrypoint.sh:31`），`TS_EXTRA_ARGS` 默认 `--accept-routes`（`docker-compose.yml:24`）。

### 2.4 工具脚本（tools/runtime/，2 件）

| 脚本 | 契约要点 | 证据 |
|---|---|---|
| `ts-cleanup.sh` | RT-004 v2.0：`<host> [--loop]`（loop 每 6h）；孤儿四条判定（devbox 前缀 + ≠目标名 + ≠Self + connected=false 且 lastSeen>24h，`TS_ORPHAN_MAX_AGE_H` 可调）；凭证 `TAILSCALE_API_KEY` env → `TS_API_KEY_FILE`；无 key 跳过不阻塞；401/403/5xx 分类跳过 | `solutions/devbox-ts/tools/runtime/ts-cleanup.sh:9-63`（凭证入口注记 `:18-20`，无 key 跳过 `:45`）；docs/规范/13.4 §4.2 |
| `ts-extract-hosts.sh` | TS-3 薄壳：本体已下沉 `common/ts/extract-hosts.sh`（docs/规范/13.4 §8 TS-3 已落地 2026-12-14），本壳仅做仓库相对定位转发（参数/退出码透传，`exec`） | `solutions/devbox-ts/tools/runtime/ts-extract-hosts.sh:2-5` |

状态提取本体契约：stdin=status JSON，jq 取 Self IPv4（仅 `.` 点分）+ `DNSName` 去尾点；`--peers` 额外含在线 peer（`common/ts/extract-hosts.sh:6-17`）。

### 2.5 渲染函数现状（归属条款 1.3.3 e 的实证）

a) 生成函数本体在上游方案：`gen-homepage-yaml.sh`（v21 HomePage services.yaml 生成，两层组→服务结构，icon mdi-*，href 取值链 CADDY_HOSTS 首项 → LAN_IP → 127.0.0.1，`solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh:1-27`）；`gen-services-md.sh`（v21 SERVICES.md 凭据视图，纯化版无 Magpie/Tailscale/DSH 段，`solutions/devbox-ssh/tools/runtime/gen-services-md.sh:1-25`）；
b) 调用点两处：上游入口 `80-services.sh`（`solutions/devbox-ssh/entrypoint.d/80-services.sh:11,31-40`）与宿主 TS 钩子（探测成功后异步刷新，`solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:60-66`）；
c) TS 维度的渲染素材来自 ts-hosts 产物与 `TS_HOSTNAME`/`MAGICDNS_SUFFIX`/`ENABLE_TAILSCALE`/`LAN_IP` 环境面（`solutions/devbox-dsh/docker-compose.yml` devbox 服务 environment 段：`TS_HOSTNAME`「仅供 SERVICES 文案/渲染读取」、`MAGICDNS_SUFFIX`「卡 3 FQDN 拼装（70-tailscale 回退）」、`LAN_IP`「卡 1 生成用」）；
d) **无 TS 专属生成函数独立存在于 devbox-ts `tools/runtime/`**——按条款 1.3.3，TS 首页卡/短域名/IP 提示生成函数迁入本方案为待执行项（GAP-01，T-19 域）。

### 2.6 方案目录清单（勘查全集）

`solutions/devbox-ts/` 实存 10 文件：`config/ts-serve.json`、`deploy-state.yaml.example`、`docker-compose.yml`、`dockerfiles/Dockerfile.ts`、`dockerfiles/ts-entrypoint.sh`、`layered/config/layers.yaml`、`layered/verify.sh`、`scripts/build.sh`、`tools/runtime/ts-cleanup.sh`、`tools/runtime/ts-extract-hosts.sh`。**无 `tests/`、无 `docs/` 目录**（勘查 ls 实证）——目标态补齐属 GAP-01/GAP-02 迁移域。

## 3 架构设计

### 3.1 组件关系总览

| 关系 | 对端 | 语义 |
|---|---|---|
| 宿主（编排方） | **REQ-004 devbox-dsh 栈**（compose + 部署壳 `develop/devbox/local/`） | 以 `features.tailscale` 开关把 devbox-ts 编排为 optional sidecar（条款 1.3.2）；编排职责自 devbox-stack-kit 移除后回归部署壳/使用方（`docs/规范/02` §7.3、`docs/规范/18`） |
| 被代理方 ① | REQ-003 devbox-ssh 全部服务端口 | sshd/终端等 SSH 面（基座内容层继承自 `devbox:ssh`，`layers.yaml:12`） |
| 被代理方 ② | REQ-004 devbox-dsh 全部服务端口 | Caddy 统一入口 `:{$WEB_PORT:8000}`（`Caddyfile:209`）及其 `/dsh/`、`/magpie/`、`/console`、`/v1/*` 等路由面 |
| 上游依赖 ① | `common/ts/extract-hosts.sh`（docs/规范/13.4 TS-3 已落地） | 状态提取本体；方案内留 POSIX 薄壳（§2.4） |
| 上游依赖 ② | `common/layered-image-build/` 共享分层构建引擎 | `scripts/build.sh:10,20` 委托 `build-layer.sh devbox-ts`；CI 谱系校验（§4.1） |
| 上游依赖 ③ | `solutions/devbox-ssh/config/mirrors.lock.json` | tailscale 同步副本 digest 锁定事实源（§2.1 d） |
| 上游依赖 ④ | `devbox:ssh` 滚动别名（REQ-003 构建产物） | `FROM` 基座；CI `wait-digest.sh` 最长 40 分钟等待（`.github/workflows/devbox-ts-build.yml:60-62`） |
| 平行方案 | magpie-gw 的 magpie-ts | **无任何关系**：每台机器至多一个 devbox-ts 实例，独立身份卷与节点名（`docs/规范/02` §7.3） |

### 3.2 调用矩阵（谁调用谁的什么）

| 调用方（owner） | 被调物 | 方向 | 契约点 | 现状 |
|---|---|---|---|---|
| 宿主栈 compose（REQ-004） | devbox-ts 镜像（`TS_IMAGE` 注入） | 宿主 → 本方案 | 镜像 tag/digest 经 `.env`（`docker-compose.yml:15` 注记「内容寻址 tag 经 .env 注入（build.sh 产出）」） | 在用（双形态，GAP-05） |
| 部署壳 detect-env（`develop/devbox/local/scripts/detect-env.sh`） | deploy-state `tailscale:` 段渲染 `.env` | 部署壳 → deploy-state | `TS_NODE_NAME/TS_AUTHKEY/MAGICDNS_SUFFIX`（`detect-env.sh:70-72`）、`TS_IMAGE`（`:90-92`，空则 mirrors.lock digest）、`ENABLE_TAILSCALE`（`:67`） | 在用（§5.2 开关链上游段） |
| 宿主栈入口钩子（REQ-004 `70-tailscale.sh`） | ts-hosts 探测 + gen-* 渲染刷新 | 宿主 → 产物/上游函数 | `/run/devbox/dsh/ts-hosts` 兼容格式（§3.4.4） | 在用（`70-tailscale.sh:20-66`） |
| 宿主部署/入口脚本（REQ-004/REQ-003） | TS 卡/短域名/IP 提示生成函数 | 宿主 → **本方案 tools/runtime/**（目标态） | 条款 1.3.3 b；函数名与签名迁移时冻结 | 待执行（GAP-01） |
| 本方案 sidecar 入口 | 共享 netns 内 Caddy :8000 | 本方案 → 宿主服务 | `ts-serve.json` Proxy（§2.2 b） | 在用 |
| 本方案 `ts-cleanup.sh` | Tailscale Admin API | 本方案 → 外部 | Bearer/文件凭证、无 key 跳过（§2.4） | 在用 |
| 本方案 CI（devbox-ts-build） | `devbox:ssh` digest、共享引擎、`common/ts` | CI → 上游 | `wait-digest.sh` 2400s；paths 监听上游（§4.1） | 在用 |

### 3.3 镜像依赖链位置

按 AGENTS.md §2.1：`devbox-ts → devbox-ssh:ssh`（内容层继承）；宿主链 `devbox-dsh → devbox-ssh:ssh`。本方案不反向进入任何方案的 FROM（无人以 devbox-ts 为基座）。

### 3.4 接口契约

#### 3.4.1 443 代理面

| 项 | 契约 | 证据 |
|---|---|---|
| 入口 | `https://<100.x>:443`（tailnet 内；`AllowFunnel: https:443=false`，不对公网 Funnel 开放） | `solutions/devbox-ts/config/ts-serve.json:11-13` |
| 反代目标 | `http://127.0.0.1:8000`（共享 netns 内 Caddy `:{$WEB_PORT:8000}`） | `ts-serve.json:6`；`Caddyfile:209` |
| 证书 | Tailscale 自动管理（serve 内建），与 LAN 面 Caddy 自签证书互不影响 | `ts-entrypoint.sh:37`；`docs/规范/02` §8「LAN 证书 CA 自签」 |
| 覆盖面 | 被代理方 = §3.1 REQ-003/REQ-004 全部服务端口（Caddy 单一上游聚合全部路由） | 条款 1.2 |

#### 3.4.2 100.x IPv4

a) tailnet 地址段 `100.64.0.0/10`（CGNAT）；探测仅取点分 IPv4，排除 IPv6（`common/ts/extract-hosts.sh:7,15` `select(type=="string" and contains("."))`）；
b) 获取路径：共享 netns 内 `ip -4 addr show tailscale0` 提取（`70-tailscale.sh:26`）；容器内 NO_PROXY 已含 `100.64.0.0/10`（`solutions/devbox-dsh/docker-compose.yml` NO_PROXY 段）。

#### 3.4.3 MagicDNS 短名

a) 节点名规范 `devbox-<宿主短名>-<6 位随机>`（`detect-env.sh:53`），首启生成持久化（`.ts-node-name` 文件 + deploy-state，§2.3 a），重建不变；
b) FQDN 形态 `<节点名>.<tailnet>.ts.net`，对用户呈现的「短域名」= FQDN（去尾点）；解析优先 MagicDNS Resolver `100.100.100.100` PTR 反查，回落 `TS_HOSTNAME + MAGICDNS_SUFFIX` 拼装（`70-tailscale.sh:33-42`）；
c) 容器内 `--accept-dns=false`（不消费 MagicDNS 做本机解析，仅对外提供），`ts-entrypoint.sh:31`。

#### 3.4.4 探测产物 /run/devbox/dsh/ts-hosts（兼容格式，冻结）

a) **格式（冻结，下游零改动承诺）**：首行 100.x IPv4，次行 MagicDNS FQDN（可缺省）；写 `/run/devbox/dsh/ts-hosts`，完成标记 `/run/devbox/dsh/ts-hosts.done`，重启窗口缓存 `/var/lib/devbox/ts-hosts.cache`（`70-tailscale.sh:12-13` 注记「兼容旧格式：100.x 行 + FQDN 行 → 下游 gen-services-md.sh / gen-homepage-yaml.sh / 60-dsh.sh 无需改动」；`70-tailscale.sh:48-62` 实写与缓存回落）；
b) 消费方：入口矩阵测试 M3（`solutions/devbox-dsh/tests/entry-matrix.bats:28-29,37` 以 `^100\.[0-9]+\.[0-9]+\.[0-9]+$` 行提取）、v14-ts-sidecar 用例（`tests/v14-ts-sidecar.bats:24-27` 校验 IPv4 行 + 非 100.x 行并存）、渲染刷新链（§2.5 b）、部署壳备份收集（`backup-credentials.sh:46-47` 读 cache，§6.2）；
c) 变更约束：本格式为跨方案兼容契约，任何调整须同步 GAP-01 渲染迁移与下游消费方，并升版本文档。

## 4 测试方法

### 4.1 独立口径（镜像冒烟；无宿主栈在场）

devbox-ts 方案独立 CI（`devbox-ts-build.yml`）只跑镜像冒烟，全部用例不要求宿主栈：

| 阶段 | 内容 | 证据 |
|---|---|---|
| validate | `bash -n` 全方案 shell（find 含 `common/ts`、`common/layered-image-build`）；引擎单测 `engine.bats`；`docker compose config --quiet`（`TS_IMAGE/TS_AUTHKEY/TS_NODE_NAME` 注入 dummy 值） | `.github/workflows/devbox-ts-build.yml:33-44` |
| build | `wait-digest.sh "ghcr.io/<owner>/devbox:ssh" 2400` 等上游；共享引擎构建（FROM digest 固定，命中 SKIP）；feature 分支 `ALIAS_PUSH=0` 不抢 main 滚动别名 | 同上 `:60-68` |
| 谱系校验 | `verify.sh devbox-ts all` 七项探针：tailscale/tailscaled 可执行、ts-serve 配置在镜像、sidecar 入口可执行、ts-cleanup 工具在镜像、上游 ssh 层边界保留（`entrypoint.sh`+`auth-gate`）、上游检测钩子继承（`70-tailscale.sh`）——任一失败 exit 1 不推滚动别名 | `solutions/devbox-ts/layered/verify.sh:13-23`；workflow `:70-71` |
| GC | 时间版本保留 3（`gc-tags.sh KEEP=3`） | workflow `:73-79` |

### 4.2 集成口径（ts-lan.bats；需宿主栈在场）

**tests 实况（勘查）**：`ts-lan.bats`（v8 沿用 v7，TL1～TL5）现唯一实存于 `solutions/devbox-dsh/tests/ts-lan.bats`（TL1 `:17-23`，TL2 `:25-33`，TL3 `:35-52`，TL4 `:54-`）；运行入口 `tests/run-tests.sh`（容器内 bats）；`solutions/devbox-ts/` 无 `tests/` 目录（§2.6）。按条款 1.3.1 c / 1.3.3 d，迁入 `solutions/devbox-ts/tests/` 待执行（GAP-02），迁移时保留 SKIP 口径与「不声称通过」诚实性约束。

| 用例 | 断言 | 环境要求（标注口径） |
|---|---|---|
| TL1 | ts-extract-hosts 解析样例 status：输出 100.x IPv4 + MagicDNS 去尾点，排除 IPv6/尾点 | **独立可跑**（纯 stdin 样例） |
| TL2 | ts-hosts/cache 至少一文件含 100.x | 需宿主栈在场 + TS 接入；无凭证环境 SKIP |
| TL3 | ts-hosts 内 IPv4 全部为合法 100.x/64 段 | 需宿主栈在场；无产物 SKIP |
| TL4 | 第二台 TS 设备经 100.x 访问 /healthz 得 200 | **需真机第二台 TS 设备**；无环境 SKIP（`ts-lan.bats:5-6` 注记「TL4 真机 100.x 可达需第二台 TS 设备，无环境时 SKIP 并写明原因……不声称通过」） |
| TL5 | （既有收集/格式断言，随迁移一并复核归属） | 随用例本体 |

### 4.3 验收准则（本文档条款的自检点）

| 条款 | 验收断言 | 状态 |
|---|---|---|
| 1.3.1 a | 镜像单方案可构建（CI build 绿）；Tailscale 来源单轨化 | 镜像构建链在用；单轨化待执行（GAP-06） |
| 1.3.2 | `features.tailscale=false` 时 §5.4 四项断言全过 | 开关链待执行（GAP-03） |
| 1.3.3 | TS 卡生成函数物理位于 `solutions/devbox-ts/tools/runtime/`，宿主仅调用 | 待执行（GAP-01） |
| 3.4.4 | ts-hosts 格式兼容（下游零改动） | 在用（`70-tailscale.sh:12` 注记成立） |

## 5 部署方式

### 5.1 sidecar 编排（目标条款）

宿主栈（REQ-004 devbox-dsh compose）声明 devbox-ts 为 optional sidecar：

a) **共享 netns**：sidecar 与主容器共用网络栈；netns 持有与端口发布的搭配在两种等价写法中由宿主栈统一拍板并全栈一致（现状两种写法并存，GAP-05）：
   - 写法甲（本方案自带样例，`solutions/devbox-ts/docker-compose.yml:18`）：sidecar `network_mode: "container:<主容器>"`，主容器（REQ-003/004 栈）持端口发布；
   - 写法乙（宿主栈现用，`solutions/devbox-dsh/docker-compose.yml` devbox 服务 `network_mode: "service:devbox-ts"` `:67`）：主容器挂 sidecar，**端口发布写在 devbox-ts 服务上**（compose 头注 D1/D3；部署壳叠加层 `develop/devbox/local/compose.local.yml:16-18` `ports: !override` `WEB_PORT`/`SSH_PORT`）；
b) 条款 1.3.2 a 拍板口径为**端口发布写在 devbox-ts**（即写法乙语义）；本方案自带 compose 样例按此对齐为待执行项（GAP-05）；
c) **身份卷**：`ts-state`（tailscaled state）持久化，重建容器不掉登录、不变 100.x（`solutions/devbox-ts/docker-compose.yml:29-31`；宿主栈 `tailscale-state` 卷同语义，§6.1）；
d) **启动顺序**：sidecar 就绪先于主容器健康判定（宿主栈 `depends_on: service_healthy` + `tailscale status` healthcheck，`solutions/devbox-dsh/docker-compose.yml` devbox-ts/devbox 服务段）。

### 5.2 features.tailscale 开关链（目标条款；落地待执行）

a) **开关定义**：宿主栈唯一开关 `features.tailscale`（bool）。`true`：§5.1 全量生效；`false`：栈内零残留（条款 1.3.2 b）——不声明 ts 服务、不注入 `TS_*` 环境变量、不挂 ts 卷、不渲染 TS 卡（联动条款 1.3.3 c）；
b) **开关链**：`features.tailscale`（宿主栈唯一事实源）→ compose 条件声明 → `ENABLE_TAILSCALE` 环境面（主容器探测钩子开关，现值语义不变）→ 渲染开关（TS 卡 vs 仅 LAN 卡）；
c) **现状**（勘查）：`features` 键全仓 compose/yaml 勘查**无命中**；宿主栈 compose **无条件内嵌 devbox-ts 服务**（`solutions/devbox-dsh/docker-compose.yml` devbox-ts 服务段，无 features 段）。部署壳已存在**上游等价链**：deploy-state `services.tailscale`（`deploy-state.yaml.example:41`，默认 `"1"`）→ detect-env 渲染 `ENABLE_TAILSCALE`（`detect-env.sh:67`）→ 主容器钩子判空（`70-tailscale.sh:14` `if [ "$ENABLE_TAILSCALE" = "1" ]`）。缺的是 **compose 级 features 段**（条件声明服务/卷/env）；开关链落地**待执行**（GAP-03）；
d) 承接说明：原 devbox-stack-kit manifest 开关已随移除退役（`docs/规范/02` §7.4、`docs/规范/18`），`features.tailscale` 为其职责在宿主栈内的替代承接，不复活两阶段部署。

### 5.3 TS_SERVE_CONFIG 注入

a) 配置文件随镜像自包含：`/opt/devbox/ts/config/ts-serve.json`（镜像内 COPY，`Dockerfile.ts:25`；compose 注入路径环境变量，`docker-compose.yml:22`），部署免 bind（`Dockerfile.ts:4` 注记「镜像自包含，部署免 bind」）；
b) 注入时序：登录成功后 `serve --config` 才生效（`ts-entrypoint.sh:38-45`）；配置缺失仅告警可手动重跑（`ts-entrypoint.sh:43`）；
c) 宿主栈旁注：宿主栈当前实现注明「TS_SERVE_CONFIG 文件机制在 tailscale 1.104.x 已失效，serve 443→Caddy 改由 deploy-up.sh 部署后钩子以 CLI 设置（配置持久化于 tailscale-state 卷）」（`solutions/devbox-dsh/docker-compose.yml` devbox-ts 服务 v20-P1 注记 `:38-39`）——两轨 serve 机制差异登记 GAP-06，统一口径随双轨合一裁决。

### 5.4 关闭语义（features.tailscale=false）

栈内交付物收敛为：REQ-003/REQ-004 本体 + LAN 入口（`https://<机IP>:<WEB_PORT>`，`docs/规范/02` §6「本地/宿主 IP 统一端口」）；对外的 TS 443 代理面、100.x、MagicDNS 短名提示全部不出现；渲染面只保留 LAN 卡（条款 1.3.3 c）。验收断言：栈 `compose config` 输出不含 ts 服务键、容器清单无 ts 容器、`/run/devbox/dsh/ts-hosts` 无 TS 行写入、HomePage services.yaml 无 TS 卡条目。

### 5.5 密钥注入面（引用 docs/规范/19）

| 密钥 | 注入 | 约束 |
|---|---|---|
| `TS_AUTHKEY` | `.env`（本地，不入库）；compose `:?` 必填断言（`solutions/devbox-ts/docker-compose.yml:20`） | 缺省仅启动 tailscaled 等待外部登录（`ts-entrypoint.sh:47`） |
| `TAILSCALE_API_KEY` / `TS_API_KEY_FILE` | env / 渲染产物文件（清理功能；宿主栈 render-config `--only tailscale-api-key` 渲染落位，`devbox-dsh/docker-compose.yml:141`） | 无 key 跳过不阻塞（`ts-cleanup.sh:18-20,45`） |
| 示例占位 | `solutions/devbox-ts/deploy-state.yaml.example`（占位值 `xxxx`） | 真实值零入库；本文档全文无真实密钥 |

## 6 备份方式

### 6.1 TS 状态数据持久化（var 卷）

a) **tailscaled 身份卷**：本方案自带 compose 声明 `ts-state`（`solutions/devbox-ts/docker-compose.yml:29-31`，注记「tailscaled state 持久化（重建容器不掉登录）」，落 `TS_STATE_DIR=/var/lib/tailscale`，`:23`）；宿主栈声明 `tailscale-state`（`solutions/devbox-dsh/docker-compose.yml:36-37`「身份持久化：重建不变 100.x（验收项）」、`:149` 卷声明）。两级编排各自持卷，语义一致；
b) **运行态产物与缓存**：探测产物 `/run/devbox/dsh/ts-hosts`（+ `.done` 标记）为运行时文件；重启窗口缓存 `/var/lib/devbox/ts-hosts.cache`（`70-tailscale.sh:12-13,48-62`）跨重启保格式可用——cache 同时是部署壳备份收集 TS_HOST/TS_IP 的数据源（§6.2 c）；
c) **serve 配置持久化**：宿主栈 CLI 轨的 serve 设置持久化于 `tailscale-state` 卷（v20-P1 注记，`devbox-dsh/docker-compose.yml:38-39`）；
d) **归属判定**：TS 状态持久化 = 卷策略，随宿主栈/方案 compose 声明承载；本方案不引入额外状态备份动作（备份通道归属见 §6.2）。

### 6.2 config 中 ts 字段的备份链归属（宿主配置 ts 段随宿主备份）

a) **配置事实源**：宿主部署配置 deploy-state `solutions/devbox-ssh/deploy-state.yaml` 的 `tailscale:` 段（`.example:21-25`：`node_name`/`authkey`（敏感）/`magicdns_suffix`/`api_key`（敏感）四字段）+ 开关 `services.tailscale`（`:41`）+ 镜像锁定 `images.tailscale`（`:18`，空 = mirrors.lock.json digest）。真身 600 仅本地，严禁入库（`.example:2-3` 头注）；
b) **渲染链**：部署壳 detect-env 自 deploy-state 渲染 `.env`（`TS_NODE_NAME/TS_AUTHKEY/MAGICDNS_SUFFIX`，`detect-env.sh:70-72`；`TS_IMAGE`，`:90-92`；`ENABLE_TAILSCALE`，`:67`）——ts 配置字段自始即宿主部署态组成部分；
c) **备份动作归属 = 宿主部署壳**（`develop/devbox/local/scripts/`，非本方案 `tools/`）：
   - `backup-credentials.sh`（v6.4 单文件制 / v6.5 六节+sites）：收集 TS 凭据自容器 PID1 environ（`TAILSCALE_API_KEY`/`TAILSCALE_AUTHKEY`，`:44-45`）与 `/var/lib/devbox/ts-hosts.cache`（`TS_HOST`/`TS_IP`，`:46-47`）；生成 `develop/devbox/local/backup/<host>.yaml`（600），五节+扩展结构内 **`tokens.tailscale {hostname, api_key, auth_key}`**（`:102`）、**`runtime_links.ts_domain / ts_ipv4`**（`:104-105`）、**`sites.tsipv / tsipv4`**（`:108-112`，解析 Caddyfile 全路由逐条生成 URL）、**`deploy_state:` 原文内嵌**（`:115-118`，即含 deploy-state tailscale 段全文）；`--push` 经 `backup-lib.backup_push_file` 推 backup 私有仓 `devbox-local/<host>.yaml`（`:123-131`，凭证 `.secrets/gh_token`）；`start.sh` 启动即后台自动备份（`start.sh:56-59`，失败提示手动重跑）；
   - `backup-deploy-values.sh`（v6.5）：部署态 values 按分享码备份至私有仓 `<env>/<sharecode>.yaml` 并维护 `index.yaml`（含 **`ts_hostname`** 字段，`:5-8,:63-86`）——workbuddy 域的 ts 字段随宿主 values 备份同链；
d) **归属判定（形态 A 一致性）**：config ts 字段**随宿主备份**——TS 配置字段是宿主部署态（deploy-state）的组成部分，备份通道由宿主部署壳统一承载；本方案**不自建备份通道、不复制备份脚本**（负面清单 §1.5 末行）。本方案对备份链的义务 = 保证被备份字段的稳定性与可回填性：节点名双重持久化（§2.3 a）、ts-hosts 格式冻结（§3.4.4）、密钥零入库（§5.5）；
e) **备份内容与部署回填闭环**：备份单文件头部注记即回填指引——「部署新环境：把 `<host>.yaml` 的 credentials/tokens/deploy_state 段内容回填 `deploy-state.yaml` 与 config/values.yaml」（`backup-credentials.sh:10-11`）；即 TS 四字段（node_name/authkey/magicdns_suffix/api_key）经 tokens.tailscale + deploy_state 双路径可完整回填，L4 迁移级（§6.3）以此为配置来源。

### 6.3 redeploy/reset 对 TS 的影响（规范节）

按 `docs/规范/15` §4.2 还原等级模型逐级规定（本方案无自有 reset/redeploy 入口，还原入口统一归宿主部署壳/使用方；`restore.sh` 统一适配挂 T-16，待执行）：

| 等级 | 动作 | 对 TS 的影响 | 规范要求 |
|---|---|---|---|
| L1 重启 | 容器 restart | 无影响（卷不动，登录态与 100.x 保持） | — |
| L2 重建保卷 | `--force-recreate`，卷保留 | 身份保留，登录态与 100.x 不变（宿主栈验收注记，`devbox-dsh/docker-compose.yml:37`）；ts-hosts 产物由 `70-tailscale` 钩子重新探测回填 | 无需重认证；无需刷新备份 |
| L3 全删重建 | `down --volumes`（部署壳等价 `stop.sh REMOVE_VOLUMES=1`，`:18-20` 注记「谨慎：Tailstate 会丢」；docs/规范/15 §4.2 L3 默认删卷） | `ts-state`/`tailscale-state` 卷删除 → 节点身份丢失 → tailnet 侧旧节点离线成孤儿 | ① 以备份的 `TS_AUTHKEY`（tokens.tailscale.auth_key）重认证（入口 30×10s 重试链，`ts-entrypoint.sh:22-52`）；② 节点名不漂移：`.ts-node-name` 文件与 deploy-state `tailscale.node_name` 双持久化沿用（`detect-env.sh:44-53`）；③ 孤儿清理：旧节点 >24h 离线由 `ts-cleanup` 四条判定清理，无 `TAILSCALE_API_KEY` 时跳过不阻塞（`ts-cleanup.sh:18-20,45`）；④ 恢复后**须重跑** `backup-credentials.sh` 刷新备份（脚本自注记「重建容器后重跑本脚本刷新即可」，`:83`） |
| L4 迁移级 | 新环境 `init --from-backup` 全新拉起 | 全新身份卷首启重认证 | ① deploy-state 自备份单文件回填（§6.2 e 路径）；② detect-env 渲染后走标准首启链；③ MagicDNS FQDN 若后端记录变化由 PTR 反查回落链兜底（`70-tailscale.sh:33-42`） |

L3/L4 均须显式确认 + pre-restore 备份（docs/规范/15 §4.1.3 破坏性显式化）；本节为规范节，上述恢复动作的自动化实现均未落地（随 T-16 restore.sh 适配，待执行）。

### 6.4 待勘查与差距登记

备份链勘查发现以下不足，**待勘查/待拍板**并登记 GAP 文档 §2：

| # | 待勘查项 | 证据 | 影响 |
|---|---|---|---|
| ① | `backup-credentials.sh:66` 仍读旧路径 `solutions/devbox-ssh/config/vpn/Caddyfile`；Caddyfile 现归 `solutions/devbox-dsh/config/vpn/Caddyfile`（§2.2 勘查） | 两路径并存 | 路由解析存在落空风险 → 备份 `sites.tsipv/tsipv4` 段可能缺漏（GAP-09） |
| ② | `backup-credentials.sh:75,:105` ts_ipv4 URL 硬编码 `:8080`；实况 `WEB_PORT` 默认 8000（`Caddyfile:209`） | 端口三值并存（9999/8000/8080，联动 GAP-04） | 备份内 `runtime_links.ts_ipv4` 端口失真（GAP-09） |
| ③ | `stop.sh:13` `BASE_DIR="$REPO_ROOT/solutions/devbox"`（v8 旧脚本）指向退役中目录（AGENTS.md §2.1），与现行两容器拓扑组合（`compose.local.yml:5-7` 引 devbox-dsh compose）的一致性未核 | 脚本 vs 名册漂移 | 停机/删卷入口可能作用于过期 compose 组合（GAP-09） |
| ④ | TS 身份卷（tailscaled state）无独立备份/导出动作：备份壳只覆盖配置/凭据/缓存（`:44-47,:102`），无卷级快照；L3 删卷后节点历史与 serve CLI 配置不可恢复 | 卷为唯一持久化（§6.1） | 卷级备份是否立项属设计决策，待需求方拍板（GAP-10） |

## 7 规范符合性

本章依据 `docs/规范/20-解决方案统一设计规范.md` v1.0 §5「符合性检查单」（六域 37 项）对本方案逐项判定，判定日期 2026-12-14。判定口径：**符合**＝查得实现证据（`file:line`）；**差距**＝现状与条款冲突（引 `docs/GAP/GAP-005-devbox-ts-差距与待办.md` 编号）；**待整改**＝无法判定或依赖未拍板事项（挂最近任务号或标注待评估）。真实密钥零出现，凭证仅以 docs/规范/19 登记名指代。说明：本方案为 sidecar 形态，部署/还原/备份面由宿主栈（REQ-003 devbox-ssh、REQ-004 devbox-dsh）承担，相关检查项按「待整改（待评估）」判定并标注归属。

### 7.1 镜像命名与 tag 通道

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 镜像名＝方案 ID（devbox-ts） | 符合 | layers image devbox-ts（`layered/config/layers.yaml`）＋registry 登记（`config/images-registry.yaml:236-238`） |
| kit 镜像＝<方案名>-kit | 符合 | 本方案无 kit 形态，不涉及 |
| 业务 tag 走 stable / stable-<yyyymmdd> 通道，禁 latest/时间戳/分支名 tag | 差距 | :ts 层别名作业务引用＋无 stable＋镜像与缓存混装（`registry:236-243`；deploy-state.example TS_IMAGE :ts）→ GAP-11（本版新增） |
| PR 构建不推正式 tag | 符合 | PR 仅推内容 tag（非正式 tag；零 registry 写违例并入 GAP-12 判定） |
| 推送在测试之后（先测后推） | 差距 | verify 于 push 后执行（`devbox-ts-build.yml:63-71`）→ GAP-12（本版新增） |
| GC 已挂接且参数与 registry 登记一致 | 符合 | gc-tags KEEP=3 已挂接且 PR 跳过（`devbox-ts-build.yml:72-78`；KEEP 参数化收敛注记见 docs/规范/20 遗留 #5） |

### 7.2 一键部署与还原

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 部署面单入口 deploy-up.sh（init→up→verify→backup 四阶段） | 待整改 | sidecar 无独立部署面，随宿主栈 REQ-003/REQ-004 部署面拉起（本文 §5）→ T-16 域待评估 |
| init 双模式（--backup-repo / --local） | 待整改 | 同上，随宿主栈 init 渲染链核定 → T-16 域待评估 |
| restore.sh L1~L4 契约（--dry-run/--json/退出码/锁/回滚） | 待整改 | 同上，随宿主栈 restore 契约覆盖范围核定 → T-16 域待评估 |
| 配置来源链三层（显式 > 现配置 → 备份仓 → fresh） | 待整改 | 同上，随宿主栈来源链核定 → T-16 域待评估 |
| 备份 path 固定契约（<方案>/config.yaml） | 待整改 | 同上，随宿主栈 path 契约核定 → T-16 域待评估 |
| 方案文档族最小集＋验收闭环 | 待整改 | 方案 docs 族缺失 → GAP-08；验收域 → T-16 |

### 7.3 流水线

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 一目录一工作流，文件名 <方案ID>-build.yml | 符合 | `.github/workflows/devbox-ts-build.yml` |
| 触发白名单（branches 白名单＋paths 过滤） | 符合 | branches [main, feat/**]＋paths 过滤（`:4-15`） |
| 红不入库（测试先于 push，PR 构建零 registry 写） | 差距 | PR 构建推内容 tag（零写违例，`:63-71`）→ GAP-12 |
| 正式通道仅 stable（registry ci_read 三读取点） | 差距 | 无 stable 通道 → GAP-11 |
| buildx registry cache（layer-<层名>-<hash12>） | 差距 | 无 buildx cache＋无 artifact 产物出口（`:63-78`）→ GAP-12 |
| bats 统一入口 tests/run-tests.sh | 差距 | ts-lan.bats 实存 devbox-dsh/tests/，本方案无 tests/ 无统一入口 → GAP-02 |
| 构建统一走分层引擎 common/layered-image-build（不复制引擎） | 符合 | `scripts/build.sh` 薄壳委托引擎，未复制引擎代码 |

### 7.4 基础库

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| tools 三分区 build/ops/runtime | 符合 | tools/ 仅 runtime/ 2 件薄壳，无 build/ops 需求（随 GAP-08 方案自治补齐批次核定） |
| 渲染/校验库唯一来源 common/config-lib.sh＋render-config.py | 待整改 | 上游下沉未完成 → GAP-07（上游域跟踪） |
| TS 宿主提取唯一 common/ts/extract-hosts.sh | 符合 | common/ts/extract-hosts.sh 唯一实现＋方案内薄壳 `tools/runtime/ts-extract-hosts.sh:2-5` 转发先例 |
| 公共库引用候选链＋缺库 FATAL | 符合 | 薄壳经 common 候选链转发（同上先例） |
| 公共库唯一实现（方案内无副本） | 符合 | 方案内无公共库副本 |
| 公共库版本化（版本号＋变更记录） | 待整改 | 无方案 docs 族记录公共库消费版本 → GAP-08 |

### 7.5 共享备份

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 统一备份仓 <owner>/backup 单仓分支分目录 | 待整改 | sidecar 无独立备份面；宿主壳备份目录命名旧名（关联 GAP-004-18）→ T-16 域待评估 |
| 备份操作统一 bk_* 函数族 | 待整改 | 宿主壳 backup-credentials.sh 单文件制非 bk_*（关联 GAP-004-14）→ T-16 域待评估 |
| 备份内容校验（哈希/syntax） | 待整改 | 同上无内容校验 → T-16 域待评估 |
| 恢复定位 bk_pick_latest 单一 | 待整改 | 恢复定位散点 → T-16 域待评估 |
| 双库＝common/＋方案 lib/ 同源同目录 | 待整改 | 双库形态适用性待评估（sidecar 无 lib）→ 待评估 |
| 备份链文档化并纳入收敛清单 | 待整改 | TS 身份卷无卷级备份（GAP-10）＋部署壳备份脚本漂移（GAP-09） |

### 7.6 Key 管理

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 密钥登记 docs/规范/19 §5（先登记后部署） | 符合 | docs/规范/19 表行 #16/#17 登记存在（域属主 devbox-ssh/devbox-dsh 注记） |
| 密钥注入统一 manifest 渲染器＋credentials-lib/credentials.sh | 符合 | `common/config/credentials.sh:16-19` TS_API_KEY_FILE 归一＋宿主 compose env 注入（`:32`） |
| 仓库零真实密钥（.gitignore 拦截＋占位样例） | 符合 | config/ 仅 ts-serve.json 无凭证＋deploy-state.example tailscale 段占位 |
| 渲染产物 0600＋密钥零日志纪律 | 待整改 | 渲染产物权限无勘查记录 → 待评估 |
| 运行时注入走 docs/规范/19 §7 通道 | 符合 | docs/规范/19 §7 env 注入通道 |
| 轮换流程 docs/规范/19 §8（周期待批示） | 待整改 | 轮换周期待需求方批示（`docs/规范/19:247`） |

### 7.7 小结

37 项判定：**符合 15 ／ 差距 6 ／ 待整改 16**（7.1：4/2/0；7.2：0/0/6；7.3：3/4/0；7.4：4/0/2；7.5：0/0/6；7.6：4/0/2）。本轮新增差距登记 GAP-11/GAP-12（见 `docs/GAP/GAP-005-devbox-ts-差距与待办.md` §2）。

## 8 工程遗留问题

全部差距与遗留问题（原 v1.0 §11 工程遗留问题 L1～L8，及 v1.1 备份链勘查新增项）已迁入独立文档 **`docs/GAP/GAP-005-devbox-ts-差距与待办.md`**（§2 差距总表 GAP-01～GAP-10；§3 迁入遗留问题 L1～L8 展开；§4 弥补路线）。本章自 v1.1 起仅留此引用，不再重复登记。

## 附录 A 勘查证据索引

| # | 证据 | 位置 |
|---|---|---|
| A1 | 镜像定义（ARG SSH_IMAGE_REF/FROM、版本锁、COPY、ENTRYPOINT） | `solutions/devbox-ts/dockerfiles/Dockerfile.ts:7-31` |
| A2 | 分层清单（chain/from_external/from_arg/copy_entries） | `solutions/devbox-ts/layered/config/layers.yaml:8-20` |
| A3 | 独立 compose（name/network_mode/env/volumes ts-state） | `solutions/devbox-ts/docker-compose.yml:11-31` |
| A4 | serve 配置（443→8000、AllowFunnel false） | `solutions/devbox-ts/config/ts-serve.json:3-13` |
| A5 | sidecar 入口（tailscaled/up 30×10s/serve/cleanup --loop） | `solutions/devbox-ts/dockerfiles/ts-entrypoint.sh:22-52` |
| A6 | 工具契约（RT-004 v2.0 / TS-3 薄壳） | `solutions/devbox-ts/tools/runtime/ts-cleanup.sh:9-63`；`ts-extract-hosts.sh:2-5` |
| A7 | 谱系校验七探针 | `solutions/devbox-ts/layered/verify.sh:13-23` |
| A8 | 构建入口（委托共享引擎） | `solutions/devbox-ts/scripts/build.sh:10-20` |
| A9 | 上游副本 digest 锁定 | `solutions/devbox-ssh/config/mirrors.lock.json:2-8` |
| A10 | 状态提取本体契约 | `common/ts/extract-hosts.sh:6-17` |
| A11 | CI 全链（paths/wait-digest/ALIAS_PUSH/verify/GC） | `.github/workflows/devbox-ts-build.yml:6-79` |
| A12 | 宿主栈内嵌 ts 服务、身份卷、端口发布（写法乙） | `solutions/devbox-dsh/docker-compose.yml`（devbox-ts/devbox 服务段 `:21-47,:56-91`、v20-P1 注记 `:38-39`、卷 `:148-149`） |
| A13 | 宿主探测钩子（ts-hosts 兼容格式 + 渲染刷新 + ENABLE_TAILSCALE 判空） | `solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:12-66` |
| A14 | 集成用例 TL1～TL5 与 SKIP 口径 | `solutions/devbox-dsh/tests/ts-lan.bats:1-54`；`tests/entry-matrix.bats:28-37`；`tests/v14-ts-sidecar.bats:24-27` |
| A15 | LAN 统一端口（Caddy WEB_PORT:8000） | `solutions/devbox-dsh/config/vpn/Caddyfile:209` |
| A16 | 节点名生成与双重持久化 | `develop/devbox/local/scripts/detect-env.sh:44-53,70` |
| A17 | 渲染函数本体与调用点 | `solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh:1-27`；`gen-services-md.sh:1-25`；`entrypoint.d/80-services.sh:11,31-40` |
| A18 | 网络口径与决策（端口矩阵/devbox-ts 细则/决策记录） | `docs/规范/02-网络方案.md` §6-§8 |
| A19 | TS 技术库契约与下沉清单 | `docs/规范/13.4-TS运维脚本库.md` §4.2/§6/§7/§8 |
| A20 | 方案目录全集（10 文件，无 tests/ docs/） | `ls solutions/devbox-ts/`（2026-12-14 勘查） |
| A21 | 部署壳备份单文件制（收集/tokens.tailscale/runtime_links/sites/deploy_state 内嵌/推送） | `develop/devbox/local/scripts/backup-credentials.sh:2-7,10-11,44-47,63-66,75,102-118,123-131` |
| A22 | deploy-state ts 段与渲染链 | `solutions/devbox-ssh/deploy-state.yaml.example:18,21-25,41`；`develop/devbox/local/scripts/detect-env.sh:44-53,67,70-72,90-92` |
| A23 | 身份卷与停机卷语义（L1～L3 影响实证） | `solutions/devbox-ts/docker-compose.yml:29-31`；`solutions/devbox-dsh/docker-compose.yml:36-37,148-149`；`develop/devbox/local/scripts/stop.sh:6,13,18-24`；`docs/规范/15` §4.2 |
| A24 | 部署壳备份通道（启动自动备份 + values 备份 index ts_hostname） | `develop/devbox/local/scripts/start.sh:56-59`；`backup-deploy-values.sh:5-8,63-86` |
| A25 | 部署壳叠加层端口发布（写法乙实装） | `develop/devbox/local/compose.local.yml:5-10,16-18` |

## 修订历史

| 版本 | 日期 | 修订人 | 修订说明 |
|---|---|---|---|
| v1.2 | 2026-12-14 | zeek.zhao | 新增「7 规范符合性」章：依据 docs/规范/20-解决方案统一设计规范.md v1.0 §5 检查单（六域 37 项）逐项取证判定（符合 15/差距 6/待整改 16，sidecar 形态部署/还原/备份面按待整改（待评估）判定并标注宿主栈归属），新增差距 GAP-11/GAP-12 登记于 GAP 文档；原「工程遗留问题」章顺延为第 8 章；头部版本注记同步更新 |
| v1.1 | 2026-12-14 | zeek.zhao | 拆分重构（需求方拍板六要素规范）：章序改为 1 原始需求 / 2 实现方式 / 3 架构设计 / 4 测试方法 / 5 部署方式 / 6 备份方式；原 §5 勘查拆分为 §2 实现方式与 §3 架构设计（接口契约并入 §3.4）；原 §7 部署形态、§9 测试顺移为 §5、§4；**新增 §6 备份方式**（勘查部署壳 `backup-credentials.sh` 单文件制 ts 字段、`backup-deploy-values.sh` index ts_hostname、deploy-state `tailscale:` 段与 detect-env 渲染链、身份卷与 `stop.sh` 卷删除语义、docs/规范/15 还原等级 L1～L4 对 TS 影响规范；新增待勘查 4 项）；原 §11 工程遗留问题 L1～L8 **全部迁出**至新建 `docs/GAP/GAP-005-devbox-ts-差距与待办.md`（差距总表 GAP-01～GAP-10 + 遗留展开 + 弥补路线），本章改一行引用；§1 保留需求原文照录、形态 A 三句条款化、序号表；规范性引用/术语降为前置节并更新引用点；附录 A 增补 A21～A25 备份链证据 |
| v1.0 | 2026-12-14 | zeek.zhao | 首版：归属形态 A（独立方案 + 附加组件 + 渲染归属归位）条款化为 §4.2 三条款；§5 勘查实况（file:line）；§6 调用矩阵；§7 部署形态与 features.tailscale 开关链；§8 接口契约（含 ts-hosts 兼容格式冻结）；§9 双口径测试；§10 全局需求序号表登记；§11 工程遗留问题 L1～L8 |
