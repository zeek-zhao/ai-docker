# magpie-gw 方案总览

> v23 整理注记（2026-12-15）：本件自顶层 docs/ 由 magpie-gw-01-方案 更名迁入 magpie-gw-01-方案.md（git mv 保历史）。

> 定位：本件为方案「理想态」（只写理想方案）；现实与方案的出入登记于 docs/方案/magpie-gw-02-现实差异.md（缺位，按 docs/规范/23-方案文档管理规范.md 补骨架）。

> 文档编号：MAGPIE-GW-01 · 版本：v1.2 · 日期：2026-12-15 · 作者：zeek.zhao（AI 执行） · 状态：v22 上收改版（精简正文+四专题收附录）

## 1 范围

本方案为 **Magpie 独立网关**：以三容器栈（`magpie-ts` + `magpie` + `caddy`）承载 AI 网关（magpie `/v1` 代理 + 面板）、Tailscale 私网接入与 Caddy HTTPS 强制入口。与 mcp-gw（四站 MCP 统一网关）相互独立、互不依赖。v22 文档结构整改取消方案目录内 docs/：本文为精简改版（原 01-方案总览.md 口径收敛），原四份专题文档整篇收编为附录A~D。

## 2 架构与端口口径

| 项 | 口径 |
|---|---|
| 形态 | 仅 3 容器；magpie 与 caddy 以 `network_mode: "service:magpie-ts"` 共享 netns |
| TS 入口 | tailscale serve 承担 :443 TLS 终止 → :8080 明文业务站；caddy 退役 :443 直听 |
| Caddy 入口 | `:8000`（catch-all 站点 + 万能自签证书，任意 SNI/Host 全命中）+ `http://:8080`；8082 = tls-ask on-demand 端点；`:80` 提示页已下线 |
| 业务端口 | gateway :3425、web :3430（经 Caddy HTTPS 强制入口） |
| DNS | netns 持有者 magpie-ts 上配 `dns: [223.5.5.5, 119.29.29.29]`（musl + 内嵌 DNS 的 AAAA 并发查询脆弱点，P4.5 根治） |
| 镜像 | 分层构建接入 common/layered-image-build（plugins→final 两层，上游摘要钉定）；详见附录C/附录D |

## 3 配置一份化（v20-P2）

唯一配置源 = 软链入口 `deploy/config.yaml`（物理 `remote-config.yaml` 备份拉取 / `local-config.yaml` 本地生成，同快照 schema；模板 `deploy/config.yaml.example` 已对齐 cfg_resolve 新 schema）。旧 `deploy/gw-state.yaml`（STATE）已退役。common/config-lib.sh 提供库函数（cfg_dir/cfg_resolve/cfg_link/cfg_migrate_legacy）。

## 4 tools 与公共库

`tools/runtime/`（gen-help / quality-check / redeploy-gw / verify / test-mcp / test-models）、`tools/ops/`（fetch-config / make-backup / validate-backup-config / restore）、`tools/build/`、`tools/tailscale/`。共享逻辑下沉仓级 `common/`：backup-lib.sh（token 四级回退 + blob→tree→commit→ref 原子推送）、config-lib.sh、ts/、layered-image-build。部署形态/容器内 /kit 形态统一四级库定位（tools/../common → tools/../../../common → 部署根/common → /kit/common）。

## 5 备份与还原链

- 备份：`tools/ops/make-backup.sh`（v5 服务清单式 + deploy 段）→ 私有备份仓 `zeek-zhao/backup`；还原：`tools/ops/restore.sh`（统一契约 L1~L4 + dry-run/退出码矩阵/幂等锁）；快照校验：`validate-backup-config.sh`。
- 历史过程与安全事件处置见 docs/tasks/执行记录.md §2。

## 6 部署面

- 宿主部署：`deploy/deploy-up.sh`（渲染/编排唯一入口；⚠️ 已有现网栈的宿主上演练必须 DRYRUN=1——唯一栈契约，container_name 固定）。
- kit 部署：`deploy-kit/`（自包含安装镜像 + installer/install.sh：升级模式/备份还原模式/全新模式，冷启动/换机）。
- G-17 登记：`deploy/` 与 `deploy-kit/` 双口径收敛挂 K-1/D-2 拍板，拍板前不动手。

## 7 文档族（v22 上收终态）

