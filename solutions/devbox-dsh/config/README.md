# config/ —— devbox-dsh 配置契约说明（schema 说明，唯一说明源）

> 本文件是 `config/` 的契约说明（docs/16 §10 G-05 交付，2026-12-15）。
> 本方案**无渲染管线**：config/ 文件由 compose/入口**只读挂载直用**，
> 不经渲染器、不生成第二份渲染产物（渲染式唯一源属基座 devbox-ssh 与 mcp-gw 形态）。

## 1 文件清单与消费方

| 路径 | 消费方 | 契约要点 |
|---|---|---|
| `vpn/Caddyfile` | 容器内 Caddy（vpn/gw 路由面） | 全 `{$ENV:default}` 占位（§2）；端口基线漂移见 §4 |
| `dsh/cordis.yml` | cordis 服务面 | 基配置 |
| `dsh/cordis.patch.yml` | cordis（补丁层） | 密钥经 `apiKeyEnv: <环境变量名>` **间接引用**，文件内零明文密钥 |
| `dsh/settings.yaml` | DSH settings | 应用设置 |
| `dsh/plugin-sources.yaml` | 插件源清单 | 插件来源登记 |

## 2 环境旋钮（Caddyfile 占位，勘查 2026-12-15）

| 旋钮 | 默认值 | 语义 |
|---|---|---|
| `{$WEB_PORT:8000}` | 8000 | 对外统一端口（LAN/TS 同一端口面，TLS；Caddyfile:209） |
| `{$SERVE_UPSTREAM_PORT:18081}` | 18081 | tailscale serve 明文回源口（仅共享 netns 内部；Caddyfile:16,:213） |
| `{$MAGPIE_API_BASE:http://127.0.0.1:3425}` | 内嵌兼容路径 | API 上游（v20 D2 起 dsh 栈指向 magpie-gw https 入口；Caddyfile:38） |
| `{$MAGPIE_PANEL_BASE:https://127.0.0.1:8000}` | 内嵌兼容路径 | 面板上游（兼容模式保留内嵌路径；Caddyfile:108 等） |

## 3 凭证红线（G-05 核查结论）

1. **零真实凭证**：2026-12-15 定向扫描本目录（`token/secret/password/apikey/bearer/
   sk-/ghp_/github_pat` 等指纹）仅命中 `maxTokens` 类同名配置项与本 README 的自述行
   （非凭证），无任何真实密钥值。
2. 占位口径：Caddyfile 以 `{$ENV:default}` 占位即模板本体；`cordis.patch.yml` 以
   `apiKeyEnv` 指向环境变量名即占位形态。故本方案**不另设 values.example 渲染模板**
   （无渲染器，占位模板与生产文件合一）——此为 G-05「example 占位模板」在本方案的
   落地口径。
3. 真实密钥只经环境变量 / env 文件注入（不入库）；任何脚本不得新增第二套凭证生成
   逻辑（AGENTS.md §3.6）。

## 4 端口基线漂移（待需求方裁决，登记不改值）

9999（仓库根 docs/02 §6 终版矩阵）/ 8000（本 Caddyfile 与 devbox-ts ts-serve.json 实况）/
8080（部署壳 backup-credentials.sh 硬编码）三值并存；统一基线须需求方 D 批示后全链同步
（GAP-REQ-005 GAP-04，本文件仅登记现状）。

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | 首版：文件清单、环境旋钮、凭证红线与 G-05 落地口径、端口漂移登记 |
