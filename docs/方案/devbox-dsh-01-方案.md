# 01 · devbox-dsh 方案总览
> v23 整理注记（2026-12-15）：本件自顶层 docs/ 由 devbox-dsh-01-方案 更名迁入 devbox-dsh-01-方案.md（git mv 保历史）。

> 定位：本件为方案「理想态」（只写理想方案）；现实与方案的出入登记于 docs/方案/devbox-dsh-02-现实差异.md（缺位，按 docs/规范/23-方案文档管理规范.md 补骨架）。

> **v22 上收注记（2026-12-15）**：本文件自 solutions/devbox-dsh/docs/01-方案总览.md 整体上收至顶层 docs/ 并按 docs/规范/22-解决方案命名与布局规范 改名。内容未改写。

> 版本 v1.1 · 2026-12-15 · 状态：生效
> 关联：AGENTS.md（仓库规范）、docs/方案/devbox-dsh-03-验证记录.md、docs/方案/devbox-dsh-04-变更记录.md、`solutions/devbox-ssh/`（基座）、`solutions/devbox-gw/`（Tailscale sidecar）、`solutions/mcp-gw/`（Magpie/四站 MCP 独立网关）、仓库根 docs/规范/16（§10 G-04 本件为首版交付）

## 1 范围

本文定义 devbox-dsh 方案（DSH 应用层）的架构、配置契约与安全边界。本方案是 v19 RF
devbox 拆分后的 DSH 差量收敛目录：基座/服务面/部署编排面在 `solutions/devbox-ssh`，
Tailscale sidecar 在 `solutions/devbox-gw`，本方案只承载 DSH 应用层差量
（DSH 钩子真身、DSH 配置、DSH 专属工具与测试）。

## 2 架构

### 2.1 镜像依赖链（彼此只能有镜像依赖）

```
devbox-ssh (core→toolchain→base→ssh)
   └─ devbox-gw   :FROM devbox-ssh:ssh (digest 固定)
   └─ devbox-dsh :FROM devbox-ssh:ssh (digest 固定)
```

### 2.2 两容器拓扑（v20 D2 起）

```
宿主 ──> devbox-gw（netns 提供者，持端口发布面）
           ↑ network_mode: "service:devbox-gw"
         devbox-dsh（DSH 应用层，与 ts 共享网络栈）
              ├─ Caddy（config/vpn/Caddyfile，TLS 终结 + 路由面）
              ├─ cordis（DSH 服务面，配置见 §3）
              └─ magpie 面（v20 D2 起改走 magpie-gw 栈：
                 kit values 注入 magpie_gw.{url,usage_key,panel_base}；
                 兼容模式保留内嵌路径）
```

- 目录内容：`entrypoint.d/` 钩子真身（`60-dsh`/`45-gw`/`70-tailscale` 覆盖基线桩）、
  `90-smoke` 全探测覆盖版、DSH 配置、两容器 compose、bats 全套、DSH 专属工具。
- ts 联动：`70-tailscale.sh` 消费 TS 环境面并调用首页渲染函数（函数 owner 现在上游
  devbox-ssh，迁移归 GAP-REQ-005 GAP-01/T-19 域，未发生）；tailscale serve 回源
  Caddy `{$SERVE_UPSTREAM_PORT:18081}` 明文口。

## 3 配置契约（无渲染管线，直挂消费）

本方案 config/ 不经渲染器：文件由 compose/入口**只读挂载直用**（渲染式唯一源属
基座 devbox-ssh 与 mcp-gw 形态）。逐文件契约与占位口径见 `config/README.md`（唯一说明源）：

| 路径 | 消费方 | 要点 |
|---|---|---|
| `config/vpn/Caddyfile` | 容器内 Caddy | 全 `{$ENV:default}` 占位；端口基线漂移（9999/8000/8080）待需求方 D 批示（GAP-REQ-005 GAP-04） |
| `config/dsh/cordis.yml` | cordis | 基配置 |
| `config/dsh/cordis.patch.yml` | cordis | 补丁；密钥经 `apiKeyEnv` 环境变量间接引用，禁明文 |
| `config/dsh/settings.yaml` | DSH settings | — |
| `config/dsh/plugin-sources.yaml` | 插件源 | — |

## 4 安全边界

1. 凭证零硬编码：config/ 定向扫描（2026-12-15，docs/规范/16 §10 G-05 核查）零真实凭证；
   真实密钥只经环境变量 / `apiKeyEnv` 间接引用注入，`values.yaml` 类真实值文件不入库。
2. 暴露面：对外统一走 `{$WEB_PORT:8000}`（LAN/TS 同一端口面，TLS）；serve 明文回源
   `{$SERVE_UPSTREAM_PORT:18081}` 仅共享 netns 内部可达。
3. magpie 面外移 magpie-gw 栈后，本容器不再承载面板/网关直连公网面。

## 5 部署与运维

- 编排事实源：`docker-compose.yml`（两容器：devbox-gw + devbox-dsh）；
  本地一键部署面在 `develop/devbox/local/`（v20 D2 起编排两容器，Magpie 由 magpie-gw 栈承担）。
- 构建：`bash scripts/build.sh`（或 `LAYER=dsh bash scripts/build.sh`）；
  分层引擎 `common/layered-image-build/`（全方案共用）。
- 校验：`bash layered/verify.sh dsh <tag>`。
- CI：`.github/workflows/devbox-dsh-build.yml`（构建 + verify 门禁 + 滚动别名 + retention）；
  镜像 `ghcr.io/<org>/devbox-dsh:{dsh-<hash12>,latest,<yyyyMMdd-HHmm>}`。
- 测试：`bash tests/run-tests.sh <容器名>`（默认 9 文件容器矩阵；需运行中容器；
  矩阵与用例清点见 `tests/MATRIX.md`；ts-lan.bats 已迁 `solutions/devbox-gw/tests/`）。

## 6 svc 使用简章（v24 · 决议 D）

> v24 共用框架（入口/动作矩阵/services.yaml 派生/插件机制/退出码契约）详见 devbox-gw-01-方案.md §8；本节只记本方案差异点。事实源：`solutions/devbox-dsh/deploy/svc.d/dsh.sh`。

- **服务清单**：services.yaml 派生条目 `dsh`（容器 devbox-dsh；网络栈共享 devbox-gw TS 容器 netns，D1 决议沿用）。
- **插件差异点（dsh.sh）**：status 覆盖 = 默认 compose ps/容器健康 + 容器内上游 `/login` 探针双检（`https/http 127.0.0.1:${DEPLOY_DSH_PORT:-8443}/login`，200/30x 过，与 compose healthcheck 同口径）；test 覆盖 = 默认自检 + profile 提示（cordis.yml 补丁树变更不随 test 生效，需重启容器内 dsh 进程后复测）；help 正文记上游探针、profile 渲染说明与凭证口径（问卷 DEPLOY_*，.env 0600，勿容器内落盘 secret）。
- **常用口径**：`cd <部署目录> && bin/svc dsh status|test|logs`；自检分级与 results.json 契约见 devbox-gw-01-方案.md §9。

## 7 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | 首版：两容器架构、无渲染管线配置契约（指向 config/README.md）、安全边界、部署运维链（docs/规范/16 §10 G-04 交付） |
| v1.1 | 2026-12-15 | v23 整理：自顶层 docs/ 更名迁入 docs/方案/（原 01-方案总览 → 01-方案），加「理想态」定位行 |
| v1.2 | 2026-12-16 | v24 SV-5 落档：新增 §6 svc 使用简章（dsh 服务条目 + dsh.sh 插件差异点）；原 §6 修订历史顺延 §7 |
