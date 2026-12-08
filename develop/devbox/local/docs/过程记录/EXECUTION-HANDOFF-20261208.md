# 执行报告（可交接）——devbox 配置统一 / 清理 / 合并 / 镜像 / 复验

- 生成时间：2026-12-08 15:35（Asia/Shanghai）
- 状态：**待执行**（本报告只记录方案与确认事项，生成时未改代码、未删文件、未合并分支、未生成/拉取镜像、未部署）
- 交接方式：另一窗口 AI 读取本报告后按第 4 节顺序执行；遇第 2 节风险点或第 6 节注意事项必须先停下来问用户。

---

## 1. 已确认事项（用户 m10664）

1. **本地备份目录 = GitHub 备份仓库的本地软链目录**：`/home/jenkins/zeek_work/backup`（realpath 同路径，git remote（token 见本地 .secrets/gh_token，不入库））。"文档全部更新到最新"的目标即该目录（尤其 `devbox-local/`）。
2. **"矩形的镜像" = A + B 都处理**：
   - A：`devbox` 主镜像 `ghcr.io/zeek-zhao/devbox`；
   - B：`magpie` 与 `tailscale` 镜像；
   - 三者均**使用 main 分支/标签生成并拉取**对应镜像。
3. 方案其余部分按原方案执行。
4. 强制约束（全程有效）：
   - 所有提交身份仅 `zeek.zhao <zeek.zhao@foxmail.com>`（`git -c user.name=zeek.zhao -c user.email=zeek.zhao@foxmail.com`），禁止全局 config。
   - 文档先行、里程碑驱动、ISO 文档规范；每任务有记录。
   - 临时脚本用完即删，不留仓库/工作区。
   - 敏感信息不写入公开仓；凭证一律走本地占位符清单（具体值见本机 600 文件与 .secrets，不入库）。
   - 端口默认 **9999**（v15 起全站 https；`http` 返回 400 属预期）。

## 2. 当前状态快照（只读核查结果，2026-12-08 15:35）

- 工作区：`/home/jenkins/zeek_work/ai-docker`
- 分支：当前 `refactor/ts-magpie-arch` @ `00cfbe7`（工作区干净）
  - `main` @ `562f1d1`（`origin/main` 同）
  - `local` @ `b7e2ffb`（v14 已合入）
  - `git merge-base main refactor/ts-magpie-arch` = `562f1d1`；main..refactor = **63 commits**，反方向 0 → 可 fast-forward 合并。
  - diff 规模：57 files / +2941 / -812（合并冲突风险低，但仍需 review）。
- 当前容器（v17 全量重建后）：`devbox` / `devbox-magpie` / `devbox-ts` 全 healthy；端口 9999；e2e 26/26、bats 125 全绿。
- 相关工作流：`.github/workflows/devbox-build.yml`（main push/手动，tag `YYYYMMDD-HHmm` + latest）、`mirror-sync.yml`（nightly）、`local-ci.yml`。
- `mirrors.lock.json` 当前：`tailscale digest sha256:72c1e19e…`（stable-20261208-0452）、`magpie digest sha256:585dcafa…`（0.1.5916-20261208-0454）。

### 配置与文档现状（清点清单，供执行 AI 逐项处理）

- 配置文件（散落，待统一）：
  - `solutions/devbox/deploy-state.yaml`（**用户指定唯一文件**；本地真实凭证，不入库）
  - `develop/devbox/local/config.yaml`（当前 local 唯一配置源，待收敛/删除或降级为说明）
  - `develop/devbox/local/.env`（生成物，WEB_PORT 仍为 8000，待随统一配置重渲为 9999）
  - `develop/devbox/local/backup/deploy-state.yaml`（备份副本）
  - `solutions/devbox/config/values.yaml`、`solutions/devbox/config/devbox/tokens.env.tpl`、`solutions/devbox/config/profiles/{local,workbuddy}.env`、`solutions/devbox/.env.example`、`solutions/devbox/install/install.env.example`
- 备份仓现状 `backup/devbox-local/`：`deploy-state.yaml`（600）、`env.example.txt`、`env.txt`（600）、`README.md`、`values.local.yaml`；备份仓 HEAD `0646440`。
- 任务书/计划/报告 `develop/devbox/local/docs/`：`RF-000-v14重构任务书.md`、`RF-001-前置核查.md`、`RF-002-L1-L7收敛验证.md`、`RF-003-v14联调验收报告.md`、`RF-004-v15链路修复与Magpie检测记录.md`、`RF-005-v16任务书.md`、`双链路验收报告.md`、`过程记录.md`，以及本报告。
- 测试文件 `solutions/devbox/tests/`：`dsh.bats`、`entry-matrix.bats`、`magpie.bats`、`mounts.bats`、`policy.bats`、`smoke.bats`、`ts-lan.bats`、`v13.bats`、`v14.bats`、`v17.bats`、`vpn.bats`、`run-tests.sh`、`magpie-panel-update.mjs`、`MATRIX.md`、`REAL-HOST.md`、`ts/` 子目录。
  - 未发现 `*.bat`（Windows 批处理）文件，BAT 审查对象即上述 `.bats`（含子目录）。

