# devbox-dsh 使用手册（DSH 应用层 · from-zero 运维口径）
> **v22 上收注记（2026-12-15）**：本手册自 solutions/devbox-dsh/docs/使用手册.md 整体上收至 docs/使用手册/。内容未改写；按 docs/24-使用手册编写规范 的 7 章结构重写列入阶段二。

> 文档编号：按需求方任务书特批命名《使用手册》（不占用 docs/ 两位序号序列，特此注记）。
> 版本：v1.0 · 2026-12-15 · 维护人：zeek.zhao
> 读者假设：from-zero 新运维（首次接手本仓库与该栈的运维人员）。
> 诚实性声明：本手册全部命令、参数、端口、版本均核对自仓库实况（分支 `feat/plan-manual-dsh`，
> 基于 origin/main `2f66b32f766078d57a09f94e5bb55b0254e4d53c`）与 213 宿主运行实例
> （镜像 `ghcr.io/zeek-zhao/devbox-dsh:dsh-9ff5b2c01236`，2026-12-15 取证）。
> 截至发布未执行的动作一律标注「待执行 / 未执行」，不做「已验证」类断言。

## 修订历史

| 版本 | 日期 | 修订说明 | 维护人 |
|---|---|---|---|
| v1.0 | 2026-12-15 | 首版：10 章模板（ISO 条款编号），取证口径 = 仓库实况 + 213 宿主运行实例 | zeek.zhao |

## 0 前言

### 0.1 目的

给出 devbox-dsh 方案从零开始的部署、配置、验证、日常使用、升级回滚与故障排查操作口径。

### 0.2 规范性引用文件

| 文件 | 用途 |
|---|---|
| `solutions/devbox-dsh/README.md` | 方案定位与镜像依赖链 |
| `solutions/devbox-dsh/docs/01-方案总览.md` | 范围、两容器拓扑、端口边界 |
| `solutions/devbox-dsh/docs/03-验证记录.md` | V1~V6 验证项与结论 |
| `solutions/devbox-dsh/docs/04-变更记录.md` | 变更历史 |
| `solutions/devbox-dsh/config/README.md` | 配置唯一说明源（契约） |
| `solutions/devbox-dsh/tests/MATRIX.md` / `tests/REAL-HOST.md` | 测试矩阵与真机清单 |
| `common/layered-image-build/README.md` | 分层镜像构建引擎 |
| `solutions/devbox-ssh/README.md` | 基座方案 |
| `solutions/magpie-gw/README.md`、`solutions/magpie-gw/docs/access-and-keys.md` | 网关栈与密钥 |
| `AGENTS.md`（仓库根） | 仓库全局规范（诚实性 / 凭证红线） |

### 0.3 约定

- 命令默认在**仓库根目录**（`ai-docker/`）执行；`<实例>` 指运行中的 devbox 应用容器名。
- 所有凭证只走本地文件与环境变量，**严禁入库、严禁写进日志**（AGENTS.md §3.4/§3.6 红线）。
- 端口以「部署态配置显式值为准」，本手册标注的默认值均为当前代码实况。

---

## 1 方案是什么

### 1.1 一句话定位

`devbox-dsh` 是 ai-docker 多方案仓库中的「DSH 应用层」方案：在基座 `devbox-ssh` 镜像之上，
叠加 DeepSeek Harness（DSH，npm 包 `@deepseek-ai/dsh`）运行环境差量，产出镜像
`ghcr.io/zeek-zhao/devbox-dsh`；与 `devbox-ts`（Tailscale sidecar）组成**两容器栈**
对用户提供统一 Web 入口（默认 `:8000`，TLS）。

### 1.2 在仓库中的位置

- 仓库为多方案结构：每个独立问题在 `solutions/<方案ID>/` 下目录隔离；部署配套（一键部署外壳）
  在 `develop/<方案ID>/<子域>/`。本栈的部署配套目录是 `develop/devbox/local/`。
- `solutions/devbox-dsh/` 目录内容：`docker-compose.yml`（两容器编排）、`dockerfiles/`（两层
  Dockerfile）、`layered/`（分层清单 + 谱系校验）、`entrypoint.d/`（容器入口钩子真身）、
  `config/`（DSH/Caddy 配置）、`tools/`（构建/运行/运维脚本）、`tests/`（bats 矩阵）、`docs/`、
  `scripts/build.sh`。
- CI：`.github/workflows/devbox-dsh-build.yml`（语法检查 → 引擎单测 → compose config 校验 →
  构建 → 谱系校验 → 滚动别名 → tag 保留策略 KEEP=3）。

### 1.3 与基座 devbox-ssh 的镜像依赖关系

镜像依赖链（彼此只允许镜像依赖，digest 固定 FROM）：

```
devbox-dsh:tools   FROM <上游 ssh 层滚动别名 devbox:ssh>（构建时由引擎解析为 digest 固定）
devbox-dsh:dsh     FROM devbox-dsh:tools-<hash12>（内容寻址 tag）
        └─ 上游：devbox-ssh 方案（单层链 app）
             devbox-ssh:app FROM v20 冻结 base 层
             ghcr.io/zeek-zhao/devbox@sha256:0f460c9717f4112b5e7532045d40088aba838000735194fed0fa91825d8cb5fa
        └─ 旁挂：devbox-ts:ts FROM devbox:ssh（同一上游 ssh 层）
```

事实注记（取证自 `solutions/devbox-ssh/layered/config/layers.yaml` 头注）：
镜像名已统一为 `devbox-ssh`（2026-12-14 需求方拍板 B-5；G-24 历史注记：v21 期曾沿用 GHCR 包名
`devbox`）。`solutions/devbox-dsh/layered/config/layers.yaml` 当前 `from_external:` 字面值仍为
`devbox:ssh`（注释口径「上游 devbox-ssh 滚动别名」），CI `wait-digest.sh` 亦等待
`devbox:ssh`——即下游目前锚定的是上游 ssh 层的**滚动别名**，构建时解析为当时 digest 固定 FROM。

### 1.4 镜像内容与两容器拓扑

- **devbox 容器（应用层，本方案镜像）**：基座服务面（Caddy、auth-gate、HomePage、ttyd 终端、
  filebrowser 文件/系统视图、sshd）+ DSH 差量（`/opt/dsh-global` 全局安装、`/etc/skel/.dsh` 档案
  种子、入口钩子真身 `entrypoint.d/{45-gw,60-dsh,70-tailscale,90-smoke}.sh`、bats 测试、
  运维工具）。Dockerfile `EXPOSE 22 8080 10000 10001`（8080 为镜像层声明；实际对外监听 = 容器内
  Caddy `:{$WEB_PORT}`，默认 8000）。
- **devbox-ts 容器（sidecar，devbox-ts 方案镜像）**：Tailscale 网络 + **端口发布面**
  （`network_mode: "service:devbox-ts"` 使两容器共享网络栈，宿主端口发布必须写在 devbox-ts 上；
  compose.local.yml v14 D1/D3 注记）。
- **magpie 不再内嵌**（v20 D2）：由 `magpie-gw` 独立三容器栈承担（magpie / magpie-gw-caddy /
  magpie-gw-ts）；devbox 容器只做客户端（LLM provider、MCP、面板反代）。
- 拓扑与端口边界详见 `docs/01-方案总览.md`：对外统一 `{$WEB_PORT:8000}`（LAN/Tailscale 同端口
  TLS）；serve 明文回源 `{$SERVE_UPSTREAM_PORT:18081}` 仅共享 netns 内部可见。