| 文档 | 路径 |
|---|---|
| 方案总览 | docs/方案/magpie-gw-01-方案.md（本文） |
| 使用手册 | docs/使用手册/magpie-gw-使用手册.md |
| 变更记录 | docs/方案/magpie-gw-04-变更记录.md |
| 差距登记 | docs/GAP/GAP-002-magpie-gw-差距与待办.md |
| 设计依据 | docs/需求/REQ-002-magpie-gw-设计文档.md |
| 执行记录 | docs/tasks/执行记录.md §2 |
| 附录A | 访问与密钥（原 docs/access-and-keys.md） |
| 附录B | 备份优化方案（原 docs/backup-optimization-plan.md） |
| 附录C | MCP 与模型（原 docs/mcp-and-models.md） |
| 附录D | 升级策略（原 docs/upgrade-strategy.md，头部失效边界以附录原文为准） |

## 8 术语

- **一份化**：配置唯一源为单一 `config.yaml`，多物理份（remote/local）软链形态收敛为唯一软链入口。
- **薄壳**：方案侧仅保留配置/调用层，实现归 `common/`。
- **三把网关 Key**：`gateway_key_deploy`（部署测试）/ `gateway_key_usage`（正常使用主 Key）/ `gateway_key_dev`（开发），均 ≥16 字符。

## 9 svc 使用简章（v24 · 决议 D）

> v24 共用框架（入口/动作矩阵/services.yaml 派生/插件机制/退出码契约）详见 devbox-gw-01-方案.md §8；本节只记本方案差异点。事实源：`solutions/magpie-gw/deploy/svc.d/magpie.sh`。

- **服务清单**：services.yaml 派生条目 `magpie`（容器 magpie-gw）。
- **插件差异点（magpie.sh）**：status 覆盖 = 默认 compose ps/容器健康 + 容器内面板探针双检（`http://127.0.0.1:3430/` 未登录应 303 跳登录页，303/200 均判在服）；test 覆盖 = 默认自检 + hub 提示（`/v1` `/mcp` 调用需 caller key，/data caller-keys；供应商池经面板配置后即生效）；help 正文记面板 303 探针与 hub 说明。
- **常用口径**：`cd <部署目录> && bin/svc magpie status|test|logs`；自检分级与 results.json 契约见 devbox-gw-01-方案.md §9。

## 10 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.1 | 2026-12-15 | zeek.zhao | v22 上收改版：正文精简收敛，原 access-and-keys / backup-optimization-plan / mcp-and-models / upgrade-strategy 四专题整篇收编附录A~D |
| v1.2 | 2026-12-16 | zeek.zhao | v24 SV-5 落档：新增 §9 svc 使用简章（magpie 服务条目 + magpie.sh 插件差异点）；原 §9 修订历史顺延 §10 |
| v1.0 | 2026-12-15 | zeek.zhao | 首版（T-19/G-16 编号化建立） |

## 附录A 访问与密钥（原 solutions/magpie-gw/docs/access-and-keys.md，整篇并入）

## 访问与 Key 使用说明（access-and-keys · v1.0 · 2026-12-10）

### 0. 网关 Key 三把制（v3 · 2026-12-10 批示）

| Key | 用途 | 生成前缀 |
|---|---|---|
| `gateway_key_deploy` | 部署测试 | deploy- |
| `gateway_key_usage` | 正常使用主 Key（远端 DSH 同值） | usage- |
| `gateway_key_dev` | 开发 | dev- |

三把 Key 同一入口生效（Caddy 入口任一命中放行），便于审计与单独轮换。

### 1. 范围
本文说明 magpie-gw 的三类 Key 与四类访问地址的对应关系及用法；MCP/模型的具体配置见 `docs/mcp-and-models.md`，轮换与泄露处置见 `docs/规范/25-Key管理.md`。访问信息完整速查以 `备份仓 zeek-zhao/backup → magpie-gw/<主机短名>-<YYYYMMDD-HHmm>.yaml` 为准（仅本地）。

### 2. 访问地址

| 地址 | 场景 | 证书 |
|---|---|---|
| `https://110.242.68.66:8000` | 部署宿主机本机 / 局域网（出网口 eno1，网段 10.22.67.0/24） | Caddy 自签，浏览器首次访问需信任一次 |
| `https://<TS的IPv4>` | Tailscale 网内（IPv4） | 同上 |
| `https://<TS域名>` | Tailscale 网内（MagicDNS 域名） | 同上 |
| `https://127.0.0.1:8000` | 仅部署宿主机本机 | 同上 |

全部入口仅 HTTPS；端口 8000（LAN 发布）与 443（TS netns 内）。

### 3. 三类 Key

