# 19-Key统一管理规范

> v23 整理注记（2026-12-15）：本件自顶层 docs/ 迁入 docs/规范/（原名与编号保留，git mv 保历史）。

| 项目 | 内容 |
|---|---|
| 文档编号 | 19 |
| 版本 | v1.1 |
| 日期 | 2026-12-14 |
| 状态 | 生效 v1.1（2026-12-14 轮换周期三档制已拍板回填；负责人归属等其余待确认项仍在） |
| 编制 | zeek.zhao |

> **脱敏声明**：本文为全仓 Key（密钥/凭证）登记与规范文档，**全文不含任何真实密钥值**。
> 涉及具体值处一律以 `<masked>` 表示，或注明「见本地凭证文件 / 备份仓 / 面板」。

---

## 1 范围

### 1.1 适用范围

本规范适用于 `ai-docker-main` 仓库全部方案（`solutions/<方案ID>/`）与部署配套目录
（`develop/<方案ID>/<子域>/`）中产生、使用、流转的**全部 Key**，包括：

- 用户/部署凭证（面板登录、门户密码、SSH 密钥、Tailscale 凭证、VPN 参数等，分级 S1）；
- 服务间凭证（网关互调 Key、反代鉴权 Key 等，分级 S2）；
- CI/自动化凭证（GitHub Actions secret、workflow 内置 token、git 推送凭证等，分级 S3）；
- 备份仓访问凭证（私有备份仓 token 及其解析链，见 §5.5）。

本规范是**规范层**文档：定义分类分级、存放红线、注入口径、轮换流程、泄露处置与
登记册维护规则；各方案域内的 Key 操作细则（如 magpie-gw 域）以操作手册层文档承接，
见 §11。

### 1.2 不适用范围

- 不规定具体 Key 的**值**（值只存在于不入库文件、备份私有仓或面板中）；
- 不覆盖仓库外第三方平台自身的账号安全策略（仅登记其签发的凭证在本仓的用法）；
- 不涉及上游开源软件自身的许可证与供应链问题。

### 1.3 勘查基准

本文 Key 登记册（§5）基于 **2026-12-14** 对当前仓库 HEAD 的全量勘查
（`rw_read_file`/`rw_search` 取证，证据索引见附录 A）。仓库后续变更须按 §10 同步登记册。

## 2 规范性引用文件

- `AGENTS.md` §3.4（token 一律走环境变量，使用 fine-grained token，禁止入库、禁止写进日志）、§3.5（诚实性）、§3.6（配置单一来源：`config/values.yaml` 不入库 + `config/profiles/*.env`，渲染清单 `config/manifest.yaml`，统一 `tools/runtime/credentials-lib.sh`）
- `docs/规范/00-文档管理规范.md` §3（术语）、§5（ISO 文档格式）、§6.4（未确认决策标「待确认」）、§9.3（活跃口径文档不入档）
- `docs/规范/01-镜像管理规范.md` §11.2（gc-tags 清理 user PAT 口径）
- `docs/规范/13.1-备份与快照库.md` §3（备份仓定义：私有仓 main 分支、方案名分目录）、§6.1（备份 token 四级解析 `bk_token_resolve`）
- `docs/规范/13.2-配置渲染与校验库.md` §4.5（凭证注入通道：`credentials-lib.sh` / `BK_TOKEN_FILE` / `TS_API_KEY_FILE`）
- `docs/规范/13.4-TS运维脚本库.md`（Tailscale Admin API 双口径：Basic / Bearer）
- `docs/规范/13.5-CI封装与ghcr规范.md`（ghcr 登录两口径与 username=token 属主红线）
- `docs/规范/15-通用一键还原设计规范.md`（还原流程中的凭证取回口径）
- `docs/规范/16-代码解决方案设计规范.md` §6.2（`config.backup` 三元组样板）、方案验收与发布门禁口径
- `docs/规范/18-devbox-stack移除方案.md`（devbox-stack 退役状态）
- `docs/规范/25-Key管理.md`（magpie-gw 域 Key 操作手册层，见 §11）
- `docs/使用手册/devbox-ssh-使用手册.md`（values.yaml 唯一事实源与严禁提交清单）
- `config/manifest.yaml`（渲染清单：凭证渲染目标与权限）
- `.gitignore`（values.yaml 等明文凭证文件的入库拦截边界）

## 3 术语和定义

| 术语 | 定义 |
|---|---|
| Key | 本文中密钥与凭证的统称：密码、token、API key、私钥、一次性链接令牌等一切具备鉴权能力的秘密值 |
| S1 / S2 / S3 | Key 分级，见 §4 |
| 登记册 | 本文 §5 的 Key 登记表；新 Key 上线前必须先在此登记（§10） |
| 唯一源 | 某域内某 Key 的唯一事实存放文件（如 devbox 的 `config/values.yaml`、magpie-gw 的 `deploy/config.yaml`），不入库 |
| 不入库 | 文件仅存部署宿主本地或备份私有仓，被 `.gitignore` 拦截或位于 gitignore 拦截目录，禁止出现在任何入库内容中 |
| 备份仓 | `github.com/<owner>/backup` 私有仓（main 分支，方案名分目录），凭证异地副本的唯一去处（docs/规范/13.1 §3） |
| 注入方式 | Key 从存放位置进入运行时的方式：compose env / compose file 挂载 / CI secret / manifest 渲染器 / 面板录入 / tmpfs 渲染 |
| 轮换 | 生成新值→注入→验证→失效旧值的完整流程（§8.1） |
| 灰度轮换 | 新旧 Key 并行期内的滚动切换（key-management.md §2/§3 口径） |
| revoke-制 | 不设固定轮换周期，凭证一次性使用后失效或用毕主动吊销的管理方式 |
| 泄露 | Key 出现于本规范允许的存放位置之外，包括误入库、误入日志、误入聊天/文档/截图等（§9） |

## 4 Key 分类分级