### 1.5 版本（含 DSH 版本实测）

| 组件 | 版本 | 取证方式与时间 |
|---|---|---|
| DSH（@deepseek-ai/dsh） | **0.2.2-rc.5** | 镜像内实测 `dsh --version` 与 `/opt/devbox/versions.json`（两处一致），2026-12-15，213 宿主运行实例 `dsh-9ff5b2c01236` |
| 构建期 Node（DSH 构建层） | 22.14.0 | `layered/config/layers.yaml` args.DSH_NODE_VERSION + versions.json node_version |
| DSH engines.node 要求 | >=24.9.0 | versions.json dsh_engine_node（构建期 npm view 记录值） |
| 运行期 nvm 默认 Node | v26.15.0（实例观测值） | 运行实例进程表（`/opt/nvm/versions/node/v26.15.0/bin`）；随基座镜像滚动，以实机为准 |
| Tailscale | 1.106.4（锁定） | `solutions/devbox-ts/layered/config/layers.yaml` args |
| Magpie | 0.1.5951 | `solutions/devbox-ssh/config/mirrors.lock.json`（built_tag / official_version） |
| 基座冻结 base 层 digest | sha256:0f460c97…5fa | `solutions/devbox-ssh/layered/config/layers.yaml`（2026-12-12 构建产物） |

### 1.6 术语速查

| 术语 | 含义 |
|---|---|
| DSH | DeepSeek Harness，npm 包 `@deepseek-ai/dsh` 的 CLI/面板 |
| 基座 | devbox-ssh 方案产出的 ssh 层镜像（Caddy/auth-gate/终端/文件共享/sshd 服务面） |
| sidecar | devbox-ts 容器，承担 Tailscale 网络与宿主端口发布 |
| magpie-gw | Magpie 独立纯网关栈（OpenAI 兼容 `/v1` + 面板 + MCP） |
| 内容寻址 tag | `<层名>-<hash12>`，hash 输入 = Dockerfile + args + 上游层 tag + copy_entries 全部内容 |
| 部署态配置 | `solutions/devbox-ssh/deploy-state.yaml`（本地 600 文件，不入库；入库模板 `deploy-state.yaml.example`） |

---

## 2 前置条件

### 2.1 宿主环境

| 项 | 要求 | 说明 |
|---|---|---|
| OS | Linux | 213 实机为 Ubuntu 22.04 系 |
| Docker | 含 compose 插件 | `docker compose version` 可用；`start.sh` 会等 dockerd 就绪（30×2s） |
| python3 + PyYAML | 必须 | `detect-env.sh` 用 python3+yaml 渲染 `.env` |
| 网络 | 可达 GHCR | `docker pull` 失败时 `start.sh` 回落本地已有镜像（降级行为，日志会 WARN 记录） |
| 磁盘 | 预留 ≥ 数 GB | DSH 档案播种有 1.2× 空间预检（不足回落硬链接；critical 强制硬链接） |

### 2.2 镜像与 digest 清单

| 镜像 | 锚定方式 | digest / 版本 |
|---|---|---|
| `ghcr.io/zeek-zhao/devbox-dsh:latest` 或 `:dsh-<hash12>` | 部署态配置 `images.devbox`；留空 = latest | 运行实例 dsh-9ff5b2c01236（built_at 2026-12-12T03:08:38Z，DSH 0.2.2-rc.5） |
| 上游 ssh 层（构建期依赖） | 滚动别名 `devbox:ssh` → 构建时 digest 固定 | 由引擎/CI `wait-digest.sh` 解析（CI 最长等 40 分钟） |
| `tailscale` | `images.tailscale` 显式值优先；留空按 `solutions/devbox-ssh/config/mirrors.lock.json` | sha256:72c1e19e0aedca96b8533bbb0b4368564410ff20b17e53b804eb6c1f04a31be4 |
| `magpie` | 同上（v20 D2 起属 magpie-gw 栈，此锁值仅供引用） | sha256:8861b68e7c56276b5cb69d069eee5930628e4d410013de4b3acd33624b55f678（0.1.5951） |
| 基座冻结 base 层 | devbox-ssh:app 的 FROM digest | sha256:0f460c9717f4112b5e7532045d40088aba838000735194fed0fa91825d8cb5fa |

### 2.3 MAGPIE 网关（magpie-gw 独立栈）

devbox-dsh 自 v20 D2 起**不含** Magpie，模型与 MCP 能力全部来自外部 magpie-gw 栈。
部署本栈前确认网关已就绪（magpie-gw 方案，独立部署，默认对外 LAN/宿主 `:8000`，全站 HTTPS）：

| 项 | 说明 |
|---|---|
| 网关地址（`gateway.url`） | 形如 `https://<ts域名或LAN_IP>:8000`；**必须是网关栈的对外地址，不能留空或回环**（留空/回环 = 「兼容模式」，即假设容器内嵌 magpie——v20 起已退役，仅存量兼容语义） |
| 用量密钥（`gateway.usage_key`） | magpie-gw 侧生成的网关 Key（Bearer）；渲染为容器 env `MAGPIE_GW_USAGE_KEY`，DSH provider 经 `apiKeyEnv` 间接引用，**零明文入库** |
| 面板密钥（`credentials.magpie_web_key`） | magpie-gw 面板 `/magpie/?k=<key>` 用；渲染为 `MAGPIE_WEB_KEY` |
| 密钥获取 | magpie-gw 部署产物（其 `deploy/config.yaml`、面板帮助页或 `docs/access-and-keys.md`） |

### 2.4 渲染凭证（部署态配置）

配置双源收敛（v18/v19）：**唯一配置事实源 = `solutions/devbox-ssh/deploy-state.yaml`**
（本地 600 文件，不入库；入库模板 `deploy-state.yaml.example` 仅占位符）。
`develop/devbox/local/scripts/detect-env.sh` 读取该 YAML 渲染生成
`develop/devbox/local/.env`（compose `--env-file` 契约；文件头自动标注「勿手改」）。

部署态 YAML 关键段（与模板一致）：

```yaml
meta:      { host: <宿主短名>, lan_ip: <LAN IP> }
ports:     { web: 9999, ssh: "127.0.0.1:2222" }   # web 实际建议 8000（见 5.6 端口漂移）
images:    { devbox: "", tailscale: "", magpie: "" }   # 空 = latest / mirrors.lock 锁定
tailscale: { node_name, authkey, magicdns_suffix, api_key }
credentials:
  <dev密码键>: "…"            # dev 口令（门户/终端/SSH）
  root_password: "…"
  magpie_web_key: "…"          # /magpie/?k=
  magpie_gateway_key: "sk-…"   # 网关 Key（网关模式下对应 usage_key 语义）
gateway:   { url: "https://<gw-host>:8000", usage_key: "<网关 Key>" }   # v20 D2 必填
services:  { portal, portal_auth, dsh, magpie, tailscale, tls, … }      # "1"/"0" 开关
mounts:    { workspace_dir, host_browse_dir }     # 禁止填 /
```

### 2.5 Tailscale 前置（默认启用）

- `tailscale.authkey`：Tailscale 预授权密钥；留空则 sidecar 首启在日志打印交互登录 URL。
- 节点名首启自动生成并持久化到 `develop/devbox/local/.ts-node-name`（600），重启沿用。
- ts sidecar 状态卷 `tailscale-state` 持久化设备身份（100.x 地址重建不变）。
- 注意（v20-P1 注记）：ts serve 文件机制在 tailscale 1.104.x 失效，serve 443→Caddy($WEB_PORT)
  由部署后钩子以 CLI 设置（持久化于 tailscale-state 卷）。