| Key | 用途 | 在哪里拿 | 用在哪里 |
|---|---|---|---|
| **web_key**（网页访问 Key） | 网页面板登录 | `deploy/deploy-state.yaml → magpie.web_key`；备份文件 credentials 节 | 浏览器打开任一访问地址后，登录框输入 |
| **gateway_key_usage**（模型调用 Key） | OpenAI 兼容 `/v1` 接口 Bearer | `deploy/deploy-state.yaml → magpie.gateway_key_usage` | 任何调用 `/v1/chat/completions`、`/v1/models` 的客户端；pi 的 `~/.pi/agent/models.json` |
| **MCP Key**（MCP 凭据） | MCP 服务鉴权 | 面板 → 设置 → MCP 中录入与查看 | MCP 客户端连接网关 MCP 时使用；无独立静态 Key 文件 |

### 4. 用法示例

```bash
# 面板：浏览器 https://110.242.68.66:8000 → 输入 web_key
# 模型清单
curl -sk -H "Authorization: Bearer <gateway_key_usage>" https://110.242.68.66:8000/v1/models
# 模型对话
curl -sk -X POST https://110.242.68.66:8000/v1/chat/completions \
  -H "Authorization: Bearer <gateway_key_usage>" -H "Content-Type: application/json" \
  -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"hi"}]}'
```

### 5. 常见问题
- 证书告警：自签 CA（Caddy internal CA），信任一次即可；证书与信任关系持久于 `caddy-data` 卷。
- 裸 IP 无 SNI：已由 Caddy `default_sni` 兜底，IP 直访可用。
- 鉴权 401：检查所用 Key 与入口匹配（面板用 web_key；`/v1` 用 gateway_key_usage）。

### 修订历史
| 版本 | 日期 | 说明 |
|---|---|---|
| 1.0 | 2026-12-10 | 首版（M5 需求） |

## 附录B 备份优化方案（原 solutions/magpie-gw/docs/backup-optimization-plan.md，整篇并入）

## magpie-gw · 备份优化方案（v1 草稿 · 待审核）

> 状态：**待用户审核**（审核通过后实施；本文档随实施一并提交）
> 日期：2026-12-12 · 关联：v20-P2 独立域（已上线，verify-gw 18 绿）
> 需求来源：用户批示（备份结构重构 / help 账号 / TS hostname 持久化 / ai-tools 工具移植 / Dockerfile 整合 / 问题清单）

### 1. 范围

magpie-gw 方案的备份体系（快照结构 + 工具链）重构、/help 账号补齐、Tailscale 节点名持久化、
ai-tools/tailscale 工具移植与 deploy-kit 打包、gw/Dockerfile 整合下线、遗留问题清单收敛。

### 2. 现状（勘查结论）

| 项 | 现状 | 问题 |
|---|---|---|
| 备份快照 | deploy/config-from-backup.yaml（1313 快照，meta/access/services/ports/credentials/tailscale/usage 平铺段） | services 是「链接字符串列表」，无服务维度（容器名/测试方法/Docker 位置）；凭证与地址分离 |
| /help 认证 | basic_auth `{$HELP_USER} {$HELP_HASH}`；HELP_USER=help 硬编码 deploy-up.sh:70；verify-gw.sh:41 硬编码 `-u help:` | 用户名未进备份唯一源；用户只拿到密码不知道账号 |
| TS 节点名 | compose 硬编码 `hostname: magpie-ts`+`TS_HOSTNAME=magpie-ts`（docker-compose.yml:20,27）；备份 state node_name=magpie-ts | 现网实际节点 = **magpie-ts-2**（首启名字被占自动递增）→ 备份与现网漂移；reset 后名字继续漂移 |
| ai-tools/tailscale | 独立仓完整工具集（lib.sh Admin API 封装 / create-node.sh 含同名冲突处理=非本机同名 API 删除后重建 / find-device / up/down / remove-node / 15 bats 用例） | 未进本项目；deploy-kit 未打包 |
| gw/Dockerfile | 网关一体镜像（magpie 副本基座 + git 身份 + /data 预建 + docker-entrypoint.sh 入口）；compose magpie 服务用 magpie-gw:gw；workflow build-gw 生产构建 | 用户批示：删除 gw/Dockerfile 与其生产构建；内容分流进 deploy-kit（gh/git）与 magpie/Dockerfile（运行时） |

### 3. 方案一：备份文件结构重构（服务清单式）

### 3.1 新快照结构（唯一源 = 备份仓最新快照）

