# mcp-gw 使用手册（刀口版 · 一键部署与运维）

> ⚠ v22-draft（网关化目标态，待阶段三实施验收）

| 条目 | 内容 |
|---|---|
| 文档编号 | `docs/使用手册/mcp-gw-使用手册.md` |
| 版本 | v2.2（v24 三步问卷/svc 对齐，基于 v2.1 网关化决议修订版） |
| 日期 | 2026-12-16 |
| 状态 | 生效——手册先行：本手册即 mcp-gw kit 一键部署的验收标准（docs/规范/24 §1） |
| 编制 | zeek.zhao |
| 读者假设 | from-zero 新运维：手上只有部署产物（kit 镜像 + 运行镜像），拿不到代码仓库，按章节顺序照做即可完成部署、验证与日常运维 |
| 取证基线 | `origin/main` @ `3c752d9`（2026-12-15） |
| 大纲依据 | `docs/规范/24-使用手册编写规范.md` 七章；架构与配置契约见 `docs/方案/mcp-gw-01-方案.md`（内部实现不进本手册） |

> **正文约定**
> 1. 全部命令可在目标宿主机原样粘贴执行；占位符一律 `<尖括号>` 并在紧邻处说明取值来源。
> 2. **凭证一律占位符**：手册中出现的站点凭证与 Token 全部以 `<...>` 书写；真实值只允许存在于宿主部署目录（`~/mcp-gw`）配置内，禁止入库、禁止写进日志。
> 3. 部署问项口径以 installer 实装为准（v24 三步问卷，见 2.2；静态问项 3 项 + 三步动态问项，逐项可被同名 `DEPLOY_*` 环境变量覆盖）：问卷输入与环境变量为同一契约的两条通道。
> 4. 213 宿主现役口径：宿主发布端口实测 **8888**，与 v24 问卷契约默认一致（`DEPLOY_LISTEN_PORT=8888`，compose `${DEPLOY_LISTEN_PORT}:8888` 直映容器 8888，见 `docs/方案/mcp-gw-01-方案.md` §6），四站 + `/healthz` 正常，端口无契约/现役差异。`/healthz` 返回 `{"status":"ok"}`、管理页属 kit 代交付行为，与 3c752d9 仓内渲染器现输出（plain `ok`、无管理页）存在差异，以现役口径为准，已销账为归属口径：差异属 kit 镜像层、非安装器渲染层——安装器对 compose 模板原样渲染，不改写 healthz/管理页行为；现场以现役口径实测为准。

---

## 1 你将得到什么

### 1.1 一句话定位

mcp-gw 是**四站 MCP 统一网关**：单个容器承载 Gerrit / Atlassian / GitHub / Jenkins 四站 MCP server（每实例一个 supergateway，stdio→streamableHttp 桥），由 Caddy 对外暴露**唯一端口**（默认 8443，https 自签）。部署形态是「配置唯一输入」：运行镜像内置全部代码与工具，行为完全由一份网关配置（由上游清单渲染）决定，容器重建即按配置全量重初始化。

### 1.2 服务与端口清单

| 对象 | 形态 | 说明 |
|---|---|---|
| `mcp-gw` 容器 | 常驻单容器（Caddy + supervisord + N 个实例 supergateway） | 容器名固定 `mcp-gw` |
| 宿主发布端口 | **8888**（`DEPLOY_LISTEN_PORT` 契约默认值，213 现役一致），https 自签 | 唯一对外暴露面 |
| 容器内监听 | Caddy 8888（宿主 `${DEPLOY_LISTEN_PORT}` 直映）；上游实例端口自 9101 跨类型递增（方案 §6.3） | 实例端口仅容器内回环监听，无宿主映射（最小暴露面） |
| 数据卷 | **无命名卷** | 网关配置单文件只读挂载 `/run/config/mcp-gw.yaml`；数据面在备份仓快照 |
| 落位目录 | `~/mcp-gw`（`DEPLOY_DIR` 默认值） | compose 编排、.env、网关配置、services.yaml、selftest/results.json、部署快照均在此 |
| 管理页 | `https://<宿主IP>:<DEPLOY_LISTEN_PORT>/`（安装摘要按问卷答案打印实际地址） | kit 代交付行为，鉴权口径以现役镜像为准 |
| 健康自检 | `/healthz` → `{"status":"ok"}`（200） | compose healthcheck 同源探测 |

四站内置推荐集（默认上游清单形态）：

