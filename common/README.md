# common/ —— 基础库（技术库）索引与用法说明

| 条目 | 内容 |
|---|---|
| 文档性质 | 技术库索引（README，工程说明体） |
| 版本 | v2.0 |
| 日期 | 2026-12-14 |
| 依据 | 基于 2026-12-14 静态勘查（源码逐函数阅读 + 全仓 grep；v2.0 补充五类素材勘查）；§5 目标目录结构与 §2.5 归拢总览为**目标态，待执行** |
| 正式规范 | 仓库级条款见 `docs/规范/13-基础库共享.md`（本文档与其保持一致，冲突时以 docs/规范/13 为准） |

---

## 1 定位与范围

1. `common/` 是本仓库 **solutions 公共技术能力（技术库）的唯一来源**：备份仓读写、配置统一读取、部署/kit 打包、TS 运维、CI 封装、探针自检等跨方案能力统一沉淀于此，各方案（magpie-gw / mcp-gw / devbox-ssh / devbox-gw 等）按本文件约定的方式引用，**禁止在方案目录内复制实现**。
2. v2.0 升版：基础库升格为「**基础库（技术库）解决方案**」，按**能力域**组织（backup / config / deploy / ts / ci / verify）；形态决策（维持 `common/` 原地升格 vs 迁 `solutions/tech-lib/`）由 docs/规范/13 §5 承载（推荐前者，待确认）。
3. 本文件盘点 `common/` 现有两个库的全部函数接口（§2），给出五类能力归拢总览（§2.5）、全仓引用点清单（§4），并规划目标目录结构（§5，目标态，待执行）。
4. 本索引的函数契约提取自源码静态阅读，运行行为未逐一回归验证；以源码为最终事实源。

## 2 现状盘点（逐函数接口，2026-12-14 勘查）

现状 `common/` 仅含两个库文件，合计 **16 个函数**：

| 文件 | 大小 | 定位 | 函数数 |
|---|---|---|---|
| `common/backup-lib.sh` | 4598 B（2026-12-13） | 备份仓公共函数库（2026-12-12 批示公共化） | 7 |
| `common/config-lib.sh` | 13967 B（2026-12-13） | 配置统一读取库（v20-P2 配置一份化） | 9 |

### 2.1 backup-lib.sh —— 备份仓（GitHub）读写库

文件级约定：

- 站点固定 `api.github.com`；token 四级解析（见 `bk_token_resolve`）。
- 加载即设置全局默认 `BK_TOKEN_FILE`（缺省为用户配置目录下 `magpie-gw/backup.token`，可用环境变量覆盖）。
- 自动加载同目录 `config-lib.sh`（`cfg_get` 供 yaml token 源；`type` 守卫，加载失败不致命）。
- 外部依赖：`curl`、`python3`（JSON 提取 / base64 解码）、`grep/sed/sort`；`bk_host_short` 另需 `docker`。
- 消费方（源码头注）：`tools/fetch-config.sh`、`tools/make-backup.sh`、套件安装器 `common/deploy/install.sh`（deploy-suite:kit 内为 /kit/common/backup-lib.sh）。

| 函数 | 签名 | 输出 / 返回 | 用途 |
|---|---|---|---|
| `bk_token_resolve` | 无参 | stdout=token（找不到输出空） | token 四级解析：`GH_TOKEN` → `GITHUB_TOKEN` → `cfg_get deploy.gh_token`（yaml 唯一来源）→ `deploy/gw-deploy.env` 的 `GH_TOKEN=` → `BK_TOKEN_FILE` 文件 |
| `bk_api` | `<GET\|PATCH\|POST> <api-path> [json-body]` | stdout=响应体；缺 token return 1；`curl -f` 失败非 0 | api.github.com REST 封装（Bearer 鉴权，带 body 时附 `Content-Type: application/json`） |
| `bk_list_dir` | `<repo> <branch> <dir-in-repo>` | stdout=contents JSON | 列备份仓目录（contents API） |
| `bk_pick_latest` | `<json> <prefix> <suffix>` | stdout=文件名（可能为空） | 从 contents JSON 按文件名排序取最大（前缀 + 后缀过滤） |
| `bk_download_file` | `<repo> <branch> <path-in-repo> <outfile>` | 落盘 `outfile`（`.tmp` + `mv` 原子替换）；API 失败非 0 | contents API 下载单文件（base64 → utf-8 解码） |
| `bk_push_file` | `<repo> <branch> <path-in-repo> <localfile> <message>` | stdout=commit sha | blob → tree → commit → ref 四步**原子推送**（只动目标单文件，不动仓内其他文件） |
| `bk_host_short` | 无参 | stdout=主机短名 | 主机短名三级探测：`HOST_SHORT_NAME` env → kit 镜像 + `--uts host` 探测（镜像默认 `ghcr.io` 私有命名空间下 `magpie-gw-deploy-kit:latest`，`BK_KIT_IMAGE` 可覆盖；精确默认值以源码为准）→ 本机 `hostname -s` |

