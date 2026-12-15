# REQ-002 · magpie-gw 方案设计文档
> v23 路径注记（2026-12-15）：本件为历史勘查/登记文档，正文保持原状；文中旧顶层路径按 v23 结构整理映射（规范类收 docs/规范/，方案类收 docs/方案/ 四件套）；未改写的简写引用以行文语境为准。


| 项目 | 值 |
| --- | --- |
| 文档编号 | REQ-002 |
| 版本 | v1.2 |
| 日期 | 2026-12-14 |
| 编写 | zeek.zhao |
| 方案目录 | `solutions/magpie-gw/` |
| 取证口径 | 实况勘查、逐条 file:line 引证；未执行动作一律标注「待执行」并注明归属；零真实密钥（键名指向唯一来源，值不入文） |

> **v1.1 拆分说明**：本文档按 2026-12-14 拍板的六要素规范重组（原始需求／实现方式／架构设计／测试方法／部署方式／备份方式）；历史沿革、与现状的差距及全部遗留问题、弥补待办迁入 `docs/GAP/GAP-002-magpie-gw-差距与待办.md`（下称 GAP 文档），本文第 11 章仅保留一行引用；v1.2 新增「10 规范符合性」章（对齐 docs/规范/20-解决方案统一设计规范.md）。

## 目录

1. 范围
2. 规范性引用文件
3. 术语和定义
4. 原始需求
5. 实现方式
6. 架构设计
7. 测试方法
8. 部署方式
9. 备份方式
10. 规范符合性
11. 工程遗留问题
- 附录 A　方案目录实况
- 附录 B　端口矩阵
- 附录 C　凭证登记册索引
- 修订历史

## 1 范围

### 1.1 目的与适用

本文档定义 magpie-gw 方案（Magpie 独立网关）的原始需求、实现方式、架构设计、测试方法、部署方式与备份方式，供实现、验收、运维与后续演进引用。方案以独立栈形态部署于宿主（非 devbox 栈内容器），为 DSH 等 Agent 提供模型与 MCP 接口面。

### 1.2 用户口径

见 4.1（照录，不作改写）。

### 1.3 配套文档

与现状的差距、遗留问题清单及弥补待办见 GAP 文档；本文档不展开待办事项。

## 2 规范性引用文件

| 引用 | 用途 |
| --- | --- |
| `AGENTS.md`（仓库根） | 全局约束：诚实性 §3.5、文档规范 §4、测试随方案目录 |
| `solutions/magpie-gw/docs/16-风险与遗留登记册.md` | G-14~G-17、K-1/K-3 与附录 A 登记册正源（现 v1.2） |
| `solutions/magpie-gw/docs/14-magpie-gw-共享库与备份链路.md` | backup-lib 正源化、token 回退链、部署壳模板化顺序 |
| `docs/规范/19-Key统一管理规范.md` | 凭证登记册 #1~#8、#21、#22（键名/存放位/流转） |
| `docs/规范/15-通用一键还原设计规范.md`（方案内） | restore 一键还原契约 L1~L4（T-16 落库中） |
| `solutions/magpie-gw/README.md` | 冷启动菜单、唯一栈契约、验收口径、已知问题 |
| `issues/archive/20261210-phase1.md` | R4、GHCR 治理历史源 |
| `docs/GAP/GAP-002-magpie-gw-差距与待办.md` | 本文历史差距与待办的正源 |
| 方案内散页（`docs/access-and-keys.md` 等） | 历史勘查材料，编号化整改见 GAP G-16 |

## 3 术语和定义

| 术语 | 定义 |
| --- | --- |
| magpie-gw | 本方案栈总称：magpie（网关+面板一体）+ magpie-ts（Tailscale sidecar）+ caddy，经 netns 共享同一网络命名空间 |
| netns 共享 | caddy 与 magpie 均以 `network_mode: "service:magpie-ts"` 挂到 sidecar 网络栈（docker-compose.yml:52、:92），三容器同栈互访走回环 |
| caller key / caller-keys.json | magpie 网关侧调用方凭据文件；网关主 Key 以 caller key 形态种入，绑定调用方身份与可用模型，实现用量控制（docker-compose.yml:62、入口脚本 magpie/docker-*.sh:225-227） |
| gateway key 三把制 | `CADDY_GATEWAY_KEYS` 取三把「|」分隔合成值（deploy/deploy-up.sh:115），任一命中放行 @lankey 站点：deploy（部署工具配置口）、usage（Agent 供给口）、dev（调试口），全部幂等补种 caller-keys.json（deploy-up.sh:387） |
| web_key | 面板调用口令，`k=` 直登机制与 panel 站点共用（docker-compose.yml:62 相邻段；docs/规范/19 登记册 #2） |
| redact | 上游供应商密钥替换脱敏开关；容器 `MAGPIE_REDACT` 默认 `1`（docker-compose.yml:69），入口脚本据此幂等写入 settings（magpie/docker-*.sh:115-117） |
| our-free-model | 免费额度模型简名，model 模式实测目标之一 |
| stable | 自研 magpie 镜像 tag，deploy-up 以 digest 对比决定重建（deploy-up.sh:268-293） |
| TS serve | tailscale 容器将 `:443` HTTPS 反代至本栈 Caddy `:8080` 明文后端（Caddyfile:79-110；v20-P4.2o 口径） |
| 万能证书 | Caddy 自签泛域名证书（SAN 含宿主 LAN IP/FQDN/Tailscale 域），P-256、825 天（deploy-up.sh:79-102），覆盖无 SNI 与 default_sni 兜底（Caddyfile:13-18） |
| default_sni | 客户端不带 SNI 时的默认证书兜底（Caddyfile:18） |
| `k=` 直登 | 面板站点凭 `?k=<web_key>` 免登录，Caddy 以 303 跳转承载（Caddyfile:52-55） |
| /help | Caddy Basic 认证帮助页（账号 `help_user`，help_user 默认值 `help`；verify-gw.sh:44） |
| help 密码字段 | deploy/config.yaml `credentials` 段的 /help Basic 密码键（唯一来源；键名与值均不入本文，见附录 C #6） |
| deploy-kit | 方案唯一部署形态 `deploy-kit/`（v5 批示⑤：非交互模式必填 TS_AUTHKEY+GH_TOKEN） |
| 部署态模板 | `deploy/*.example`（deploy/ 下唯一 example 文件；旧 STATE 代 schema，对齐待办见 GAP E-1） |
| 入口脚本 | `magpie/docker-*.sh`（magpie/ 下唯一 shell 入口，227 行；文件名从略，见附录 A） |
| 部署态文件 | 部署态模板对应的本机真实配置（gitignored；redeploy-gw.sh:19 输入） |
| verify-gw 六模式 | `all|reach|panel|gateway|model|mcp|help`（tools/verify-gw.sh:24-30），18 绿基线验收口径 |
| DEBUG_LAN_PORTS | compose 可选调试口声明（docker-compose.yml:9），默认关闭 |
| restore L1~L4 | 一键还原四档契约（docs/规范/15 §4；tools/restore.sh 实现落库中，见 GAP E-11/T-16） |