### 2.6 前置核查清单（开始第 4 章前逐项勾选）

```
[ ] docker / docker compose 可用
[ ] python3 -c "import yaml" 通过
[ ] solutions/devbox-ssh/deploy-state.yaml 已按 .example 填好（600 权限）
[ ] magpie-gw 网关地址与 usage_key 已取得且可连通（curl https://<gw>:8000/v1/models -H "Authorization: Bearer <key>"）
[ ] （可选）TS_AUTHKEY 已取得
[ ] ghcr.io/zeek-zhao/devbox-dsh 镜像可拉取（或本地构建，见 3.3）
```

---

## 3 获取部署脚本

### 3.1 获取仓库

```bash
git clone https://github.com/zeek-zhao/ai-docker.git
cd ai-docker
```

部署本栈只涉及两处目录（均为只读使用，不修改）：

| 目录 | 角色 |
|---|---|
| `solutions/devbox-dsh/docker-compose.yml` | base 编排（两容器：devbox + devbox-ts） |
| `develop/devbox/local/` | 部署外壳：`compose.local.yml`（本地叠加层）+ `scripts/{detect-env,start,stop,backup-*}.sh` |

### 3.2 部署脚本清单

| 文件 | 文档编号 | 用途 |
|---|---|---|
| `develop/devbox/local/scripts/detect-env.sh` | DL-001 v3.0 | 部署态 YAML → `.env` 渲染（唯一配置源收敛） |
| `develop/devbox/local/scripts/start.sh` | DL-003 v1.0 | 拉镜像 → `compose up -d`（base + local 叠加） |
| `develop/devbox/local/scripts/stop.sh` | v8 I1 | `compose down`（默认保留卷） |
| `develop/devbox/local/compose.local.yml` | DL-002 v2.0 | 本地叠加层（端口发布面 + 三类挂载） |
| `develop/devbox/local/scripts/backup-credentials.sh` | v6.4 | 运行容器凭证/服务一览 → `backup/<host>.yaml`（五节结构） |
| `develop/devbox/local/scripts/backup-deploy-values.sh` | v6.5 | 部署态 values 按分享码备份到私有仓 |

### 3.3 获取镜像（二选一）

```bash
# 途径 A（推荐）：直接拉取 CI 产物
docker pull ghcr.io/zeek-zhao/devbox-dsh:latest

# 途径 B：本地构建（共享分层引擎；CA 注入 → 引擎 build-layer.sh）
bash solutions/devbox-dsh/scripts/build.sh          # LAYER 缺省 all = tools → dsh 全链
LAYER=dsh bash solutions/devbox-dsh/scripts/build.sh # 只构建 dsh 层
# 谱系校验（构建后门禁）
bash solutions/devbox-dsh/layered/verify.sh dsh <tag>
```

说明：内容寻址 tag 命中即 SKIP（同内容必同 tag）；`FORCE=1` 越过判定。CI feature 分支只落内容
标签、不抢占 main 滚动别名（ALIAS_PUSH 门禁）。

---

## 4 一键部署

### 4.1 流程总览

```
solutions/devbox-ssh/deploy-state.yaml（唯一配置源，手填）
        │  develop/devbox/local/scripts/detect-env.sh（python3+yaml）
        ▼
develop/devbox/local/.env（勿手改）
        │  develop/devbox/local/scripts/start.sh
        │    ├─ docker pull ${DEVBOX_IMAGE}（失败回落本地已有镜像）
        │    └─ docker compose -p devbox
        │         -f solutions/devbox-dsh/docker-compose.yml
        │         -f develop/devbox/local/compose.local.yml up -d
        ▼
两容器启动 → 容器入口钩子链（entrypoint.d/ 按序号）：
  10-base（用户/凭证/源策略） → … → 45-gw（网关探测置位） → 60-dsh（渲染/播种/拉起 DSH）
  → 70-tailscale（100.x/MagicDNS 解析） → 90-smoke（全量探测 + 前台守护）
```

### 4.2 部署步骤

```bash
cd ai-docker
# 1) 首次：填部署态配置（已填跳过）
cp solutions/devbox-ssh/deploy-state.yaml.example solutions/devbox-ssh/deploy-state.yaml
chmod 600 solutions/devbox-ssh/deploy-state.yaml   # 按注释填写真实值
# 2) 渲染 .env（也可跳过，start.sh 会自动渲染）
cd develop/devbox/local && ./scripts/detect-env.sh && cd -
# 3) 一键启动
./develop/devbox/local/scripts/start.sh
# 4) 观察
docker logs -f devbox        # 末尾应出现 [entrypoint] [smoke] 探测结果（见 6.1）
```

> 自检提示口径注记：`start.sh` 末尾提示 `docker port devbox 期望 8080/tcp -> …` 为旧文案。
> 实况：端口发布面在 **devbox-ts** 上（compose.local.yml v14 D1/D3），应使用
> `docker port devbox-ts`；宿主/容器同端口直映（`${WEB_PORT}:${WEB_PORT}`）。

### 4.3 参数表（.env 全键，detect-env.sh 渲染契约）