### 2.2 config-lib.sh —— 配置统一读取库

文件级约定：

- 唯一配置源 `deploy/config.yaml`（软链入口）；物理文件两份：`deploy/remote-config.yaml`（备份仓快照落位）、`deploy/local-config.yaml`（install 交互生成），同 schema。
- schema：`meta(host/generated/generator/lan_ip/web_port)`、`access`、`services`、`ports`、`credentials`、`tailscale(node_name/ts_ipv4)`、`deploy(authkey/ts_api_key/http_proxy/https_proxy/images.*/magpie.*)`。
- 主路径全 bash/awk 实现，零外部依赖（PyYAML 非必需；`cfg_set`/`cfg_migrate_legacy` 的 PyYAML 路径缺失时自动降级）。

| 函数 | 签名 | 输出 / 返回 | 用途 |
|---|---|---|---|
| `cfg_dir` | 无参 | stdout=配置目录 | 配置目录定位：`MAGPIE_GW_WORK` → `MAGPIE_GW_LOCALDIR`（容器内 kit 兼容）→ 按本库自身位置推导（部署目录形态双条件判定 / 仓内形态 `../solutions/magpie-gw/deploy`），**不依赖调用方 cwd** |
| `cfg_resolve` | 无参 | stdout=配置文件路径；无可读文件 return 1 | 按优先级解析实际可读配置：`config.yaml` → `local-config.yaml` → `remote-config.yaml` |
| `cfg_link` | `<remote\|local>` | 0=成功；参数/文件缺失 return 1 | 建软链 `config.yaml → <x>-config.yaml`（`ln -sfn`） |
| `_cfg_lookup` | `<file> <dot.path>` | stdout=值（内部实现，勿直接调用） | awk 缩进解析任意层级键（剥注释/引号，列表项跳过） |
| `cfg_get` | `<dot.path> ['<fallback.path>' ...]` | stdout=首个非空值；全空 return 1 | 多路径依次尝试读键（键迁移兼容） |
| `cfg_set` | `<dot.path> <value>` | 0=成功；1=失败（stderr 给手工指引） | 就地写值：python3+PyYAML 优先；降级 sed 仅支持两级键；仍失败则打印手工修改指引 |
| `cfg_migrate_legacy` | 无参 | 0=已存在/已迁移；1=无旧态 | 旧部署清单（gw-state 形态）探测（排除法 + `meta:`/`gateway_key` 内容嗅探）→ 键迁移生成 `config.yaml`（PyYAML 路径 + awk 零依赖路径双实现） |
| `detect_host_work` | 无参 | stdout=宿主绝对路径；失败 return 1 | 宿主 WORK 三级探测：`MAGPIE_HOST_WORK`（调用方自查 env）→ docker.sock 按 ancestor 反查本容器 `/work` 挂载源 → `mountinfo` root 字段兜底 |
| `kit_autowire` | 无参 | 恒 0（幂等；日志走 stderr，不污染 stdout 断言） | kit 容器裸跑自适配（五入口头部统一调用）：`/work/config.yaml` 存在时自动设 `MAGPIE_GW_WORK`/`MAGPIE_GEN_DIR`/宿主 `UID/GID`/`MAGPIE_HOST_WORK`；已设 env 不覆盖 |

### 2.3 封装脚本契约（候选下沉件，现状在方案内）

