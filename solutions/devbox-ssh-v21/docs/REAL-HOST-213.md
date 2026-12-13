# REAL-HOST —— 宿主环境记录（213）

> 版本：v4.0 · 日期：2026-12-10 · 作者：zeek.zhao（AI 执行） · 状态：现行
> 目的：固化 devbox 仓在本宿主的构建/验证环境事实，避免每轮重新勘查。

## 1. 主机与环境

| 项 | 值 |
|---|---|
| 宿主 | 10.22.67.213（内网，SSH 22，登录 jenkins） |
| 仓路径 | `/home/jenkins/zeek_work/ai-docker-local_ts`（ai-docker 本仓，2026-12-10 迁入）· 任务书 `/home/jenkins/zeek_work/DVBOX-SPLIT-PLAN-20261210.md` |
| 工作区 | `/home/jenkins/zeek_work`（跨仓操作见各仓 AGENTS.md） |
| docker | 宿主原生 docker；compose v2；`docker compose -p <proj>` 项目隔离 |
| bats | `/usr/bin/bats`（宿主可直接 `bats -c` 语法校验）；镜像内 bats 由 nvm node bin 提供 |
| 出口 | 出海链路极不稳定——构建期所有下载必须带重试；优先国内镜像源（源策略 policy.bats 覆盖） |

## 2. 常用命令约定

```bash
# 构建（长跑用 setsid nohup 落日志，勿占前台；勿 pkill/pgrep -f 自匹配）
cd /home/jenkins/zeek_work/ai-docker-local_ts/solutions/devbox-ssh
setsid nohup bash scripts/build.sh > /tmp/build-devboxssh-N.log 2>&1 &

# 静态校验
bats -c tests/*.bats        # 用例解析
bash -n entrypoint.d/*.sh layered/scripts/*.sh

# 测试（镜像构建+起容器后）
bash tests/run-tests.sh devbox-ssh
```

## 3. 已知坑（历史教训，勿重蹈）

1. 临时脚本一律 `/tmp` 且用完即删；仓内不留 `.split-tmp.py` 之类残留（AGENTS §2.6）。
2. `tr … </dev/urandom | head` 在 `pipefail` 下 SIGPIPE（exit 141）——随机串改 `/proc/sys/kernel/random/uuid`。
3. bind mount 单文件 inode 钉死：宿主改文件后需 recreate 容器才生效。
4. sidecar/主容器共栈（devbox-ts）：禁止裸 `docker compose up` 单独重建 sidecar（TS 节点身份丢失），重建顺序先主后 sidecar（AGENTS §2.5）。
5. 凭证：values.yaml 永不入仓；容器内凭证库持久化在 `/var/lib/devbox/<name>`（600）。

## 4. 变更记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v4.0 | 2026-12-10 | devbox 仓独立建档（由 ai-docker 仓宿主记录迁移收窄为 devbox 相关） |