## 4 原始需求

### 4.1 用户口径（照录）

> 为 DSH 等 Agent 提供模型与 MCP 的接口；对密钥进行替换脱敏，并支持控制模型的使用。

### 4.2 能力域分解

| 能力域 | 需求展开 | 实现映射 |
| --- | --- | --- |
| 模型接口 | OpenAI 兼容 `/v1/*`（chat/completions、models） | Caddy `@lankey` 站点 3425 回环（Caddyfile:48-74） |
| MCP 接口 | `/mcp/*`（协议 2024-11-05） | 同站点 MCP 路径段（Caddyfile:84-110），供给实现归 REQ-001 |
| 密钥替换脱敏 | 上游供应商密钥不回落 Agent，面板与日志脱敏 | redact 默认 1 + caller key 替换 + 面板供应商 Key 不入容器（附录 C #21） |
| 模型使用控制 | 绑定调用方身份、限制可用模型、区分三把 Key 用途 | caller-keys.json 绑定 + 三把制 + `@lankey` Bearer 校验 401（Caddyfile:52、:65/:69/:94/:98） |

### 4.3 边界与非目标

1. MCP 供给侧（hub/服务器）归 REQ-001（mcp-gw），本方案仅提供 `/mcp/*` 接口面。
2. 公网代理（Cloudflare Tunnel 等）归 devbox-gw 方案，本方案 TS 面仅服务 tailnet。
3. DSH 应用层归 REQ-004（devbox-dsh），本方案不承载 Agent 运行时。
4. 上游免费额度策略属上游 magpie 项目，本方案仅如实探测（verify-gw model 模式 429=[LIMIT] 不计 FAIL）。

### 4.4 全局序号关系

REQ-002 与 REQ-001（mcp-gw）、REQ-004（devbox-dsh）同属部署面方案族；序号引用规则遵循仓库规划文档族（AGENTS.md §1）。

### 4.5 方案间关系

#### 4.5.1 上游：DSH 等 Agent

Agent 经网关 usage 主 Key 环境变量（docs/规范/19 登记册 #3 记载名 `MAGPIE_GW_USAGE_KEY`；实名核对待执行，见 GAP E-13）走 `127.0.0.1:3425` 回环网关或 HTTPS 入口；DSH 侧 cordis 配置 `providers.magpie` 指向 magpie（docs/规范/19 记载；`apiKeyEnv` 即上述环境变量）。

#### 4.5.2 下游：MCP 供给

`/mcp/*` 经 mcp-hub 汇聚 REQ-001 各 MCP 服务器（上游 8888）；本方案只做接口面与凭据校验。

#### 4.5.3 面板跳转链

浏览器 → Caddy `:8000`（或 TS :443）→ `k=` 直登 303 → magpie 面板 `:3430`；控制台 18990/18900 由入口脚本托管（magpie/docker-*.sh:185-223）。

#### 4.5.4 调用矩阵

| 调用方 | 入口 | 凭据 | 用途 |
| --- | --- | --- | --- |
| DSH 等 Agent | 127.0.0.1:3425 / HTTPS | usage key | 模型供给 |
| DSH MCP 客户端 | 127.0.0.1:3425 `/mcp/magpie/hub` | usage key | MCP 供给 |
| 运维浏览器 | LAN :8000 / TS :443 | `k=` 或面板登录 | 面板 |
| 运维浏览器 | :8000/help、TS /help | help_user+help 密码 | 帮助页 |
| 部署工具 | verify-gw（lan 地址段） | deploy key / help 凭据 | 验收 |
| Caddy → magpie | 回环 header_up Host | — | 反代 |
| magpie → 上游供应商 | 出网（经 sidecar netns） | 供应商 Key（面板侧） | 模型上游 |

#### 4.5.5 与 devbox 栈分工

本栈不在 devbox 编排内；`MAGPIE_ALLOW_IPS="100.64.0.0/10,127.0.0.0/8,<LAN 网段>.0/24"` 中纯 TS 网段只放行前两者（docker-compose.yml:67），LAN 网段属宿主侧口径，归属边界说明见 README 与 docs/规范/19。

