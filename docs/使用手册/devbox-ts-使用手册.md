# devbox-ts 使用手册
> **v22 上收注记（2026-12-15）**：本手册自 solutions/devbox-ts/docs/使用手册.md 整体上收至 docs/使用手册/。内容未改写；按 docs/24-使用手册编写规范 的 7 章结构重写列入阶段二。

| 项目 | 内容 |
|---|---|
| 方案 | `solutions/devbox-ts/`（Tailscale sidecar） |
| 版本 | v1.0 |
| 日期 | 2026-12-15 |
| 读者 | from-zero 新运维（零基础即可按步骤操作） |
| 依据 | 仓库实况 `origin/main @ 2f66b32`（含 side 链合并：TS-04 common/ts 共享库接入、KEY-03 TS 凭证链对齐）；全部命令/参数/端口经源码逐条核对，测试用例在本提交上实跑 |
| 状态 | 首版。GAP-08（方案内 docs 族归属）待 K-2 拍板，本手册按 2026-12-15 任务批示先行落盘；若后续裁决另有归属，本文档随之迁移 |

---

## 1 方案是什么

### 1.1 一句话定位

`devbox-ts` 是 **Tailscale sidecar 容器方案**：它产出一个内嵌 `tailscaled`/`tailscale` CLI 的镜像，
与你的主容器**共享同一个网络栈（netns）**，负责把主容器接入你的 Tailscale 私有网络（tailnet），
并通过 `tailscale serve` 把 Tailscale 侧的 443 HTTPS 流量回源到共享网络栈内的 Caddy。

### 1.2 与 devbox-ssh 的共享 netns 关系（两种形态）

本方案与上游基座 `solutions/devbox-ssh/` 的关系是**镜像依赖 + 网络共享**两层：

- **镜像依赖**：`devbox-ts` 镜像 `FROM devbox:ssh`（上游基座内容层，构建时解析 digest 固定注入，
  见 `layered/config/layers.yaml` 的 `from_external: devbox:ssh` / `from_arg: SSH_IMAGE_REF`）。
  即 devbox-ts 镜像内包含了 devbox-ssh 的全部内容层，再叠加 Tailscale 差量。
- **网络共享**：sidecar 与主容器只共享网络栈，不共享文件系统。按编排形态分两种写法
  （形态统一随 REQ-004 裁决，当前两形态并存，GAP-REQ-005 GAP-05）：

| 形态 | 编排事实源 | 网络关系 | 端口发布位置 |
|---|---|---|---|
| 写法甲（独立部署样例） | `solutions/devbox-ts/docker-compose.yml`（**样例，非宿主编排事实源**） | 本容器 `network_mode: "container:${UPSTREAM_CONTAINER:-devbox-ssh}"`——挂在 devbox-ssh 主容器的 netns 上 | 全部由主容器栈发布，本容器不发布任何端口 |
| 写法乙（宿主栈正式形态） | `solutions/devbox-dsh/docker-compose.yml`（宿主栈编排事实源） | 主容器 devbox-dsh `network_mode: "service:devbox-ts"`——devbox-ts 是 netns **持有者** | 端口发布在 devbox-ts 服务侧（`WEB_PORT` 默认 8000、`SSH_PORT` 默认 2222→22） |

> 写法乙当前实况注记：宿主栈的 `devbox-ts` 服务使用的是官方 Tailscale 镜像的 nightly 同步副本
> （`${TS_IMAGE:-ghcr.io/zeek-zhao/tailscale:latest}`，digest 锁定见 `mirrors.lock.json`），
> 并带 `NET_ADMIN`、`/dev/net/tun`、`TS_USERSPACE=false` 与 `tailscale-state` 身份卷；
> 本方案自建镜像（文件轨 serve）与该形态并存，serve 单轨化随下一镜像升版批次裁决（GAP-06）。

### 1.3 镜像内容边界（本方案镜像里有什么）

以 `dockerfiles/Dockerfile.ts` 为准（TS-04 合并后现状，2026-12-15）：

| 镜像内路径 | 来源 | 说明 |
|---|---|---|
| `tailscale` / `tailscaled` | 官方 stable 二进制 `https://pkgs.tailscale.com/stable/tailscale_1.106.4_amd64.tgz`（4 次重试，失败即败） | 版本锁定 1.106.4，改版即改 `layers.yaml` 的 `TAILSCALE_VERSION` |
| `/usr/local/bin/ts-entrypoint.sh` | `dockerfiles/ts-entrypoint.sh` | 容器入口（ENTRYPOINT）：启动 tailscaled → authkey 登录 → serve → 可选清理常驻 |
| `/opt/devbox/ts/config/ts-serve.json` | `config/ts-serve.json` | serve 文件轨配置：443 → `http://127.0.0.1:8000`，`AllowFunnel` false |
| `/usr/local/share/devbox/tools/runtime/ts-cleanup.sh` | `tools/runtime/ts-cleanup.sh` | 孤儿设备清理工具（API Key 驱动，RT-004） |
| `/opt/devbox/common/ts/` | `common/ts/`（构建期经 `layered/context/common-ts/` 整体 COPY，TS-04） | Tailscale 运维工具链：`ts-cli`、`create-node.sh`、`up.sh`、`down.sh`、`remove-node.sh`、`find-device.sh`、`extract-hosts.sh`、`lib.sh` |
| `/opt/devbox/common/config/credentials.sh` | `common/config/credentials.sh`（KEY-03） | 凭证三级通道库（入口与 ts-cleanup 运行期 source） |
| `ENV PATH=/opt/devbox/common/ts:$PATH` | — | 镜像内可按名直接调用 `ts-cli` / `extract-hosts.sh`；`tools/runtime/ts-extract-hosts.sh` 在镜像内是指向上述副本的符号链接 |