## 3. 待执行步骤（按顺序，交接 AI 照做）

### 阶段 A：代码/文档审核与归类（先审后删）
- A1. 审核 63 个提交引入的全部变更，重点：重复/过期脚本、废弃配置模板、过期 README、历史 patch 残留。
- A2. 判定多余 → 删除；有价值 → 保留并在提交说明列清单。
- A3. `develop/devbox/local/docs/` 归类为四类子目录：`任务书/`（RF-000、RF-005）、`计划/`（RF-001、RF-002）、`验收报告/`（RF-003、RF-004、双链路验收报告）、`过程记录/`（过程记录.md、本报告）；修正所有引用链接。
- A4. 备份目录 `backup/devbox-local/` 文档更新到最新 v17 口径（9999、全 https、三容器、DSH 桥接、当前凭证/token 与 mirrors digest）。

### 阶段 B：配置统一为单一 YAML
- B1. **唯一事实源 = `solutions/devbox/deploy-state.yaml`**，按服务维度扩展：
  - `services.<name>.enabled`（portal / dsh / magpie / tailscale / file-share / terminal / console）；
  - 每个服务：网站访问账号/密码、token（如 `magpie.web_key` / `gateway_key`、DSH token、TS authkey/apiKey）；
  - 基础项：基础账号密码、`uid`/`gid`、端口（web **9999**、ssh 127.0.0.1:2222）、LAN IP、Host/MagicDNS FQDN；
  - **每一项写清晰中文注释**；敏感值只放本地文件，仓库内只留 `.example` 占位符。
- B2. 收敛其余配置文件（删除或改为 README 说明中的历史迁移说明）；`deploy-up.sh` 继续以该文件为输入；`develop/devbox/local/config.yaml` 与 `detect-env.sh` 改为读取/渲染同一 YAML（避免双源漂移）；重渲 `.env` 使 `WEB_PORT=9999`。
- B3. 配套**只留一个 README.md**（放 `solutions/devbox/README.md` 或仓库根，交接 AI 择一并统一引用），其余配置说明合并/删除。
- B4. 验证：`bash -n`、YAML parse、`docker compose --env-file <(deploy-up 渲染) config` 通过后再进入下一阶段。

### 阶段 C：备份与清理备份仓目录
- C1. 将 B 阶段整理后的 `devbox-local/` 内容备份到 `https://github.com/zeek-zhao/backup/blob/main/devbox-local/`（经本地 `/home/jenkins/zeek_work/backup` 提交推送，身份合规）。
- C2. 清空 `backup/devbox-local/` 原有文件（git rm + commit，历史保留），再写入最新文档/配置；敏感文件保持 600 且确认不被 GitHub push protection 拒绝（必要时拆分占位符）。

### 阶段 D：BAT/测试文件审查
- D1. 逐个审查 `tests/*.bats` 与 `tests/ts/` 是否仍被 `run-tests.sh` 引用：
  - 有用但命名不规范 → 抽取归类、改规范命名（如 `v13/v14/v17` → 语义化 `v14-ts-sidecar.bats`、`v17-dsh-bridge.bats`），同步 `run-tests.sh`；
  - 无用 → 删除并在提交说明中记录。
- D2. 继续检查其他遗留问题（过期 mock、废弃脚本、失效文档链接），修复后跑全量测试确认不回归。

### 阶段 E：合并 / 镜像 / 部署 / 复验
- E1. 将 `refactor/ts-magpie-arch` 合并进 `main`（63 commits，可 fast-forward；提交身份合规；保留完整历史）。
- E2. **镜像（A+B，均基于 main 分支/标签）**：
  - A：`devbox` 主镜像——由 main 触发 `.github/workflows/devbox-build.yml`（push main 或 workflow_dispatch），产出 `ghcr.io/zeek-zhao/devbox:<YYYYMMDD-HHmm>` + `latest`；
  - B：`magpie`（stable 通道）、`tailscale`（nightly 同步副本）——由 `mirror-sync.yml` 基于 main 生成/同步，产出 `ghcr.io/zeek-zhao/magpie:stable` 与 `.../tailscale:<tag>`；
  - **拉取**三者到本地（`docker pull`），把新 digest 回写 `solutions/devbox/config/mirrors.lock.json` 并提交。