| 站点 | 默认路由（streamableHttp） | 服务端版本锁 |
|---|---|---|
| gerrit | `/mcp/gerrit` | gerrit-mcp-server 1.0.8（依赖 mcp 1.30.0） |
| atlassian | `/mcp/atlassian` | mcp-atlassian 0.23.1（0.x 升级需重新验证） |
| github | `/mcp/github` | github-mcp-server v2.1.0（官方二进制，构建期 SHA256 校验） |
| jenkins | `/mcp/jenkins-site-a` | jenkins-mcp-server 1.0.3 |

### 1.3 上游 MCP 清单形态

上游清单是你告诉网关「接哪些上游站点、用什么凭证」的唯一输入。问卷项 `DEPLOY_UPSTREAMS` 接受**清单文件或内联文本**；不给则用**内置推荐集**（上表四站各一实例，凭证为占位符）。清单最终渲染为网关配置 `mcp-gw.yaml`（schema 3.0），核心形态：

```yaml
config:
  listen: 8888                     # 容器内监听（宿主发布端口 = DEPLOY_MCP_PORT）
  scheme: https                    # tls internal 自签
  backup: { repo: "zeek-zhao/backup", dir: mcp-gw, prefix: MCPGW }   # 备份仓三元组
  services:
    gerrit:
      instances:
        - id: main
          base_url: "https://<gerrit 站点>"
          username: "<用户名>"
          http_password: "<HTTP 密码，非登录密码>"
          endpoint: { port: 9101, route: /mcp/gerrit, transport: streamable-http }
    # atlassian / github / jenkins 同构：凭证字段 + endpoint{port,route,transport} + tests[]
```

校验器强制（渲染前唯一门禁）：`endpoint.port` 与 `endpoint.route` 全局唯一；实例端口自 9101 递增；`transport` 白名单（streamable-http/sse/ws/stdio）；**值以 `<` 开头即 FAIL**——占位符必须替换为真实值后才能过门禁。清单文件即方案 deploy 目录的 `upstreams.yaml`：安装器对方案模板原样落位渲染，容器内挂载路径维持 `/kit/upstreams.yaml`（compose 模板既有约定，安装器不改写）。

### 1.4 宿主依赖与资源

| 项 | 要求 |
|---|---|
| Docker + docker compose v2 | 必须（kit 安装器经 docker.sock 在宿主落位并拉起 compose 栈） |
| `/var/run/docker.sock` | 必须可挂载（一键部署形态） |
| 端口 | 8443（或自定义 `DEPLOY_MCP_PORT`）在目标宿主未被占用 |
| 出网 | 拉取 ghcr.io 镜像；容器需可达四站站点；备份仓快照链需可达 GitHub（可选功能） |
| 内存/磁盘 | 无实测门槛登记：单容器常驻（Caddy + 四站实例 + supervisord），磁盘占用以 ghcr.io 镜像体积 + 日志为准（销账：安装器不设资源门槛问卷项与校验；实测回填由运维章负责） |

## 2 一键部署（交互问卷）

