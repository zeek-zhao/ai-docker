# mcp-gw 使用手册（刀口版 · 一键部署与运维）

| 条目 | 内容 |
|---|---|
| 文档编号 | `docs/使用手册/mcp-gw-使用手册.md` |
| 版本 | v2.4（T-S4 套件镜像形态对齐） |
| 日期 | 2026-12-16 |
| 状态 | 生效——本手册即 mcp-gw kit 一键部署的验收标准（docs/规范/24 §1） |
| 编制 | zeek.zhao |
| 读者假设 | from-zero 新运维：手上只有部署产物（kit 镜像 + 运行镜像），拿不到代码仓库，按章节顺序照做即可完成部署、验证与日常运维 |
| 取证基线 | `origin/main` @ `0da1bf3`（2026-12-16） |
| 大纲依据 | `docs/规范/24-使用手册编写规范.md` 七章；架构与配置契约见 `docs/方案/mcp-gw-01-方案.md`（内部实现不进本手册） |

> **正文约定**
> 1. 全部命令可在目标宿主机原样粘贴执行；占位符一律 `<尖括号>` 并在紧邻处说明取值来源。
> 2. **凭证一律占位符**：手册中出现的站点凭证与 Token 全部以 `<...>` 书写；真实值只允许存在于宿主部署目录（`~/mcp-gw`）配置内，禁止入库、禁止写进日志。
> 3. 部署问项口径以 installer 实装为准（v24 三步问卷，见 2.2；静态问项 3 项 + 三步动态问项，逐项可被同名 `DEPLOY_*` 环境变量覆盖）：问卷输入与环境变量为同一契约的两条通道。
> 4. 213 宿主现役口径（2026-12-16 实勘）：宿主发布端口 **8888**，与 v24 问卷契约默认一致（`DEPLOY_LISTEN_PORT=8888`，compose `${DEPLOY_LISTEN_PORT}:8888` 直映容器 8888），契约与现役无差异；四站 + `/healthz` 正常，L2 真实探针绿（GW-6 实证口径，见 4.4/4.8）。`/healthz` 返回 plain `ok`（text/plain，200），与仓内渲染器一致；管理页与 `DEPLOY_MCP_ADMIN_TOKEN` 属 v22 旧契约遗留，**v24 契约无此项**（见 4.3/5.2 如实口径）。hub 注册落位（<待实勘>②）与 compose 项目名归属（<待实勘>⑤）见 6.4/1.2——**T-D4 重置部署时实定后回填**。

---

## 1 你将得到什么

### 1.1 一句话定位

mcp-gw 是**四站 MCP 统一网关**：单个容器承载 Gerrit / Atlassian / GitHub / Jenkins 四站 MCP server（每实例一个 supergateway，stdio→streamableHttp 桥），由 Caddy 对外暴露**唯一端口**（默认 8888，https 自签）。部署形态是「配置唯一输入」：运行镜像内置全部代码与工具，行为完全由一份网关配置（由三步问卷渲染）决定，容器重建即按配置全量重初始化。

### 1.2 服务与端口清单

| 对象 | 形态 | 说明 |
|---|---|---|
| `mcp-gw` 容器 | 常驻单容器（Caddy + supervisord + N 个实例 supergateway） | 容器名固定 `mcp-gw` |
| 宿主发布端口 | **8888**（`DEPLOY_LISTEN_PORT` 契约默认值 = 213 现役，无差异），https 自签 | 唯一对外暴露面 |
| 容器内监听 | Caddy 8888（宿主 `${DEPLOY_LISTEN_PORT}` 直映）；上游实例端口自 9101 跨类型递增 | 实例端口仅容器内回环监听，无宿主映射（最小暴露面） |
| 数据卷 | **无命名卷** | 网关配置单文件只读挂载 `/run/config/mcp-gw.yaml`；数据面在备份仓快照 |
| 落位目录 | `~/mcp-gw`（`DEPLOY_DIR` 默认值） | compose 编排、.env、网关配置、services.yaml、selftest/results.json、部署快照均在此；真机 213 现部署目录为 `/home/jenkins/mcp-gw`（compose 项目名 `ai-docker` 为历史命名遗留 <待实勘>⑤：T-D4 重置部署时实定后回填，命令不依赖项目名字面） |
| 可观测面 | `/healthz` + `/selftest` 状态页（devbox-gw 网关形态，见 4.7）+ `bin/svc` | 见 4/5 章 |
| 健康自检 | `/healthz` → plain `ok`（200，text/plain，现役实测口径） | compose healthcheck 同源探测 |

