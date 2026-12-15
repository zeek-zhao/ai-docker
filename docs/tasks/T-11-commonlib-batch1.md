# T-11 · 五库下沉批次一：库内新增件（不动引用方）

> 注记：devbox-ts 已更名 devbox-gw（2026-12-15）；本件为历史记录，正文保持原状。

| 字段 | 内容 |
|---|---|
| 目标 | 按 docs/13 §9 批次一完成可先行新增的库件与文档动作：CFG-2 方言登记、CFG-4 credentials.sh、KIT-2 smoke.sh、TS-3 extract-hosts 下沉、CI-2 setup-bats 与 CI-3 script-lint composite；全部新件先行落位，引用方切换不在本任务 |
| 来源 | `docs/13-基础库共享.md` §9 批次一总览；`docs/13.2-配置渲染与校验库.md` CFG-2/CFG-4；`docs/13.3-kit打包库.md` KIT-2；`docs/13.4-TS运维脚本库.md` TS-3；`docs/13.5-CI流水线封装库.md` CI-2/CI-3 |
| 前置依赖 | 无（批次一为全五库计划第一步）；`.github/actions/` 落点挂根 `AGENTS.md` §2.1 补记（外部待确认），未拍板前 composite 先按 docs/13.5 §5.1 计划落点建 |
| 并发组 | Batch 1（与 T-01/T-07/T-15/T-16/T-20 可并发） |
| 建议执行方式 | 子代理并发可（五件互不依赖，可按库分派） |
| 涉及文件范围 | `solutions/devbox/common/`（新增 `config/credentials.sh`、`deploy/smoke.sh`、`ts/extract-hosts.sh`）、`solutions/devbox/common/docs/`（CFG-2 方言登记）、`.github/actions/setup-bats/`、`.github/actions/script-lint/`（新建）、`.github/workflows/devbox-ssh-build.yml`（仅冒烟段替换为调用行，KIT-2 同窗口）、`solutions/devbox-ts/tools/runtime/ts-extract-hosts.sh`（薄壳化）、`docs/13.2/13.3/13.4/13.5`（状态回填） |
| 状态 | pending（未开始） |

## 任务内容（全部待执行）

1. CFG-2：TS 凭证段方言登记写入 `common/docs/`（配置键名差异表），文档动作。
2. CFG-4：新建 `common/config/credentials.sh`，凭证三级通道（宿主 env / kit env 注入 / manual 交互）函数化，通道选择逻辑与 docs/13.2 §6 契约一致；日志/报错不得回显任何明文凭证。
3. KIT-2：新建 `common/deploy/smoke.sh` 冒烟脚本；`devbox-ssh-build.yml` 冒烟段替换为单一调用行（同窗口完成，避免两套并存）。
4. TS-3：`ts-extract-hosts.sh` 下沉为 `common/ts/extract-hosts.sh`；devbox-ts 原脚本改薄壳调用（转发参数、透传退出码）。
5. CI-2：新建 `.github/actions/setup-bats`（固定 bats 1.11.0，强制经各方案 `tests/run-tests.sh` 入口，禁直调 bats）；CI-3：新建 `.github/actions/script-lint`（`bash -n` 全量 + compose `config -q` 校验）。
6. 各新件 `bash -n` 自检 + docs/13.x 对应条目状态回填（批次一完成项标注日期）。

## 验收标准

- [ ] 五件新文件在位且与对应子文档 §6 契约一致（函数名/参数/退出码逐项对照）。
- [ ] `bash -n` 对全部新件通过；compose config 校验通过。
- [ ] `devbox-ssh-build.yml` 冒烟段为单一调用行，且该工作流一次成功运行留痕。
- [ ] devbox-ts 薄壳转发等价（同参数行为一致，回归记录在案）。
- [ ] docs/13.x 各批次一条目状态回填完成。
