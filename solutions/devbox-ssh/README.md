# devbox-ssh —— SSH 本地调试方案（SP-DVBOX-004 v4）

> 文档编号：RD-DVBOX-SSH · 版本：v4.0 · 日期：2026-12-10 · 作者：zeek.zhao（AI 执行） · 状态：待验证（镜像构建后跑 BTS-001 全集）
> 拆分依据：`/home/jenkins/zeek_work/DVBOX-SPLIT-PLAN-20261210.md`（SP-DVBOX-004）· 源码基准：ai-docker main@70d6c60（v6.5）
> 本方案 = 原 devbox 全栈容器剥离 DSH/Magpie/Tailscale 后的「SSH 本地调试」形态。

## 1. 定位与边界

| 维度 | 说明 |
|---|---|
| 承载 | sshd / ttyd 终端 / 门户（HomePage）/ 文件共享（FileShare 8081）/ 系统视图（SysView 8082）/ VPN（xray，可选） |
| 不承载 | DSH、Magpie、Tailscale（分别由 DSH 容器、magpie 容器、devbox-ts 方案承载） |
| 镜像 | 双层：`devbox-ssh-base:<v>`（工具链）+ `devbox-ssh:<v>`（FROM base sha256 引用 + 运行面 COPY，秒级） |

## 2. 端口矩阵（默认）

| 端口 | 服务 | 说明 |
|---|---|---|
| 8000 | Caddy 统一入口（主门户/路由） | http 默认；`ENABLE_TLS=1` 注入自签证书（SAN 含 devbox/localhost/127.0.0.1/LAN_IP） |
| 22 | sshd（密码=zsh shell） | compose 侧映射 `127.0.0.1:2222→22` |
| 3000 | HomePage 门户 | 卡片：终端/文件/系统/VPN（无 dsh/magpie/console 残留） |
| 7681 | ttyd（`-b /term`） | 经 Caddy `/term` 反代 |
| 8081 | FileBrowser 数据视图（`-b /file-share`） | dev / DEV_PASSWORD，聚合根可写 |
| 8082 | FileBrowser 系统视图（`-b /sys-share`） | dev / 独立凭证（凭证库持久化），只读 |
| 10000/10001 | xray VLESS（VPN 启用时） | 渲染产物 `/run/devbox/xray/` |

## 3. 分层构建（layered/）

```bash
# 一键（base 指纹不变时 ssh 层复用，秒级）：
bash solutions/devbox-ssh/scripts/build.sh              # LAYER=all
bash solutions/devbox-ssh/scripts/build.sh base         # 仅 base 层
bash solutions/devbox-ssh/scripts/build.sh ssh          # 仅配置层
# 谱系与校验：
cat  solutions/devbox-ssh/layered/state/layers.json     # gitignored，本地状态
bash solutions/devbox-ssh/layered/scripts/verify.sh     # base_ref=digest、上游 sha256 格式、边界断言
```

- base 指纹：`layered/scripts/hash.sh base`（Dockerfile.base + 入口/工具脚本内容哈希）；不变 → ssh 层直接复用镜像别名。
- 上游引用一律内容寻址：`FROM <registry>/<name>@sha256:…` 或 `base-<hash12>` tag；禁止浮动 latest 进渲染产物。
- registry 覆盖：`REG_FULL=ghcr.io/<account>`；CI（devbox-ssh-build.yml）注入 build-arg。

## 4. 最小使用路径

```bash
cd solutions/devbox-ssh
docker compose -p devbox-ssh up -d           # 需 .env（WEB_PORT/镜像引用等）
docker exec devbox-ssh cat /run/devbox/SERVICES.md   # 登录凭证与服务入口
# 测试（111 用例，容器内 bats）：
bash tests/run-tests.sh devbox-ssh           # 默认全集；或指定 sshd.bats 等
```

## 5. 目录导览

```
solutions/devbox-ssh/
├── dockerfiles/Dockerfile.base   # 工具链/二进制（xray/authgate/Caddy/ttyd/FileBrowser/zsh/git/tmux/uv/bats）
├── dockerfiles/Dockerfile        # FROM base@sha256 + 运行面 COPY（配置/脚本/模板）
├── entrypoint.sh      # 容器入口（顺序启动 10→90）
├── entrypoint.d/      # 08 源策略 / 10 base+tls / 20 render / 30 filebrowser / 80 services / 90 smoke
├── config/                       # Caddy/homepage/vpn/xray 模板与 values.yaml 渲染面
├── tools/runtime/                # gen-services-md / gen-homepage-yaml / credentials-lib 等
├── layered/                      # 分层构建机（hash/build-layer/verify/pull-layer/rollback；state/ 不入仓）
├── scripts/build.sh              # 一键构建入口（薄壳）
├── tests/                        # BTS-001 v4：14 文件 111 用例（见 docs/BTS-001-测试矩阵.md）
└── docker-compose.yml             # 本方案编排（无 TS sidecar）
```

## 6. 验收口径

1. `docker compose -p devbox-ssh config` VALID；
2. `tests/run-tests.sh` 全绿（SKIP 仅限任务书允许口径：TLS 未启用/VPN 未启用/宿主侧断言归 CI）；
3. 浏览器 MCP 走查：登录/终端/共享/sys 只读/VPN 订阅（SP-DVBOX-004 §6 L201）。