### 4.1 分级定义

| 级别 | 名称 | 定义 | 典型示例 |
|---|---|---|---|
| S1 | 用户/部署凭证 | 供人使用或决定部署面入口的凭证：面板登录、门户密码、SSH 密钥、Tailscale 凭证、VPN 参数、DSH 链接令牌 | devbox 面板 web_key、dev/root 密码、SSH 私钥、TS authKey/apiKey、vpn.uuid |
| S2 | 服务间凭证 | 服务进程之间机器对机器鉴权的 Key，不直接由人使用 | CADDY_GATEWAY_KEYS、MAGPIE_GATEWAY_KEY（cordis→magpie）、mcp-gw 上游实例凭证 |
| S3 | CI/自动化凭证 | CI 流水线与自动化脚本使用的凭证，生命周期与流水线/脚本绑定 | GITHUB_TOKEN（workflow 内置）、secrets.REGISTRY_PAT、GIT_PUSH_CRED |

### 4.2 判定规则

1. 同一 Key 同时服务多面时按**最高风险面**定级（例如 magpie-gw `gateway_key_usage` 既被
   Caddy 反代引用又被人侧 API 客户端使用，按 S2/S1 双登记并在登记册注明）。
2. 面板托管类凭证（用户在 Magpie 面板录入的上游 LLM Key、MCP 凭据）默认按 S1 登记
   （上游签发、人工录入、面板托管），分级可议，标「待确认」（附录 B）。
3. 一次性测试值（CI e2e 临时生成、run 结束即失效）按 S3 登记。

## 5 Key 登记册

### 5.1 登记列说明

| 列 | 含义 |
|---|---|
| Key 名称 | 统一登记名（env 名 / values 键 / 习惯名） |
| 用途 | 该 Key 鉴权什么、给谁用 |
| 所属方案/域 | 归属方案目录或跨方案域 |
| 存放位置 | 唯一源文件或存放地；一律注明「不入库」 |
| 注入方式 | 进入运行时的通道（§7） |
| 负责人 | 默认 zeek.zhao；无法归属处标「待确认」 |
| 管理方式 | 生成机制：随机生成 / 上游签发 / 手动创建 / CI 内置 |
| 轮换周期建议 | 2026-12-14 拍板三档制回填（档①SSH/密码类 90 天、档②API key 类 GH/TS 180 天、档③会话类随登出轮换；三档未单列类目维持原建议），详见 §8.2 |

> 下列各表 **不含任何 Key 值**；「值」一律见对应存放位置。

### 5.2 S1 用户/部署凭证

