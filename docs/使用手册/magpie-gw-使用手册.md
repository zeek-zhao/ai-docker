# magpie-gw 使用手册（部署与运维）
> **v22 上收注记（2026-12-15）**：本手册自 solutions/magpie-gw/docs/使用手册.md 整体上收至 docs/使用手册/。内容未改写；按 docs/24-使用手册编写规范 的 7 章结构重写列入阶段二。

| 项 | 值 |
|---|---|
| 文档编号 | solutions/magpie-gw/docs/使用手册.md |
| 版本 | v1.0（2026-12-15） |
| 读者 | from-zero 新运维（不要求具备本仓库历史知识） |
| 事实基准 | main 分支实况取证（docker-compose.yml、caddy/Caddyfile、deploy/deploy-up.sh、tools/ops/*、tools/runtime/*、tests/*、docs/过程记录.md）；文末修订历史附取证范围 |
| 约定 | 命令均在**部署工作区根**（下称 `WORK`，仓内形态=方案目录 `solutions/magpie-gw/`）执行；`<尖括号>` 为需替换的值；本手册不出现任何真实凭证 |

---

## 1 方案是什么

### 1.1 一句话定义

magpie-gw 是 **Magpie 独立网关方案**：用一套三容器 Docker Compose 栈（`magpie-ts` + `magpie` + `caddy`）在同一宿主上提供「OpenAI 兼容网关 + Web 面板 + MCP Hub + /help 帮助页」四项能力，经 Tailscale 网与局域网两条链路对外服务。它从 devbox 栈拆出，**只管理自己这一个栈**，与 DevBox/DSH 栈互不依赖（还原/重建互不影响）。

### 1.2 三容器架构（compose 项目名默认 `magpie-gw`）

| 容器（固定名） | 镜像（默认） | 角色 | 关键事实 |
|---|---|---|---|
| `magpie-gw-ts` | `ghcr.io/<org>/tailscale:latest`（`TS_IMAGE` 可覆盖） | Tailscale sidecar，**netns 持有者** | 节点名固定 `magpie-ts`（`hostname`/`TS_HOSTNAME` 硬编码 + deploy-up 硬校验 `magpie-ts` 开头）；`NET_ADMIN` + `/dev/net/tun`；身份卷 `magpie-gw-ts-state`（重建不变）；netns 级 DNS 直连 223.5.5.5/119.29.29.29；宿主发布 `8000:8000` |
| `magpie-gw` | `ghcr.io/<org>/magpie:stable`（`MAGPIE_RUNTIME_IMAGE`/`deploy.images.magpie` 可覆盖） | Magpie 应用 | 入口 `/opt/magpie-glue/docker-entrypoint.sh`（serve 模式，**不用 --gateway 模式**）；gateway `:3425` + 面板 `:3430`；`network_mode: "service:magpie-ts"` 共享 netns；数据卷 `magpie-gw-data`（`/data`=HOME/MAGPIE_HOME：state+插件+caller-keys）+ `magpie-gw-config`；root 启动自修卷属主后 gosu 降权（`MAGPIE_UID/GID`，默认 1000） |
| `magpie-gw-caddy` | `ghcr.io/<org>/caddy:2`（`CADDY_IMAGE` 可覆盖） | HTTPS 强制入口 | 同 netns，上游写 `127.0.0.1:3430/3425`；挂载万能自签证书 + `gen-help` 产物；`admin off`（**caddy reload 不可用**） |

三个业务容器共享 `magpie-gw-ts` 的网络栈（`network_mode: "service:magpie-ts"`），因此 `ports` 只写在 ts 服务上，3425/3430 **不发布宿主**（本机调试可 `meta.debug_lan_ports: "1"` 发布 `127.0.0.1:3430/3425`，仅回环）。

### 1.3 对外能力与端口总表

| 能力 | 路径/端口 | 认证 |
|---|---|---|
| OpenAI 兼容网关 | `/v1`（容器 3425） | `Authorization: Bearer <网关 Key>`；Caddy 侧三把 Key 任一命中放行，否则 401 |
| Web 面板 | `/`（容器 3430；Caddy 反代 `/magpie/*` 亦可） | cookie 会话型：`/?k=<web_key>` → 303 置 cookie → `/` 凭 cookie 渲染 |
| MCP Hub | `/mcp/magpie/hub` | 同网关 Bearer Key |
| /help 帮助页 | `/help/`（静态页，`gen-help.sh` 生成） | HTTP Basic：`credentials.help_user`（默认 `help`）+ `credentials.help_pw` |
| 质检报告 | `/help/quality-report.html` | 同 /help Basic 门 |

| 端口 | 层面 | 说明 |
|---|---|---|
| `8000/tcp` | 宿主（全部接口） | Caddy HTTPS 站点（catch-all `:8000` + 万能自签证书）；本机 `https://127.0.0.1:8000` 与局域网 `https://<LAN_IP>:8000` 统一走此口径 |
| `443/tcp` | netns 内（宿主不放行） | `tailscale serve --https=443` → 转发 `http://127.0.0.1:8080`（Caddy TS 明文后端站点）；TS 网内入口 `https://<TS_IPV4>` / `https://magpie-ts.<tailnet>.ts.net` |
| `3425/3430` | 仅 netns | 网关/面板直连口（TS 网内可直达；`DEBUG_LAN_PORTS=1` 时另有宿主回环发布） |
| `8080/8082` | 仅 netns | 8080=Caddy TS 明文站点；8082=on-demand TLS ask 端点 |

### 1.4 访问链路三条（详见第 7 章）

1. **LAN**：`https://<LAN_IP>:8000`（宿主 8000 发布到全部接口；出网口基准 `eno1`）。
2. **Tailscale 域名**：`https://magpie-ts.<tailnet>.ts.net`（`access.ts_name`；netns :443）。
3. **Tailscale IPv4**：`https://<TS_IPV4>`（`access.ts_ipv4`，100.x CGNAT；**必须走 443，不要加 :8000**，见 9.4）。

### 1.5 配置源链（本方案第一原则）

**备份仓最新快照是唯一配置源**。标准链路：

```
备份仓 <BACKUP_REPO>（分支 main，目录 magpie-gw/<主机短名>-<YYYYMMDD-HHmm>.yaml）
   │  tools/ops/fetch-config.sh        拉取最新快照 → WORK/config.yaml
   ▼
tools/ops/validate-backup-config.sh   唯一源校验（不合规拒绝落位）
   ▼
deploy/deploy-up.sh                   渲染 env/证书/Caddyfile/帮助页 → docker compose up
   │   （内部 tools/runtime/gen-help.sh 渲染 /help 页；只读本地 config.yaml，与备份下载解耦）
   ▼
tools/runtime/verify.sh               六模式自检（all 预期 PASS=18 FAIL=0）
   ▼
tools/ops/make-backup.sh              现网事实回写备份仓（快照轮换入口）
```

规则：真实凭证**只存在于** `WORK/config.yaml` 与备份仓私有快照，不入库（`.gitignore` 拦截 `config.yaml`、`config-from-backup.yaml`、`help-password.local`、`generated/` 等）；`deploy/deploy-state.yaml.example` 是可入库模板。

### 1.6 仓库内导航（relative to `solutions/magpie-gw/`）

| 路径 | 内容 |
|---|---|
| `docker-compose.yml` | 三容器编排（方案目录根） |
| `deploy/deploy-up.sh` | 部署渲染器+启动器（第 4 章） |
| `deploy/deploy-state.yaml.example` | 唯一配置源模板（第 5 章逐项） |
| `caddy/Caddyfile` | HTTPS 入口定义（模板含 `{{TS_IPV4}}` 等占位，渲染产物落 `generated/Caddyfile`） |
| `tools/ops/` | fetch-config / validate-backup-config / make-backup / restore |
| `tools/runtime/` | verify（=verify-gw）/ gen-help / quality-check / redeploy-gw / test-models / test-mcp |
| `tools/tailscale/` | TS 节点管理工具（薄壳，实现已迁 `common/ts/`） |
| `tools/build/` | 镜像构建辅助（gen-magpie-plugin-list / plugin-version-match） |
| `tests/` | bats 用例（compose/backup/layered-schema/live/restore/tools-layout/render/patch）+ `gateway.sh`（十项快检）+ `MANUAL.md`（浏览器验收） |
| `deploy-kit/` | 一键部署套件（镜像 + installer/install.sh v7） |
| `docs/` | 本手册、过程记录、备份优化方案等文档族 |

---

## 2 前置条件

### 2.1 宿主与工具

| 项 | 要求 | 说明 |
|---|---|---|
| Docker + Compose 插件 | 必须 | 三容器栈；kit 形态另需 `/var/run/docker.sock` |
| bash / curl / openssl | 必须 | 部署与验证脚本 |
| python3 + PyYAML | 必须 | `cfg_set` 写回 config.yaml（help_pw/正整 hash 缓存）；缺失时 deploy-up FATAL |
| Tailscale CLI（宿主） | 不需要 | TS 完全在容器内（sidecar） |

### 2.2 备份仓地址与读取凭证（配置源链的根）

| 项 | 值 | 说明 |
|---|---|---|
| 仓库 | `BACKUP_REPO`（脚本内置默认私有仓，分支 `BACKUP_BRANCH=main`，目录 `BACKUP_DIR_IN_REPO=magpie-gw`） | 三个 env 均可覆盖；install.sh 必填校验防误推仓根 |
| 快照命名 | `<主机短名>-<YYYYMMDD-HHmm>.yaml` | fetch-config 无参时取「主机短名 + 最新时间戳」 |
| Token 回退链 | `GH_TOKEN` > `GITHUB_TOKEN` > `config.yaml deploy.gh_token` > `deploy/gw-deploy.env` > `~/.config/magpie-gw/backup.token`（旧） | v20-P4② 起口径 yaml-only：新部署 token 只写 `deploy.gh_token`（PAT）；该值同时注入 magpie 容器 `GH_TOKEN`（容器内 gh CLI 直接可用） |

### 2.3 TS_AUTHKEY（Tailscale 预授权密钥）来源链

1. 备份快照 `deploy.authkey`（还原路径首选；要求 **reusable** key）；
2. 全新部署：install.sh 交互输入，或非交互 `-e TS_AUTHKEY=...`；
3. **可为空**：deploy-up 硬校验允许 authkey 为空 = 无 TS 模式（跳过 TS，仅面板/网关/帮助页，宿主 :8000 可用；提示补 `deploy.authkey` 后重跑即恢复）。

`deploy.ts_api_key`（Admin API key）用于 TS 固定名保障（同名占用即删重建）；缺省时跳过该段（见 9.8）。

### 2.4 /help 密码来源链（HELP_PW 链）

```
credentials.help_pw（config.yaml，唯一落点）
   │ 存在 → 直接使用
   │ 缺失 → deploy-up.sh 生成随机密码并写回 config.yaml（WARN 提示跑 make-backup 固化到备份仓）
   ▼
deploy.help_hash_bcrypt（bcrypt 哈希缓存；密码不变→哈希复用→caddy 不无谓 Recreate）
   ▼
HELP_HASH（写 compose env-file 时 $ → $$ 转义，见 9.2）
```

账号 `credentials.help_user` 默认 `help`（v20-P3 方案二：账号进唯一源）。

### 2.5 必填凭证（deploy-up 硬校验，缺一即 FATAL）

| 键 | 用途 | 约束 |
|---|---|---|
| `credentials.gateway_key_usage` | 正常使用主 Key（`MAGPIE_GATEWAY_KEY` 注入 magpie；远端 DSH 同值引用） | ≥16 字符，建议 `usage-` 前缀 |
| `credentials.web_key` | 面板登录 key | ≥16 字符 |
| 三把网关 Key 合计 | `CADDY_GATEWAY_KEYS=deploy|usage|dev`（任一命中放行） | `gateway_key_deploy`/`gateway_key_dev` 建议同长度随机 |
| `tailscale.node_name` | TS 固定名 | **必须 `magpie-ts` 开头**（硬校验） |

### 2.6 网络前提

- 宿主 8000/tcp 可用且对预期访问方放行（现网口径：LAN 内共享；对外暴露与否取决于宿主防火墙，见 9.3）。
- 宿主 443 **不放行**（TS 443 在 netns 内由 tailscale serve 承担，与宿主端口无关）。
- tailnet 已存在且 authkey 有效；TS 控制面有 1–60s 传播延迟（自动化必须带重试，工具链已内置）。

---

## 3 获取部署脚本

### 3.1 方式 A：deploy-kit 容器（唯一推荐部署方式，v5 批示⑤）

kit 镜像内置全部部署物料（`/kit`：deploy/、docker-compose.yml、caddy/、tools/、common/、installer），产物目录即完整部署目录。

```bash
# 交互（菜单选 1 备份数据 / 2 全新生成）
mkdir -p ~/magpie-gw && cd ~/magpie-gw
docker run -it --rm --network host -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$PWD":/work \
  -e MAGPIE_UID="$(id -u)" -e MAGPIE_GID="$(id -g)" \
  ghcr.io/<org>/magpie-gw-deploy-kit:latest

# 非交互（推荐）：两个必填 env；--network host 供容器内探测宿主 LAN IP
docker run -it --rm --network host -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD":/work \
  -e MAGPIE_UID="$(id -u)" -e MAGPIE_GID="$(id -g)" \
  -e TS_AUTHKEY=<authkey> [-e GH_TOKEN=<备份仓 PAT>] \
  ghcr.io/<org>/magpie-gw-deploy-kit:latest
```

MODE 行为（installer/install.sh v7）：

| 输入 | 行为 |
|---|---|
| 菜单 `1) 使用备份数据`（有 GH_TOKEN 时回车默认） | 拉取备份仓最新快照落 `config.yaml` |
| 菜单 `2) 全新生成` | 精简交互：Key 类全部回车=自动生成，LAN IP 自动推断，TS 节点名默认 `magpie-ts` |
| `-e MODE=backup` / `-e MODE=fresh` | 非交互等价；stdin 关闭自动选择（有 token=1，无=2）；MODE 只支持这两个值 |
| stdin 非交互 | 全程回车默认；凭据 yaml-only（PAT 只进 `config.yaml deploy.gh_token`） |
| `WORK` 内已有 `config.yaml` | 升级模式：零交互（刷新帮助页 + 同步 TS env + 卷属主预置；`DRYRUN=1` 则跳过启动） |

硬约束：

- **整机唯一栈契约**：compose 以固定容器名（`magpie-gw` / `magpie-gw-ts` / `magpie-gw-caddy`）锚定，**一台宿主只允许一套栈**。在已有现网栈的宿主上演练冷启动会 Recreate 现网容器——演练用 `DRYRUN=1`（只到物料渲染），完整冷启动验证用干净宿主。
- 产物目录 = 完整部署目录（`deploy/`、`docker-compose.yml`、`caddy/`、`tools/`），后续日常运维直接在该目录做（见 3.3）。

### 3.2 方式 B：仓库检出（开发/定制形态）

```bash
git clone <私有仓 URL> ai-docker && cd ai-docker/solutions/magpie-gw
```

注意 `common/`（`config-lib.sh`/`backup-lib.sh`/`ts/`）是仓库顶层共享库，部署脚本按三级优先探测：仓内方案目录上级 → 部署工作区（`WORK/common`）→ kit 镜像 `/kit/common`；缺库即 FATAL，不要单拷方案目录离开仓库。

### 3.3 两种形态的关系

kit 首次安装后，**日常运维在产物部署目录**执行：`bash deploy/deploy-up.sh`、`bash tools/runtime/verify.sh all` 等（脚本全部自带定位逻辑，cwd 无关）。仓内形态（方式 B）与之等价，WORK=方案目录。

---

## 4 一键部署

### 4.1 deploy-up.sh 全参数表

用法：`bash deploy/deploy-up.sh [compose 参数...]`；**无参数默认执行 `up -d`**。

| 形态/参数 | 行为 |
|---|---|
| （无参数） | 等价 `up -d`（v 修复：空 `$@` 显式置 `up -d`，不再有 `unknown docker command` 坑） |
| `up -d --force-recreate [服务名]` | 透传 compose；改帮助页/证书后重建 caddy 用 |
| `restart` | 重启服务容器（restore.sh L1 即此） |
| `down` / `logs -f ...` | 透传 compose 任意参数 |
| env `SKIP_UP=1` | 仅渲染物料（env/证书/Caddyfile/帮助页）即退出，不执行 compose（CI/冷启动干跑） |
| env `MAGPIE_GEN_DIR` | 产物目录（默认仓内 `deploy/generated`；kit= `WORK/generated`） |
| env `MAGPIE_GW_WORK` | WORK 根（部署目录/容器形态） |
| env `MAGPIE_HOST_WORK` | 宿主视角 WORK（docker.sock 部署时挂载源宿主化） |
| env `COMPOSE_PROJECT` | 项目名（默认 `magpie-gw`） |
| env `CADDY_IMAGE` | bcrypt 计算与 caddy 容器镜像 |

执行序（理解排障用）：

1. **ERR trap**：任何命令失败打印 文件/行号/函数链/rc 再退出（排障从猜变看行号）。
2. 配置解析：`cfg_migrate_legacy`（旧 `gw-state.yaml` 自动迁移）→ `cfg_resolve`；缺 `config.yaml` 时 FATAL 并打印 A/B 两条出路（fetch-config 或 kit install）。
3. 万能证书：`generated/wildcard.crt|key` 不存在时生成（EC P-256，825 天，SAN=`DNS:magpie-ts,DNS:localhost,DNS:<FQDN>,IP:<LAN_IP>[,IP:<TS_IP>],IP:127.0.0.1`）；存在即复用（`TLS_CERT=reuse`）。
4. env 渲染（临时文件，见 5.3 变量表）；`backup.env` 存在则并入 `GH_TOKEN`。
5. 硬校验：TS 节点名 `magpie-ts` 开头；三把 Key/web_key 非空；authkey 为空只 WARN（无 TS 模式）。
6. Caddyfile 渲染：模板含 `{{LAN_IP}}/{{TS_IPV4}}/{{TS_HOST}}` 占位时，先单独拉起 ts 容器取 IP（无 authkey/SKIP_UP 用配置静态值），渲染产物 `generated/Caddyfile` 并以 `MAGPIE_CADDYFILE` 注入 compose。
7. /help 页：调用 `tools/runtime/gen-help.sh`（只读本地 config.yaml；config 缺失渲染占位页不阻塞）；**栈已在跑时自动 `--force-recreate magpie-gw-caddy`**（bind 单文件 inode 坑，见 9.4 之外的第 9 章条目）。
8. 镜像更新检测：本地 stable 与 registry digest 比对，TTY 下询问是否拉取；registry 不可达时本地兜底构建 `magpie:local`（含 git 身份）。
9. TS 固定名保障：配置有 `ts_api_key` 且 ts 容器无 100.x IP 时执行 `create-node.sh --name magpie-ts`（占用即删重建；已注册则整段跳过，防误删活节点）。
10. compose up（挂载源宿主化后）→ 逐容器 healthy → 打印三链路横幅（含 TS FQDN 兜底探测）。

幂等性：连续重跑 `Recreate=0`（bcrypt 哈希缓存生效；2026-12-12 三连跑实证）。

### 4.2 upgrade / reset 两种重建模式（tools/runtime/redeploy-gw.sh）

```
bash tools/runtime/redeploy-gw.sh upgrade [--config backup|fresh] [--yes]
bash tools/runtime/redeploy-gw.sh reset   [--config backup|fresh] [--keep-volumes] [--yes]
```

| 模式 | 动作 | 数据影响 |
|---|---|---|
| `upgrade`（升级档） | **只重建 magpie 应用容器**（caddy/ts 不动） | 数据卷保留；换 key/换镜像/改 magpie env 用 |
| `reset`（重建档） | 全删重建（容器+卷；TS 身份刷新） | 默认连数据卷删除（**破坏性**）；`--keep-volumes` 保卷；TS 身份刷新（同 authkey 重建节点） |
| `--config backup`（默认） | 从备份仓拉最新快照，validate 通过才套用 | 不合规自动回退「以现网 config.yaml 重建」 |
| `--config fresh` | 忽略备份，直接以现网 `config.yaml` 重建 | — |
| `--yes` | 跳过 reset 前确认 | 建议脚本化时使用 |

注意：reset 会刷新 TS 身份；节点名固定机制（compose `hostname: magpie-ts` + `TS_HOSTNAME`）保证 recreate **不漂移**。换机迁移请走 restore.sh L4 或 kit install（第 8 章）。

### 4.3 一台新机器的完整动作序列（from-zero）

```bash
# ① 拿到 TS_AUTHKEY（Tailscale 管理台生成 reusable key）
# ② kit 一键安装（交互菜单选 1 使用备份数据；或 MODE=backup 非交互）
docker run -it --rm --network host -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$PWD":/work -e MAGPIE_UID="$(id -u)" -e MAGPIE_GID="$(id -g)" \
  -e TS_AUTHKEY=<authkey> -e GH_TOKEN=<PAT> \
  ghcr.io/<org>/magpie-gw-deploy-kit:latest
# ③ 安装器自动：拉快照 → 校验 → 渲染 → compose up → 质检报告 → 打印三链路横幅
# ④ 自检
bash tools/runtime/verify.sh all          # 预期 PASS=18 FAIL=0
```

---

## 5 配置详解

### 5.1 快照 config.yaml 结构逐项（= `deploy/deploy-state.yaml.example` 实况）

**键序约定：`deploy.*` 新 schema 优先；旧键（`tailscale.authkey` / `magpie.*` / `images.*`）仅回落兼容，新部署一律用新键。**

| 段 | 键 | 说明 |
|---|---|---|
| `meta` | `host` | 宿主机短名（备份快照按此命名索引） |
| | `debug_lan_ports` | `"1"`=本机回环发布 3425/3430（调试；纯 TS 口径保持 `"0"`） |
| | `updated` | 更新日期 |
| `deploy` | `authkey` | TS 预授权密钥（建议 reusable ephemeral）；**敏感** |
| | `ts_api_key` | TS Admin API key（固定名保障）；**敏感** |
| | `http_proxy` / `https_proxy` | 容器代理 |
| | `images.magpie` / `images.caddy` / `images.npm_registry` | 镜像覆盖（magpie 留空=`<org>/magpie:stable`） |
| | `magpie.providers` | 上游供应商种子 `zhipu=sk-xxx,...`（仅本地） |
| | `magpie.console` | `MAGPIE_CONSOLE_AUTO`（our-free-model 托管预启动，默认 1） |
| | `magpie.redact` | 脱敏开关（默认 1，内置默认规则） |
| | `gh_token` | 备份仓 PAT（yaml-only 唯一来源，回退链第 3 位）；**敏感** |
| | `help_hash_bcrypt` | /help 密码 bcrypt 缓存（deploy-up 自动写回，**勿手填**） |
| `credentials` | `gateway_key_deploy` / `gateway_key_usage` / `gateway_key_dev` | 三把网关 Key（部署测试/正常使用/开发；usage 为远端 DSH 同值主 Key）；**敏感** |
| | `web_key` | 面板登录 key（≥16 字符）；**敏感** |
| | `help_user` | /help 账号（默认 `help`） |
| | `help_pw` | /help 密码（缺失由 deploy-up 自动生成写回）；**敏感** |
| `tailscale` | `node_name` | 固定值 `magpie-ts`（deploy-up 硬校验） |
| | `ts_ipv4` | 旧家形态（新家=`access.ts_ipv4`，两处任填其一，access 优先） |
| `access` | `ts_ipv4` | TS IPv4（如 100.x.y.z；**裸 IP，不带 scheme**）；远端 DSH 接入即用 |
| | `ts_name` | TS 完整 FQDN（`magpie-ts.<tailnet>.ts.net`） |
| | `lan` | 面板可信任 Host（剥 scheme 的 LAN 地址） |
| 退役键 | `magpie.channel`、`deploy/gw-state.yaml` | 已退役勿填（v20-P2 一份化：配置唯一源=本文件） |

备份仓快照在上述结构外还含**服务清单段**（make-backup v5）：`services` 数组每条目 `id/desc/path/container/container_port/docker/credentials[]/test/urls[]`，其中 `urls[]`（三入口拼接 URL，面板条目自动带 `?k=`）与 `usage` 段为**动态生成层**，`meta/access/services 骨架/credentials` 为维护层——手工只维护骨架与凭证，URL 永远重新生成。

### 5.2 HELP_PW 链（完整口径）

1. 唯一落点 = `credentials.help_pw`（宿主不再出现 `.local` 文件；旧 `help-password.local` 口径已退役）。
2. deploy-up 读到空值 → `openssl rand -hex 8` 生成 → `cfg_set` 写回 → WARN「建议跑 make-backup.sh 固化到备份仓」；写回失败（PyYAML 不可用）直接 FATAL。
3. bcrypt 哈希经 `caddy hash-password` 计算；**随机 salt 使同一密码每次哈希不同**，故缓存于 `deploy.help_hash_bcrypt`，密码未变即复用（否则每次 deploy 必 Recreate caddy）。
4. `HELP_HASH` 写入 compose env-file 时 `$` → `$$` 转义（compose 会做 `$VAR` 插值，`$2a$14$` 不转义会被截断 → basic_auth 恒 401，见 9.2）。
5. 轮换：改 `credentials.help_pw` → 重跑 deploy-up（哈希自动重算）→ `make-backup.sh` 回写备份仓。
6. 值为「见 xxx」指引文本视为未设置。

### 5.3 PANEL_HOST 与面板 Host 透传（重要）

- magpie **只对「自身认定的 base Host」忽略 `?k=`**；其他 Host 走校验（真→303 置 cookie，假→401）。
- Caddyfile 面板反代（`:8000` 与 `:8080` 两站点同构）统一 **`header_up Host magpie-ts`**——让所有入口以同一身份反代，绕开 base Host 判定，实现「跨链路 `?k=` 直登」（任一入口带 k 都 303 置 cookie；改写为任意其他值会得到 magpie 空 200，**Host 透传/固定名二选一，现行为固定名**）。
- compose env `PANEL_HOST`（deploy-up 渲染：`access.lan` 剥 scheme；缺失时 `node_name`+MagicDNS 后缀探测）= 面板可信任 Host 兜底值。
- 两站点均为 **catch-all**（`:8000`/`:8080` 无 host 枚举）+ 手动万能自签证书：根治「裸 IP 站点名误启 ACME → LE 拒签 → 无证书 → 落空 200」怪癖；重建证书后浏览器需对新站点重新点一次「继续前往」。

### 5.4 env 渲染产物一览（deploy-up → compose env-file）

`TS_NODE_NAME` `TS_AUTHKEY` `TS_API_KEY` `MAGPIE_GATEWAY_KEY` `CADDY_GATEWAY_KEYS`（三把 `|` 分隔）`MAGPIE_WEB_KEY` `MAGPIE_PROVIDERS` `MAGPIE_CONSOLE_AUTO` `MAGPIE_REDACT` `DEBUG_LAN_PORTS` `MAGPIE_IMAGE/CADDY_IMAGE/NPM_REGISTRY/HTTP_PROXY/HTTPS_PROXY` `GH_TOKEN`（来自 `deploy/backup.env`，如有）`HELP_USER` `HELP_HASH`（`$$` 转义）`PANEL_HOST` `LAN_IP` `TS_DNS_SUFFIX`，外加挂载路径 `MAGPIE_GEN_DIR/HELP_MOUNT/HELP_REPORT_MOUNT/MAGPIE_CADDYFILE/MAGPIE_GLUE_MOUNT`。

---

## 6 部署后验证

### 6.1 verify.sh 六模式（`tools/runtime/verify.sh`，别名 verify-gw）

```
bash tools/runtime/verify.sh            # 打印动态 help（端点清单由配置生成）
bash tools/runtime/verify.sh all        # 全部验证并汇总 PASS/FAIL（FAIL≠0 时退出码 1）
bash tools/runtime/verify.sh <reach|panel|gateway|model|mcp|help>
# 选项: --config <yaml>（默认 cfg_resolve 解析 deploy/config.yaml）
```

| 模式 | 判据（脚本实况） |
|---|---|
| `reach` | 三地址（TS IPv4 / LAN / TS FQDN）× 四路径（`/`、`/v1/models`、`/mcp/magpie/hub`、`/help/`）；状态码 2xx/3xx/401/403 判可达（401=认证挑战即服务在线），000=无响应判失败 |
| `panel` | 上游 `magpie:3430/?k=<web_key>` 返回 303 **且** 经 Caddy 域名入口非 5xx/000 → 判「面板服务在线」；会话渲染归浏览器验收（curl 无法完整模拟 cookie 会话） |
| `gateway` | `GET /v1/models` 带 usage Key → 200 且响应含 `"data"` 与 `"id"`（列表非空） |
| `model` | `POST /v1/chat/completions`（模型 `our-free-model/kilo-auto/free`，90s 超时）→ 200 且含 `"choices"`/`"content"`；**429=上游免费池限额，打印 `[LIMIT]` 不计 FAIL** |
| `mcp` | `POST /mcp/magpie/hub` initialize 握手 → 200 且含 `"capabilities"` |
| `help` | 无凭据 `/help/` → 401；带凭据（`help_user:help_pw`）→ 200 且页面含「常用直达」；配置缺 `help_pw` 时该半项 FAIL 并提示先 make-backup 固化 |

**入口口径（脚本内置防御）**：业务探测统一走 **TS IPv4 :443 主口径**；TS 域名动态解析优先（节点 IP 变化时快照值滞后）；**用 `:8000` 打 TS IP 会落 Caddy 无匹配兜底（200 空响应），gateway/model/mcp/help 全部误判**（2026-12-12 实测踩坑，脚本已按 443 口径规避）。

### 6.2 all 模式预期 PASS 清单（PASS=18 FAIL=0）

| # | PASS 行样式 |
|---|---|
| 1–12 | `GET <地址><路径> → <码>（可达，含认证挑战）`（三地址 × 四路径） |
| 13 | `面板服务在线（上游 magpie:3430 → HTTP/1.1 303 ...；经 Caddy 域名入口 → 3xx；会话渲染归浏览器验收）` |
| 14 | `/v1/models → 200 且模型列表非空` |
| 15 | `chat completions → 200 且有回复内容`（或 `[LIMIT] 429 上游免费额度用尽`，不计失败） |
| 16 | `MCP initialize → 200 且返回 capabilities` |
| 17 | `无凭据访问 /help/ → 401（密码门生效）` |
| 18 | `带凭据 /help/ → 200 且含「常用直达」` |

历史实证：v20-P2 上线时 `PASS=18 FAIL=0`；此后每次结构变更终验同口径。若某半项 FAIL，先看第 9 章对应条目再动手。

### 6.3 配套自检工具

| 工具 | 用途 |
|---|---|
| `bash tests/gateway.sh` | 十项快检（TS 节点名/IP/错 key 401/对 key 200/deploy-seed key/面板无 k 401/带 k 非 401/redact=on/MAGPIE_ALLOWIPS/容器 healthy） |
| `bash tools/runtime/quality-check.sh` | 读 `config.yaml services[].test` 逐条执行 → `generated/quality-report.html`（/help 页可看）；退出码全 PASS=0 |
| `bash tests/run-tests.sh` | bats 全量（离线用例 `SKIP_LIVE=1` 可在 CI 跑；报告落 `tests/out/`） |
| `tests/MANUAL.md` | 浏览器真实场景验收（M1–M7；M1/M2/M6 已有 PASS 记录） |

---

## 7 日常使用

### 7.1 面板访问（多链路）

| 链路 | URL |
|---|---|
| LAN | `https://<LAN_IP>:8000/?k=<web_key>`（本机用 `https://127.0.0.1:8000/...` 同口径） |
| TS 域名 | `https://magpie-ts.<tailnet>.ts.net/?k=<web_key>`（`access.ts_name`） |
| TS IPv4 | `https://<TS_IPV4>/?k=<web_key>`（**443 口径**） |
| 路径别名 | `.../magpie/` 同面板（Caddy `handle_path /magpie/*`） |

- 首次访问自签证书站点需点一次「继续前往」；重建证书后需重新点。
- `/?k=` → 303 消费 k 并置 cookie → 之后 `/` 凭 cookie 免输；**任何一条链路带 k 登录后，其余链路同浏览器亦免输**（Host 统一为 `magpie-ts`）。
- curl 看到「200 空响应或 401」≠ 故障——面板是 cookie 会话型，浏览器验收为准（见 9.5）。

### 7.2 /help 帮助页

- 地址：任一入口 `/help/`（如 `https://<TS_IPV4>/help/`）。
- 认证：HTTP Basic，账号 = `credentials.help_user`（默认 `help`），密码 = `credentials.help_pw`（唯一配置源/help 页内均有指引）。无凭据 401。
- 内容：常用直达（三地址全部 URL）、服务清单（每服务三入口 URL + 凭证正下方含用途注释 + 测试方法）、curl 示例、自检速查；另有 `/help/quality-report.html` 质检报告。
- 改密码/账号后：重跑 `deploy-up.sh`（自动重建 caddy 生效）→ `make-backup.sh` 固化。

### 7.3 Key 管理

| Key | 用在哪 |
|---|---|
| `web_key` | 面板 `?k=` 直登；面板设置页查看 |
| `gateway_key_usage` | 正常使用主 Key（`Authorization: Bearer`；远端 DSH 侧 `MAGPIE_GATEWAY_KEY` 同值引用） |
| `gateway_key_deploy` / `gateway_key_dev` | 部署测试 / 开发（审计与单独轮换用） |
| MCP 凭据 | 面板-设置录入（非 config.yaml 管理） |

Caddy 入口规则：`Authorization: Bearer <三把之一>` 命中放行 `/v1/*`、`/mcp/*`，否则 401。**轮换动作序列**：改 `config.yaml credentials` → `bash tools/runtime/redeploy-gw.sh upgrade`（重建 magpie 容器种入新 Key）→ 若同时换 usage Key，**同步远端 DSH 侧引用** → `bash tools/ops/make-backup.sh` 回写备份仓 → `verify.sh all`。

### 7.4 备份回写（make-backup.sh，快照轮换入口）

```bash
bash tools/ops/make-backup.sh
```

- 生成服务清单式快照（v5）→ 推送备份仓 `magpie-gw/<主机短名>-<YYYYMMDD-HHmm>.yaml`（仅 /tmp 中转，推送成功即删）→ 本地留 `deploy/backup-latest-local.yaml` 同内容镜像。
- 动态生成层：`meta`（含 generator 版本）、`services[].urls[]`（access × path 三入口拼接）、`usage` 快速用法。
- `help_pw` 优先级：现用密码（config.yaml `credentials.help_pw`）→ 旧快照 → 新生成；**轮换入口=直接改骨架 `help_pw` 再跑本脚本**。
- 推送前做占位符化检查（真实值缺失/占位残留拦截），防误推脱敏不完整的快照。
- 需要备份仓 PAT（回退链见 2.2）；建议每次配置变更后跑一次，作为「唯一配置源」的写回半环。

### 7.5 远端 DSH / CLI 接入（照抄改一处）

```yaml
providers:
  magpie:
    displayName: Magpie 网关
    apiKeyEnv: MAGPIE_GATEWAY_KEY      # 远端 env 注入 gateway_key_usage
    baseURL: http://<access.ts_ipv4>:3425/v1   # 回填 TS IPv4 后即用
```

模型清单 `curl -H "Authorization: Bearer <usage key>" https://<TS_IPV4>/v1/models`；单测 `tools/runtime/test-models.sh`、`tools/runtime/test-mcp.sh`。

---

## 8 升级与回滚

### 8.1 三条升级路径

| 场景 | 动作 |
|---|---|
| 只改配置/Key/env | 改 `config.yaml` → `bash tools/runtime/redeploy-gw.sh upgrade`（只重建 magpie 容器） |
| 镜像更新 | `magpie:stable` 由 mirror-sync CI 维护；deploy-up 有 digest 比对提示（TTY 询问拉取）；或 `docker pull <镜像>` 后 upgrade |
| 帮助页/Caddyfile/证书变更 | 重跑 `bash deploy/deploy-up.sh`（自动 gen-help + `--force-recreate caddy`） |

### 8.2 重建/还原等级（restore.sh L1–L4）

```
bash tools/ops/restore.sh [L1|L2|L3|L4] [--dry-run] [--json] [--yes]
                          [--config backup|fresh|<文件>] [--source <文件>]
```

| 等级 | 动作 | 等价底层 |
|---|---|---|
| L1 | 重启服务容器（保留数据卷） | `deploy-up.sh restart` |
| L2（默认） | 原位重建 | `redeploy-gw.sh upgrade --config fresh --yes` |
| L3 | 全栈重建（**删数据卷**，破坏性） | `redeploy-gw.sh reset` |
| L4 | 从备份仓全新重建（换机/重装） | `deploy-kit/installer/install.sh` |

安全语义（脚本实况）：还原前自动备份现配置至 `out/pre-restore-<ts>.yaml`；配置来源链自动解析（现配置 → 备份仓最新；全落空或校验失败退出码 2，零变更）；`verify all` 门槛 = `PASS>0 且 FAIL=0`，未过即自动回滚（还原 pre-restore 配置 + L2 重建 + 复 verify）；幂等（配置未变 + verify 绿 → no-op 成功）；还原锁 `/run/devbox/restore.lock`（flock，冲突退出码 6）；L3/L4 非交互必须 `--yes`（否则退出码 64）；`--dry-run` 只打印计划与前置检查零变更；`--json` 输出 `restore-report/1` 机器报告。

退出码：`0` 成功/no-op/dry-run 通过；`1` 用法或前置检查；`2` 配置链落空；`3` 动作失败；`4` verify 未过且回滚成功；`5` 回滚失败（L4 无回滚语义）；`6` 锁冲突；`64` 非交互未 `--yes`；`130` 操作者中止。阈值 env：`MAGPIE_RESTORE_MIN_DISK_GB`（默认 20）、`MAGPIE_RESTORE_READY_TIMEOUT`（默认 120s）。

### 8.3 配置回滚到历史快照

```bash
bash tools/ops/fetch-config.sh <快照文件名>       # 精确下载（如 RSZ-ED-SVR146-20261212-1833.yaml）
bash tools/ops/fetch-config.sh --file <本地yaml>  # 离线/演练（同样做空凭据校验：缺 web_key/gateway_key_usage 的快照拒绝落位）
bash tools/runtime/redeploy-gw.sh upgrade         # 套用
```

无参且找不到匹配快照时，fetch-config **打印候选清单并退出**（不猜测、不误下载）。

---

## 9 故障排查

### 9.1 五连环坑（2026-12-12 v20-P2 实施实证，过程记录原文口径）

| # | 坑 | 症状 | 现状/处置 |
|---|---|---|---|
| 1 | **cwd 陷阱** | deploy-up 内 `cd "$(dirname "$0")"` → cwd=deploy/；初版以方案根为基准写相对路径，致 HELP_PW 永远走随机分支、PANEL_HOST 空 | 已固化为 deploy/ 口径（脚本自定位，任意 cwd 调用安全）；产物落位（`deploy/generated` 等）以 deploy/ 为基准理解 |
| 2 | **bcrypt `$` 转义** | HELP_HASH 含 `$2a$14$`，env-file 被 compose `$VAR` 插值截断 → /help basic_auth 恒 401 | 已固化 `$$` 转义；容器内 bcrypt.checkpw 实测通过；手工改 env 时必须保留该转义 |
| 3 | **bind 单文件 inode** | gen-help 重生成 index.html 后 caddy 仍给旧页（bind mount 单文件钉 inode） | deploy-up 检测栈在跑即自动 `--force-recreate magpie-gw-caddy`；手工路径 `bash deploy/deploy-up.sh up -d --force-recreate caddy` |
| 4 | **compose 相对挂载基准** | 相对挂载以 compose 文件所在目录为基准（非 --project-directory）；docker 对不存在源会**建目录** → file_server 404 | deploy-up 以绝对路径注入 `MAGPIE_GEN_DIR/HELP_MOUNT/MAGPIE_CADDYFILE`；手工 compose 勿用相对挂载 |
| 5 | **/help 404** | `handle /help/*` 未剥前缀，file_server 找 `/srv/help/help/index.html` | 已固化 `uri strip_prefix /help`（Caddyfile help_page snippet） |