### 2.1 命令

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  ghcr.io/zeek-zhao/mcp-gw:kit
```

安装器在 kit 容器内运行，经挂载的 docker.sock 在**宿主**落位 `DEPLOY_DIR` 并拉起 mcp-gw 栈；结束后 kit 容器即焚（`--rm`），落位物全部留在宿主。

### 2.2 问卷逐项讲解（v24 三步问卷）

问卷 = 静态问项 3 项 + **三步动态问项**（服务类型 → 实例数 → 端口与凭证）；每项同时接受同名环境变量 `DEPLOY_*` 覆盖（见第 3 章），交互与非交互是同一契约的两条通道。静态问项（全部有默认值，逐项回车即按默认完成）：

| # | 参数名 | 默认值 | 含义与修改方式 |
|---|---|---|---|
| 1 | `DEPLOY_DIR` | `~/mcp-gw` | 部署落位根目录：compose 编排、.env、网关配置、services.yaml、selftest 结果、部署快照都在此。改法：问卷输入新路径（支持 `~`） |
| 2 | `DEPLOY_LISTEN_PORT` | `8888` | 整机唯一对外端口，https 自签。改法：输入空闲端口；改后全部访问 URL 同步换端口 |
| 3 | `DEPLOY_IMAGE_TAG` | `final` | 运行镜像 `ghcr.io/zeek-zhao/mcp-gw:<tag>`。升级/回滚即改此项重跑安装器 |

三步动态问项（契约细节见方案 §6；步骤①②给缺省、步骤③端口自动递增，唯凭证必填）：

| 步骤 | 问什么 | 默认 | 说明 |
|---|---|---|---|
| ① | 启用服务类型（逗号分隔多选） | `gerrit,atlassian,github,jenkins` 全选 | 可只选子集；输出按声明序归一 |
| ② | 每选中类型的实例数 | `1` | 上限 4；逐类型作答 |
| ③ | 每实例端口 + 凭证 | 端口 9101 起跨类型连续递增；**凭证必填无默认** | 端口/路由全局唯一；凭证字段表见 5.1；`<...>` 占位符会被生成器拒绝 |

示例：默认全选各 1 实例 → gerrit/atlassian/github/jenkins 端点分别为 9101/9102/9103/9104；选 gerrit+github 各 2 实例 → gerrit=9101/9102、github=9103/9104（路由 `/mcp/gerrit`、`/mcp/gerrit-2`、`/mcp/github`、`/mcp/github-2`）。

### 2.3 安装流程（安装器代劳的动作）

问卷收口 → 落位 `DEPLOY_DIR`（.env(0600) + compose 编排 + 网关配置 config.yaml(0600，gen-config.py 按三步问卷渲染)）→ **services.yaml 派生**（gen-services.py 生成服务清单，svc/自检的事实源）+ **svc 框架落位**（`bin/svc` 入口 + `bin/svc.d/` 插件）→ `docker pull` 运行镜像 → compose 拉起 → 容器健康轮询 → verify 全量探测 → **首轮部署自检**（结果写 `<部署目录>/selftest/results.json`，失败仅显著告警不阻断，见 4.7）→ 打印访问清单（端口 / 管理页链接 / 各站点端点与实例）。**verify 全量探测存在 FAIL 时安装器判部署未通过（非零退出），不要带病交付；首轮部署自检失败仅显著告警不阻断（见 4.7）。**

### 2.4 重复运行（幂等控制）

检测到既有部署时安装器给出选择：**[U] 升级**（拉新镜像重组栈，配置与落位目录不动）/ **[R] 重置** / **[V] 查看**（部署概览 + `.env` 凭证打码 + 快照列表）/ **[Q] 退出**——交互单键选择，无回车默认项。非交互（无 TTY）检测到既有部署时直接报错退出，需显式 `--upgrade` / `--reset` / `--rollback` / `--view` 参数。

## 3 非交互部署（DEPLOY_* 环境变量）

无 TTY 或脚本化场景：预先给齐 `DEPLOY_*` 即跳过问卷，未给的项按默认值（答案落 `DEPLOY_DIR`/.env）。静态问项 3 项：

| 参数名 | 默认值 | 含义 | 示例 |
|---|---|---|---|
| `DEPLOY_DIR` | `~/mcp-gw` | 部署落位根目录 | `-e DEPLOY_DIR=~/mcp-gw` |
| `DEPLOY_LISTEN_PORT` | `8888` | 整机唯一对外端口（https 自签） | `-e DEPLOY_LISTEN_PORT=8888` |
| `DEPLOY_IMAGE_TAG` | `final` | 运行镜像 tag | `-e DEPLOY_IMAGE_TAG=final` |

三步动态问项变量（与问卷同契约；凭证变量名形如 `DEPLOY_MCPGW_<TYPE>_<字段后缀>_<N>`，字段后缀表见 5.1）：

| 参数名 | 默认值 | 含义 |
|---|---|---|
| `DEPLOY_MCPGW_TYPES` | `gerrit,atlassian,github,jenkins` | 步骤①：启用服务类型（逗号分隔，按声明序归一） |
| `DEPLOY_MCPGW_INST_<TYPE>` | `1` | 步骤②：该类型实例数（1..4） |
| `DEPLOY_MCPGW_PORT_<TYPE>_<N>` | 9101 起自动递增 | 步骤③：实例端口（一般不注入，让引擎按 9101 跨类型连续递增） |
| `DEPLOY_MCPGW_<TYPE>_<字段后缀>_<N>` | 无（必填） | 步骤③：实例凭证，如 `DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1`、`DEPLOY_MCPGW_GITHUB_PAT_2` |

### 3.1 文件清单（推荐：凭证不进命令行）

凭证多时建议写 env 文件再 `--env-file` 注入 kit 容器（文件 600 权限，不入库）：

```bash
# ~/mcp-gw-e2e.env（600）——示例：gerrit + github 各 1 实例
DEPLOY_DIR=~/mcp-gw
DEPLOY_LISTEN_PORT=8888
DEPLOY_MCPGW_TYPES=gerrit,github
DEPLOY_MCPGW_GERRIT_BASE_URL_1=https://<gerrit站点>
DEPLOY_MCPGW_GERRIT_USERNAME_1=<账号>
DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1=<HTTP密码>
DEPLOY_MCPGW_GITHUB_BASE_URL_1=https://github.com
DEPLOY_MCPGW_GITHUB_PAT_1=<github_pat>