```yaml
# ═══ 自动生成 ═══
meta:
  host: RSZ-ED-SVR146
  generated: "2026-12-12T15:00:00+08:00"
  generator: tools/ops/make-backup.sh v2

# ═══ 手工维护：访问原料（地址拼接的输入）═══
access:
  ts_name: magpie-ts.tail0b7621.ts.net     # 固定名（方案三持久化后不再漂移）
  ts_ipv4: auto                            # auto=渲染时探测现网填充
  lan_ip: 10.22.67.213
  web_port: 8000
  scheme: https

# ═══ 手工维护：服务清单（每个服务一个条目；for 循环渲染 URL）═══
#    条目字段 = 配置项（凭证/容器端口/容器名/所在 Docker）+ 测试方法；
#    urls 段由 make-backup.sh 从 access × 条目端口路径拼接生成（动态生成层）。
services:
  - id: panel
    desc: Magpie 面板（含 ?k= 免输 key 直达）
    path: /?k=19b8bef19c48127b2dc88b6189171762               # 凭证引用 credentials.web_key
    container_port: 3430
    container: magpie-gw
    docker: 213 宿主 · compose 栈 solutions/magpie-gw（netns= magpie-gw-ts）
    credentials:                       # 凭证放条目内（帮助页渲染在地址正下方）
      - {name: web_key, value: 19b8bef19c48127b2dc88b6189171762, where: 面板登录 Key（?k= 已拼）}
      - {name: help, value: help / ***, where: /help 页 Basic 认证（账号/密码）}
    test: "浏览器打开任一 URL → 面板渲染；curl -sk -o /dev/null -w '%{http_code}' <url> → 200"
    urls: []                           # ← 渲染生成（三入口）
  - id: gateway
    desc: OpenAI 兼容网关 /v1
    path: /v1
    container_port: 3425
    container: magpie-gw
    docker: 同上
    credentials:
      - {name: gateway_key_usage, value: usage-StwXrg0e3loRLe1wNICz6VVb, where: Authorization: Bearer（DSH MAGPIE_GATEWAY_KEY 同值）}
    test: "curl -sk -H 'Authorization: Bearer <key>' <url>/models → 200 + 模型列表"
    urls: []
  - id: mcp
    desc: MCP Hub 端点
    path: /mcp/magpie/hub
    ...
  - id: help
    desc: 帮助页（Basic 认证）
    path: /help/
    ...
  - id: pi_cli
    desc: pi CLI（provider=magpie）
    ...

# ═══ 手工维护：全局凭证（条目 credentials 引用此处的值；帮助页只显示引用）═══
credentials:
  web_key: 19b8bef19c48127b2dc88b6189171762
  gateway_key_usage: usage-StwXrg0e3loRLe1wNICz6VVb
  gateway_key_deploy: ...
  gateway_key_dev: ...
  help_user: help                      # ← 方案二：账号进唯一源
  help_password: ***
  providers_note: 模型供应商 Key 在面板-供应商页录入

tailscale:
  node_name: magpie-ts                 # 手工维护（固定名，方案三）
  authkey: ***

# ═══ 渲染生成：快速用法（保持现有人读体验）═══
usage: ...
```

### 3.2 生成逻辑（make-backup.sh v2）

1. 读 `deploy/deploy-state.yaml`（手工维护的骨架模板，含 services 条目配置）；
2. 探测现网事实填充 `access.ts_ipv4`、`tailscale` 实际值、`meta`；
3. **for 循环 services 条目 × access 三入口（ts_name/ts_ipv4/lan）拼接 `urls[]`**；
4. 凭证从 credentials 段展开进条目（正下方注释 where 用途）；
5. 推送备份仓 + 本地落 deploy/config-from-backup.yaml（gitignore 拦截）。

### 3.3 下游消费改造

| 消费方 | 改造 |
|---|---|
| gen-help.sh（帮助页） | 按 services 条目渲染：URL 列表 → 凭证（正下方+where 注释）→ 测试方法（新增「自检」段） |
| deploy-up.sh | state 渲染改读 services/credentials 新路径（help_user 等）；旧字段兼容读取一版后移除 |
| validate-backup-config.sh | 校验新结构必填字段（每条目 id/path/container/docker/credentials/test） |
| verify-gw.sh | help 用例用户名从备份读；按 services[].test 抽样执行（all 模式） |

### 4. 方案二：/help 账号补齐

- 备份 yaml `credentials.help_user: help`（手工维护，唯一源）；
- deploy-up.sh：`HELP_USER=$(state_get2 help_user credentials)`，缺失回落 help；
- verify-gw.sh:41 改 `-u "${HUSER}:${HPWD}"`（HUSER 从备份读）；
- 帮助页 /help 段落明示「账号 help / 密码 ***」；
- 本轮顺带**轮换 help_password**（此前泄露事件遗留项）。

### 5. 方案三：TS hostname 持久化（固定名 + 占用即删重建）

### 5.1 语义（用户批示）

固定节点名（备份 state `tailscale.node_name` 手工维护）；注册时同名冲突：
- **非本机同名**（device_id 不同）→ Admin API 删除占用设备 → 重新以固定名注册（控制面延迟重试 1–60s）；
- **本机同名**（state 卷存活）→ 直接复用身份，不重建。

