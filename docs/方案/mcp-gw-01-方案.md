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

## 6 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-13 | 首版：v3 配置契约、完全构建镜像、四阶段部署外壳、11 用例治理测试 |
| v1.1 | 2026-12-15 | T-19 域 C：tools 三分区（G-19）、备份链接 common/backup-lib.sh（BK-01）、docs/方案/mcp-gw-04-变更记录.md 建立（G-18）、IMG-02 分层构建接入（8b73173）、TS-03 无调用点登记；§5 快照/CI 通道口径更新 |
| v1.1 | 2026-12-15 | v23 整理：自顶层 docs/ 更名迁入 docs/方案/（原 01-方案总览 → 01-方案），加「理想态」定位行 |