docker run --rm --env-file ~/mcp-gw-e2e.env \
  -v /var/run/docker.sock:/var/run/docker.sock \
  ghcr.io/zeek-zhao/mcp-gw:kit
```

### 3.2 内联注入

单条命令内联（凭证会进 shell 历史，注意清理）：

```bash
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -e DEPLOY_DIR=~/mcp-gw \
  -e DEPLOY_MCPGW_TYPES=gerrit,github \
  -e DEPLOY_MCPGW_GERRIT_BASE_URL_1=<gerrit站点URL> \
  -e DEPLOY_MCPGW_GERRIT_USERNAME_1=<账号> \
  -e DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1=<HTTP密码> \
  -e DEPLOY_MCPGW_GITHUB_BASE_URL_1=https://github.com \
  -e DEPLOY_MCPGW_GITHUB_PAT_1=<github_pat> \
  ghcr.io/zeek-zhao/mcp-gw:kit
```

## 4 部署后验证

逐步执行，每步给出预期输出；任一步不符即部署未通过。

### 4.1 容器健康

```bash
docker ps --filter name=mcp-gw
docker inspect mcp-gw --format '{{.State.Health.Status}}'
```

预期：第一行 `STATUS` 列含 `Up … (healthy)`；第二行输出 `healthy`。

### 4.2 网关自检 /healthz

```bash
curl -sk https://127.0.0.1:8443/healthz
```

预期输出：`{"status":"ok"}`（HTTP 200）。反证：`curl -sk https://127.0.0.1:8443/whatever` 返回 404（未配置路径；响应文案以渲染 Caddyfile 为准）。

### 4.3 管理页

```bash
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8443/
```

预期输出：`200`。浏览器打开 `https://<宿主IP>:8443/` 应出现 Token 登录门，输入 `DEPLOY_MCP_ADMIN_TOKEN`（安装结束摘要打印）后进入。（销账：管理页路径=网关根路径，安装摘要打印实际地址与 Token；未带 Token 的响应形态属 kit 镜像交付行为，不属安装器渲染层）

### 4.4 上游连通探测（语义级，可随时重跑）

```bash
docker exec mcp-gw verify /run/config/mcp-gw.yaml
```

预期输出形态：

- 首行 `[PASS] gateway/healthz —— status=200`（内置自检）；
- 每条配置探针一行 `[PASS] <service>/<id>.tests[i]`——`mcp initialize` 探针会显示 `serverInfo=…`（**防假绿**：initialize 响应含 error 即判 FAIL）；
- 末行 `[verify] 汇总：PASS=N FAIL=0` 与 `[verify] 结果：全部通过`；任一 FAIL 列出失败项且退出码 1。

### 4.5 端点路由抽查（可选）

```bash
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8443/mcp/gerrit
```

预期：**非 404**（路由已挂载；协议级连通以 4.4 verify 为准）。

### 4.6 「bats 35 ok」口径

方案仓离线质量基线：`bash tests/run-tests.sh` ＝ python 语法编译 + bats 5 文件共 **35 用例**全绿，即为「35 ok」；登记于 `docs/方案/mcp-gw-03-验证记录.md` V12（2026-12-15，213 宿主，35/35 绿）。该口径属发版质量基线（随镜像版本走；`tests/tools-path.bats` 为独立回归文件，不计入 35）；宿主部署侧验证以 4.1～4.5 为准，读者无需自行重跑。

### 4.7 部署自检结果（v24 selftest）

- **首轮自检**：安装完成时自动跑两级自检（L1 容器内直探 / L2 经网关），结果写 `~/mcp-gw/selftest/results.json`（JSON 原文，含逐用例 pass/fail 与 summary）；首轮失败仅显著告警不阻断部署完成态，失败明细先看该文件。
- **复跑**：`cd ~/mcp-gw && bin/svc mcpgw test`（全量）或 `--level L1`（单级）；svc 框架见 5.6。
- **语义探针**：svc.d 插件对每实例路由发 JSON-RPC initialize（HTTP 200 + JSON/SSE 响应判过），比 L1 端口探针更贴近真实可用性。
- **/selftest 状态页说明**：状态页（浏览器 `https://<host>:<WEB_PORT>/selftest`，30s 自动刷新读 results.json）属 devbox-gw 方案形态（网关反代 + selftest/index.html 落位，见 devbox-gw-01-方案.md §9）；mcp-gw 独立部署形态以 `selftest/results.json` + `bin/svc mcpgw test` 终端口径为准。

## 5 日常使用

### 5.1 各站点 MCP 接入端点与凭证