## 5 实现方式

### 5.1 镜像链（RF v14·D6）

- 上游镜像 `MAGPIE_UPSTREAM=ghcr.io/yetone/magpie@sha256` digest 锁定（magpie/Dockerfile:5）。
- builder 阶段 `node:22-bookworm-slim` 跑 `gen-magpie-plugin-list.sh`（Dockerfile:17、:24、:33）。
- 构建期烘焙：上游 0.1.59xx 只认 `plugins.yml` 注册表，运行期补装不可靠，故在镜像内完成插件预置（Dockerfile:48-52；RF-005 M1 结论）。
- 运行期网络韧性：插件请求 `timeout 180`、失败重试 1 次（Dockerfile:61-63）。
- 属主与降权：`/data` chown 1000:1000，入口经 gosu 降权（Dockerfile:69-70；magpie/docker-*.sh:14-37）。

### 5.2 入口五阶段（magpie/docker-*.sh，227 行）

1. 属主初始化与 gosu 降权（:14-37，:26-27 chown、:31-35 gosu）。
2. 插件种子幂等后台化（:40-84，:73 SKIP/ADD 策略）。
3. `MAGPIE_PROVIDERS` 上游供应商种子幂等 provider add（:86-96，:87-93 跳过已存在）。
4. DSH shim：生成 `bin/dsh` 应答 `--version`（0.2.1）并软链 `/usr/local/bin/dsh`；`.dsh` 共享卷缺失仅告警不阻断（:98-111）。
5. 控制台托管与 serve：`MAGPIE_CONSOLE_AUTO` 时托管控制台（18900/18990，:185-223）；`_lib_glue` 30 秒循环保活（:122-183）；最终 `exec magpie serve --web=${MAGPIE_WEB_ADDR:-0.0.0.0:3430}`（:225-227）。

### 5.3 Caddy 四站（caddy/Caddyfile，112 行）

| 站点 | 端口 | 凭据 | 行为 |
| --- | --- | --- | --- |
| LAN HTTPS | :8000 | `@lankey` Bearer（三把制） | 网关/面板反代（:48-82） |
| LAN HTTP 提示页 | :8082 | — | ACME tls-ask 应答（:16、:23-24）；「:80 提示页已下线（复查⑦）」（Caddyfile:7；compose 注释漂移见 GAP E-2） |
| /help | :8000 与 TS :443 下挂 | Basic（help_user+help 密码字段） | 静态帮助页（:31-46） |
| TS HTTPS 后端 | :8080 | 同 @lankey | tailscale serve 明文后端（:79-110）；`:443` HTTPS 由 tailscale serve 承担（:111） |

无 SNI/裸 IP 场景由万能证书 + `default_sni` 兜底（:13-18）。

### 5.4 magpie-ts（Tailscale sidecar）

固定节点名唯一栈契约（docker-compose.yml:22）；独立身份卷 `magpie-gw-ts-state`（:41）使重建不丢 TS 身份；healthcheck（:42）；netns DNS 223.5.5.5/119.29.29.29（:19，v20-P4.5）。

### 5.5 脱敏子域

- 容器 `MAGPIE_REDACT` 默认 `1`（docker-compose.yml:69）；入口幂等写 settings（magpie/docker-*.sh:115-117）。
- 面板供应商 Key 不入容器镜像与 compose（docs/规范/19 登记册 #21）；快照中 providers 段仅记「见面板-设置」类指引（见 9.2）。

### 5.6 用量控制子域

- 网关 usage 主 Key env 以 `${VAR:-}` 形态种入并注册 caller-keys.json（docker-compose.yml:62；仅 serve 模式自动注册——web 模式不种则 DSH 供给链 401，2026-12-07 实测记录）。
- caller key 绑定调用方身份与可用模型；三把制区分 deploy/usage/dev 用途（deploy-up.sh:115、:387）。
- `@lankey` 校验失败统一 401（Caddyfile:65、:69、:94、:98）。

## 6 架构设计

### 6.1 总体拓扑（三容器 netns 共享）

```
宿主 LAN ──:8000──▶ caddy（:8000 万能证书）
                     │  :8082 ACME ask / :8080 TS serve 明文后端
                     ▼（回环）
tailscale（:443 serve）◀── tailnet 客户端
   ▲ network_mode=service:magpie-ts（compose:52/:92）
magpie（3425 网关 + 3430 面板 + 控制台 18990/18900）
   ▼ 出网经 sidecar netns，DNS 223.5.5.5/119.29.29.29（compose:19）
上游供应商 / mcp-hub（REQ-001，上游 8888）
```

- 出网口 LAN 入口 `https://<出网口 LAN IP>:8000`（verify-gw lan 地址段）。
- TS 入口口径为 `:443` 站点；`:8000` 打 TS IP 会落 Caddy 无匹配兜底 200 空响应（verify-gw.sh:36-41 踩坑注释，已固化）。

### 6.2 信任与分层

| 层 | 信任边界 | 控制 |
| --- | --- | --- |
| tailnet/LAN 入口 | TS ACL + LAN 防火墙 | @lankey 三把制 + `k=` 直登 |
| /help | Basic | help_user + help 密码字段（deploy/config.yaml 唯一来源） |
| 网关回环 3425 | 仅容器/宿主回环 | usage key Bearer |
| 面板 3430 | 回环+经 Caddy | web_key / 面板登录 |
| 上游供应商 | 出网 | redact + 供应商 Key 面板侧管理 |

### 6.3 接口契约

#### 6.3.1 网关 3425（OpenAI 兼容 + MCP 面）

