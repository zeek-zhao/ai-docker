# devbox-ssh 验证记录

> v23 整理注记（2026-12-15）：本件自顶层 docs/ 迁入 docs/方案/（原名保留，git mv 保历史）。

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

> 文档编号：DVBOX-SSH-03 · 版本：v1.1 · 日期：2026-12-15 · 作者：zeek.zhao（AI 执行） · 状态：v22 上收首版

## 1 范围

本文汇总 devbox-ssh 方案的验证材料：附录A 为镜像内 BATS 测试矩阵（原 docs/BTS-001-测试矩阵.md），附录B 为人工验收指引（原 docs/人工验收指引.md），均整篇并入、原貌保留。运行入口：容器内 `bash tests/run-tests.sh devbox-ssh`；宿主一键部署+自动验收 `solutions/devbox-ssh/deploy/oneclick.sh`。

## 2 修订历史

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-15 | v22 上收首版：附录A/B 整篇并入 |

## 附录A BTS-001 测试矩阵（原 solutions/devbox-ssh/docs/BTS-001-测试矩阵.md）

## BTS-001 —— devbox-ssh 测试矩阵

> 版本：v4.0 · 日期：2026-12-10 · 作者：zeek.zhao（AI 执行） · 状态：静态校验通过（bats 解析 111/111），运行验证待镜像构建
> 依据：SP-DVBOX-004 §5（BATS 测试清单）· 运行方式：`bash tests/run-tests.sh devbox-ssh [用例…]`（容器内 bats）

### 1. 用例清单（14 文件 / 111 条）

| # | 文件 | 用例数 | 覆盖组件 | 关键断言 |
|---|---|---|---|---|
| 1 | smoke.bats | 26 | 全局冒烟 | 工具链/端口矩阵（22/3000/7681/8081/8082/8000）/登录/路由/SysView/SERVICES.md/tmux/env-check/apt 索引/healthcheck/gen 重跑无残留 |
| 2 | sshd.bats | 4 | sshd | :22 监听；OpenSSH 横幅；dev shell=zsh；密码登录回环（无 sshpass 则 SKIP） |
| 3 | ttyd.bats | 3 | ttyd | 进程在（-b /term）；:7681/term/ 200；websocket 101 升级握手 |
| 4 | caddy.bats | 5 | caddy | validate 通过；主门户 200/302/308；8081/8082 上游健康；自签握手 CN=devbox（无证书 SKIP） |
| 5 | filebrowser.bats | 6 | filebrowser×2 | 数据视图登录 JWT+列表+上传下载回环；系统视图登录+浏览+写入被拒（403/401/500） |
| 6 | homepage.bats | 5 | homepage | :3000 200；渲染产物存在；卡片含 终端/文件/系统/VPN；无 dsh/magpie/console 残留 |
| 7 | xray.bats | 5 | xray+render-config | 二进制可执行；status.json enabled；UUID 非占位；-test 通过+端口监听；订阅串 vless/vmess |
| 8 | mounts.bats | 5 | 挂载面 | workspace rw；/run/wb-config 只读；workbuddy ro bind；无 magpie-data 残留 |
| 9 | entry-matrix.bats | 15 | entrypoint.d 脚本族 | 10-base tls 注入幂等；20-render 产物齐全；25-mounts bind；30/40/80 探针 |
| 10 | san.bats | 4 | 10-base 证书 | 证书对存在；SAN 含 devbox/localhost/127.0.0.1/LAN_IP；SAN 未变不重签（notBefore+mtime 幂等） |
| 11 | policy.bats | 11 | 源策略 | SOURCE_POLICY 矩阵生效源日志（npm/go/pypi/apt/github 首选国内代理） |
| 12 | base-image.bats | 9 | base 镜像 | caddy/ttyd/filebrowser/xray/zsh/git/tmux/uv/python 各版本可执行 |
| 13 | layer-config.bats | 4 | 配置镜像 | versions.json 字段齐全；无 dsh/magpie/tailscale 产物；模板编译；manifest 迁移标记（可选 SKIP） |
| 14 | vpn.bats | 9 | VPN 专项 | VP1 进程/端口；VP2 配置一致；VP3 订阅一致；VP4 出口 IP（可选） |

### 2. SKIP 口径（任务书允许）