| .env 键 | 部署态 YAML 路径 | 缺省 | 说明 |
|---|---|---|---|
| WEB_PORT | ports.web | （脚本回落 9999；建议显式 8000，见 5.6） | 对外统一端口，宿主=容器同端口 |
| SSH_PORT | ports.ssh | 127.0.0.1:2222 | SSH 发布（默认仅回环） |
| PUBLIC_URL | scheme://lan:web | 自动拼装 | `PUBLIC_URL_OVERRIDE` 可覆盖 |
| DEVBOX_PROFILE | features.profile | local | 部署剖面名 |
| ENABLE_PORTAL_AUTH | services.portal_auth | 0 | 登录门 |
| ENABLE_VPN | services.vpn | 0 | VPN/TUN |
| ENABLE_TLS | services.tls | 1 | 全站 https |
| SCHEME | （由 tls 推导） | https | 拼入 PUBLIC_URL |
| ENABLE_DSH | services.dsh | **1** | DSH 面开关（关= /dsh 503） |
| ENABLE_MAGPIE | services.magpie | **1** | Magpie 面开关（网关模式下仅控制面板反代置位） |
| ENABLE_TAILSCALE | services.tailscale | 1 | sidecar 开关 |
| WB_WORKSPACE_DIR | mounts.workspace_dir | 空=$HOME/workspace | 挂 /workspace（rw）；叠加层缺该值直接报错 |
| WB_HOST_BROWSE_DIR | mounts.host_browse_dir | 空=$HOME | 挂 /home/dev/workbuddy（ro）；**禁止填 /** |
| TS_NODE_NAME | tailscale.node_name 或 .ts-node-name | 首启生成 | 设备名持久化 |
| TS_AUTHKEY | tailscale.authkey | 空 | 留空=日志打印交互登录 URL |
| MAGICDNS_SUFFIX | tailscale.magicdns_suffix | 空 | MagicDNS 后缀 |
| DEVBOX_IMAGE | images.devbox | ghcr.io/zeek-zhao/devbox-dsh:latest | 应用层镜像（**升级入口**） |
| TS_IMAGE | images.tailscale 或 mirrors.lock | digest 锁定 | sidecar 镜像 |
| MAGPIE_IMAGE | images.magpie 或 mirrors.lock | digest 锁定 | （v20 起属网关栈，引用值） |
| MAGPIE_GW_URL | gateway.url | 空 | **网关模式判定输入**；空/回环=兼容模式（已退役语义） |
| MAGPIE_GW_USAGE_KEY | gateway.usage_key | 空 | DSH provider/MCP 网关鉴权 Bearer |
| MAGPIE_WEB_KEY | credentials.magpie_web_key | 空 | /magpie/?k= 卡片渲染 |
| MAGPIE_PANEL_BASE | gateway.url 推导 | gw url；回环时 https://127.0.0.1:8000 | Caddy /magpie 反代目标 |
| <dev密码> | credentials.<dev密码键> | 空=基座每启随机 | 固定下发 dev 口令 |

### 4.4 compose 变量与容器内环境（base 编排节选，取证自 docker-compose.yml）

| 变量 | 缺省 | 说明 |
|---|---|---|
| HOST_UID / HOST_GID | 1000 | 容器内 dev 用户映射 |
| TZ | Asia/Shanghai | 时区 |
| NO_PROXY | 127.0.0.1,localhost,.local,100.64.0.0/10 | 回环与 tailnet 直连 |
| MAGPIE_API_BASE | =MAGPIE_GW_URL | Caddy /v1 反代目标 |
| ENABLE_MARKET_BACKUP | 0 | 插件市场备份开关 |
| MARKET_BACKUP_INTERVAL | 86400 | 备份周期（秒） |
| NPM_REGISTRY / SOURCE_POLICY / GH_PROXY_PREFIX / GH_PROXY / HTTP(S)_PROXY | 空 | 源策略与代理（v12 起运行期走标准 HTTP(S)_PROXY；GH_PROXY 为构建期语义，运行期弃用并告警） |
| DEVBOX_CONFIG_DIR | ./config | 挂 /run/wb-config:ro（叠加层）；镜像内另有 /opt/devbox/config（自包含基线） |

v20 E4 自包含策略注记：代码/配置随镜像（内容寻址 tag）交付，**不再 bind
`entrypoint.d/`、tools/runtime、Caddyfile**——目录挂载会遮蔽镜像内基线模块全集
（v20 曾因此致 90-smoke crash 循环）。

### 4.5 本地叠加层（compose.local.yml）

- 端口发布：`${WEB_PORT:?必须显式指定}:${WEB_PORT:?}` + `${SSH_PORT:-127.0.0.1:2222}:22`
  （都在 devbox-ts 服务上）。
- 挂载（`${VAR:?}` 缺失即报错，不静默回落）：workspace（rw）、host browse（ro，禁止 /）、
  `${DEVBOX_CONFIG_DIR:-./config}` → `/run/wb-config:ro`。
- 启动成功后 20 秒，`start.sh` 自动后台执行 `backup-credentials.sh --push`（失败不阻断，
  可手动重跑）。

### 4.6 停止与数据保留

```bash
./develop/devbox/local/scripts/stop.sh               # compose down，保留数据卷
REMOVE_VOLUMES=1 ./develop/devbox/local/scripts/stop.sh  # 连命名卷一起删（谨慎：tailscale-state 丢=设备身份重置）
```

> legacy 注记：`stop.sh` 内 `BASE_DIR` 仍指向退役目录 `solutions/devbox`（该脚本为迁移前产物）。
> 等价的标准停法（以仓库根执行）：
> `docker compose -p devbox -f solutions/devbox-dsh/docker-compose.yml -f develop/devbox/local/compose.local.yml down`
> （叠加 `--volumes` 删卷）。

---

## 5 配置详解

### 5.1 配置面总览与红线（config/README.md 契约）

- 本方案 config/ **无渲染管线**：文件由 compose / 入口**只读挂载直用**（叠加层挂 `/run/wb-config`；
  镜像内自包含基线在 `/opt/devbox/config`）。「渲染式唯一配置源」属 devbox-ssh / mcp-gw 形态。
- 文件清单：`vpn/Caddyfile`、`dsh/cordis.yml`、`dsh/cordis.patch.yml`、`dsh/settings.yaml`、
  `dsh/plugin-sources.yaml`。
- **凭证红线**：零真实凭证（2026-12-15 定向扫描 PASS，docs/03 V5）；密钥一律经
  `apiKeyEnv: <环境变量名>` 间接引用；不设 values.example 渲染模板（占位模板与生产文件合一）。

### 5.2 cordis.yml / cordis.patch.yml 逐项

| 文件 | 内容 | 编辑口径 |
|---|---|---|
| `config/dsh/cordis.yml` | `[]`（空 entry list） | 不直接编辑；树由 patch 组合 |
| `config/dsh/cordis.patch.yml` | 首播种子补丁 | **运行期归 magpie Agents UI 管理**（头注 managed-by）；强推种子 = 删档案内该文件后重启（60-dsh 仅在缺失时播种，源 = `/run/wb-config/dsh/cordis.patch.yml`，落盘 664 归 dev） |

patch 逐项（当前实况）：

| 项 | 关键配置 |
|---|---|
| llm-pi-ai（@deepseek-ai/dsh-llm-pi-ai） | provider=magpie；`apiKeyEnv: MAGPIE_GW_USAGE_KEY`；api=openai-completions；baseURL=`http://127.0.0.1:3425/v1`（**网关模式启动时迁移**为 `${MAGPIE_GW_URL%/}/v1`，见下）；**23 个模型**（our-free-model/*，含 big-pickle 131072、mimo-v2.6-flash-free 1048576（支持 image）、deepseek-v4.1-flash-free 128000、kilo-auto/free 256000（三档 efforts）、nvidia/gemma/openrouter 系列、liquid/lfm-3-1.7b:free maxTokens 8192、scaledown/toolcall:free 1000000 等）；streamIdleTimeoutMs=600000；compat={supportsDeveloperRole:false, supportsStore:false, maxTokensField:max_tokens, requiresReasoningContentOnAssistantMessages:true}；defaultMaxTokens=32768 |
| agent-default-model | provider=magpie，model=**our-free-model/kilo-auto/free**（新会话默认模型） |
| web-search-deepseek | 同 apiKeyEnv；baseURL=`…:3425/v1`（同上迁移）；model=our-free-model/deepseek-v4.1-flash-free |
| plugin-market | indexes=[`https://dshopen.org/index.json`] |
| magpie-mcp-magpie（@deepseek-ai/dsh-mcp-client） | serverName=magpie；transport=streamable-http；url=`http://127.0.0.1:3425/mcp/magpie/hub/dsh`；apiKeyEnv 同（v14 网关强制鉴权）；startupTimeoutMs=15000；reconnect={enabled:true, initialDelayMs:500, maxDelayMs:30000, maxAttempts:10}（v16 指数退避） |
| genui / image-gen / dsh-at-file / skills-manager | 均 disabled:false（skills-manager 自 v17 开启） |

**网关地址迁移规则（60-dsh.sh 实况，行 83~105）**：启动时①若 skel 种子 settings.yaml 含
`{{MAGPIE_GW_URL}}` 占位符 → sed 为 `${MAGPIE_GW_URL:-http://127.0.0.1:3425}`；②存量
`~/.dsh/settings.yaml` 与各 profile 的 `cordis.patch.yml` 内字面 `http://127.0.0.1:3425/v1` →
`${MAGPIE_GW_URL%/}/v1`。**注意**：迁移规则只覆盖 `/v1` 后缀；magpie-mcp 的
`/mcp/magpie/hub/dsh` URL **不在自动迁移范围**——跨容器网关模式下如 MCP 连不上，
需手工把 patch 内该 url 改为网关地址（或交由 magpie Agents UI 运行期重写 patch）。

### 5.3 settings.yaml

- 双 provider：`magpie`（openai-completions）+ `magpie-responses`（openai-responses，
  compat.supportsStrictMode:true）。
- baseURL 模板 `{{MAGPIE_GW_URL}}/v1`，容器启动由 60-dsh.sh 渲染（见 5.2）。
- 各 3 个模型（deepseek-v4.1-flash-free 128000 / big-pickle 131072 / mimo-v2.6-flash-free
  1048576），maxTokens=16384；responses 侧 efforts 含 xhigh；streamIdleTimeoutMs=600000。
- 秘钥同样经 `apiKeyEnv` 间接引用，零明文（2026-12-15 实况核验）。

### 5.4 plugin-sources.yaml（构建期插件清单，唯一手工维护入口）

| 字段 | 说明 |
|---|---|
| name（必填） | npm 包名（URL 型包用可读名作 key） |
| url（可选） | tgz / git 链接，填写则原样写入（不做版本匹配） |
| range（可选） | semver 约束（如 ^0.7）；不填 = 取「兼容的最新版」 |
| core（可选） | peer 核心包名，默认 @deepseek-ai/cordis |

兼容口径（v11 C7）：未声明 peerDeps 的插件 =「取最新+假定兼容」（fallback-minor）；
关键插件应写显式 range。构建期 `tools/build/gen-dsh-plugin-list.sh --dsh-version <版本>
--sources config/dsh/plugin-sources.yaml` 结合 `tools/build/plugin-version-match.sh` 解析。
现役清单（22 项）：@deepseek-ai/dsh-experimental-voice-input-bundle、@deepseek-harness-tui/dsh-tui、
@liustack/modlens、@liustack/modsearch、@michengai/dsh-automation、@michengai/dsh-skills-manager、
@y1x1n/dsh-prompt-optimizer、@zilliz/memsearch-dsh、billion-context、ds-bot、ds-harness-remote、
dsh-bot-toggle（tgz v0.4.1）、dsh-context、dsh-genui、dsh-image-gen、dsh-remote、
dsh-rtk-workbench、dsh-session-manager、dsh-voice-mode、dsh-wsl-suite、dshmarket、
dsh-web-notification（github:2h0n）。dsh-at-file / dsh-better-sidebar 因私有 rc peer 历史问题
默认不纳入。

### 5.5 vpn/Caddyfile 路由与端口旋钮

对外统一站点 `:{$WEB_PORT:8000}`（TLS 主入口）+ `http://:{$SERVE_UPSTREAM_PORT:18081}`
（serve 明文回源，仅共享 netns 内部）。路由矩阵（按序）：

| 路径 | 上游 | 说明 |
|---|---|---|
| /login /logout /_auth/* | 127.0.0.1:9090 | auth-gate（免鉴权区） |
| /v1/* | `{$MAGPIE_API_BASE:http://127.0.0.1:3425}` | 网关 OpenAI 兼容 API（tls_insecure_skip_verify：gw 证书可能自签） |
| /vws（WS）/ /vless（XHTTP） | 127.0.0.1:10001 / 10000 | VPN（默认关） |
| 其余路径 | forward_auth 127.0.0.1:9090 /verify | 统一登录门 |
| /term | 127.0.0.1:7681 | ttyd Web 终端 |
| /file-share | 127.0.0.1:8081 | 文件共享 |
| /sys-share | 127.0.0.1:8082 | 系统视图 |
| /dsh/* | 剥前缀 → 127.0.0.1:3081 | DSH 面板；门禁 not file /run/devbox/dsh/enabled → **503**（文案「DSH 未启用（compose: ENABLE_DSH=1）」）；lb_try_duration 2s → 上游未起给 503 而非 502；flush_interval -1（SSE 禁缓冲） |
| /magpie/* | `{$MAGPIE_PANEL_BASE}`（不剥前缀透传） | 门禁 /run/devbox/magpie/enabled → 503「Magpie 未配置（kit values: magpie_gw.url）」；header_down 修正 Location / → /magpie/ |
| /api/*（带 /magpie Referer）、/console*、/assets（带 /console Referer） | PANEL_BASE | 网关面板附属路由 |
| /sso-sync /sso-ticket | 9090 | SSO |
| 兜底 | / → 127.0.0.1:3000（HomePage）→ 404 | 导航首页 |

四个旋钮（与 config/README.md 一致）：`$WEB_PORT`（默认 8000）、`$SERVE_UPSTREAM_PORT`
（默认 18081）、`$MAGPIE_API_BASE`（默认 http://127.0.0.1:3425）、`$MAGPIE_PANEL_BASE`
（默认 https://127.0.0.1:8000）。

### 5.6 端口基线与漂移登记（如实引用，勿混用）

| 基线 | 出现处 | 口径 |
|---|---|---|
| **8000** | 本方案 Caddyfile `{$WEB_PORT:8000}`、compose 缺省、compose.local.yml 同端口直映 | **当前实况基线** |
| 9999 | 仓库根 docs/02 §6 终版矩阵、detect-env.sh 脚本内回落默认 | 历史基线（部署态显式配置即以配置为准） |
| 8080 | 部署壳 backup-credentials.sh 硬编码、Dockerfile EXPOSE、start.sh 旧提示文案 | 遗留残留 |
| 8080（测试） | tests/run-tests.sh 的 WEB_PORT 缺省 | 跑容器内测试时**必须显式传实际端口** |

以上漂移已登记于 config/README.md（GAP-REQ-005 GAP-04，待需求方裁决）——本手册不代为拍板，
部署时**显式设置 WEB_PORT=8000**（与当前 Caddyfile/compose 实况一致）即可消除歧义。

---

## 6 部署后验证

### 6.1 启动自检（90-smoke，入口钩子末段）

`docker logs devbox` 末尾应出现（真实输出样例，2026-12-15 取自运行实例）：

```
[entrypoint] [smoke] 入口自检（devbox-dsh 全量）…
[entrypoint] [smoke] ✓ HomePage(3000) -> HTTP 200
[entrypoint] [smoke] ✓ FileShare(8081) -> HTTP 200
[entrypoint] [smoke] ✓ SysView(8082) -> HTTP 200
[entrypoint] [smoke] ✗ DSH(3081) 无响应（服务面异常，查 docker logs）   ← 仅当 ENABLE_DSH 未启用
[entrypoint] [smoke] 完成
```

| 探测 | 端口 | 通过判据 |
|---|---|---|
| HomePage | 3000 | HTTP ≠ 000（200） |
| FileShare | 8081 | 同上 |
| SysView | 8082 | 同上 |
| DSH | 3081 | 同上（ENABLE_DSH=1 时必须 ✓） |
| Magpie | 兼容模式 3430 / 网关模式看 `/run/devbox/magpie/enabled` 后探 PANEL_BASE/magpie/ | 同上 |

> 红线注记（90-smoke 头注）：禁止在钩子**顶层**做探测——顶层 curl 在服务未就绪时会因 set -e
> 直接 exit 7，曾致容器 crash 循环。探测只允许在 90-smoke 顺序段内执行。

### 6.2 容器健康与端口

```bash
docker ps --filter name=devbox     # devbox 容器 healthcheck：curl /login 期望 200|302（http/https 双试）
docker port devbox-ts              # 期望 ${WEB_PORT}:${WEB_PORT} 与 ${SSH_PORT}:22（端口发布面在 sidecar）
docker inspect -f '{{.State.Health.Status}}' devbox   # healthy
```

### 6.3 入口连通

```bash
# 宿主/局域网（TLS 主入口）
curl -k https://<LAN_IP>:${WEB_PORT}/              # 期望 200（HomePage）或 302（开登录门时）
curl -k https://<LAN_IP>:${WEB_PORT}/dsh/          # 期望 200/302/401（在监听即可；503=未启用/未监听）
curl -k https://<LAN_IP>:${WEB_PORT}/magpie/       # 期望 200（网关可达置位）或 503（未配置）
curl -sk https://<gw-host>:8000/v1/models -H "Authorization: Bearer <usage_key>"   # 网关侧独立验证
```

### 6.4 SERVICES.md 与 DSH token

- 服务与凭证总览：`docker exec devbox cat /run/devbox/SERVICES.md`（含各服务入口、磁盘水位、
  依赖源策略探测结果、「唯一凭据视图」段；重跑 `gen-services-md.sh` 刷新）。
- DSH 免登 token 链接：`docker exec devbox cat /run/devbox/dsh/url.txt`
  （60-dsh.sh 从启动日志抓取 token 链接写入；也可 `docker logs devbox | grep -i token`）。
- 门禁标记：`/run/devbox/dsh/enabled`（DSH 在监听时置位）、`/run/devbox/magpie/enabled`
  （网关面板可达时置位）、`/run/devbox/dsh/seed-failed`（播种失败标记，异常时检查）。

### 6.5 容器内测试矩阵（用例文件对照见第 10 章）

```bash
# 前置：容器运行中；WEB_PORT 必须显式传实际端口（脚本缺省 8080 会连不上 8000 部署）
WEB_PORT=8000 bash solutions/devbox-dsh/tests/run-tests.sh devbox
WEB_PORT=8000 bash solutions/devbox-dsh/tests/run-tests.sh devbox dsh.bats gw.bats   # 只跑指定件
```

### 6.6 执行状态声明（诚实性红线）

截至本手册发布（2026-12-15）：

- **已执行**（编写期间取证）：镜像内 `dsh --version` / versions.json 读取、90-smoke 输出取样、
  env / 进程表 / docker port 观测——均为只读探针。
- **未执行**：容器内 9 件 bats 全量（对应 `docs/03-验证记录.md` V1「待执行」口径）、
  本地全链构建（V2/CI 域）、verify 门禁实操（V3）。上述项按第 6.5 / 3.3 节命令**待执行**，
  执行后把结论记入 docs/03-验证记录.md 修订历史。

---

## 7 日常使用

### 7.1 入口一览（经统一入口 `https://<host>:${WEB_PORT}`，TLS）

| 路径 | 服务 | 容器内上游 |
|---|---|---|
| `/` | HomePage 导航首页 | 127.0.0.1:3000 |
| `/dsh/` | **DSH 面板** | 127.0.0.1:3081（剥前缀） |
| `/term` | Web 终端（ttyd + tmux） | 127.0.0.1:7681 |
| `/file-share` | 文件共享（/home/dev/files） | 127.0.0.1:8081 |
| `/sys-share` | 系统视图（/export/system） | 127.0.0.1:8082 |
| `/magpie/` | Magpie 面板（网关栈反代） | `$MAGPIE_PANEL_BASE` |
| `/v1/*` | OpenAI 兼容 API（网关） | `$MAGPIE_API_BASE` |
| `/login` | 登录门（启用时） | 127.0.0.1:9090 |
| SSH | `ssh dev@<host> -p <SSH_PORT 映射>` | 容器内 22 |

### 7.2 首次进入 DSH

1. 取 token：`docker exec devbox cat /run/devbox/dsh/url.txt`（或 `docker logs devbox | grep -i token`）。
2. 浏览器打开该链接（含 token，自动登录）；或登录门认证后直接访问 `/dsh/`。
3. 信任来源机制（60-dsh.sh）：启动时按五类来源生成信任主机清单（显式 DSH_PUBLIC_URL /
   PUBLIC_URL / PUBLIC_HOST 域名、ts-hosts 内 100.x、宿主 LAN IP 首址、DEVBOX_EXTRA_TRUSTED_HOSTS
   追加项），落盘 `/run/devbox/dsh/trusted-hosts.txt`；拒绝通配符 / 0.0.0.0(/0) / 带 scheme:port 项。
   经反代/代理访问报不信任时，向 compose 追加 `DEVBOX_EXTRA_TRUSTED_HOSTS=<域名或IP>` 后重建。
4. DSH home 位置：`/home/dev/data/.dsh`（宿主 bind `./data/.dsh`），`~/.dsh` 为符号链接——
   数据随宿主 bind 持久化（v17 P0 迁移口径）。

### 7.3 模型选择与 magpie-gw 的关系

- DSH 内所有对话模型来自 **provider=magpie**（网关）：
  - 默认模型：`our-free-model/kilo-auto/free`（cordis.patch.yml agent-default-model）。
  - 可选 23 个（见 5.2 模型清单）；切换在 DSH 模型选择器完成，或由 magpie Agents UI 编辑
    cordis.patch.yml（运行期属主）后由 60-dsh 守卫循环收敛权限（664）。
- 鉴权链：DSH provider → `apiKeyEnv: MAGPIE_GW_USAGE_KEY`（环境变量注入，零明文落盘）→
  网关 `${MAGPIE_GW_URL}/v1`。
- 第三方工具直连网关：`BASE_URL=https://<gw-host>:8000/v1` + usage_key（Bearer）。
- MCP：DSH 的 magpie-mcp 插件连 `…/mcp/magpie/hub/dsh`（网关 MCP hub；URL 迁移规则见 5.2 注意项）。
- 面板：`/magpie/?k=<magpie_web_key>`（由 devbox 面板反代到网关栈）。
- 判定口径（45-gw.sh `_is_gw_mode`）：`MAGPIE_GW_URL` 不属于 {"", http://127.0.0.1:3425,
  http://localhost:3425} 即网关模式；网关模式只检查 usage key（缺失仅告警「DSH provider 将无法
  通过网关鉴权」，不落本地凭证库），面板探测 30 次×2s 成功才置 `/run/devbox/magpie/enabled`。

### 7.4 凭证视图与备份

```bash
docker exec devbox cat /run/devbox/SERVICES.md        # 唯一凭据视图（含 dev/root 口令、服务一览）
./develop/devbox/local/scripts/backup-credentials.sh --push   # 收集 → backup/<host>.yaml（600）→ 推 backup 私有仓
./develop/devbox/local/scripts/backup-deploy-values.sh --check # 部署态 values 分享码备份演练
```

换机恢复口径：把 `<host>.yaml` 的 credentials/tokens/deploy_state 段回填部署态配置与
values（链接/DSH token 为动态项，启动时自动生成）。

### 7.5 数据位置

| 数据 | 位置 | 持久化方式 |
|---|---|---|
| DSH home（会话/档案/凭证） | 宿主 `./data/.dsh`（容器 /home/dev/data/.dsh） | bind |
| DSH 插件市场备份 | gist（`dshmarket-restore.sh` 缺省 `<owner>/d827b23db474d5e355fb1f36320ce59d`） | 远端 |
| 工作区 | `WB_WORKSPACE_DIR` → /workspace | bind（rw） |
| 宿主浏览目录 | `WB_HOST_BROWSE_DIR` → /home/dev/workbuddy | bind（ro） |
| Tailscale 身份 | 卷 `tailscale-state`（在 devbox-ts） | 命名卷 |
| 媒体目录 | `${MEDIA_DIR:-./data/media}` → /home/dev/files/media | bind |

---

## 8 升级与回滚

### 8.1 镜像 tag 语义（common/layered-image-build 引擎）

| tag 形态 | 含义 |
|---|---|
| `tools-<hash12>` / `dsh-<hash12>` | 内容寻址层 tag（同内容必同 tag；远端已存在即 SKIP） |
| `tools` / `dsh` | 滚动别名（main 分支 CI 才推进；feature 分支 ALIAS_PUSH=0 不抢占） |
| `latest` / `<yyyyMMdd-HHmm>` | 发布别名 / 时间戳快照 |
| retention | 每 family 保留最新 3 个（tag-retention.sh KEEP=3，滚动别名豁免） |

### 8.2 升级步骤（拉新 dsh 层 tag）

```bash
# 1) 拉新镜像（指定内容 tag 或 latest）
docker pull ghcr.io/zeek-zhao/devbox-dsh:latest
# 2) 部署态配置 images.devbox 指向新 tag（或直接用 latest），重建
#    （推荐改 deploy-state.yaml → images.devbox 后重跑 detect-env + start，保证 .env 单源）
DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox-dsh:dsh-<新hash12> \
  ./develop/devbox/local/scripts/start.sh
# 3) 核对谱系
docker exec devbox cat /opt/devbox/versions.json    # dsh_version / base_ref / built_at 应为新值
```

- **DSH 包版本升级随镜像**：运行期 `npm -g` 升级**不持久**（容器重建/镜像升级即回滚）；
  真升级 = 改 `layers.yaml`（DSH_NODE_VERSION 等）或依赖上游 → CI 重建镜像（tools/ops/upgrade.sh
  v10 V5 红线，如实引用）。
- `tools/ops/upgrade.sh --check`：只读对照 versions.json 镜像记录 vs 运行期实装（漂移即告警）；
  DSH 插件重装走 `plugin-version-match.sh` 自动匹配。Magpie 版本由 magpie-gw 栈构建期固定
  （当前 0.1.5951），升级在其独立栈进行。

### 8.3 回滚

```bash
# 路径 A（常规）：指回旧内容 tag 重建（本地/远端保留 ≥3 个历史 tag）
DEVBOX_IMAGE=ghcr.io/zeek-zhao/devbox-dsh:dsh-9ff5b2c01236 ./develop/devbox/local/scripts/start.sh
# 路径 B（引擎语义）：
bash common/layered-image-build/scripts/pull-layer.sh devbox-dsh dsh:<tag|别名>   # 拉取 + digest 校验
bash common/layered-image-build/scripts/rollback.sh  devbox-dsh dsh               # 滚动别名回退到 state 上一成功哈希
```

### 8.4 上游级联

上游 devbox-ssh 重建 ssh 层 → GitHub Actions paths 触发 `devbox-dsh-build.yml` 自动重建
（`wait-digest.sh` 等待上游 digest，最长 40 分钟）→ 下游 FROM 变更自动级联（引擎链式固定寻址）。

### 8.5 升级后验证

按第 6 章执行：90-smoke 全 ✓ → healthcheck healthy → `/dsh/`、`/magpie/` 连通 →
versions.json 与预期 tag 一致 → （可选）`WEB_PORT=<端口> bash tests/run-tests.sh devbox`。

---

## 9 故障排查

### 9.1 排查入口（按序）

1. `docker logs --tail 200 devbox`：入口钩子链输出 + 90-smoke 结论 + SERVICES.md 内容。
2. `docker exec devbox dsh-plugin-doctor.sh`：DSH 插件问题只读诊断（进程/env、npm prefix 属主、
   profile 属主与残留锁、registry 连通性 npmmirror/npmjs、/tmp/dsh-web.log 近期错误——对应四类根因：
   权限属主 / 网络 / 包兼容 / 残留锁）。
3. `bash solutions/devbox-dsh/layered/verify.sh dsh <tag>`：镜像谱系断言（13 条）。
4. 网关侧：magpie-gw 栈自身状态（其容器 healthy、`/v1/models` 带键探测）。

### 9.2 症状 → 原因 → 处置

| 症状 | 可能原因 | 处置 |
|---|---|---|
| `/dsh` 503（文案「DSH 未启用」） | ENABLE_DSH=0；或 3081 未监听（enabled 未置位） | 查 `/run/devbox/dsh/` 是否有 enabled；`docker logs devbox \| grep -i dsh`；`tail /tmp/dsh-web.log` |
| `/dsh` 503 但非门禁文案 | 上游未起（lb_try_duration 2s 兜底 503 非 502，v13-7 设计） | 查 dsh web 进程与启动日志 |
| `/dsh` 401 | 正常门控（未带 token） | 取 `/run/devbox/dsh/url.txt` token 链接 |
| DSH 面板装插件失败 / EACCES | 属主错乱、registry 不可达、包不兼容、残留锁 | `dsh-plugin-doctor.sh` 全量输出归档分层归因 |
| 档案播种失败 | 空间不足 / 嵌套坏档案 | 查 `/run/devbox/dsh/seed-failed` 标记与磁盘水位日志（LOW_DISK；<1.2× 自动回落硬链接） |
| 模型请求 401 / 无模型 | MAGPIE_GW_USAGE_KEY 缺失或错误；网关不可达 | 启动日志找 45-gw 告警「DSH provider 将无法通过网关鉴权」；`curl $MAGPIE_GW_URL/v1/models -H "Authorization: Bearer <key>"` |
| `/magpie` 503 | 网关探测失败（30×2s）或 ENABLE_MAGPIE=0 | 验证 MAGPIE_GW_URL / MAGPIE_PANEL_BASE 可达；确认网关栈 healthy |
| settings.yaml 残留 `{{MAGPIE_GW_URL}}` | 手工改了文件绕过启动渲染 | 重启容器让 60-dsh 重渲染/重播种（勿直接改 home 内文件后跳过钩子） |
| MCP（magpie-mcp）连不上 | 网关模式下 `/mcp/magpie/hub/dsh` URL 未随 `/v1` 规则自动迁移（见 5.2 注意项） | 手工把 patch 内该 url 改为网关地址后重启；或由 magpie Agents UI 重写 patch |
| pnpm store 漂移 / 装包落错位置 | 档案 pnpm-workspace.yaml 缺 storeDir | 守卫自动追加 `storeDir: '/home/dev/.pnpm-store'`；手工核对两档案（web/desktop） |
| 容器 unhealthy | /login 不可达（auth-gate/Caddy 异常） | `docker inspect -f '{{json .State.Health}}' devbox`；查 Caddy 进程与 `/opt/devbox/config/vpn/Caddyfile` 语法 |
| smoke 某项 ✗（HomePage/FileShare/SysView） | 对应服务进程异常 | HomePage 有 2s 重启循环日志（/var/log/homepage.log）；filebrowser 查 db 路径；ttyd 查 7681 |
| `docker run <镜像> <命令>`（单命令模式）smoke 显示 ✗ DSH | **属预期**：单命令模式只起基础服务，DSH/Magpie 面不在场（2026-12-15 实例观测） | 完整功能请走 compose 编排（第 4 章） |
| run-tests 全部连不上 | WEB_PORT 未显式传（脚本缺省 8080 ≠ 部署 8000） | `WEB_PORT=8000 bash tests/run-tests.sh …` |
| Tailscale 无 100.x / 设备名不对 | sidecar 未授权 / 身份卷丢失 | `docker logs devbox-ts`；`REMOVE_VOLUMES=1` 会清 tailscale-state（设备身份重置）；serve 443 由部署后钩子设置（v20-P1 注记） |

### 9.3 日志与文件位置

| 内容 | 路径 |
|---|---|
| 入口总日志 | `docker logs devbox` |
| DSH web 日志 | 容器 `/tmp/dsh-web.log`（v13-6：不清空、崩溃留痕与轮转） |
| HomePage 日志 | 容器 `/var/log/homepage.log` |
| 服务/token/门禁标记 | 容器 `/run/devbox/`（SERVICES.md、dsh/url.txt、dsh/enabled、magpie/enabled、dsh/trusted-hosts.txt、dsh/seed-failed） |
| 镜像谱系 | 容器 `/opt/devbox/versions.json`；引擎侧 `layered/state/layers.json` + `state/history.log` |
| 备份产物 | `develop/devbox/local/backup/<host>.yaml`（600，本地）与 backup 私有仓 |

---

## 10 需求项验收对照表（tests 实况）

### 10.1 测试入口与默认矩阵

- 入口：`solutions/devbox-dsh/tests/run-tests.sh [容器名] [用例...]`（容器名默认 devbox，须运行中；
  bats 为镜像内置）。**缺省用例 = 9 件**（代码实况，run-tests.sh 行 17）：

```bash
CASES=(smoke.bats vpn.bats mounts.bats entry-matrix.bats gw.bats dsh.bats policy.bats
       v13-seeding-watermark.bats v17-dsh-bridge.bats)
```

- 头注「默认 smoke+vpn」为过时注释，以代码行 17 为准（本手册如实登记）。
- 环境变量：`WEB_PORT`（缺省 8080——跑 8000 部署必须显式传）、SMOKE_HOST、DEVBOX_BURL、
  VPN_EXIT_IP；前置自愈 `chown -R dev ~/.dsh`。
- 非默认件：`v14-ts-sidecar.bats`（6 用例）；`ts/` 子目录（mock-tailscale-api.py、
  run-ts-tests.sh、ts-cleanup.test.sh、ts-hostname.test.sh）；`ts-lan.bats` 已迁
  `solutions/devbox-ts/tests/`（GAP-02，2026-12-15）。

### 10.2 用例文件对照表（默认矩阵，@test 计数为 grep 实测）

| 文件 | 用例数 | 覆盖需求点 | 关键用例 |
|---|---|---|---|
| smoke.bats | 44 | 工具链与六服务端口基线、认证矩阵、路由矩阵、网关 /v1/models、sshd 横幅 | B1.1（node/go/pnpm/bun/dsh 版本）、B2.1（六端口 LISTEN）、B2.5（DSH/Magpie 非 503）、B2.7（3425 /v1/models 200） |
| vpn.bats | 9 | Xray/VLESS 运行面与订阅（默认 vpn=0 时多为 SKIP 路径） | VP1~VP4 |
| mounts.bats | 5 | 三类挂载落位与读写语义（ro 拒写） | MV1~MV5 |
| entry-matrix.bats | 23 | localhost/LAN/TS 三入口 × 服务矩阵（dsh/magpie/term/fshare…） | M1-* / M2-* / M3-* |
| gw.bats | 5 | 网关模式联动：_is_gw_mode、占位符渲染、迁移钩子存在性、enabled 置位 | GW1~GW5 |
| dsh.bats | 6 | DSH 专项：doctor、档案属主、依赖落盘、无官方硬链、无残留锁、面板装插件 E2E（需真实会话） | DS1~DS6 |
| policy.bats | 11 | 依赖源策略矩阵（探测/显式覆盖/幂等 upsert/弃用告警） | P1~P11 |
| v13-seeding-watermark.bats | 8 | 播种 CoW/硬链接回落、坏档案重建、seed-failed、503 非 502、磁盘水位 | V13-1~V13-8 |
| v17-dsh-bridge.bats | 6 | 权限收敛（patch 664/凭据 600）与 magpie 桥接（AGENTS.md/PROJECT.md 托管块、skills） | RF-PERM1~3、RF-BRIDGE1~3 |
| **合计** | **117** | 默认矩阵全量 | — |

> 映射口径：本表为「文件/用例 → 覆盖点」实况对照；与需求条目的 FR/NFR 级映射见
> `docs/03-验证记录.md` V1~V6（V1 容器内全量=待执行、V2 本地构建=待执行、V3 verify 门禁=待执行、
> V4 CI=待执行、V5 零真实凭证扫描=PASS 2026-12-15、V6 文档族=PASS）。

### 10.3 真机验收清单（tests/REAL-HOST.md，T6）

CI/容器内无法覆盖的 SKIP 用例在真机逐条勾选（R1~R14）：TS 机器名改名前后设备对比（R1~R6）、
LAN/TS 入口矩阵（R7~R8）、门户侧 E2E 与 ts-lan 真机连通（R9~R10）、启动耗时基线
（R11，STARTUP_MAX_SEC 默认 180s）、发版必勾项（R12 Magpie 面板升级插件 E2E、R13 DSH 面板装插件
E2E、R14 源策略探测）。**全部勾完才允许声称真机验收通过**（原文红线）。截至本手册发布 R1~R14
未执行（待执行）。

### 10.4 验证记录落点

验证结论统一记入 `solutions/devbox-dsh/docs/03-验证记录.md`（每项含状态与取证时间）；文档变更
在 `docs/04-变更记录.md` 修订历史追加（SemVer）。

---

## 附录 A 引用文件清单（本手册事实来源）

| 路径 | 取证内容 |
|---|---|
| solutions/devbox-dsh/README.md · docs/01 · docs/03 · docs/04 | 定位、拓扑、验证口径、变更 |
| solutions/devbox-dsh/docker-compose.yml（BD-002 v14.0） | 两容器编排与环境全集 |
| solutions/devbox-dsh/dockerfiles/Dockerfile.tools · Dockerfile.dsh | 层定义、EXPOSE、versions.json 生成 |
| solutions/devbox-dsh/layered/config/layers.yaml · layered/verify.sh | 链定义（tools←devbox:ssh；dsh←tools）与 13 条断言 |
| solutions/devbox-dsh/entrypoint.d/{45-gw,60-dsh,70-tailscale,90-smoke}.sh | 钩子行为（含行号级迁移规则） |
| solutions/devbox-dsh/config/README.md · dsh/*.yaml · vpn/Caddyfile | 配置契约与路由 |
| solutions/devbox-dsh/tools/{build,ops,runtime}/ | 构建/升级/诊断脚本 |
| solutions/devbox-dsh/tests/（run-tests.sh + 9+1 件 bats + MATRIX.md + REAL-HOST.md） | 验收矩阵 |
| develop/devbox/local/（compose.local.yml + scripts/） | 部署外壳契约 |
| solutions/devbox-ssh/{README.md, layered/config/layers.yaml, config/mirrors.lock.json, deploy-state.yaml.example} | 基座链、digest 锁、部署态模板 |
| solutions/magpie-gw/README.md | 网关栈 |
| common/layered-image-build/README.md | 引擎机制与 CLI |
| .github/workflows/devbox-dsh-build.yml | CI 门禁 |
| 213 宿主运行实例（devbox-dsh:dsh-9ff5b2c01236，2026-12-15） | DSH 0.2.2-rc.5 实测、90-smoke 实样、单命令模式观测 |
