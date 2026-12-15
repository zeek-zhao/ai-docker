# devbox-gw 方案总览

> v23 整理注记（2026-12-15）：本件自顶层 docs/ 由 devbox-gw-01-方案 更名迁入 devbox-gw-01-方案.md（git mv 保历史）。

> 定位：本件为方案「理想态」（只写理想方案）；现实与方案的出入登记于 docs/方案/devbox-gw-02-现实差异.md（v23 新建）。

> 文档编号：DEVBOX-TS-01 · 版本：v1.2 · 日期：2026-12-15 · 作者：zeek.zhao（AI 执行） · 状态：v22 上收改版（自方案 README/使用手册提炼精简）

## 1 范围与定位

本方案为 **Tailscale sidecar 镜像**（devbox-gw）：以 sidecar 形态承载 Tailscale 私网接入，与主容器共享 netns。两种写法：

| 写法 | 形态 | 说明 |
|---|---|---|
| 甲 | `solutions/devbox-gw/docker-compose.yml` | 独立部署样例（**非宿主编排事实源**，形态声明 GAP-05，2026-12-15；编排统一随 REQ-004 拍板） |
| 乙 | 主容器 `devbox-dsh` 的 docker-compose.yml | 宿主栈事实源写法：主容器以 `network_mode: "service:devbox-gw"` 挂接 ts 容器；端口发布在 ts 侧（WEB_PORT 默认 8000、SSH_PORT 2222→22）；ts 侧现用官方 tailscale nightly 副本镜像 + NET_ADMIN + /dev/net/tun + TS_USERSPACE=false + tailscale-state 卷 |

上游镜像链：FROM devbox:ssh（layered layers.yaml `from_external` / SSH_IMAGE_REF，digest 固定）。

## 2 目录结构与镜像内容

- `ts-serve.json`（+ example）：serve 配置文件轨（443 → 127.0.0.1:8000、AllowFunnel false）。
- `ts-entrypoint.sh`：容器入口（ENTRYPOINT）。
- `env.example`、`docker-compose.yml`、`Dockerfile.gw`。
- `ts-entrypoint.d/`：检测钩子（文件轨失效时 CLI 轨兜底）。
- `layered/`：staging `common-ts` + credentials（不入库）。
- `build.sh`：薄壳，委托 `common/layered-image-build`（LAYER=ts bash scripts/build.sh）。
- `tools/runtime/`：ts-cleanup / ts-extract-hosts（薄壳转发 /opt/devbox/common/ts/）。
- `tests/`：镜像内 bats。

镜像内容边界：tailscale 1.106.4 stable 二进制（下载 4 次重试）、ts-entrypoint.sh 入口、/opt/devbox/ts/config/ts-serve.json、ts-cleanup、common/ts 工具链 8 件、credentials.sh；上游 ssh 层边界保留（entrypoint.sh / auth-gate / 检测钩子）。主容器侧真钩子 = devbox-dsh 的 entrypoint.d/70-tailscale.sh 等（100.x → MagicDNS PTR → 写 /run/devbox/dsh/ts-hosts）。

## 3 构建与 CI

- 构建：`LAYER=ts bash solutions/devbox-gw/build.sh`；staging 组装 common/ts 10 件 + credentials.sh；产出内容寻址 tag `devbox-gw:ts-<hash12>`（实测 ts-937a612dc7f8）；ENV PATH=/opt/devbox/common/ts。
- 遗留登记：真实 docker 构建与 hadolint 门禁待 CI 接入；devbox-gw-build.yml paths 过滤未含 common/ts/**（上游变更不触发 ts 构建，待补）。

## 4 凭证注入链（KEY-03）

- **TS_AUTHKEY** 三级回退：环境变量 → `TS_AUTHKEY_FILE` → `~/.config/devbox/tailscale-authkey`。
- **API Key** 归一名 `cred_ts_api_key`（TS_API_KEY → TS_API_KEY_FILE → KEY_FILE 兜底）；`tests/ts-credentials.bats` 9 用例，含 secret-scan。

## 5 serve 双轨（GAP-06）

（v23 整理：本节原「serve 双轨现状」内容已拆出至 devbox-gw-02-现实差异.md §1 D-01，本件只留指引；单轨化裁决随镜像升版统一处理。）

## 6 测试与验证

29 用例全绿：ts-common 9 / ts-entry 4 / ts-credentials 9 / ts-lan 7（TL2–TL7 环境性 SKIP，镜像/CI 仅跑 TL1）；ts-lan.bats 自 devbox-dsh 迁入（GAP-02，e5cb647）。验证记录：docs/方案/devbox-dsh-03-验证记录.md。

## 7 差距与文档索引

| 条目 | 状态 |
|---|---|
| GAP-01 渲染函数迁移（自 devbox-ssh gen-homepage-yaml / gen-services-md；宿主 70-tailscale.sh 直调，T-19 域） | 待办（docs/GAP/GAP-005-devbox-gw-差距与待办.md） |
| GAP-05 compose 形态统一 | 待 REQ-004 拍板（原 GAP-REQ-005，v22 改号） |
| GAP-08 方案内 docs 族 | 已按 v22 上收决策落定（本文件与 docs/使用手册/ 即终态） |
| GAP-02 ts-lan 迁移 | 已完成 |
| 使用手册 | docs/使用手册/devbox-gw-使用手册.md |
| 变更记录 | 方案 README §修订历史（README 本体保留于方案目录） |

## 8 修订历史

| 版本 | 日期 | 作者 | 说明 |
|---|---|---|---|
| v1.1 | 2026-12-15 | zeek.zhao | v22 上收改版：自 README/使用手册提炼精简为方案总览（docs/规范/16 §10 G-07 README v1.0 为素材底版） |
| v1.0 | 2026-12-15 | zeek.zhao | README 首版（G-07 交付） |
| v1.2 | 2026-12-15 | zeek.zhao | v23 整理：自顶层 docs/ 更名迁入 docs/方案/（原 01-方案总览 → 01-方案），加「理想态」定位行 |