| # | Key 名称 | 用途 | 所属方案/域 | 存放位置（不入库） | 注入方式 | 负责人 | 管理方式 | 轮换周期建议 |
|---|---|---|---|---|---|---|---|---|
| 1 | devbox 面板 web_key（MAGPIE_WEB_KEY） | devbox 面板（Magpie）登录 | devbox-dsh / magpie 全链 | devbox-dsh kit values `credentials.magpie_web_key`；magpie-gw `deploy/config.yaml`；devbox 侧持久化 `/var/lib/devbox/magpie-web-key` | compose env（MAGPIE_WEB_KEY） | zeek.zhao | 随机生成（entrypoint.d/45-gw.sh 自动生成并持久化；占位示例见 `deploy-values.example.yaml`） | 密码类 90 天（2026-12-14 拍板三档制①） |
| 2 | magpie-gw 面板 web_key（deploy `credentials.web_key`） | magpie-gw 独立栈面板登录 | magpie-gw | `solutions/magpie-gw/deploy/config.yaml`（唯一源） | compose env | zeek.zhao | 随机生成/手动创建 | 密码类 90 天（2026-12-14 拍板三档制①） |
| 3 | magpie-gw 网关主 Key（`gateway_key_usage`，env MAGPIE_GATEWAY_KEY） | magpie `/v1` 网关鉴权（Bearer）；远端 DSH 同值引用 | magpie-gw / devbox-dsh | `deploy/config.yaml`（唯一源；cfg 键=credentials.gateway_key_usage，magpie 容器 env 实名=MAGPIE_GATEWAY_KEY）；devbox-dsh kit values `MAGPIE_GW_USAGE_KEY`（仅 devbox-dsh 侧 values 名，非 magpie 侧 env 名——T-19/E-13 在役核对 2026-12-15）；devbox 侧 `/var/lib/devbox/magpie-gateway-key` | compose env | zeek.zhao | 随机生成（16 字符以上，D5 教训：magpie 最短 16 字符） | 服务间 key 180 天（三档制未单列，维持原建议） |
| 4 | magpie-gw 部署 Key（`gateway_key_deploy`，deploy- 前缀） | Caddy 反代入口鉴权（部署面） | magpie-gw | `deploy/config.yaml`（唯一源） | compose env（并入 CADDY_GATEWAY_KEYS） | zeek.zhao | 随机生成 | 服务间 key 180 天（三档制未单列，维持原建议） |
| 5 | magpie-gw 开发 Key（`gateway_key_dev`，dev- 前缀） | Caddy 反代入口鉴权（开发面） | magpie-gw | `deploy/config.yaml`（唯一源） | compose env（并入 CADDY_GATEWAY_KEYS） | zeek.zhao | 随机生成 | 服务间 key 180 天（三档制未单列，维持原建议） |
| 6 | magpie-gw 帮助页账号（`help_user` / `help_password`） | Caddy basic_auth `/help` 帮助页 | magpie-gw | `deploy/config.yaml`（唯一源）；Caddyfile 渲染产物 `deploy/generated/`（bcrypt 哈希，`$2a$14$` 前缀） | Caddy basic_auth（文件） | zeek.zhao | 手动创建（用户名 `help` 非秘密；密码 <masked>） | 密码类 90 天（2026-12-14 拍板三档制①） |
| 7 | magpie-gw TS_AUTHKEY（`deploy.authkey`） | magpie-gw 加入 Tailscale 网络 | magpie-gw | `deploy/config.yaml`（唯一源）；可空=无 TS 模式 | compose env | zeek.zhao | 上游签发（Tailscale 管理台，一次性 key） | revoke-制（一次性签发用毕吊销；三档制未单列，不设固定周期） |
| 8 | mcp-gw 遗留 gw-state 凭证集（web_key / gateway_key_deploy / gateway_key_usage / gateway_key_dev / help_user / help_password） | 迁移自 magpie deploy-state 的兼容字段（config-lib.sh:170），仅供存量渲染 | mcp-gw | 部署宿主 `solutions/mcp-gw/deploy/`（目录整目录 gitignore 拦截，仓内仅 `.gitkeep`） | MCP_GW_CONFIG_FILE 单文件挂载（/run tmpfs 渲染，凭证不落盘） | zeek.zhao | 随机生成（迁移继承） | 服务间 key 180 天（三档制未单列，维持原建议） |
| 9 | mcp-gw MCP 上游实例凭证 | gerrit http_password、jenkins api_token、github pat、confluence pat、atlassian 凭据等 | mcp-gw | 部署宿主 `solutions/mcp-gw/deploy/` 配置（`deploy/**` 不入库；`.example` 占位为 `<API token>` 形态） | MCP_GW_CONFIG_FILE 挂载 + tmpfs 渲染 | zeek.zhao | 上游签发（各平台管理台） | 跟随上游平台策略，建议 ≤180 天（三档制未单列，维持跟随上游） |
| 10 | DSH 门户链接令牌（DSH token） | 门户 `/dsh/?token=` 免登链接 | devbox-dsh | `/run/devbox/dsh/url.txt`（运行时）；汇总于 `SERVICES.md`（权限 600） | file（运行时生成，不注入） | zeek.zhao | 随机生成（容器重建重签发，旧 token 401/新 303） | 会话类：随登出/容器重建轮换（2026-12-14 拍板三档制③） |
| 11 | devbox 门户 dev 密码（DEV_PASSWORD） | devbox 门户 dev 账号登录 | devbox-ssh / devbox-dsh | devbox `config/values.yaml`（唯一源）；portal `.env` 与 `portal/credentials.json`（两处须一致，R35 教训）；汇总于 SERVICES.md | compose env（DEV_PASSWORD） | zeek.zhao | 随机生成（start-devbox.sh 默认 24 位；v20 起支持 values 固定密码渲染） | 密码类 90 天（2026-12-14 拍板三档制①） |
| 12 | devbox 容器 root 密码（ROOT_PASSWORD） | 容器内 root 账号 | devbox-dsh | `config/values.yaml`（唯一源） | compose env（ROOT_PASSWORD） | zeek.zhao | 随机生成（start-devbox.sh 默认 24 位） | 密码类 90 天（2026-12-14 拍板三档制①） |
| 13 | 部署宿主（213）SSH root 口令 | 部署宿主登录（仓外资产） | 部署宿主域 | 本地凭证文件（不入库、不入备份仓） | 不注入（人工使用） | 待确认 | 手动创建 | 密码类 90 天（2026-12-14 拍板三档制①） |
| 14 | devbox SSH 私钥（rsa / ed25519 / ecdsa 三算法密钥对） | 容器内 SSH 服务 host key 与用户密钥 | devbox-ssh | `config/values.yaml` `devbox.ssh.*`（唯一源） | manifest 渲染器 → `~/.ssh/id_rsa`、`id_ed25519`（含 .pub，0600） | zeek.zhao | 手动创建/随机生成（values 固定口径） | SSH key 90 天（2026-12-14 拍板三档制①；原草案 365 天作废） |
| 15 | devbox GH_TOKEN（GitHub PAT，ghp_ 前缀拆分存储） | 容器内 gh/GitHub 操作；magpie 备份仓推送（magpie-backup.sh） | devbox-ssh / devbox-dsh | `config/values.yaml` `devbox.tokens.GH_TOKEN`（唯一源）→ 渲染 `~/.config/devbox/tokens.env` | env file（GH_TOKEN） | zeek.zhao | 上游签发（GitHub fine-grained PAT；ghp_ 前缀拆分存储以避 push protection 拦截） | API key 类 180 天（2026-12-14 拍板三档制②） |
| 16 | devbox TS authKey（`devbox.tailscale.authKey`） | devbox 容器加入 Tailscale 网络 | devbox-ssh / devbox-dsh | `config/values.yaml`（唯一源） | manifest 渲染器 → `~/.config/devbox/tailscale-authkey`（0600）；compose env（TS_AUTHKEY，可空=打印登录 URL） | zeek.zhao | 上游签发（Tailscale 管理台） | revoke-制（一次性签发用毕吊销；三档制未单列，不设固定周期） |
| 17 | devbox TS apiKey（`devbox.tailscale.apiKey`，TAILSCALE_API_KEY） | Tailscale Admin API（ts-cleanup 等运维脚本；≠authKey，两者互不通用） | devbox-ssh / devbox-dsh | `config/values.yaml`（唯一源） | file → `~/.config/devbox/tailscale-api-key`；env 通道 TS_API_KEY_FILE | zeek.zhao | 上游签发（管理台生成，默认 90 天过期） | API key 类 180 天（2026-12-14 拍板三档制②；上游默认 90 天到期，以先到者为准） |
| 18 | devbox 门户 session.secret | 门户会话签名与订阅 token 派生 | devbox-ssh | `config/values.yaml`（唯一源） | compose env / 渲染器 | zeek.zhao | 随机生成 | 密码类 90 天（2026-12-14 拍板三档制①） |
| 19 | vpn.uuid（VLESS UUID） | VPN 链路用户标识 | devbox-ssh | `config/values.yaml`（唯一源） | manifest 渲染器 → 运行时配置 | zeek.zhao | 随机生成（UUID） | 密码类共享参数 90 天（2026-12-14 拍板三档制①；原草案 365 天作废） |
| 20 | gateway.sharecode（WB_SHARECODE） | L1 分享码 | devbox-ssh | `config/values.yaml`（唯一源） | compose env | zeek.zhao | 随机生成/手动创建 | 密码类共享参数 90 天（2026-12-14 拍板三档制①；原草案 365 天作废） |
| 21 | magpie 面板模型/供应商 Key | 上游 LLM 供应商密钥（zhipu `sk-<masked>` 等） | magpie（devbox-dsh / magpie-gw 共用面板） | magpie 面板录入 → `/data` 卷（容器卷，不入库） | 面板录入 | zeek.zhao | 上游签发（供应商控制台） | 跟随供应商策略（三档制未单列，维持跟随上游）（分级按 S1 暂记，待确认） |
| 22 | magpie 面板 MCP 凭据 | 面板侧 Gerrit/Jenkins/GitHub/Confluence 连接凭据 | magpie（面板） | magpie 面板设置录入 → `/data` 卷 | 面板录入 | zeek.zhao | 上游签发 | 跟随上游平台策略（三档制未单列，维持跟随上游）（分级按 S1 暂记，待确认） |
| 23 | devbox-stack WEB_KEY / TS_AUTHKEY（退役中） | devbox-stack 面板与 TS 入网（docs/规范/18 移除方案，退役中） | devbox-stack | `/stack/values/values.yaml`（唯一源） | compose env | zeek.zhao（待确认） | 随机生成/上游签发 | 随退役注销，不再轮换（三档制不适用） |