### 5.2 实现

1. 移植 ai-tools/tailscale → `solutions/magpie-gw/tools/tailscale/`（方案四）；
2. deploy-up.sh TS 段重构：
   `node_name=$(state node_name)` → `tools/tailscale/scripts/create-node.sh --name $node_name`
   （内置冲突处理；authkey 从备份 state 读，要求 **reusable** key）；
3. compose：`hostname/TS_HOSTNAME` 改 `${TS_HOSTNAME:-magpie-ts}`，deploy-up 渲染实际值；
4. 启动后 `find-device.sh` 校验注册结果 + IPv4 回填备份渲染；
5. 现网 **magpie-ts-2 一次性收敛**：实施时执行 remove-node(magpie-ts-2) → create-node(magpie-ts) → 更新备份/帮助页/DSH 侧引用（面板 URL 域名变化需同步trusted-hosts 与 DSH 远端配置）。

### 5.3 风险与对策

| 风险 | 对策 |
|---|---|
| authkey 非 reusable → 重复注册失败 | 实施前校验 key 属性；必要时生成新 reusable key（1 使用/90 天标签） |
| 删除占用设备误删他机节点 | create-node 语义=删「同名」设备；执行前 find-device 比对 mac/lastSeen，输出确认日志 |
| 名字收敛期间面板/DSH 断链 | 变更窗口内同步 trusted-hosts + 备份渲染 + 帮助页；DSH 侧 token URL 由用户手改（提供新旧对照表） |

### 6. 方案四：ai-tools/tailscale 移植 + deploy-kit 打包

- `tools/tailscale/`：scripts（lib/create-node/find-device/up/down/remove-node/deploy-compose）+ tests（15 bats，离线 SKIP 模式进 CI）+ www + README（头部加来源标注：ported from zeek-zhao/ai-tools tailscale@<commit>）；
- `.dev.vars` **不移植**（密钥唯一源=备份 state；脚本参数化读 env）；
- deploy-kit/Dockerfile 已 COPY tools/ 整目录 → 自动打包 ✓；installer 输出提示加 TS 工具用法一行。

### 7. 方案五：gw/Dockerfile 整合下线（用户批示）

| 现在位置 | 去向 |
|---|---|
| gw/Dockerfile 的 git 安装 + git 身份 + **gh 工具**（INSTALL_GH 逻辑） | deploy-kit/Dockerfile（`apk add git gh`；kit 部署期使用） |
| gw/Dockerfile 的 /data 预建 chown 1000:1000 + docker-entrypoint.sh 入口烘焙 | magpie/Dockerfile final 段（运行时语义归自研镜像） |
| gw/Dockerfile 文件本身 | **删除** |
| compose magpie 服务镜像 `magpie-gw:gw` | 改回 `ghcr.io/zeek-zhao/magpie:stable`（${MAGPIE_IMAGE:-}） |
| workflow `build-gw` job（gw tag 生产构建/推送） | **删除**（「生产的 docker」下线）；保留 build-magpie（自研镜像）与 bats/live 冒烟 job |
| GHCR 旧包 magpie-gw（gw-*/gw tag） | 删除包（用户确认后执行） |

### 8. 方案六：问题清单（主动检查发现的遗漏/隐患，审核通过后一次性解决）

| # | 问题 | 处置 |
|---|---|---|
| 1 | 备份 state node_name=magpie-ts 与现网 magpie-ts-2 漂移 | 方案三 5.2-5 收敛 |
| 2 | help_password 泄露事件（8e60d85）未轮换 | 方案二顺带轮换 |
| 3 | gateway_key_deploy/dev 为弱测试值（deploy-e2kit-restore-20261211） | 一并轮换为随机值（同步 verify/e2e 引用） |
| 4 | verify-gw.sh 用户名硬编码 help | 方案二改造 |
| 5 | compose TS_HOSTNAME 硬编码 | 方案三改造 |
| 6 | installer/install.sh 未感知服务清单新结构（state 写旧字段） | 随方案一同步适配 |
| 7 | docs/access-and-keys.md、mcp-and-models.md 与新备份结构脱节 | 实施时同步（含 keys 轮换对照表） |
| 8 | gen-help.sh 帮助页无「服务自检」段 | 方案一 3.3 新增 |
| 9 | 备份快照无 ts authkey 字段（reset 后无法免交互重建） | services/tailscale 段补 authkey（手工维护） |
| 10 | make-backup.sh 快照缺 generated 时间戳精度/生成器版本 | meta 增强（generator/version） |
| 11 | DSH 侧 MAGPIE_GATEWAY_KEY 与备份 gateway_key_usage 一致性无巡检 | verify-gw 增加比对用例（读 DSH 容器 env 比对） |
| 12 | deploy-kit 镜像内 gh 用途未文档化（D7-4 原批示 gh 归宿主） | deploy-kit/README 注明：gh 进 kit 供部署期 CLI 操作，运行时镜像不装 gh |

