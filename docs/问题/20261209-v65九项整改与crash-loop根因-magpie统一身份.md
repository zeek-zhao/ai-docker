# 20261209 · v6.5 九项整改与 devbox crash-loop 根因修复

## 受控信息
| 项 | 值 |
|---|---|
| 文档编号 | ISSUE-20261209-02 |
| 版本/状态 | v1.0 / 已关闭 |
| 关联提交 | eea9841（v6.5 九项整改）、136e86b/2e2cf42（v6.4 前序） |
| 日期 | 2026-12-09 |

## 一、问题与需求（九项，需求方 2026-12-09 19:07/19:28 两轮确认）
1 干净重部署流程；2 真实链路验证（dsh token/插件/magpie agent）；3 magpie agent 不出现（需与 devbox 统一运行身份，不允许只读降级）；4 备份缺 tsipv 站点（以 tsipv 为主 tsipv4 补充）；5 挂载映射文档+media 目录 filebrowser 可见；6 镜像 digest 台账；7 仅保留 main 分支；8 备份脚本通用化；9 收尾。

## 二、根因分析（crash-loop）
- 现象：devbox 每 ~10s 退出（ExitCode 1），RestartCount≥20，日志终止于「启动 DSH/Magpie」。
- 取证：compose entrypoint 临时改 `bash -x` 全量 xtrace，死点锁定 60-dsh.sh ts-hosts 回退链。
- 根因 A（主因）：`_dhost="$(grep -v '^100\.' ts-hosts | head -1)"` —— ts-hosts 全为 100. 行时 grep 无匹配退出码 1，`set -o pipefail` 使管道返回 1，赋值语句非零 → `set -e` 杀死启动。此前未触发是因为 ts-hosts 历史上含 MagicDNS FQDN 行（grep 有输出返回 0）。
- 根因 B（同族）：60-dsh.sh RF-007 播种行首 `[ -d ] && [ -f ] && [ ! -f ]` 条件链与 `[ -z "$_dhost" ] && _dhost=...` 短路链——条件不成立时整链非零（set -e 下属高危模式，虽按 bash 语义左侧失败不直接退出，但与函数返回值/管道组合即爆雷）。
- 根因 C（前置事实）：magpie 容器自 v6.4 起从未随 compose 重建，单文件 bind mount 的 docker-entrypoint.sh 在 git 更新后因 inode 更换而陈旧（sha 377753≠c04c79），v6.4 settings.yaml 恢复逻辑从未生效 → Agents 页 magpie agent 缺失/漂移。

## 三、整改与验证
| # | 整改 | 验证 |
|---|---|---|
| 根因修复 | 60-dsh.sh 两处改显式 if + `| head -1 \|\| true`；05-vpn.sh UUID 提取加 `|| true`；entrypoint.sh 增 ERR trap 失败定位日志（文件:行:命令，生产保留） | devbox healthy，restarts=0，连续两轮 up 稳定 |
| #2/#3 | magpie `user: 1000:1000` + 入口整目录挂载 ./magpie→/opt/magpie-glue:ro + magpie-config 命名卷属主化 | `id`=uid1000；cordis.patch.yml dev:dev 双向可写；settings.yaml 600 dev:dev（R38 imported 兜底生效） |
| #1 | tools/runtime/redeploy-clean.sh（down -v→镜像清理→缓存重置保留凭证→pull→up→健康等待，--dry-run） | 脚本落库，语义自检通过 |
| #4 | backup-lib.sh collect_routes 解析 Caddyfile handle→reverse_proxy，站点节含 tsipv 15 条 + tsipv4 | 备份 yaml 含完整路由节 |
| #5 | gen-mounts-doc.sh（docker inspect 实时生成 docs/mounts.md）；compose 增 ${MEDIA_DIR:-./data/media}:/home/dev/files/media | mounts.md 生成；/home/dev/files/media dev 可写 |
| #6 | config/mirrors.lock.json 增 devbox_self 台账（20261209-1548 / sha256:ef71eb8… / CI run 48255156634） | 台账入库 |
| #7 | 仓库仅 main（deploy/workbuddy 已并） | git branch -a 确认 |
| #8 | backup-deploy-values.sh 通用化（--env 参数/分享码三级回退/index upsert）；workbuddy 侧薄封装 | 双环境复用同一脚本 |
| 挂载收敛 | entrypoint.d/tools/runtime 8 个单文件 ro 挂载收敛为 2 个目录挂载（inode 常青，根因 C 类问题根治） | 容器 Mounts 无陈旧单文件脚本 |

链路验证：/dsh/login 200；/magpie/ 302→统一会话登录（面板本体直连 401 为 TRUST_PROXY 设计，经 Caddy 会话放行）；网关 3425 401（key 鉴权正常）；filebrowser 8081 200；media 可写。

## 四、遗留与教训
- 教训 1：`set -euo pipefail` 脚本内 `var="$(grep … | head …)"` 类赋值必须 `|| true` 兜底；行首 `cond && cmd` 链一律改显式 if。
- 教训 2：单文件 bind mount 引用 git 追踪脚本 = 延期生效炸弹，一律目录级挂载。
- 遗留：devbox 自镜像 digest 台账依赖 CI 每次构建后人工/脚本回写（当前为快照）；B15-17 深链路（插件安装/agent 兑换）留待下轮验收窗口。
