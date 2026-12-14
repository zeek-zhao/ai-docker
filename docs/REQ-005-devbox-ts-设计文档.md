# REQ-005 devbox-ts 方案独立设计文档

| 条目 | 内容 |
|---|---|
| 文档编号 | REQ-005（全局需求序号表见 §10） |
| 方案目录 | `solutions/devbox-ts/` |
| 版本 | v1.0 |
| 日期 | 2026-12-14 |
| 状态 | 设计文档（归属形态 A 已由需求方拍板；§5 现状为勘查实证，§7/§8 目标条款中标注「待执行」者尚未实施） |
| 维护人 | zeek.zhao |
| 勘查基准 | 2026-12-14，仓库 `ai-docker-main`（main 工作区），`solutions/devbox-ts/` 全量 10 文件 + 宿主栈 `solutions/devbox-dsh/`、上游 `solutions/devbox-ssh/`、共享库 `common/ts/`、流水线 `.github/workflows/devbox-ts-build.yml` 专项勘查；证据均附 file:line |

> **诚实性声明**：本文档中「现状」均为 2026-12-14 勘查核实事实（附 file:line 证据）；「目标」「条款」为需求方已拍板的归属形态 A 设计与本文档对其的条款化，其中尚未落地的实现动作一律标注「待执行」并归入 §11 工程遗留问题。全文不含任何真实密钥值。

---

## 1 范围

### 1.1 本文档规定的内容

本文档是 devbox-ts 方案（`solutions/devbox-ts/`，Tailscale sidecar）的**独立设计文档**，规定：

a) 方案定位与边界（§4）：功能定位、归属形态 A 三句拍板的正式条款化（交付物独立 / 编排附加 / 渲染归属归位）、负面清单；
b) 架构与组件（§5）：镜像、入口、serve 配置、节点命名、工具脚本的勘查实况；
c) 方案间关系（§6）：与宿主栈（REQ-004）、被代理方（REQ-003/REQ-004）、上游共享库的调用矩阵；
d) 部署形态（§7）：sidecar 编排、`features.tailscale` 开关链、`TS_SERVE_CONFIG` 注入与关闭语义；
e) 接口契约（§8）：443 代理面、100.x IPv4、MagicDNS 短名、探测产物 `/run/devbox/dsh/ts-hosts` 兼容格式；
f) 测试与验证（§9）：镜像冒烟独立口径与 ts-lan.bats 集成口径；
g) 工程遗留问题（§11）：迁移待执行项与勘查发现的漂移登记。

### 1.2 适用对象

devbox-ts 方案的实现者、评审者、CI 维护者，以及宿主栈（devbox-dsh）编排的集成者。

### 1.3 不在范围

模型网关供给（REQ-002 magpie-gw）、MCP 供给（REQ-001 mcp-gw）、单体环境本体（REQ-003 devbox-ssh / REQ-004 devbox-dsh 的镜像与功能面）——见 §4.4 负面清单。

## 2 规范性引用文件

下列文件中的条款通过本文档的引用而成为本文档的条款。凡是不注日期的引用文件，其最新版本适用于本文档。

| 引用 | 文档 | 版本/状态 | 本文引用点 |
|---|---|---|---|
| [1] | `docs/00-文档管理规范.md` | ISO 文档族规范 | 文档结构（条款编号/修订历史） |
| [2] | `docs/01-镜像管理规范.md` | v3.1（三类镜像模型 + 镜像登记册） | §5.1 镜像与 digest 锁定、§7 部署形态 |
| [3] | `docs/02-网络方案.md` | v1.3 生效（§6 端口矩阵、§7.3 devbox-ts 细则、§8 决策记录） | §4.1 定位、§6.2 被代理方端口、§8.1/8.2 接口 |
| [4] | `docs/10-CI流水线设计.md`（含 10.1～10.5 子文档） | v2.1 设计（改造项待执行） | §9.1 独立 CI 口径 |
| [5] | `docs/13.4-TS运维脚本库.md` | TS 技术库（§4 现状盘点、§6 接口契约草案、§8 下沉清单） | §5.4、§6.3 上游依赖、§8.4 提取契约 |
| [6] | `docs/16-代码解决方案设计规范.md` | v1.0 草案 | 方案目录结构与交付物自治口径 |
| [7] | `docs/19-Key统一管理规范.md` | v1.0 生效 | §7 密钥注入面（TS_AUTHKEY 等，不入库） |
| [8] | `AGENTS.md`（仓库根） | 全局生效 | §3 术语遵循、脚本边界、测试随方案目录（§2.2 注记） |
| [9] | `docs/18-devbox-stack移除方案.md` | 编排面退役背景 | §6.1 宿主编排职责回归、§7.2 开关链承接 |

> 历史档：devbox-ts 组件曾隶属单体方案设计 SP-DVBOX-004（§6 章节号在其源码注释中沿用，如 `solutions/devbox-ts/dockerfiles/Dockerfile.ts:2`、`solutions/devbox-ts/docker-compose.yml:2`）；v19 拆分（IMG-LAYER-002，AGENTS.md §2.1）后 devbox-ts 独立成方案，本文档（REQ-005）为其现行设计事实源。

## 3 术语和定义

除遵循 `docs/01-方案总览.md` §3 及 AGENTS.md §7 既有术语外，本文档使用下列术语：

