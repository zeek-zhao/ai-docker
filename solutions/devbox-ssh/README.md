# devbox-ssh（IMG-V21）

单容器 SSH 基座方案（v21 重构）：**镜像内嵌 + 单一配置源 + 最小暴露**，设计思路对齐 magpie-gw（cfg 唯一源 / 备份仓 / verify 分服务），端口面全新（默认 8443）避免与既有栈冲突。

## 定位

Caddy 面板 + File Browser + Web 终端 + HomePage + VPN(VLESS-WS) + auth 登录门 + sshd，**不含** Magpie / Tailscale / DSH（归 devbox-dsh / devbox-ts / magpie-gw）。

## 核心口径

1. **唯一配置源** `/etc/devbox/config.yaml`（schema 见 config/config.example.yaml）；一切启动只读该文件，重建即重初始化。
2. **配置提供二选一**（init 交互）：
   - 备份仓：`docker run --rm -it -e GH_TOKEN=… IMAGE init` → 选 [1] → 确认 repo/path（不给即退出）→ 拉取落位；
   - 本地：选 [2] → 逐服务随机密码逐项确认（可改）→ 生成 → 可选推送备份仓（**哈希比对保证本地 ≡ 远端**）。
3. **最小暴露**：compose 只发布 `${WEB_PORT:-8443}`（Caddy 页面）+ 可选 `${SSH_PUBLISH}:22`；备份仓模式零挂载。
4. **配置阶段产出**：`gen-all`（各服务配置/证书）+ `verify <service>`（分服务测试：caddy/auth/filebrowser/homepage/terminal/ssh/vpn）+ tests/（bats 随镜像）；启动末尾自动 `verify all`。

## 使用

```bash
# 初始化（交互）
docker run --rm -it -e GH_TOKEN=xxx ghcr.io/zeek-zhao/devbox-ssh:latest init
# 部署（备份仓模式，零挂载）
CONFIG_REPO=owner/devbox-backup CONFIG_PATH=devbox-ssh/config.yaml GH_TOKEN=xxx \
  docker compose up -d
# 分服务自检
docker exec devbox-v21 devbox-verify all
```

## 构建

分层引擎 `common/layered-image-build/`；本方案单层链：`app`（FROM v20 冻结 base 层 digest，见 layered/config/layers.yaml）→ 内容 tag `devbox-ssh:app-<hash12>`，滚动别名 `devbox-ssh:app`（镜像名已统一 devbox-ssh，2026-12-14 拍板 B-5）。