| 脚本 | 现位置 | 契约要点 |
|---|---|---|
| `config-push` | `solutions/devbox-ssh/tools/v21/config-push` | `[-r repo] [-b branch] [-p path] [-f local] [-m message]`；推送后回读 sha256 双向比对，不一致 exit 4 |
| `config-fetch` | `solutions/devbox-ssh/tools/v21/config-fetch` | `[-r repo] [-b branch] [-p path] [-o out]`；退出码 0=成功/1=参数缺失/2=网络 API/3=schema 校验；yq 轻校验；`chmod 600` |
| `validate-backup-config.sh` | `solutions/magpie-gw/tools/validate-backup-config.sh` | `<备份yaml>` 校验，FAIL exit 1；**自带第二套 `cfg_get`（待收敛重复实现）** |
| `verify.py` | `solutions/mcp-gw/tools/verify.py` | http + mcp 双探针；`--probe-file` 单探针模式 |
| `verify` | `solutions/devbox-ssh/tools/v21/verify` | 分服务 `ck()` PASS/FAIL 计数；all 汇总「任一 FAIL → 1」 |

### 2.4 TS 现状素材（v2.0 新增盘点；未实现于 common）

| 素材 | 现位置 | 要点 |
|---|---|---|
| 节点生命周期 | `solutions/magpie-gw/tools/tailscale/scripts/{lib,create-node,find-device,up,down,remove-node}.sh` | `ts_api`（Basic auth）；`create-node` 本机 TS IP 识别（Self.ID 踩坑）、名漂移 rename 前置、精确 FQDN 前缀清理、`set --hostname` 改名 |
| 孤儿清理/状态提取 | `solutions/devbox-gw/tools/runtime/{ts-cleanup.sh,ts-extract-hosts.sh}`（后者 2026-12-14 TS-3 已薄壳化，转发 `common/ts/extract-hosts.sh`） | 四条孤儿判定（Bearer auth 双口径、`TS_API_BASE` 可覆盖、无 key 挂起防 Restarting 循环）；jq 状态提取（本体已下沉 `common/ts/extract-hosts.sh`，git mv 保留历史） |

TS 域契约草案（`ts_api_call`/`ts_find_device`/`ts_judge_orphan`/`ts_extract_hosts`/节点生命周期）见 docs/规范/13 §8.4；下沉边界（哪些下沉 common、哪些留方案薄适配）见 docs/规范/13 §7.4（门槛例外**待确认**）。

### 2.5 五类能力归拢总览（v2.0 新增；全部为设计态，整合动作**待执行**）

| 能力域 | 整合素材（用户点名） | 现状落点 | 归拢目标 | 归拢清单 | 状态 |
|---|---|---|---|---|---|
| backup（备份仓维护） | ①README 仓库备份 | `common/backup-lib.sh` + devbox-ssh `tools/v21/config-{push,fetch}` + magpie-gw `tools/{fetch-config,make-backup}.sh`；README/docs 快照无实现 | `common/backup/`：bk_* 库迁入 + fetch/push 封装泛化 + 仓库文档快照（候选） | BK-1～BK-5（5 条；BK-5 待确认） | 待执行 |
| deploy（部署/kit 打包） | ②kit 打包相关功能 | 两方案 `deploy-kit/Dockerfile`、installer、devbox-ssh-build.yml kit 段、magpie-gw `deploy/deploy-up.sh` | `common/deploy/`：kit 基座模板 + 冒烟断言 + installer 公共函数 + deploy-up 模板 | KIT-1～KIT-4（4 条） | 待执行（KIT-2 已落地 2026-12-14：`common/deploy/smoke.sh`＋`devbox-ssh-build.yml` 冒烟段单一调用行；KIT-1/3/4 待批次二） |
| config（配置/打包配套） | ③打包配套内容（渲染器/校验器/凭证注入） | cfg_* 9 函数（复核无增删）+ 三套渲染器 + 三套校验器 + 三处凭证通道 | `common/config/`：validate 下沉消重 + 方言登记 + 凭证通道约定（清单模式评审候选） | CFG-1～CFG-4（4 条；CFG-3 待确认） | 待执行（CFG-2 已落地 2026-12-14：登记件 `common/docs/config-dialect.md`；CFG-4 已落地 2026-12-14：`common/config/credentials.sh`；CFG-1 待批次二、CFG-3 待确认） |
| ts（TS 运维） | ④TS 相关脚本 | magpie-gw `tools/tailscale/` + devbox-gw `tools/runtime/`；devbox-ssh v21 纯化无 TS 运行时 | `common/ts/`：API 封装合并 + 设备判定 + 状态提取 + 生命周期；方案留薄适配（deploy-up TS 段、--loop 常驻策略） | TS-1～TS-4（4 条，门槛例外待确认）+ TS-5 边界结论 | 待确认（确认后待执行） |
| ci（流水线封装） | ⑤GitHub 流水线封装 | 8 工作流公共步骤：ghcr 登录两口径、tag 计算 4 种、bats 安装 2 种、wait-digest 3 处、artifact 3 对、GC 3 处、bash -n 5 处、compose config 4 处、失败日志 1 处 | `.github/actions/`（ghcr-login/setup-bats/script-lint）+ `common/ci/`（compute-tag/wait-image/GC 收敛） | CI-1～CI-6（6 条；CI-5 取向、CI-6 立项待确认） | 待执行 |

