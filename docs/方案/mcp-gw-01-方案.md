# 01 · mcp-gw 方案总览
> v23 整理注记（2026-12-15）：本件自顶层 docs/ 由 mcp-gw-01-方案 更名迁入 mcp-gw-01-方案.md（git mv 保历史）。

> 定位：本件为方案「理想态」（只写理想方案）；现实与方案的出入登记于 docs/方案/mcp-gw-02-现实差异.md（缺位，按 docs/规范/23-方案文档管理规范.md 补骨架）。

> **v22 上收注记（2026-12-15）**：本文件自 solutions/mcp-gw/docs/01-方案总览.md 整体上收至顶层 docs/ 并按 docs/规范/22-解决方案命名与布局规范 改名。内容未改写。

> 版本 v1.1 · 2026-12-13 · 状态：生效
> 关联：AGENTS.md（仓库规范）、docs/方案/mcp-gw-03-验证记录.md、`develop/devbox/local/`（v20 D2 起由本方案承担 Magpie/四站 MCP 对外服务）

## 1 范围

本文定义 mcp-gw 方案的架构、配置契约与安全边界。mcp-gw 将 Gerrit、Atlassian、GitHub、
Jenkins 四站 MCP server 统一进单个容器镜像，以「配置唯一输入」形态部署：镜像内置全部
代码与工具，运行时行为完全由一份 `mcp-gw.yaml` 决定。

## 2 架构

```
宿主 8888 ──> mcp-gw 容器（唯一暴露面）
              └─ Caddy :8888（tls internal，可配 http）
                  ├─ /mcp/gerrit/*      ── rewrite /mcp ─> supergateway :9101 ─> gerrit launcher.py（venv）
                  ├─ /mcp/atlassian/*   ── rewrite /mcp ─> supergateway :9102 ─> atlassian launcher.py（venv）
                  ├─ /mcp/github-site-a/* ─> supergateway :9103 ─> github launcher.mjs（node）
                  ├─ /mcp/jenkins-site-a/* ─> supergateway :9104 ─> jenkins launcher.mjs（node）
                  └─ /healthz（内置自检）
              supervisord：caddy + 每实例一个 [program:mcp-<svc>-<id>]
```

- 进程形态：每实例一个 supergateway（stdio→streamableHttp 桥），launcher 由 `sites/`
  提供并打进镜像；实例配置（含凭证）经环境变量 `MCP_GW_CONFIG` 注入，不落盘明文之外的通道。
- 配置链：`mcp-gw.yaml --render--> /run/mcp-gw/rendered/{caddy,supervisor,instances}`；
  入口 `entrypoint.sh` 完成配置定位 → validate → render → supervisord。

## 3 配置契约（schema 3.0）

| 段 | 必填 | 说明 |
|---|---|---|
| `meta.schema_version` | 是 | 恒为 `3.0`（渲染器门禁） |
| `config.listen` | 是 | 对外端口（与 compose `${MCP_GW_LISTEN}` 映射联动） |
| `config.scheme` | 是 | `https`（tls internal）/ `http` |
| `config.image` | 否 | 镜像引用（deploy-up 解析优先级：config > env > 默认 final tag） |
| `config.backup.{repo,dir,prefix}` | 是 | 备份仓三元组（默认 `zeek-zhao/backup` / `mcp-gw` / `MCPGW`） |
| `config.services.<svc>.instances[]` | 是 | 实例：凭证 + `endpoint{port,route,transport}` + `tests[]` |
| `config.services.<svc>.tests[]` | 否 | 服务级测试（对每实例执行） |

- tests 内嵌随服务/实例走（**不设顶层 tests 段**，v3 与旧 2.0 的差异点）；
  类型：`http`（path + expect_status/expect_contains）、`mcp`（op=initialize/tools_list/tools_call + tool/args）。
- 校验器强制：port 全局唯一、route 全局唯一、transport 白名单、占位符指纹
  （值以 `<` 开头 = FAIL，骨架属预期）。

## 4 安全边界（最小暴露面）

1. **容器只暴露 Caddy 一个端口**；四站服务端口仅容器内回环监听，无宿主映射、无卷挂载。
2. 重建即全量重初始化：容器无状态（数据面在备份仓快照），删除容器后按配置原样拉起。
3. 凭证通道：配置文件经 `${MCP_GW_CONFIG_FILE}:/run/config/mcp-gw.yaml:ro` 单文件只读挂载
   （宿主 `deploy/` 内，不入库）；备份仓快照经 token 拉取（`BK_TOKEN_FILE`，不入库）。
4. 敏感物 gitignore 拦截：`solutions/mcp-gw/deploy/**`（真实配置/快照/token）不入库。

