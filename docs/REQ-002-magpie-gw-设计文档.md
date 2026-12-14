# REQ-002 magpie-gw 方案独立设计文档

| 项 | 值 |
|---|---|
| 文档编号 | REQ-002（全局需求序号系列：REQ-001 mcp-gw / REQ-002 magpie-gw / REQ-003 devbox-ssh / REQ-004 devbox-dsh / REQ-005 devbox-ts 预留） |
| 方案目录 | `solutions/magpie-gw/`（Magpie 独立纯网关：Tailscale + Magpie + Caddy 三容器栈，docs/16 §1.1） |
| 版本 / 状态 | v1.0 / 首版正式发布 |
| 日期 | 2026-12-14 |
| 编制 | zeek.zhao |
| 取证口径 | 全文结论基于 2026-12-14 对 `solutions/magpie-gw/` 及关联文档的实况勘查，逐条以 `文件:行号` 引证；未经本会话执行的动一律标注「待执行」；全文零真实密钥值（仅键名、前缀与环境变量名） |

> 本文档属「全局需求序号」设计文档系列（`docs/REQ-00N-<方案>-设计文档.md`，位于仓根 `docs/`），
> 与仓根两位序号规划文档族（docs/00～docs/19）并行；系列编号由需求方统一给定。

---

## 1 范围

1.1 本文件规定 magpie-gw 方案的：方案定位与边界（第 4 章）、架构与组件（第 5 章）、方案间关系（第 6 章）、部署形态（第 7 章）、接口契约（第 8 章）、测试与验证（第 9 章）与工程遗留问题（第 10 章），并附目录结构、端口矩阵与密钥登记索引（附录 A～C）。

1.2 方案定位（用户口径，照录）：**为 DSH 等 Agent 提供模型与 MCP 的接口；对密钥进行替换脱敏，并支持控制模型的使用。**

1.3 适用对象：方案落地工程师、部署运维人员、安全审计人员。

1.4 本文件不规定：MCP 服务的供给建设（归 REQ-001 mcp-gw，见 4.3）、公网代理通道建设（归 devbox-ts 域，见 4.3）、任何新增代码实现（本文档仅为设计与现状记录）。

---

## 2 规范性引用文件

下列文件中的内容通过文中的规范性引用而构成本文件必不可少的条款。凡是不注日期的引用文件，其最新版本（包括所有的修改单）适用于本文件。

| 引用文件 | 说明 |
|---|---|
| `AGENTS.md`（仓库根） | 全局 Agent 工作规范：中文 ISO 条款体、诚实性（§3.5）、文档与修订历史规范（§4） |
| `docs/16-代码解决方案设计规范.md`（v1.0，2026-12-14） | 方案目录规范、整改清单 G-14～G-17、待确认项 K-1/K-3、附录 A 目录盘点 |
| `docs/14-重复代码清理方案.md`（v1.0，2026-12-14） | 共享库正源与副本盘点、deploy-up.sh 模板化迁移顺序 |
| `docs/19-Key统一管理规范.md` | Key 分类分级、登记册 #1～#8 与 #21/#22、运行时变量表 |
| `docs/15-通用一键还原规范.md` | 引用先行固定，尚未入库（docs/16 §2 注记） |
| `solutions/magpie-gw/README.md` | 方案自述与已知问题 |
| `issues/archive/20261210-magpie-gw独立网关-phase1方案.md` | 方案独立化决策记录（28799 B，2026-12-13 归档） |
| `solutions/magpie-gw/docs/access-and-keys.md`、`docs/mcp-and-models.md`、`docs/upgrade-strategy.md` | 方案内散页（未编号，见 10.1 G-16） |

---

## 3 术语和定义

| 术语 | 定义与出处 |
|---|---|
| magpie-gw | 本方案标识：一台宿主仅运行 Tailscale + Magpie + Caddy 三容器的独立纯网关栈（README.md:3-5） |
| netns 共享 | magpie 与 caddy 容器以 `network_mode: "service:magpie-ts"` 共享 Tailscale 容器网络命名空间，对外统一经 TS 网络栈（docker-compose.yml:52、92） |
| caller key / caller-keys.json | magpie 网关侧的调用方凭据文件；网关主 Key 以 caller key 形态种入，绑定调用方身份与可用模型，实现用量控制（docker-compose.yml:62、docker-entrypoint.sh:225-227） |
| gateway key 三把制 | `gateway_key_deploy` / `gateway_key_usage` / `gateway_key_dev` 三把网关 Key，`CADDY_GATEWAY_KEYS` 以「\|」分隔同入口生效、任一命中放行，便于审计与单独轮换（docker-compose.yml:99；docs/access-and-keys.md §0） |
| web_key | 面板登录 Key（README.md:84） |
| redact 脱敏 | magpie 内置密钥替换脱敏开关，`MAGPIE_REDACT=1` 默认启用，内置默认规则、批示不改规则集（docker-compose.yml:69；docker-entrypoint.sh:114-120） |
| our-free-model | magpie 托管的免费模型聚合通道；对外须使用规范 id `our-free-model/<原id>`（docs/mcp-and-models.md §2.1） |
| stable 通道 | 自研 magpie 镜像的稳定版规范 tag，由 mirror-sync CI 每夜指向最新上游稳定版（magpie/Dockerfile:2-12；docs/upgrade-strategy.md §1） |
| TS serve | `tailscale serve --https=443` 将 netns 内 443 终结后转发 `http://127.0.0.1:8080` 的明文后端（caddy/Caddyfile:111-112；deploy-up.sh:354-363） |
| 万能证书 | 覆盖全部入口名与通配 SAN 的自签证书（SAN=DNS:magpie-ts,localhost,\<FQDN\> + IP:\<LAN\>,\<TS\>,127.0.0.1），TS IPv4 无域名场景由 Caddy internal CA 自签（deploy-up.sh:73-102；caddy/Caddyfile:3-8） |
| default_sni | 裸 IP 无 SNI 握手的兜底站点名，取 LAN IP（caddy/Caddyfile:10-20） |
| k= 直登 | 面板 URL 携带 `?k=<web_key>` 即用链接；Caddy 以 `header_up Host magpie-ts` 统一反代身份，绕开 magpie 对「自身 base Host」忽略 `?k=` 的行为，全入口返回 303 置 cookie（caddy/Caddyfile:55、74） |
| /help 帮助页 | `https://…/help/` 静态帮助页（服务清单、账号、凭证指引），Basic 认证 `help/credentials.help_password` 强制密码门（caddy/Caddyfile:31-46） |
| PANEL_HOST | 面板可信任 Host；反代固定 Host 为完整 MagicDNS FQDN，修复 magpie 拒绝陌生 Host 头导致的 IP 直连 401（docker-compose.yml:102；deploy-up.sh:163-171） |
| config.yaml 唯一源 | 部署配置唯一事实源 `deploy/config.yaml`（软链入口），yaml-only，旧 gw-state.yaml 自动迁移（README.md:40-58；common/config-lib.sh:5-15） |
| deploy-kit | 一键部署镜像（唯一部署方式，v5 批示⑤；deploy-kit/Dockerfile） |
| verify-gw 六模式 | `reach\|panel\|gateway\|model\|mcp\|help` 六种自检模式（另有 `all` 与无参动态 help）（tools/verify-gw.sh:7-11） |
| 18 绿基线 | 部署横幅要求 `verify-gw.sh all` 应 `PASS=18 FAIL=0`（deploy-up.sh:423；README.md:88） |
| DEBUG_LAN_PORTS | 调试开关：置 1 时向宿主回环发布 127.0.0.1:3430/3425，纯 TS 口径保持 0 不发布端口（docker-compose.yml:9-10） |

