# 03 · devbox-dsh 验证记录
> v23 整理注记（2026-12-15）：本件自顶层 docs/ 迁入 docs/方案/（原名保留，git mv 保历史）。

> **v22 上收注记（2026-12-15）**：本文件自 solutions/devbox-dsh/docs/03-验证记录.md 整体上收。内容未改写；文内相对路径引用待阶段二修订。

> v1.1 · 2026-12-15 · 记录人：AI 落地工程师（zeek.zhao）
> 原则（AGENTS.md §3.5）：仅记录已发生事实；未执行的写「待执行」并标注所属阶段。

## 1 验证矩阵

| # | 验证项 | 方法 | 结论 |
|---|---|---|---|
| V1 | 容器 bats 全套（默认矩阵 9 文件） | `bash tests/run-tests.sh <容器名>` | 待执行（需运行中 devbox-dsh 容器；勘查时点 213 宿主仅 devbox-ssh 在跑且 unhealthy；历史清点见 `tests/MATRIX.md`：迁移前 13 文件/147 用例） |
| V2 | 本地构建 | `bash scripts/build.sh` | 待执行（CI 域） |
| V3 | 镜像 verify 门禁 | `bash layered/verify.sh dsh <tag>` | 待执行（依赖 V2 产物） |
| V4 | CI 构建+verify | `.github/workflows/devbox-dsh-build.yml` | 待执行（分支合并后触发） |
| V5 | 配置契约核查（零真实凭证） | 定向扫描 config/（token/secret/password/apikey/bearer/sk-/ghp_/github_pat） | **PASS**（2026-12-15，仅命中 maxTokens 类配置项与 config/README.md 自述行；cordis.patch.yml 密钥走 `apiKeyEnv` 环境变量间接引用；详见 `config/README.md` §3） |
| V6 | 文档族最小集 | docs/方案/ devbox-dsh 01/03/04 三件建立 | **PASS**（2026-12-15，本件与另两件，docs/规范/16 §10 G-04） |

## 2 遗留

- V1～V4 属镜像构建/容器运行域，本链（feat/plan-side DOM-02，文档族落地批）不触发；
  回填处以 §1 表行占位。
- devbox-ssh 容器 unhealthy 现象（勘查 2026-12-15 02:04）与 V1 无直接依赖，未勘查原因，
  登记备查。

## 3 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | 首版：V5/V6 已执行结论 + V1～V4 待执行占位（标注所属阶段） |
| v1.1 | 2026-12-15 | v23 整理：自顶层 docs/ 迁入 docs/方案/（原名保留），文首加迁移注记 |
