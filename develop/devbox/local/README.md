# develop/devbox/local —— DevBox 本地部署外壳（9999 端口）

> 文档编号：DL-000 · 版本：v1.0 · 2026-12-07 · 维护人：zeek.zhao
> 所属分支：`local`（长期保留；未收到合并指令前一切改动只在本分支）
> 方案正文：`solutions/devbox/`；本目录是该方案的**本地部署配套外壳**
> （定位见根 `AGENTS.md` §2.1 develop 目录说明）。

## 1. 范围

本地（宿主机）部署 DevBox：宿主 **9999** → 容器 8080；workspace 与宿主浏览目录
挂载默认开启；镜像默认拉 `ghcr.io/zeek-zhao/devbox:latest`，不本地自建。
容器内 Caddy `:8080` 监听**不改**（内部自检与 forward_auth 依赖它）。

## 2. 快速开始

```bash
# 在仓库根目录
cd develop/devbox/local
LOCAL_WEB_PORT=9999 ./scripts/detect-env.sh   # 生成/维护 .env（WEB_PORT 继承已有值，不再强制覆盖）
./scripts/start.sh                            # 拉 GHCR 镜像并 compose up -d（base + 本叠加层）
```

自检：

```bash
docker port devbox                       # 期望 8080/tcp -> 0.0.0.0:9999
curl -sI http://127.0.0.1:9999/ | head -1
docker exec devbox env | grep WEB_PORT   # 期望 9999
```

## 3. 关键配置（.env）

| 键 | 说明 |
|---|---|
| `WEB_PORT` | 宿主网页端口，9999；`LOCAL_WEB_PORT` 显式传入时覆盖，否则继承已有值 |
| `SSH_PORT` | 默认 `127.0.0.1:2222`，仅回环不对外（宿主只开放 9999） |
| `PUBLIC_URL` | `http://<LAN_IP>:9999`，detect-env.sh 自动计算 |
| `WB_WORKSPACE_DIR` | 挂到容器 `/workspace`（读写），必须显式指定 |
| `WB_HOST_BROWSE_DIR` | 挂到容器 `/home/dev/workbuddy`（只读），禁止 `/` |

模板见 `.env.example`；严禁在 `.env` 写真实口令并提交。

## 4. 文件清单

| 文件 | 说明 |
|---|---|
| `scripts/detect-env.sh` | 环境探测与 .env 生成（WEB_PORT 继承语义，修 K3） |
| `scripts/start.sh` | 启动：source .env → GHCR 拉镜像 → compose 叠加 up → PUBLIC_URL 提示 |
| `compose.local.yml` | 叠加层：9999 端口映射 + workspace/浏览目录挂载（`${VAR:?}` 强校验） |
| `.env.example` | 配置模板（无真实凭证） |
| `tests/local.bats` | 脚本静态检查与 .env 规则用例 |

## 5. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-07 | 首版：9999 端口本地部署外壳（local-N） |