合计归拢清单 **23 条**（五类）＋ 副本收敛 2 条 ＋ 目录化收尾/升格件若干；逐条动作、来源落点与状态见 `docs/规范/13-基础库共享.md` §7/§10。

## 3 引用方式约定

### 3.1 四种引用形态（现状事实）

| 形态 | 典型写法（摘自现有引用点） | 适用场景 |
|---|---|---|
| 仓内直连 | `source "$SCRIPT_DIR/../../../common/backup-lib.sh"` | 方案 `tools/` 内脚本（方案目录相对仓根三层） |
| 部署工作区 | `source "$(pwd)/common/config-lib.sh"` | kit 将 `common/`、`deploy/`、`tools/` 复制到部署根后的宿主形态 |
| kit 镜像内 | `source /kit/common/config-lib.sh` | deploy-kit 镜像（Dockerfile `COPY common/ /kit/common/`，构建上下文=仓库根） |
| 方案内嵌 | `source "$(方案根)/lib/backup-lib.sh"` | devbox-ssh v21（镜像内消费，`lib/` 为内嵌副本；见 §6） |

### 3.2 标准候选链范式（推荐沿用）

现有引用点统一采用「候选链 + 守卫」范式，新引用点必须沿用（禁止只写单一硬编码路径）：

```bash
for _c in "$SCRIPT_DIR/../common/backup-lib.sh" \
          "$SCRIPT_DIR/../../../common/backup-lib.sh" \
          /kit/common/backup-lib.sh; do
  [ -f "$_c" ] && source "$_c" && break
done
```

关键约束：

1. `deploy-up.sh` 类部署入口在候选链全部落空时必须 `[FATAL]` 报错并退出（现状即如此，`deploy-up.sh:32`）。
2. `backup-lib.sh` 依赖同目录 `config-lib.sh`（自动加载 + `type` 守卫），两库必须**同目录部署**，不得拆开复制。
3. `config-lib.sh` 的 `cfg_dir` 自按库位置推导路径、不依赖 cwd，调用方无需先 `cd`；但候选链命中哪个副本，`cfg_dir` 就以哪个副本为锚——同机混用多副本会读到不同目录（现状单方案内自洽，收敛后消除）。

### 3.3 REPO_ROOT 定位（可选）

脚本若能确定仓库根（如 git 顶层或固定层级推导），可改用 `source "$REPO_ROOT/common/backup-lib.sh"`，可读性优于多层相对路径；现状仓库内尚无该形态（候选链以相对路径 + `/kit/common/` 为主）。是否统一切换为 REPO_ROOT 定位**待确认**，切换前候选链范式仍是唯一合规写法。

## 4 全仓引用点清单（2026-12-14 grep 勘查）

### 4.1 直连 `common/` 的 source 点（8 处）

| # | 位置 | 库 | 形态 |
|---|---|---|---|
| 1 | `solutions/magpie-gw/deploy/deploy-up.sh:29-32` | config-lib | 候选链（3 候选）+ FATAL 守卫 |
| 2 | `solutions/magpie-gw/tools/gen-help.sh:19` | config-lib | 候选链（3 候选） |
| 3 | `solutions/magpie-gw/tools/verify-gw.sh:17-19` | config-lib | 三级回退（末级 `/kit/common/`） |
| 4 | `solutions/magpie-gw/tools/redeploy-gw.sh:108-110` | config-lib | 三级回退（末级 `/kit/common/`） |
| 5 | `solutions/magpie-gw/tools/quality-check.sh:11` | config-lib | 候选循环取首个存在者 |
| 6 | `solutions/magpie-gw/tools/fetch-config.sh:17` | backup-lib | 候选链（3 候选） |
| 7 | `solutions/magpie-gw/tools/make-backup.sh:45` | backup-lib | 候选链（3 候选） |
| 8 | `solutions/magpie-gw/deploy-kit/installer/install.sh:66` | config-lib | 候选链（2 候选） |