### 9.2 面板「二次验证/直登失效」类

现象：带 `?k=` 跳转后仍要求输 key。已实证根因链（五层）：magpie 仅对自身 base Host 忽略 `?k=`；反代 Host 不统一 → 身份漂移；裸 IP 站点名误启 ACME → LE 拒签 → 无证书 → 落 Caddy 默认空 200。现形态（catch-all + 万能证书 + `header_up Host magpie-ts`）已根治：**k 直登矩阵五入口全 303、假 k 401**（2026-12-12 验证记录）。若再现：核对 Caddyfile 两站点 `header_up` 与证书挂载、重跑 deploy-up。

### 9.3 LAN 入口对外不可达

宿主 8000 现网口径为 **LAN 内共享**；外部设备不可达多为宿主防火墙未对外放行（待运维按需放行），外部访问一律走 TS 链路（443 由 tailscale serve 承担，与宿主 443 无关）。

### 9.4 「TS IP + :8000」陷阱

用 `:8000` 端口访问 TS IPv4 会落 Caddy 无匹配兜底（**200 空响应**）→ gateway/model/mcp/help 全部误判。TS IPv4 必须走 `https://<TS_IPV4>`（443）。verify.sh 已按此口径内置。

### 9.5 面板 curl 200 空 / 401 ≠ 故障

