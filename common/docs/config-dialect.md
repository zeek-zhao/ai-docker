# 配置键名方言登记（CFG-2 · 批次一）

| 条目 | 内容 |
|---|---|
| 文档性质 | 技术库登记件（common/docs/，工程说明体；docs/13 文档族仍为权威） |
| 依据 | docs/13.2 §4.5、§6.1 方言注；docs/tasks/T-11-commonlib-batch1.md 批次一 #1 |
| 登记对象 | `solutions/devbox-ssh/lib/config-lib.sh`（10778 B，v21 内嵌副本，源自 common/config-lib.sh v20-P2） |
| 勘查方法 | 2026-12-14 逐行 diff（`common/config-lib.sh` vs 副本，忽略行尾空白）＋行号核对 |
| 状态 | 已登记（2026-12-14，T-11 批次一 CFG-2）；消除随副本收敛（docs/13.1 §8 副本-2，**和解待拍板**） |

## 1 登记范围与不改变的事实

1.1 本文件只登记方言事实，不修改任何实现；「方言」定义见 docs/13.2 §3（方案内副本对 common 契约的已知增量，和解收敛前不进入 common 契约）。

1.2 devbox-ssh v21 运行时配置（`/etc/devbox/config.yaml`，方案 AGENTS 口径第 1 条）与本副本无关：v21 工具族（config-push/config-fetch）经 `lib/` 前置加载本副本，仅服务备份仓通道；两套 schema 不互通。

## 2 配置键名差异表（副本 schema 及键迁移映射）

2.1 副本 cfg_migrate_legacy 渲染的目标 schema 键（与 common 版同段共有，非独有分叉；docs/13.2 §4.5 所指）：

| 旧态键（gw-state 形态） | 迁移目标键（副本渲染 schema） | 副本位置 |
|---|---|---|
| `tailscale.authkey` | `deploy.authkey` | 副本 :135、:162-175（PyYAML 路径）、:191-237（awk 路径） |
| `tailscale.api_key` | `deploy.ts_api_key` | 同上 |
| `access.ts_ipv4` / `tailscale.ts_ipv4` | `access.ts_ipv4` + `tailscale.ts_ipv4`（双写） | 同上 |
| `tailscale.node_name` | `tailscale.node_name` + `access.ts_name`（`https://<node>`） | 同上 |
| `images.http_proxy` / `images.https_proxy` | `deploy.http_proxy` / `deploy.https_proxy` | 同上 |
| `images.magpie_image` / `images.caddy_image` / `images.npm_registry` | `deploy.images.{magpie,caddy,npm_registry}` | 同上 |
| `magpie.{providers,console,redact}` | `deploy.magpie.{providers,console,redact}` | 同上 |

2.2 副本渲染 schema 顶层键：`meta(host/generated/generator/lan_ip/web_port)`、`access{ts_ipv4,ts_name,lan,scheme,cert}`、`services`、`ports{https_lan,https_ts,gateway_raw,panel_raw}`、`credentials{web_key,gateway_key_deploy,gateway_key_usage,gateway_key_dev,help_user,help_pass}`、`tailscale{node_name,ts_ipv4}`、`usage{panel,backup}`、`deploy{authkey,ts_api_key,http_proxy,https_proxy,images.*,magpie.*}`——与 common 版 cfg_migrate_legacy 输出 schema 一致。

## 3 副本独有分叉（2026-12-14 diff 实测，三点）

| # | 分叉点 | 副本（devbox-ssh lib/config-lib.sh） | common 正源（common/config-lib.sh） |
|---|---|---|---|
| 1 | `cfg_set` 降级路径 | 仅 PyYAML 就地写，失败只给手工指引 | v20-P4.2k：PyYAML 失败先走 sed 两级键降级（`a.b` 形态），仍失败才给手工指引，且 stderr 附 PyYAML 诊断摘录 |
| 2 | `detect_host_work` | **缺失** | 在（宿主 WORK 三级探测） |
| 3 | `kit_autowire` | **缺失** | 在（kit 裸跑自适配，五入口统一调用） |

3.1 其余逐行一致（cfg_dir/cfg_resolve/cfg_link/_cfg_lookup/cfg_get/cfg_migrate_legacy 六件与 common 版同文，忽略行尾空白）。

3.2 处置：三点分叉均随副本收敛（docs/13.1 §8 副本-2）一并消除；收敛前 v21 工具族不得依赖副本新增 common 能力（现无依赖，勘查属实——config-push/config-fetch 仅用 bk_* 与 cfg_get 族）。

## 修订历史

| 版本 | 日期 | 说明 | 编制/修订 |
|---|---|---|---|
| v1.0 | 2026-12-14 | 首版（T-11 批次一 CFG-2）：键迁移映射表、渲染 schema 键清单、三点独有分叉 diff 登记 | zeek.zhao（AI 代编） |
