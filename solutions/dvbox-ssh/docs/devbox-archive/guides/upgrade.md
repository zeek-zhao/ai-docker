# DevBox 升级流程（DSH / Magpie / 基础组件）

> 文档编号：GD-002 · 版本：v1.0 · 日期：2026-11-28 · 作者：zeek.zhao · 状态：已发布 · 维护章节：升级

## 1 范围

说明 DSH、Magpie 及基础工具链的版本升级方法：**全部升级只改构建参数（ARG），CI 自动出镜像**。

## 2 版本参数一览（solutions/devbox/Dockerfile ARG）

| 组件 | ARG | 默认值 | 说明 |
|---|---|---|---|
| DSH CLI | `DSH_VERSION` | `latest`（构建期解析成具体版本） | M33：跟 latest 但自动锁定具体版本写进镜像 tag/LABEL/versions.json；`DSH_NPM_SPEC` 兼容保留但不再主导 |
| Node（DSH 运行时） | `DSH_NODE_VERSION` | `lts`（官方 node:lts-bookworm-slim） | DSH 在独立 `dsh-build` 阶段基于官方 node 镜像构建后 COPY；必须满足 DSH `engines.node` |
| Node（devbox 主工具链） | `NVM_VERSION` / 内部 `--lts` | v0.40.3 + LTS | nvm 安装的 Node，与 DSH 运行时同为 v26.x（ABI 一致，DSH CLI 可 COPY 合入） |
| Magpie | `MAGPIE_VERSION` | 自动（GitHub latest） | 置为 `v0.1.xxxx` 可锁版本 |
| Bun | `BUN_VERSION` | v1.3.4 | |
| Go | `GO_VERSION` | `auto`（跟随官方最新稳定） | 显式如 `1.27.4` |
| ttyd / filebrowser / homepage / caddy / tailscale | 自动 | latest | 各自 ARG 可覆盖，详见 Dockerfile services 阶段 |
| DSH 插件 | `config/dsh/plugin-sources.yaml` | 仅包名/链接（版本动态生成） | M33：`gen-dsh-plugin-list.sh` 结合 `plugin-version-match.sh` 自动选兼容最新版，见 §4 |

### 2.1 DSH ↔ Node 版本对应关系（必须满足 engines）

| DSH 版本 | 要求 Node | 核心 cordis | 采用 Node | 状态 |
|---|---|---|---|---|
| 0.2.2-rc.5（当前 latest） | `>=24.9.0` | ~4.1.0 | v26.14.0（lts） | 已验证 |
| 后续 | 以 `npm view @deepseek-ai/dsh@<v> engines.node` 为准 | 以 DSH dependencies 为准 | `DSH_NODE_VERSION=lts` 自动跟随 | 构建期校验 |

> DSH 插件的 peer 目标是 **cordis**（核心库），不是 DSH 版本号本身；生成器自动从 DSH 依赖解析 cordis 版本并传给匹配脚本。

## 3 标准升级三步（DSH 跟 latest，无需改 Dockerfile）

```bash
# DSH 默认跟 latest：直接重新构建即可自动解析最新 DSH + 生成兼容的最新插件清单
cd develop/devbox/workbuddy && ./scripts/build-workbuddy.sh --no-cache
# 若需锁定某版本：DSH_VERSION=0.2.2-rc.5 ./scripts/build-workbuddy.sh --no-cache
# 产物 tag：workbuddy:dsh-<版本>-<时间戳> / workbuddy:dsh-<版本> / workbuddy:latest
# 每个 dsh 版本仅保留最近 3 个时间戳 tag（WB_KEEP 可覆盖）

# 拉取并重建容器
docker pull ghcr.io/zeek-zhao/devbox:latest
docker compose -p devbox up -d --no-build
```

> 数据不受影响：`/home/dev/data`（bind）与 `devbox-tailscale`（named volume）独立于镜像生命周期；家目录其余内容（插件档案等）随镜像版本重置，升级前如有自定义请先备份或纳入 `config/` 管理。

## 4 DSH 插件升级（动态生成，无需手工改版本）

插件清单只需维护 `config/dsh/plugin-sources.yaml`（包名 / 可选 url / 可选 range）：

```yaml
plugins:
  - name: dsh-session-manager
  - name: dsh-bot-toggle
    url: "https://github.com/.../dsh-bot-toggle-0.4.1.tgz"
  - name: dsh-remote
    range: "^1.6"
```

构建期 `gen-dsh-plugin-list.sh` 自动完成：解析 DSH 的 cordis 版本 → 对每个包调 `plugin-version-match.sh` 取兼容最新版 → 生成 package.json + bundles + 版本矩阵（`plugin-versions.tsv`）。手工排障仍可用：

```bash
plugin-version-match.sh dsh-voice-mode --dsh 0.2.2-rc.5 --cordis 4.1.0   # 输出推荐版本
gen-dsh-plugin-list.sh --dsh-version 0.2.2-rc.5 --out /tmp/dsh --strict  # 预演生成
```

兼容性判定规则（核心库 range / 宿主白名单 / 无 peer fallback-latest）见 `plugin-version-match.sh` 与 `gen-dsh-plugin-list.sh` 头注释。

## 5 回滚

镜像按日期时间 tag 保留于 GHCR（`ghcr.io/zeek-zhao/devbox:YYYYMMDD-HHmm`，`latest` 恒指最新）：

```bash
docker run -d --name devbox ghcr.io/zeek-zhao/devbox:20261128-1919 …   # 用旧 tag 重建即可
```

## 6 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-11-28 | 首版发布（M12） |
