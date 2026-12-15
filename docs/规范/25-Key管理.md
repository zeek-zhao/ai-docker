# magpie-gw Key 统一管理策略（R8 · 2026-12-10）

> v23 整理注记（2026-12-15）：本件原名 key-management.md（顶层 docs/，无编号），v23 顶层文档结构整理时迁入 docs/规范/ 并顺延补齐编号为 25（原名与迁移来源注明于此，git mv 保历史）；内容定位不变，全局口径以 19-Key统一管理规范.md 为准。

> **规范承接注记（2026-12-14）**：本文件定位为 **magpie-gw 域 Key 操作手册层**；
> 全仓 Key（密钥/凭证）统一管理规范见 `docs/规范/19-Key统一管理规范.md`
> （规范层：S1/S2/S3 分级、存放红线、注入口径、轮换四步流程、泄露处置、登记册）。
> 两者互为引用：本文件域内细则（§2/§3 灰度轮换、§4 泄露处置实例、§5 访问口径）
> 继续生效；全局口径冲突时以 docs/规范/19 为准（判定依据：docs/规范/19 §11）。

## 1. Key 分类与存放

| Key | 用途 | 存放位置 | 是否入库 |
|---|---|---|---|
| `web_key`（MAGPIE_WEB_KEY） | 网页面板登录 | 部署宿主 `solutions/magpie-gw/deploy-state.yaml → magpie.web_key` | ❌ 仅本地 |
| `gateway_key`（MAGPIE_GATEWAY_KEY） | OpenAI 兼容 `/v1` 调用（Bearer） | 同上 `magpie.gateway_key`；种入容器后由 magpie 管理 caller-keys（`/data` 卷） | ❌ 仅本地 |
| 模型/供应商 Key（如 zhipu sk-…） | 上游供应商鉴权 | 面板 → 供应商 录入；落 `/data` 卷（MAGPIE_PROVIDERS 环境变量仅作种子） | ❌ 仅本地 |
| MCP 凭据 | MCP 服务鉴权 | 面板 → 设置 → MCP 录入 | ❌ 仅本地 |
| TS_AUTHKEY | Tailscale 节点加入 | `deploy-state.yaml → tailscale.authkey`（一次性，用后失效） | ❌ 仅本地 |

原则：**所有 Key 只存部署宿主本地（deploy-state.yaml / magpie /data 卷），永不写入仓库与文档**；仓库只保留 `deploy-state.yaml.example` 占位。

## 2. 测试与正式区分

- 命名前缀：测试 `test-`、正式 `prod-`（如 `test-gw-2026Q4`、`prod-gw-main`）。
- 测试 Key：允许更短轮换周期（≤30 天），仅用于联调；泄露即删。
- 正式 Key：轮换周期 ≤180 天；轮换采用「新增并行 → 切流量 → 删旧」灰度流程。

## 3. 轮换流程（以 gateway_key 为例）

1. 面板（或 `/data` caller-keys）新增新 Key（`prod-gw-<日期>`），旧 Key 保留；
2. 更新各调用方 base_url 不变、仅换 Bearer，验证 `/v1/models` 200；
3. 全部调用方切换后删除旧 Key；
4. 同步更新宿主本地 `deploy-state.yaml` 并重建容器使 env 生效（`./deploy-up.sh up -d`）。

## 4. 泄露处置

- 立即删除涉事 Key 并换新（第 3 节流程）；
- 检查 magpie 使用日志定位调用来源；
- 若为仓库误提交：除删除 Key 外，必须视同已泄露（GitHub 历史仍可见），按已泄露轮换，并用 `git filter-repo` 清理历史（需仓库管理员执行）。

## 5. 访问口径（2026-12-10 用户批示）

- 本地：`http://127.0.0.1:8000`（仅回环，免 TLS）；
- 外部：一律 TS `https://100.91.201.123` / `https://magpie-ts`（自签证书）；
- 宿主 80/443 不对外发布。
