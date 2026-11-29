# GD-006：加密、解密与备份管理指南

> 文档编号：GD-006 · 版本：v1.0 · 日期：2026-11-29 · 维护人：zeek.zhao · 关联：D29/T13.8/M18/T19

## 1. 总览

DevBox 的密钥体系 = **一把部署私钥（key.txt）解密一切入库密文（*.age）** + **口令加密的备份包（openssl）**。
所有密文随镜像分发，运行/还原时用 key.txt（挂载）解密为可用状态——镜像本身不含任何明文凭证。

```
secrets/key.txt（本地保管，不入库）
   │ age 解密（公钥=key.pub）
   ├── tailscale-authkey.age   → 节点自动登录
   ├── tailscale-api-key.age   → API 清理同名设备
   ├── ssh.tar.age             → SSH 三算法密钥还原
   ├── gitconfig.age           → git 身份还原
   ├── tokens.env.age          → GH_TOKEN 还原
   └── devbox-secrets.tar.age  → 以上密文的打包快照（灾备/跨机）
备份仓（zeek-zhao/backup）
   ├── devbox-secrets/         → 打包密文+key.pub+README
   ├── devbox-keys/            → key.txt 备份（严禁外泄）
   └── magpie/*.enc            → Magpie 配置备份（口令加密）
```

## 2. 密钥清单总表

| 条目 | 作用 | 加密方式 | 能否提交仓库 | 定时更新时机 | 解密/使用方式 |
|---|---|---|---|---|---|
| `secrets/key.txt`（部署私钥） | 解密一切 .age 的根钥 | —（明文，0600） | **严禁**（仅本地+backup 仓 devbox-keys/） | 泄露/换机时轮换：重生成后重加密全部密文 | compose 挂载 `/run/devbox/key.txt:ro` |
| `secrets/key.pub` | 加密公钥 | — | ✅ | 随私钥轮换 | `age -R key.pub` 加密新密文 |
| `tailscale-authkey.age` | 节点免重登录（state 失效时回退重登） | age 公钥 | ✅ | auth key 过期（默认 90d）前重新生成并重加密 | entrypoint §5.6 首启链 |
| `tailscale-api-key.age` | 启动/周期清理 tailnet 同名设备 | age 公钥 | ✅ | API token 过期（90d）前：管理台生成新 token→重加密（§4.2） | ts-cleanup.sh（env > 内置密文） |
| `ssh.tar.age` / `gitconfig.age` / `tokens.env.age` | 家目录密钥/git 身份/GH token 还原 | age 公钥 | ✅ | 凭证变更后重新 encrypt+pack | 挂载 /secrets-pkg 或镜像内置→restore.sh |
| `devbox-secrets.tar.age` | 上述密文+脚本的打包快照 | age 公钥 | ✅ | 每次密文变更后 `scripts/pack.sh` 重打包 | `scripts/decrypt.sh --key ... --pack` |
| `MAGPIE_BACKUP_PASSPHRASE`（口令，.env） | Magpie 备份包加密/还原 | —（口令本身不入库） | **严禁**（.env/local） | 换口令时新旧口令均需保留到旧备份消化完 | magpie-backup/restore.sh 传递 |
| `backup 仓 magpie/*.enc` | Magpie 配置备份（plugins/gateway/identity…） | openssl aes-256-cbc+pbkdf2 口令 | ✅（密文） | magpie 配置变更后手动 `tools/magpie-backup.sh`；或 ENABLE_MAGPIE_BACKUP=1 每日自动 | `tools/magpie-restore.sh`（取最新解密还原+重启） |
| `MAGPIE_GATEWAY_KEY` / `MAGPIE_WEB_KEY`（.env） | 网关 3425/面板 3430 访问 key | —（明文 env） | **严禁** | 泄露时换（.env 即可，不入库） | entrypoint env 注入 |
| `GH_TOKEN`（.env 或 tokens.env.age 内） | GitHub 操作（备份上传/CI） | env 明文 / tokens.env.age 加密 | .env 严禁；**tokens.env.age 可** | token 过期/泄露时 | backup-daemon/手动备份脚本 |

## 3. 能提交 / 不能提交（速查）

- ✅ **可提交**：`secrets/*.age`（全部密文）、`secrets/key.pub`、`secrets/manifest.json`、backup 仓密文与 key.pub
- ❌ **严禁提交**：`secrets/key.txt`（gitignore 覆盖）、`.env`（gitignore 覆盖，模板=.env.example）、一切明文 token/口令/私钥、`local/`、`data/`、`run/`

## 4. 标准流程

### 4.1 新机器部署（五步）

1. `git clone` 仓库 → `solutions/devbox/`
2. 从 backup 仓 `devbox-keys/` 取 `key.txt` 放工程根 `/secrets/key.txt`（0600）
3. `cp .env.example .env` → 填 `HOST_UID/GID`、`WEB_PORT/SSH_PORT`（其余默认即可）
4. `./tools/env-check.sh --env .env` 自检 → `docker compose -p devbox up -d`
5. `docker exec devbox cat /run/devbox/SERVICES.md` 取凭证与入口

### 4.2 轮换某一项密钥

```bash
# 例：轮换 Tailscale API Key
printf '%s' "<新 tskey-api-...>" | age -R secrets/key.pub -o secrets/tailscale-api-key.age
git add secrets/tailscale-api-key.age && git commit -m "chore(devbox): 轮换 tailscale api key" && git push   # CI 重建镜像
# 轮换部署私钥（影响一切密文，慎重）：重新 age-keygen → 新 key.txt+key.pub → 对每个源明文重新 encrypt → pack → 上传 backup 仓
```

### 4.3 灾备还原（新机/误删）

- 容器数据：镜像内置密文自动还原（首启链）；完整家目录密钥：挂载 `-v ./devbox-secrets.tar.age 解密产物:/secrets-pkg` → entrypoint 自动 restore
- Magpie：`docker exec devbox magpie-restore.sh`（自动取 backup 仓最新 .enc→口令解密→还原→重启）

### 4.4 手动备份 / 定时备份

- 手动：`docker exec -e GH_TOKEN=... devbox magpie-backup.sh`
- 定时：`.env` 加 `ENABLE_MAGPIE_BACKUP=1`（每日一次；GH_TOKEN 缺失自动跳过并记日志）

## 5. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-11-29 | 初稿（M19/T19.3：密钥清单总表+四流程） |

## M26 补充：面板 key 与 .env 权限

- `MAGPIE_WEB_KEY`：install.sh 默认自动生成 16 位随机串写入 .env；手工部署请同样随机化（`head -c12 /dev/urandom | base64 | tr -d '+/=' | cut -c1-16`）。
- `.env` 含 dev/root 密码与面板 key，install.sh 生成时即 `chmod 600`；手工 `cp .env.example .env` 后请同样收紧权限。