面板为 cookie 会话型（`/?k=` → 303 置 cookie → `/` 凭 cookie 返回 SPA）；curl 无 cookie 拿到 200 空或 401 属预期。判定标准：verify `panel`（服务在线）+ 浏览器真实渲染。

### 9.6 caddy reload 不可用

Caddyfile 全局 `admin off` → `caddy reload` 报不可用属预期。**配置变更生效路径 = deploy-up.sh recreate**（渲染产物 → compose 重建对应容器）。

### 9.7 TS IPv4 带 scheme

`access.ts_ipv4` 只填裸 IP（`100.x.y.z`）；历史上快照存过 `https://` 前缀导致拼接出 `https://https://`（make-backup 已加 scheme 归一防御）。手填时自查。

### 9.8 TS 节点名漂移/占用

- compose 固定 `hostname/TS_HOSTNAME=magpie-ts`：recreate **不漂移**；deploy-up 硬校验 `magpie-ts` 开头。
- 名字被其他设备占用 → 首启自动递增（如 `magpie-ts-2`）。配置 `deploy.ts_api_key` 后 deploy-up 自动「占用即删重建」（**只删同名且非本机**的设备：已注册有 100.x IP 的活节点整段跳过，防误删）；控制面延迟重试 1–60s 内置。
- 查询/修正工具：`tools/tailscale/scripts/`（薄壳）→ 统一入口 `common/ts/ts-cli`（status/list-devices/rename/remove-node 等）。

