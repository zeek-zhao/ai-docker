# GD-004 Tailscale 访问各服务说明

> 文档编号：GD-004 · 版本：v1.0 · 日期：2026-11-28 · 适用：ENABLE_TAILSCALE=1 且设备已连接

## 1. 前提

1. 容器以 `-e ENABLE_TAILSCALE=1` 启动，启动日志出现「Tailscale 已连接」或 `tailscale status` 含本机 IP（100.x.x.x）。
2. 管理台已 approve 本设备（hostname 固定为 `devbox`，可用 `TS_HOSTNAME` 覆盖）。
3. 客户端设备（手机/笔记本）已登录**同一 tailnet**。

## 2. 服务访问入口（`<TS_IP>` 为容器设备的 100.x.x.x 地址）

| 服务 | Tailscale 入口（Caddy 监听 :8080） | 与宿主端口入口的差别 |
|------|----------------------|
| 首页 | `http://<TS_IP>:8080/` | 同一 Caddy 入口，全部路由一致 |
| Web 终端 | `http://<TS_IP>:8080/term/` | 不经宿主端口映射，出网即可用 |
| 文件共享 | `http://<TS_IP>:8080/file-share/` | 同上 |
| DSH | `http://<TS_IP>:8080/dsh/` | token 链接以首次登录输出为准；`DSH_PUBLIC_URL` 需设置为 `http://<TS_IP>:8080/dsh/` 才能免 401 |
| Magpie | `http://<TS_IP>:8080/magpie/?k=<key>` | `MAGPIE_WEB_URL` 同理设 `http://<TS_IP>:8080/magpie/` |
| SSH | `ssh -p 2222 dev@<TS_IP>` | 走容器 22 端口（tailnet 内无需宿主映射） |

> W5-2：Tailscale 入口统一带 `:8080`（Caddy 监听容器 :8080；`<TS_IP>/` 无端口写法仅宿主网络模式成立）。完整即用链接由 gen-services-md.sh 写入 SERVICES.md。

### 能力边界（W5-2）

> userspace-networking 模式下 **不支持** exit node **服务端**与**子网路由**（已移除 `ENABLE_TS_EXIT_NODE` 开关及 `--advertise-exit-node` 参数）。本容器仅支持：
> - tailnet 内访问本机服务（上表 `:8080` 入口）；
> - 作为**客户端**使用他人提供的 exit node。
>
> 如需把本容器作为 exit node 服务端，须改用 kernel networking（本镜像不含该能力，属预期边界）。

> TD-021：MagicDNS 信任探测结果持久化于 `/var/lib/devbox/ts-hosts.cache`，重启首启窗口直接复用；探测/信任收集均有 ≤30s 上限，Tailscale 不可用时不阻塞核心服务。

> 注意：`DSH_PUBLIC_URL`/`MAGPIE_WEB_URL` 决定 fence 信任域与回跳链接。经 Tailscale 入口访问时请把这两个 env 设为 `<TS_IP>` 形态（或保留宿主形态并从宿主入口兑换一次 token）。Cookie 均绑定当前访问的 Host。

## 3. 常用操作

```bash
docker exec devbox tailscale status          # 连接状态与设备列表
docker exec devbox tailscale ip -4           # 本机 tailnet IP
docker exec devbox tailscale ping <对端>      # 连通性
```

## 4. 免重登录机制（D29）

- state 持久化于命名卷 `devbox-tailscale` → 重启容器免登录；
- 认证 Key 明文写在 `config/values.yaml` 的 `devbox.tailscale.authKey`，启动时渲染到 `~/.config/devbox/tailscale-authkey`（0600）；
- 换机部署：复制私钥文件+启动容器即可自动登录。

## 5. API Key 获取（TAILSCALE_API_KEY，M17 防重名清理用）

`TAILSCALE_API_KEY` 是 **Tailscale 管理 API 的访问令牌**，供容器启动前 `ts-cleanup` 服务删除同名旧设备（§6.1/usage.md）。它与节点登录用的 **auth key**（`devbox.tailscale.authKey`）是两种不同凭证，互不通用。

