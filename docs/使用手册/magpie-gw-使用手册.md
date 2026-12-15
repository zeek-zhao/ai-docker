# magpie-gw 使用手册（刀口版）

> ⚠ **v22-draft（网关化目标态，待阶段三实施验收）**：本手册按 v22-GW 网关化决议修订——magpie-gw 栈目标形态＝**两容器**（网关容器〔复用 devbox-gw 镜像：tailscaled〔可选〕＋Caddy＋代理生成器〕＋ magpie 应用容器），替换现役三容器旧形态。阶段三实施验收通过前，本标注不得撤销；213 现役栈收敛切换亦待实施验收。

| 项 | 内容 |
| --- | --- |
| 文档编号 | docs/使用手册/magpie-gw-使用手册.md |
| 版本 | v2.1（v22-GW 网关化决议 · 两容器目标态） |
| 读者 | 需要在宿主机上部署、使用、维护 magpie-gw 网关栈的工程师 |
| 事实基准 | solutions/magpie-gw/（installer/compose/Caddyfile/tools）、docs/方案/magpie-gw-01-方案.md |
| 约定 | 所有凭证一律占位符 `<尖括号>`，本手册不含任何真实密钥；命令均可在宿主机直接复制执行 |

---

## 1 你将得到什么

部署完成后，宿主机上会运行一套容器栈（整机唯一，重复部署即升级同一套栈）。**v22-GW 目标形态＝两容器**：

| 容器 | 角色 |
| --- | --- |
| 网关容器（复用 devbox-gw 镜像） | supervisord 管理 tailscaled〔可选，`DEPLOY_ENABLE_TAILSCALE`〕＋ Caddy ＋ 代理生成器；TLS 反代入口，监听 8000，由宿主发布 `DEPLOY_GW_PORT`（默认 8443）对外 |
| magpie 应用容器 | 服务主体：3430 管理面板 + 3425 OpenAI 兼容网关（容器内端口，不经宿主发布） |

> 容器命名随 compose 渲染，`<待 contract 对齐>`。**现役旧形态（三容器）**：`magpie-gw`（应用）/ `magpie-gw-caddy`（TLS 入口）/ `magpie-gw-ts`（netns 持有者）——收敛切换**待实施验收**；切换完成前 213 现役栈仍为三容器形态。本文其余端口与路由说明（:8443 Caddy、:3425 上游）对两种形态均成立。

**端口与入口**：宿主只发布一个 HTTPS 入口端口 `DEPLOY_GW_PORT`（默认 **8443**），所有功能都走它：

| 路径 | 功能 | 凭证 |
| --- | --- | --- |
| `https://<宿主IP>:8443/magpie/?k=<web_key>` | 管理面板登录（303 跳转置 cookie，之后免输） | web_key |
| `https://<宿主IP>:8443/v1/*` | OpenAI 兼容 API（`/v1/chat/completions`、`/v1/models` 等） | Bearer 网关 Key |
| `https://<宿主IP>:8443/mcp/*` | MCP 网关（如 `/mcp/magpie/hub`） | Bearer 网关 Key |
| `https://<宿主IP>:8443/help` | 帮助页（服务清单/curl 示例/自检速查） | Basic 账号 `help` + 密码 |
| 根路径 `/` | 兜底转发到管理面板 | 同面板 |

**数据卷**（外部固定命名，升级/重跑不删除）：

| 卷 | 用途 |
| --- | --- |
| `magpie-gw-data` | magpie `/data`：状态、插件、caller-keys、供应商配置（全部持久化） |
| `magpie-gw-config` | 栈内共享配置（帮助页产物等） |
| `ts-state` 卷（卷名随 compose 派生，`<待 contract 对齐>`） | Tailscale 节点状态（网关容器 tailscaled） |
| `caddy-data` / `caddy-config` | Caddy 证书与配置 |

**前置依赖**：Docker（含 compose 插件）；宿主入口端口未被占用；（可选）备份快照仓网络可达 + 读取 Token；`DEPLOY_ENABLE_TAILSCALE=1` 时还需 Tailscale 控制面可达 + auth key（问卷第 9 项）。恢复数据时建议磁盘余量 ≥ 20GB（还原门槛 `MAGPIE_RESTORE_MIN_DISK_GB` 默认值）。

---

## 2 一键部署（交互问卷）

前置：宿主机已装 Docker，且当前用户可操作 docker.sock。

