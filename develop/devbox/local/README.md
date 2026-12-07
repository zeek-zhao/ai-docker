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
./scripts/start.sh   # .env 缺失时自动从 config.yaml 渲染 → 拉镜像 → compose up -d
```

自检：

```bash
docker port devbox                       # 期望 8080/tcp -> 0.0.0.0:9999
curl -sI http://127.0.0.1:9999/ | head -1
docker exec devbox env | grep WEB_PORT   # 期望 9999
```

## 3. 关键配置（config.yaml，DL-010 起为唯一配置源）

所有部署配置（含开关项）只写在 `config.yaml`；`.env` 由 `scripts/detect-env.sh`
渲染生成（生成物：不入库、不手改）。yaml 中不存在/关闭的配置项在界面自动隐藏。

| 配置项 | 说明 |
|---|---|
| `network.web_port` | 宿主网页端口，9999；`LOCAL_WEB_PORT` 环境变量可临时覆盖 |
| `network.ssh_bind` | 默认 `127.0.0.1:2222`，仅回环不对外（宿主只开放 9999） |
| `network.public_url` | `auto` = 运行时探测 LAN IP（推荐）；也可显式指定 |
| `mounts.workspace_dir` | 挂到容器 `/workspace`（读写）；留空 = `$HOME/workspace` |
| `mounts.host_browse_dir` | 挂到容器 `/home/dev/workbuddy`（只读），禁止 `/`；留空 = `$HOME` |
| `features.*` | 各服务开关（dsh/magpie/tailscale 等） |
| `deploy.image` | 留空 = GHCR 默认镜像；本地镜像填 `devbox:dl9` 等 |

严禁在 `config.yaml` 写真实口令（凭证走 backup 仓 values.local.yaml）。

## 4. 文件清单

| 文件 | 说明 |
|---|---|
| `config.yaml` | 唯一配置源（DL-010） |
| `scripts/detect-env.sh` | config.yaml → 渲染生成 .env（compose --env-file 契约不变） |
| `scripts/start.sh` | 启动：渲染 .env → 拉镜像 → compose 叠加 up → PUBLIC_URL 提示 |
| `compose.local.yml` | 叠加层：9999 端口映射 + workspace/浏览目录挂载（`${VAR:?}` 强校验） |
| `tests/local.bats` | 脚本静态检查与配置渲染用例 |

## 5. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-07 | 首版：9999 端口本地部署外壳（local-N） |
| v2.0 | 2026-12-07 | DL-010：ENV 废弃，唯一配置源 config.yaml；删除 .env.example；补 local 分支 CI（local-ci.yml） |
