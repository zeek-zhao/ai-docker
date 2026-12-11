# AGENTS.md — devbox 方案（devbox-ssh/devbox-ts）开发规范

> 本文件为 ai-docker 仓方案级补充规范（devbox-ssh + devbox-ts），全局规范以仓库根 AGENTS.md 为准。
> 拆分方案：/home/jenkins/zeek_work/DVBOX-SPLIT-PLAN-20261210.md（SP-DVBOX-004 v4.0）。
> 源码基准：ai-docker main@70d6c60（v6.5）。

## 1. 仓库地图
- `solutions/devbox-ssh/`：SSH 本地调试方案（基础 image + 配置 image 双层；sshd/ttyd/门户/file-share/sys-share/VPN；无 DSH/Magpie/console/TS）。
- `solutions/devbox-ts/`：TS 层方案（FROM devbox-ssh 配置镜像哈希，仅 TS 差量；tailscale sidecar 共栈）。
- `solutions/devbox-ts/tests/layer-chain.bats`（待建）：跨方案镜像叠加链断言。
- `.github/workflows/`（仓库根）：devbox-ssh-build.yml 已迁入；devbox-ts-build.yml 串行链 + weekly.yml（base 漂移防护）为 devbox-ts 阶段待建。

## 2. 硬性约束（最高优先级）
1. 提交身份必须且只能是 `zeek.zhao <zeek.zhao@foxmail.com>`（含合并提交）。
2. 凭证不入仓：`values.yaml`、`state/`、`.build-state/`、`.env` 均已 gitignored。
3. 分支规范：`feat/<topic>` / `fix/<topic>`；合并 squash 到 main。
4. 镜像引用一律内容寻址（`<name>:<YYMMDD>-<shorthash>` 或 `name@sha256:…`），禁止浮动 latest 进 compose/deploy 渲染产物。
5. devbox-ts 栈重建顺序：先主容器后 sidecar；禁止裸 `docker compose up` 重建 sidecar（TS 节点身份丢失）。
6. 临时脚本用完即删，不得留在仓内。

## 3. 镜像分层（SP-DVBOX-004 §2/§3）
- `devbox-ssh-base:<v>`：dockerfiles/Dockerfile.base（工具链/二进制，指纹不变不重建）。
- `devbox-ssh:<v>`：dockerfiles/Dockerfile（FROM base 的 sha256 引用，COPY 运行面，秒级）。
- `devbox-ts:<v>`：solutions/devbox-ts/dockerfiles/Dockerfile（FROM devbox-ssh 的 sha256 引用 + TS 差量）。
- 上游引用由 build.sh/CI 注入 build-arg（BASE_IMAGE_REF / SSH_IMAGE_REF），谱系记录 state/layers.json（gitignored）。

## 4. 测试
- 每个使用的软件/组件至少一条 BATS 基本用例（清单见方案 §5）。
- 实施顺序：devbox-ssh 全绿 → 用户确认 → devbox-ts。