四站内置推荐集（默认三步问卷全选形态）：

| 站点 | 默认路由（streamableHttp） | 服务端版本锁 |
|---|---|---|
| gerrit | `/mcp/gerrit` | gerrit-mcp-server 1.0.8（依赖 mcp 1.30.0） |
| atlassian | `/mcp/atlassian` | mcp-atlassian 0.23.1（0.x 升级需重新验证） |
| github | `/mcp/github` | github-mcp-server v2.1.0（官方二进制，构建期 SHA256 校验） |
| jenkins | `/mcp/jenkins` | jenkins-mcp-server 1.0.3 |

路由命名规则（gen-config.py）：单实例 `/mcp/<type>`（实例 id `main`）；第 N（N≥2）实例 `/mcp/<type>-<N>`（id `<type>-<N>`，如 jenkins 第二实例 `/mcp/jenkins-2`）——端点以部署清单 `endpoint.route` 为准。

### 1.3 配置唯一输入（三步问卷 → gen-config 渲染）

v24 契约下全部站点与实例由 **2.2 三步问卷**（或第 3 章同名 `DEPLOY_*` 环境变量）定义，安装器调用 gen-config.py 渲染为网关配置 `config.yaml`（schema 3.0，0600），核心形态：

```yaml
config:
  listen: 8888                     # 容器内监听（宿主发布端口 = DEPLOY_LISTEN_PORT）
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

校验门禁（gen-config + validate 双层）：`endpoint.port` 与 `endpoint.route` 全局唯一；实例端口自 9101 跨类型连续递增；`transport` 白名单（streamable-http/sse/ws/stdio）；**值以 `<` 开头即 FAIL**——占位符必须替换为真实值后才能过门禁。容器启动时入口脚本由 config.yaml 渲染 Caddyfile 与 supervisor 程序段（落 `/run/mcp-gw/rendered/`）。v22 旧契约的独立「上游清单文件」通道（`DEPLOY_UPSTREAMS`/upstreams.yaml）已废。

### 1.4 宿主依赖与资源

| 项 | 要求 |
|---|---|
| Docker + docker compose v2 | 必须（kit 安装器经 docker.sock 在宿主落位并拉起 compose 栈） |
| `/var/run/docker.sock` | 必须可挂载（一键部署形态） |
| 端口 | 8888（或自定义 `DEPLOY_LISTEN_PORT`）在目标宿主未被占用；防火墙放行该端口 TCP |
| 出网 | 拉取 ghcr.io 镜像；容器需可达四站站点（出网受限环境见 8.1 代理注入条目）；备份仓快照链需可达 GitHub（可选功能） |
| 内存/磁盘 | 无实测门槛登记：单容器常驻（Caddy + 四站实例 + supervisord），磁盘占用以 ghcr.io 镜像体积 + 日志为准 |

## 2 一键部署（交互问卷）

### 2.1 命令（套件镜像标准调用）

五方案共用单一**套件镜像** `ghcr.io/zeek-zhao/deploy-suite:kit`（每方案不再各有部署器镜像，交付形态详见《部署方案集》README §6）。标准调用命令（契约 §1 逐字）：

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock -v <部署根>:/work [-v <宿主>/.secrets/ts_token:/run/secrets/ts_token:ro] ghcr.io/zeek-zhao/deploy-suite:kit [--scheme <ID>]
```

本方案即 `--scheme mcp-gw`（省略 `--scheme` 进入交互选单 `==== 一键部署 · 请选择方案 ====`）：

```bash
# 示例：部署根 ~/my-deploy
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/my-deploy:/work \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme mcp-gw
```

安装器启动行为（契约 §2 行为锚点）：

