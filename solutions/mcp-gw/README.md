# mcp-gw · 四站 MCP 统一网关

一个镜像承载 Gerrit / Atlassian / GitHub / Jenkins 四站 MCP server（supergateway streamableHttp 桥），
由 Caddy 对外暴露**唯一端口**（默认 8888，HTTPS）。配置是唯一输入：镜像内置全部代码与工具，
部署时只提供一份 `mcp-gw.yaml`，容器启动即按配置全量初始化（渲染→supervisord 拉起全部服务）。

## 快速开始

```bash
cd solutions/mcp-gw

# 数据继承：备份仓旧 mcp-suite 快照 → v3 配置
bash deploy-up.sh --init-from-legacy          # 需要 BK_TOKEN_FILE 或 GH_TOKEN

# 备份快照通道
bash deploy-up.sh --from-backup
# 保留口径（BK-03）：目录型快照 <子域>/<主机名>/<时间戳>，BK_KEEP 默认 5 份滚动；同子域双主机名互不覆盖

# 本地已有 deploy/mcp-gw.yaml
bash deploy-up.sh
```

deploy-up.sh 四阶段：**配置**（本地探测 / --from-backup / --init-from-legacy，validate 后询问使用）
→ **安装**（下线旧 mcp-suite → pull 镜像 → compose 校验）→ **启动**（compose up，等 healthy）
→ **测试**（docker exec mcp-gw verify，全绿才算部署完成）。

## 目录

| 路径 | 说明 |
|---|---|
| `config/mcp-gw.example.yaml` | v3 配置模板（占位凭证，补全后使用） |
| `tools/runtime/render-config.py` | 配置 → Caddyfile + 实例配置 + supervisor 配置 |
| `tools/ops/init-config.py` | 交互生成 / `--from-legacy` 旧快照迁移 |
| `tools/build/validate-config.sh` | 配置校验（结构/端口路由冲突/占位符指纹） |
| `tools/runtime/verify.py` | 测试引擎（http/mcp JSON-RPC 探针，tests 内嵌随服务走） |
| `tools/ops/fetch-config.sh` / `make-backup.sh` | 备份仓快照拉取 / 推送（`zeek-zhao/backup` mcp-gw/ 目录） |
| `tools/ops/fetch-legacy.sh` | 拉取旧 mcp-suite 快照（数据继承） |
| `deploy-up.sh` | 一键部署外壳（四阶段） |
| `tools/README.md` | tools 三分区口径与平铺→分区映射（G-19） |
| `tests/run-tests.sh` | 测试入口（bats 35 用例：配置治理+还原+分层清单+TS 零副本+备份链） |
| （不设 docs/） | 方案文档族收仓库 `docs/方案/` 四件套（v22 上收顶层、v23 归位四件套） |

详见 `docs/方案/mcp-gw-01-方案.md`（架构与安全边界）与 `docs/方案/mcp-gw-03-验证记录.md`（验证矩阵）。