| 路径 | 方法 | 凭据 | 判据（verify-gw） |
| --- | --- | --- | --- |
| `/v1/models` | GET | usage key | 200 且 `data.id` 非空（verify-gw.sh:108-114） |
| `/v1/chat/completions` | POST | usage key | our-free-model/kilo-auto/free 实测；429=[LIMIT] 上游免费额度不计 FAIL（:117-128） |
| `/mcp/magpie/hub` | POST | usage key | initialize（2024-11-05）返回 capabilities（:131-140） |

#### 6.3.2 面板 3430

| 路径 | 凭据 | 判据 |
| --- | --- | --- |
| `/`（`?k=` 或登录） | web_key / 面板账号 | 上游 303 挑战 + 经 Caddy <5xx；cookie 会话型 curl 无法完整模拟，真实渲染归浏览器（verify-gw.sh:94-105） |

#### 6.3.3 /help

| 项 | 值 |
| --- | --- |
| 账号 | `help_user`（默认 `help`，verify-gw.sh:44、deploy-up.sh:149） |
| 密码 | help 密码字段（deploy/config.yaml credentials 段唯一来源；值不入文） |
| 判据 | 无凭据 401；带凭据 200 且含「常用直达」（verify-gw.sh:143-152；缺密码时提示跑 make-backup.sh 固化：151） |

#### 6.3.4 四入口

| 入口 | 地址 | 说明 |
| --- | --- | --- |
| LAN HTTPS | https://<出网口 LAN IP>:8000 | 万能证书 |
| LAN HTTP 提示 | http://<出网口 LAN IP>:8082 | ACME ask |
| TS HTTPS | https://<TS FQDN 或 IPv4>/（:443） | tailscale serve |
| 回环网关 | http://127.0.0.1:3425 | Agent 供给 |

#### 6.3.5 凭证键名级契约

| 凭证 | 键名/形态 | 唯一来源 |
| --- | --- | --- |
| 网关三把 | `CADDY_GATEWAY_KEYS`（deploy\|usage\|dev「|」合成） | deploy/deploy-up.sh:115 渲染；credentials 段 gateway_key_usage 等 |
| usage 主 Key env | 环境变量（compose:62 种入 caller-keys） | docs/规范/19 登记册 #3；记载名 `MAGPIE_GW_USAGE_KEY`，实名核对待执行（GAP E-13） |
| 面板口令 | web_key | config.yaml credentials 段（docs/规范/19 #2） |
| /help | help_user + help 密码字段 | config.yaml credentials 段（docs/规范/19 #6） |
| TS | TS_AUTHKEY / ts_api_key | env 注入 / config.yaml tailscale 段（docs/规范/19 #7） |
| 备份仓 | gh_token | GH_TOKEN env > config.yaml deploy.gh_token > 备份 token 文件（docs/规范/14:146；9.6） |
| redact | `MAGPIE_REDACT` | compose:69 默认 1 |
| 供应商种子 | `MAGPIE_PROVIDERS` | compose:63（仅本地种子） |

## 7 测试方法

### 7.1 verify-gw 六模式（tools/verify-gw.sh，159 行）

| 模式 | 判据 | 行号 |
| --- | --- | --- |
| reach | 三地址（LAN/TS/回环）×4 路径 `/`、`/v1/models`、`/mcp/magpie/hub`、`/help/`，2xx/3xx/401/403 视为可达 | :83-92 |
| panel | 上游 3430 303 挑战 + 经 Caddy <5xx | :95-105 |
| gateway | `/v1/models` 200 且 `data.id` 非空 | :108-114 |
| model | our-free-model/kilo-auto/free 实测；429=[LIMIT] 不计 FAIL | :117-128 |
| mcp | initialize（2024-11-05）返回 capabilities | :131-140 |
| help | 无凭据 401 + 带凭据 200 含「常用直达」 | :143-152 |

- 参数解析 `all|reach|panel|gateway|model|mcp|help` + `--config`（:24-30）；配置缺失 FATAL（:31）。
- TS IPv4 动态解析（:35-41）；help 凭据优先 config，help_user 默认 `help`（:43-44、:55-78）。
- `all` 汇总 FAIL≠0 exit 1（:155-158）；验收基线 **PASS=18 FAIL=0**（deploy-up.sh:423 横幅同步）。
- 已固化踩坑：TS 入口口径 `:443`（:36-41）；panel cookie 会话限制（:94-105）。

### 7.2 quality-check.sh（66 行，v20-P4 批示②）

- config-lib 三级定位 + `kit_autowire`（:10-14）；`cfg_resolve` 载入（:15）；凭据注入 GK_USAGE/GK_DEPLOY/HPW/TS_HOSTNAME（:21-27）。
- `QC_BASE=access.lan` 回落 `https://127.0.0.1:8000`（宿主视角 TS 域名不可达，:42）。
- 逐条执行 config.yaml `services[].test`（bash -c，:30-53），输出摘要 240 字符（:49）。
- 报告 `deploy/generated/quality-report.html`（:16-17、:54-65）；退出码全 PASS=0、有 FAIL=1（仅信号不中断，:66）。

### 7.3 BATS（tests/）