```bash
docker run -it --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  ghcr.io/<org>/magpie-gw:kit
```

安装器逐项问卷（共 9 项：本方案 7 项 ＋ 网关 Tailscale 能力 2 项；全部有默认值，回车即采用默认）：

| # | 问卷项 | 默认 | 讲解 |
| --- | --- | --- | --- |
| 1 | `DEPLOY_DIR` | `~/magpie-gw` | 部署目录：compose 渲染产物与 `.env`（含凭证）落在这里。换目录=换一套栈的位置 |
| 2 | `DEPLOY_GW_PORT` | `8443` | 宿主 HTTPS 入口端口。被占用就换一个（如 9443），部署后用新端口访问 |
| 3 | `DEPLOY_MAGPIE_WEB_KEY` | 自动生成 | 面板登录 Key。浏览器访问 `/magpie/?k=<此值>` 即登录；它就是面板的"密码"，勿外泄 |
| 4 | `DEPLOY_GATEWAY_KEY` | 自动生成 | 网关 usage Key（Bearer）。发给 DSH 等调用方调用 `/v1/*`、`/mcp/*` 用（v22 契约改名，原 `DEPLOY_MAGPIE_GW_USAGE_KEY`） |
| 5 | `DEPLOY_HELP_PASSWORD` | 自动生成 | `/help` 帮助页密码（账号固定 `help`）。安装器负责生成 bcrypt 哈希写入栈内，你只需记住明文 |
| 6 | `DEPLOY_BACKUP_REPO` | 空（可选） | 备份快照仓 URL（如 `github.com/<org>/backup`）。填了则部署时拉取该主机最新快照作为配置源；留空则全新生成一套凭证 |
| 7 | `DEPLOY_IMAGE_TAG` | `latest` | magpie 运行镜像 tag。生产建议 `stable`（每日发布链的最新稳定版） |
| 8 | `DEPLOY_ENABLE_TAILSCALE` | `1` | 网关 Tailscale 能力开关：`1`＝网关容器 tailscaled 入 tailnet（TS 侧链路）；`0`＝纯 LAN 代理，问卷跳过第 9 项 |
| 9 | `DEPLOY_TS_AUTHKEY` | 无（TS=1 必填，secret 不回显） | Tailscale auth key（login.tailscale.com → Settings → Keys 生成）；缺失时安装器拒绝继续 |

部署流程：渲染 compose 与 env → 拉取镜像并启动容器栈 → **末尾自动执行自检**（六模式 18 项，见第 4 章）→ 输出凭证摘要。

> **凭证摘要只打印一次**（web_key / 网关 Key / help 密码），请当场抄存；明细随后可从 `<DEPLOY_DIR>/.env` 查看（勿入库、勿外传）。

---

## 3 非交互部署

问卷全部支持同名环境变量覆盖；stdin 非交互（无 TTY）时安装器直接按「环境变量 + 默认值」部署，不再提问。

| 环境变量 | 默认值 | 说明 |
| --- | --- | --- |
| `DEPLOY_DIR` | `~/magpie-gw` | 部署目录 |
| `DEPLOY_GW_PORT` | `8443` | 宿主 HTTPS 入口端口 |
| `DEPLOY_MAGPIE_WEB_KEY` | 自动生成 | 面板登录 Key |
| `DEPLOY_GATEWAY_KEY` | 自动生成 | 网关 usage Key（Bearer）（v22 契约改名，原 `DEPLOY_MAGPIE_GW_USAGE_KEY`） |
| `DEPLOY_HELP_PASSWORD` | 自动生成 | `/help` 帮助页密码（账号 `help`） |
| `DEPLOY_BACKUP_REPO` | 空（可选） | 备份快照仓 URL；私有仓需同时传入读取 Token（如 `-e GH_TOKEN=...`） |
| `DEPLOY_IMAGE_TAG` | `latest` | magpie 运行镜像 tag |
| `DEPLOY_ENABLE_TAILSCALE` | `1` | 网关 Tailscale 能力开关 |
| `DEPLOY_TS_AUTHKEY` | 无（TS=1 必填） | Tailscale auth key |

覆盖优先级：环境变量 > 问卷默认值。

示例（CI/脚本中固定凭证部署）：