## 5 部署与运维

- 部署：`bash deploy-up.sh [--from-backup | --init-from-legacy] [--yes]`（四阶段，详见 README）。
- 快照：`bash tools/ops/make-backup.sh deploy/mcp-gw.yaml`（validate 后推送 `<prefix>-<host>-<stamp>.yaml`；备份库直引 `common/backup-lib.sh`，方案侧无分叉副本）。
- 升级：改 config.image / MCP_GW_IMAGE → `deploy-up.sh`（重建容器，配置不变行为不变）。
- 健康探测：`docker exec mcp-gw verify`（全量）或 `--probe-file`（单探针）。
- CI 通道：GitHub Actions `mcp-gw-build`；触发白名单按 docs/规范/10.4 §10 C-701~C-705 改造（归 T-07 Batch1），现状全分支触发待收紧。

## 6 服务类型化配置（v24 三步问卷 · SV-1）

> 事实源：`solutions/mcp-gw/deploy/questions.yaml`（问卷 v2 契约）、`solutions/mcp-gw/deploy/gen-config.py`（配置生成器）、`solutions/mcp-gw/config/mcp-gw.example.yaml`（v3 结构样例）。本节为契约描述，实现以三件为准。

### 6.1 services.<类型>.instances[] schema（v3）

安装时由 `gen-config.py` 按问卷答案生成 `<部署目录>/config.yaml`（0600，容器内 `/run/config/mcp-gw.yaml:ro` 单文件只读挂载，见 §4）。整体结构延续 §3 schema 3.0，服务段按「类型 × 实例」展开：

```yaml
config:
  listen: 8888          # 整机唯一对外端口（问卷 DEPLOY_LISTEN_PORT，容器内 Caddy 直映）
  scheme: https
  services:
    <类型>:             # gerrit | atlassian | github | jenkins
      version: "…"      # 服务端版本锁（SERVICE_META，与 §3 一致）
      tests: []         # 服务级测试（可选；对该服务全部实例执行）
      instances:
        - id: main                  # 首实例固定 main，其余 <类型>-<n>（n=2..4）
          <凭证字段…>               # 字段表见 6.4（base_url/username/…/pat）
          endpoint:
            port: 9101             # 端口递增规则见 6.3
            route: /mcp/<类型>     # 首实例 /mcp/<类型>，其余 /mcp/<类型>-<n>
            transport: streamable-http
          tests:                   # ★实例级测试内嵌：tests 跟着实例走，无顶层测试段
            - { type: http, path: /mcp/<类型>, expect_status: 200 }
```

### 6.2 三步问卷流程（决议 A）

静态问项 3 项（`DEPLOY_DIR` 默认 `~/mcp-gw`、`DEPLOY_LISTEN_PORT` 默认 8888、`DEPLOY_IMAGE_TAG` 默认 final）之后进入三步动态问卷；每一步均可被同名环境变量覆盖（非交互等价通道，逐项变量名见 02 使用手册 §3）：

| 步骤 | 问什么 | 默认 | 契约 |
|---|---|---|---|
| ① | 启用服务类型（逗号分隔多选） | `gerrit,atlassian,github,jenkins` 全选 | 输出按声明序归一；`DEPLOY_MCPGW_TYPES` 覆盖；未知类型或空清单报错退出 |
| ② | 每选中类型的实例数 | 1 | 上限 instances_max=4；`DEPLOY_MCPGW_INST_<TYPE>` 覆盖 |
| ③ | 每实例端口 + 凭证 | 端口 9101 起自动递增；凭证必填无默认 | `DEPLOY_MCPGW_PORT_<TYPE>_<N>` / `DEPLOY_MCPGW_<TYPE>_<字段>_<N>` 覆盖 |

### 6.3 端口递增规则

- 端口基准 9101（questions.yaml `port.base`），**跨选中类型连续递增**，同类型多实例继续顺延：选中 gerrit+github 各 2 实例 → gerrit=9101/9102、github=9103/9104。
- 全局唯一性：`gen-config.py` 渲染时 seen_ports 查重，port/route 冲突即报错退出（沿用 §3 全局唯一校验）。
- 实例端口仅容器内回环监听（supergateway），宿主唯一暴露面 = `DEPLOY_LISTEN_PORT`（Caddy，见 §1）。

### 6.4 凭证字段表（per_type_credentials）