- **/work 强制挂载**：`<部署根>` 缺失时打印 `未检测到 /work 挂载`（含正确 `-v` 命令）并以非 0 退出。
- **HOST_WORK 三级自动探测（用户零传参）**：env `HOST_WORK` 显式指定 → 部署目录 ancestor 反查 → mountinfo；成功打印 `宿主 WORK=<绝对路径>`，三级全失败打印 `无法定位宿主 WORK` 退出非 0。问卷 `DEPLOY_DIR` 建议答 `/work/mcp-gw`（宿主侧产物落 `<部署根>/mcp-gw`；套件自动按宿主 UID/GID 归还产物归属）。
- **端口占用检测**：questions.yaml 全部 `validate:port` 问项（`DEPLOY_LISTEN_PORT` 与三步动态端口段）渲染前经 `/dev/tcp` 试探＋`ss -tln` 双口径探测宿主侧占用，命中打印 `端口 <N> 已被占用` 并重新提问该项；确需跳过检测可加 `--force-port`（高级）。
- **部署完成**：打印 `部署完成` 摘要，产物清单含 `reports/` 行；部署报告自动生成于 `<部署根>/reports/部署报告-<时间戳>.md`（`ins_write_report`，已实装）。

**仓内直跑形态**（已克隆仓库时的等价入口，安装器同源）：`bash common/deploy/install.sh --scheme mcp-gw`（交互问卷）；`bash common/deploy/install.sh --list`（列出可装方案）。

### 2.2 问卷逐项讲解（v24 三步问卷）

问卷 = 静态问项 3 项 + **三步动态问项**（服务类型 → 实例数 → 端口与凭证）；每项同时接受同名环境变量 `DEPLOY_*` 覆盖（见第 3 章），交互与非交互是同一契约的两条通道。静态问项（全部有默认值，逐项回车即按默认完成）：

| # | 参数名 | 默认值 | 含义与修改方式 |
|---|---|---|---|
| 1 | `DEPLOY_DIR` | `~/mcp-gw` | 部署落位根目录：compose 编排、.env、网关配置、services.yaml、selftest 结果、部署快照都在此。改法：问卷输入新路径（支持 `~`） |
| 2 | `DEPLOY_LISTEN_PORT` | `8888` | 整机唯一对外端口，https 自签。改法：输入空闲端口；改后全部访问 URL 同步换端口 |
| 3 | `DEPLOY_IMAGE_TAG` | `final` | 运行镜像 `ghcr.io/zeek-zhao/mcp-gw:<tag>`。升级/回滚即改此项重跑安装器 |

三步动态问项（步骤①②有缺省、步骤③端口自动递增，唯凭证必填）：

| 步骤 | 问什么 | 默认 | 说明 |
|---|---|---|---|
| ① | 启用服务类型（逗号分隔多选） | `gerrit,atlassian,github,jenkins` 全选 | 可只选子集；输出按声明序归一 |
| ② | 每选中类型的实例数 | `1` | 上限 4；逐类型作答 |
| ③ | 每实例端口 + 凭证 | 端口 9101 起跨类型连续递增；**凭证必填无默认** | 端口/路由全局唯一；凭证字段表见 5.1；`<...>` 占位符会被生成器拒绝 |

示例：默认全选各 1 实例 → gerrit/atlassian/github/jenkins 端点分别为 9101/9102/9103/9104（路由 `/mcp/gerrit`、`/mcp/atlassian`、`/mcp/github`、`/mcp/jenkins`）；选 gerrit+github 各 2 实例 → gerrit=9101/9102、github=9103/9104（路由 `/mcp/gerrit`、`/mcp/gerrit-2`、`/mcp/github`、`/mcp/github-2`）。

### 2.3 安装流程（安装器代劳的动作）

问卷收口 → 落位 `DEPLOY_DIR`（.env(0600) + compose 编排 + 网关配置 config.yaml(0600，gen-config.py 按三步问卷渲染)）→ **services.yaml 派生**（gen-services.py 生成服务清单，svc/自检的事实源）+ **svc 框架落位**（`bin/svc` 入口 + `bin/svc.d/` 插件）→ `docker pull` 运行镜像 → compose 拉起 → 容器健康轮询 → verify 全量探测 → **首轮部署自检**（结果写 `<部署目录>/selftest/results.json`，失败仅显著告警不阻断，见 4.7）→ 打印访问清单（端口 / 各站点端点与实例）→ 部署报告自动生成（`reports/部署报告-<时间戳>.md`，`ins_write_report` 已实装）。**verify 全量探测存在 FAIL 时安装器判部署未通过（非零退出），不要带病交付；首轮部署自检失败仅显著告警不阻断（见 4.7）。**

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