---

## 4 方案定位与边界

### 4.1 方案定位（用户口径，照录）

magpie-gw 的定位是：**为 DSH 等 Agent 提供模型与 MCP 的接口；对密钥进行替换脱敏，并支持控制模型的使用。**

该口径在架构上落为四个能力域（见 4.2），逐项有实现锚点（见第 5 章）。

### 4.2 属于本方案的能力域

| 能力域 | 内容 | 实现锚点 |
|---|---|---|
| 模型接口 | OpenAI 兼容 `/v1/*`（models/chat completions），上游供应商聚合（zhipu 等）与 our-free-model 免费通道；模型 id 以 `/v1/models` 为准 | caddy/Caddyfile:70-77；docs/mcp-and-models.md §2 |
| MCP 接口 | 网关转发 `/mcp/*`（含 MCP hub 端点），服务端凭据面板录入管理 | caddy/Caddyfile:70-77；tools/verify-gw.sh:66；docs/mcp-and-models.md §3 |
| 密钥替换脱敏 | magpie 内置 redact 脱敏（默认启用、不改规则集）＋网关层 caller key 替换（外部只见 gateway key，真实供应商 Key 仅存 `/data` 本地卷） | docker-entrypoint.sh:114-120；docker-compose.yml:62、69；docs/19 L135-136 |
| 模型使用控制 | caller key 绑定：gateway key 以 caller key 形态种入 caller-keys.json（仅 serve 模式种入），三把制按部署测试/正常使用/开发场景分离，可单独轮换与审计 | docker-entrypoint.sh:225-227；deploy-up.sh:387-388；docs/access-and-keys.md §0 |

### 4.3 边界（不在本方案范围）

| 边界项 | 归属 | 说明 |
|---|---|---|
| MCP 服务的**供给** | REQ-001 mcp-gw | 局域网独立 MCP 网关（8888 端口）提供的 MCP 服务建设；本方案仅经 mcp-hub 配置**消费**（见 6.2） |
| 公网代理通道 | devbox-ts 域 | 公网入站代理通道建设归 devbox-ts；本方案对外入口仅依赖 Tailscale tailnet（docker-compose.yml:66-67 `MAGPIE_ALLOW_IPS`） |
| DSH 应用层 | REQ-004 devbox-dsh | DSH 运行时与 cordis provider 配置属 devbox-dsh 方案；本方案为其上游（见 6.1） |
| 上游免费额度本身 | 外部依赖 | 免费模型通道额度动态变化，耗尽属上游限制而非部署故障（README.md:107-110；verify-gw.sh 429 记 `[LIMIT]` 不计 FAIL） |

### 4.4 全局需求序号关系

| 序号 | 方案 | 与本方案关系 |
|---|---|---|
| REQ-001 | mcp-gw | 下游补充服务源：局域网 MCP 服务经 magpie 面板 mcp-hub 配置消费其 8888 端口（6.2） |
| REQ-002 | magpie-gw | 本方案 |
| REQ-003 | devbox-ssh | 基座镜像方案（分层链上游，无直接运行时依赖） |
| REQ-004 | devbox-dsh | 上游消费方：DSH Agent 经网关 Key 调用模型与 MCP（6.1） |
| REQ-005 | devbox-ts | 域边界：公网代理通道归其域（4.3）；本方案自带独立 magpie-ts 身份卷，与 devbox 栈 TS 身份互不干扰（docker-compose.yml:41） |

---

## 5 架构与组件

### 5.1 总体架构

一台宿主仅允许一套栈（整机唯一栈契约，README.md:65-78），三容器共享网络命名空间：

```
外部调用方（DSH Agent / pi CLI / 浏览器 / MCP 客户端）
   │  ① LAN 入口：https://<出网口 eno1 192.168.x.213/24>:8000      （宿主发布端口 8000，docker-compose.yml:35-39）
   │  ② TS 入口： https://<TS IPv4>/ 与 https://magpie-ts/（FQDN 通配 {$TS_DNS_SUFFIX}）  （netns :443，tailscale serve→127.0.0.1:8080）
   │  ③ 本机回环（调试）：127.0.0.1:3425 / 127.0.0.1:3430                 （仅 DEBUG_LAN_PORTS=1，docker-compose.yml:9-10）
   ▼
Caddy（:8000 HTTPS / :8080 TS serve 明文后端 / :8082 tls-ask）
   │  @lankey 校验 CADDY_GATEWAY_KEYS（/v1/*、/mcp/* 无 Bearer 即 401）
   │  面板/help 反代固定 Host magpie-ts → k= 直登 303 置 cookie
   ▼
magpie serve（同进程：gateway :3425 + web :3430 + 控制台托管 18990/18900）
   ▼
上游模型供应商（zhipu 等，Key 仅存 /data 卷）/ MCP 服务（含局域网 REQ-001 mcp-gw :8888，经 mcp-hub 配置）

旁路：magpie-ts 容器持 Tailscale（节点名固定 magpie-ts），magpie/caddy 共享其 netns；
     netns 级 DNS 223.5.5.5/119.29.29.29（v20-P4.5，musl AAAA 并发超时根治，docker-compose.yml:19-21）。
```