> 勘误说明：任务口径中的 `acceptance-values.yaml` 未在仓内发现；上表以现仓 values 类文件
> （`config/values.yaml`、`deploy/config.yaml`、kit values、devbox-stack values）实际勘查为准。
> 任务口径「mcp-gw Caddy basic auth」实为 magpie-gw `/help` 的 Caddy basic_auth（第 6 行）；
> mcp-gw 无 Caddy basic auth，其凭证面为第 8、9 行。

### 5.3 S2 服务间凭证

| # | Key 名称 | 用途 | 所属方案/域 | 存放位置（不入库） | 注入方式 | 负责人 | 管理方式 | 轮换周期建议 |
|---|---|---|---|---|---|---|---|---|
| 1 | CADDY_GATEWAY_KEYS（三把组，`deploy`/`usage`/`dev` 以「\|」分隔） | magpie-gw Caddy → magpie 服务入口统一鉴权 | magpie-gw | `deploy/config.yaml`（唯一源） | compose env（deploy-up.sh:114-116 注出） | zeek.zhao | 随机生成 | 服务间 key 180 天（三档制未单列，维持原建议） |
| 2 | MAGPIE_GATEWAY_KEY（devbox-dsh 侧引用） | devbox-dsh 应用层（cordis，`config/dsh/settings.yaml` apiKeyEnv）→ magpie `/v1` | devbox-dsh ↔ magpie | devbox 侧 `/var/lib/devbox/magpie-gateway-key`（45-gw.sh 持久化）；kit values `MAGPIE_GW_USAGE_KEY` | compose env | zeek.zhao | 随机生成（与 magpie-gw `gateway_key_usage` 同值） | 服务间 key 180 天（三档制未单列，维持原建议） |
| 3 | /var/lib/devbox/magpie-web-key（devbox 侧面板副本） | devbox-dsh 面板跳转（Magpie `?k=` 即用链接）用面板副本 | devbox-dsh ↔ magpie | `/var/lib/devbox/magpie-web-key`（45-gw.sh 自动生成持久化，0600） | file 挂载 | zeek.zhao | 随机生成（与面板 web_key 保持一致口径） | 密码类 90 天（2026-12-14 拍板三档制①） |

### 5.4 S3 CI/自动化凭证

| # | Key 名称 | 用途 | 所属方案/域 | 存放位置（不入库） | 注入方式 | 负责人 | 管理方式 | 轮换周期建议 |
|---|---|---|---|---|---|---|---|---|
| 1 | GITHUB_TOKEN（workflow 内置） | ghcr 登录（actor 口径）、ci-log-bot 回推日志（`x-access-token:${{ secrets.GITHUB_TOKEN }}`）、mirror-sync crane 推副本 | 仓库根 `.github/workflows/` 全部工作流 | Actions 运行时内置，仓库不存储 | CI secret（内置） | 待确认 | CI 内置（workflow 生命周期，run 结束失效） | workflow 生命周期，无需轮换（不适用） |
| 2 | secrets.REGISTRY_PAT（user PAT） | 镜像 tag GC：tag-retention 段与 gc-tags.sh（`GH_TOKEN=<user PAT>`；GITHUB_TOKEN 仅具 docker 推拉权限，2026-12-11 实锤） | devbox-gw / devbox-dsh / mirror-sync GC | GitHub Actions secrets（仓库存放于平台侧，值不入库） | CI secret | 待确认 | 上游签发（user PAT） | API key 类 180 天（2026-12-14 拍板三档制②） |
| 3 | secrets.GH_PAT | mcp-suite 私有层拉取回退（`password: secrets.GH_PAT \|\| secrets.GITHUB_TOKEN`；PAT 推的私有层 GITHUB_TOKEN 无权拉）——**已退役**（消费工作流 mcp-suite-build.yml 已随 mcp-suite 退役删除，2026-12-15，mcp-gw 取代；该 secret 是否吊销/轮换待确认） | mcp-suite | GitHub Actions secrets | CI secret | 待确认 | 上游签发（user PAT） | API key 类 180 天（2026-12-14 拍板三档制②） |
| 4 | secrets.MAGPIE_WEB_KEY | magpie-gw-build 冒烟用面板 key | magpie-gw | GitHub Actions secrets | CI secret | 待确认 | 上游签发（测试用途） | 密码类 90 天（2026-12-14 拍板三档制①；面板 key 归档①） |
| 5 | GIT_PUSH_CRED（fine-grained 个人 token，`user:token` 形态） | devbox-ssh `lib/backup-lib.sh` git 链路 push（v21-M6；213 出站代理下 api.github.com 写路径 404 规避）；读链路 `git clone --depth 1` 免凭证 | devbox-ssh 备份链路 | 本地凭证文件（不入库） | env（GIT_PUSH_CRED） | zeek.zhao | 上游签发（fine-grained PAT；**2026-12-15 实测 API 401 已失效，推送链路已切换 PAT 口径，本行待轮换复核**） | API key 类 180 天（2026-12-14 拍板三档制②） |
| 6 | devbox-stack-ci 临时 TS_AUTHKEY / WEB_KEY | e2e 测试值（CI 内临时生成，run 结束失效） | devbox-stack（退役中） | workflow 运行时内存（`devbox-stack-ci.yml:80`） | CI 运行时生成 | zeek.zhao（待确认） | 随机生成（一次性测试值） | run 生命周期，无需轮换（不适用） |