凭证多时建议写 env 文件再 `--env-file` 注入套件容器（文件 600 权限，不入库）。`DEPLOY_*` env 注入仅建议高级用途（自动化回归/CI 场景），常规部署走交互问卷：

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
  -v ~/my-deploy:/work \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme mcp-gw
```

### 3.2 内联注入

单条命令内联（凭证会进 shell 历史，注意清理）：

```bash
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/my-deploy:/work \
  -e DEPLOY_DIR=~/mcp-gw \
  -e DEPLOY_MCPGW_TYPES=gerrit,github \
  -e DEPLOY_MCPGW_GERRIT_BASE_URL_1=<gerrit站点URL> \
  -e DEPLOY_MCPGW_GERRIT_USERNAME_1=<账号> \
  -e DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1=<HTTP密码> \
  -e DEPLOY_MCPGW_GITHUB_BASE_URL_1=https://github.com \
  -e DEPLOY_MCPGW_GITHUB_PAT_1=<github_pat> \
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme mcp-gw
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
curl -sk https://127.0.0.1:8888/healthz
```

预期输出：`ok`（HTTP 200，plain 文本——现役实测口径 2026-12-16，与仓内渲染器一致，非 JSON）。反证：`curl -sk https://127.0.0.1:8888/whatever` 非 200（未配置路径）。

### 4.3 管理页与 Admin Token（v22 遗留口径，现役无）

v24 契约**无管理页交付面**：v22 旧契约的 `DEPLOY_MCP_ADMIN_TOKEN` 与根路径 Token 登录门已废，现役仓内渲染器输出不含管理页。若现场 kit 镜像层在根路径存在页面，属镜像层行为、不属安装器渲染层，**不作为本手册部署验收面**；部署验收以 4.1/4.2/4.4/4.5/4.7 为准，日常观测走 5.2/5.6（bin/svc + /selftest 页）。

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
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:8888/mcp/gerrit
```

预期：**非 404**（路由已挂载；协议级连通以 4.4 verify 为准）。

### 4.6 「bats 35 ok」口径

方案仓离线质量基线：`bash tests/run-tests.sh` ＝ python 语法编译 + bats 5 文件共 **35 用例**全绿，即为「35 ok」；登记于 `docs/方案/mcp-gw-03-验证记录.md` V12（2026-12-15，213 宿主，35/35 绿）。该口径属发版质量基线（随镜像版本走；`tests/tools-path.bats` 为独立回归文件，不计入 35）；宿主部署侧验证以 4.1～4.5 为准，读者无需自行重跑。

### 4.7 部署自检结果（v24 selftest）与 /selftest 状态页

- **首轮自检**：安装完成时自动跑两级自检（L1 容器内直探 / L2 经网关），结果写 `~/mcp-gw/selftest/results.json`（JSON 原文，含逐用例 pass/fail 与 summary）。诚实口径：213 现役部署形态首轮自检为零用例（summary 全 0）——判定以 4.8 `bin/svc mcpgw test` 复跑后的 results.json 为准；首轮失败仅显著告警不阻断部署完成态，失败明细先看该文件。
- **/selftest 状态页**：状态页（浏览器 `https://<宿主IP>:8000/selftest`，30s 自动刷新读 results.json）属 devbox-gw 方案形态（网关反代 + selftest 落位）；mcp-gw 条目由网关集中路由 `ENABLE_MCPGW` 门控。mcp-gw 独立部署形态以 `selftest/results.json` + `bin/svc mcpgw test` 终端口径为准。
- **复跑**：`cd ~/mcp-gw && bin/svc mcpgw test`（全量）或 `--level L1`（单级）；svc 框架见 5.6。

### 4.8 L2 真实探针（GW-6 已实证口径）

L2 语义探针（4.4 + svc 逐实例 initialize）之上，真机 213 已实证全链真实业务口径（feat/v25-gw6 真机批次）：容器内上游出网经 magpie gateway `:3425` HTTP 代理注入后，`svc mcpgw test --level L2` 全绿——github 仓库查询、gerrit change 查询返回**真实站点数据**（非仅握手成功）。验收口径：L2 不止 200+协议头，四站各完成一次真实只读工具调用（github/gerrit 已实证；atlassian/jenkins 按同口径补验；出网直连环境无代理注入环节，代理注入属现场组网事实，见 8.1）。

## 5 日常使用

### 5.1 各站点 MCP 接入端点与凭证