| 术语 | 定义 |
|---|---|
| **sidecar** | 与主容器共享网络栈（netns）的辅助容器；devbox-ts 方案的运行形态 |
| **宿主栈** | 承载编排语义的 compose 栈，本文中指 REQ-004 devbox-dsh 栈（含其部署壳 `develop/devbox/local/`） |
| **features.tailscale** | 宿主栈编排开关（目标态）：`true` 时编排 devbox-ts sidecar 入栈；`false` 时栈内无任何 ts 组件（零残留）。现状等价物见 §7.2 |
| **共享 netns** | 经 `network_mode: "container:<主容器>"` 或 `"service:<sidecar>"` 使两容器共用同一网络命名空间 |
| **443 代理面** | Tailscale serve 在 tailnet 侧暴露的 `https://443` 反向代理入口（`ts-serve.json` 定义） |
| **MagicDNS 短名** | 节点 MagicDNS FQDN 去尾点后的主机名形态（如 `devbox-svr.<tailnet>.ts.net`）；短域名提示即指此名 |
| **ts-hosts 产物** | `/run/devbox/dsh/ts-hosts` 探测产物文件：首行 100.x IPv4，次行 MagicDNS FQDN（兼容旧格式，§8.4） |
| **镜像冒烟（独立口径）** | devbox-ts 方案 CI 在**无宿主栈在场**条件下可完成的验证：shell 语法、compose config、镜像谱系校验（verify.sh 探针） |
| **集成口径（需宿主栈在场）** | ts-lan.bats 中依赖主容器与共享 netns 实况的用例；独立 CI 不执行，标注跳过条件 |
| **上游同步副本** | 上游官方镜像（`docker.io/tailscale/tailscale:stable`）经 mirror-sync 同步到本仓 GHCR 的副本，digest 锁定于 `solutions/devbox-ssh/config/mirrors.lock.json` |

## 4 方案定位与边界

### 4.1 功能定位（需求方口径）

> 基于 DSH 做加强，将 DSH 与 SSH 相关的所有服务通过其 IPv4 和短域名做代理，实现公网访问。

条款化：devbox-ts 方案为其所在宿主机提供**唯一的 Tailscale 接入面**——把同一共享 netns 内 SSH 服务（REQ-003 基座提供的 sshd/终端等）与 DSH 服务（REQ-004 应用层 Caddy 后的全部路由）聚合到 Tailscale 443 代理面，使 tailnet 内客户端可经 **100.x IPv4** 或 **MagicDNS 短域名**访问上述全部服务。与 `docs/02` §7.3「多台 devbox 机器各自可选拥有自己的 TS 接入（已确认）」、§8 决策「devbox-dsh 使用 devbox-ts（可选伴随部署，本机 TS 接入）」一致。

### 4.2 归属形态 A 总则（需求方拍板，2026-12-14）

需求方已拍板归属形态 **A：独立方案（交付物自治）+ 附加组件（编排语义）+ 渲染归属归位**。三句拍板结构条款化如下，为本方案归属关系的规范依据；§5 现状与条款的差距登记于 §11。

#### 4.2.1 条款一：交付物独立

devbox-ts 方案的交付物**自治**，不依附任何其他方案目录即可构建、验证、发布：

a) **镜像**：镜像定义（`dockerfiles/Dockerfile.ts`）与分层清单（`layered/config/layers.yaml`）归本方案；Tailscale 组件来源为上游同步副本 + digest 锁定（目标态，见 §5.1 与 §11-L6 双轨现状）；
b) **workflow**：仓库根流水线 `devbox-ts-build.yml` 归本方案（一目录一工作流，AGENTS.md §2.1），paths 监听本方案目录与上游基座目录（`.github/workflows/devbox-ts-build.yml:6-13`），独立完成 validate→build→verify→GC 全链；
c) **tests**：测试用例（`ts-lan.bats` 等）归本方案 `tests/`（AGENTS.md §2.2「测试随方案目录，无例外」）；集成用例标注「需宿主栈在场」，独立 CI 只跑镜像冒烟（§9）。**现状 ts-lan.bats 尚在宿主方案 `solutions/devbox-dsh/tests/ts-lan.bats`，迁移待执行（§11-L2）。**

#### 4.2.2 条款二：编排附加（optional sidecar）

devbox-ts 容器**不自带常驻编排地位**，由宿主栈（REQ-004 devbox-dsh 的 compose）以 `features.tailscale` 开关编排为 **optional sidecar**：

a) 开关开启：sidecar 与主容器共享 netns；**端口发布一律写在 devbox-ts 服务上**（共享 netns 模式下网络栈持有者发布端口——`develop/devbox/local/compose.local.yml:9-11` 注记与 `docs/02` 既有口径一致）；
b) 开关关闭（`features.tailscale=false`）：宿主栈内**无 ts 零残留**——不声明 ts 服务、不注入 TS 环境变量、不渲染 TS 卡片（联动 §4.2.3 c）、不留 ts 卷；
c) devbox-ts 方案自带的 `docker-compose.yml`（`solutions/devbox-ts/docker-compose.yml`）是方案**独立部署样例/自包含交付物**，不构成宿主栈编排事实源；宿主栈编排以 REQ-004 栈 compose 为准（现状双形态漂移登记 §11-L5）。

#### 4.2.3 条款三：渲染归属归位

TS 信息卡的生成函数**所有权归 devbox-ts 方案**：

a) **owner = devbox-ts 方案 `tools/runtime/`**：TS 首页卡（HomePage services.yaml 中 TS 相关条目）、短域名提示、100.x IP 提示的生成函数归本方案；
b) **宿主方案部署时调用**：宿主栈（REQ-004）部署/入口脚本按需调用上述函数完成渲染；宿主不改写其逻辑；
c) **关闭降级**：`features.tailscale=false` 时宿主只渲染 LAN 卡（100.x/短域名提示不出现）；
d) **测试归属**：`ts-lan.bats` 留本方案，其中「需宿主栈在场」的集成用例显式标注（§9.2）；独立 CI 只跑镜像冒烟（§9.1）；
e) **现状**：渲染函数仍在 `solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh`（IMG-V21-GHP v2.0）与 `gen-services-md.sh`（IMG-V21-GSM v1.0）内（勘查 `solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh:1-10`、`gen-services-md.sh:1-10`），调用点在上游入口 `solutions/devbox-ssh/entrypoint.d/80-services.sh:11,31-40` 与宿主钩子 `solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:60-66`——**迁移待执行，挂 T-19 域（§11-L1）**。

### 4.3 归属形态 A 的判定准则

任何关于 devbox-ts 代码/配置归属的争议按下列次序判定：

| 判定问题 | 归属 |
|---|---|
| 只服务 Tailscale 网络面（镜像差量、serve、节点命名、探测/清理、TS 卡渲染） | devbox-ts（REQ-005） |
| 服务编排与开关（compose 声明、features 开关链、端口发布、依赖顺序） | 宿主栈 devbox-dsh（REQ-004） |
| 通用 TS 脚本素材（API 封装、判定纯函数、状态提取） | `common/ts/`（docs/13.4，TS-1～TS-4 下沉对象） |

