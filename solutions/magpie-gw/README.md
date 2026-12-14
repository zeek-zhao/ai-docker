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
docker run -it --rm --network host -v /var/run/docker.sock:/var/run/docker.sock \
  -v <宿主部署目录>:/work \
  -e MAGPIE_UID="$(id -u)" -e MAGPIE_GID="$(id -g)" \
  ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest

# 非交互（推荐）：仅两个必填环境变量（--network host 供容器内探测宿主 LAN IP）
docker run -it --rm --network host -v /var/run/docker.sock:/var/run/docker.sock -v <宿主部署目录>:/work \
  -e MAGPIE_UID="$(id -u)" -e MAGPIE_GID="$(id -g)" -e TS_AUTHKEY=tskey-auth-... -e GH_TOKEN=github_pat_... \
  ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest
```

- 必填环境变量（v5 批示⑥核实结论）：`TS_AUTHKEY`（Tailscale 预授权密钥）、`GH_TOKEN`（备份仓 PAT；缺省仅影响自动备份推送，不阻断部署）。
- 其余全部有默认值或自动生成（web_key/三把网关 Key 自动生成；TS 节点名 magpie-ts；LAN IP 自动探测；magpie 镜像 stable）。
- 部署完成输出三份拼接好的完整可点击面板 URL（TS 域名 / TS IPv4 / 出口 IP）+ 网关 / MCP / 帮助页地址。

### 2.1 配置一份化（v20-P2）

唯一配置源 `deploy/config.yaml`（软链入口，**单一文件**；v20-P2 一份化口径）。来源二选一：

| 来源 | 机制 | 场景 |
|---|---|---|
| 备份仓快照 | `tools/ops/fetch-config.sh` 拉取后**直落** `deploy/config.yaml`（v20-P4⑥） | 换机 / 重装（默认优先） |
| 本地全新生成 | kit install（与快照同 schema） | 冷启动 / 无 token |

- 部署面（deploy-up / gen-help / verify / redeploy）只认软链入口，`deploy/config.yaml` 从哪来都一样用。
- `tools/ops/make-backup.sh` 把本地配置推回备份仓，形成闭环；help 页生成只读本地配置，**不依赖备份下载**。
- 旧 `gw-state.yaml`（无后缀 STATE）首次运行自动迁移为 `local-config.yaml` 并软链。

### 2.1.1 配置 yaml-only（v20-P4，2026-12-12/13 批示）

- **唯一配置文件 = `config.yaml`**：凭据（web/gateway key、GitHub PAT、TS authkey/api key、help 账号密码）与拓扑（access/services）全在一个 yaml；`gw-deploy.env` / `.env` / `deploy/config-from-backup.yaml` / `backup.token` 已全部退役。
- 升级安装（`config.yaml` 已存在）零交互：自动 gen-help 刷新 + `deploy-up` 重建。
- 备份快照自包含（含 gh_token），换机恢复 = `fetch-config.sh` 拉最新快照落 `config.yaml` 即可。
- help 账号可改名（`credentials.help_user`，默认 help），密码首次随机生成并写回 yaml。

### 2.1.2 质检报告（v20-P4）

- `tools/runtime/quality-check.sh`：读 `config.yaml` 的 `services[].test` 逐条执行，产出 `generated/quality-report.html`（PASS/FAIL/SKIP + 输出摘要）。
- install 与 deploy-up 横幅自动带质检报告链接（`https://<host>:8000/help/quality-report.html`）。

### 2.2 冷启动一键部署（全新机器）

```bash
mkdir -p ~/magpie-gw && cd ~/magpie-gw
docker run -it --rm --network host -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD":/work \
  -e MAGPIE_UID="$(id -u)" -e MAGPIE_GID="$(id -g)" -e TS_AUTHKEY=tskey-auth-... [-e GH_TOKEN=github_pat_...] \
  ghcr.io/zeek-zhao/magpie-gw-deploy-kit:latest
```

- 进入菜单：`1) 使用备份数据`（有 GH_TOKEN 时默认回车）→ 自动拉取最新快照落 `remote-config.yaml`；`2) 全新生成` → 精简交互（Key 类全部回车=自动生成，LAN IP 自动推断，TS 节点名默认）→ 生成 `local-config.yaml` 并软链。
- 随后自动渲染物料 → compose up → 逐容器 healthy 判定成功 → 输出三链路横幅。
- 非交互等价：`-e MODE=backup`（或 `MODE=fresh`），stdin 关闭时自动选择并全程回车默认。
- ⚠️ **整机唯一栈契约**：compose 以固定容器名（magpie-gw / -ts / -caddy）锚定，**一台宿主只允许一套栈**；在已有现网栈的宿主上做冷启动演练时，演练目录的 up 会 Recreate 现网容器（挂载错位）——演练请用 `DRYRUN=1`（只到物料渲染），完整冷启动验证用干净宿主（如 .214 首跑）。
- 冷启动端到端已于 213 完成配置/物料段实证（生成→迁移→软链→渲染→DRYRUN 全绿）；up→healthy→三入口独立验证待 .214 首跑（验收手册 P4 步骤）。

## 3. 访问与 Key（详见 docs/access-and-keys.md）

| 地址 | 场景 |
|---|---|
| `https://110.242.68.66:8000` | 本机 / 局域网（10.22.67.0/24） |
| `https://<TS的IPv4>`、`https://<TS域名>` | Tailscale 网内 |

三类 Key：web_key（面板登录）/ gateway_key（`/v1` Bearer）/ MCP 凭据（面板设置录入）。
全部访问信息（域名/IP/端口/网段/各 Key/用法示例）以唯一配置源 `deploy/config.yaml`（快照同构）为完整速查；`tools/runtime/verify.sh` 可随时自检 18 项。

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
- GitHub CI：`.github/workflows/magpie-gw-build.yml`（离线用例：compose config、Caddyfile 校验、渲染器单测、example 完整性）。

## 6. 已知问题

- 免费模型通道额度动态变化（8 个 `*-free` 简名通道 2026-12-10 额度耗尽待恢复）；以 `tools/runtime/test-models.sh` 实测为准。
- `develop/devbox/local/scripts/backup-deploy-values.sh` 首推必跳过；magpie-gw 备份按手工约定推送私有仓（devbox 方案修复）。