| 站点 | 端点（streamableHttp） |
|---|---|
| gerrit | `https://<宿主IP>:8888/mcp/gerrit` |
| atlassian | `https://<宿主IP>:8888/mcp/atlassian` |
| github | `https://<宿主IP>:8888/mcp/github` |
| jenkins | `https://<宿主IP>:8888/mcp/jenkins` |

- 端点以部署清单 `endpoint.route` 为准；命名规则 `/mcp/<type>`、多实例 `/mcp/<type>-<N>`（如 `/mcp/jenkins-2`）。https 自签：客户端需跳过证书校验或信任内部 CA。
- 凭证字段（一律占位符书写；真实值只存宿主 `DEPLOY_DIR` 配置内，不入库）：

| 站点 | 凭证字段 |
|---|---|
| gerrit | `base_url` / `username` / `http_password`（HTTP 密码，非登录密码） |
| atlassian | `jira_base_url` / `confluence_base_url` / `email` / `pat`（API token） |
| github | `base_url` / `pat` |
| jenkins | `base_url` / `username` / `api_token` |

- 边界备案：网关路由层无鉴权，属局域网边界内取舍；公网化前置条件 = 补网关门禁 + 重大变更评审。

### 5.2 运行观测（svc + 日志 + /selftest）

现役无管理页（4.3）；运行观测走三条通道：

```bash
cd ~/mcp-gw && bin/svc mcpgw status        # 容器健康 + config.yaml 在位
docker logs mcp-gw --tail 100              # 入口初始化日志
```

浏览器侧看 `/selftest` 状态页（网关形态，4.7）；实例级状态与探针走 5.6 `bin/svc mcpgw test`。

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

修改站点/实例 = **重跑安装器重新作答三步问卷**（或改 `DEPLOY_DIR` 内 config.yaml 后 `cd ~/mcp-gw && docker compose up -d --force-recreate`）；重跑安装器选 **[U] 升级**即按新配置重渲染并重建容器。新增实例 = 对应 `services.<svc>.instances[]` 追加条目（port/route 全局唯一，端口自 9101 递增；命名规则见 1.2）。配置不变则行为不变。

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

- 动作矩阵：deploy / undeploy（需 `--yes`）/ status / test / logs / help / upgrade / rollback；`svc all` 时栈级动作整栈一次、status/test 逐服务汇总。
- 退出码：0 成功 / 1 动作失败 / 2 用法或未知服务 / 3 占位动作未接线。
- **升级与回滚（SV-4 已实装）**：`bin/svc mcpgw upgrade`——升级前自动快照 `installer-snapshots/<时间戳>/`（digest/env.bak[0600]/env.hash/compose.yml），快照失败即中止升级；`bin/svc mcpgw rollback` 委托快照机制按 digest 固定回滚。诚实口径：可用升级标记通道（nightly 周巡写备份仓 `devbox/available-upgrade.json`）现覆盖 magpie/dsh 两键，mcp-gw 暂无 nightly 标记键——升级以重跑安装器/kit [U] 为主（第 7 章），svc upgrade 作执行通道。
- 插件差异：本方案插件 `svc.d/mcpgw.sh` 覆盖 status（config.yaml 在位检查）/ test（默认自检 + 逐实例 JSON-RPC initialize 语义探针）/ help（实例清单渲染，config.yaml 缺失时提示先重跑安装器）。

## 6 在 DSH/Magpie 中使用 MCP 服务（hub 方式）

四站端点起来之后，消费端（DSH、Magpie）怎么接？推荐路径是 **Magpie hub 聚合**：各端点注册进 hub，DSH 只配置 hub 一个入口，hub 内全部 MCP 服务对 DSH 直接可见；直连方式仅作临时调试。

### 6.1 服务端：一份清单集中定义（网关侧）

全部站点与实例由**一份网关配置集中定义**：三步问卷（或第 3 章环境变量）渲染为 `config.yaml`，站点/实例挂在 `config.services.<svc>.instances[]` 下（形态见 1.3）。新增站点或实例 = 按 5.4 重答问卷/改清单并重建生效（`endpoint.port/route` 全局唯一、端口自 9101 递增）。网关侧一处改动，所有消费端即刻可用——**无需逐台机器手装 MCP server**，这是 hub 方式的第一半。

### 6.2 消费端推荐路径：端点注册进 Magpie hub