端口矩阵与入口矩阵详见附录 B。

### 5.2 magpie 容器与自研镜像链

**镜像来源**（magpie/Dockerfile）：自研镜像 RF v14·D6——官方稳定版 + 插件兼容版烘焙；CI `mirror-sync` 每夜构建，tag `ghcr.io/zeek.zhao-dsrd/magpie:<官方版本>-<YYYYMMDD-HHMM>`（+latest），构建以 `MAGPIE_UPSTREAM=ghcr.io/yetone/magpie@sha256:<digest>` 锁定上游（magpie/Dockerfile:2-12）；builder 段 node:22-bookworm-slim 跑 `tools/build/gen-magpie-plugin-list.sh` 生成兼容清单，官方版本号由 CI 显式传入（builder 内匿名拉 GitHub API 限流教训，magpie/Dockerfile:17-41）；构建期烘焙插件真实注册进 plugins.yml（0.1.59xx 只认注册表，纯拷树不注册的 RF-005 M1 实锤；timeout 180s + 重试 1 次，magpie/Dockerfile:48-67）；final 段预建 `/data` 并 `chown 1000:1000`（卷挂载点权限保障，升级 recreate 数据不丢）＋ gosu（magpie/Dockerfile:69-74）。

**入口脚本五阶段**（magpie/docker-entrypoint.sh，227 行）：

1. 属主与降权：强制 `HOME=/data`（官方 HOME=/config/home 匿名卷随重建丢弃，已规避）→ root 增量 chown 数据卷 → gosu 降权重跑（:14-37）。
2. 插件与供应商种子：烘焙插件整树拷贝（卷空才拷）；种子插件 `plugin add` 幂等后台化（CI 冷环境实锤前台阻塞致 serve 不 bind、部署门禁 120s 必失败；v18 P1 教训 `plugin list --json` 超 MAX_ARG_STRLEN E2BIG 改临时文件；timeout 45s 失败仅告警下次重试，:40-84）；`MAGPIE_PROVIDERS` 供应商种子幂等 `provider add`（:86-96）。
3. DSH 检测 shim：magpie Agents 页靠 `dsh --version` 判安装态，容器内无 dsh 时放只答版本的 shim 并 PATH 注入（:98-107）；`/data/.dsh` 共享卷缺失仅告警（:109-111）。
4. 脱敏与桥接：`MAGPIE_REDACT=1` → `magpie settings set redact on`（内置默认规则，幂等；批示不改规则集，:114-120）；RF-007 `_lib_glue` 桥接 30s 幂等循环（/data/library → DSH 原生 AGENTS.md/PROJECT.md 托管块 + skills 内容级 diff 镜像 + settings.yaml 还原，:122-183）；`MAGPIE_CONSOLE_AUTO` 控制台托管（AUTO=1 默认：仅写 plugin options（托管口 18900/18990），由 magpie 宿主懒启动；AUTO=2 glue 预启动 runner 仅调试，:185-223）。
5. 启动终态：`exec magpie serve --web=${MAGPIE_WEB_ADDR:-0.0.0.0:3430}`——gateway+web 同进程；**仅 serve 模式把 `MAGPIE_GW_USAGE_KEY` 种入 caller-keys.json**（web 模式不种则 DSH 供给链 401，2026-12-07 实测），gateway 监听 `MAGPIE_ADDR`（3425）（:225-227）。

### 5.3 Caddy 入口层（四站口径）

用户口径「Caddy 四站（LAN:8000 面板/help、TS IP/短名/FQDN）」对应实况如下（caddy/Caddyfile，113 行）：