### 9.9 DNS AAAA 偶发 502（整机重启后）

musl 经 docker 内嵌 DNS（127.0.0.11）的 AAAA 并发查询偶发超时（整机重启后必现）→ 502。magpie-ts 已配 netns 级 DNS 直连 `223.5.5.5/119.29.29.29`（共享 netns 的 magpie/caddy 同步生效）。复现时先 `docker restart magpie-gw-ts` 再观察。

### 9.10 卷属主/权限

- 数据卷首建若为 root 属主 → 容器 restart loop；入口已内置 root 自修（`chown -R MAGPIE_UID:GID`）+ gosu 降权（增量，属主已对则跳过）。
- 证书生成 FATAL 常见原因：`generated/` 内 root 属主残留。归权命令（kit 镜像，root 身份）：
  `docker run --rm -v ${MAGPIE_GW_WORK:-~/.magpie-gw}:/work ghcr.io/<org>/magpie-gw-deploy-kit:latest sh -c "chown -R 1000:1000 /work && chmod -R a+rwX /work"`

### 9.11 整机唯一栈契约破坏

固定容器名锚定 → 一台宿主只能一套栈；在现网宿主演练会 Recreate 现网容器（挂载错位）。演练 `DRYRUN=1`；`docker ps` 里出现两组 magpie-gw* 即违例，保留一组删另一组。

