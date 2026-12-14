# 执行记录-W1-SSH（IMG-01 → DOM-01 → DOM-06 · feat/plan-ssh）

> 执行代理：w1-ssh（worktree ../ai-docker-main-wt-ssh，分支 feat/plan-ssh，基线 ebb60b9）。
> 口径：每任务一 commit，三件套（实现+断言+本记录）同 commit；真实密钥零出现；禁止 git push。

## IMG-01 · 镜像名统一 devbox-ssh（B-5 / G-24 同批）

### 改写点（2026-12-15）

| 文件:行 | 改前 | 改后 |
|---|---|---|
| solutions/devbox-ssh/layered/config/layers.yaml:11 | `image: devbox` | `image: devbox-ssh` |
| 同上 :2-6 头注释 | 「GHCR devbox…v21 层 tag：v21-<hash>，滚动别名 :v21」 | 「devbox-ssh（方案名=镜像名，B-5）…层 tag devbox-ssh:app-<hash12>，滚动别名 devbox-ssh:app」+G-24 历史注记（v21 期曾沿用包名 devbox≠方案名） |
| solutions/devbox-ssh/README.md:22 | `…/devbox:v21 init` | `…/devbox-ssh:latest init` |
| solutions/devbox-ssh/README.md:32 | tag `devbox:v21-<hash>`，别名 `devbox:v21` | 内容 tag `devbox-ssh:app-<hash12>`，滚动别名 `devbox-ssh:app`（B-5 注记） |
| solutions/devbox-ssh/deploy/oneclick.sh:13 | IMAGE 默认 `…/devbox:v21` | IMAGE 默认 `…/devbox-ssh:latest`（与 compose 默认一致，消除 init 与运行镜像脱节） |
| solutions/devbox-ssh/docs/00-v21方案书.md:23 | `devbox:v21-<hash>` | `devbox-ssh:app-<hash12>`+滚动别名+B-5 注记；修订历史补 v1.1 行 |
| solutions/devbox-ssh/layered/config/registry.yaml:4-5 | image/full=`devbox` | `devbox-ssh`+文件头 v20 旧稿注记（无消费点，全文对齐归 GAP-05） |
| .github/workflows/devbox-ssh-build.yml:21 | `IMAGE: devbox-ssh`（已合规） | 无改动（核对确认） |

BASE_LAYER_TAG 冻结依赖 `ghcr.io/<owner>/devbox@sha256:0f460c97…cb5fa`（layers.yaml:18）按 docs/01 §13-K2 冻结层口径**不改**（v20 产物沿用）。

### 关键取证：引擎实际 tag 形态

`common/layered-image-build/scripts/lib.sh:203`：`layered_content_tag() { # <层> → IMAGE_FULL:<layer>-<hash12>（读 state） }` + build-layer.sh:105（内容标签就绪后才推滚动别名）。故统一后层 tag=**devbox-ssh:app-<hash12>**、滚动别名=**devbox-ssh:app**（段名=层名=tag 变体名=滚动别名，schema-layers.yaml v2）；layers.yaml/README 旧稿所称「v21-<hash>/:v21」系 v20 期表述，已随本任务一并更正为引擎实况。

### 断言结果

1. **A1 全仓 grep `devbox:v21`**：6 命中，全部为豁免类历史记录，域内活文件零残留——
   - 00-v21方案书.md:44（本任务新增修订历史行，记录改写本身）；
   - docs/过程记录.md:216,224（v21 期历史构建记录，不改写历史）；
   - docs/REQ-003-devbox-ssh-设计文档.md:132（设计文档现状取证段，域外白名单，转 lead 回填）；
   - docs/tasks/待确认清单-20261214.md:28（拍板记录）；
   - docs/GAP-REQ-003-devbox-ssh-差距与待办.md:24（GAP-04 取证行，状态回填归 lead）。
2. **A2 grep `name: devbox$` / `image: devbox$`**：2 命中且均非镜像名——config/config.example.yaml:7（identity.name 部署身份占位，非镜像名）、solutions/devbox-dsh/docker-compose.yml:17（compose 项目名，禁改域）。
3. **A3 layers.yaml v2 schema 校验：PASS**（python yaml：version=2 / solution=devbox-ssh / image=devbox-ssh / chain=[app] / app 层 dockerfile=Dockerfile.app、from_arg=BASE_LAYER_TAG、BASE_LAYER_TAG digest 前缀、copy_entries=[]）。
4. **A4 `bash -n` deploy/oneclick.sh：PASS**。
5. **A5 引擎 tag 形态取证**：lib.sh:203 + build-layer.sh:105（见上）。

### 遗留（本任务产生/核对发现）

- docs/REQ-003:132 现状段与 GAP-REQ-003 GAP-04 行状态回填：域外白名单，待 lead。
- 下游 wait-digest 名址同步（实施计划 §7.2 a-e：devbox-dsh/ts、docs/20/docs/01、mcp-gw registry、develop/devbox/local、旧名镜像清理提示）：域外，待 lead/对应链。
- 根 config/images-registry.yaml 已核对：devbox-ssh 条目（:102-126）与 devbox-ssh-kit 条目（:128-146）本就登记为 devbox-ssh，无需更正；devbox 历史缓存条目（:288-306）为冻结产物登记，属 §13-K2 域。
- 根 registry 注记「待迁 devbox-ssh:layer-app-<hash>」与引擎实况「app-<hash12>」存在措辞差，随 T-05/T-06 通道迁移任务收敛，本任务不代改。

