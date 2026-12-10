# 访问与 Key 使用说明（access-and-keys · v1.0 · 2026-12-10）

## 0. 网关 Key 三把制（v3 · 2026-12-10 批示）

| Key | 用途 | 生成前缀 |
|---|---|---|
| `gateway_key_deploy` | 部署测试 | deploy- |
| `gateway_key_usage` | 正常使用主 Key（远端 DSH 同值） | usage- |
| `gateway_key_dev` | 开发 | dev- |

三把 Key 同一入口生效（Caddy 入口任一命中放行），便于审计与单独轮换。

## 1. 范围
本文说明 magpie-gw 的三类 Key 与四类访问地址的对应关系及用法；MCP/模型的具体配置见 `docs/mcp-and-models.md`，轮换与泄露处置见 `docs/key-management.md`。访问信息完整速查以 `备份仓 zeek-zhao/backup → magpie-gw/<主机短名>-<YYYYMMDD-HHmm>.yaml` 为准（仅本地）。

## 2. 访问地址

| 地址 | 场景 | 证书 |
|---|---|---|
| `https://10.22.67.213:8000` | 部署宿主机本机 / 局域网（出网口 eno1，网段 10.22.67.0/24） | Caddy 自签，浏览器首次访问需信任一次 |
| `https://100.91.201.123` | Tailscale 网内（IPv4） | 同上 |
| `https://magpie-ts` | Tailscale 网内（MagicDNS 域名） | 同上 |
| `https://127.0.0.1:8000` | 仅部署宿主机本机 | 同上 |

全部入口仅 HTTPS；端口 8000（LAN 发布）与 443（TS netns 内）。

## 3. 三类 Key

| Key | 用途 | 在哪里拿 | 用在哪里 |
|---|---|---|---|
| **web_key**（网页访问 Key） | 网页面板登录 | `deploy/deploy-state.yaml → magpie.web_key`；备份文件 credentials 节 | 浏览器打开任一访问地址后，登录框输入 |
| **gateway_key_usage**（模型调用 Key） | OpenAI 兼容 `/v1` 接口 Bearer | `deploy/deploy-state.yaml → magpie.gateway_key_usage` | 任何调用 `/v1/chat/completions`、`/v1/models` 的客户端；pi 的 `~/.pi/agent/models.json` |
| **MCP Key**（MCP 凭据） | MCP 服务鉴权 | 面板 → 设置 → MCP 中录入与查看 | MCP 客户端连接网关 MCP 时使用；无独立静态 Key 文件 |

## 4. 用法示例

```bash
# 面板：浏览器 https://10.22.67.213:8000 → 输入 web_key
# 模型清单
curl -sk -H "Authorization: Bearer <gateway_key_usage>" https://10.22.67.213:8000/v1/models
# 模型对话
curl -sk -X POST https://10.22.67.213:8000/v1/chat/completions \
  -H "Authorization: Bearer <gateway_key_usage>" -H "Content-Type: application/json" \
  -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"hi"}]}'
```

## 5. 常见问题
- 证书告警：自签 CA（Caddy internal CA），信任一次即可；证书与信任关系持久于 `caddy-data` 卷。
- 裸 IP 无 SNI：已由 Caddy `default_sni` 兜底，IP 直访可用。
- 鉴权 401：检查所用 Key 与入口匹配（面板用 web_key；`/v1` 用 gateway_key_usage）。

## 修订历史
| 版本 | 日期 | 说明 |
|---|---|---|
| 1.0 | 2026-12-10 | 首版（M5 需求） |