### 4.4 边界（负面清单）

devbox-ts 方案**只做 TS 网络面与代理通道**，明确不做：

| 不做 | 归属 | 依据 |
|---|---|---|
| 模型网关（模型 API/MCP hub 转发面） | REQ-002 magpie-gw（TS 域名聚合路径分流在 magpie 侧） | `docs/02` §7.1 |
| MCP 供给（MCP servers stdio 安装/注册） | REQ-001 mcp-gw | 序号表 §10 |
| 单体环境本体（SSH 基座、Caddy、DSH 应用、首页/凭据视图本体） | REQ-003 devbox-ssh / REQ-004 devbox-dsh | AGENTS.md §2.1 v19 拆分 |
| 部署编排面（两阶段部署、manifest 开关） | 已随 devbox-stack-kit 移除退役，职责回归部署壳/使用方（`docs/02` §7.3、`docs/18`） | §7.2 承接 |

## 5 架构与组件（勘查实况，2026-12-14）

### 5.1 镜像（Dockerfile.ts + 分层清单）

**现状（双轨，差异登记 §11-L6）**：

a) 本方案镜像 `devbox-ts` 为单层链 `ts`（`solutions/devbox-ts/layered/config/layers.yaml:8`），`FROM ${SSH_IMAGE_REF}` 经共享引擎 `from_external: devbox:ssh` digest 固定（`layers.yaml:11-12`；`dockerfiles/Dockerfile.ts:7-8` `ARG SSH_IMAGE_REF; FROM ${SSH_IMAGE_REF}`），继承 REQ-003 ssh 内容层（含主容器检测钩子 `70-tailscale.sh`，`Dockerfile.ts:5` 注记）；
b) Tailscale 组件以官方 stable 二进制直装进内容层：`TAILSCALE_VERSION=1.106.4` 锁定（`layers.yaml:15`；`Dockerfile.ts:9`），`pkgs.tailscale.com` 下载 4 次重试失败即败（`Dockerfile.ts:12-22`）；
c) 镜像差量 COPY 四件：`ts-entrypoint.sh`、`config/ts-serve.json`（落 `/opt/devbox/ts/config/`）、`ts-cleanup.sh`、`ts-extract-hosts.sh`（落 `/usr/local/share/devbox/tools/runtime/`）（`Dockerfile.ts:24-26`），`ENTRYPOINT` 指向 sidecar 入口（`Dockerfile.ts:31`）；
d) **上游同步副本轨（宿主栈在用）**：`docker.io/tailscale/tailscale:stable` → 同步副本 `stable-20261208-1604`，digest `sha256:72c1e19e0aedca96b8533bbb0b4368564410ff20b17e53b804eb6c1f04a31be4`，登记于 `solutions/devbox-ssh/config/mirrors.lock.json:2-8`（synced_at 2026-12-08）；宿主栈 compose 内嵌 devbox-ts 服务消费该副本（`solutions/devbox-dsh/docker-compose.yml:53` 注记「digest 锁定见 mirrors.lock.json」）。

**目标态（条款 4.2.1 a）**：镜像 Tailscale 组件来源统一为上游同步副本 + digest 锁定，与本仓镜像登记册（`docs/01`）联动；双轨合一待执行。

### 5.2 入口与 serve（ts-entrypoint.sh + ts-serve.json）

a) sidecar 入口职责链：`tailscaled` 常驻（state 卷持久化）→ authkey 登录（30 次×10s 重试）→ `tailscale serve --config` 生效 → 可选孤儿设备清理常驻（`solutions/devbox-ts/dockerfiles/ts-entrypoint.sh:22-52`）；未设 `TS_AUTHKEY` 时仅启动 tailscaled 等待外部登录（`ts-entrypoint.sh:47`）；
b) **`TS_SERVE_CONFIG` 代理面**：默认 `/opt/devbox/ts/config/ts-serve.json`（`ts-entrypoint.sh:18`；compose 注入 `solutions/devbox-ts/docker-compose.yml:22`），配置内容 `https://443` → `Proxy: http://127.0.0.1:8000`，`AllowFunnel: https:443=false`（`solutions/devbox-ts/config/ts-serve.json:3-13`）——即 **443 → 共享 netns 内 Caddy :8000**（`WEB_PORT` 默认 8000，`solutions/devbox-dsh/config/vpn/Caddyfile:209` `:{$WEB_PORT:8000}`；证书由 Tailscale 自动管理，`ts-entrypoint.sh:37` 注记）。
   > 勘查注记：任务口径曾表述「443→8080」；实况为 443→8000（ts-serve.json 与 Caddyfile 双证据），文档以实况为准；端口基线漂移（docs/02 记 9999）登记 §11-L4。

### 5.3 节点名与 dns/hostname 管理

a) 节点名 `TS_NODE_NAME` 首启由 detect-env 生成并持久化：`node = f"devbox-{h}-{uuid.uuid4().hex[:6]}"`（`develop/devbox/local/scripts/detect-env.sh:53`，即 `devbox-<宿主短名>-<6 位随机>`），写入部署 `.env`（`detect-env.sh:70`）；
b) 容器内 MagicDNS 反查：宿主侧钩子等待共享 netns 内 `tailscale0` 就绪 → 取 100.x → 经 Resolver `100.100.100.100` PTR 反查 FQDN（5 次×3s 退避）→ 无 nslookup 时回落 `TS_HOSTNAME + MAGICDNS_SUFFIX` 拼装（`solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:20-45`）；
c) 方案独立 compose 侧：`--accept-dns=false` 上线（`ts-entrypoint.sh:31`），`TS_EXTRA_ARGS` 默认 `--accept-routes`（`docker-compose.yml:24`）。

### 5.4 工具脚本（tools/runtime/，2 件）