上游 ssh 层边界保留：镜像内仍有 `/usr/local/bin/entrypoint.sh`、`/usr/local/bin/auth-gate`（来自上游内容层），
与上游检测钩子 `entrypoint.d/70-tailscale.sh` 的存在性由构建后门禁 `layered/verify.sh` 探针把关。
主容器侧真正的 Tailscale 状态探测钩子在 `solutions/devbox-dsh/entrypoint.d/70-tailscale.sh`
（写法乙主容器用：等待共享 netns 内出现 `tailscale0` → 取 100.x 地址 → 经 MagicDNS（100.100.100.100）PTR 反查 FQDN → 写 `/run/devbox/dsh/ts-hosts`）。

### 1.4 serve 机制双轨现状（GAP-06，裁决前两轨并存、不互删）

- **文件轨（本镜像机制）**：入口读取 `TS_SERVE_CONFIG`（默认 `/opt/devbox/ts/config/ts-serve.json`），
  登录成功后执行 `tailscale serve --config=<文件>`；证书由 Tailscale 自动管理。
- **CLI 轨（宿主栈机制）**：宿主栈 v20-P1 注记——tailscale 1.104.x 起文件机制失效，
  serve 改为部署后钩子以 CLI 设置，配置持久化于 `tailscale-state` 卷。

from-zero 运维只需记住：**用本手册（独立部署/本方案镜像）走文件轨；跟随宿主栈（devbox-dsh 编排）时 serve 由钩子负责，不要手工重复设置。**

### 1.5 术语和定义

| 术语 | 含义 |
|---|---|
| sidecar | 与主容器共享网络栈的辅助容器 |
| netns | Linux 网络命名空间；共享 netns 即两容器看到同一份网络接口/端口 |
| tailnet | 你的 Tailscale 私有网络 |
| auth key（TS_AUTHKEY） | Tailscale 节点注册密钥，容器免交互上线用 |
| API Key | Tailscale Admin API 凭证（清理孤儿设备、`ts-cli` API 类子命令用） |
| 内容寻址 tag | `devbox-ts:ts-<hash12>`——由构建上下文内容哈希生成，同内容同 tag、不可变 |
| 滚动别名 | `devbox-ts:ts`——始终指向最新 main 构建的内容 tag（仅 main 分支 CI 推送） |
| 写法甲 / 写法乙 | 见 1.2 的两种共享 netns 编排形态 |
| 文件轨 / CLI 轨 | 见 1.4 的两种 serve 机制 |
| 孤儿设备 | tailnet 里名字以 `devbox` 开头、已失联且超过时长阈值的残留设备 |

---

## 2 前置条件

### 2.1 主机与软件

- Linux 主机，Docker（含 compose v2 插件）。
- 构建镜像需能访问：`pkgs.tailscale.com`（下载 Tailscale 二进制）、`ghcr.io`（拉取上游 `devbox:ssh` 基座）。
- 运行期能访问：`api.tailscale.com`（仅孤儿清理与 `ts-cli` API 类命令需要）。
- 企业内网自建 CA 场景：`scripts/build.sh` 会自动把宿主 `/usr/local/share/ca-certificates/*.crt` 注入构建上下文，无需手工操作。

### 2.2 凭证清单与放置路径（KEY-03 三级通道，env 优先）

| 凭证 | 用途 | 通道顺序（先到先得） | 默认文件路径 |
|---|---|---|---|
| `TS_AUTHKEY` | 节点注册上线 | ① env `TS_AUTHKEY`（compose `--env-file` 注入同属此级）→ ② env `TS_AUTHKEY_FILE` 指向的文件 → ③ `~/.config/devbox/tailscale-authkey` | `~/.config/devbox/tailscale-authkey` |
| API Key | 孤儿清理、`ts-cli` API 类命令 | ① env `TAILSCALE_API_KEY`（登记名）→ ② env `TS_API_KEY` → ③ env `TS_API_KEY_FILE` 指向的文件 → ④ `~/.config/devbox/tailscale-api-key` 文件直读兜底（cred 库缺席时） | `~/.config/devbox/tailscale-api-key` |

from-zero 操作建议（最简单路径）：

1. 登录 Tailscale 管理台（login.tailscale.com）→ Settings → Keys 生成 **auth key**，填入 `.env` 的 `TS_AUTHKEY`。
2. API Key 仅在启用孤儿清理或使用 `ts-cli` API 类子命令时才需要；同样建议先走 env 注入。
3. 红线：真实凭证只放本地 `.env` 或文件通道路径，**绝不入库**（`.gitignore` 已覆盖；`tests/ts-credentials.bats` 有 secret-scan 用例把关方案内零真实凭证值）。
4. 文件通道的默认路径约定来自 `common/config/credentials.sh`（镜像内副本 `/opt/devbox/common/config/credentials.sh`）：stdout 只输出凭证值、日志不回显明文、逐级落空返回失败。
5. 宿主侧直接使用 `common/ts` 工具链时，另可选 `common/ts/.dev.vars`（`KEY=VALUE` 格式；仅当对应环境变量尚未设置时才导入，env 永远优先）。

### 2.3 上游栈前置