把 5.1 的端点注册进 **Magpie hub**（Magpie 的 MCP 聚合入口，面板入口见 magpie-gw 手册），两种方式任选其一：

- **UI 方式**：Magpie 面板 → MCP → 添加 MCP 服务，端点填 `https://<宿主IP>:8888/mcp/<type>`（示例：`https://<宿主IP>:8888/mcp/gerrit`；端口=现场实际发布端口，契约默认与 213 现役一致 8888）。https 自签证书：Magpie 侧需跳过证书校验或信任内部 CA。
- **配置文件方式**：在 Magpie 的 MCP 服务配置清单中登记同一端点后重载生效（配置项形态以现役 Magpie 版本为准）。

每注册一个端点，在 Magpie 内做一次连通验证（查看服务连接状态或 invoke 一次工具），再继续下一个。

**DSH 侧只配置 hub 一个入口**：`http://magpie:3425/mcp/magpie/hub/dsh`（栈内服务名直连，不经宿主端口）。hub 内注册的全部 MCP 服务对 DSH 直接可见；此后新增站点只需完成 6.1（网关清单）与 6.2（hub 注册）两侧动作，**DSH 侧不改任何配置**。现役 213 即此模式。

### 6.3 直连方式（不经 hub，临时调试用）

DSH 或 Magpie 也可在各自 MCP 配置中**直接填网关端点** `https://<宿主IP>:8888/mcp/<type>`。绕过 hub、点对点，适合临时调试单个站点；生产消费一律走 6.2 hub 路径，避免端点分散登记后失管。

### 6.4 现状如实标注（注册差距，<待实勘>②）

现役 Magpie hub **当前仅注册 `calc` 一个 MCP 服务**；本网关四站端点（gerrit / atlassian / github / jenkins，路由以部署清单 `endpoint.route` 为准，如 `/mcp/gerrit`、`/mcp/github`、`/mcp/jenkins`）**尚未注册进 hub**，且 mcp-gw 站点路由经 hub 聚合消费的注册条目在仓内 deploy/config 中未见显式落位（部署拓扑与依赖总览 §6.3，<待实勘>②）——**T-D4 重置部署时实定后回填**（R6 重装后核录注册路径、R7 验证复核）。四端点注册无需改动本网关任何配置，按 6.1/6.2 步骤逐一执行即可；注册完成后本节差距随之销账。

## 7 升级与回滚

### 7.1 升级（重跑安装器 / svc upgrade）

重复运行第 2/3 章命令 → 检测到既有部署选 **[U] 升级**：拉新镜像（`DEPLOY_IMAGE_TAG=latest` 即最新）→ 重组栈 → verify → 输出变更摘要。落位目录/配置不动；本方案无数据卷，无数据迁移。亦可 `bin/svc mcpgw upgrade`（SV-4：升级前自动快照，见 5.6）。版本锁提醒：mcp-atlassian 0.x 升级需重新验证。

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
  ghcr.io/zeek-zhao/deploy-suite:kit --scheme mcp-gw --rollback
