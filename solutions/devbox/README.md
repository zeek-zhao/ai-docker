# DevBox（devbox）—— 全栈随身开发容器工程

> 文档编号：RD-001 · 版本：v1.4 · 日期：2026-12-01 · 作者：zeek.zhao（AI 执行） · 评审：需求方已确认 · 状态：已发布
> 原始需求：`docs/plans/PLAN-original.md`（ZeekDevAI Container 全栈随身开发容器方案）

## 0. 最小使用路径（M19：只看这里即可上手）

```bash
git clone https://github.com/zeek-zhao/ai-docker && cd ai-docker/solutions/devbox
# ① 配置：只需 3 处（uid/gid 与端口，其余默认）
cp .env.example .env && vim .env          # HOST_UID/GID、WEB_PORT、SSH_PORT
# ② 密钥：从备份仓取部署私钥（解密一切内置密文的根钥）
#    backup 仓 devbox-keys/key.txt → 放到工程根 /secrets/key.txt（0600）
# ③ 自检并启动
./tools/env-check.sh --env .env && docker compose -p devbox up -d
# ④ 取凭证与入口（随机密码/服务地址/密钥位置，一页全览）
docker exec devbox cat /run/devbox/SERVICES.md
```

文档总索引（受控）见 `docs/README.md`（DC-002，含全部文档清单与三条阅读路径）；文档控制规则见 `docs/00-文档控制程序.md`。其余文档按需查阅：**密钥/备份/加密** → `docs/guides/security-ops.md`（GD-006，五维度总表+部署/轮换/灾备流程）；使用细节 → `docs/guides/usage.md`；升级 → `docs/guides/upgrade.md`；维护 → `docs/guides/maintenance.md`；架构 → `docs/architecture/design.md`。

## 1. 项目简介

基于 Ubuntu 24.04 的自包含开发容器：多阶段分层镜像；Caddy 在单对外端口（默认 8080）按路径反向代理导航首页、Web 终端、文件共享、DSH、Magpie，并做统一登录态会话鉴权；SSH 映射 2222:22；age 加密配置按清单还原；Tailscale 持久连接（state 卷免重登录，D29）；只挂载 `data/` 数据目录。

- 镜像：`ghcr.io/zeek-zhao/devbox:<YYYYMMDD-HHmm>`（`latest` 恒指最新；CI 随 push 自动构建）
- 使用 → `docs/guides/usage.md`（.env 集中配置/凭证查询/Tailscale 首启自动登录 §6/冒烟测试 §7）；升级 → `docs/guides/upgrade.md`；维护/密钥 → `docs/guides/maintenance.md`；架构 → `docs/architecture/design.md`

## 2. 目录结构

```
solutions/devbox/
├── README.md                     # 本文档
├── Dockerfile                    # 多阶段分层构建（ARG 参数化，升级只改这里）
├── docker-compose.yml            # 编排模板（构建期 COPY 进镜像 /opt/devbox/compose.yaml——镜像内置模板的唯一来源）
├── .env.example                  # 集中配置模板（cp 为 .env；安装器亦可交互生成）
├── entrypoint.sh                 # 启动入口：权限对齐/密码/Tailscale/起服务
├── entrypoint-vpn.sh             # 外层入口：渲染配置 → 起 Xray → exec entrypoint.sh
├── config/                       # 产品配置：vpn(xray+Caddyfile)/devbox(gitconfig,tokens 模板)/
│                                 #   manifest.yaml(落位声明)/values.default.yaml(默认值)/
│                                 #   caddy(仅 authgate 源码)/dsh/magpie/zsh/tmux/homepage
│                                 #   values.yaml（本部署真实值，gitignore，不入库）
├── scripts/                      # build / build-render / render-config / pack（运行入口=compose）
├── tools/                        # upgrade.sh（运行期升级）/plugin-version-match.sh
├── tests/                        # Bats 冒烟测试（run-tests.sh + smoke.bats，BTS-001）
└── docs/                         # 文档体系（见 docs/README.md 索引）

> 编排模板：仓库 docker-compose.yml 为源，构建期 COPY 进镜像 /opt/devbox/compose.yaml（M22 脱离仓库交付形态，install.sh 从镜像导出）
    ├── guides/                   # GD：使用/升级/维护
    ├── architecture/             # AD：架构设计
    ├── issues/                   # 问题记录（R 编号索引）
    ├── plans/                    # 计划归档（含原始需求 PLAN-original.md）
    └── reports/                  # 验收记录与截图
```

## 3. 快速开始

```bash
WEB_PORT=8080 SSH_PORT=2222 ENABLE_DSH=1 ENABLE_MAGPIE=1 docker compose -p devbox up -d
# 访问 http://<宿主>:8080/（dev / 123）
```

## 4. 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.1 | 2026-11-28 | M12：DevBox 更名/文档体系重组/Tailscale 持久化（D29）/升级 ARG 化 |
| v1.0 | 2026-11-27 | 首版（M1） |