```bash
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -e DEPLOY_DIR=/opt/magpie-gw \
  -e DEPLOY_GW_PORT=8443 \
  -e DEPLOY_MAGPIE_WEB_KEY='<web_key>' \
  -e DEPLOY_GATEWAY_KEY='<usage-key>' \
  -e DEPLOY_HELP_PASSWORD='<help-密码>' \
  -e DEPLOY_IMAGE_TAG=stable \
  -e DEPLOY_ENABLE_TAILSCALE=1 \
  -e DEPLOY_TS_AUTHKEY='<你的authkey>' \
  ghcr.io/<org>/magpie-gw:kit
```

---

## 4 部署后验证

安装器部署完成后**自动运行自检**（六模式 18 项），预期结尾汇总：

```
== 汇总: PASS=18 FAIL=0
```

六模式与预期：

| 模式 | 项数 | 预期 |
| --- | --- | --- |
| `reach` | 12 | 面板/网关/帮助三地址 × 四路径（`/`、`/v1/models`、`/mcp/magpie/hub`、`/help/`）全部可达（2xx/3xx/401/403 均算通） |
| `panel` | 1 | 面板服务在线：`?k=<web_key>` 返回 303，经 Caddy 链路 <500（页面渲染归浏览器验收） |
| `gateway` | 1 | `GET /v1/models` 返回 200 且 JSON 含 `"data"`/`"id"` |
| `model` | 1 | `POST /v1/chat/completions` 真实调用模型返回 200 且含 `"choices"`/`"content"`（429=免费额度用尽，标记 LIMIT，不算失败） |
| `mcp` | 1 | MCP `initialize` 握手返回 200 且含 `"capabilities"` |
| `help` | 2 | `/help` 无凭据 401 + 带凭据 200 且含「常用直达」 |

退出码 0=全绿；FAIL≠0 时退出码 1，按第 7 章排查。

手工抽查（可选，浏览器之外快速确认三条主链路）：

```bash
# ① 面板登录：应返回 303（浏览器打开后会置 cookie 免密进入）
curl -sk -o /dev/null -w '%{http_code}\n' \
  'https://<宿主IP>:8443/magpie/?k=<web_key>'

# ② 网关：应返回 200，JSON 含 "data"
curl -sk 'https://<宿主IP>:8443/v1/models' \
  -H 'Authorization: Bearer <usage-key>'

# ③ 帮助页密码门（双向）：无凭据 401，带凭据 200
curl -sk -o /dev/null -w '%{http_code}\n' 'https://<宿主IP>:8443/help'
curl -sk -u help:'<help-密码>' 'https://<宿主IP>:8443/help' | grep 常用直达
```

如需复查自检：重跑安装器选 `[U]` 升级模式，末尾会再次执行自检。

---

## 5 日常使用

**面板登录**：浏览器打开 `https://<宿主IP>:8443/magpie/?k=<web_key>`，服务器 303 置 cookie 后免输进入；之后直接访问 `/magpie/` 即可（cookie 有效期内）。web_key 即面板密码，泄露后应重跑安装器更换。MCP 服务在面板内录入后经 `https://<宿主IP>:8443/mcp/magpie/hub` 统一暴露。

**网关调用**（OpenAI 兼容）：

```bash
curl -sk 'https://<宿主IP>:8443/v1/chat/completions' \
  -H 'Authorization: Bearer <usage-key>' \
  -H 'Content-Type: application/json' \
  -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"ping"}]}'
```

- baseURL = `https://<宿主IP>:8443/v1`，API Key = 网关 usage Key。
- 发放给调用方（如远端 DSH）：把 usage Key 作为该调用方的 API Key 环境变量值（同值引用，勿明文入库）。
- 模型清单：`GET /v1/models`；命名规范 `our-free-model/<原模型id>`；免费模型返回 429 表示当日额度用尽，换模型或次日再试（清单见方案总览附录 C）。
- MCP 调用走 `/mcp/*`，凭证同网关 Key。

**帮助页维护**：`/help` 内容（常用直达、服务清单、curl 示例、自检速查）由安装器按当前配置自动生成；配置变化（端口/凭证/模型）后重跑安装器升级模式即可刷新。更换帮助页密码 = 重跑安装器时给 `DEPLOY_HELP_PASSWORD` 新值。

**容器内 pi CLI**（可选）：`docker exec magpie-gw pi -p --provider magpie "<提问>"`。

---

## 6 升级与回滚

**升级流**：重复运行第 2 章的同一条 `docker run` 命令，安装器检测到既有部署后给出菜单：