### 4.2 部署面镜像化消费（3 处）

| # | 位置 | 说明 |
|---|---|---|
| 9 | `solutions/magpie-gw/deploy-kit/Dockerfile:25` | `COPY common/ /kit/common/` |
| 10 | `solutions/devbox-ssh/deploy-kit/Dockerfile:28` | `COPY common/ /kit/common/`（构建上下文=仓库根） |
| 11 | `.github/workflows/devbox-ssh-build.yml:104` | 「构建 deploy-kit（上下文=仓库根，COPY common/）」 |

### 4.3 方案内副本及其消费方（2 份副本，6 个消费点）

| 副本 | 与 common 版差异 | 消费方 |
|---|---|---|
| `solutions/mcp-gw/tools/lib/backup-lib.sh`（4592 B）+ `config-lib.sh`（10778 B） | 仅 `BK_TOKEN_FILE` 默认路径改为该方案名（6 B 级差异） | `tools/fetch-config.sh:12`、`tools/make-backup.sh:11`、`tools/fetch-legacy.sh:12`、`tests/config-gov.bats:84` |
| `solutions/devbox-ssh/lib/backup-lib.sh`（5495 B）+ `config-lib.sh`（10778 B） | **实质分叉**：`bk_download_file`/`bk_push_file` 重写为 git 链路（v21-M6，动因：213 出站代理对 api.github.com 写路径 404）；`GIT_PUSH_CRED` 凭证；失败落本地快照（详见 docs/规范/13 附录 B）；副本 `config-lib.sh` 另含 tailscale 凭证段渲染方言 | `tools/v21/config-push:13-15`、`tools/v21/config-fetch:14-17`；devbox-ssh 补注第 5 条强制「备份仓操作一律经 lib/backup-lib.sh」 |

> 副本收敛属**待执行**事项，条目化见 §7 与 docs/规范/13 §10。现状 `docs/方案/devbox-ssh-01-方案.md（附录D）` D3（需求方 2026-12-13 拍板）为「复用 common 并内嵌为 lib/」，收敛方案不得违背该决策的镜像内可用性目标。

## 5 目标目录结构（目标态，待执行）

以下为规划目标；**批次一（2026-12-14，T-11）已落地部分件（见行内「已落地」注记）**，目录化整理与引用方切换仍待批次二/三，其余标注「待执行」。

```
common/
├── README.md                    （本文档）
├── AGENTS.md                    （案 A 升格件：共享库类裁剪口径补注；待执行）
├── docs/                        （案 A 升格件：方案书指针，docs/规范/13 为权威；形态待确认。**实体目录已建 2026-12-14**：CFG-2 方言登记件 `config-dialect.md`）
├── tests/                       （案 A 升格件：run-tests.sh 最小入口=静态检查+契约 mock 冒烟；待执行，修订 v1.0「不设 tests/」口径）
├── lib.sh                       （总入口：按需 source 全部子库；待执行）
├── backup/                      （备份仓维护域）
│   ├── backup-lib.sh            （bk_* 库，自现 common/backup-lib.sh 迁入；待执行）
│   ├── fetch/                   （拉取封装：快照定位 + 下载 + 校验后落位；待执行）
│   ├── push/                    （推送封装：快照渲染 + 原子推送 + 回读比对；待执行）
│   └── push-repo-docs           （仓库 README/docs 快照候选；待确认）
├── config/                      （配置域）
│   ├── config-lib.sh            （cfg_* 库，自现 common/config-lib.sh 迁入；待执行）
│   ├── credentials.sh           （凭证注入通道约定：env → token 文件 → 渲染产物；**已落地 2026-12-14**，CFG-4）
│   ├── render/                  （渲染辅助：help 页等生成器归位；候选，待确认）
│   └── validate/                （配置校验器：自 magpie-gw/tools/validate-backup-config.sh 泛化下沉；待执行）
├── deploy/                      （部署/kit 打包域）
│   ├── kit/Dockerfile.template  （kit 基座模板；待执行）
│   ├── kit/smoke.sh             （kit 冒烟断言；**已落地 2026-12-14 为 `common/deploy/smoke.sh`**〔落位以任务书/docs/13.3 §8 为准，kit 域归位待批次三〕）
│   ├── kit/install-common.sh    （installer 公共函数；待执行）
│   └── deploy-up.template.sh    （部署编排模板；待执行）
├── ts/                          （TS 运维域）
│   ├── ts-api.sh                （Admin API 封装合并：Basic/Bearer 参数化；待确认后待执行）
│   ├── ts-device.sh             （设备查询/孤儿判定；待确认后待执行）
│   ├── ts-extract.sh            （状态提取纯函数；**已落地 2026-12-14 为 `common/ts/extract-hosts.sh`**〔TS-3 git mv，命名以任务书/docs/13.4 §8 为准；方案内留薄壳〕）
│   └── ts-node                  （节点生命周期 create|up|down|remove；待确认后待执行）
├── ci/                          （CI 封装域）
│   ├── compute-tag.sh           （四种 tag 口径参数化；待执行）
│   ├── wait-image.sh            （wait-digest 薄壳；待执行）
│   └── gc-tags.sh               （tag GC 收敛件；待执行，二选一取向待确认）
└── verify/                      （自检域）
    ├── probe                    （探针器：http 探针含 expect_status/expect_contains + mcp op 探针；候选自 mcp-gw/tools/verify.py 泛化，待确认）
    └── expect_status 口径       （PASS/FAIL 计数、汇总退出码「任一 FAIL → 1」统一口径；候选自 devbox-ssh v21 verify 的 ck()，待确认）
```