- **写法甲**：必须先拉起 devbox-ssh 栈（`solutions/devbox-ssh/`），并保证 `.env` 中 `UPSTREAM_CONTAINER` 与该栈 `container_name` 一致（默认 `devbox-ssh`）。compose 文件头注明「须在 devbox-ssh 栈之后」启动。
- **写法乙**：跟随 `solutions/devbox-dsh/` 宿主栈编排（`docker compose -p devbox --env-file .env up -d`），启动顺序 devbox-ts → magpie → devbox，本手册第 4 章的独立部署流程不适用，仅第 6/7/9 章的验证与节点管理通用。

---

## 3 获取部署脚本

### 3.1 克隆仓库（推荐）

```bash
git clone https://github.com/zeek-zhao/ai-docker.git
cd ai-docker/solutions/devbox-ts
```

方案目录关键文件一览（全部已入库）：

| 路径 | 作用 |
|---|---|
| `README.md` | 方案内 README（定位/构建接入/凭证链/测试矩阵） |
| `dockerfiles/Dockerfile.ts` | 镜像定义 |
| `dockerfiles/ts-entrypoint.sh` | 容器入口 |
| `docker-compose.yml` | 独立部署样例（写法甲） |
| `deploy-state.yaml.example` | 独立部署 env 样例（真实 `.env` 不入库） |
| `config/ts-serve.json` / `config/ts-serve.example.json` | serve 文件轨配置 / 占位契约模板 |
| `layered/config/layers.yaml` | 分层清单（单层链 `ts`） |
| `layered/verify.sh` | 镜像内容校验壳（构建后门禁） |
| `scripts/build.sh` | 构建入口薄壳（委托共享引擎） |
| `tools/runtime/ts-cleanup.sh` / `tools/runtime/ts-extract-hosts.sh` | 清理工具 / extract-hosts 薄壳 |
| `tests/` | 离线测试入口 `run-tests.sh` + 4 个 bats + `bin/` mock 垫片 |

### 3.2 免构建直取 CI 镜像（可选）

CI（`.github/workflows/devbox-ts-build.yml`）在 main 与 feature 分支上自动构建并推送 GHCR：

- 滚动别名：`ghcr.io/zeek-zhao/devbox-ts:ts`（仅 main 构建推送；feature 分支只落内容 tag，不抢占别名）。
- 内容 tag：`ghcr.io/zeek-zhao/devbox-ts:ts-<hash12>`。

不本地构建时，`docker pull` 其中之一并跳过 4.1 节。

---

## 4 一键部署（写法甲：独立部署样例）

> 以下命令均在 `solutions/devbox-ts/` 目录内执行；前置：devbox-ssh 栈已运行。

### 4.1 构建镜像（二选一）

```bash
# 方式 A：本地构建（LAYER=ts 为默认层，可省略）
LAYER=ts bash scripts/build.sh
# 产出内容 tag：devbox-ts:ts-<hash12>（README 实测示例：ts-937a612dc7f8）

# 方式 B：直取 CI 镜像
docker pull ghcr.io/zeek-zhao/devbox-ts:ts
```

构建脚本做了三件准备（对运维透明，列出便于理解构建日志）：
注入宿主私有 CA → 把 `common/ts/` 镜像至 `layered/context/common-ts/`（TS-04，参与内容哈希）→
把 `common/config/credentials.sh` 镜像至 `layered/context/credentials/`（KEY-03），随后委托共享引擎
`common/layered-image-build/scripts/build-layer.sh` 完成哈希计算、远程命中即 SKIP（`FORCE=1` 可强制重建）、构建、`verify.sh` 探针、推送。

### 4.2 准备 `.env`

```bash
cp deploy-state.yaml.example .env
vi .env
```

`.env` 全部键与填法（与 devbox-ssh 栈的 `.env` 相互独立，两栈各自 `--env-file`）：

| 键 | 必填 | 示例/默认 | 说明 |
|---|---|---|---|
| `TS_IMAGE` | 是 | `ghcr.io/zeek-zhao/devbox-ts:ts` | 本方案镜像（构建产出内容 tag 后回填，或用滚动别名）；compose 兜底默认 `devbox-ts:latest` |
| `UPSTREAM_CONTAINER` | 是 | `devbox-ssh` | 主容器名，须与 devbox-ssh 栈 `container_name` 一致 |
| `TS_CONTAINER_NAME` | 是 | `devbox-ts` | 本 sidecar 容器名 |
| `TS_AUTHKEY` | 是 | 管理台生成的 auth key | 真实值绝不入库 |
| `TS_NODE_NAME` | 是 | `devbox-svr` | 节点名；首启由 detect-env 生成并持久化的场景填已持久化名 |
| `TS_STATE_DIR` | 否 | `/var/lib/tailscale` | tailscaled state 目录 |
| `TS_EXTRA_ARGS` | 否 | `--accept-routes` | `tailscale up` 附加参数 |
| `TS_CLEANUP_ENABLE` | 否 | `0` | 孤儿设备清理常驻开关（RT-004） |
| `TS_CLEANUP_HOSTNAME` | 否 | 空 | 清理目标主机名 |

### 4.3 拉起

```bash
docker compose -p devbox-ts --env-file .env up -d
```

compose 会强制校验 `TS_AUTHKEY` 与 `TS_NODE_NAME`（缺任一项直接报错退出，不会带空凭证启动）。
端口说明：本容器不发布任何宿主端口；对外访问经 Tailscale 443（`https://<节点名>.<tailnet>.ts.net`），
由 serve 回源到共享 netns 内的 `127.0.0.1:8000`（见 5.2 的端口核对提示）。

