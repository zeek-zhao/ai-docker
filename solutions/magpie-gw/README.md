# magpie-gw —— Magpie 独立纯网关方案（solutions/magpie-gw，v2 结构 · 2026-12-10）

> 一台服务器只跑 Tailscale + Magpie + Caddy 三容器：对外一律 HTTPS；局域网/本机走宿主 8000，
> 外部走 Tailscale（netns 内 443）。OpenAI 兼容 `/v1` + 面板 + MCP。
> 方案与决策记录：`issues/20261210-magpie-gw独立网关-phase1方案.md`。

## 1. 目录结构

| 路径 | 说明 |
|---|---|
| `docker-compose.yml` / `example.docker-compose.yml` | 部署编排（env 渲染）与入库示例 |
| `Dockerfile` | magpie 镜像（含 pi 测试工具基础层说明） |
| `caddy/Caddyfile` | HTTPS 强制入口 + /help 说明页 |
| `deploy/` | **部署目录（统一存放）**：`deploy-up.sh` 渲染器（纯 bash）、`deploy-state.yaml.example`（模板）、`deploy-state.yaml`（真实配置，gitignored）、`backup-*.yaml`（访问信息全量备份，gitignored） |
| `tools/` | `test-models.sh`（模型实测）、`make-backup.sh`（生成备份） |
| `tests/` | `run-tests.sh`（BATS 入口）+ 4 个 BATS 用例 + 测试报告 `out/` |
| `docs/` | access-and-keys / mcp-and-models / key-management 等说明文档 |
| `issues/` | 方案对比与决策记录 |

## 2. 一键部署（deploy-kit，唯一部署方式 · v5 批示⑤）

> 仅保留一键部署；原本地 `deploy.sh` 已删除（2026-12-10 v5 批示⑤）。

```bash
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v <宿主部署目录>:/work \
  ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest

# 非交互（推荐）：仅两个必填环境变量
docker run -it --rm -v /var/run/docker.sock:/var/run/docker.sock -v <宿主部署目录>:/work \
  -e TS_AUTHKEY=tskey-auth-... -e GH_TOKEN=github_pat_... \
  ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest
```

- 必填环境变量（v5 批示⑥核实结论）：`TS_AUTHKEY`（Tailscale 预授权密钥）、`GH_TOKEN`（备份仓 PAT；缺省仅影响自动备份推送，不阻断部署）。
- 其余全部有默认值或自动生成（web_key/三把网关 Key 自动生成；TS 节点名 magpie-ts；LAN IP 自动探测；magpie 镜像 stable）。
- 部署完成输出三份拼接好的完整可点击面板 URL（TS 域名 / TS IPv4 / 出口 IP）+ 网关 / MCP / 帮助页地址。

## 3. 访问与 Key（详见 docs/access-and-keys.md）

| 地址 | 场景 |
|---|---|
| `https://110.242.68.66:8000` | 本机 / 局域网（10.22.67.0/24） |
| `https://<TS的IPv4>`、`https://<TS域名>` | Tailscale 网内 |

三类 Key：web_key（面板登录）/ gateway_key（`/v1` Bearer）/ MCP 凭据（面板设置录入）。
全部访问信息（域名/IP/端口/网段/各 Key/用法示例）以 `deploy/backup-<日期>.yaml` 为完整速查。

## 4. 远端 DSH / CLI 接入

```yaml
providers:
  magpie:
    displayName: Magpie 网关
    apiKeyEnv: MAGPIE_GATEWAY_KEY            # = deploy/deploy-state.yaml magpie.gateway_key
    baseURL: https://<TS的IPv4>/v1       # 或局域网 https://110.242.68.66:8000/v1
```

CLI 测试工具（容器内）：`pi -p --provider magpie --model our-free-model/kilo-auto/free '...'`。

## 5. 测试与 CI

- 部署宿主机真实链路：`tests/run-tests.sh`（BATS：compose 校验 / 8000 HTTPS / TS 双地址 / Key 鉴权成败）→ 报告 `tests/out/`。
- GitHub CI：`.github/workflows/magpie-gw-tests.yml`（离线用例：compose config、Caddyfile 校验、渲染器单测、example 完整性）。

## 6. 已知问题

- 免费模型通道额度动态变化（8 个 `*-free` 简名通道 2026-12-10 额度耗尽待恢复）；以 `tools/test-models.sh` 实测为准。
- `develop/devbox/local/scripts/backup-deploy-values.sh` 首推必跳过；magpie-gw 备份按手工约定推送私有仓（devbox 方案修复）。
