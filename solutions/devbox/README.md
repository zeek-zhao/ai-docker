# DevBox（devbox）—— 全栈随身开发容器工程

> 文档编号：RD-001 · 版本：v1.7 · 日期：2026-12-08 · 作者：zeek.zhao（AI 执行） · 评审：需求方已确认 · 状态：已发布
> 原始需求：`docs/plans/archive/PLAN-original.md`（ZeekDevAI Container 全栈随身开发容器方案）

## 0. 最小使用路径（M19：只看这里即可上手）

```bash
git clone https://github.com/zeek-zhao/ai-docker && cd ai-docker/solutions/devbox
# ① 配置（v18 起【唯一配置事实源】= deploy-state.yaml，含端口/开关/凭证/挂载，逐项中文注释）
cp deploy-state.yaml.example deploy-state.yaml && vim deploy-state.yaml
# ② 自检并启动（唯一部署入口；禁止裸 docker compose —— 镜像 digest 由 mirrors.lock.json 锁定注入）
./deploy-up.sh up -d
# ③ 取凭证与入口（随机密码/服务地址/密钥位置，一页全览）
docker exec devbox cat /run/devbox/SERVICES.md
```

> **v18 配置统一说明（历史迁移）**：v17 及以前的 `develop/devbox/local/config.yaml`（DL-010 唯一配置源）、
> `solutions/devbox/.env`、`config/values.yaml` 多源并存曾致端口/协议漂移（8000/http vs 9999/https）。
> 自 v18 起：**唯一事实源 = `solutions/devbox/deploy-state.yaml`**；`develop/devbox/local/scripts/detect-env.sh`
> 改读同一 YAML 渲染 `.env`（生成物）；`config.yaml` 已删除；`develop/devbox/local/README.md` 并入本文档；
> `config/values.yaml` 仅作 values 渲染链兜底（compose 20-render），不再承载部署开关。访问口径：
> 全站 https、端口 9999（`https://<LAN_IP>:9999` / `https://<TS_IP>:9999` / `https://<节点名>.<magicdns>:9999`），
> 纯 http 返回 400 属预期。

文档总索引（受控）见 `docs/README.md`（DC-002，含全部文档清单与三条阅读路径）；文档控制规则见 `docs/00-文档控制程序.md`。其余文档按需查阅：**密钥/备份/加密** → `docs/guides/security-ops.md`（GD-006，五维度总表+部署/轮换/灾备流程）；使用细节 → `docs/guides/usage.md`；升级 → `docs/guides/upgrade.md`；维护 → `docs/guides/maintenance.md`；架构 → `docs/architecture/design.md`。

## 1. 项目简介

基于 Ubuntu 24.04 的自包含开发容器：多阶段分层镜像；Caddy 在单对外端口（默认 8080）按路径反向代理导航首页、Web 终端、文件共享、DSH、Magpie，并做统一登录态会话鉴权；SSH 映射 2222:22；凭证由 `config/values.yaml` 按 `config/manifest.yaml` 渲染落位（无密文入库、无运行时解密）；Tailscale 持久连接（state 卷免重登录，D29）；只挂载 `data/` 数据目录。

- 镜像：`ghcr.io/zeek-zhao/devbox:<YYYYMMDD-HHmm>`（`latest` 恒指最新；CI 随 push 自动构建）
- 使用 → `docs/guides/usage.md`（.env 集中配置/凭证查询/Tailscale 首启自动登录 §6/冒烟测试 §7）；升级 → `docs/guides/upgrade.md`；维护/密钥 → `docs/guides/maintenance.md`；架构 → `docs/architecture/design.md`

## 2. 目录结构

```
solutions/devbox/
├── README.md                     # 本文档
├── Dockerfile                    # 多阶段分层构建（ARG 参数化，升级只改这里）
├── docker-compose.yml            # 编排模板（构建期 COPY 进镜像 /opt/devbox/compose.yaml——镜像内置模板的唯一来源）
├── .env.example                  # 集中配置模板（cp 为 .env；安装器亦可交互生成）
├── entrypoint.sh                 # 单一启动入口（≤60 行）：变量初始化 + 顺序 source + main 调度
├── entrypoint.d/                 # 模块化功能：05-vpn(渲染+Xray)/10-base/20-render/30-filebrowser/
│                                 #   40-homepage/50-magpie/60-dsh/70-tailscale/80-services/90-smoke
│                                 #   （方案 F：原 entrypoint-vpn.sh 已合并为 05-vpn.sh）
├── config/                       # 产品配置：vpn(xray+Caddyfile)/devbox(gitconfig,tokens 模板)/
│                                 #   manifest.yaml(落位声明)/values.default.yaml(默认值)/
│                                 #   caddy(仅 authgate 源码)/dsh/magpie/zsh/tmux/homepage
│                                 #   values.yaml（本部署真实值，gitignore，不入库）
├── scripts/                      # build / build-render / render-config（运行入口=compose）
├── tools/                        # upgrade.sh（运行期升级）/plugin-version-match.sh
├── tests/                        # Bats 冒烟测试（run-tests.sh + smoke.bats，BTS-001）
└── docs/                         # 文档体系（见 docs/README.md 索引）
    ├── guides/                   # GD：使用/升级/维护
    ├── architecture/             # AD：架构设计
    ├── issues/                   # 问题记录（R 编号索引）
    ├── plans/                    # 计划归档（含原始需求 PLAN-original.md）
    └── reports/                  # 验收记录与截图
```

> 编排模板：仓库 docker-compose.yml 为源，构建期 COPY 进镜像 /opt/devbox/compose.yaml（M22 脱离仓库交付形态，install.sh 从镜像导出）

## 3. 快速开始

```bash
./deploy-up.sh up -d
# 访问 https://<宿主>:9999/（dev 账号见 deploy-state.yaml credentials）
# local 外壳（同栈 alternate 启动器，共享同一配置源）：
#   cd develop/devbox/local && ./scripts/detect-env.sh && ./scripts/start.sh
```

## 4. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.7 | 2026-12-08 | v18 配置统一：唯一事实源 deploy-state.yaml（服务维度+逐项中文注释）；config.yaml 删除、local README 并入本文档；detect-env.sh 改读同一 YAML；全站 https:9999 口径 |
| v1.6 | 2026-12-07 | 本地部署外壳提示：快速开始补充 `develop/devbox/local/`（8000 端口 + 挂载默认开启）入口（local-N） |
| v1.5 | 2026-12-02 | 配置改为 `config/values.yaml` 渲染驱动（manifest 落位）；废弃 age 加密并删除 `pack.sh`；目录树/脚本清单/简介同步 |
| v1.1 | 2026-11-28 | M12：DevBox 更名/文档体系重组/Tailscale 持久化（D29）/升级 ARG 化 |
| v1.0 | 2026-11-27 | 首版（M1） |