### 4.4 命令与参数速查表

| 命令 | 作用 |
|---|---|
| `LAYER=ts bash scripts/build.sh` | 构建镜像（默认层即 ts） |
| `FORCE=1 LAYER=ts bash scripts/build.sh` | 忽略远程命中，强制重建 |
| `cp deploy-state.yaml.example .env` | 初始化 env 样例 |
| `docker compose -p devbox-ts --env-file .env up -d` | 拉起 sidecar |
| `docker compose -p devbox-ts --env-file .env down` | 停止并移除容器（保留镜像与卷声明） |
| `docker logs -f devbox-ts` | 跟踪入口日志 |

---

## 5 配置详解

### 5.1 容器环境变量（入口 `ts-entrypoint.sh` 实况）

| 变量 | 默认值 | 说明 |
|---|---|---|
| `TS_AUTHKEY` | 空 | 登录密钥；三级通道见 2.2。**为空时仅启动 tailscaled 等待外部登录，不执行 up** |
| `TS_NODE_NAME` | `devbox-ts` | `tailscale up --hostname` 的节点名 |
| `TS_SERVE_CONFIG` | `/opt/devbox/ts/config/ts-serve.json` | serve 配置路径；up 成功且文件存在才执行 serve |
| `TS_STATE_DIR` | `/var/lib/tailscale` | tailscaled state 目录（`tailscaled.state` 存放于此） |
| `TS_SOCKET` | `${TS_STATE_DIR}/tailscaled.sock` | tailscaled 控制套接字 |
| `TS_EXTRA_ARGS` | `--accept-routes` | `up` 附加参数（入口固定追加 `--accept-dns=false`） |
| `TS_TAILSCALED_EXTRA` | 空 | `tailscaled` 附加参数（如需 userspace 形态从此注入） |
| `TS_UP_RETRY_SLEEP` | `10`（秒） | up 失败重试间隔；最多重试 30 次（测试缝，可调小） |
| `TS_SERVE_DELAY` | `3`（秒） | serve 前等待秒数（测试缝） |
| `TS_CLEANUP_ENABLE` | `0` | 置 `1` 且 `TS_CLEANUP_HOSTNAME` 非空时，后台启动 `ts-cleanup.sh <目标> --loop` |
| `TS_CLEANUP_HOSTNAME` | 空 | 清理目标主机名 |
| `DEVBOX_CRED_LIB` | `/opt/devbox/common/config/credentials.sh` | 凭证库路径覆盖（库缺席时保留 env 直值兜底，向后兼容） |

> 实况差异 A：`TS_UP_RETRY_SLEEP`、`TS_SERVE_DELAY`、`TS_SOCKET`、`DEVBOX_CRED_LIB` 是入口级默认值，
> 默认 compose 未透传——需要覆盖时在 compose `environment` 段自行加条目。
> 实况差异 B：compose 顶层声明了 `volumes: ts-state: {}`，但服务段**未挂载**该卷；
> state 实际落在容器可写层，**重建容器需重新登录**（持久化做法见 9.2 第 6 条）。

### 5.2 serve 配置（文件轨）

镜像内置 `config/ts-serve.json`（443 → `http://127.0.0.1:8000`，`AllowFunnel` false）：

```json
{
  "Web": { "https://443": { "Handlers": { "/": { "Proxy": "http://127.0.0.1:8000" } } } },
  "AllowFunnel": { "https:443": false }
}
```

`config/ts-serve.example.json` 是占位契约模板，回源端口写作 `<SERVE_UPSTREAM_PORT>`。

**端口核对提示（重要）**：回源目标必须在**共享 netns 内**可达。
写法乙宿主栈的 Caddy 监听 `WEB_PORT` 默认 8000，与默认配置一致；
写法甲上游 devbox-ssh 栈的 Caddy 默认监听 `WEB_PORT`=**8443**——此时须按 example 口径自备一份
`Proxy: http://127.0.0.1:8443` 的 json，bind 挂载进容器并把 `TS_SERVE_CONFIG` 指向它。

`AllowFunnel: false` 表示仅 tailnet 内可达，不开公网 funnel——改 true 属安全决策，需自行评估。

### 5.3 凭证通道语义（KEY-03，对齐 `common/config/credentials.sh`）

- 通用三级：① env 直值 → ② `<VAR>_FILE` 指针文件（env 可覆盖路径，缺省走命名归一路径）→
  ③ 手工交互（仅 `ALLOW_CRED_PROMPT=1` 且标准输入为 tty 时静默读取；CI/管道环境不提示直接失败，不挂起）。
- 契约红线：stdout 只出凭证值；日志/报错只出键名与路径，不回显明文。
- 入口对 `TS_AUTHKEY` 的兜底：credentials.sh 镜像内副本缺席时保留 env 直值兜底（行为与合并前一致）。

### 5.4 孤儿设备清理参数（RT-004）

| 变量 | 默认 | 说明 |
|---|---|---|
| `TS_CLEANUP_ENABLE` / `TS_CLEANUP_HOSTNAME` | `0` / 空 | 开关与目标名；两者齐备入口才启动 `--loop` 常驻 |
| `TAILSCALE_API_KEY` | — | 登记注入名，优先级最高的 API Key 通道 |
| `TS_API_KEY` / `TS_API_KEY_FILE` | — | credentials.sh 归一名通道 |
| `TS_API_BASE` | `https://api.tailscale.com/api/v2` | API 基址（隔离测试可覆写） |
| `TS_ORPHAN_MAX_AGE_H` | `24`（小时） | 失联超时阈值 |
| `TS_SELF_ID` / `TS_SELF_HOSTNAME` | 自动 | Self 保护显式指定（CI 隔离用） |

