# MCP 与模型的配置及使用文档（mcp-and-models · v1.0 · 2026-12-10）

## 1. 范围
本文说明 magpie-gw 的模型接入（OpenAI 兼容 /v1）与 MCP 接入的配置与使用方法；Key 的位置与分类见 `docs/access-and-keys.md`。

## 2. 模型配置与使用

### 2.1 通用 OpenAI 兼容客户端
| 配置项 | 值 |
|---|---|
| base_url | `https://110.242.68.66:8000/v1`（本机/LAN）或 `https://<TS的IPv4>/v1`、`https://<TS域名>/v1`（TS） |
| api_key | gateway_key（`deploy/deploy-state.yaml → magpie.gateway_key`） |
| 模型 id | 网关 `/v1/models` 返回为准；our-free-model 通道须用规范 id `our-free-model/<原id>`（别名仅显示用） |

```bash
curl -sk https://110.242.68.66:8000/v1/models -H "Authorization: Bearer $GWKEY"
curl -sk https://110.242.68.66:8000/v1/chat/completions -X POST \
  -H "Authorization: Bearer $GWKEY" -H "Content-Type: application/json" \
  -d '{"model":"our-free-model/kilo-auto/free","messages":[{"role":"user","content":"reply OK"}],"max_tokens":8}'
```

### 2.2 当前可用模型（2026-12-10 实测 10/23）
kilo-auto/free、openrouter/free、recursive/flint-v1.1:free、reflection/beam-contributor、liquid/lfm-3-1.7b:free、meta/muse-ember-1.1:free、nvidia/nemotron-3.5-lightning:free、nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free、nvidia/nemotron-3.5-super-vl:free、nvidia/nemotron-3-ultra-550b-a55b:free（慢 ~3min）。
> 免费通道额度动态变化，以 `tools/runtime/test-models.sh` 实测为准；8 个 `*-free` 简名通道额度耗尽待恢复，恢复后自动可用。

### 2.3 上游供应商 Key（如 zhipu）
面板 → 供应商 录入（落 /data 卷，仅本地）；`deploy-state.yaml → magpie.providers` 仅作首启种子。

### 2.4 pi 命令行（R4 测试工具）
```bash
# 容器内已装 pi-coding-agent 0.73.1（重建容器后需重装：npm i -g @mariozechner/pi-coding-agent）
docker exec magpie-gw pi -p --provider magpie --model our-free-model/kilo-auto/free "reply OK"
# provider 配置持久于 /config/home/.pi/agent/models.json（provider magpie → http://127.0.0.1:3425/v1）
```

## 3. MCP 配置与使用

### 3.1 服务端（面板录入）
1. 打开面板（任一访问地址，web_key 登录）→ 设置 → MCP；
2. 添加 MCP 服务：填服务地址、传输方式与凭据（MCP Key；凭据仅存本地 /data 卷）；
3. 面板内可即时启用/停用各 MCP 服务。

### 3.2 客户端侧
- 经网关地址访问模型时，MCP 工具由 magpie 会话侧生效；外部 OpenAI 兼容调用若需 MCP 工具，请在面板对应 Agent/会话内启用。
- MCP 连通性测试：面板对应服务旁的状态指示；CLI 深测可后续通过 pi 的 MCP 扩展（`pi install`）进行（待扩展项）。

## 4. 排障
| 现象 | 处置 |
|---|---|
| /v1 401 | Bearer 未用 gateway_key 或 Key 已轮换 |
| 模型报「Free usage limit reached」 | 上游免费额度耗尽，换清单内其他模型 |
| 证书告警 | 信任 Caddy internal CA（见 access-and-keys §5） |

## 修订历史
| 版本 | 日期 | 说明 |
|---|---|---|
| 1.0 | 2026-12-10 | 首版（M5 需求） |