```

实装口径：升级/重置前自动留存快照至 `<DEPLOY_DIR>/installer-snapshots/<时间戳>/`（内含 `digest`、`env.bak`[0600]、`env.hash`、`compose.yml`）；`--rollback` 或 `bin/svc mcpgw rollback` 取**最新一份**快照按 digest 固定重组栈并还原 `.env`（单级回退；多级回退可手动指定历史快照时间戳目录，自动多级轮转待后续版本）。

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
| `/healthz` 连不上 / 非 200 | 容器未起 / 端口被占 / 配置缺失 | `docker logs mcp-gw --tail 100`；`ss -ltnp` 查 8888 占用（换 `DEPLOY_LISTEN_PORT`，容器内仍 8888）；`FATAL 无可用配置` → 确认 DEPLOY_DIR 配置落位 |
| validate FAIL（占位符） | 问卷凭证未替换 | 全部以 `<` 开头的值替换为真实值后重建 |
| validate FAIL（端口/路由冲突） | port/route 全局唯一被违反 | 多实例改端口（9101 递增）或改 route |
| 上游 401/403 | 凭证错误/过期（token 失效） | 站点侧重发凭证 → 更新 env-file 对应变量 → 重跑安装器 [U]（或改 config.yaml 后 force-recreate）→ verify |
| 上游不可达/超时（宿主直连正常） | 容器内出网链路受限 | GW-6 实证处置：经代理注入出网——`UPSTREAM_MAGPIE_PROXY=http://gateway:3425` + config proxy 字段（经 magpie gateway HTTP 代理）；Caddy 直连站点需双名（`127.0.0.1`+`localhost`，`MCP_GW_SITE_EXTRA`/`MCP_GW_DEFAULT_SNI` 渲染变量） |
| 上游 404 | 客户端 URL 与 route 不符 | 对照清单 `endpoint.route`（命名规则见 1.2）；`docker exec mcp-gw cat /run/mcp-gw/rendered/caddy/Caddyfile` 查渲染路由 |
| verify FAIL：`-32603 MCP server process failed` | 实例进程未起 | `docker exec mcp-gw ls /var/log/mcp-gw/` 看 `mcp-<svc>-<id>.err.log` |
| 首轮自检 summary 全 0 | 部署形态首轮零用例（现役如实口径，非故障） | 判定以 `bin/svc mcpgw test` 复跑为准（4.7） |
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
- 容器内上游出网受限时经 magpie gateway `:3425` HTTP 代理注入（`UPSTREAM_MAGPIE_PROXY` + config proxy 字段）后 L2 全绿（GW-6 真机实证）。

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
| v2.4 | 2026-12-16 | T-S4 套件镜像形态：§2.1 命令改五方案共用套件镜像 `deploy-suite:kit` 标准调用（契约 §1 逐字；旧 `mcp-gw:kit` 用法段删除），补 /work 强制挂载、HOST_WORK 三级探测（零传参）、端口占用检测（占用重问/`--force-port`）与部署报告自动生成行为说明（契约 §2 锚点）；§2.3 安装流程补部署报告自动生成（ins_write_report 已实装）；§3.1/§3.2 非交互示例改套件形态并注明 env 注入仅高级用途；§7.3 回滚命令改套件形态 |
| v1.0 | 2026-12-15 | 骨架版：自 solutions/mcp-gw/docs/使用手册.md 整体上收（10 章模板，deploy-up.sh 口径），内容未改写 |
| v2.0 | 2026-12-15 | 刀口版重写（docs/规范/24 七章）：kit 一键部署口径；213 现役口径（当时 8443 https、/healthz JSON、管理页 + Admin Token）；备份/还原链 docker exec 化 |
| v2.1 | 2026-12-15 | installer 对齐销账（feat/v23-installer-final）：幂等菜单字面与非交互口径、快照落位与 `--rollback`、摘要三段式与打码、digest 回滚机制按实装核销；v22-GW 网关化决议修订：新增第 6 章 hub 方式（现役 hub 仅注册 calc 如实标注）；页眉 draft 标注 |
| v2.2 | 2026-12-16 | v24 SV-5 落档：部署章改 v24 三步问卷流程（§2.2/§3 重写，DEPLOY_MCP_PORT/DEPLOY_MCP_ADMIN_TOKEN/DEPLOY_UPSTREAMS 标 v22 旧契约已废）；端口口径改 DEPLOY_LISTEN_PORT=8888（契约=现役）；§2.3 补 services.yaml 派生/svc 落位/首轮自检；新增 §4.7 与 §5.6 svc 章 |
| v2.3 | 2026-12-16 | GW-6 后现状对齐（T-D2）：§4.2 /healthz 现役实测口径改 plain `ok`（原记 JSON 形态销账）；§4.3/§5.2 管理页+ADMIN_TOKEN 按 v24 契约如实改口径（无管理页交付面，观测走 svc//selftest）；§1.2/§1.3/§4.5/§5.1/§6.2/§8.1 端口统一 8888（契约=现役无差异）、jenkins 路由改 `/mcp/jenkins` 并补 `/mcp/<type>-<N>` 命名规则；§1.3 改 gen-config 渲染链（upstreams.yaml 通道已废）；§5.6/§7.1 svc upgrade/rollback 改 SV-4 实装口径（自动快照/digest 回滚/标记通道 magpie+dsh 如实）；§4.8 新增 L2 真实探针 GW-6 实证口径；§8.1/§8.3 补出网代理注入教训；§1.2/§6.4 补 <待实勘>⑤ 项目名与 <待实勘>② hub 注册「T-D4 回填」标注；取证基线 0da1bf3 |