删除判定四条同时满足才删：名字以 `devbox` 开头；名字 ≠ 目标名；不是 Self；`connected=false` 且 `lastSeen` 超过阈值。
在线设备（connected=true）即使同名也只告警不删。API 异常（超时/5xx/unauthorized）本轮跳过、不删任何设备。
`--loop` 模式首轮立即清理，之后每 21600 秒（6 小时）一轮；无可用 API Key 时告警跳过（`--loop` 下转入空转等待而非退出重启循环）。

### 5.5 ts-cli / common/ts 相关变量

| 变量 | 说明 |
|---|---|
| `TS_API_KEY` | Admin API 凭证（`ts-cli` API 类子命令必需；env 优先，宿主侧可选 `common/ts/.dev.vars`） |
| `TS_API_ENDPOINT` | API 基址覆写（默认 `https://api.tailscale.com/api/v2`；仅测试用） |
| `TS_SUDO` | lib.sh 自动处理：非 root 且有 sudo 时自动加 sudo；容器内 root 不加（213 实证 sudo 会挂死） |
| `TS_DIR` | `.dev.vars` 所在目录，脚本自动定位 `common/ts/`，无需手设 |

---

## 6 部署后验证

按顺序执行，每步给出预期结果（输出内容含环境差异，**示例仅为格式示意**）。

### 6.1 容器与入口日志

```bash
docker ps --filter name=devbox-ts          # STATUS 应为 Up（restart: unless-stopped）
docker logs devbox-ts 2>&1 | head -20
```

预期日志序列（与 `ts-entrypoint.sh` 逐条对应）：

```
[ts-entrypoint] 启动 tailscaled（state=/var/lib/tailscale）
[ts-entrypoint] tailscale up 完成（node=<TS_NODE_NAME>）
[ts-entrypoint] serve 已生效：/opt/devbox/ts/config/ts-serve.json（443 → 127.0.0.1:8000）
```

若第一条后出现 `[ts-entrypoint] 未设置 TS_AUTHKEY……仅启动 tailscaled，等待外部登录`，
说明三级通道均空，回 2.2 补凭证；若出现 `tailscale up 失败（n/30）`，见 9.2。

### 6.2 tailscale status 预期输出

```bash
docker exec devbox-ts tailscale status
```

预期：首行为本节点（Self），含节点名与 `100.x.y.z` 形式的 Tailscale IPv4，且本行无 `offline` 标记；
后续行（如有）为 tailnet 内其他设备。示例格式：

```
100.101.102.103   devbox-svr   your-account@example.com   linux   -
```

补充两条确定性检查：

```bash
docker exec devbox-ts tailscale ip -4      # 输出本节点 100.x.y.z（CGNAT 段 100.64.0.0/10）
docker exec devbox-ts tailscale serve status
```

`serve status` 预期显示 `https://443`（`https://<节点名>.<tailnet>.ts.net`）代理至 `http://127.0.0.1:8000`。

### 6.3 tailnet 侧核对

- Tailscale 管理台 Machines 列表出现 `TS_NODE_NAME` 节点；或
- `docker exec devbox-ts ts-cli list-devices`（表格列 NAME/ID/ADDRESSES/LASTSEEN；需容器内有 API Key，见 5.4/9.2）。

### 6.4 镜像内容门禁（理解 CI 行为）

本地/CI 构建后引擎自动执行 `layered/verify.sh devbox-ts <tag>`，7 项探针任一失败 exit 1、不推滚动别名：
`tailscale`/`tailscaled` 可执行、`ts-serve` 配置在镜像、入口可执行、`ts-cleanup` 在镜像、
上游 ssh 层边界保留（`entrypoint.sh` + `auth-gate`）、上游检测钩子继承（`entrypoint.d/70-tailscale.sh`）。
CI 另做谱系校验 `verify.sh devbox-ts all`。运维无需手工重跑，见探针输出即知镜像内容完整性。

---

## 7 日常使用（节点管理）

工具链位于镜像内 `/opt/devbox/common/ts/`（PATH 已注入），统一入口 `ts-cli`；
宿主侧仓库内等价物在 `common/ts/`。API 类子命令需要 `TS_API_KEY`（见 5.5）。

容器内调用范式：

```bash
docker exec devbox-ts ts-cli <子命令> [参数]        # 推荐：统一入口
docker exec devbox-ts bash /opt/devbox/common/ts/<脚本>.sh [参数]   # 直调单脚本
```

宿主侧调用范式（仓库内）：

```bash
cd ai-docker && bash common/ts/ts-cli <子命令> [参数]
```

### 7.1 ts-cli 子命令总览（实况清单）