| 脚本 | 契约要点 | 证据 |
|---|---|---|
| `ts-cleanup.sh` | RT-004 v2.0：`<host> [--loop]`（loop 每 6h）；孤儿四条判定（devbox 前缀 + ≠目标名 + ≠Self + connected=false 且 lastSeen>24h，`TS_ORPHAN_MAX_AGE_H` 可调）；凭证 `TAILSCALE_API_KEY` env → `TS_API_KEY_FILE`；无 key 跳过不阻塞；401/403/5xx 分类跳过 | `solutions/devbox-ts/tools/runtime/ts-cleanup.sh:9-63`；docs/13.4 §4.2 |
| `ts-extract-hosts.sh` | TS-3 薄壳：本体已下沉 `common/ts/extract-hosts.sh`（docs/13.4 §8 TS-3 已落地 2026-12-14），本壳仅做仓库相对定位转发（参数/退出码透传，`exec`） | `solutions/devbox-ts/tools/runtime/ts-extract-hosts.sh:2-5` |

状态提取本体契约：stdin=status JSON，jq 取 Self IPv4（仅 `.` 点分）+ `DNSName` 去尾点；`--peers` 额外含在线 peer（`common/ts/extract-hosts.sh:6-17`）。

### 5.5 渲染函数现状（归属条款 4.2.3 e 的实证）

a) 生成函数本体在上游方案：`gen-homepage-yaml.sh`（v21 HomePage services.yaml 生成，两层组→服务结构，icon mdi-*，href 取值链 CADDY_HOSTS 首项 → LAN_IP → 127.0.0.1，`solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh:1-27`）；`gen-services-md.sh`（v21 SERVICES.md 凭据视图，纯化版无 Magpie/Tailscale/DSH 段，`solutions/devbox-ssh/tools/runtime/gen-services-md.sh:1-25`）；
b) 调用点两处：上游入口 `80-services.sh`（`solutions/devbox-ssh/entrypoint.d/80-services.sh:11,31-40`）与宿主 TS 钩子（探测成功后异步刷新，`solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:60-66`）；
c) TS 维度的渲染素材来自 ts-hosts 产物与 `TS_HOSTNAME`/`MAGICDNS_SUFFIX`/`ENABLE_TAILSCALE`/`LAN_IP` 环境面（`solutions/devbox-dsh/docker-compose.yml` devbox 服务 environment 段：`TS_HOSTNAME`「仅供 SERVICES 文案/渲染读取」、`MAGICDNS_SUFFIX`「卡 3 FQDN 拼装（70-tailscale 回退）」、`LAN_IP`「卡 1 生成用」）；
d) **无 TS 专属生成函数独立存在于 devbox-ts `tools/runtime/`**——按条款 4.2.3，TS 首页卡/短域名/IP 提示生成函数迁入本方案为待执行项（§11-L1，T-19 域）。

### 5.6 方案目录清单（勘查全集）

`solutions/devbox-ts/` 实存 10 文件：`config/ts-serve.json`、`deploy-state.yaml.example`、`docker-compose.yml`、`dockerfiles/Dockerfile.ts`、`dockerfiles/ts-entrypoint.sh`、`layered/config/layers.yaml`、`layered/verify.sh`、`scripts/build.sh`、`tools/runtime/ts-cleanup.sh`、`tools/runtime/ts-extract-hosts.sh`。**无 `tests/`、无 `docs/` 目录**（勘查 ls 实证）——目标态补齐属 §11-L1/L2 迁移域。

## 6 方案间关系

### 6.1 关系总览

| 关系 | 对端 | 语义 |
|---|---|---|
| 宿主（编排方） | **REQ-004 devbox-dsh 栈**（compose + 部署壳 `develop/devbox/local/`） | 以 `features.tailscale` 开关把 devbox-ts 编排为 optional sidecar（条款 4.2.2）；编排职责自 devbox-stack-kit 移除后回归部署壳/使用方（`docs/02` §7.3、`docs/18`） |
| 被代理方 ① | REQ-003 devbox-ssh 全部服务端口 | sshd/终端等 SSH 面（基座内容层继承自 `devbox:ssh`，`layers.yaml:12`） |
| 被代理方 ② | REQ-004 devbox-dsh 全部服务端口 | Caddy 统一入口 `:{$WEB_PORT:8000}`（`Caddyfile:209`）及其 `/dsh/`、`/magpie/`、`/console`、`/v1/*` 等路由面 |
| 上游依赖 ① | `common/ts/extract-hosts.sh`（docs/13.4 TS-3 已落地） | 状态提取本体；方案内留 POSIX 薄壳（§5.4） |
| 上游依赖 ② | `common/layered-image-build/` 共享分层构建引擎 | `scripts/build.sh:10,20` 委托 `build-layer.sh devbox-ts`；CI 谱系校验（§9.1） |
| 上游依赖 ③ | `solutions/devbox-ssh/config/mirrors.lock.json` | tailscale 同步副本 digest 锁定事实源（§5.1 d） |
| 上游依赖 ④ | `devbox:ssh` 滚动别名（REQ-003 构建产物） | `FROM` 基座；CI `wait-digest.sh` 最长 40 分钟等待（`.github/workflows/devbox-ts-build.yml:60-62`） |
| 平行方案 | magpie-gw 的 magpie-ts | **无任何关系**：每台机器至多一个 devbox-ts 实例，独立身份卷与节点名（`docs/02` §7.3） |

### 6.2 调用矩阵（谁调用谁的什么）

