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

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | IMG-01 三件套：镜像名统一 devbox-ssh（7 文件改写点+G-24 注记）；断言 A1-A5 全绿；遗留转 lead 清单 |