| 站点 | 端点（streamableHttp） |
|---|---|
| gerrit | `https://<宿主IP>:8443/mcp/gerrit` |
| atlassian | `https://<宿主IP>:8443/mcp/atlassian` |
| github | `https://<宿主IP>:8443/mcp/github` |
| jenkins | `https://<宿主IP>:8443/mcp/jenkins-site-a` |

- 端点以部署清单 `endpoint.route` 为准；多实例命名 `/mcp/<svc>-<id>`。https 自签：客户端需跳过证书校验或信任内部 CA。
- 凭证字段（一律占位符书写；真实值只存宿主 `DEPLOY_DIR` 配置内，不入库）：

| 站点 | 凭证字段 |
|---|---|
| gerrit | `base_url` / `username` / `http_password`（HTTP 密码，非登录密码） |
| atlassian | `jira_base_url` / `confluence_base_url` / `email` / `pat`（API token） |
| github | `base_url` / `pat` |
| jenkins | `base_url` / `username` / `api_token` |

- 边界备案：网关路由层无鉴权，属局域网边界内取舍；公网化前置条件 = 补网关门禁 + 重大变更评审。

### 5.2 管理页操作

浏览器打开 `https://<宿主IP>:8443/`，用 `DEPLOY_MCP_ADMIN_TOKEN` 登录。Token 轮换：改 `~/mcp-gw` 内 .env 的 `DEPLOY_MCP_ADMIN_TOKEN` 后重建容器（`docker compose up -d --force-recreate`）生效。管理页可观测项（实例状态 / 探针结果 / 日志入口）属 kit 镜像交付行为；安装器只负责渲染与摘要（销账：不属安装器范围）。

### 5.3 一次性命令模式（调试通道）

`docker run --rm ghcr.io/zeek-zhao/mcp-gw:<tag> <命令…>` **带参数时直接执行该命令、跳过初始化**：

```bash
docker run --rm ghcr.io/zeek-zhao/mcp-gw:latest \
  python3 /opt/mcp-gw/tools/runtime/render-config.py /opt/mcp-gw/config/mcp-gw.example.yaml /tmp/render
docker run --rm ghcr.io/zeek-zhao/mcp-gw:latest \
  python3 /opt/mcp-gw/tools/runtime/verify.py --help
```

区分：`docker exec` 进**在役容器**不经过入口脚本，PATH 内命令直呼（如 `verify`）；一次性命令模式只作用于 `docker run` 传参场景。

### 5.4 站点/实例变更

修改 `~/mcp-gw` 内上游清单/网关配置（或重跑安装器重新作答）→ 重跑安装器选 **[U] 升级**（按新配置重渲染并重建容器）；亦可直接 `cd ~/mcp-gw && docker compose up -d --force-recreate`。新增实例 = 对应 `services.<svc>.instances[]` 追加条目（port/route 全局唯一，端口自 9101 递增）。配置不变则行为不变。

### 5.5 备份回写与拉回（快照链）

备份仓三元组默认 `zeek-zhao/backup` · 目录 `mcp-gw` · 前缀 `MCPGW`，分支显式 `main`；快照名 `MCPGW-<主机短名>-<YYYYMMDD-HHMM>.yaml`。compose 仅透传 `MCP_GW_MODE`/`BACKUP_REPO` 两个 env，备份仓 token 必须 `-e` 显式传入：

```bash
# 推快照（validate 未过拒绝推送）
docker exec -e GH_TOKEN=<备份仓token> mcp-gw \
  bash /opt/mcp-gw/tools/ops/make-backup.sh /run/config/mcp-gw.yaml

# 拉最新快照到容器内 deploy/（--host <主机短名> 可过滤前缀）
docker exec -e GH_TOKEN=<备份仓token> mcp-gw \
  bash /opt/mcp-gw/tools/ops/fetch-config.sh --out /opt/mcp-gw/deploy/config-from-backup.yaml

# 取回宿主
docker cp mcp-gw:/opt/mcp-gw/deploy/config-from-backup.yaml ~/mcp-gw/config-from-backup.yaml
```

token 通道：`GH_TOKEN` env > token 文件（`BK_TOKEN_FILE`/`MCP_GW_TOKEN_FILE`，文件建议 600）。拉回后必须过校验（4.4 verify）再使用。

### 5.6 svc 统一服务管理（bin/svc，v24）

安装器已在部署目录落位统一服务管理入口（v24 共用框架，决议 D）：`bin/svc`（+ `bin/lib.sh`、`bin/selftest-lib.sh`、`bin/svc.d/` 插件）。服务清单 `~/mcp-gw/services.yaml` 为安装器派生（gen-services.py），**勿手改**；本方案服务名 `mcpgw`（映射 compose 服务 mcp-gw，容器固定名 mcp-gw）。