| 调用方（owner） | 被调物 | 方向 | 契约点 | 现状 |
|---|---|---|---|---|
| 宿主栈 compose（REQ-004） | devbox-ts 镜像（`TS_IMAGE` 注入） | 宿主 → 本方案 | 镜像 tag/digest 经 `.env`（`docker-compose.yml:15` 注记「内容寻址 tag 经 .env 注入（build.sh 产出）」） | 在用（双形态，§11-L5） |
| 宿主栈入口钩子（REQ-004 `70-tailscale.sh`） | ts-hosts 探测 + gen-* 渲染刷新 | 宿主 → 产物/上游函数 | `/run/devbox/dsh/ts-hosts` 兼容格式（§8.4） | 在用（`70-tailscale.sh:20-66`） |
| 宿主部署/入口脚本（REQ-004/REQ-003） | TS 卡/短域名/IP 提示生成函数 | 宿主 → **本方案 tools/runtime/**（目标态） | 条款 4.2.3 b；函数名与签名迁移时冻结 | 待执行（§11-L1） |
| 本方案 sidecar 入口 | 共享 netns 内 Caddy :8000 | 本方案 → 宿主服务 | `ts-serve.json` Proxy（§5.2 b） | 在用 |
| 本方案 `ts-cleanup.sh` | Tailscale Admin API | 本方案 → 外部 | Bearer/文件凭证、无 key 跳过（§5.4） | 在用 |
| 本方案 CI（devbox-ts-build） | `devbox:ssh` digest、共享引擎、`common/ts` | CI → 上游 | `wait-digest.sh` 2400s；paths 监听上游（§9.1） | 在用 |

### 6.3 镜像依赖链位置

按 AGENTS.md §2.1：`devbox-ts → devbox-ssh:ssh`（内容层继承）；宿主链 `devbox-dsh → devbox-ssh:ssh`。本方案不反向进入任何方案的 FROM（无人以 devbox-ts 为基座）。

## 7 部署形态

### 7.1 sidecar 编排（目标条款）

宿主栈（REQ-004 devbox-dsh compose）声明 devbox-ts 为 optional sidecar：

a) **共享 netns**：sidecar 与主容器共用网络栈；netns 持有与端口发布的搭配在两种等价写法中由宿主栈统一拍板并全栈一致（现状两种写法并存，§11-L5）：
   - 写法甲（本方案自带样例，`solutions/devbox-ts/docker-compose.yml:18`）：sidecar `network_mode: "container:<主容器>"`，主容器（REQ-003/004 栈）持端口发布；
   - 写法乙（宿主栈现用，`solutions/devbox-dsh/docker-compose.yml` devbox 服务 `network_mode: "service:devbox-ts"`）：主容器挂 sidecar，**端口发布写在 devbox-ts 服务上**（compose 头注 D1/D3，`ports` 8000/2222）；
b) 条款 4.2.2 a 拍板口径为**端口发布写在 devbox-ts**（即写法乙语义）；本方案自带 compose 样例按此对齐为待执行项（§11-L5）；
c) **身份卷**：`ts-state`（tailscaled state）持久化，重建容器不掉登录、不变 100.x（`solutions/devbox-ts/docker-compose.yml:29-31`；宿主栈 `tailscale-state` 卷同语义）；
d) **启动顺序**：sidecar 就绪先于主容器健康判定（宿主栈 `depends_on: service_healthy` + `tailscale status` healthcheck，`solutions/devbox-dsh/docker-compose.yml` devbox-ts/devbox 服务段）。

### 7.2 features.tailscale 开关链（目标条款；落地待执行）

a) **开关定义**：宿主栈唯一开关 `features.tailscale`（bool）。`true`：§7.1 全量生效；`false`：栈内零残留（条款 4.2.2 b）——不声明 ts 服务、不注入 `TS_*` 环境变量、不挂 ts 卷、不渲染 TS 卡（联动条款 4.2.3 c）；
b) **开关链**：`features.tailscale`（宿主栈唯一事实源）→ compose 条件声明 → `ENABLE_TAILSCALE` 环境面（主容器探测钩子开关，现值语义不变）→ 渲染开关（TS 卡 vs 仅 LAN 卡）；
c) **现状**（勘查）：宿主栈 compose **无条件内嵌 devbox-ts 服务**（`solutions/devbox-dsh/docker-compose.yml` devbox-ts 服务段，无 features 段）；等价开关仅有主容器环境变量 `ENABLE_TAILSCALE`（默认 1，`docker-compose.yml` devbox environment 段「v14 sidecar=1」注记）与探测钩子 `ENABLE_TAILSCALE` 判空（`70-tailscale.sh:14` `if [ "$ENABLE_TAILSCALE" = "1" ]`）；`features` 键全仓 compose/yaml 勘查**无命中**。开关链落地**待执行**（§11-L3）；
d) 承接说明：原 devbox-stack-kit manifest 开关已随移除退役（`docs/02` §7.4、`docs/18`），`features.tailscale` 为其职责在宿主栈内的替代承接，不复活两阶段部署。

### 7.3 TS_SERVE_CONFIG 注入

a) 配置文件随镜像自包含：`/opt/devbox/ts/config/ts-serve.json`（镜像内 COPY，`Dockerfile.ts:25`；compose 注入路径环境变量，`docker-compose.yml:22`），部署免 bind（`Dockerfile.ts:4` 注记「镜像自包含，部署免 bind」）；
b) 注入时序：登录成功后 `serve --config` 才生效（`ts-entrypoint.sh:38-45`）；配置缺失仅告警可手动重跑（`ts-entrypoint.sh:43`）；
c) 宿主栈旁注：宿主栈当前实现注明「TS_SERVE_CONFIG 文件机制在 tailscale 1.104.x 已失效，serve 443→Caddy 改由 deploy-up.sh 部署后钩子以 CLI 设置（配置持久化于 tailscale-state 卷）」（`solutions/devbox-dsh/docker-compose.yml` devbox-ts 服务 v20-P1 注记）——两轨 serve 机制差异登记 §11-L6，统一口径随双轨合一裁决。

### 7.4 关闭语义（features.tailscale=false）

栈内交付物收敛为：REQ-003/REQ-004 本体 + LAN 入口（`https://<机IP>:<WEB_PORT>`，`docs/02` §6「本地/宿主 IP 统一端口」）；对外的 TS 443 代理面、100.x、MagicDNS 短名提示全部不出现；渲染面只保留 LAN 卡（条款 4.2.3 c）。验收断言：栈 `compose config` 输出不含 ts 服务键、容器清单无 ts 容器、`/run/devbox/dsh/ts-hosts` 无 TS 行写入、HomePage services.yaml 无 TS 卡条目。

### 7.5 密钥注入面（引用 docs/19）

| 密钥 | 注入 | 约束 |
|---|---|---|
| `TS_AUTHKEY` | `.env`（本地，不入库）；compose `:?` 必填断言（`solutions/devbox-ts/docker-compose.yml:20`） | 缺省仅启动 tailscaled 等待外部登录（`ts-entrypoint.sh:47`） |
| `TAILSCALE_API_KEY` / `TS_API_KEY_FILE` | env / 渲染产物文件（清理功能） | 无 key 跳过不阻塞（`ts-cleanup.sh:37-45`） |
| 示例占位 | `solutions/devbox-ts/deploy-state.yaml.example`（占位值 `xxxx`） | 真实值零入库；本文档全文无真实密钥 |

## 8 接口契约

### 8.1 443 代理面

| 项 | 契约 | 证据 |
|---|---|---|
| 入口 | `https://<100.x>:443`（tailnet 内；`AllowFunnel: https:443=false`，不对公网 Funnel 开放） | `solutions/devbox-ts/config/ts-serve.json:11-13` |
| 反代目标 | `http://127.0.0.1:8000`（共享 netns 内 Caddy `:{$WEB_PORT:8000}`） | `ts-serve.json:6`；`Caddyfile:209` |
| 证书 | Tailscale 自动管理（serve 内建），与 LAN 面 Caddy 自签证书互不影响 | `ts-entrypoint.sh:37`；`docs/02` §8「LAN 证书 CA 自签」 |
| 覆盖面 | 被代理方 = §6.1 REQ-003/REQ-004 全部服务端口（Caddy 单一上游聚合全部路由） | 条款 4.1 |

### 8.2 100.x IPv4

a) tailnet 地址段 `100.64.0.0/10`（CGNAT）；探测仅取点分 IPv4，排除 IPv6（`common/ts/extract-hosts.sh:7,15` `select(type=="string" and contains("."))`）；
b) 获取路径：共享 netns 内 `ip -4 addr show tailscale0` 提取（`70-tailscale.sh:26`）；容器内 NO_PROXY 已含 `100.64.0.0/10`（`solutions/devbox-dsh/docker-compose.yml` NO_PROXY 段）。

### 8.3 MagicDNS 短名

a) 节点名规范 `devbox-<宿主短名>-<6 位随机>`（`detect-env.sh:53`），首启生成持久化，重建不变（§5.3）；
b) FQDN 形态 `<节点名>.<tailnet>.ts.net`，对用户呈现的「短域名」= FQDN（去尾点）；解析优先 MagicDNS Resolver `100.100.100.100` PTR 反查，回落 `TS_HOSTNAME + MAGICDNS_SUFFIX` 拼装（`70-tailscale.sh:33-42`）；
c) 容器内 `--accept-dns=false`（不消费 MagicDNS 做本机解析，仅对外提供），`ts-entrypoint.sh:31`。

### 8.4 探测产物 /run/devbox/dsh/ts-hosts（兼容格式）

a) **格式（冻结，下游零改动承诺）**：首行 100.x IPv4，次行 MagicDNS FQDN（可缺省）；写 `/run/devbox/dsh/ts-hosts`，完成标记 `/run/devbox/dsh/ts-hosts.done`，重启窗口缓存 `/var/lib/devbox/ts-hosts.cache`（`70-tailscale.sh:12-13` 注记「兼容旧格式：100.x 行 + FQDN 行 → 下游 gen-services-md.sh / gen-homepage-yaml.sh / 60-dsh.sh 无需改动」；`70-tailscale.sh:48-62` 实写与缓存回落）；
b) 消费方：入口矩阵测试 M3（`solutions/devbox-dsh/tests/entry-matrix.bats:28-29,37` 以 `^100\.[0-9]+\.[0-9]+\.[0-9]+$` 行提取）、v14-ts-sidecar 用例（`tests/v14-ts-sidecar.bats:24-27` 校验 IPv4 行 + 非 100.x 行并存）、渲染刷新链（§5.5 b）；
c) 变更约束：本格式为跨方案兼容契约，任何调整须同步 §11-L1 渲染迁移与下游消费方，并升版本文档。

## 9 测试与验证

### 9.1 独立口径（镜像冒烟；无宿主栈在场）

devbox-ts 方案独立 CI（`devbox-ts-build.yml`）只跑镜像冒烟，全部用例不要求宿主栈：

| 阶段 | 内容 | 证据 |
|---|---|---|
| validate | `bash -n` 全方案 shell（find 含 `common/ts`、`common/layered-image-build`）；引擎单测 `engine.bats`；`docker compose config --quiet`（`TS_IMAGE/TS_AUTHKEY/TS_NODE_NAME` 注入 dummy 值） | `.github/workflows/devbox-ts-build.yml:33-44` |
| build | `wait-digest.sh "ghcr.io/<owner>/devbox:ssh" 2400` 等上游；共享引擎构建（FROM digest 固定，命中 SKIP）；feature 分支 `ALIAS_PUSH=0` 不抢 main 滚动别名 | 同上 `:60-68` |
| 谱系校验 | `verify.sh devbox-ts all` 七项探针：tailscale/tailscaled 可执行、ts-serve 配置在镜像、sidecar 入口可执行、ts-cleanup 工具在镜像、上游 ssh 层边界保留（`entrypoint.sh`+`auth-gate`）、上游检测钩子继承（`70-tailscale.sh`）——任一失败 exit 1 不推滚动别名 | `solutions/devbox-ts/layered/verify.sh:13-23`；workflow `:70-71` |
| GC | 时间版本保留 3（`gc-tags.sh KEEP=3`） | workflow `:73-79` |

### 9.2 集成口径（ts-lan.bats；需宿主栈在场）

`ts-lan.bats`（TL1～TL5）归属本方案（条款 4.2.3 d），其中需宿主栈/真机环境的用例显式标注：

| 用例 | 断言 | 环境要求（标注口径） |
|---|---|---|
| TL1 | ts-extract-hosts 解析样例 status：输出 100.x IPv4 + MagicDNS 去尾点，排除 IPv6/尾点 | **独立可跑**（纯 stdin 样例） |
| TL2 | ts-hosts/cache 至少一文件含 100.x | 需宿主栈在场 + TS 接入；无凭证环境 SKIP |
| TL3 | ts-hosts 内 IPv4 全部为合法 100.x/64 段 | 需宿主栈在场；无产物 SKIP |
| TL4 | 第二台 TS 设备经 100.x 访问 /healthz 得 200 | **需真机第二台 TS 设备**；无环境 SKIP（`ts-lan.bats:5-6` 注记「TL4 真机 100.x 可达需第二台 TS 设备，无环境时 SKIP 并写明原因……不声称通过」） |
| TL5 | （既有收集/格式断言，随迁移一并复核归属） | 随用例本体 |

> 现状：`ts-lan.bats` 实存于 `solutions/devbox-dsh/tests/ts-lan.bats`（TL1 见 `:17-23`，TL2 `:25-33`，TL3 `:35-52`，TL4 `:54-`）；迁入 `solutions/devbox-ts/tests/` 待执行（§11-L2），迁移时保留 SKIP 口径与「不声称通过」诚实性约束。

### 9.3 验收准则（本文档条款的自检点）

| 条款 | 验收断言 | 状态 |
|---|---|---|
| 4.2.1 a | 镜像单方案可构建（CI build 绿）；Tailscale 来源单轨化 | 镜像构建链在用；单轨化待执行（§11-L6） |
| 4.2.2 | `features.tailscale=false` 时 §7.4 四项断言全过 | 开关链待执行（§11-L3） |
| 4.2.3 | TS 卡生成函数物理位于 `solutions/devbox-ts/tools/runtime/`，宿主仅调用 | 待执行（§11-L1） |
| 8.4 | ts-hosts 格式兼容（下游零改动） | 在用（`70-tailscale.sh:12` 注记成立） |

## 10 与需求序号映射

### 10.1 全局需求序号表

| 序号 | 方案 | 方案目录 | 设计文档 |
|---|---|---|---|
| REQ-001 | mcp-gw（MCP 供给网关） | `solutions/mcp-gw/` | REQ-001 设计文档（另册） |
| REQ-002 | magpie-gw（Magpie 独立网关） | `solutions/magpie-gw/` | REQ-002 设计文档（另册） |
| REQ-003 | devbox-ssh（SSH 基座 + 部署编排面） | `solutions/devbox-ssh/` | REQ-003 设计文档（另册） |
| REQ-004 | devbox-dsh（DSH 应用层，宿主栈） | `solutions/devbox-dsh/` | REQ-004 设计文档（另册） |
| **REQ-005** | **devbox-ts（Tailscale sidecar，本方案）** | `solutions/devbox-ts/` | **本文档** |

> 注：全仓 2026-12-14 勘查 `REQ-00` 前缀无既有命中——本序号表由本批设计文档族（REQ-001～REQ-005）建立，本文档为 REQ-005 的登记与事实源。方案目录与 AGENTS.md §2.1 名册一致。

### 10.2 本文档映射

| 项 | 值 |
|---|---|
| 本文档 = | REQ-005（devbox-ts）设计文档 v1.0 |
| 需求归属 | §4.1 功能定位（需求方口径原文为唯一需求陈述）；§4.2 归属形态 A（需求方拍板） |
| 历史档 | SP-DVBOX-004 §6（拆分前章节号，源码注释沿用）；v19 拆分 IMG-LAYER-002（AGENTS.md §2.1） |

## 11 工程遗留问题（末章）

> 本章独立登记：归属形态 A 条款与勘查现状的差距、迁移待执行项、漂移实证。全部条目**未实施**；除 L1 已挂任务域外，其余落地批次待排（需求方确认后纳入任务域）。

| 编号 | 问题 | 现状证据 | 目标 / 动作 | 状态 |
|---|---|---|---|---|
| **L1** | **渲染函数迁移（挂 T-19 域）**：TS 首页卡/短域名/IP 提示生成函数 owner 应为本方案 `tools/runtime/`（条款 4.2.3 a），实际生成函数仍在上游方案 | `solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh:1-10`、`gen-services-md.sh:1-10`；调用点 `solutions/devbox-ssh/entrypoint.d/80-services.sh:11,31-40`、`solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:60-66` | 迁移待执行 **T-19 域**：抽出 TS 卡/短域名/IP 提示生成函数入 `solutions/devbox-ts/tools/runtime/`（冻结 ts-hosts 输入契约 §8.4），宿主部署时调用；`features.tailscale=false` 宿主只渲染 LAN 卡；本方案补 `docs/` 文档族 | **待执行（T-19）** |
| **L2** | **tests 归属迁移**：条款 4.2.1 c/4.2.3 d 规定 ts-lan.bats 留本方案，实际在宿主方案 | `solutions/devbox-dsh/tests/ts-lan.bats`（全仓 find 唯一实存；本方案无 `tests/` 目录，§5.6） | `git mv` 至 `solutions/devbox-ts/tests/`（保留历史），标注「需宿主栈在场」集成用例（§9.2 表），独立 CI 只跑镜像冒烟（§9.1 口径不变）；同步 AGENTS.md §2.2 与宿主方案测试名册 | 待执行 |
| **L3** | **features.tailscale 开关链落地**：宿主栈 compose 无条件内嵌 devbox-ts 服务，无 features 段；等价开关仅 `ENABLE_TAILSCALE` 环境面 | `solutions/devbox-dsh/docker-compose.yml` devbox-ts 服务段无条件声明；`70-tailscale.sh:14` `ENABLE_TAILSCALE` 判空；全仓 compose/yaml `features` 键无命中（grep 勘查） | 宿主栈（REQ-004）落地开关链 §7.2 b：features → compose 条件声明 → ENABLE_TAILSCALE → 渲染开关；零残留验收 §7.4 | 待执行（宿主栈域，REQ-004 联动） |
| **L4** | **端口基线漂移**：docs/02 §6 终版口径 devbox-dsh 本地统一端口 9999；实况 compose/Caddy/ts-serve 默认 8000（`WEB_PORT:8000`） | `docs/02` §6「9999 devbox-dsh」vs `solutions/devbox-dsh/config/vpn/Caddyfile:209` `:{$WEB_PORT:8000}`、`solutions/devbox-ts/config/ts-serve.json:6` Proxy 8000、`solutions/devbox-dsh/docker-compose.yml` `WEB_PORT:-8000` | 统一端口基线（9999 或 8000 择一，需求方批示），同步 docs/02、compose 默认值、ts-serve.json 注释 | 待确认（需求方 D 批示） |
| **L5** | **双 compose 形态漂移**：本方案自带 compose 与宿主栈 compose 的 netns 挂接方向相反 | 甲：sidecar 挂主容器 `network_mode: "container:${UPSTREAM_CONTAINER:-devbox-ssh}"`（`solutions/devbox-ts/docker-compose.yml:18`）；乙：主容器挂 sidecar `network_mode: "service:devbox-ts"` + 端口发布在 devbox-ts（`solutions/devbox-dsh/docker-compose.yml`） | 条款 4.2.2 拍板写法乙语义（端口发布写在 devbox-ts）；本方案自带 compose 样例对齐或显式降格为「独立部署样例（非宿主编排事实源）」二选一，随 REQ-004 裁决 | 待执行 |
| **L6** | **Tailscale 组件来源双轨 + serve 机制双轨**：本方案镜像为内容层 + pkgs.tailscale.com 二进制直装（1.106.4 版本锁）；宿主栈内嵌 ts 服务为官方镜像同步副本（digest 锁定）；serve 侧宿主栈注记 1.104.x 文件机制失效改 CLI 钩子，本方案 ts-serve.json 文件机制在用 | `layers.yaml:15`+`Dockerfile.ts:12-22`（二进制轨）；`solutions/devbox-ssh/config/mirrors.lock.json:2-8`（副本轨，stable-20261208-1604）；`solutions/devbox-dsh/docker-compose.yml` v20-P1 注记（CLI 轨）vs `ts-entrypoint.sh:38-45`（文件轨） | 按条款 4.2.1 a 单轨化：组件来源统一上游同步副本 + digest 锁定；serve 机制按 tailscale 实测版本裁决（文件 vs CLI），裁决前两轨各自有效、不互删 | 待执行（随镜像升版批次） |
| **L7** | **上游 common/ts 下沉未完**（TS-1/TS-2/TS-4 待确认，双口径漂移风险在 magpie-gw 侧）；本方案仅 TS-3 已落地（薄壳） | docs/13.4 §8 TS-1/TS-2/TS-4「待确认」、TS-3「已落地（2026-12-14）」；`ts-extract-hosts.sh:2-5` 薄壳 | 随 docs/13.4 批次二推进；本方案作为引用方在册（docs/13.4 §7）不重复登记动作 | 上游域跟踪 |
| **L8** | **本方案文档族缺失**：`solutions/devbox-ts/docs/` 不存在（§5.6 勘查），功能矩阵/风险登记/变更记录无落点 | `ls solutions/devbox-ts/` 实证（10 文件无 docs） | 随 L1/L2 迁移补齐方案内 docs/（编号顺延，遵守 docs/00 规范） | 待执行 |

## 附录 A 勘查证据索引

| # | 证据 | 位置 |
|---|---|---|
| A1 | 镜像定义（ARG SSH_IMAGE_REF/FROM、版本锁、COPY、ENTRYPOINT） | `solutions/devbox-ts/dockerfiles/Dockerfile.ts:7-31` |
| A2 | 分层清单（chain/from_external/from_arg/copy_entries） | `solutions/devbox-ts/layered/config/layers.yaml:8-20` |
| A3 | 独立 compose（name/network_mode/env/volumes） | `solutions/devbox-ts/docker-compose.yml:11-31` |
| A4 | serve 配置（443→8000、AllowFunnel false） | `solutions/devbox-ts/config/ts-serve.json:3-13` |
| A5 | sidecar 入口（tailscaled/up 30×10s/serve/cleanup --loop） | `solutions/devbox-ts/dockerfiles/ts-entrypoint.sh:22-52` |
| A6 | 工具契约（RT-004 v2.0 / TS-3 薄壳） | `solutions/devbox-ts/tools/runtime/ts-cleanup.sh:9-63`；`ts-extract-hosts.sh:2-5` |
| A7 | 谱系校验七探针 | `solutions/devbox-ts/layered/verify.sh:13-23` |
| A8 | 构建入口（委托共享引擎） | `solutions/devbox-ts/scripts/build.sh:10-20` |
| A9 | 上游副本 digest 锁定 | `solutions/devbox-ssh/config/mirrors.lock.json:2-8` |
| A10 | 状态提取本体契约 | `common/ts/extract-hosts.sh:6-17` |
| A11 | CI 全链（paths/wait-digest/ALIAS_PUSH/verify/GC） | `.github/workflows/devbox-ts-build.yml:6-79` |
| A12 | 宿主栈内嵌 ts 服务与端口发布（写法乙） | `solutions/devbox-dsh/docker-compose.yml`（devbox-ts/devbox 服务段、v20-P1 注记） |
| A13 | 宿主探测钩子（ts-hosts 兼容格式 + 渲染刷新） | `solutions/devbox-dsh/entrypoint.d/70-tailscale.sh:12-66` |
| A14 | 集成用例 TL1～TL5 与 SKIP 口径 | `solutions/devbox-dsh/tests/ts-lan.bats:1-54`；`tests/entry-matrix.bats:28-37`；`tests/v14-ts-sidecar.bats:24-27` |
| A15 | LAN 统一端口（Caddy WEB_PORT:8000） | `solutions/devbox-dsh/config/vpn/Caddyfile:209` |
| A16 | 节点名生成 | `develop/devbox/local/scripts/detect-env.sh:53,70` |
| A17 | 渲染函数本体与调用点 | `solutions/devbox-ssh/tools/runtime/gen-homepage-yaml.sh:1-27`；`gen-services-md.sh:1-25`；`entrypoint.d/80-services.sh:11,31-40` |
| A18 | 网络口径与决策（端口矩阵/devbox-ts 细则/决策记录） | `docs/02-网络方案.md` §6-§8 |
| A19 | TS 技术库契约与下沉清单 | `docs/13.4-TS运维脚本库.md` §4.2/§6/§7/§8 |
| A20 | 方案目录全集（10 文件，无 tests/ docs/） | `ls solutions/devbox-ts/`（2026-12-14 勘查） |

## 修订历史

| 版本 | 日期 | 修订人 | 修订说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：归属形态 A（独立方案 + 附加组件 + 渲染归属归位）条款化为 §4.2 三条款；§5 勘查实况（file:line）；§6 调用矩阵；§7 部署形态与 features.tailscale 开关链；§8 接口契约（含 ts-hosts 兼容格式冻结）；§9 双口径测试；§10 全局需求序号表登记；§11 工程遗留问题 L1～L8 |