> 红线教训（docs/规范/13.5）：ghcr Basic 登录的 username 必须等于 token 属主，否则 403；
> CI-1 统一 `ghcr-login` composite 为待执行项，各工作流暂维持现状。

### 5.5 备份仓访问凭证与备份仓目录

| # | Key 名称 | 用途 | 所属方案/域 | 存放位置（不入库） | 注入方式 | 负责人 | 管理方式 | 轮换周期建议 |
|---|---|---|---|---|---|---|---|---|
| 1 | 备份仓访问 token（`bk_token_resolve` 四级） | 向 `github.com/<owner>/backup` 私有仓推送备份快照 | magpie-gw / mcp-gw / devbox 备份链 | 四级解析（docs/规范/13.1:89）：GH_TOKEN > GITHUB_TOKEN > 配置 `deploy.gh_token` > 本地 token 文件 `BK_TOKEN_FILE`（默认 `~/.config/magpie-gw/backup.token`；mcp-gw 侧 `~/.config/mcp-gw/backup.token`） | env / file（BK_TOKEN_FILE、MCP_GW_TOKEN_FILE） | zeek.zhao | 上游签发（PAT） | API key 类 180 天（2026-12-14 拍板三档制②） |
| 2 | magpie-gw `deploy.gh_token` | 备份仓 PAT 的 yaml 唯一来源（备份快照自包含该字段） | magpie-gw | `deploy/config.yaml`（唯一源；随快照入备份仓，仓必须私有，见 §6.3） | env（GH_TOKEN= 兜底链） | zeek.zhao | 上游签发 | API key 类 180 天（2026-12-14 拍板三档制②） |

**备份仓目录登记**（docs/规范/13.1 §3：私有仓 main 分支，方案名分目录）：
`magpie-gw/`（magpie-gw 快照）、`mcp/`（mcp-gw 快照）、
`devbox-workbuddy/`（devbox values.yaml 异地副本）、
`devbox-ssh/`（v21 config.yaml；`CONFIG_REPO=<owner>/devbox-backup`，`CONFIG_PATH=devbox-ssh/config.yaml`）。
凭据只在本地与备份私仓两处（.gitignore DL-009 口径）。

## 6 存放红线

### 6.1 不入库

1. 任何 Key 的真实值**禁止出现在任何入库文件**（代码、文档、workflow、测试夹具、示例）。
   AGENTS.md §3.4：token 一律走环境变量，禁止入库、禁止写进日志。
2. 各域唯一源文件不入库：devbox `config/values.yaml`（.gitignore:50-51 拦截）、
   magpie-gw `deploy/config.yaml`（仓内仅 `*.example` 占位）、mcp-gw `deploy/**`
   （整目录拦截，仓内仅 `.gitkeep`）。
3. 入库只允许**占位示例**：`*.example` / `values.example.yaml` / fixture，值一律
   `changeme` / `<masked>` / `<API token>` 形态；validate 类脚本须拦截真实值形态
   （如 mcp-gw validate-config.sh 占位符校验、make-backup.sh 空凭据快照拒绝）。
4. 文档（含本文）只登记 Key 名称/用途/存放路径，不登记值。

### 6.2 不进日志

1. 启动/部署脚本输出、CI 日志、门户 SERVICES.md 之外的一切日志，禁止打印 Key 值；
   错误信息中若可能携带凭证须先脱敏。
2. SERVICES.md 属例外明文载体（dev/root 密码、Magpie `?k=`、DSH token 即用链接），
   必须保持权限 600，且仅存部署宿主本地，不入库。

### 6.3 备份仓快照与私有性

1. 备份仓快照**可以包含**凭据字段（自包含还原口径，docs/规范/13.1/§15），但前提是
   备份仓必须为**私有仓**（`github.com/<owner>/backup`，main 分支）；一旦仓转公开
   视同 §9 泄露处置。
2. 备份快照落盘与推送前校验凭据非空（make-backup.sh 空凭据拒绝）。
3. values.yaml 异地副本仅允许推入备份仓对应方案目录（backup-values.sh /
   config-push 链路），禁止推入任何其他远端。

### 6.4 权限

1. 渲染产物凭证文件默认 0600：`~/.config/devbox/tailscale-authkey`、
   `tailscale-api-key`、`tokens.env`、`SERVICES.md`、`/var/lib/devbox/magpie-*-key`。
2. mcp-gw 凭证渲染至 `/run` tmpfs，进程退出即消失，不落盘。

### 6.5 术语承接

「不入库」「凭证」「渲染」等术语定义遵循 `docs/规范/00-文档管理规范.md` §3；本文 §3 为
面向 Key 管理场景的补充定义，与 docs/规范/00 §3 冲突时以 docs/规范/00 §3 为准。

## 7 注入方式口径