常用动作（均在部署目录内执行）：

```bash
cd ~/mcp-gw
bin/svc mcpgw status              # 容器健康 + config.yaml 在位检查
bin/svc mcpgw test                # 全量自检（自检引擎 + mcpgw 插件逐实例语义探针）
bin/svc mcpgw test --level L1     # 单级：容器内直探
bin/svc mcpgw logs --tail 200     # 回看最近 200 行（默认 -f 跟随，--no-follow 不跟随）
bin/svc help mcpgw                # 实例清单（逐实例端口/路由）+ 插件正文
bin/svc mcpgw undeploy --yes      # 危险动作免交互确认
```

- 动作矩阵：deploy / undeploy（需 `--yes`）/ status / test / logs / help；`svc all` 时栈级动作整栈一次、status/test 逐服务汇总。
- 退出码：0 成功 / 1 动作失败 / 2 用法或未知服务 / 3 占位动作未接线。
- **升级与回滚**：`svc upgrade` / `svc rollback` 当前为占位动作（rc=3）——升级回滚仍按第 7 章重跑安装器；svc upgrade（SV-4）接线后的深度联动以该批次交付为准。
- 插件差异：本方案插件 `svc.d/mcpgw.sh` 覆盖 status（config.yaml 在位检查）/ test（默认自检 + 逐实例 JSON-RPC initialize 语义探针）/ help（实例清单渲染，config.yaml 缺失时提示先重跑安装器）。

## 6 在 DSH/Magpie 中使用 MCP 服务（hub 方式）

四站端点起来之后，消费端（DSH、Magpie）怎么接？推荐路径是 **Magpie hub 聚合**：各端点注册进 hub，DSH 只配置 hub 一个入口，hub 内全部 MCP 服务对 DSH 直接可见；直连方式仅作临时调试。

### 6.1 服务端：一份清单集中定义（网关侧）

全部站点与实例由**一份网关配置集中定义**：`DEPLOY_DIR` 内上游清单渲染为 `mcp-gw.yaml`，站点/实例挂在 `config.services.<svc>.instances[]` 下（形态见 1.3）。新增站点或实例 = 改这份清单（`instances[]` 追加条目，`endpoint.port/route` 全局唯一、端口自 9101 递增）→ 按 5.4 重渲染并重建生效。网关侧一处改动，所有消费端即刻可用——**无需逐台机器手装 MCP server**，这是 hub 方式的第一半。

### 6.2 消费端推荐路径：端点注册进 Magpie hub

把 5.1 的端点注册进 **Magpie hub**（Magpie 的 MCP 聚合入口，面板入口见 magpie-gw 手册），两种方式任选其一：

- **UI 方式**：Magpie 面板 → MCP → 添加 MCP 服务，端点填 `https://<宿主IP>:8888/mcp/<svc>/<id>`（示例：`https://<宿主IP>:8888/mcp/gerrit`）。端口按现场实际发布端口填写（213 现役 8888；问卷契约默认 `DEPLOY_MCP_PORT=8443`，见正文约定 4）。https 自签证书：Magpie 侧需跳过证书校验或信任内部 CA。
- **配置文件方式**：在 Magpie 的 MCP 服务配置清单中登记同一端点后重载生效（配置项形态以现役 Magpie 版本为准）。

每注册一个端点，在 Magpie 内做一次连通验证（查看服务连接状态或 invoke 一次工具），再继续下一个。

**DSH 侧只配置 hub 一个入口**：`http://magpie:3425/mcp/magpie/hub/dsh`（栈内服务名直连，不经宿主端口）。hub 内注册的全部 MCP 服务对 DSH 直接可见；此后新增站点只需完成 6.1（网关清单）与 6.2（hub 注册）两侧动作，**DSH 侧不改任何配置**。现役 213 即此模式。

### 6.3 直连方式（不经 hub，临时调试用）

DSH 或 Magpie 也可在各自 MCP 配置中**直接填网关端点** `https://<宿主IP>:8888/mcp/<svc>/<id>`。绕过 hub、点对点，适合临时调试单个站点；生产消费一律走 6.2 hub 路径，避免端点分散登记后失管。

### 6.4 现状如实标注（注册差距）

现役 Magpie hub **当前仅注册 `calc` 一个 MCP 服务**；本网关四站端点（gerrit / atlassian / github / jenkins，路由以部署清单 `endpoint.route` 为准，如 `/mcp/gerrit`、`/mcp/github-site-a`、`/mcp/jenkins-site-a`）**尚未注册进 hub**。四端点注册无需改动本网关任何配置，按 6.1/6.2 步骤逐一执行即可；注册完成后本节差距随之销账。

