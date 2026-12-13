# AGENTS.md（devbox-ssh-v21 方案目录补注）

全局规范见仓库根 AGENTS.md（本文件只补方案内口径）。

## v21 硬性口径（与全局规范叠加）

1. **单一配置源**：运行时一切配置只读 `/etc/devbox/config.yaml`；任何脚本不得引入第二配置来源（硬编码默认值仅限 schema 里的安全缺省）。
2. **纯化边界**：本方案不包含 Magpie / Tailscale / DSH——`entrypoint.d/` 不存在 50-magpie/60-dsh/70-tailscale；工具链脚本不得引用 MAGPIE_*/TS_* 变量。
3. **最小暴露**：compose 仅发布 `${WEB_PORT:-8443}` 与可选 `${SSH_PUBLISH}:22`；新增端口必须先改本文件并说明理由。
4. **测试随镜像**：tools/v21/verify 为分服务自检唯一实现；tests/ bats 与其共享断言口径；镜像内可独立运行。
5. **备份仓操作**：一律经 lib/backup-lib.sh（bk_* 函数）；禁止在业务脚本里直写 GitHub API。
6. **临时脚本**：遵守全局 §3.2（local/ 目录 + 日期前缀 + 7 天寿命）。