### 9. 实施顺序（审核通过后）

1. 方案五 Dockerfile 整合（依赖最少，先做）→ compose/workflow 联动改 → CI 绿；
2. 方案一+二 备份结构重构 + help 账号（同一批：模板/生成器/消费方/帮助页/verify）；
3. 方案四 工具移植 → 方案三 TS 持久化接入 + magpie-ts-2 收敛（变更窗口）；
4. 问题清单批量处置（含 keys 轮换）；
5. 全量验证：verify-gw all + bats + CI + 帮助页浏览器抽查；
6. 文档闭环（过程记录 + 各 docs 修订）→ 提交推送 → 交用户按手册逐项验收。

### 10. 验收清单（供用户手动验收）

- [ ] 备份快照 = 服务清单结构；每条目 URL/凭证（正下方+注释）/测试方法/容器归属齐全；
- [ ] /help 用 账号+密码 双因子登录成功；帮助页含账号；
- [ ] TS 节点名固定（reset 后仍为固定名）；占用删除重建语义生效；
- [ ] tools/tailscale 在方案内可用（create-node/find-device/remove-node 实测）；
- [ ] deploy-kit 镜像含 tools/tailscale 与 gh；
- [ ] gw/Dockerfile 与 build-gw job 已删；compose 用 magpie:stable 正常运行；
- [ ] verify-gw all 保持全绿；keys 轮换后 DSH 侧链路正常。

### 11. 实施结果（2026-12-12 · 全部完成）

| 项 | 结果 | 提交 |
|---|---|---|
| 方案五 gw 下线 | gw/Dockerfile+build-gw job 删除；compose 回 magpie:stable；213 就地升级 healthy；数据卷 magpie-gw-data 保留（/data，升级不丢数据） | b287dc9 |
| 方案一 清单式备份 | deploy-state.yaml 重构（meta/access/services 5 条目/credentials）；make-backup 动态渲染 url_* 三入口；快照 1546 实测推送 | 61f337b |
| 方案二 help 账号 | 双因子（help/025c…）；Caddy basic_auth；帮助页含账号；verify 带凭据实测 200/无凭据 401 | 61f337b |
| 方案四 tools/tailscale | lib.sh .dev.vars 可选化；create-node v2（Self=TS IP 匹配 API addresses 防误删、服务端改名漂移自动 rename、同名清理精确 FQDN 前缀）；mk 链接 tools/ | 5d59ae1 |
| 方案三 TS 持久化 | compose TS_HOSTNAME=magpie-ts（recreate 不漂移）；create-node 接入 deploy-up/reset；api_key 三级渲染（框架→快照→现网）；magpie-ts(stale) 清除+rename 收敛 | 5d59ae1 |
| 问题清单 | #1/#3/#5/#8 随一至四完成；#2 keys 轮换、#6 installer 适配、#4 create-node 单元 bats 待办 | — |
| 终验 | verify-gw all PASS=18 FAIL=0（BASE=:443 口径）；bats backup.bats 6/6 | — |

事故记录：初版提交误入库真实凭证（8e60d85）→ 9139b15 安全下架+gitignore+本地清理；过程详见 docs/过程记录.md。待用户确认：gw keys/help_password 轮换排期。

### 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1 | 2026-12-12 | 初稿（待审核） |
| v1.1 | 2026-12-12 | §11 实施结果落盘：方案一~五全部完成，verify 18 绿 |

## 附录C MCP 与模型（原 solutions/magpie-gw/docs/mcp-and-models.md，整篇并入）

## MCP 与模型的配置及使用文档（mcp-and-models · v1.0 · 2026-12-10）

### 1. 范围
本文说明 magpie-gw 的模型接入（OpenAI 兼容 /v1）与 MCP 接入的配置与使用方法；Key 的位置与分类见 `docs/access-and-keys.md`。

### 2. 模型配置与使用

### 2.1 通用 OpenAI 兼容客户端
| 配置项 | 值 |
|---|---|
| base_url | `https://110.242.68.66:8000/v1`（本机/LAN）或 `https://<TS的IPv4>/v1`、`https://<TS域名>/v1`（TS） |
| api_key | gateway_key（`deploy/deploy-state.yaml → magpie.gateway_key`） |
| 模型 id | 网关 `/v1/models` 返回为准；our-free-model 通道须用规范 id `our-free-model/<原id>`（别名仅显示用） |