| 通道 | 说明 | 典型 Key |
|---|---|---|
| compose env | compose 文件 `environment:` 注入，值来自唯一源渲染产物或 env file | MAGPIE_WEB_KEY、MAGPIE_GATEWAY_KEY、TS_AUTHKEY、DEV_PASSWORD、ROOT_PASSWORD |
| compose file 挂载 | 凭证文件以只读卷挂载进容器 | MCP_GW_CONFIG_FILE（/run/config/mcp-gw.yaml:ro）、tokens.env |
| manifest 渲染器 | `config/manifest.yaml` 声明渲染目标与权限，`credentials-lib.sh` 统一生成/渲染 | SSH 密钥对、tailscale-authkey/apiKey |
| CI secret | GitHub Actions secrets / workflow 内置 GITHUB_TOKEN | REGISTRY_PAT、GH_PAT、MAGPIE_WEB_KEY（smoke） |
| 面板录入 | 人工在面板设置页录入，存面板数据卷 | magpie 供应商 Key、MCP 凭据 |
| tmpfs 渲染 | render-config.py 输出至 /run，进程内存态 | mcp-gw 实例凭证 |
| file（本地 token 文件） | `BK_TOKEN_FILE` / `TS_API_KEY_FILE` 指定路径读取 | 备份仓 token、TS apiKey |

统一约束（AGENTS.md §3.6、docs/规范/13.2 §4.5）：任何脚本不得私自硬编码凭证默认值，
不得实现第二套凭证生成逻辑；新注入通道须先在 docs/规范/13.2 登记通道口径
（CFG-4 通道统一为待执行项，本文按现状登记）。

## 8 轮换管理

### 8.1 轮换四步流程

| 步骤 | 动作 | 要点 |
|---|---|---|
| ① 生成 | 按 §5 登记册「管理方式」生成新值：随机生成类走统一生成逻辑（credentials-lib.sh / 45-gw.sh / start-devbox.sh），上游签发类到对应平台控制台签发 | 新值先只写本地唯一源草稿；随机类长度≥16（magpie 最短 16 字符，D5 教训） |
| ② 注入 | 按登记册「注入方式」更新唯一源与渲染产物；灰度场景新旧并行（magpie-gw 三把 gateway_key 的 deploy-/usage-/dev- 前缀机制即为此设计，key-management.md §3） | 不改代码，只改唯一源/渲染产物；重建容器使 env/file 生效 |
| ③ 验证 | 逐链路验证新值生效：面板登录、/v1 Bearer 调用、Caddy 反代、TS 入网、备份仓推送；devbox 侧核对 SERVICES.md 与 portal `.env`/`credentials.json` 一致（R35 教训） | 验证结论记入本文修订历史或方案变更记录；「已验证」仅写实际执行过的 |
| ④ 失效旧值 | 撤销/删除旧值：面板旧 key 删除、平台旧 token revoke、备份仓快照中的旧值随下次快照覆盖 | 上游签发类必须显式 revoke，不可只删本地；确认旧值不可用后收尾 |

### 8.2 轮换周期建议表（2026-12-14 已拍板三档制）

> **拍板来源**：docs/tasks/待确认清单-20261214.md B-7（2026-12-14）——三档制：①SSH/密码类 90 天；②API key 类（GH/TS）180 天；③会话类随登出轮换；三档未单列类目维持原建议。§5 登记册逐行已同步回填。

| Key 类别 | 代表 Key | 建议周期 |
|---|---|---|
| 个人 fine-grained token | GIT_PUSH_CRED、devbox GH_TOKEN、备份仓 PAT、REGISTRY_PAT、GH_PAT、secrets.MAGPIE_WEB_KEY | GH/TS token：API key 类 180 天（拍板档②）；MAGPIE_WEB_KEY 面板 key 归档① 90 天（2026-12-14） |
| 服务间 key（gateway/web） | CADDY_GATEWAY_KEYS、gateway_key_deploy/usage/dev、devbox-dsh 侧 MAGPIE_GATEWAY_KEY 与持久化副本 | 180 天（三档制未单列，维持原建议） |
| 面板密码类 | devbox/magpie-gw/mcp-gw web_key、help_user/help_password、dev/root 密码、session.secret | 90 天（拍板档①，2026-12-14；原草案 180 天作废） |
| TS authKey | devbox TS_AUTHKEY、magpie-gw deploy.authkey | revoke-制：一次性 key 用后即失效；reusable key 用毕 revoke，不设固定周期（三档制未单列，维持 revoke-制） |
| TS apiKey（管理 API） | TAILSCALE_API_KEY | API key 类 180 天（拍板档②）；上游管理台默认 90 天到期，以先到者为准（2026-12-14） |
| SSH 密钥对 | devbox.ssh.* 三算法密钥对 | 90 天（拍板档①，2026-12-14；原草案 365 天作废） |
| VPN/分享参数 | vpn.uuid、gateway.sharecode | 90 天（拍板档①，2026-12-14；原草案 365 天作废） |
| mcp-gw 上游实例凭证 | gerrit/jenkins/github/confluence 凭据 | 跟随上游平台策略，建议 ≤180 天（三档制未单列，维持跟随上游） |
| CI 内置 GITHUB_TOKEN | workflow 内置 token | workflow 生命周期，无需轮换（不适用） |
| CI 一次性测试值 | devbox-stack-ci 临时 TS_AUTHKEY/WEB_KEY | run 生命周期，无需轮换（不适用） |

> magpie-gw 域内的灰度口径（key-management.md §2：测试 key ≤30 天、正式 key ≤180 天）
> 作为域内细则继续生效，与上表并存；轮换周期以 2026-12-14 拍板三档制（本表）为准（见 §11、附录 B）。

## 9 泄露处置

处置流程承接 `docs/规范/25-Key管理.md` §4（magpie-gw 域实例口径），全仓通用化如下：

1. **立即失效**：删除/吊销泄露 Key（上游签发类到平台 revoke；随机生成类在唯一源换新
   并重建容器）。误提交入库视同已泄露，除换值外还须管理员以 `git filter-repo` 清理
   历史后强推（key-management.md §4 口径）。