## 7 升级与回滚

### 7.1 升级（重跑安装器）

重复运行第 2/3 章命令 → 检测到既有部署选 **[U] 升级**：拉新镜像（`DEPLOY_IMAGE_TAG=latest` 即最新）→ 重组栈 → verify → 输出变更摘要。落位目录/配置不动；本方案无数据卷，无数据迁移。版本锁提醒：mcp-atlassian 0.x 升级需重新验证。

### 7.2 镜像 tag/digest 回滚

把 `DEPLOY_IMAGE_TAG` 指回旧版重跑安装器（CI 每次 build 推 `final-<UTC 时间戳>` tag，可按时间定位产物）：

```bash
-e DEPLOY_IMAGE_TAG=final-20261213-0637
```

按 digest 固定：目标是拉取 `ghcr.io/zeek-zhao/mcp-gw@sha256:<digest>`。`DEPLOY_IMAGE_TAG` 按 tag 形态拼入 image 引用（`ghcr.io/…:${DEPLOY_IMAGE_TAG}`），**不**直接接受 digest 形态（销账实装口径）；不接受时改 `~/mcp-gw` 内 .env 镜像引用为 digest 形态后 `docker compose up -d` 同效。

### 7.3 --rollback（部署快照回滚）

安装器每次部署/升级保存部署快照（镜像 digest + 落位 hash）；`--rollback` 回退到上一快照：

```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  ghcr.io/zeek-zhao/mcp-gw:kit --rollback
```

实装口径：升级/重置前自动留存快照至 `<DEPLOY_DIR>/installer-snapshots/<时间戳>/`（内含 `digest`、`env.bak`[0600]、`env.hash`、`compose.yml`）；`--rollback` 取**最新一份**快照按 digest 固定重组栈并还原 `.env`（单级回退；多级回退可手动指定历史快照时间戳目录，自动多级轮转待后续版本）。

### 7.4 数据与配置保留语义 + 栈级还原

- 升级/回滚只重组**镜像与容器**；`DEPLOY_DIR`（配置、.env、部署快照）与备份仓快照链均保留。
- 运行镜像内置统一还原入口（docs/规范/15 §4 契约）：

```bash
docker exec mcp-gw bash /opt/mcp-gw/tools/ops/restore.sh [L1|L2|L3|L4] [--dry-run] [--yes]
```

| 等级 | 动作 |
|---|---|
| L1 | 重启服务容器（保留数据卷） |
| L2 | 原位重建（默认，保留数据卷） |
| L3 | 全栈重建（删除数据卷后重建，**破坏性**） |
| L4 | 从备份仓全新重建（**破坏性**） |

要点：`--dry-run` 只打印计划零变更；L3/L4 非交互必须 `--yes`（否则退出码 64）；还原前自动备份现配置；verify 未过自动回滚。诚实口径：restore.bats 11 用例离线全绿（V12，2026-12-15）；在役验收**待执行**，在役使用前建议先 `--dry-run` 预演。

## 8 故障排查

### 8.1 速查表

| 症状 | 根因 | 处置 |
|---|---|---|
| `/healthz` 连不上 / 非 200 | 容器未起 / 端口被占 / 配置缺失 | `docker logs mcp-gw --tail 100`；`ss -ltnp` 查 8443 占用（换 `DEPLOY_MCP_PORT`）；`FATAL 无可用配置` → 确认 DEPLOY_DIR 配置落位 |
| validate FAIL（占位符） | 内置推荐集凭证未替换 | 全部以 `<` 开头的值替换为真实值后重建 |
| validate FAIL（端口/路由冲突） | port/route 全局唯一被违反 | 多实例改端口（9101 递增）或改 route |
| 上游 401/403 | 凭证错误或未替换 | 替换真实凭证 → 重建 → verify |
| 上游 404 | 客户端 URL 与 route 不符 | 对照清单 `endpoint.route`；`docker exec mcp-gw cat /run/mcp-gw/rendered/caddy/Caddyfile` 查渲染路由 |
| verify FAIL：`-32603 MCP server process failed` | 实例进程未起 | `docker exec mcp-gw ls /var/log/mcp-gw/` 看 `mcp-<svc>-<id>.err.log` |
| 管理页打不开 / 401 | Token 不符或路径不对 | 用安装结束摘要打印的 Token 与链接（摘要三段式：地址/凭证/产物清单） |
| `FATAL 缺少备份仓 token` | token 未传入 | `docker exec -e GH_TOKEN=…` 显式传入（compose 仅透传 MCP_GW_MODE/BACKUP_REPO） |
| 宿主配置丢失 | 误删/损毁 | 走 8.2 恢复链 |