```bash
curl -sk https://110.242.68.66:8000/v1/models -H "Authorization: Bearer $GWKEY"
curl -sk https://110.242.68.66:8000/v1/chat/completions -X POST \
  -H "Authorization: Bearer $GWKEY" -H "Content-Type: application/json" \
  -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"reply OK"}],"max_tokens":8}'
```

### 2.2 当前可用模型（2026-12-10 实测 10/23）
kilo-auto/free、openrouter/free、recursive/flint-v1.1:free、reflection/beam-contributor、liquid/lfm-3-1.7b:free、meta/muse-ember-1.1:free、nvidia/nemotron-3.5-lightning:free、nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free、nvidia/nemotron-3.5-super-vl:free、nvidia/nemotron-3-ultra-550b-a55b:free（慢 ~3min）。
> 免费通道额度动态变化，以 `tools/runtime/test-models.sh` 实测为准；8 个 `*-free` 简名通道额度耗尽待恢复，恢复后自动可用。

### 2.3 上游供应商 Key（如 zhipu）
面板 → 供应商 录入（落 /data 卷，仅本地）；`deploy-state.yaml → magpie.providers` 仅作首启种子。

### 2.4 pi 命令行（R4 测试工具）
```bash
# 容器内已装 pi-coding-agent 0.73.1（重建容器后需重装：npm i -g @mariozechner/pi-coding-agent）
docker exec magpie-gw pi -p --provider magpie --model our-free-model/kilo-auto/free "reply OK"
# provider 配置持久于 /config/home/.pi/agent/models.json（provider magpie → http://127.0.0.1:3425/v1）
```

### 3. MCP 配置与使用

### 3.1 服务端（面板录入）
1. 打开面板（任一访问地址，web_key 登录）→ 设置 → MCP；
2. 添加 MCP 服务：填服务地址、传输方式与凭据（MCP Key；凭据仅存本地 /data 卷）；
3. 面板内可即时启用/停用各 MCP 服务。

### 3.2 客户端侧
- 经网关地址访问模型时，MCP 工具由 magpie 会话侧生效；外部 OpenAI 兼容调用若需 MCP 工具，请在面板对应 Agent/会话内启用。
- MCP 连通性测试：面板对应服务旁的状态指示；CLI 深测可后续通过 pi 的 MCP 扩展（`pi install`）进行（待扩展项）。

### 4. 排障
| 现象 | 处置 |
|---|---|
| /v1 401 | Bearer 未用 gateway_key 或 Key 已轮换 |
| 模型报「Free usage limit reached」 | 上游免费额度耗尽，换清单内其他模型 |
| 证书告警 | 信任 Caddy internal CA（见 access-and-keys §5） |

### 修订历史
| 版本 | 日期 | 说明 |
|---|---|---|
| 1.0 | 2026-12-10 | 首版（M5 需求） |
| v1.2 | 2026-12-15 | v23 整理：自顶层 docs/ 更名迁入 docs/方案/（原 01-方案总览 → 01-方案），加「理想态」定位行 |

## 附录D 升级策略（原 solutions/magpie-gw/docs/upgrade-strategy.md，整篇并入）

## magpie-gw 平滑升级方案（2026-12-10 批示⑤）

> **⚠ 失效边界标注（T-19/E-4，2026-12-15）**：本文上半部（§1/§2）所述「gh 叠加镜像
> `magpie-gw-magpie-gh:local` 基于镜像叠加 gh+git」为**旧 gw 一体镜像口径，已下线失效**；
> 现行形态 = magpie 独立镜像 + 独立网关（gh 能力归 magpie 容器内置 glue 入口），
> 升级链路中「gh 叠加镜像需重建」一项不再适用。其余升级三不原则与容器影响评估仍有效。

> 背景：上游 magpie 约**每天发布一次**新版本。本方案定义「稳定版每日拉取 → 版本号镜像 → 本地平滑升级」的完整链路，升级过程不影响正在运行的服务。

### 1. 镜像发布链（GitHub CI 自动）

```
上游 release（每日）→ mirror-sync.yml 定时抓「最新稳定版」
  → 推送三个 tag 到 ghcr.io/<owner>/magpie：
      <版本号>            （如 v1.2.3，不可变）
      <版本号>-<日期>     （如 v1.2.3-20261210，双保险）
      stable              （始终指向最新稳定版）
  → prune job 仅保留最近 3 个版本化 tag（latest 语义由 stable 承担）
```