2. **范围排查**：查 magpie/devbox 日志确认泄露 Key 是否被滥用；检查同域其他 Key 是否
   同批泄露（同一唯一源文件整体泄露时按整文件处置）。
3. **换新与登记**：按 §8.1 四步换新；在 §5 登记册对应行补记泄露事件日期与处置结论。
4. **复盘入库边界**：确认泄露根因（误入库/误入日志/误入文档/仓转公开），必要时修订
   §6 红线或 .gitignore 边界。

## 10 登记册维护规则

1. **先登记后部署**：任何新 Key（新方案、新通道、新平台凭证）上线前，必须先在 §5
   登记册补行登记（八列齐全），再进入部署/提交。
2. **与方案验收联动**：方案验收（docs/规范/16 方案设计规范、发布门禁 CI 全绿，任务记录见
   `issues/`）自检项须包含「该方案引入的全部 Key 已登记于 docs/规范/19 §5」；未登记的
   Key 视为验收不通过。
3. **变更同步**：Key 的存放位置/注入方式/负责人变更，与实现改动同一提交批次更新
   登记册，并在修订历史追加一行（SemVer：登记册结构性调整升主版本）。
4. **退役注销**：方案退役（如 devbox-stack，docs/规范/18）时，其 Key 条目保留并标注
   「退役中」，移除方案落地后注销该行。
5. **待确认收敛**：附录 B 待确认项由需求方批示后升版收敛，不得长期挂起。

## 11 与 docs/规范/25-Key管理.md 的关系

勘查 `docs/规范/25-Key管理.md`（R8 · 2026-12-10）后判定：两者**定位重叠、分层互补**。

| 维度 | 本文（docs/规范/19） | docs/规范/25-Key管理.md |
|---|---|---|
| 层级 | **规范层**：全仓 | **操作手册层**：magpie-gw 域 |
| 覆盖面 | 全部方案/域的 Key 分类分级、存放红线、轮换流程、泄露处置、登记册 | magpie-gw 域 Key 清单实例、测试/正式灰度轮换实例、泄露处置实例、访问口径（本地/TS/宿主端口面） |
| 关系 | 上位规范 | 下位域内细则，承接本文 |

约定：

1. 两者**互相引用**：本文引用 key-management.md 的 §2/§3/§4/§5 作为 magpie-gw 域
   细则与泄露处置实例；key-management.md 文件头部增补「规范承接注记」指向本文
   （本次已执行）。
2. **冲突裁决**：全局口径（分级、红线、轮换四步、登记规则）冲突时以本文为准；
   magpie-gw 域内细则（测试/正式命名、灰度并行、访问端口口径）继续生效。
3. key-management.md 维持 docs/规范/00 §9.3「活跃口径文档不入档」状态，不并入 docs/
   编号序列。

## 附录 A 勘查证据索引