- 入口 `tests/run-tests.sh`；覆盖 backup/compose/gateway.sh/live/MANUAL/patch/render 等分目录。
- `tests/backup.bats` 六用例（59 行，fixture 驱动 `tests/fixtures/deploy-state.fixture.yaml`、DRY_RUN=1、GH_TOKEN=dummy，setup :9-15）：
  1. v4 渲染产出服务清单且 validate 合规（服务条目=5）（:19-25）；
  2. panel 条目三入口 url 拼 `?k=fixture-web-key` ≥4（:27-30）；
  3. 每条目 `test:` 与凭证 where 注释齐备（≥5）（:32-37）；
  4. `help_user` 进唯一源且账号=help（:39-41）；
  5. validate 负例：删 help_user 后不合规（:43-48）；
  6. gen-help 帮助页含 5 服务/账号 help/凭证段（:50-58）。
- `tests/restore.bats`、`tests/mini.bats` 为 T-16 同批新增（落库中，本轮不触碰；见 9.5）。
- 现存 BATS 入口注入整改归 GAP G-14（联动 T-11）。

### 7.4 CI 与验收口径

- GitHub Actions：`.github/workflows/magpie-gw-build.yml`（README.md:105）；一目录一工作流、镜像依赖单向（AGENTS.md §2.1）。
- 在役验收：`verify-gw all` 18 绿 + `quality-check` 全 PASS；验收自检按 AGENTS.md §6.3 在修订历史记录结论。

### 7.5 诚实性声明

本文所有「已固化/已实测」表述对应已发生的勘查与运行事实；标注「待执行」项的正源与归属见 GAP 文档。BATS 全量绿与 CI 通过状态属持续验证事项，本文不代其断言。

## 8 部署方式

### 8.1 deploy-kit 唯一部署

- 方案唯一部署形态为 `deploy-kit/`（v5 批示⑤）；`deploy/*.example` 为部署态模板（旧 STATE 代 schema，对齐待办见 GAP E-1）。
- 非交互模式必填 `TS_AUTHKEY`、`GH_TOKEN`（README 冷启动菜单同口径）。

### 8.2 config.yaml 一份化（v20-P2/P4⑥）

- 唯一事实源 `deploy/config.yaml`，软链入口见 README.md:42；`cfg_resolve` schema：`meta/access/services/ports/credentials/tailscale/deploy`（tools/config-lib 三级定位）。
- fetch-config 直落 `${MAGPIE_GW_WORK:-.}/config.yaml`（tools/fetch-config.sh:25）；yaml-only 退役清单（gw-deploy.env/.env/config-from-backup.yaml/backup.token 退役）见 README.md:55。
- 现役脚本仍存在的旧口径残留（README.md:44-47 两份表、verify-gw.sh:5、redeploy-gw.sh:112 文案、restore.sh:24 链尾）为口径漂移，统一待办见 GAP E-10。

### 8.3 deploy-up.sh 七步（428 行，v3）

1. **硬校验**（:180-189）：TS 节点名、usage 主 Key env、`MAGPIE_WEB_KEY`、`CADDY_GATEWAY_KEYS` 非空；TS_AUTHKEY 允许空（重 joins 场景）。
2. **env 渲染**（:104-177）：三把 Key 合成 `CADDY_GATEWAY_KEYS`（:112、:115）；面板口令注入。
3. **TLS 万能证书**（:79-102）：openssl P-256、825 天（:90），SAN 含 FQDN 兜底（:86）。
4. **物料渲染**（:199-265）：gen-help 失败落占位页（:250-259）；caddy recreate 吃新页（:265）。
5. **镜像 stable**（:268-293）：digest 对比，交互确认拉取；仓库不可达时本地镜像兜底。
6. **up + serve**（:308-363）：compose up 三容器；tailscale serve 指向 :8080。
7. **seed + 横幅**（:387、:400-427）：三把 Key 幂等补种 caller-keys.json；横幅给出入口与 `verify-gw.sh all（应 PASS=18 FAIL=0）`（:423）。

其他：`ERR trap`（:20）；`SKIP_UP`（:191-195）跳过编排仅做渲染；create-node 守卫（:301）。

### 8.4 help 密码链与 PANEL_HOST

- help 密码字段缺失时 `openssl rand -hex 8` 生成并写回 config.yaml（deploy-up.sh:141-145），提示跑 make-backup.sh 固化。
- bcrypt 缓存 `deploy.help_hash_bcrypt`：密码不变则复用哈希，避免 caddy 无谓 Recreate（:152-160）；写入时 `$→$$` 转义（:158-159）。
- `help_user` 默认 `help`（:149）；`PANEL_HOST` 取 MagicDNS FQDN（:165-171）。

### 8.5 冷启动／升级／回滚

- 冷启动：deploy-kit 引导，菜单「1 备份数据（fetch+validate）／2 全新生成」、`MODE=backup|fresh`（README.md:74、:77 唯一栈契约；演练 DRYRUN=1）。
- 升级：redeploy-gw.sh `upgrade` 档（只重建 magpie 容器）与 `reset` 档（全栈重建，默认删卷刷新 TS 身份、`--keep-volumes` 保留；交互确认），终验 `verify-gw all`（tools/redeploy-gw.sh:132-161）。旧态输入残留见 GAP E-11（T-16 承接）。
- 回滚：镜像 tag 指回上一 stable digest（README 升级三不原则；散页 docs/upgrade-strategy.md 历史口径标注待办见 GAP E-4）。

## 9 备份方式

### 9.1 备份对象与定位

- 备份对象 = 部署态 config.yaml 全量快照（meta/access/services/ports/credentials/tailscale/deploy），自包含、可换机恢复。
- 目标仓 = 私有 GitHub 备份仓（默认 `<私有账号>/backup`@main，目录 `magpie-gw/`；可用 REPO/branch 覆盖，fetch-config.sh:26-28）；快照名 `<主机短名>-<YYYYMMDD-HHmm>.yaml`（make-backup.sh:55-56）。
- 本地镜像 = `deploy/backup-latest-local.yaml`（chmod 600，make-backup.sh:221-222）。
- token 唯一来源链见 9.6（docs/规范/14:146）。