| 类型 | 字段 | 环境变量后缀 | secret | 说明 |
|---|---|---|---|---|
| gerrit | base_url | BASE_URL | 否 | Gerrit 站点 URL |
| gerrit | username | USERNAME | 否 | 账号 |
| gerrit | http_password | HTTP_PASSWORD | 是 | HTTP 凭证（非登录密码） |
| atlassian | jira_base_url | JIRA_BASE_URL | 否 | Jira 站点 URL |
| atlassian | confluence_base_url | CONFLUENCE_BASE_URL | 否 | Confluence 站点 URL |
| atlassian | email | EMAIL | 否 | 账号邮箱 |
| atlassian | pat | PAT | 是 | API token |
| github | base_url | BASE_URL | 否 | GitHub 站点 URL |
| github | pat | PAT | 是 | ghp_xxx / github_pat_xxx |
| jenkins | base_url | BASE_URL | 否 | Jenkins 站点 URL |
| jenkins | username | USERNAME | 否 | 账号 |
| jenkins | api_token | API_TOKEN | 是 | API token |

- 凭证环境变量名形如 `DEPLOY_MCPGW_<TYPE>_<后缀>_<N>`（如 `DEPLOY_MCPGW_GERRIT_HTTP_PASSWORD_1`）；`<…>` 占位符与空值被生成器拒绝（退出非 0）。
- 凭证只落 `<部署目录>/.env`（0600）与 config.yaml（0600），不入库（§4 安全边界沿用）。

## 7 部署自检（v24 SV-2）

> 事实源：`common/deploy/selftest-lib.sh`（自检引擎）、`common/deploy/svc` + `solutions/mcp-gw/deploy/svc.d/mcpgw.sh`（svc 入口与本方案插件）。自检与升级/回滚的自动联动属 svc upgrade（SV-4），本节不展开。

- **用例内嵌**：测试跟着服务/实例走（config.yaml `tests` 内嵌于 services/instances 条目，§3 契约），安装完成自动跑首轮自检，结果写 `<部署目录>/selftest/results.json`；首轮失败仅显著告警，不阻断部署完成态。
- **两级输入兼容**：自检引擎按优先级取输入——①部署目录 `services.yaml`（安装器由 gen-services.py 派生的服务清单：mcpgw 服务含逐实例端口/路由/用例）→ ②`tests.yaml` → ③`config.yaml` 内嵌 tests（meta.schema_version 3.x 另派生内置 gateway-healthz 探针）。两级输入均可用，断言口径一致。
- **results.json 契约**：顶层 `{timestamp, host, level, cases[], summary{total, pass, fail, skip}}`；cases 条目九键 `id/service/instance/type/target/expect/actual/pass/duration_ms`；tmp+replace 原子写。
- **L1/L2 分级**：L1 = 容器内 127.0.0.1 口径直探（docker exec curl；容器不可解析时回退宿主回环直探）；L2 = 经网关 `<scheme>://<gw_host>:<gw_port><path>`。`--level all`（默认）时 L1 全过（SKIP 不计）才跑 L2；L1 有失败 → L2 整级记 SKIP 且 rc=1；任一已执行探针失败 rc=1；用法错误 rc=2。单级过滤 `--level L1|L2`。
- **mcp 语义探针已实装**：引擎侧 mcp 类型为桩（恒记 SKIP）；真实语义探针由本方案 svc.d 插件 `mcpgw.sh` 覆盖 `svc test`——对每实例 route 发 JSON-RPC initialize，HTTP 200 且响应为 application/json 或 text/event-stream 判过，实例全绿才 rc=0。
- **svc 入口**：`cd <部署目录> && bin/svc mcpgw test --level L1`（服务过滤与分级旗标透传自检引擎）；`bin/svc help mcpgw` 输出实例清单（逐实例端口/路由），svc 框架详见 devbox-gw-01-方案.md §8（v24 共用框架）。

## 8 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-13 | 首版：v3 配置契约、完全构建镜像、四阶段部署外壳、11 用例治理测试 |
| v1.1 | 2026-12-15 | T-19 域 C：tools 三分区（G-19）、备份链接 common/backup-lib.sh（BK-01）、docs/方案/mcp-gw-04-变更记录.md 建立（G-18）、IMG-02 分层构建接入（8b73173）、TS-03 无调用点登记；§5 快照/CI 通道口径更新 |
| v1.1 | 2026-12-15 | v23 整理：自顶层 docs/ 更名迁入 docs/方案/（原 01-方案总览 → 01-方案），加「理想态」定位行 |
| v1.2 | 2026-12-16 | v24 SV-5 落档：新增 §6 服务类型化配置（三步问卷 / instances[] schema / 端口递增 / 凭证字段表）与 §7 部署自检（results.json 九键契约 / L1L2 分级 / mcp 语义探针已实装）；原 §6 修订历史顺延 §8 |
