# GD-006：凭证与配置管理指南

> 文档编号：GD-006 · 版本：v2.0 · 日期：2026-12-02 · 维护人：zeek.zhao
> v2.0 变更：**age 静态凭证加密体系已废弃**，改为「values.yaml 单一事实源 + render-config 启动渲染」。

## 1. 总览

> **⚠ 提权风险（W3-2）**：容器内 `dev` 用户配置了 `NOPASSWD:ALL`，可免密 sudo，**等同于容器 root**。
> 请勿在不可信环境运行本镜像；容器内进程/用户一旦被攻破即获得容器内全部权限。

DevBox 的凭证管理 = **一份值文件（values.yaml）** + **一份落位声明（manifest.yaml）** + **一个渲染器（render-config）**。

```
solutions/devbox/config/
├── values.yaml          # 唯一事实源（明文，不入库；异地备份在 backup 仓 devbox-workbuddy/）
├── values.default.yaml  # 镜像内置默认值（无凭证，保证 VPN 开箱可用）
├── manifest.yaml        # 声明：写到哪 / 什么权限 / 归谁 / 怎么校验
├── vpn/                 # xray 配置模板 + Caddyfile（含 /vless /vws 路由）
└── devbox/              # gitconfig / tokens.env 模板
        │
        ▼ 容器启动时 render-config --mode apply
   /etc/devbox/xray/config.json      /etc/devbox/caddy/Caddyfile
   ~/.gitconfig                      ~/.config/devbox/tokens.env
   ~/.config/devbox/tailscale-*      ~/.ssh/id_{rsa,ed25519,ecdsa}(+.pub)
```

**为什么废弃 age**：原方案用 age 把凭证加密入库/入镜像，运行时用 `key.txt` 解密还原。
问题有三：① 私钥丢失即全部凭证不可解，单点风险高；② 多一层手工加密步骤，轮换易漏；
③ 镜像内密文与仓库密文需保持同步，实际维护中反复不一致。
现在改为「值文件不入库 + 私有备份仓 + 启动渲染」，链路更短、状态更少。

## 2. 凭证清单

| 条目 | 作用 | 存放 | 能否提交仓库 | 更新时机 | 生效方式 |
|---|---|---|---|---|---|
| `config/values.yaml` | **唯一事实源**（全部凭证） | 本地 + backup 仓 `devbox-workbuddy/` | **严禁**（gitignore） | 任一凭证变更 | 重启容器（自动渲染） |
| `config/values.default.yaml` | 镜像默认值（无凭证） | 仓库 + 镜像 | ✅ | 默认 UUID/path 变化时 | 重建镜像 |
| `config/manifest.yaml` | 落位声明 | 仓库 + 镜像 | ✅ | 新增/调整落位项 | 重建镜像或挂载覆盖 |
| `devbox.git.*` | git 署名 | values.yaml | 严禁 | 换身份 | 重启容器 |
| `devbox.ssh.*` | SSH 三算法密钥对 | values.yaml | 严禁 | 轮换密钥 | 重启容器 |
| `devbox.tokens.GH_TOKEN` | GitHub 操作 | values.yaml（拆分存储） | 严禁 | 过期/泄露 | 重启容器 |
| `devbox.tailscale.*` | 节点登录 / API 清理 | values.yaml | 严禁 | 90 天过期前 | 重启容器 |
| `devbox.password` / `rootPassword` | 容器登录 | values.yaml + `start-devbox.sh` 默认值 | 严禁 | 换口令 | 重启容器 |
| `session.secret` | 门户会话签名 + 订阅 token 派生 | values.yaml | 严禁 | 强制全员重登 | 重启 portal |
| `vpn.uuid` | VLESS 客户端身份 | values.yaml | 严禁 | 泄露/轮换 | 重启容器 + 客户端重扫码 |
| `gateway.sharecode` | L1 发布网关分享码 | values.yaml | 严禁 | 重新发布 | 重启 portal + 重导订阅 |
| `.env`（compose） | 端口/开关/面板 key | 本地 | 严禁（模板 `.env.example`） | 按需 | `docker compose up -d` |
| `MAGPIE_BACKUP_PASSPHRASE` | Magpie 备份包口令 | .env | 严禁 | 换口令（旧备份需保留旧口令） | magpie-backup/restore |

## 3. 能提交 / 不能提交（速查）

- ✅ **可提交**：`config/values.default.yaml`、`config/manifest.yaml`、`config/vpn/`、`config/devbox/*.tpl`、`.env.example`、渲染器源码
- ❌ **严禁提交**：`config/values.yaml`、`portal/credentials.json`、`.env`、一切明文 token/口令/私钥、`local/`、`data/`、`run/`

## 4. 标准流程

### 4.1 新机器部署

1. `git clone` 仓库 → `cd solutions/devbox && ./scripts/build-render.sh`
2. 从 backup 仓 `devbox-workbuddy/values.yaml` 取回 → 放到 `solutions/devbox/config/values.yaml`（0600）
3. 校验：`./scripts/render-config/bin/render-config --manifest config/manifest.yaml --values config/values.yaml --config-root config --mode check`
4. `cp .env.example .env` → 填端口/UID；`docker compose -p devbox up -d`
5. `docker logs devbox | grep entrypoint-vpn` 确认 12 项渲染 OK；`docker exec devbox cat /run/devbox/SERVICES.md` 取入口

### 4.2 轮换某一项凭证

```bash
# 例：轮换 Tailscale API Key
vi solutions/devbox/config/values.yaml          # 改 devbox.tailscale.apiKey
docker rm -f devbox                             # supervisor/compose 重启 → 启动时自动渲染
cd develop/devbox/workbuddy && ./scripts/backup-values.sh   # 推回备份仓
```

无需重加密、无需重建镜像。SSH 密钥成对替换 `private`/`public` 后重启即可。

### 4.3 灾备还原（新机/误删）

- 配置与凭证：从 backup 仓 `devbox-workbuddy/values.yaml` 取回 → 重启容器（见 4.1）
- Magpie 配置：`docker exec devbox magpie-restore.sh`（取 backup 仓最新 .enc → 口令解密 → 还原 → 重启）

### 4.4 手动备份 / 定时备份

- values.yaml：`cd develop/devbox/workbuddy && ./scripts/backup-values.sh`（内容未变自动跳过）
- Magpie：`docker exec -e GH_TOKEN=... devbox magpie-backup.sh`；定时用 `.env` 的 `ENABLE_MAGPIE_BACKUP=1`

## 5. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-11-29 | 初稿（M19/T19.3：密钥清单总表+四流程，age 体系） |
| v2.0 | 2026-12-02 | **age 加密体系废弃**：改为 values.yaml + render-config；删除 secrets/、加解密脚本与备份密文；凭证异地备份改存 backup 仓 `devbox-workbuddy/` |

## 6. 面板 key 与 .env 权限

- `MAGPIE_WEB_KEY`：install.sh 默认自动生成 16 位随机串写入 .env；手工部署请同样随机化（`head -c12 /dev/urandom | base64 | tr -d '+/=' | cut -c1-16`）。
- `.env` 含 dev/root 密码与面板 key，install.sh 生成时即 `chmod 600`；手工 `cp .env.example .env` 后请同样收紧权限。