### 9.2 生成与回写（tools/make-backup.sh，235 行，服务清单式 v5）

- 配置源：`MAGPIE_GW_WORK/config.yaml` → `MAGPIE_GW_STATE` 回落（:11-15，兼容 bats fixture）。
- help 密码解析链：config 现值 → `deploy/help-password.local` → 旧快照 → `openssl rand -hex 8` 新生成（:17-33），并把结果同步回 config.yaml（:223-233）。
- 现网探测：LAN IP 经默认路由/`hostname -I`，TS FQDN/IPv4 经 docker exec tailscale status（:59-75）。
- 服务清单渲染：每服务三入口 `url_ts_name/url_ts_ipv4/url_lan`（:112-114）、`{cred}` 引用替换（:101-107）、凭证 `where` 注释（:119-127）。
- 快照 heredoc（:133-208）：`credentials` 段含 help_user 与「mcp_key: 见面板-设置-MCP」类指引（:166-174）；`deploy` 段 gh_token 随快照走（v20-P4② 拍板，:181）与 authkey/ts_api_key/images/magpie 段（:180-193）；`usage` 快速用法段（:196-207）。
- 空凭据拒绝渲染（:76-78；防止单一源污染事故复发）；快照 chmod 600（:209）。
- 回写：`bk_push_file` Contents API PUT 幂等覆盖（:216-218）；`DRY_RUN=1` 跳过推送（:213-215，bats 用）。

### 9.3 校验（tools/validate-backup-config.sh，90 行）

校验项：access 三 url 形态（:47-49）；web_key/gateway_key_usage 非空非占位（:50-51）；help_user 必填（:52）；node_name（:53-54）；ports.https_lan 数字（:55-56）；services ≥1 且 panel url 含 `?k=`（:58-73）；help 密码缺失/长度<8 仅 WARN（:74-78）。合规 exit 0、不合规 exit 1（:80-89）。

### 9.4 拉取与落位（tools/fetch-config.sh，69 行）

- 用法：无参=主机短名+最新时间戳快照；`<文件名>` 精确下载；`--file` 本地 yaml 离线（:4-10）。示例快照名形如 `RSZ-ED-SVR146-20261212-1833.yaml`。
- `bk_pick_latest` 不猜测、不误下载，打印候选清单（:46-58）。
- 落位 `${MAGPIE_GW_WORK:-.}/config.yaml`（:25）；空凭据拒绝落位（删文件+exit 1，不动软链；:34-39、:63-68）；chmod 600（:62）。

### 9.5 还原路径

| 档 | 动作 | 实现 |
| --- | --- | --- |
| L1 | 重启容器 | restore.sh（落库中） |
| L2 | 原位重建（不删卷） | redeploy-gw.sh `upgrade` |
| L3 | 全栈重建（默认删卷，破坏性） | redeploy-gw.sh `reset` |
| L4 | 备份仓 kit install 全新重建 | deploy-kit + restore.sh |

- redeploy 两档细节见 8.5；终验 `verify-gw all`（redeploy-gw.sh:154-161，exit 2）。
- restore.sh（tools/restore.sh，2026-12-14 新增）按 docs/规范/15 §4 契约实现 L1~L4、`--dry-run/--json/--yes`、flock 锁、还原前备份+未过 verify 回滚（:16-38）；`restore.bats`/`mini.bats` 同批落库中——**T-16 进行中，未验收**（GAP E-11）。
- 旧态兼容注记：redeploy-gw.sh v1.0 仍读旧态部署态文件，v20-P2 一份化后由 cfg_migrate_legacy 迁移退役（restore.sh:26-28 注记）。

### 9.6 安全边界与防线

- token 唯一来源链：`GH_TOKEN` > `GITHUB_TOKEN` > `cfg_get deploy.gh_token` > 备份 token 文件（默认 `~/.config/magpie-gw/backup.token`）（docs/规范/14:146）；现役脚本头注文案与实链的差异为文档漂移（GAP E-9）。
- 快照自包含含 gh_token（v20-P4② 拍板）→ 敏感集中，推送前占位符化检查与空凭据拒绝为现有防线；纵深防护（如分段加密）待评估（GAP E-8）。
- 全链零明文密钥入文档：键名引 docs/规范/19 登记册，值不入文。

## 10 规范符合性

本章依据 `docs/规范/20-解决方案统一设计规范.md` v1.0 §5「符合性检查单」（六域 37 项）对本方案逐项判定，判定日期 2026-12-14。判定口径：**符合**＝查得实现证据（`file:line`）；**差距**＝现状与条款冲突（引 `docs/GAP/GAP-002-magpie-gw-差距与待办.md` 编号）；**待整改**＝无法判定或依赖未拍板事项（挂最近任务号或标注待评估）。真实密钥零出现，凭证仅以 docs/规范/19 登记名指代。

