# WP-005 DSH 与 Magpie 升级方案（构建期 + 运行期）

> 文档编号：WP-005 · 版本：v1.0 · 日期：2026-12-03 · 作者：zeek.zhao（AI 维护） · 状态：已发布
> 修订历史
> | 版本 | 日期 | 变更 | 批准 |
> |---|---|---|---|
> | v1.0 | 2026-12-03 | 初版：DSH/Magpie 升级通道对照 + Magpie 镜像化策略 | zeek.zhao |

## 1. 目的与范围

梳理 DSH 与 Magpie 两条升级通道（构建期版本固化 + 运行期升级能力），统一到"版本可追溯、可复现"的原则。对应 WP-004 需求④。

## 2. 升级通道对照

| 维度 | DSH | Magpie |
|---|---|---|
| 构建期版本来源 | npm `@deepseek-ai/dsh@latest` → 解析具体版本（ARG `DSH_VERSION`） | 官方镜像 `ghcr.io/yetone/magpie:<版本>`（ARG `MAGPIE_VERSION`，默认 0.1.5473） |
| 二进制落位 | `dsh-build` 阶段装 CLI → COPY 进 final 的 nvm node | `magpie-src` 阶段 FROM 官方镜像取静态 `/magpie` → COPY 进 final |
| 版本可追溯 | `/opt/devbox/versions.json` 的 `dsh_version` + 镜像 LABEL `dsh.version` + tag `workbuddy:dsh-<V>-<时间戳>` | `versions.json` 的 `magpie_version` + LABEL `magpie.version` + 构建清单 magpie 字段 |
| 插件清单 | `gen-dsh-plugin-list.sh` 从 `plugin-sources.yaml` 动态生成（cordis peer 匹配） | `gen-magpie-plugin-list.sh` 从 `plugin-sources.yaml` 动态生成（`--magpie` 匹配，回退 npm latest） |
| 插件内置项保护 | M34：`CORE_BUNDLES` 前置注入（7 项） | url 型/off/options 项原样保留，条目数校验 |
| 运行期升级 | `upgrade.sh` 走 npm latest + 插件匹配 + 重启 dsh web | `upgrade.sh` **只探测提示**（不直接替换二进制），需重建镜像 |
| 运行期为何不同 | DSH 是 npm 全局包，运行期可就地 `npm install -g` 升级 | Magpie 二进制来自构建期镜像，运行期替换会导致版本漂移、不可追溯 |

## 3. Magpie 镜像化决策（WP-004 v1.1）

### 3.1 为什么不用官方镜像的 `serve` 入口直接跑容器

官方镜像 `ENTRYPOINT=["/magpie"] CMD=["serve"]`，暴露 3425（网关）/3430（面板），数据落 `/config`。但 devbox 是**单容器 All-in-One 架构**：

- 鉴权链依赖 Caddy `forward_auth` → auth-gate（127.0.0.1:9090）统一会话；
- Magpie 以 `magpie web --addr 127.0.0.1:3430` 运行（面板 + 3425 网关），由 Caddy 反代 `/magpie/` 与 `/v1/*`；
- DSH 通过 3425 网关供给模型，插件骨架（`~/.config/magpie/plugins`）随 dev 用户落位。

改为独立容器会牵动端口映射、鉴权、插件、DSH 供给链，风险高。因此采用**从官方版本镜像提取静态二进制、注入 devbox 单容器**的方式：既享受官方镜像的版本化/可复现，又保持现有架构不变。

### 3.2 版本 tag 策略

- 官方镜像有版本 tag（`0.1.5473` 等，无 `v` 前缀），**直接引用**，不再"拉 latest 打 tag"。
- 升级 = 改 `MAGPIE_VERSION`（或构建脚本 `MAGPIE_VERSION=` 环境变量）→ `WB_TARGET=final` 全量重建 → 打版本标签 → 推基座。
- 历史版本 tag 保留最近 3 个（与 DSH 一致）。

## 4. 升级操作 SOP

### 4.1 Magpie 升级（改版本重建）

```bash
# 1) 探测最新版本
solutions/devbox/tools/upgrade.sh --check

# 2) 指定新版本全量重建（会重新从官方镜像 COPY magpie 二进制）
cd develop/devbox/workbuddy
MAGPIE_VERSION=<新版本> WB_TARGET=final ./scripts/build-workbuddy.sh

# 3) 验证版本落位
docker run --rm workbuddy:latest magpie --version
docker run --rm workbuddy:latest cat /opt/devbox/versions.json
```

### 4.2 DSH 升级（运行期或重建均可）

```bash
# 运行期：容器内就地升级 + 插件匹配 + 重启
docker exec workbuddy-devbox upgrade.sh

# 构建期：全量重建（自动解析 DSH latest）
cd solutions/devbox && ./scripts/build.sh
```

### 4.3 插件清单刷新（维护期工具）

```bash
# 从 plugin-sources.yaml 重新解析每个插件最新兼容版本，落位到 config/magpie/
cd solutions/devbox
./tools/gen-magpie-plugin-list.sh --magpie-version 0.1.5473
# DSH 同理
./tools/gen-dsh-plugin-list.sh --dsh-version <版本> --out /tmp/dsh-gen
```

## 5. 版本探测命令速查

| 项 | 命令 |
|---|---|
| Magpie 官方最新 | `curl -fsSL https://api.github.com/repos/yetone/magpie/releases/latest \| grep tag_name` |
| Magpie 镜像 tag 存在性 | `docker manifest inspect ghcr.io/yetone/magpie:<版本>` |
| DSH 最新 | `npm view @deepseek-ai/dsh dist-tags.latest` |
| Tailscale 最新 | `curl -fsSL 'https://pkgs.tailscale.com/stable/?mode=json' \| grep Version` |

## 6. 变更登记

每次升级须更新本文件附录版本记录、镜像构建清单，并同步 `versions.json`/LABEL 校验结果。