- `latest` tag **不使用**（语义模糊）；`stable` 即「最新稳定版」事实 latest。
- 版本号 tag 不可变，保证回滚可复现。

### 2. 本地 docker 升级影响评估

| 项 | 影响 | 说明 |
|---|---|---|
| magpie 容器重建 | **短暂中断（秒级）** | `docker compose up -d magpie` 只重建变更服务；TS/Caddy 不动 |
| 数据卷 | 无影响 | `magpie-gw-data`（state/插件/caller-keys）与 `magpie-gw-config` 持久化，重建保留 |
| TS 身份 | 无影响 | `magpie-gw-ts-state` 独立卷，节点名/IP 不变 |
| Caddy 证书 | 无影响 | `caddy-data` 卷持久，浏览器信任不失效 |
| gh 叠加镜像 | ~~需重建~~ **已下线** | 旧 gw 一体镜像叠加口径已失效（见头部标注）；现行 magpie 独立镜像升级无此步骤 |
| 网关 Key | 无影响 | state 为事实源，seed 幂等 |

**结论：升级只重启 magpie 一个容器，TS 网络栈与 Caddy 入口不重建，中断 ≈ 容器重启时间（<10s）；非升级窗口服务完全不受影响。**

### 3. 平滑升级操作（deploy 目录内）

```bash
# 1) 拉新稳定版镜像（CI 已推 <ver> 与 stable）
docker pull ghcr.io/<owner>/magpie:stable
# 2) 重建 gh 叠加镜像（deploy-up.sh 自动完成：inspect 不存在则 build）
rm -f 无需；直接删旧的：
docker image rm magpie-gw-magpie-gh:local 2>/dev/null || true
# 3) 滚动重建（deploy-up.sh 幂等 seed：service.lock 清理 + 网关 Key 重种）
./deploy/deploy-up.sh up -d
# 4) 验证
./tools/runtime/test-models.sh            # 模型探测
./tools/runtime/test-mcp.sh               # MCP 端点
curl -sk -o /dev/null -w '%{http_code}\n' https://<TS_IP>/v1/models \
  -H "Authorization: Bearer <gateway_key_usage>"   # 期望 200
```

### 4. 回滚

```bash
# state images.magpie_image 改回旧版本号 tag，然后：
docker image rm magpie-gw-magpie-gh:local
./deploy/deploy-up.sh up -d
```

版本号 tag 保留最近 3 个，可回滚到任一历史稳定版。

### 5. 完全无人值守（可选进阶）

在宿主 crontab（或 CI runner 同机任务）：

```
17 4 * * * cd /home/<user>/magpie-gw-deploy && docker pull ghcr.io/<owner>/magpie:stable \
  && docker image rm magpie-gw-magpie-gh:local 2>/dev/null; ./deploy/deploy-up.sh up -d >> /tmp/magpie-upgrade.log 2>&1
```

- 凌晨低峰执行；升级失败时旧容器仍在跑（`up -d` 拉起失败不会停旧服务，除非镜像缺失）。
- 升级前后由 test-models.sh 退出码判断健康，异常时告警（可接 webhook）。


### magpie 升级的数据持久化（v20-P3 · 备份优化方案五）

magpie 镜像升级（`docker pull ghcr.io/zeek-zhao/magpie:stable && compose up -d --force-recreate magpie`）时数据持久化由以下机制保障：

1. **数据全部落在 /data**：自研镜像入口 `docker-entrypoint.sh` 强制 `HOME="$MAGPIE_HOME"`（默认 /data）——state、插件（plugins.yml 注册表）、caller-keys、供应商配置全部随 `magpie-gw-data:/data` 命名卷保留（v14 教训：官方镜像 HOME=/config/home 匿名卷会随重建丢弃，已规避）。
2. **挂载点权限烘焙**：镜像 final 段 `mkdir -p /data && chown 1000:1000 /data`——命名卷首次创建时属主即正确（2026-12-10 214 实锤：无此层时卷默认 root 属主 → 容器内 mkdir /data/plugins 被拒循环重启；deploy-up.sh 另有首启前卷属主修复兜底）。
3. **升级三不原则**：不删除 magpie-gw-data / magpie-gw-config 卷；`up -d --force-recreate magpie` 只重建容器；插件种子升级为幂等补装（已注册的跳过，用户数据不被覆盖）。
4. **升级前快照**：tools/ops/make-backup.sh 生成配置快照（config-from-backup.yaml）推备份仓——升级失败可回滚镜像 tag + 快照恢复。
5. **回滚路径**：`MAGPIE_RUNTIME_IMAGE=ghcr.io/zeek-zhao/magpie:<旧 tag>` 写 .env → compose up -d --force-recreate magpie。