### 10.1 镜像命名与 tag 通道

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 镜像名＝方案 ID（magpie-gw） | 符合 | 业务镜像名 magpie、load:true 本地验证（`.github/workflows/magpie-gw-build.yml:111-120`）；登记册 `config/images-registry.yaml:180-183` |
| kit 镜像＝<方案名>-kit | 差距 | kit 包名 magpie-gw-deploy-kit 违 <方案名>-kit（`registry:160-162`）→ E-14（本版新增） |
| 业务 tag 走 stable / stable-<yyyymmdd> 通道，禁 latest/时间戳/分支名 tag | 差距 | latest＋run_number 双 tag（`magpie-gw-build.yml:141-148`；`registry:163-164`）→ E-14 |
| PR 构建不推正式 tag | 符合 | 业务镜像 PR 构建 load:true 不推（`:111-120`）；kit 推送违例并入 E-14 判定 |
| 推送在测试之后（先测后推） | 差距 | deploy-kit-image job 无 needs 无条件 push:true（含 PR），先推无测（`:129-148`）→ E-14 |
| GC 已挂接且参数与 registry 登记一致 | 差距 | 全文件无 GC 步；registry 记 gc=无（`registry:170-172`）→ E-15（本版新增） |

### 10.2 一键部署与还原

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 部署面单入口 deploy-up.sh（init→up→verify→backup 四阶段） | 符合 | `deploy/deploy-up.sh` init→up→verify→backup 四阶段 |
| init 双模式（--backup-repo / --local） | 符合 | deploy-up 阶段① 配置定位（本地→备份仓 fetch-config 回退双源）＋`tools/fetch-config.sh` |
| restore.sh L1~L4 契约（--dry-run/--json/退出码/锁/回滚） | 符合 | `deploy/restore.sh:6-40`（--dry-run/--json/锁 `:35-36`/pre-restore `:56`/回滚） |
| 配置来源链三层（显式 > 现配置 → 备份仓 → fresh） | 符合 | `restore.sh:22`（--config backup\|fresh\|<file>） |
| 备份 path 固定契约（<方案>/config.yaml） | 符合 | `make-backup.sh:39`（BACKUP_DIR=magpie-gw）＋`fetch-config.sh:35`（REPO 固定） |
| 方案文档族最小集＋验收闭环 | 待整改 | docs 散页缺 01/04 编号骨架（G-16）；verify-gw 18 绿在役验收进行中，docs/规范/15 §4.9 行回填待执行 → T-16 |