### 9.12 our-free-model 不自启（/v1/models 空）

`MAGPIE_CONSOLE_AUTO=1` 托管 standalone 预启动；若 **service.lock 陈旧**（异常退出残留），standalone 不自启 → 处置：进容器删 `service.lock` 后重启 magpie 容器（README 已知问题口径），再 verify `gateway`。

### 9.13 排障入口速查

| 先看 | 命令 |
|---|---|
| 三容器健康 | `docker ps --format 'table {{.Names}}\t{{.Status}}'`（三件均应 healthy） |
| 部署失败行号 | deploy-up ERR trap 输出（`[WARN] ... 第 N 行 ... rc=`） |
| 物料干跑 | `SKIP_UP=1 bash deploy/deploy-up.sh` |
| 服务自检 | `bash tools/runtime/verify.sh all` |
| 逐服务质检 | `bash tools/runtime/quality-check.sh`（→ /help/quality-report.html） |
| 历史同类问题 | `docs/过程记录.md`（五连环坑/面板会话/安全事件全文） |

---

## 10 需求项验收对照表（tests/verify 实况）

验收 = 手册口径复跑。测试入口 `bash tests/run-tests.sh`（离线 `SKIP_LIVE=1`；报告 `tests/out/report-*.txt`，保留最近 3 份）；现网六模式 `bash tools/runtime/verify.sh all`。

