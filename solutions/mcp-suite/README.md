# mcp-suite —— 四站 MCP 统一网关套件

> 一个容器，把 Gerrit / Atlassian(Jira) / GitHub / Jenkins 四类站点的 MCP 能力
> 统一暴露为一个 HTTP 端点面；协议层全部走社区通用实现，不自研传输协议。

## 1 方案是什么

- **定位**：AI 助手（如 DSH）连接企业内多套研发系统的统一 MCP 网关。
- **形态**：单容器（容器名固定 `mcp-suite`），单端口（默认 `8888`）路径路由：
  `/mcp/gerrit-site-a`、`/mcp/atlassian-site-a`、`/mcp/github-site-a`、
  `/mcp/jenkins-site-a|site-b`……（同插件可多实例连不同站点）。
- **独立服务**：不依赖任何其他容器/服务，可单独部署、单独升级。

## 2 架构（一图流）

```
AI 助手 ──HTTP──▶ Caddy(8888) ──/mcp/<route>──▶ supergateway(:9001..N)
                                                   │ stdio
                                                   ▼
                                    gerrit-mcp-server / mcp-atlassian /
                                    github-mcp-server / jenkins-mcp-server
                                                   │ HTTPS
                                                   ▼
                                    Gerrit / Jira / GitHub / Jenkins 站点
```

- 统一入口：`POST /mcp/<route>`（MCP streamable-http 协议），`GET /healthz` 健康。
- 进程管理：supervisor 托管 `caddy` 与每端点一个 `supergateway` 子进程。

## 3 快速开始

```bash
# 1) 构建（本地）：层内容寻址，已推送到 GHCR 的层自动 SKIP（=缓存）
bash solutions/mcp-suite/scripts/build.sh all

# 2) 部署（部署机）：唯一数据源 = 备份仓 YAML（本地文件优先）
cat > .mcp-suite.local <<'EOF'
BACKUP_REPO=zeek-zhao/backup
GH_TOKEN_FILE=/path/to/token-file
CONFIG_REMOTE_PATH=mcp/mcp-suite.yaml
# LOCAL_CONFIG=/path/to/local.yaml   # 可选：本地 YAML 优先
EOF
bash solutions/mcp-suite/deploy-up.sh          # 缺省用 YAML meta.image
bash solutions/mcp-suite/deploy-up.sh ghcr.io/zeek-zhao/mcp-suite:final  # 显式镜像

# 3) 验证
bash solutions/mcp-suite/tools/verify.sh all --url http://127.0.0.1:8888
```

## 4 配置唯一数据源（YAML 三段）

| 段 | 内容 | 说明 |
|---|---|---|
| `meta` | `listen`、`image` | 端口与默认镜像，全部跟服务走 |
| `services` | 四服务 × `instances[]` | 真实站点地址与凭证（只存备份仓，不入库） |
| `endpoints` | `name/service/instance/path` | 动态清单（for 渲染），后续多 IP/域名在此扩展 |

- 模板：`config/mcp-suite.example.yaml`（占位形态，launcher 会拒绝占位值启动）。
- 真实配置：备份仓 `zeek-zhao/backup` 的 `mcp/mcp-suite.yaml`；
  部署机可放本地 YAML 并以 `LOCAL_CONFIG` 指定（本地优先，取完即用不留存）。
- 容器内渲染：`entrypoint.sh` 启动时经 `tools/render-config.py` 把 YAML
  渲染为每端点的 launcher 配置 + supervisor 程序段 + Caddyfile，产物写 tmpfs
  `/run/mcp-suite`（用完即弃，不落盘持久化）。

## 5 镜像分层与命名（详见 docs/01）

| 层 | 内容 | 版本策略 |
|---|---|---|
| `base` | Ubuntu 24.04 + tini/curl/jq/supervisor + 用户 mcp | 跟随 Ubuntu 24.04 补丁 |
| `runtime` | Python 3.12 + Node 22 + supergateway | 平滑升级（改参数重建） |
| `gerrit` | gerrit-mcp-server 1.0.8 + mcp 1.30.0 | **锁定**（mcp 2.x 不兼容） |
| `atlassian` | mcp-atlassian 0.23.1 | 暂锁（0.x 破坏性升级） |
| `github` | github-mcp-server v2.1.0（官方二进制+SHA256） | 参数化 |
| `jenkins` | jenkins-mcp-server 1.0.3（npm） | 参数化 |
| `final` | 四插件聚合 + Caddy + supervisor + 渲染入口 | 随上游层 |

命名：`ghcr.io/zeek-zhao/mcp-suite:<层>-<hash12>`（内容寻址）；
`final` 层额外滚动别名 `:final`（仅 main 分支抢占，feature 分支只落内容 tag）。
插件彼此独立：改某个插件的 Dockerfile/args 只级联重建 `final`，其余层 hash 不变（SKIP）。

## 6 升级口径（镜像替换式）

- **升级 = 换镜像**：`deploy-up.sh <新镜像引用>`，`up -d --force-recreate` 重建容器。
- 数据与身份不落盘：本容器无有状态数据；渲染产物在 tmpfs、日志在 `mcp-suite-logs` 卷。
  升级即替换，无数据迁移问题。
- 端口/端点变更：只改 YAML（备份仓或本地），重新部署即可。

## 7 测试

| 层级 | 内容 | 入口 |
|---|---|---|
| 镜像层验证 | 7 层结构断言（构建后自动跑） | `layered/verify.sh`（引擎回调） |
| 容器级冒烟 | 存活/健康/404/四端点 MCP 握手/tools/list（9 用例） | `tests/mcp-suite.bats` |
| CI | 构建 + 冒烟一体（假值 fixture `ci.invalid`，只验连接与协议，不做真实读） | `.github/workflows/mcp-suite-build.yml` |
| 部署侧人工验收 | 真实站点只读业务验证（issue/PR/Jira 查询） | `tools/verify.sh` + docs/03 清单 |

## 8 文档索引

- `docs/01-镜像方案.md` —— 分层结构、依赖锁定、缓存口径、命名规则
- `docs/02-部署运维.md` —— YAML 契约、备份仓取用、部署/升级/排障
- `docs/03-验收记录.md` —— 验证矩阵与执行记录
