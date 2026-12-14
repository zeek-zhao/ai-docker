# common/ —— 基础库索引与用法说明

| 条目 | 内容 |
|---|---|
| 文档性质 | 基础库索引（README，工程说明体） |
| 版本 | v1.0 |
| 日期 | 2026-12-14 |
| 依据 | 基于 2026-12-14 静态勘查（源码逐函数阅读 + 全仓 grep）；§5 目标目录结构为**目标态，待执行** |
| 正式规范 | 仓库级条款见 `docs/13-基础库共享.md`（本文档与其保持一致，冲突时以 docs/13 为准） |

---

## 1 定位与范围

1. `common/` 是本仓库 **solutions 公共脚本能力的唯一来源**：备份仓（GitHub）读写、配置统一读取、部署编排、探针自检等跨方案能力统一沉淀于此，各方案（magpie-gw / mcp-gw / devbox-ssh 等）按本文件约定的方式引用，**禁止在方案目录内复制实现**。
2. 本文件盘点 `common/` 现有两个库的全部函数接口（§2），给出全仓引用点清单（§4），并规划目标目录结构（§5，目标态，待执行）。
3. 本索引的函数契约提取自源码静态阅读，运行行为未逐一回归验证；以源码为最终事实源。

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
- 消费方（源码头注）：`tools/fetch-config.sh`、`tools/make-backup.sh`、`deploy-kit/installer/install.sh`。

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
| `solutions/devbox-ssh/lib/backup-lib.sh`（5495 B）+ `config-lib.sh`（10778 B） | **实质分叉**：`bk_download_file`/`bk_push_file` 重写为 git 链路（v21-M6，动因：213 出站代理对 api.github.com 写路径 404）；`GIT_PUSH_CRED` 凭证；失败落本地快照（详见 docs/13 附录 B） | `tools/v21/config-push:13-15`、`tools/v21/config-fetch:14-17`；devbox-ssh 补注第 5 条强制「备份仓操作一律经 lib/backup-lib.sh」 |

> 副本收敛属**待执行**事项，条目化见 §7 与 docs/13 §8。现状 `solutions/devbox-ssh/docs/00-v21方案书.md` D3（需求方 2026-12-13 拍板）为「复用 common 并内嵌为 lib/」，收敛方案不得违背该决策的镜像内可用性目标。

## 5 目标目录结构（目标态，待执行）

以下为规划目标，**当前均未实施**；迁移动作见 §7 与 docs/13 §8，全部标注「待执行」。

```
common/
├── README.md                    （本文档）
├── lib.sh                       （总入口：按需 source 全部子库；待执行）
├── backup/                      （备份仓域）
│   ├── backup-lib.sh            （bk_* 库，自现 common/backup-lib.sh 迁入；待执行）
│   ├── fetch/                   （拉取封装：快照定位 + 下载 + 校验后落位；待执行）
│   └── push/                    （推送封装：快照渲染 + 原子推送 + 回读比对；待执行）
├── config/                      （配置域）
│   ├── config-lib.sh            （cfg_* 库，自现 common/config-lib.sh 迁入；待执行）
│   ├── render/                  （渲染辅助：help 页等生成器归位；候选，待确认）
│   └── validate/                （配置校验器：自 magpie-gw/tools/validate-backup-config.sh 泛化下沉；待执行）
├── deploy/                      （部署域）
│   └── deploy-up 模板           （部署编排模板，自 magpie-gw/deploy/deploy-up.sh 提炼通用骨架；待执行）
└── verify/                      （自检域）
    ├── probe                    （探针器：http 探针含 expect_status/expect_contains + mcp op 探针；候选自 mcp-gw/tools/verify.py 泛化，待确认）
    └── expect_status 口径       （PASS/FAIL 计数、汇总退出码「任一 FAIL → 1」统一口径；候选自 devbox-ssh v21 verify 的 ck()，待确认）
```

规划原则：

1. **先收敛副本、后迁移目录**：`common/backup-lib.sh` → `common/backup/backup-lib.sh` 的移动必须与全部引用点候选链更新同一批完成，否则部署面（`COPY common/`、`/kit/common/`）断链。
2. **只下沉已复用 ≥2 方案的能力**：单方案专用逻辑（如 magpie-gw 的 v5 schema 渲染细节）留在方案内，common 只收通用骨架与契约。
3. 遵循仓库 v10 约束「仓库根不再有任何测试文件」：`common/` 自身不设 `tests/`，库级断言由消费方 `tests/` 承载（现状实例：`solutions/mcp-gw/tests/config-gov.bats:84` 直接 source 库测 `bk_pick_latest`）。

## 6 已知分叉与风险登记

| 项 | 现状 | 影响 | 处置 |
|---|---|---|---|
| devbox-ssh lib 分叉 | `bk_download_file`/`bk_push_file` 已 git 化（v21-M6），与 common 版 API 链路并存 | 同名函数返回语义漂移：common 版恒输出 commit sha；devbox 版可能输出 `local-snapshot` 字符串（凭证缺失/推送失败时） | 和解方案（上游参数化传输实现或保留双通道）**待确认**；和解前两版契约各自有效，跨方案复用须核对版本 |
| mcp-gw lib 副本 | 近似逐字节复制（token 默认路径差异） | 低（无语义分叉） | 待执行：删副本、引用点改候选链直连 common |
| 三级候选链膨胀 | 每个引用点各自维护 2-3 候选 | 路径漂移排查成本高 | 目标态 `common/lib.sh` 总入口收敛后统一为单一推荐写法 |
| `cfg_set` sed 降级 | 仅支持两级键 | 三级以上键写入静默受限（有 stderr 指引兜底） | 维持现状，契约表已注明；如需增强另行立任务 |

## 7 待执行计划（只列计划，本文档不执行任何迁移）

| # | 动作 | 涉及 | 阶段 |
|---|---|---|---|
| 1 | 删除 `solutions/mcp-gw/tools/lib/` 两份副本，其 4 个消费点改候选链直连 `common/` | mcp-gw | 基础库收敛专项，**待执行** |
| 2 | devbox-ssh `lib/` 分叉和解（确认 git 通道是否上游化为 common 可选实现），随后副本收敛 | devbox-ssh + common | 基础库收敛专项，**待执行**（和解方案待确认） |
| 3 | `v21/config-push`、`v21/config-fetch` 泛化为 `common/backup/` 下 fetch/push 封装 | devbox-ssh → common | 基础库收敛专项，**待执行** |
| 4 | `magpie-gw/tools/{fetch-config.sh,make-backup.sh}` 通用部分下沉 `common/backup/`；`validate-backup-config.sh` 下沉 `common/config/validate/` | magpie-gw → common | 基础库收敛专项，**待执行** |
| 5 | `common/lib.sh` 总入口与子目录化（backup/ config/ deploy/ verify/），同步更新全部引用点候选链与两处 deploy-kit Dockerfile | common 全量 | 基础库收敛专项，**待执行** |
| 6 | 探针器（expect_status 口径）是否泛化下沉 `common/verify/` | mcp-gw / devbox-ssh | **待确认**（需求方拍板后转待执行） |

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-14 | 首版（zeek.zhao）：backup-lib/config-lib 逐函数盘点（16 函数）、全仓引用点勘查（17 处）、目标目录结构（目标态，待执行）、副本分叉登记与收敛计划 |