### 5.0 零配置形态（M18 默认）

API Key 写在 `config/values.yaml` 的 `devbox.tailscale.apiKey`，启动时渲染到 `~/.config/devbox/tailscale-api-key`：
`.env` **无需配置** `TAILSCALE_API_KEY`，`ts-cleanup` 自动「读渲染文件→调 API」。轮换时只改 values.yaml 并重启：

```yaml
devbox:
  tailscale:
    apiKey: "tskey-api-xxxx"
```

### 5.1 获取步骤

1. 浏览器登录 Tailscale 管理台：<https://login.tailscale.com/admin/settings/keys>（需 tailnet 管理员身份）；
2. 页面分两区：**Auth keys**（节点认证用，勿混用）与 **API access tokens**——在后者点 **Generate API access token**；
3. 弹窗内设置：
   - **Expiration**：建议 90 days（到期自动失效，需再生成）；
   - **Scopes**（可选）：最小权限可只勾设备读写相关 scope；留默认全量亦可；
4. 点 **Generate**，复制显示的令牌（形如 `tskey-api-xxxx-yyyy…`，**仅此一次显示**，关闭后不可再查看）；
5. 写入 DevBox 工程的 `.env`（compose 同目录）：

```bash
# .env
TAILSCALE_API_KEY=tskey-api-xxxxxxxxxxxx-xxxxxxxxxxxxxxxxxxxxxxxx
```

6. 之后 `docker compose -p devbox up -d`，`ts-cleanup` init 服务即持该 key 调 API 清理同名设备。

### 5.2 安全与管理

- 该 key 等同 tailnet 管理权限，**严禁提交仓库/写进镜像/贴到文档**；泄露立即在管理台 **Revoke**；
- 令牌到期后 `ts-cleanup` 会打印 API 不可达并跳过清理（不阻塞启动），重新生成并更新 `.env` 即可；
- 验证是否生效：`docker logs devbox-ts-cleanup` 应出现「无同名设备」或「删除设备 → HTTP 204」。

## 6. WorkBuddy 部署启用记录（WP-004 v1.1，2026-12-03）

需求方确认在 workbuddy 部署**实际启用** Tailscale。落地要点：

- **开关来源**：`start-devbox.sh` 从硬编码 `ENABLE_TAILSCALE=0` 改为配置驱动，加载
  `config/profiles/workbuddy.env`（`ENABLE_TAILSCALE=1`）；普通机器用 `local.env`（可按需 0/1）。
  调用者显式 `export ENABLE_TAILSCALE=` 优先于 profile。
- **authkey 实测有效**：2026-12-03 在运行容器内用渲染产物
  `~/.config/devbox/tailscale-authkey` 实测 `tailscale up --authkey` 成功，
  本机获 100.95.232.5、可见 tailnet 其余节点（探针节点已 logout 清理）。
- **首启链**：authkey 由 `render-config` 从 `values.yaml` 渲染落位；`entrypoint.sh` 的
  `ts_resolve_authkey()` 读取该文件；state 由命名卷持久化，重启走免登录路径。
- **验证命令**：`docker exec workbuddy-devbox tailscale --socket=/run/devbox/tailscaled.sock status`。

## 7. 修订历史

| 版本 | 日期 | 说明 |
|------|------|------|
| v1.3 | 2026-12-03 | 新增 §6：WorkBuddy 部署启用 Tailscale（profile 驱动 + authkey 实测有效） |
| v1.2 | 2026-11-29 | §5.0 API Key 已加密内置（ts-cleanup 免 .env 配置）；§5.1 轮换重加密指引 |
| v1.1 | 2026-11-29 | 新增 §5 API Key 获取（TAILSCALE_API_KEY 管理台步骤/安全/验证） |
| v1.0 | 2026-11-28 | 首版 |