| 证据 | 位置 |
|---|---|
| magpie-gw 域 Key 表、灰度、泄露处置、访问口径 | docs/规范/25-Key管理.md（全文） |
| values.yaml 唯一事实源与键清单（ssh/tokens/tailscale/passwords/session/vpn/sharecode） | docs/使用手册/devbox-ssh-使用手册.md |
| SSH 密钥渲染目标 | solutions/devbox-ssh/config/manifest.yaml:92-125 |
| tailscale-authkey/apiKey 渲染与双凭证区分 | solutions/devbox-ssh/config/manifest.yaml:73-76；solutions/devbox-dsh/docs/tailscale-access.md:52 |
| devbox-dsh 注入口径（TS_AUTHKEY/ROOT_PASSWORD/MAGPIE_GATEWAY_KEY/MAGPIE_WEB_KEY/TS_API_KEY_FILE） | solutions/devbox-dsh/docker-compose.yml:32,82,97,98,132 |
| 面板 key 副本自动生成持久化 | solutions/devbox-dsh/entrypoint.d/45-gw.sh |
| DSH token 生命周期与 SERVICES.md | solutions/devbox-dsh/entrypoint.d/60-dsh.sh:300；scripts/gen-services-md.sh（TD-022） |
| cordis 网关调用 | solutions/devbox-dsh/config/dsh/settings.yaml:7,44 |
| 面板/备份链 GH_TOKEN | solutions/devbox-dsh/tests/smoke.bats:302；solutions/magpie-gw/README.md:32-36,57 |
| magpie-gw 唯一源与凭据键 | solutions/magpie-gw/README.md:55；solutions/magpie-gw/deploy/（实勘：仅 *.example + deploy-up.sh + generated/） |
| env 注出三把 key 与 help 账号 | solutions/magpie-gw/deploy/deploy-up.sh:70,114-116 |
| smoke 用 secrets.MAGPIE_WEB_KEY | .github/workflows/magpie-gw-build.yml:123 |
| REGISTRY_PAT GC 口径 | docs/规范/01-镜像管理规范.md:296；.github/workflows/devbox-gw-build.yml:75；devbox-dsh-build.yml:79；tools/mirror-sync/gc-tags.sh |
| GH_PAT 私有层回退 | .github/workflows/mcp-suite-build.yml:51,74（该工作流已随 mcp-suite 退役删除，2026-12-15，mcp-gw 取代） |
| ci-log-bot / mirror-sync 内置 token | .github/workflows/devbox-ssh-build.yml:116,127；mirror-sync.yml:64 |
| devbox-stack-ci 临时测试值 | .github/workflows/devbox-stack-ci.yml:80（工作流已随移除删除，2026-12-14 docs/规范/18；条目保留作退役注记） |
| GIT_PUSH_CRED 链路 | solutions/devbox-ssh/lib/backup-lib.sh（v21-M6）；tools/v21/config-push:13-15；docs/规范/13.1:150 |
| 备份仓定义与四级 token | docs/规范/13.1-备份与快照库.md §3、:89 |
| 备份 token 文件路径 | docs/规范/14:146（magpie-gw）；mcp-gw 侧 ~/.config/mcp-gw/backup.token |
| mcp-gw 凭证形态与迁移字段 | solutions/mcp-gw/tools/lib/config-lib.sh:148,170；deploy/（实勘仅 .gitkeep） |
| 入库拦截边界 | .gitignore:50-51（values.yaml）；solutions/mcp-gw/.gitignore（deploy/**） |
| 占位/空凭据校验 | solutions/mcp-gw/tools/validate-config.sh；solutions/magpie-gw/tools/make-backup.sh |
| values.example 占位 | solutions/devbox-ssh/deploy-values.example.yaml:30 |
| devbox-stack 退役与必填键 | docs/规范/18-devbox-stack移除方案.md；solutions/devbox-stack/config/values.yaml |
| TS Admin API 双口径 | docs/规范/13.4-TS运维脚本库.md；solutions/magpie-gw/tools/lib.sh |
| ghcr 两口径与 403 红线 | docs/规范/13.5 |
| 备份三元组样板与发布门禁 | docs/规范/16-代码解决方案设计规范.md §6.2、:83,96,248 |
| dev 密码渲染与一致性教训 | issues/v20/E4（D5/R35 记录） |
| 弱测试值已轮换、一致性无巡检遗留 | docs/规范/13.1 相关 backup-optimization-plan.md:170,178 |

## 附录 B 待确认清单

| # | 事项 | 现状 | 期望 |
|---|---|---|---|
| 1 | §8.2 全部轮换周期建议 | 已拍板（2026-12-14 三档制）并回填 §5/§8.2 | 已收敛（v1.1）；三档未单列类目维持原建议 |
| 2 | 负责人归属（§5.4 #1–#4 CI secrets、§5.2 #13 宿主 root、#23 devbox-stack 遗留） | 默认 zeek.zhao，标「待确认」 | 确认属主后去除标注 |
| 3 | 面板托管类凭证分级（§5.2 #21/#22） | 按 S1 暂记 | 确认维持 S1 或改 S2 |
| 4 | key-management.md 灰度口径（test-≤30 天/prod-≤180 天）与 §8.2 并存 | 域内细则继续生效 | 确认合并或维持双口径 |
| 5 | mcp-gw 遗留 gw-state 凭证集（§5.2 #8）去留 | 仅存量渲染兼容 | 确认退役时间点后注销 |
| 6 | DSH token「随容器重建轮换」是否需追加人工失效手段 | 仅重建重签发 | 确认是否需要主动 revoke 能力 |

## 工程遗留问题

1. **轮换周期已拍板（2026-12-14 三档制）**：档①SSH/密码类 90 天、档②API key 类（GH/TS）180 天、档③会话类随登出轮换，已回填 §5 登记册与 §8.2（拍板来源：docs/tasks/待确认清单-20261214.md B-7）；三档未单列类目（服务间 key、TS authKey revoke-制、mcp-gw 上游凭证等）维持原建议执行，如需调整另行批示。
2. **负责人归属未逐一确认**：登记册默认 zeek.zhao，6 处标「待确认」（附录 B #2）。
3. **任务口径勘误**：`acceptance-values.yaml` 未在仓内发现，登记册以实际勘查的
   values 类文件为准；「mcp-gw Caddy basic auth」实为 magpie-gw `/help` 的
   Caddy basic_auth（§5.2 勘误说明），待需求方确认口径。
4. **devbox-stack 条目待注销**：其 WEB_KEY/TS_AUTHKEY 登记（§5.2 #23、§5.4 #6）
   随 docs/规范/18 移除方案落地后注销。
5. **一致性巡检缺失**：devbox-dsh 侧 MAGPIE_GATEWAY_KEY 与备份快照 usage 值的
   一致性无自动校验（backup-optimization-plan.md 遗留项）；登记册覆盖度亦无 CI
   校验——均为待执行，本文仅提出建议。
6. **相关待执行项承接**：docs/规范/13.2 CFG-4（凭证注入通道统一）、docs/规范/13.5 CI-1
   （ghcr-login composite）仍待执行，本文按现状登记，落地后须同步 §5/§7。
7. **备份仓私有性依赖人工保证**：`<owner>/backup` 转公开即触发 §9 泄露处置；
   仓可见性巡检暂无自动化手段——待执行。

## 修订历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| v1.0 | 2026-12-14 | zeek.zhao | 首版：全仓 Key 统一管理规范。勘查登记 32 项（S1 23 项 / S2 3 项 / S3 6 项 / 备份仓 2 项）；确立 S1/S2/S3 分级、存放红线、注入口径、轮换四步流程与周期建议表、泄露处置、登记册维护规则；与 docs/规范/25-Key管理.md 确立「规范层/操作手册层」互引关系；轮换周期与负责人归属含待确认项 |
| v1.1 | 2026-12-14 | zeek.zhao | 轮换周期回填：需求方拍板三档制（docs/tasks/待确认清单-20261214.md B-7）——档①SSH/密码类 90 天、档②API key 类（GH/TS）180 天、档③会话类随登出轮换；§5 登记册 35 处与 §8.2 8 处待补充占位标记全量回填（三档未单列类目注明维持原建议）；附录 B #1、工程遗留 #1 同步收敛；负责人归属等其余待确认项不变 |
| v1.2 | 2026-12-15 | zeek.zhao | 方案三工程清理批：§5 登记册 GH_PAT 行加已退役注记（消费工作流 mcp-suite-build.yml 已随 mcp-suite 退役删除 2026-12-15，mcp-gw 取代；吊销/轮换待确认）；§9 引用面 GH_PAT 行加工作流已删除注记；余下 mcp-suite 提及为历史登记（保留） |
| — | 2026-12-15 | zeek.zhao | v23 整理：自顶层 docs/ 迁入 docs/规范/（原名与编号保留），文首加迁移注记 |