### 10.3 流水线

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 一目录一工作流，文件名 <方案ID>-build.yml | 符合 | `.github/workflows/magpie-gw-build.yml` |
| 触发白名单（branches 白名单＋paths 过滤） | 符合 | branches [main, feat/**]＋paths 过滤（`:12-21`） |
| 红不入库（测试先于 push，PR 构建零 registry 写） | 差距 | deploy-kit-image push:true 无条件（`:129-148`）→ E-14 |
| 正式通道仅 stable（registry ci_read 三读取点） | 差距 | latest/run_number 非正式通道 → E-14 |
| buildx registry cache（layer-<层名>-<hash12>） | 差距 | 无 buildx cache → E-15（本版新增） |
| bats 统一入口 tests/run-tests.sh | 差距 | 直呼 tests/{compose,render,backup}.bats（`:66-73`）＋5 处依赖 BATS_TEST_FILENAME（render:5/compose:5/restore:7/patch:6/live:6）→ G-14 |
| 构建统一走分层引擎 common/layered-image-build（不复制引擎） | 待整改 | 是否纳入分层引擎待需求方拍板（K-3，docs/规范/16:326）；现验证上游镜像＋kit 直构，未复制引擎代码 |

### 10.4 基础库

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| tools 三分区 build/ops/runtime | 差距 | tools/ 十件平铺＋build/＋tailscale/，未按 runtime/build/ops 三分区 → G-15 |
| 渲染/校验库唯一来源 common/config-lib.sh＋render-config.py | 符合 | common/config-lib.sh 经候选链唯一正源，方案内无第二实现 |
| TS 宿主提取唯一 common/ts/extract-hosts.sh | 符合 | 本方案不涉及 TS 宿主提取（全方案 grep extract-hosts 零命中） |
| 公共库引用候选链＋缺库 FATAL | 符合 | `make-backup.sh:45-51` 候选链解析＋缺库 FATAL |
| 公共库唯一实现（方案内无副本） | 符合 | tools/ 无 lib 副本，公共库唯一实现于 common/ |
| 公共库版本化（版本号＋变更记录） | 待整改 | common/ 版本化机制未建 → T-12 |

### 10.5 共享备份

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 统一备份仓 <owner>/backup 单仓分支分目录 | 符合 | `make-backup.sh:35`（REPO <owner>/backup）＋`:39`（BACKUP_DIR=magpie-gw） |
| 备份操作统一 bk_* 函数族 | 符合 | 经 common 候选链调用（`make-backup.sh:45-51`） |
| 备份内容校验（哈希/syntax） | 符合 | 推送前占位符检查（`make-backup.sh:76-78`）＋空凭据拒绝 |
| 恢复定位 bk_pick_latest 单一 | 符合 | `common/backup-lib.sh:40`（经候选链单一引用） |
| 双库＝common/＋方案 lib/ 同源同目录 | 符合 | 方案内无副本，common/ 唯一实现 |
| 备份链文档化并纳入收敛清单 | 符合 | docs/规范/13.1 收敛清单已覆盖本方案链目＋本文 §9 备份方式文档化 |

### 10.6 Key 管理

| 检查项 | 判定 | 证据 / 引用 |
|---|---|---|
| 密钥登记 docs/规范/19 §5（先登记后部署） | 符合 | `docs/规范/19:116-121` 表行 #2~#7 |
| 密钥注入统一 manifest 渲染器＋credentials-lib/credentials.sh | 符合 | `deploy-up.sh:112-115` 经 common/config/credentials.sh 三级通道合成 |
| 仓库零真实密钥（.gitignore 拦截＋占位样例） | 符合 | `.gitignore:88-91` deploy yaml 拦截＋values 占位 |
| 渲染产物 0600＋密钥零日志纪律 | 符合 | MAGPIE_REDACT=1（`docker-compose.yml:69`）＋make-backup 快照 600（`:209`） |
| 运行时注入走 docs/规范/19 §7 通道 | 符合 | docs/规范/19 §7 通道 |
| 轮换流程 docs/规范/19 §8（周期待批示） | 待整改 | 轮换周期待需求方批示（`docs/规范/19:247`，T-20 域） |

### 10.7 小结

37 项判定：**符合 24 ／ 差距 9 ／ 待整改 4**（4.1：2/4/0；4.2：5/0/1；4.3：2/4/1；4.4：4/1/1；4.5：6/0/0；4.6：5/0/1）。本轮新增差距登记 E-14/E-15（见 `docs/GAP/GAP-002-magpie-gw-差距与待办.md` §2）。

## 11 工程遗留问题

本文不展开遗留问题与待办：全部条目（规范整改 G-14~G-17、待确认 K-1/K-3、模板化债务 D-1~D-3、待办池 P-1/P-2、运行问题 O-1/O-2、勘查发现 E-1~E-13）正源见 `docs/GAP/GAP-002-magpie-gw-差距与待办.md`。

## 附录 A　方案目录实况（v1.1 勘查）

```
solutions/magpie-gw/
├── README.md                      # 冷启动菜单、唯一栈契约、验收口径、已知问题（110 行）
├── docker-compose.yml             # 三容器编排（128 行）
├── deploy/
│   ├── deploy-up.sh               # 七步部署（428 行，v3）
│   ├── *.example                  # 部署态模板（唯一 example；旧 STATE 代 schema）
│   └── generated/                 # 质量报告等产物
├── magpie/
│   ├── docker-*.sh                # 入口脚本（227 行，唯一 .sh；文件名从略）
│   └── Dockerfile                 # RF v14·D6（74 行）
├── caddy/Caddyfile                # 四站（112 行）
├── config/                        # 方案配置散件
├── deploy-kit/                    # 唯一部署形态（v5）
├── tools/
│   ├── verify-gw.sh               # 六模式验收（159 行）
│   ├── quality-check.sh           # services[].test 质量巡检（66 行）
│   ├── make-backup.sh             # 备份生成+回写（235 行，v5）
│   ├── fetch-config.sh            # 备份拉取+落位（69 行）
│   ├── validate-backup-config.sh  # 快照校验（90 行）
│   ├── redeploy-gw.sh             # upgrade/reset 两档（162 行）
│   ├── restore.sh                 # 一键还原 L1~L4（595 行；T-16 落库中）
│   ├── gen-help.sh / test-mcp.sh / test-models.sh
│   └── build/ + tailscale/        # 构建与 TS 辅助
├── tests/
│   ├── run-tests.sh               # BATS 入口
│   ├── backup.bats 等 8 分区       # backup/compose/gateway.sh/live/MANUAL/patch/render/…
│   ├── restore.bats + mini.bats + fixtures/   # T-16 同批新增（落库中）
│   └── …
└── docs/                          # 散页（编号化整改见 GAP G-16）
```

## 附录 B　端口矩阵

| 端口 | 用途 | 暴露面 |
| --- | --- | --- |
| 3425 | magpie 网关（OpenAI 兼容 + MCP 面） | 回环 |
| 3430 | magpie 面板（MAGPIE_WEB_ADDR=0.0.0.0:3430） | 容器内，经 Caddy |
| 8000 | Caddy LAN HTTPS 万能证书 | 宿主 LAN |
| 8082 | Caddy HTTP 提示页（ACME ask） | 宿主 LAN |
| 443 | tailscale serve HTTPS | tailnet |
| 8080 | TS serve 明文后端（Caddy） | netns 内 |
| 18990/18900 | 控制台托管（MAGPIE_CONSOLE_AUTO） | netns 内/映射可选 |

## 附录 C　凭证登记册索引

正源 `docs/规范/19-Key统一管理规范.md`：#2 web_key、#3 usage 主 Key env（记载名 `MAGPIE_GW_USAGE_KEY`，实名核对见 GAP E-13）、#4/#5 deploy/dev key、#6 help_user 与 help 密码字段、#7 TS_AUTHKEY/ts_api_key、#8 历史遗留迁移、#21 面板供应商 Key（面板侧管理）、#22 面板 MCP 凭据（mcp_key）。全部键值不入本文。

## 修订历史

| 版本 | 日期 | 作者 | 变更 |
| --- | --- | --- | --- |
| v1.2 | 2026-12-14 | zeek.zhao | 新增「10 规范符合性」章：依据 docs/规范/20-解决方案统一设计规范.md v1.0 §5 检查单（六域 37 项）逐项取证判定（符合 24/差距 9/待整改 4），新增差距 E-14/E-15 登记于 GAP 文档；原「工程遗留问题」章顺延为第 11 章；头部版本与目录同步更新 |
| v1.1 | 2026-12-14 | zeek.zhao | 按六要素拆分规范重组全文（原始需求/实现方式/架构设计/测试方法/部署方式/新增「备份方式」规范节）；工程遗留问题章改为引用 GAP 文档（条目全部迁出）；复勘更新行号（deploy-up.sh 428 行 v3、入口五阶段 227 行、verify-gw 159 行等）与脱敏引用口径（入口脚本/部署态模板以 glob 引用、help 密码字段表述化）；修订历史保留 v1.0 记录 |
| v1.0 | 2026-12-14 | zeek.zhao | 初版：定位、架构组件、方案间关系、部署形态、接口契约、测试与工程遗留问题（§10 八类）全量成文 |