### 8.2 凭证丢失恢复链（fetch-config 快照链）

```bash
# 1) 拉备份仓最新快照（--host <主机短名> 可过滤；--file <本地yaml> 走本地副本入口，自动 600）
docker exec -e GH_TOKEN=<备份仓token> mcp-gw \
  bash /opt/mcp-gw/tools/ops/fetch-config.sh --out /opt/mcp-gw/deploy/config-from-backup.yaml
# 2) 取回宿主落位
docker cp mcp-gw:/opt/mcp-gw/deploy/config-from-backup.yaml ~/mcp-gw/config-from-backup.yaml
# 3) 校验通过后按该配置重建（docker compose up -d --force-recreate 或重跑安装器选升级）
```

注意：恢复动作前，若宿主现配置尚存，先按 5.5 `make-backup` 推一份再动（防恢复链覆盖更新配置）。

### 8.3 历史教训速查（复现即对号）

- launcher 契约 env 名固定 `MCP_SUITE_CONFIG`（沿用 sites/ 旧资产名，**不是笔误**；错名曾致四站「统一配置文件不存在」）。
- 网关配置挂载文件需 644 可读（容器 USER 10001）。
- Caddy 站点必须双名（`127.0.0.1` + `localhost`）才能签内部证书。
- make-backup 备份仓分支显式 `main`（空串会 404）。
- verify 对 initialize 响应含 error 判 FAIL（防假绿）。

### 8.4 排障常用命令

```bash
docker logs mcp-gw --tail 100                                              # 入口初始化日志
docker exec mcp-gw verify /run/config/mcp-gw.yaml                          # 全量探针（=4.4）
docker exec mcp-gw cat /run/mcp-gw/rendered/caddy/Caddyfile                # 查渲染路由
docker exec mcp-gw cat /run/mcp-gw/rendered/supervisor/conf.d/mcp.conf     # 查 supervisor 程序段
docker exec mcp-gw ls /var/log/mcp-gw/                                     # supervisor 日志清单
```

### 8.5 深度条目（docs/问题/）

- `docs/问题/troubleshooting-异常处理手册.md`——通用异常处理手册；
- `docs/问题/20261206-访问入口故障-Tailscale未启用与网关回源错配.md`——访问入口类故障复盘（含网关回源错配）。

深度复盘随仓库分发；部署现场以 8.1 速查表为先。

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | 骨架版：自 solutions/mcp-gw/docs/使用手册.md 整体上收（10 章模板，deploy-up.sh 口径），内容未改写 |
| v2.1 | 2026-12-15 | installer 对齐销账（feat/v23-installer-final）：幂等菜单字面与非交互口径、快照落位与 `--rollback`、摘要三段式与打码、digest 回滚机制按实装核销；kit 层差异（healthz/管理页）归属口径澄清 |
| v2.0 | 2026-12-15 | 刀口版重写（docs/规范/24 七章）：kit 一键部署口径（问卷 5 项默认值表 / DEPLOY_* 对照表）；213 现役口径（8443 https、/healthz JSON、管理页 + Admin Token）；备份/还原链 docker exec 化（读者无仓形态）；installer 未合入细节标 <待 installer 对齐> |
| v2.1 | 2026-12-15 | v22-GW 网关化决议修订：页眉 draft 标注；新增第 6 章「在 DSH/Magpie 中使用 MCP 服务（hub 方式）」（服务端一处集中定义 / Magpie hub 聚合 / DSH 单入口 / 直连调试 / 现役 hub 仅注册 calc 如实标注）；213 现役端口口径修正（实测 8888，契约默认 8443 <待 contract 对齐>）；原 6/7 章顺延为 7/8 |
| v2.2 | 2026-12-16 | v24 SV-5 落档：部署章改 v24 三步问卷流程（§2.2 静态 3 项 + 三步动态表；§3 非交互变量表按实装契约重写，DEPLOY_MCP_PORT/DEPLOY_MCP_ADMIN_TOKEN/DEPLOY_UPSTREAMS 为 v22 旧契约已废）；§1.2/正文约定 3、4 端口口径改 DEPLOY_LISTEN_PORT=8888（契约=现役，无差异）；§2.3 安装流程补 services.yaml 派生/svc 落位/首轮自检；新增 §4.7 部署自检（results.json + /selftest 状态页归属口径）与 §5.6 svc 统一服务管理章（动作矩阵/退出码/svc upgrade（SV-4）占位口径） |