## DOM-01 · T-18 域 A（G-01/G-02/G-03/G-24+GAP-03/04）

### G-01 tools/ 分区归位（2026-12-15）

- `git mv tools/ops/update-base-image.sh tools/build/`、`git mv tools/ops/deps-drift.sh tools/build/`（两脚本均为构建期：digest 跟进/版本漂移巡检，rename 保留历史）。ops/ 保留 env-check.sh（部署前 .env 预检=运维面）。runtime/（运行时 7 件）、v21/（镜像内工具五件）不动——v21/ 为镜像内路径契约（Dockerfile.app:24-26 软链、oneclick.sh:62/85、90-verify.sh:4-5、restore.sh:220-221,256,586、deploy-kit/installer/install.sh:76-87,139 硬引用），并入 runtime 属路径契约迁移，登记为新差距转 lead 排期。
- 断言 B1：tools/ 四分区 build/ops/runtime/v21 在位，build/=2 构建期脚本、ops/=env-check.sh。
- 断言 B2：`bash -n` build 两脚本+deploy/verify.sh 全 PASS。
- 断言 B4：旧路径 `tools/ops/update-base-image|tools/ops/deps-drift` 活文件（sh/yml/yaml/Dockerfile）引用=0（docs/ 历史表述豁免；docs/guides/development.md:22 v20 工具清单漂移归 GAP-14 遗留）。

### G-02 部署入口三处职责固定 + verify 映射

- 新增 `deploy/verify.sh` 宿主薄壳（→ `docker exec <CN> /usr/local/share/devbox/tools/v21/verify` 透传；CN 默认 devbox-ssh，DEVBOX_NAME 可覆写）。
- README 新增「部署入口与自检（docs/16 G-02）」节：oneclick=一键部署首选、deploy-kit=离线分发形态（生产不经 kit，docs/18 拍板）、deploy-up.sh=旧栈遗留（GAP-11，T-13 收敛）；自检映射三层（薄壳→镜像内唯一实现→tests/v21.bats 同口径）。
- 断言 B3：README 新节关键串 grep 命中（:30/:38/:40）；断言 B5：verify.sh 映射串静态断言（:5-6,:12-13）。

### G-03 / GAP-03 备案（B-4 拍板：维持现状）

- 独立总览文档**维持现状**（引用方案内 docs/00-v21方案书.md，不另建 01-方案总览）——无动作，本节即结论记录。GAP-04 执行结论见上文 IMG-01 节。

### DOM-01 断言汇总

分区断言（B1）/语法（B2）/README 固定（B3）/零旧引用（B4）/映射（B5）全 PASS；docs/16 §10 G 行回填与 GAP-REQ-003 状态回填为根 docs/ 域外白名单，转 lead。


## 部署文档五项修正（2026-12-15 拍板 B-5 附属）

1. **镜像名/引用**：oneclick.sh:13 IMAGE 默认 → devbox-ssh:latest（IMG-01 已做，与 compose:8 默认一致）；README.md:27 `docker exec devbox-v21` → `devbox-ssh`。
2. **容器名默认统一 devbox-ssh**：oneclick.sh:70（compose env 注入 DEVBOX_NAME 默认）与 :75（healthy 轮询 CN 默认）由 `devbox` 改 `devbox-ssh`；docker-compose.yml:11 hostname 默认 `devbox-v21` → `devbox-ssh`（:10 container_name 默认本已一致）。
3. **覆写脱节消除**：oneclick.sh:70 新增 `DEVBOX_IMAGE="$IMAGE"` 透传 compose——此前 init 用 `$IMAGE` 而 compose 用默认 latest，用户覆写 DEVBOX_IMAGE/IMAGE 时名址脱节；默认路径行为不变。
4. **路径/端口核对留痕**：镜像内 init/verify 路径 ↔ Dockerfile.app:24-26 软链一致；WEB_PORT 默认 8443 三处一致（oneclick.sh:14 / compose:21 / config.example.yaml:9）。
5. **豁免备案**：lib/backup-lib.sh:81 `user.name=devbox-v21` 为备份仓 git 提交身份（非容器/镜像名，语义保留）；tools/v21/init:87 `NAME:-devbox` 为 identity.name 宿主标识默认（与 config.example.yaml:7 成对一致，非容器名）；docs/过程记录.md:201 历史记录豁免；10-base.sh:9 裸跑兜底 `WEB_PORT:-8000` = GAP-13 既有项（改动牵动 smoke.bats 端口矩阵断言，本链不动）。

**断言**：C1 容器名 `devbox-v21` 活引用=0（豁免备案外）；C2 compose YAML 解析——hostname/container_name=`${DEVBOX_NAME:-devbox-ssh}`、image 默认 latest 与 oneclick 链一致；C3 `bash -n deploy/oneclick.sh` PASS；C4 README:27=`devbox-ssh`。

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | IMG-01 三件套：镜像名统一 devbox-ssh（7 文件改写点+G-24 注记）；断言 A1-A5 全绿；遗留转 lead 清单 |
| v1.1 | 2026-12-15 | DOM-01 三件套：G-01 tools/build 分区归位（2 脚本 rename）+G-02 deploy/verify.sh 薄壳+README 三入口固定+G-03/GAP-03 B-4 备案；断言 B1-B5 全 PASS |
| v1.2 | 2026-12-15 | 部署文档五项修正：容器名默认统一 devbox-ssh（oneclick :70/:75、compose:11）+README:27+DEVBOX_IMAGE 透传消脱节+路径/端口核对留痕+豁免备案；断言 C1-C4 全 PASS |