| 需求项 | 验收方法（用例级） | 实况 |
|---|---|---|
| 网关鉴权 | live：错 key → 401；对 key `/v1/models` → 200；三把 key 均可通过 `/v1` 鉴权；未知模型 → 404 | 全 PASS（2026-12-12–13 实测） |
| 真实对话 | verify `model`（200 有 content；429=上游限额 `[LIMIT]` 不计败）；live：SSE `data:` 分块、`finish_reason=stop` | PASS |
| MCP Hub | verify `mcp`（initialize → capabilities）；live：LAN/TS 双入口非 401 | PASS |
| 面板 | verify `panel`（上游 303 + 经 Caddy 非 5xx）；MANUAL M1 浏览器登录（PASS 2026-12-10）；`?k=` 直登矩阵五入口全 303 / 假 k 401（2026-12-12 实测） | PASS |
| /help 密码门 | verify `help`（无凭据 401 / 带凭据 200 含「常用直达」）；backup.bats 含 help_user 进唯一源断言 | PASS |
| 可达性矩阵 | verify `reach`：三地址 × 四路径（2xx/3xx/401/403 可达） | PASS（12/12） |
| 备份链（唯一源） | backup.bats 6 例：v4 渲染产出服务清单且 validate 合规 / panel 条目三入口 url 带 key / 每条目带 test 与凭证 where 注释 / help_user 进唯一源 / validate 负例 / gen-help 含服务账号段；快照 1313/1546/1828 实测推送（过程记录） | PASS（拉取/校验/回写全链实测） |
| compose 结构 | compose.bats 5 例：语法 / 三服务 / 必填键 / 入口口径（default_sni + :8000 + :8080，:80 已下线）/ 三 healthcheck | PASS |
| 分层镜像 | layered-schema.bats 7 例：结构 / 摘要钉 / args 大写 / copy_entries 实存 / 引擎契约 / 离线哈希 / 哈希级联 | PASS |
| 还原 L1–L4 | restore.bats 13 例：dry-run 零变更 / 退出码矩阵（rc1/rc2/rc6/rc64/rc4/rc5）/ --json schema / 幂等 no-op / L1–L3 卷语义 / L4 TTY 链 | PASS |
| 工具链布局 | tools-layout.bats 10 例：G-15 三分区 / verify 旧名退役 / G-16 docs 族 / E-1 模板 schema / E-9 token 回退链 / E-12 make-backup v5 / E-10 一份化 / E-2 端口口径 / E-4 旧口径失效 / E-13 docs/19 括注 | PASS |
| patch 链 | patch.bats 3 例：首跑 / 幂等 / 锚点缺失 fail loud | PASS |
| 已知既有失败（**如实登记**） | `tests/backup.bats` 1–8/10、`tests/render.bats` 37/38 在 main HEAD 即失败（backup-lib fork copy 加载、render 断言滞后），非本链引入，修复另立任务 | 已知问题，验收时跳过并注明 |
| 浏览器验收 | tests/MANUAL.md M1–M7（M1/M2 PASS；M6 部分 PASS：`magpie settings get redact`=on；M3/M4/M5/M7 依赖上游账号后补） | 部分 PASS（按 MANUAL 结论行追加） |
| CI | `.github/workflows/magpie-gw-build.yml`：build-magpie（自研镜像 stable）+ bats 冒烟 | 平台持续执行（以 Actions 最近运行为准） |

---

## 修订历史

| 版本 | 日期 | 修订说明 |
|---|---|---|
| v1.0 | 2026-12-15 | 初版。from-zero 口径；基于 main 分支实况取证撰写：docker-compose.yml（三容器/端口/卷/env 全文）、caddy/Caddyfile（catch-all+万能证书+help snippet）、deploy/deploy-up.sh（v3 全流程）、tools/ops/{fetch-config,validate-backup-config,make-backup,restore}、tools/runtime/{verify,gen-help,quality-check,redeploy-gw}、deploy-kit/installer/install.sh v7、deploy/deploy-state.yaml.example、docs/过程记录.md（五连环坑/面板会话/安全事件）、docs/backup-optimization-plan.md、tests/*（compose/backup/layered-schema/live/restore/tools-layout/render/patch + gateway.sh + MANUAL.md）、README 部署口径。五连环坑与验收实况均引自过程记录/tests 原文，未执行项均标注口径出处 |
