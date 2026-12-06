# TS-001 测试指南

> 文档编号：TS-001 · 版本：v1.0 · 日期：2026-12-01 · 作者：zeek.zhao（AI 维护） · 评审：需求方已确认（M32 全案） · 状态：已发布
> 修订历史
> | 版本 | 日期 | 变更 | 批准 |
> |---|---|---|---|
> | v1.0 | 2026-12-01 | 初版：Bats 33 项 + E2E 固化（M32 任务 3，承 BTS-001） | zeek.zhao |

## 1. 测试分层
| 层 | 载体 | 运行环境 | 门禁 |
|---|---|---|---|
| 静态 | `sh -n` / B8.4/B8.6 静态断言 | 本地 | CI |
| 冒烟 | tests/*.bats 33 项 | CI 容器（非交互子集）+ pty 子集 LOCAL-ONLY | CI 非交互项 |
| E2E | agent-browser + Chrome 真实浏览器 E1~E8 | 本地远端终端 | 人工（TD-020） |

## 2. 本地运行
```bash
# 前置：本地需有 docker + bats；pty 用例需 script 命令
cd solutions/devbox
bats tests/install.bats --filter "B7.4|B7.5|B8.4|B8.6"   # 非交互/静态项
bats tests/smoke.bats                                     # 需先起冒烟容器（CI 同款命令见 workflow）
# 注意：bats 文件不能用 bash -n 验证（@test 语法），直接跑 bats（M31 教训）
```
冒烟用例清单（33 项）与断言详见 `tests/smoke.bats` 的 @test 标题（B1.x 工具链 / B2.x 路由 / B3.x 凭证 / B4.x 服务编排 / B5.x tmuxs / B6.x 运维）。

## 3. CI 门禁
`.github/workflows/devbox-build.yml`：push `ai-devbox`/`main` 触发 → build-and-push → scan → smoke-test（**前置校验镜像 digest，防旧 latest**，M31 教训）→ cleanup-ghcr；weekly-maintenance 周触发。失败先看 `Wait for web ready` 步骤（容器 Exited 多为 set -e 陷阱，见 DV-001 §4）。

## 4. E2E 浏览器套件（E1~E8，M31 固化）
前置：远端终端 `nvm use v22.23.5` + agent-browser 0.45.0（`npm i -g agent-browser`）；冒烟实例 `devbox-e2e`（CI 同款 docker run 命令，端口 18080/12222）。

```bash
# E1 认证门：浏览器开 https://127.0.0.1:18080/login（--ignore-https-errors）
agent-browser open "https://127.0.0.1:18080/login" --session $S --ignore-https-errors
agent-browser snapshot -i --session $S          # 取表单 ref → fill dev / $DEV_PASSWORD → click 登录
# E3 DSH：token 取自容器 /run/devbox/dsh/url.txt → 开 /dsh/?token=…
#   断言：title=Chief — DeepSeek Harness，模型路由组可见（Magpie 集成）
# E4 Magpie：开 /magpie/ → Agents/Sessions/Library/Routing/Gateway 全导航
# E5 信任链：trusted-hosts.txt 行数 == /proc/$(pgrep -f 'dsh web')/cmdline 按 \0 分隔的 --trusted-host 个数
# E6 SSH：sshpass -p $DEV_PASSWORD ssh dev@127.0.0.1 -p 12222 'tmuxs dev; tmux ls'（zsh+四窗）
# E7 upgrade：容器内 upgrade.sh --check 双版本探测；重启分支日志写入成功（D1 修复验证）
# E8：SERVICES.md 凭证与实际登录一致
```
LOCAL-ONLY 原因：pty 用例（script/python pty）回放对位不稳定（TD-018 §5、TD-019 复验），CI 不可靠。

## 5. 缺陷记录联动
E2E/冒烟发现缺陷 → 登记 `docs/issues/` R 编号 → 修复后在本文件补验证记录 → CH-001 同步。

## 6. WP-004 双测试体系补充（2026-12-03）

| 测试 | 位置 | 覆盖 | 运行 |
|---|---|---|---|
| 反代 Location 单测（11 例） | `develop/devbox/workbuddy/tests/portal-location-rewrite.test.js` | Magpie settings/about 3xx 根路径 query/hash 改写（F1 回归） | `node develop/devbox/workbuddy/tests/portal-location-rewrite.test.js`（仓库根） |
| profile 加载（4 例） | `develop/devbox/workbuddy/tests/profile-load.test.sh` | profile 路径/默认值/显式优先/行尾注释 | `bash develop/devbox/workbuddy/tests/profile-load.test.sh`（仓库根） |
| 浏览器 E2E（CDP） | `develop/devbox/workbuddy/tests/browser-e2e.py` | 登录 + 8 页面渲染截图 + settings/about 专项（无浏览器 MCP 时的等价替代） | `python3 develop/devbox/workbuddy/tests/browser-e2e.py --base <URL> --sharecode <CODE> --password <PW> --magpie-key <KEY>` |
| 容器内冒烟（新增 B10×5） | `solutions/devbox/tests/smoke.bats` | Magpie 版本一致/插件清单合法/profile 内置/DSH bundles 防回归/`--magpie` 独立模式 | `tests/run-tests.sh`（容器内，共 44 例） |

> 关系：bats + Node/Shell 单测做构建/容器内快速自检；browser-e2e.py 做公网端到端（部署后）。