```
检测到既有部署
[U] 升级  [R] 重置  [V] 查看
```

- `[U]` 升级：拉新镜像、重组容器栈；数据卷与既有配置不动；末尾自动自检并输出变更摘要。日常升级、换端口、换凭证、刷新帮助页都走这条。
- `[R]` 重置：按问卷重新生成部署（凭证将全部更换，需重新下发给调用方）。
- `[V]` 查看：查看当前部署配置与凭证摘要。

**magpie 镜像更新**：`DEPLOY_IMAGE_TAG` 控制。`latest` 跟随最新构建；`stable` 为每日发布链的最新稳定版（版本号 tag 不可变，可回指）。升级到指定版本：以 `-e DEPLOY_IMAGE_TAG=stable` 重跑安装器即可。

**数据持久化**：业务数据全部落在 `magpie-gw-data`（容器内 `/data`：状态、插件、caller-keys、供应商配置）。升级/回滚只动镜像与 env，不删卷；镜像内已烘焙属主（1000:1000），升级后权限自洽。

**回滚**：安装器每次部署都会落一份快照（`installer-snapshots/<时间戳>/`，含镜像 digest 与 env 哈希）。回滚：

```bash
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  ghcr.io/<org>/magpie-gw:kit --rollback
```

回滚恢复上一个快照的镜像与配置；数据卷内容不受影响。

---

## 7 故障排查

先跑一轮自检（重跑安装器选 `[U]`，看汇总行），再按下表定位：

| 症状 | 多半是 | 处置 |
| --- | --- | --- |
| API 返回 401 | Key 错/未带：三类入口三种凭证——`/v1/*`、`/mcp/*` 用 Bearer 网关 Key；`/magpie/?k=` 用 web_key；`/help` 用 `help` + 密码 | 核对调用方用的是哪类入口的哪个凭证；凭证变更后必须重跑安装器使新 env 生效 |
| 面板 200 但空白页 | Host 头问题：面板按 Host 头判定访问基址，前置链路改写了 Host 就会渲染空白、`?k=` 也不落 303 | 直连 `https://<宿主IP>:8443` 验证；不要再叠一层会改写 Host 的反代。详见 docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md |
| 自检 000 / 网关 502（上游不可达） | `magpie-gw` 容器未起来或不健康 | `docker ps` 看容器是否 healthy（目标态两容器 / 现役三容器）；`docker logs magpie-gw` 看启动日志；`/v1/models` 清单为空多为内置模型服务未自启（陈旧 `service.lock` 信号），`docker restart magpie-gw` 后重试 |
| 填了备份仓但部署报拉取失败 | 快照仓不可达/无匹配快照/Token 失效 | 安装器会打印候选快照清单与 [FATAL] 原因；检查 `GH_TOKEN`（优先级 GH_TOKEN > GITHUB_TOKEN > 配置内 token）、网络与仓权限；应急可改 `--file` 本地配置或留空备份仓全新生成 |

更多案例见 docs/问题/：

- `docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md`（入口/回源错配）
- `docs/问题/20261209-skel-settings种子链与e2e-B11闭环-R38C.md`（种子链路）
- `docs/问题/20261209-v65九项整改与crash-loop根因-magpie统一身份.md`（crash-loop 根因）
- `docs/问题/troubleshooting-异常处理手册.md`（通用异常处理）

---

## 修订历史

| 日期 | 版本 | 说明 |
| --- | --- | --- |
| 2026-12-15 | v2.1 | 网关化决议修订（v22-GW）：架构章改两容器目标态（网关容器复用 devbox-gw 镜像：tailscaled〔可选〕＋Caddy＋代理生成器 ＋ magpie 应用容器）；现役三容器（magpie-gw / magpie-gw-caddy / magpie-gw-ts）标注旧形态、收敛切换待实施验收；问卷契约 7→9 项（+DEPLOY_ENABLE_TAILSCALE / DEPLOY_TS_AUTHKEY；DEPLOY_MAGPIE_GW_USAGE_KEY 契约改名 DEPLOY_GATEWAY_KEY）；help 页/面板/hub 各节 :8443/:3425 端口与路由事实不变 |
| 2026-12-15 | v2.0 | 按 docs/规范/24-使用手册编写规范.md 重写为刀口版七章；DEPLOY_* 口径与 v22 安装器 questions.yaml 逐字对齐 |