规划原则：

1. **先收敛副本、后迁移目录**：`common/backup-lib.sh` → `common/backup/backup-lib.sh` 的移动必须与全部引用点候选链更新同一批完成，否则部署面（`COPY common/`、`/kit/common/`）断链。
2. **只下沉已复用 ≥2 方案的能力**：单方案专用逻辑（如 magpie-gw 的 v5 schema 渲染细节）留在方案内，common 只收通用骨架与契约；门槛例外（TS 域防再分裂预整合）须声明并经需求方确认（docs/规范/13 §4.7）。
3. **方案侧只做薄适配层**：通用逻辑在技术库，方案脚本退化为「参数注入 + 调用」（迁移窗口内旧脚本保留并标过渡）。
4. `common/tests/` 为案 A 升格件（最小入口，静态检查 + 契约 mock 冒烟），修订 v1.0「不设 tests/」口径；真实链路冒烟仍由消费方 `tests/` 承载（`solutions/mcp-gw/tests/config-gov.bats:84` 范式不变）。

## 6 已知分叉与风险登记

| 项 | 现状 | 影响 | 处置 |
|---|---|---|---|
| devbox-ssh lib 分叉 | `bk_download_file`/`bk_push_file` 已 git 化（v21-M6），与 common 版 API 链路并存；副本 config-lib 另含 TS 凭证段渲染方言（**登记件已建 2026-12-14：`common/docs/config-dialect.md`**，CFG-2；含键迁移映射与三点独有分叉 diff） | 同名函数返回语义漂移：common 版恒输出 commit sha；devbox 版可能输出 `local-snapshot` 字符串（凭证缺失/推送失败时） | 和解方案（上游参数化传输实现或保留双通道）**待确认**（2026-12-14 批次一按保守默认维持分叉不动）；和解前两版契约各自有效，跨方案复用须核对版本 |
| mcp-gw lib 副本 | 近似逐字节复制（token 默认路径差异） | 低（无语义分叉） | 待执行：删副本、引用点改候选链直连 common |
| TS Admin API 双口径 | magpie 版 Basic auth vs devbox-gw 版 Bearer auth + `TS_API_BASE` 覆盖 | 同一 API 两套实现并存，判定规则漂移风险 | TS-1 合并下沉（门槛例外待确认） |
| CI 凭证口径混用 | ghcr 登录两种口径并存（actor+GITHUB_TOKEN vs owner+PAT，403 教训注释） | 新工作流易复错口径 | CI-1 composite action 统一（待执行） |
| 三级候选链膨胀 | 每个引用点各自维护 2-3 候选 | 路径漂移排查成本高 | 目标态 `common/lib.sh` 总入口收敛后统一为单一推荐写法 |
| `cfg_set` sed 降级 | 仅支持两级键 | 三级以上键写入静默受限（有 stderr 指引兜底） | 维持现状，契约表已注明；如需增强另行立任务 |

## 7 待执行计划（只列计划，本文档不执行任何迁移）