- TLS 未启用（无自签证书）→ caddy 握手 / san 系列自动 SKIP；
- VPN 未启用（无 status.json）→ xray 系列 SKIP；
- 系统视图凭证未持久化 / SERVICES.md 无密码 → filebrowser 对应用例 SKIP；
- sshpass 未进镜像 → sshd 登录回环 SKIP（宿主 CI 侧覆盖）；
- `docker history` 无 dsh 层、fingerprint 二次构建秒级 → 归 CI（devbox-ssh-build.yml）与 verify.sh，容器内不重复。

### 3. 运行前置

1. 镜像 `devbox-ssh:<tag>` 已构建（`bash scripts/build.sh`）；
2. `docker compose -p devbox-ssh up -d` 且容器 healthy；
3. `WEB_PORT=8000`（或缺省）经 run-tests.sh 透传，避免宿主发布端口污染。

### 4. 变更记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v4.0 | 2026-12-10 | 按 SP-DVBOX-004 §5 由 v3 全家桶矩阵拆分/瘦身：删 dsh/magpie/ts 用例，新增 9 个组件文件（sshd/ttyd/caddy/filebrowser/homepage/xray/san/base-image/layer-config），保留 smoke/mounts/entry-matrix/policy/vpn |
| v1.1 | 2026-12-15 | v23 整理：自顶层 docs/ 迁入 docs/方案/（原名保留），文首加迁移注记 |

## 附录B 人工验收指引（原 solutions/devbox-ssh/docs/人工验收指引.md）

## devbox-ssh（v21）人工验收指引

> 一键脚本：`solutions/devbox-ssh/deploy/oneclick.sh`（宿主运行，纯 bash + docker，无其他依赖）

### 1. 一键部署

```bash
cd solutions/devbox-ssh
# 方式 A：本地随机密码（推荐首次）
bash deploy/oneclick.sh --mode local --stop-old
# 方式 B：备份仓配置
GH_TOKEN=ghp_xxx bash deploy/oneclick.sh --mode backup \
  --backup-repo <owner>/<repo> --backup-path devbox-ssh/config.yaml --stop-old
```

`--stop-old` 会先移除旧栈容器（devbox / devbox-ts / devbox-magpie）。脚本完成会打印**访问清单**（面板 URL、凭证打码项、SSH 端口）。

### 2. 逐项验收表（人工打勾）

| # | 项目 | 操作 | 预期 |
|---|------|------|------|
| 1 | 面板登录门 | 浏览器开 `https://<IP>:8443`（无 key；宿主 8000 被 magpie-gw 占用） | 出现登录/凭证页，未授权不可见管理内容 |
| 2 | 凭证登录 | 用清单中 portal 密码登录 | 进入首页，homepage 卡片渲染 |
| 3 | FileBrowser | 面板卡片进入文件共享 | 列表可见、上传/下载一次往返 |
| 4 | Web 终端 | 面板卡片进入终端 | 出现 shell 提示符，可执行命令 |
| 5 | SSH | `ssh -p <端口> dev@<IP>`（若发布） | banner 正常、密码/密钥登录成功 |
| 6 | 自检 | `docker exec devbox /usr/local/share/devbox/tools/v21/verify` | `PASS=9 FAIL=0`（vpn 未启用时 SKIP） |
| 7 | 配置回环 | `docker exec devbox config-push` 后改一字段再 `config-fetch` | 拉取内容与推送一致 |
| 8 | 端口收敛 | `ss -ltnp | grep -E '8000|2222'` | 仅 oneclick 指定端口；无 9999/3425 等旧端口 |

### 3. 回滚

```bash
docker compose -f solutions/devbox-ssh/docker-compose.yml -p devbox-ssh down
# 旧栈重建（v20 镜像仍在 ghcr）：
# docker run -d --name devbox -p 8000:8000 ghcr.io/<owner>/devbox:ssh-<hash>
```

### 4. 常见问题

- **healthy 超时**：`docker logs devbox` 看启动序列（verify 失败会打印哪项 FAIL）。
- **备份仓模式拉取 401**：确认 `GH_TOKEN` 对该私有仓有 Contents:Read 权限。
- **端口被占**：`--web-port` 换端口；SSH 冲突用 `--ssh-publish 0.0.0.0:2223`。