- E3. 部署：`./deploy-up.sh up -d`（**禁止裸 docker compose**）；确认 `deploy-state.yaml` web=9999；如需重建用 `--force-recreate` 且全栈一起重建（避免共享 netns 错配）。
- E4. 复验口径：**e2e 26/26 PASS**（三入口 LAN / TS IP / MagicDNS，B1–B11）+ **bats 全量 125 用例全 ok**（含 RF-PERM1-3 / RF-BRIDGE1-3）。
- E5. **Magpie → DSH 链路专项确认（必须单独报告，不能只说测试通过）**：
  - 配置：`deploy-state.yaml` 含 magpie web/gateway key、MCP/skills 供给；DSH `cordis.patch.yml` magpie provider 模型（`our-free-model/...`）生效；
  - 部署：magpie 独立容器 + DSH/Caddy 经 127.0.0.1:3425 免 key；DSH Agents 列表可见 DeepSeek Harness；gateway key / MCP / skills 注入正确；
  - 测试：B9（AGENTS.md+PROJECT.md 托管块 marker）、B10（技能 ~/.dsh/skills）、B11（patch664/凭据600 全 dev）；
  - 输出明确结论："Magpie token / MCP / skill → DSH 链路最终状态：正确 / 不正确（附证据）"。

### 阶段 F：记录
- F1. 全过程按 ISO 规范写入 `develop/devbox/local/docs/过程记录.md`（里程碑 M1…、任务、决策、风险、验证结果、提交号）。

## 4. 操作顺序（严格）

审核(A1–A2) → 归类(A3) → 备份目录文档更新(A4) → 统一 YAML(B1–B2) → 单 README(B3) → 配置语法/合规验证(B4) → 备份推送+清空(C1–C2) → BAT 审查(D1–D2) → 合并 main(E1) → 构建/拉取镜像(E2) → 部署(E3) → 复验(E4–E5) → 记录(F1)。
每阶段结束向用户汇报；遇阻塞先问。

## 5. 风险点与规避

1. **共享 netns 错配**：只 recreate `devbox-ts` 或 `magpie` 会让 `devbox` 留在旧 netns → 9999 不通。规避：需要重建时全栈 `./deploy-up.sh up -d --force-recreate`。
2. **单文件 bind mount inode 钉死**：宿主 `sed -i` 改脚本后容器内不生效，需 recreate 对应容器或 `docker cp`。
3. **裸 docker compose 回落旧镜像**：曾导致 `start_tailscale: command not found` 崩溃循环。规避：一律 `deploy-up.sh`。
4. **配置双源漂移**：`config.yaml` / `.env` / `values.yaml` / `deploy-state.yaml` 多源并存是本次根因之一；统一前不要改动运行中的栈配置。
5. **GitHub push protection**：凭证/token 明文可能触发拦截；只推占位符版本，真实值留在本地 600 文件。
6. **merge 后 main 镜像构建**：main push 会触发 devbox-build；注意 workflow_dispatch 的 `update` 参数含义（1=更新依赖，0=仅重建固定版本）；本次按用户"生成新镜像"选默认更新。
7. **测试文件改名**：`run-tests.sh` 中硬编码用例名，改名必须同步，否则"全绿"假象（漏跑）。
8. **文档更新遗漏**：备份仓 `devbox-local/` 含 600 敏感文件，更新时保留权限与占位符策略。

## 6. 验证口径与注意事项（交接 AI 必读）

- 复验基线：e2e **26/26**、bats **125**（若 D 阶段新增/改名用例，总数可变，但必须全绿且覆盖原 125 项语义）。
- 访问口径：`https://10.22.67.213:9999`、`https://100.115.66.64:9999`、`https://devbox-rsz-ed-svr146-1ba2d7.tail0b7621.ts.net:9999`；纯 http 400 属预期。
- 提交身份：每次 `git -c user.name=zeek.zhao -c user.email=zeek.zhao@foxmail.com`，含合并提交。
- 不得使用全局 `git config --global`；不得把真实 token/口令写进公开仓。
- 临时脚本用完即删；长任务用 `setsid nohup ... &` + 日志轮询，避免 rw_exec 超时转后台后失联。
- 最终报告必须包含"Magpie token/MCP/skill → DSH 链路最终正确状态"的明确结论与证据，不能只报测试数字。

## 7. 交接检查清单（执行完逐项打勾）

- [ ] A 审核完成、多余文件删除清单已记录
- [ ] A3 任务书/计划/验收/过程记录四类归档完成、链接修正
- [ ] A4 备份仓 devbox-local 文档更新到最新
- [ ] B 单一 YAML（服务维度+基础项+逐项中文注释）完成，其他配置收敛
- [ ] B3 单 README 完成
- [ ] C 备份推送 + devbox-local 清空重写完成
- [ ] D BAT 审查/改名/删除完成，run-tests.sh 同步
- [ ] E1 合并 main 完成（提交号记录）
- [ ] E2 devbox/magpie/tailscale 三镜像基于 main 生成并拉取，digest 回写
- [ ] E3 部署完成、三容器 healthy
- [ ] E4 e2e 26/26 + bats 全量绿
- [ ] E5 DSH 链路明确结论已报告
- [ ] F1 过程记录更新、工作区干净