| # | 动作 | 涉及 | 阶段 |
|---|---|---|---|
| 1 | 删除 `solutions/mcp-gw/tools/lib/` 两份副本，其 4 个消费点改候选链直连 `common/` | mcp-gw | 基础库收敛专项，**待执行** |
| 2 | devbox-ssh `lib/` 分叉和解（确认 git 通道是否上游化为 common 可选实现），随后副本收敛；随批清理 `entrypoint.sh:52` 陈旧 tailscale 注释 | devbox-ssh + common | 基础库收敛专项，**待执行**（和解方案待确认） |
| 3 | 五类归拢清单 BK-1～BK-5 / KIT-1～KIT-4 / CFG-1～CFG-4 / TS-1～TS-4 / CI-1～CI-6 按批次一→二→三执行 | 全部涉及方案 → common | 技术库归拢专项，**待执行**（批次一 CFG-2/CFG-4/KIT-2/TS-3/CI-2/CI-3 已落地 2026-12-14，见 §2.4/§2.5/§5 注记与 docs/规范/13 §9；部分条目待确认，清单见 docs/规范/13 §7） |
| 4 | 案 A 升格件：`common/tests/run-tests.sh` + `common/AGENTS.md` 裁剪声明 + 本 README 总览生效确认 + 根 AGENTS §2.1 补记 `.github/actions/`（后者待确认） | common | 技术库归拢专项批次三，**待执行** |
| 5 | `common/lib.sh` 总入口与子目录化，同步更新全部引用点候选链与两处 deploy-kit Dockerfile | common 全量 | 技术库归拢专项批次三，**待执行** |
| 6 | 探针器（expect_status 口径）是否泛化下沉 `common/verify/`；`common/docs/` 实体建目录与否 | mcp-gw / devbox-ssh / common | **待确认**（需求方拍板后转待执行） |

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-14 | 首版（zeek.zhao）：backup-lib/config-lib 逐函数盘点（16 函数）、全仓引用点勘查（17 处）、目标目录结构（目标态，待执行）、副本分叉登记与收敛计划 |
| v1.1 | 2026-12-14 | 批次一落地同步（T-11）：§2.4 TS 素材行（extract-hosts 下沉＋薄壳）、§2.5 deploy/config 行状态注记（KIT-2/CFG-2/CFG-4 已落地）、§5 目录树批次一注记（docs/ 实体建目录、credentials.sh、smoke.sh、extract-hosts.sh）、§6 分叉行补登记件与保守默认注记、§7 #3 注记；目录化整理与引用方切换仍待批次二/三 | zeek.zhao（AI 代编） |
| v2.0 | 2026-12-14 | 升版「基础库（技术库）」（zeek.zhao）：新增 §2.5 五类能力归拢总览（backup/deploy/config/ts/ci 五域、归拢清单 23 条）；§2.3 封装脚本契约、§2.4 TS 现状素材盘点；§5 目标目录树扩充（ts/、ci/、tests/、AGENTS、docs、credentials.sh、kit/ 模板件）；§6 风险登记增 TS 双口径与 CI 凭证口径两行；§7 计划对接 docs/规范/13 §7/§10 三批次；接口表（§2.1/§2.2）不变；结构改为正文＋末章《工程遗留问题》 |

## 工程遗留问题（最后一章）

以下问题在 v2.0 改版后仍然开放；解决前相关动作不得声称完成（与 docs/规范/13 §13 同源，此处只列与本索引直接相关项）。

| # | 问题 | 关联 |
|---|---|---|
| 1 | devbox-ssh `lib/` 分叉和解方向未拍板 | §4.3、§6、docs/规范/13 附录 B |
| 2 | 形态决策（案 A：common/ 原地升格）待需求方最终确认 | §1-2、§5 升格件、docs/规范/13 §5 |
| 3 | BK-5 仓库文档快照（README 备份）立项与否未拍板 | §2.5、§5 目录树 |
| 4 | TS 域下沉门槛例外（单方案使用）未拍板 | §2.4、§2.5、docs/规范/13 §7.4 |
| 5 | CFG-3 渲染清单模式统一评审未排期；`common/docs/` 实体建目录与否未定 | §5、§7-6 |
| 6 | CI-5 GC 收敛二选一、CI-6 失败日志模板化、根 AGENTS §2.1 补记 `.github/actions/` 未拍板 | §2.5、§7-4 |
| 7 | 探针器下沉 `common/verify/` 未拍板（v1.0 遗留延续） | §5、§7-6 |
| 8 | `.github/workflows/mirror-sync.yml` 未逐行勘查；docs/规范/01、docs/规范/10 被引条目号未核对 | docs/规范/13 §13 #13/#14 |