| 口径入口 | Caddy 实况 |
|---|---|
| LAN:8000（面板/help） | `:8000` 站点：catch-all 任意 SNI/Host，手动万能自签证书；`@lankey` 校验（/v1/*、/mcp/* 无 Bearer 401，有则反代 127.0.0.1:3425）；面板/help 反代 3430；`/console/*` → 18990；help_page snippet（Basic 认证 + strip_prefix + file_server /srv/help）（:48-77、31-46） |
| TS IP / 短名 / FQDN（:443） | HTTPS :443 由 tailscale serve 承担（caddy 直听 443 旧形态退役，netns 内与 tailscaled 抢口；v20-P4.2o）→ `http://:8080` 站点，路由与 :8000 相同（:79-112）；TS IPv4 无域名 → Caddy internal CA 自签；FQDN 通配 `{$TS_DNS_SUFFIX}` 兼容旧书签；短名 `https://magpie-ts` 直达（:3-8） |
| on-demand ask | `:8082` tls-ask 端点（仅 netns 内部）（:22-25） |
| 全局兜底 | default_sni/fallback_sni=LAN IP（裸 IP 无 SNI 握手兜底）、admin off、auto_https disable_redirects（:10-20）；HTTP :80 提示页已下线（v20-P3 复查⑦，用途由 /help 承担，:108） |

`k=` 直登 303 形态的机制：面板统一以 magpie-ts 身份反代（`header_up Host magpie-ts`），绕开 magpie 对「自身 base Host」忽略 `?k=` 的行为，故全部入口的 `?k=<web_key>` 均返回 303 置 cookie（caddy/Caddyfile:55、74）。

### 5.4 magpie-ts 容器（Tailscale 持有者）

固定节点名 `magpie-ts`（container_name `magpie-gw-ts`，deploy-up.sh 硬校验，docker-compose.yml:22-23、deploy-up.sh:180-182）；独立身份卷 `magpie-gw-ts-state`（与 devbox 栈 TS 身份互不干扰，docker-compose.yml:41）；镜像 `ghcr.io/zeek.zhao-dsrd/tailscale:latest`（:18）；TS 固定名保障脚本 `tools/tailscale/scripts/create-node.sh`（v20-P4.4 守卫：ts 已注册有 100.x IP 时整段跳过防误删活节点，deploy-up.sh:296-306）；authkey 可空=无 TS 模式（仅起 magpie+caddy，deploy-up.sh:183-185、308-341）。

### 5.5 密钥脱敏子域（能力域③的实现闭环）

- **开关层**：`MAGPIE_REDACT=1` 默认启用，`docker-entrypoint.sh:114-120` 执行 `magpie settings set redact on`（幂等）；未设则不动，devbox 共用本入口不受影响；内置默认规则集，批示不改。
- **替换层**：外部调用方仅持有 gateway key（`MAGPIE_GW_USAGE_KEY` 同值），真实上游供应商 Key（zhipu sk-… 等）仅经面板录入、落 `/data` 卷本地保存、不回显不外发（docker-compose.yml:64；docs/19 L135-136）；`MAGPIE_PROVIDERS` 仅作首启种子。
- **边界**：备份快照自包含（含 gh_token），敏感件换机恢复单点，见 10.6⑧。

### 5.6 模型用量控制子域（能力域④的实现闭环）

- **caller key 绑定**：gateway key 以 caller key 形态种入 caller-keys.json（仅 serve 模式，docker-entrypoint.sh:225-227），调用方身份与可用模型由此绑定；部署后再以 `magpie gateway-key add deploy-seed --key ${MAGPIE_GW_USAGE_KEY}` 幂等补种（deploy-up.sh:387-388）。
- **三把制场景分离**：`gateway_key_deploy`（部署测试）/ `gateway_key_usage`（正常使用主 Key，远端 DSH 同值引用）/ `gateway_key_dev`（开发），三把同一入口生效、任一命中放行，便于审计与单独轮换（docs/access-and-keys.md §0；deploy-up.sh:110-115）。
- **入口层前置鉴权**：Caddy `@lankey` 对 `/v1/*`、`/mcp/*` 校验 `CADDY_GATEWAY_KEYS`，无 Bearer 直接 401（caddy/Caddyfile:70-77），未到 magpie 即拦截。
- **额度控制**：免费通道额度由上游动态控制，429 记 `[LIMIT]` 不计部署 FAIL（tools/verify-gw.sh:116-128）。

---

## 6 方案间关系

### 6.1 上游消费：DSH Agent → magpie-gw

用户口径（照录）：**DSH Agent 经 `MAGPIE_GW_USAGE_KEY` 走 127.0.0.1:3425 网关。**

机制实况：

- 127.0.0.1:3425 为网关原始监听口（gateway，`MAGPIE_ADDR`）的宿主回环发布形态，仅当 `meta.debug_lan_ports=1` 时由 compose 发布且仅绑定回环（docker-compose.yml:9-10）；即该口径描述的是**同宿主回环直连**形态，绕过 Caddy 入口层。
- Key 侧：devbox-dsh cordis 配置 `providers.magpie.apiKeyEnv=MAGPIE_GW_USAGE_KEY` 指向 magpie `/v1`（docs/19 L148-150）；该值与 `credentials.gateway_key_usage` 同值（docs/19 登记册 #3）。
- 远端（跨机）形态：`baseURL: http://<ts_ipv4>:3425/v1`（示例模板）或经 HTTPS 入口 `https://<TS的IPv4>/v1`（README.md:92-100；deploy/deploy-state.yaml.example:36-41）。
- 纯 TS 口径默认 `debug_lan_ports=0` 时不发布回环端口，上游一律走 HTTPS 入口（docker-compose.yml:7-10）。

### 6.2 下游消费：局域网 MCP 补充服务（REQ-001 mcp-gw）

用户口径（照录）：**局域网 MCP 补充服务：经 mcp-hub 配置消费 REQ-001 mcp-gw 的 8888 端口。**

机制实况：magpie 面板提供 MCP hub 端点（`<入口>/mcp/magpie/hub`，tools/verify-gw.sh:66）；MCP 服务端凭据在面板「设置 → MCP」录入，仅存本地 `/data` 卷、可即时启停（docs/mcp-and-models.md §3）；局域网 REQ-001 mcp-gw 的 8888 端口服务即作为此类 MCP 服务源被 hub 配置消费；外部经网关的 `/mcp/*` 调用由 Caddy 反代至 3425（caddy/Caddyfile:70-77）。注意边界：MCP 服务的**供给与建设**归 REQ-001，本方案仅消费。

### 6.3 面板跳转链

| 链路 | 形态 | 证据 |
|---|---|---|
| devbox 面板 → magpie 面板 | `?k=<web_key>` 即用链接（副本 `/var/lib/devbox/magpie-web-key`，45-gw.sh 持久化 0600） | docs/19 L148-150 |
| help 页 → 面板/质检报告 | `/help/` 页内「常用直达」含面板与报告入口 | tools/verify-gw.sh:142-152；deploy-up.sh:244-266 |
| deploy-up 横幅 → 三链路 URL | 帮助页（LAN/TS 域名/TS IPv4 三地址）＋ 面板 `?k=` 两链路 ＋ 质检报告 URL | deploy-up.sh:400-427 |

### 6.4 调用矩阵

| 调用方 | 入口 | 鉴权 | Caddy 判定 | 上游 | 证据 |
|---|---|---|---|---|---|
| DSH Agent（同宿主） | 127.0.0.1:3425（DEBUG_LAN_PORTS=1） | Bearer `MAGPIE_GW_USAGE_KEY` | 不经 Caddy | magpie gateway 直连 | docker-compose.yml:9-10；docs/19 L149 |
| DSH Agent / pi CLI（远端） | https://\<TS IPv4\>/v1 或 LAN :8000/v1 | Bearer gateway key（usage） | @lankey 命中放行 → 3425 | magpie gateway | caddy/Caddyfile:70-77；README.md:92-100 |
| 浏览器（面板） | 任一入口 `/`（`?k=web_key`） | web_key 经 k= 直登 | 反代固定 Host magpie-ts → 303 置 cookie | magpie web 3430 | caddy/Caddyfile:48-77 |
| MCP 客户端 | `<入口>/mcp/magpie/hub` | Bearer gateway key | @lankey → 3425 | magpie gateway | tools/verify-gw.sh:66 |
| magpie 面板（MCP hub 配置） | 局域网 REQ-001 mcp-gw :8888 | 各服务自身凭据（面板录入） | —（出站） | REQ-001 供给 | docs/mcp-and-models.md §3 |
| 浏览器（help 页） | `<入口>/help/` | Basic `help/credentials.help_password` | basic_auth snippet → 静态 /srv/help | Caddy 本地 | caddy/Caddyfile:31-46 |
| 部署/质检脚本 | 3430 探活 / access.lan 入口 | 环境注入 GK/HPW | healthcheck 2xx/3xx/401 判健康 | magpie web / 各服务 test | docker-compose.yml:83、116；tools/quality-check.sh |

### 6.5 与 devbox 栈的分工

develop/devbox/local 自 v20 D2 起为两容器（ts+devbox），Magpie 一律由本方案栈承担（AGENTS.md §2.1）；`MAGPIE_ALLOW_IPS=100.64.0.0/10,127.0.0.0/8,192.168.x.0/24` 放行 tailnet CGNAT + 回环 + LAN（docker-compose.yml:66-67，纯 TS 口径只放行前两者为口径注释）；两栈 Tailscale 身份卷相互独立（docker-compose.yml:41）。

---

## 7 部署形态

### 7.1 deploy-kit 一键部署（唯一部署方式）

v5 批示⑤确定 deploy-kit 为唯一部署方式（原本地 deploy.sh 已删，README.md:20-38）；kit 镜像 `FROM docker:27-cli`，ENTRYPOINT 固定 bash + CMD install.sh（兼容企业 wrapper，v20-P4 终修），构建上下文为仓库根以携带 `common/`（deploy-kit/Dockerfile；2026-12-13 批示 common 提升仓库顶层）。非交互仅两个必填 env：`TS_AUTHKEY`、`GH_TOKEN`（缺省仅影响备份推送不阻断）；其余全默认：web_key/三把网关 Key 自动生成、TS 节点 magpie-ts、LAN IP 自动探测、magpie stable。演练用 `DRYRUN=1`。

### 7.2 config.yaml 唯一源（配置一份化）

- 唯一配置文件 `deploy/config.yaml`（软链入口），v20-P4 起 yaml-only，gw-deploy.env/.env/deploy/config-from-backup.yaml/backup.token 全部退役（README.md:53-58）。
- 物理两份来源二选一：`remote-config.yaml`（备份仓快照，`tools/fetch-config.sh` 拉取后自动软链）或 `local-config.yaml`（kit install 全新生成，同 schema）；`tools/make-backup.sh` 推回备份仓闭环；旧 gw-state.yaml 首次运行自动迁移（README.md:40-51）。
- 解析库 `common/config-lib.sh`（v20-P2）：cfg_resolve（config.yaml→local→remote）、cfg_get/cfg_set（PyYAML 优先 sed 降级）、cfg_migrate_legacy、detect_host_work、kit_autowire；全库 bash/awk 零外部依赖（common/config-lib.sh:5-307）。
- schema：meta/access/services/ports/credentials/tailscale/deploy（common/config-lib.sh:11-15）。

### 7.3 deploy-up.sh 渲染与启动流（429 行，v3 2026-12-13）

七步：① 硬校验（TS 节点名 magpie-ts；MAGPIE_GATEWAY_KEY/MAGPIE_WEB_KEY/CADDY_GATEWAY_KEYS 非空；authkey 可空=无 TS 模式，deploy-up.sh:180-189）→ ② env 渲染（三把 Key → `MAGPIE_GW_USAGE_KEY`+`CADDY_GATEWAY_KEYS`；web_key/providers/console/redact；新旧键双读回落，:104-177）→ ③ TLS 万能证书（openssl P-256 825 天，SAN 全入口，:73-102）→ ④ 物料渲染（Caddyfile 占位符、glue 目录、/help 静态页，:197-266）→ ⑤ 镜像更新检测（stable digest 对比交互拉取；registry 不可达本地兜底 magpie:local，:268-294）→ ⑥ compose up ＋ tailscale serve 幂等恢复（:308-363）→ ⑦ 幂等 seed ＋ 质检报告 ＋ 部署横幅（:364-427）。配套：`SKIP_UP=1` 仅渲染即退出（CI/冷启动干跑，:191-195）；v20-P4.2h ERR trap 打印文件/行号/函数链（:17-20）。

### 7.4 help 密码链与 PANEL_HOST 渲染

- help 密码唯一落点 `deploy/config.yaml` `credentials.help_password`：缺失时 `openssl rand -hex 8` 生成并 cfg_set 写回（提示跑 make-backup.sh 固化）；`HELP_USER` 默认 help（唯一源=备份配置）；bcrypt hash 缓存 `deploy.help_hash_bcrypt`——密码不变复用旧 hash，防止每次随机 salt 致 caddy 无谓 Recreate；hash 经 caddy:2 镜像 `caddy hash-password` 计算，`$`→`$$` 转义防 compose env 插值（deploy-up.sh:134-162）。
- PANEL_HOST 渲染：magpie 拒绝陌生 Host 头（IP 直连 401 根因）→ 面板反代固定 Host = 完整 MagicDNS FQDN（`access.lan` 剥 scheme，缺失时探测 `node_name.MagicDNSSuffix`）（deploy-up.sh:163-171；docker-compose.yml:102）。

### 7.5 冷启动、升级与回滚

- 冷启动一键部署路径与唯一栈契约见 README.md:65-78；`SKIP_UP=1` 可无 TS 先渲染。
- 升级（docs/upgrade-strategy.md）：上游每日发版 → mirror-sync 每夜抓最新稳定版推 `<版本号>`/`<版本号>-<日期>`/`stable` 三 tag（latest 不用；版本 tag 保留 3 个可回滚，§1）；升级只重建 magpie 容器（<10s），数据卷/TS 身份/Caddy 证书均不受影响（§2）；「升级三不原则」：不删数据卷、`--force-recreate` 只重建容器、插件种子幂等补装（§v20-P3 补遗）。
- 回滚：镜像 tag 指回旧版本后 `deploy-up.sh up -d`（docs/upgrade-strategy.md §4；README 同口径）。

---

## 8 接口契约

### 8.1 网关 3425（模型与 MCP 接口）

| 项 | 契约 |
|---|---|
| 监听 | `MAGPIE_ADDR`（3425），gateway 与 web 同进程（docker-entrypoint.sh:225-227） |
| 模型路径 | OpenAI 兼容 `/v1/models`、`/v1/chat/completions`；模型 id 以 `/v1/models` 为准；our-free-model 通道须规范 id `our-free-model/<原id>`（docs/mcp-and-models.md §2.1） |
| MCP 路径 | `/mcp/*`（含 hub 端点 `/mcp/magpie/hub`，initialize 握手 protocolVersion 2024-11-05，tools/verify-gw.sh:66、130-140） |
| 鉴权 | Bearer gateway key（三把任一）；Caddy 层前置校验 `CADDY_GATEWAY_KEYS`（caddy/Caddyfile:70-77） |
| caller key | `MAGPIE_GW_USAGE_KEY` 仅 serve 模式种入 caller-keys.json；部署后 `gateway-key add deploy-seed` 幂等补种（docker-entrypoint.sh:225-227；deploy-up.sh:387-388） |
| 对外暴露 | 默认不发布宿主端口；`DEBUG_LAN_PORTS=1` 时仅 127.0.0.1 回环（docker-compose.yml:9-10） |

### 8.2 面板 3430

| 项 | 契约 |
|---|---|
| 监听 | `MAGPIE_WEB_ADDR=0.0.0.0:3430`（magpie/Dockerfile:73） |
| 登录 | web_key；`?k=<web_key>` 直登全入口生效：Caddy `header_up Host magpie-ts` → magpie 返回 303 置 cookie（caddy/Caddyfile:55、74） |
| Host 校验 | magpie 拒绝陌生 Host 头 → 反代固定 PANEL_HOST（MagicDNS FQDN）（deploy-up.sh:163-171） |
| 附属 | `/console/*` → 18990 控制台（MAGPIE_CONSOLE_AUTO 托管，docker-entrypoint.sh:185-223）；healthcheck curl 127.0.0.1:3430（docker-compose.yml:83） |

### 8.3 /help 帮助页

| 项 | 契约 |
|---|---|
| 路径 | `<入口>/help/`（strip_prefix → 静态 /srv/help） |
| 鉴权 | Basic `help/credentials.help_password`（HELP_USER 默认 help，唯一源=备份配置） |
| 内容 | 服务清单、账号、凭证段（gen-help.sh 只读本地 config.yaml 生成；失败落占位页；栈在跑时须 recreate caddy 吃新页——bind 单文件 inode 钉死） |
| 证据 | caddy/Caddyfile:31-46；deploy-up.sh:244-266 |

### 8.4 入口形态（四入口）

| 入口 | 形态 | 证书 | 证据 |
|---|---|---|---|
| 127.0.0.1:8000 | 本机（v3 起已并入 :8000 catch-all 口径） | 万能自签 | caddy/Caddyfile:3-8 |
| https://\<LAN IP\>:8000 | LAN（宿主发布端口 8000，出网口 eno1） | 万能自签（浏览器信任一次） | docker-compose.yml:35-39 |
| https://\<TS IPv4\>/ | TS（netns :443，tailscale serve→:8080） | internal CA 自签 | caddy/Caddyfile:3-8、111-112 |
| https://magpie-ts/ 与 FQDN 通配 | TS 短名/MagicDNS FQDN（兼容旧书签） | internal CA 自签 | caddy/Caddyfile:3-8 |

### 8.5 verify-gw 六模式（自检契约）

| 模式 | 判据 | 证据 |
|---|---|---|
| reach | 三地址 × 4 路径（/、/v1/models、/mcp/magpie/hub、/help/），2xx/3xx/401/403 视为可达 | verify-gw.sh:83-92 |
| panel | 上游 3430 303 挑战 ＋ 经 Caddy <5xx（cookie 会话型，curl 无法完整模拟；真实渲染归浏览器验收） | verify-gw.sh:94-105 |
| gateway | /v1/models 200 且 data.id 非空 | verify-gw.sh:107-114 |
| model | chat our-free-model/kilo-auto/free 返回 choices/content；429=上游额度（[LIMIT] 不计 FAIL） | verify-gw.sh:116-128 |
| mcp | initialize 握手返回 capabilities | verify-gw.sh:130-140 |
| help | 无凭据 401 ＋ 带凭据 200 含「常用直达」 | verify-gw.sh:142-152 |

用法：六模式任选 / `all` 汇总（FAIL≠0 exit 1）/ 无参动态 help（端点清单由配置生成）；`--config` 可指定配置（verify-gw.sh:7-11、155-158）。TS 入口口径=Caddyfile :443 站点：踩坑已固化——用 :8000 打 TS IP 会落 caddy 无匹配兜底 200 空响应致全误判（verify-gw.sh:36-41）。基线：`all` 应 `PASS=18 FAIL=0`（deploy-up.sh:423；README.md:88）。

### 8.6 密钥与凭证接口（键名级，零密钥值）

| 凭证 | 形态 | 证据 |
|---|---|---|
| gateway_key_deploy / gateway_key_usage / gateway_key_dev | config.yaml `credentials.*`；usage 为网关主 Key（env `MAGPIE_GW_USAGE_KEY`），三把并入 `CADDY_GATEWAY_KEYS` | deploy-up.sh:110-115；docs/19 登记册 #3～#5 |
| web_key | 面板登录 Key（≥16 字符；D5 教训 magpie 最短 16 字符） | docs/19 #2 |
| help 账号 | `credentials.help_user` + `credentials.help_password`（bcrypt 渲染） | deploy-up.sh:134-162；docs/19 #6 |
| MAGPIE_PROVIDERS | 上游供应商种子（仅本地 /data，首启种子） | docker-compose.yml:64；docs/19 #21 |
| 面板 MCP 凭据 | 面板录入，仅存本地 /data 卷 | docs/19 #22；docs/mcp-and-models.md §3 |
| TS_AUTHKEY | 可空=无 TS 模式 | docs/19 #7；deploy-up.sh:183-185 |
| GH_TOKEN | 备份仓 PAT（gh CLI 直用；备份快照自包含） | docker-compose.yml:76；README.md:53-58 |

---

## 9 测试与验证

### 9.1 运行时自检（tools/verify-gw.sh）

v1.0（2026-12-12）：只证明 magpie-gw 自身服务对外正常（不依赖不关联 DevBox/DSH）；判据=服务「有输入输出」；六模式＋all＋无参动态 help（8.5 表）。部署完成横幅将其作为验收门禁：「verify-gw.sh all（应 PASS=18 FAIL=0）」（deploy-up.sh:423）。

### 9.2 质检报告（tools/quality-check.sh）

v20-P4（2026-12-13 批示②）：读 config.yaml `services[].test` 逐条 `bash -c` 执行（GK_USAGE/GK_DEPLOY/HPW/TS_HOSTNAME 注入；`QC_BASE=access.lan` 回落 https://127.0.0.1:8000，宿主视角 TS 域名不可达），结果生成 `generated/quality-report.html`（PASS/FAIL/SKIP＋输出摘要 240 字符）；退出码仅作信号：全 PASS=0、有 FAIL=1（不中断调用方）（tools/quality-check.sh 全文）。

### 9.3 BATS 测试（tests/）

- 入口唯一：`tests/run-tests.sh`（bats tests/*.bats；`SKIP_LIVE=1` 跳过真实服务用例供 CI；报告 `tests/out/report-<时间戳>.txt` 保留最近 3 份）。
- 用例集：render.bats / compose.bats / patch.bats / live.bats / backup.bats ＋ gateway.sh ＋ MANUAL.md ＋ fixtures/。
- backup.bats（v20-P3 备份优化方案一/二）：6 用例离线跑 make-backup.sh（fixture 占位值、DRY_RUN=1）：v4 渲染产出服务清单且 validate 合规（服务条目=5）、panel 条目三入口 url 均拼 `?k=fixture-web-key`、每条目带 test 与凭证 where 注释、help_user 进唯一源（账号=help）、validate 负例（删 help_user 不合规）、gen-help 帮助页含 5 服务/账号/凭证段。
- 已知违规：bats 文件依赖 `BATS_TEST_FILENAME` 违反红线（docs/16 §7.4，G-14，待整改，见 10.1）。

### 9.4 CI 与验收口径

- GitHub CI：`.github/workflows/magpie-gw-build.yml`，离线用例（compose config、Caddyfile 校验、渲染器单测、example 完整性）（README.md:102-105；AGENTS.md §2.1 工作流名册）。
- 部署验收口径：横幅三链路 URL 可达 ＋ 质检报告生成 ＋ `verify-gw.sh all` 18 绿基线（deploy-up.sh:400-427）。
- 诚实性声明：本文档撰写会话（2026-12-14）未执行任何测试与部署动作；上述均为对既有仓库实况的引证记录，复核动作标注「待执行」。

---

## 10 工程遗留问题

> 本章独立记录方案现存债务与勘查发现；除注明「已固化」外均为现状记录，处置动作一律「待执行」并标注归属。

### 10.1 规范整改项（docs/16 §10，均待执行）

| 编号 | 内容 | 现状证据 |
|---|---|---|
| G-14 | bats 依赖 `BATS_TEST_FILENAME` 违反红线，须改造为入口注入 ROOT | docs/16 §7.4：tests/render.bats:5、live.bats:6、patch.bats:6、compose.bats:5、tools/tailscale/tests/tailscale.bats:6 |
| G-15 | tools 分区不完整（runtime/build/ops 归位）；verify-gw.sh 更名或映射 verify 统一口径 | docs/16 §10；附录 A tools 平铺＋build/＋tailscale/ |
| G-16 | 方案内 docs 未编号散页（access-and-keys/mcp-and-models/upgrade-strategy/backup-optimization-plan/过程记录），缺 01-方案总览/04-变更记录 | docs/16 §9.3 |
| G-17 | deploy/ 与 deploy-kit/ 部署口径并存；deploy-up.sh 位置迁根或注释映射 | docs/16 §10 |

### 10.2 待确认项（需求方拍板，docs/16 §10.1）

- K-1：方案级 deploy-kit（magpie-gw-deploy-kit）与全仓唯一编排 kit（devbox-stack:kit）的收敛关系。〔已随移除关闭（2026-12-14，docs/18）：全仓唯一编排 kit 不再回补，本项收敛诉求消解；D-2 批示留痕待需求方补签〕
- K-3：magpie-gw 是否纳入 layered-image-build 分层引擎清单（现为自行构建 magpie/gw 镜像，docs/16 §8.3）。

### 10.3 模板化与共享库债务（docs/14）

- deploy-up.sh 模板化迁移排**最后一位**（428 行，ERR trap 与 SKIP_UP 特性上移进骨架后回接；迁移顺序 mcp-gw→devbox-ssh→magpie-gw）（docs/14 §8）。
- 备份链路：本方案 tools/{make-backup,fetch-config}.sh 为 backup-lib 的**参照实现**（多候选路径探测后 source 正源 common/backup-lib.sh）；BK_GIT_FALLBACK=1 读链路回流须保证本方案行为不变（docs/14 §4.2、§7.2）。
- common/config-lib.sh 正源 13967B（含 v20-P4.2k cfg_set 修复）；其余方案目录副本为旧版——反向警示本方案不得私拷副本（docs/14 §4.2 附属）。
- docs/15-通用一键还原规范.md 尚未入库，引用先行固定（docs/16 §2；docs/14 G-22）。

### 10.4 待办池（issues/README.md）

- R4：pi CLI 的 MCP 深测扩展（magpie-gw phase1 §10 遗留，低优；CLI 深测 pi MCP 为待扩展项，docs/mcp-and-models.md §3）。
- GHCR 包权限治理（软删除包名占用）（issues/README.md 待办池）。

### 10.5 已知运行问题（README.md:107-110）

- 免费模型通道额度动态变化：8 个 `*-free` 简名通道 2026-12-10 额度耗尽待恢复，以 tools/test-models.sh 实测为准。
- develop/devbox/local/scripts/backup-deploy-values.sh 首推必跳过：magpie-gw 备份按手工约定推私有仓，devbox 方案修复。

### 10.6 本次勘查发现（2026-12-14，新增记录）

1. `deploy/deploy-state.yaml.example` 仍为旧 STATE 代 schema（meta.debug_lan_ports/tailscale/magpie/images 段），与 config-lib.sh 新 schema（meta/access/services/ports/credentials/tailscale/deploy）存在代差；deploy-up.sh 以新键优先旧键回落双读，暂未阻断，example 待对齐（待执行）。
2. docker-compose.yml:7 注释「宿主 80/443，80 仅提示页」与 caddy/Caddyfile:108「:80 提示页已下线（v20-P3 复查⑦）」存在注释漂移（待执行：注释同步）。
3. README.md:84 示例地址使用示例 IP 110.242.68.66，与现网出网口 eno1（192.168.x.213/24）不同；属文档示例值，实际以 config.yaml access 段为准（记录即可）。
4. docs/upgrade-strategy.md 上半部仍含「gh 叠加镜像 magpie-gw-magpie-gh:local」口径，v20-P3 已 stable 单镜像化（gw 一体镜像下线，README.md:51；deploy-up.sh:268-294），文档头部未标注失效边界；其「升级三不原则」补遗段仍有效（待执行：标注失效边界）。
5. verify 踩坑已固化：用 :8000 打 TS IP 落 caddy 兜底 200 空响应致全误判，TS 入口口径已改为 :443（verify-gw.sh:36-41，已固化）。
6. panel 验证限制：cookie 会话型认证 curl 无法完整模拟，verify-gw panel 模式仅验 303/＜5xx，真实渲染归浏览器验收（verify-gw.sh:94-105，已固化注释）。
7. MAGPIE_CONSOLE_AUTO=1 仅写 plugin options、由 magpie 宿主懒启动；glue 自启会占锁致宿主拒绝（v5 修复 options 写入须对 AUTO≥1 生效，否则 /v1/models 恒空）（docker-entrypoint.sh:185-223，已修复并固化）。
8. 备份快照自包含（含 gh_token）：换机恢复单点且敏感件集中，推送前占位符化检查为现有防线（deploy-state.yaml.example:4；README.md:53-58），纵深防护待评估（待执行）。

---

## 附录 A 方案目录结构（实况盘点）

（与 docs/16 附录 A magpie-gw 行一致；截至 2026-12-14）

```
solutions/magpie-gw/
├── README.md                    # 方案自述（111 行）
├── Dockerfile                   # （方案级镜像定义占位）
├── magpie/                      # 自研 magpie 镜像：Dockerfile + docker-entrypoint.sh + plugin-sources 构建辅助
├── caddy/                       # Caddyfile（113 行）
├── compose（docker-compose.yml）# 三容器编排（129 行）
├── config/magpie/plugin-sources.yaml  # 插件源清单（共享文件，与 devbox 同名文件 hash 必须一致）
├── deploy/                      # deploy-up.sh（429 行）、deploy-state.yaml.example、gen-help 等
├── deploy-kit/                  # Dockerfile + installer（一键部署镜像）
├── tools/                       # verify-gw.sh、quality-check.sh、make-backup.sh、fetch-config.sh、gen-help.sh、build/、tailscale/
├── tests/                       # run-tests.sh + render/compose/patch/live/backup.bats + gateway.sh + MANUAL.md + fixtures/
└── docs/                        # 未编号散页（G-16 待编号化）：access-and-keys / mcp-and-models / upgrade-strategy / backup-optimization-plan / 过程记录 / key-management
共享：common/config-lib.sh、common/backup-lib.sh（仓库顶层，全方案共用）
CI：.github/workflows/magpie-gw-build.yml
```

## 附录 B 端口与入口矩阵

| 端口 | 层 | 形态 | 暴露 | 证据 |
|---|---|---|---|---|
| 3425 | magpie gateway | 模型/MCP 接口 | 默认不发布；DEBUG_LAN_PORTS=1 时 127.0.0.1 回环 | docker-compose.yml:9-10 |
| 3430 | magpie web | 面板 | 同上；healthcheck curl 127.0.0.1:3430 | docker-compose.yml:9-10、83 |
| 8000 | Caddy HTTPS | LAN 入口（面板/help/网关前置） | 宿主发布（出网口 eno1 全接口） | docker-compose.yml:35-39 |
| 443 | tailscale serve | TS 入口（IPv4/短名/FQDN） | tailnet 内 | caddy/Caddyfile:111-112 |
| 8080 | Caddy HTTP | TS serve 明文后端（netns 内） | 不对外 | caddy/Caddyfile:79-106 |
| 8082 | Caddy tls-ask | on-demand ask 端点 | 仅 netns 内部 | caddy/Caddyfile:22-25 |
| 18990/18900 | 控制台托管 | our-free-model console | 经 Caddy /console/* | caddy/Caddyfile:71-73；docker-entrypoint.sh:203 |

## 附录 C 密钥登记索引（docs/19 对应，零密钥值）

| 登记册编号 | 键名 | 存放/注入点 |
|---|---|---|
| #2 | web_key | deploy/config.yaml credentials.web_key；devbox 侧副本 /var/lib/devbox/magpie-web-key（45-gw.sh，0600） |
| #3 | gateway_key_usage（主 Key） | env MAGPIE_GW_USAGE_KEY；远端 DSH 同值引用（cordis apiKeyEnv） |
| #4/#5 | gateway_key_deploy / gateway_key_dev | 并入 CADDY_GATEWAY_KEYS（deploy-up.sh:114-116 注出） |
| #6 | help 账号 | credentials.help_user + credentials.help_password（bcrypt $2a$14$ 渲染产物） |
| #7 | TS_AUTHKEY | deploy 段；可空=无 TS 模式 |
| #8 | mcp-gw 遗留 gw-state 凭证集 | 迁移自 magpie deploy-state（config-lib.sh:170） |
| #21 | magpie 面板模型/供应商 Key（zhipu sk-…） | 面板录入，落 /data 卷不入库 |
| #22 | magpie 面板 MCP 凭据（Gerrit/Jenkins/GitHub/Confluence） | 面板录入，仅存本地 /data 卷 |

---

## 修订历史

| 版本 | 日期 | 修订人 | 修订说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：依 2026-12-14 实况勘查建立 magpie-gw 方案独立设计文档（REQ-002），覆盖定位与边界、架构与组件、方案间关系、部署形态、接口契约、测试与验证及工程遗留问题 |