| 类别 | 子命令 | 用法 | 通道 |
|---|---|---|---|
| CLI | `up` | `up [--hostname <名称>] [--container <容器名>]` | tailscale 二进制 |
| CLI | `down` | `down [--container <容器名>]` | tailscale 二进制 |
| CLI | `status` | `status [--container <容器名>] [--json] [原生参数...]` | tailscale 二进制 |
| API | `list-devices` | `list-devices` | Admin API |
| API | `expire` | `expire <id\|节点名>` | POST `/device/<id>/expire` |
| API | `authorize` | `authorize <id\|节点名>` | POST `/device/<id>/authorize` |
| API | `rename` | `rename <id\|节点名> <新名>` | POST `/device/<id>/rename` |
| API | `routes` | `routes` | GET `/tailnet/-/routes` |
| 生命周期 | `create-node` | `create-node --name <节点名> [--authkey <KEY>] [--container <容器名>]` | CLI+API 混合 |
| 生命周期 | `find-device` | `find-device <节点名>` | Admin API（120s 重试） |
| 生命周期 | `remove-node` | `remove-node <节点名>` | Admin API |

`--container <容器名>` 表示经 `docker exec <容器名>` 在指定容器内执行；省略则操作执行处本机。
数字参数一律视为设备 ID 直接使用；节点名则查 ID（单次查询不重试）。任何子命令加 `--help` 有独立用法说明。

### 7.2 上线（up）

```bash
docker exec devbox-ts ts-cli up                    # 已有身份直接上线
docker exec devbox-ts ts-cli up --hostname devbox-svr
docker exec devbox-ts ts-cli up --container devbox-ts   # 等价于上一条的显式容器写法
```

行为：`tailscale up [--hostname=...]`，成功后自动打印 `tailscale status`。
节点下线后重新上线、或容器重建后带身份卷上线，均用本命令。

### 7.3 下线（down）

```bash
docker exec devbox-ts ts-cli down
```

行为：`tailscale down`——**保留节点身份**（管理后台设备仍在），随时 `ts-cli up` 恢复。
注意：`down` 裸命令可用（脚本对无参场景做了兼容）；只断本机连接，不删 tailnet 设备。

### 7.4 查设备

```bash
docker exec devbox-ts ts-cli status                 # 简要表
docker exec devbox-ts ts-cli status --json          # 原生 JSON（可接 jq）
docker exec devbox-ts ts-cli list-devices           # 全 tailnet 设备表（NAME/ID/ADDRESSES/LASTSEEN）
docker exec devbox-ts ts-cli find-device <节点名>    # 按名查 ID，控制面延迟最多重试 120s（每 10s 一次）
```

`find-device` 120 秒内未查到则报错退出（控制面传播慢属正常，可重试）。
宿主侧辅助：`bash common/ts/extract-hosts.sh [--peers]` 从 `tailscale status --json` 标准输入提取
本机（`--peers` 时含在线 peer）的 100.x IPv4 与 MagicDNS FQDN（去尾点），解析失败输出空、不阻塞调用方。

### 7.5 创建节点（create-node）

```bash
docker exec devbox-ts ts-cli create-node --name gw-node --authkey <KEY>
docker exec devbox-ts ts-cli create-node --name gw-node --container <目标容器名>
```

名称约束：仅字母、数字、连字符（`^[字母数字-]+$`）。同名冲突自动处理：
本机同名 → 直接复用；非本机同名 → Admin API 删除同名旧节点后重建（精确 `<名称>.` 前缀匹配、排除本机 IP，删除后等待 15 秒传播）。
若检测到服务端名漂移（本地自称 NAME 而服务端 FQDN 是 `NAME-N`），自动删除同名僵尸节点并把本机 rename 回目标名。
无 `--authkey` 时走 `tailscale set --hostname`（已注册节点改名）；纯改名场景不必重建节点。

### 7.6 删除节点（remove-node，释放名称）

```bash
docker exec devbox-ts ts-cli remove-node <节点名>
```

行为：Admin API 删除同名设备并等待 15 秒复检；仅删网络侧条目，**本机注销需另行 `tailscale logout`**。
**误删提示**：本命令按名称**裸前缀**匹配（`remove-node web` 会命中 `web`、`web-2`、`webapp` 等所有以此开头的设备），
与 `create-node` 内部的精确 `<名称>.` 前缀不同——释放名称前先用 `list-devices` 核对命中范围。

### 7.7 其他 API 命令

```bash
docker exec devbox-ts ts-cli expire <id|节点名>       # 使设备密钥过期（掉线直至重新认证）
docker exec devbox-ts ts-cli authorize <id|节点名>    # 授权设备接入
docker exec devbox-ts ts-cli rename <id|节点名> <新名> # 设备改名
docker exec devbox-ts ts-cli routes                   # tailnet 子网路由表（ID/PREFIX/NODE/APPROVED/ADVERTISED）
```

### 7.8 孤儿设备清理（ts-cleanup）

```bash
docker exec devbox-ts bash /usr/local/share/devbox/tools/runtime/ts-cleanup.sh devbox-svr          # 一次性
docker exec devbox-ts bash /usr/local/share/devbox/tools/runtime/ts-cleanup.sh devbox-svr --loop   # 常驻（每 6 小时一轮）
```

入口常驻方式见 5.4（`TS_CLEANUP_ENABLE=1` + `TS_CLEANUP_HOSTNAME`）；判定规则与安全阀见 5.4，
每次删除均打印设备名/id/lastSeen/命中规则日志，便于审计。

---

## 8 升级与回滚

### 8.1 升级 Tailscale 版本

1. 编辑 `layered/config/layers.yaml`：`args.TAILSCALE_VERSION: 1.106.4` → 新版本号（唯一改动点）。
2. `LAYER=ts bash scripts/build.sh`——版本变化改变构建上下文内容哈希，自动产出新内容 tag 并级联重建。
3. 更新部署侧 `TS_IMAGE` 指向新内容 tag（生产建议锁内容 tag，不用滚动别名）。

### 8.2 升级上游基座

`from_external: devbox:ssh` 在构建时解析上游 digest 固定注入；devbox-ssh 侧发布新基座后：
CI 的 paths 已监听 `solutions/devbox-ssh/**`（自动重建 devbox-ts），本地手动重建同样会解析到新 digest。
等待远端基座就绪由引擎 `wait-digest.sh` 负责（CI 内最长 40 分钟），本地构建前确认 `devbox:ssh` 可拉取即可。

### 8.3 CI 行为（了解即可）

`.github/workflows/devbox-ts-build.yml`：push（main、feat/**）与 PR 触发；监听 `solutions/devbox-ts/**`、
`common/layered-image-build/**`、`common/ts/**`、workflow 自身、`solutions/devbox-ssh/**`。
validate（shell 语法/引擎单测/compose config）→ build（等基座 → `ALIAS_PUSH=1` 仅 main 推滚动别名 → 谱系校验 → Tag GC 保留 3 个时间版本）。

### 8.4 回滚

内容 tag 不可变，回滚 = 换指针：

1. 找回旧内容 tag：本地 `layered/state/` 构建记录、GHCR 包页面时间版本（GC 保留 3 个）、或 CI 日志中的 `ts-<hash12>`。
2. 改 `.env`：`TS_IMAGE=ghcr.io/zeek-zhao/devbox-ts:ts-<旧hash12>`。
3. `docker compose -p devbox-ts --env-file .env up -d`（复用同一项目名，原地替换容器）。

不要用「重新构建旧版本号」的方式回滚——上游基座与 Tailscale 下载源都在前移，旧内容不可复现，只能用已推送的旧 tag。

---

## 9 故障排查

### 9.1 入口日志标志一览（grep 用）

| 日志片段 | 含义 |
|---|---|
| `启动 tailscaled（state=...）` | tailscaled 已拉起 |
| `tailscale up 完成（node=...）` | 登录注册成功 |
| `tailscale up 失败（n/30）...s 后重试` | 注册失败自动重试（默认间隔 10s，上限 30 次） |
| `serve 已生效：...（443 → 127.0.0.1:8000）` | serve 文件轨生效 |
| `警告：serve 配置失败，可登录后手动重跑` | serve 执行失败（登录成功后可 `docker exec devbox-ts tailscale serve --config=<路径>` 手动重跑） |
| `未设置 TS_AUTHKEY...仅启动 tailscaled，等待外部登录` | 三级凭证通道均空，容器存活但不入网 |
| `[ts-cleanup][warn] 无可用 API Key...跳过孤儿设备清理` | 清理被安全跳过（非故障） |
| `[ts-cleanup][warn] API 令牌无效...本轮跳过，不删除任何设备` | API Key 过期/无权限，安全阀生效 |

### 9.2 常见故障对照表

| # | 现象 | 原因 | 处置 |
|---|---|---|---|
| 1 | 日志停在「等待外部登录」 | `TS_AUTHKEY` 三级通道均空 | 按第 2.2 节补 env 或文件；或 `docker exec -it devbox-ts tailscale up`（交互登录）后按提示打开 URL |
| 2 | `up 失败（n/30）` 持续 | authkey 失效/过期；或节点名被占（管理台残留同名设备） | 换新 authkey 重填 `.env` 后 `docker compose ... up -d`；同名残留用 `remove-node` 释放后重试 |
| 3 | up 成功但无 serve 日志 | `TS_SERVE_CONFIG` 路径无文件；或 serve 阶段失败 | 核对挂载与 `TS_SERVE_CONFIG`；手动 `docker exec devbox-ts tailscale serve --config=<路径>` 看报错 |
| 4 | serve 生效但页面打不开 | 回源端口不在共享 netns 内监听 | 写法甲上游 devbox-ssh 的 Caddy 默认 **8443**，而默认配置回源 **8000**——按 5.2 自备回源 json（example 的 `<SERVE_UPSTREAM_PORT>` 口径）挂载并把 `TS_SERVE_CONFIG` 指向它 |
| 5 | tailscaled 报 tun/权限类错误 | 写法甲样例未声明 `NET_ADMIN` 与 `/dev/net/tun`（样例定位，GAP-05 待 REQ-004 裁决） | 正式链路用写法乙（宿主栈已带 `NET_ADMIN` + `/dev/net/tun` + `TS_USERSPACE=false`）；写法甲如需 userspace 形态，经 `TS_TAILSCALED_EXTRA` 注入 tailscaled 附加参数（实际效果待验证，属样例外用法） |
| 6 | 重建容器后要重新登录 | compose 顶层 `ts-state` 卷已声明但服务段未挂载（实况差异），state 在容器可写层 | 写法甲在服务段自行加卷挂载 `TS_STATE_DIR`；写法乙已带 `tailscale-state` 身份卷（重建不掉登录，验收项） |
| 7 | 清理/`ts-cli` API 类报缺 Key | 默认 compose 只透传 8 个环境变量，不含任何 API Key 变量 | `.env` 加 `TS_API_KEY`（或 `TAILSCALE_API_KEY`）并在 compose `environment` 补对应条目；或挂载文件通道（5.4） |
| 8 | `find-device` 120s 超时 | 控制面传播慢；或名称大小写/前缀不符 | 重试；或改用 `list-devices` 人工核对 FQDN（API 匹配为小写前缀） |
| 9 | `remove-node` 删多了 | 裸前缀匹配（7.6 误删提示） | 重建被误删节点（`create-node`）；后续操作前先 `list-devices` 核对 |
| 10 | 容器内命令提示 sudo 挂死 | 213 环境实证容器内 sudo 会挂死 | 容器内 root 无需 sudo；工具链已自动处理（lib.sh 按身份决定），不要手工加 sudo |
| 11 | `--loop` 清理进程"卡住"不退出 | 无 API Key 时空转等待是设计行为（避免 unless-stopped 重启循环刷日志） | 补 API Key 后下一轮自动恢复清理 |
| 12 | tailscale 侧网页证书告警 | 证书由 Tailscale 自动管理，需节点在线且 MagicDNS 开启 | `tailscale status` 确认在线；管理台确认 MagicDNS 已启用 |

---

## 10 需求项验收对照表（tests 实况）

### 10.1 测试矩阵与实跑结论

入口 `bash tests/run-tests.sh`（全离线：`tests/bin/` mock 垫片前置 PATH 遮蔽真实 `tailscale`/`tailscaled`/`curl`；
运行前强制清除宿主环境凭证变量；用例经 `TS_SOL_ROOT` 注入方案根，不依赖 BATS_TEST_FILENAME）。

| 文件 | 用例数 | 覆盖域 | 本手册编写时实跑结果 |
|---|---|---|---|
| `ts-common.bats` | 9 | TS-04 构建期 COPY / PATH / 薄壳纯度 / 副本可执行位 | 9 ok |
| `ts-entry.bats` | 4 | 入口链：身份门控 / up 重试缝 / serve 门控 | 4 ok |
| `ts-credentials.bats` | 9 | KEY-03 三级链 + secret-scan | 9 ok |
| `ts-lan.bats` | 7 | TL1 镜像冒烟 + TL2–TL7 集成（需真机环境） | TL1 ok；TL2–TL7 环境性 SKIP（无第二台 TS 设备/局域网对端时按设计跳过，不声称通过） |
| **合计** | **29** | — | **pass=29 fail=0（2026-12-15，`2f66b32` 实测；TL2–TL7 为 skip）** |

### 10.2 用例 → 需求项对照（实况清单）

| 用例（文件@序号） | 验收要点 | 对应需求/决策 |
|---|---|---|
| ts-common@001–005 | common/ts 构建期 COPY 进镜像 `/opt/devbox/common/ts`、PATH 注入、薄壳为符号链接→镜像内副本、仓库薄壳不 COPY、build.sh 构建前镜像参与内容哈希 | TS-04（2026-12-15 拍板） |
| ts-common@006–009 | 薄壳仅路径转发（无内联解析）、无第二套 extract-hosts 实现、入口 ts-cleanup 调用点为镜像内副本、副本含可执行位 | TS-04 / GAP-06 双轨并轨口径 |
| ts-entry@001 | 无 TS_AUTHKEY 仅启动 tailscaled 等待外部登录 | 身份门控（docs/19 注入名） |
| ts-entry@002–004 | up 成功路径；无 serve 配置不声明生效；up 重试缝（`TS_UP_RETRY_SLEEP=1` 加速）；serve 443→127.0.0.1:8000 门控 | SP-DVBOX-004 §6 入口职责 |
| ts-credentials@001 | credentials.sh 进镜像（build.sh 镜像 + layers 条目 + Dockerfile COPY） | KEY-03 staging 链 |
| ts-credentials@002–005 | 清理凭证：env 登记名 `TAILSCALE_API_KEY` 优先 → 归一名 `TS_API_KEY` 通道 → 文件直读兜底 → 全空跳过退出 0 | KEY-03 / RT-004 |
| ts-credentials@006–008 | 库级 TS_AUTHKEY 文件通道与 env 优先；入口端到端（`TS_AUTHKEY_FILE` 经 `cred_channel_get` 喂 up）；env 优先回归 | KEY-03 三级链 |
| ts-credentials@009 | secret-scan：方案内零真实凭证值、零裸凭证变量默认值 | 验收① / AGENTS §3.6 |
| ts-lan@TL1 | extract-hosts 解析样例 status：输出 100.x IPv4 + MagicDNS 去尾点 | REQ-005 §4.1/§4.2 镜像冒烟口径 |
| ts-lan@TL2–TL3 | 探测产物含 100.x 且格式合法（无 ts-hosts/cache 时 SKIP） | 集成预留 |
| ts-lan@TL4–TL7 | 第二台 TS 设备经 100.x 访问 `/healthz`、trusted-hosts 纳入、局域网/TS peer ping（未设 `TS_PEER_100X`/`LAN_PING_HOST` 时 SKIP） | 集成预留（不声称通过） |

> 验收纪律：本表「实跑结果」仅为离线套件结论；TL2–TL7 依赖真机双设备环境的集成项在无环境时按设计 SKIP，
> 不得在任何汇报中写为「通过」。镜像级真构建与 hadolint 校验随 CI 域执行（本开发链无 docker build 权限，README 已登记）。

---

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | 首版（from-zero 口径）：定位与双形态 netns 关系 / KEY-03 凭证三级通道 / TS-04 common/ts 镜像自包含 / 一键部署与配置详解 / 部署后验证 / 节点管理命令清单 / 升级回滚 / 故障排查 / 29 用例验收对照（实跑 pass=29 fail=0）。依据 `origin/main @ 2f66b32` 实况编写；GAP-08 归属待 K-2，落盘经 2026-12-15 任务批示 |
