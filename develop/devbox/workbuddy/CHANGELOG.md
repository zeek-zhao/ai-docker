# 变更记录 · deploy/workbuddy

> 分支：`deploy/workbuddy`（基于 `ai-devbox`）
> 规则：**每次变动都先写进本文件，再提交**。条目按时间倒序，最新在最上。
> 关联方案见 `README.md` 与 `docs/` 下 4 份现行文档；文中出现的旧 `docs/xxx` 路径为历史记录，文件已移除（历史设计见 Git 提交 `8c86c1f` 之前的 `docs/archive/`）。

---

## 2026-12-06（六）· v9 迭代：三入口鉴权对齐 + 三类挂载 + 文件共享聚合

> 基线 `6c1158b`（main）。按《ai-docker v9 复核-三入口登录与三类挂载-20261206》执行；口径 Q1~Q6 需求方拍板"按推荐"。

- **M1/O2 双链路挂载收敛**：`start-devbox.sh` 补 `WB_WORKSPACE_DIR→/workspace:rw` 与 `WB_HOST_BROWSE_DIR→/home/dev/workbuddy:ro`（变量显式、空值不生成挂载行、禁止 /），与 compose 叠加文件（`compose.workbuddy.yml`/`compose.workspace.yml`）同源同名，消除"compose 挂了、docker run 没挂"漂移。
- **M3 挂载点属主**：`10-base.sh` 预建 `/workspace`、`/home/dev/workbuddy` 挂载点；`mountpoint -q` 已挂载则跳过属主调整，仅对挂载点本身非递归 chown，递归 chown 仍排除挂载点。
- **M2/M4 聚合视图**：`30-filebrowser.sh` 数据视图改单实例聚合根（`FILEBROWSER_ROOT` 可配，默认 `/home/dev/files`）：`data/`(rw)、`workspace/`(rw)、`workbuddy/`(ro) 以 **bind mount** 落位（线上实测 filebrowser 对逃逸软链一律 403，软链聚合不可行；bind 失败回落软链占位并告警）；宿主目录 remount ro,bind 第二道保险；HomePage 卡片描述标注权限。
- **P3 sharecode 换票兜底**：portal 守卫对带合法 sharecode（常量时间比较）的直达请求直接签发 `wb_auth`+`devbox_auth` 会话并剥离 query 中的 sharecode，不再一律 302 /login。实测边界（诚实记录）：workbuddy 公网链路的 L1 网关会在鉴权后剥离 `?sharecode=` 再转发（线上实测复现），故公网 A 类链接的换票由网关消费、portal 层兜底不触发；本兜底对**直连 portal**（不经 L1 网关）的部署形态生效（本地实例三场景实测通过：合法换票 302+cookie→200、错误码弹登录）。公网直达体验仍为"网关放行→门户登录一次→L3 免登"。
- **P2 开关生效**：`ENABLE_PORTAL_AUTH=0`（local）时 `start-portal.sh` / `install-portal-service.sh` 跳过门户部署（L2 关闭）；容器内 auth-gate L3 恒开（Q6）。
- **P4 TLS 口径**：`start-devbox.sh` 的 `ENABLE_TLS` 改为可传入、默认 0（workbuddy 链路 http），compose 默认 1 供独立部署，注释写明两链路口径。
- **P1 口径文案**：登录页明示"三入口同一套凭证、会话各自独立"（Q1 方案 B）。
- **P6 测试补全**：`ts-lan.bats` 增 TL6（LAN 对端 ping）/TL7（TS peer ping），`RUN_SKIP_CASES`/环境变量守卫默认 SKIP；新增 `mounts.bats`（挂载点存在/属主、聚合软链、data 可写、workspace 可写、workbuddy 只读探测），`run-tests.sh` 默认纳入。
- **M5/O1 文档口径**：`docs/guides/file-share.md` 重写为已落地口径（删除未落地的"建议做法"）；本地 VPN 口径统一为 0（`local.env` 与 `compose.local.yml` 一致，不再互相打架）。
- **勘误**：本表 2026-12-03 前后记录的"`- /:/home/dev/workbuddy:ro` 宿主根挂载"已在 W1 收敛中移除、此后长期未实际生效（v9 复核 M5 证实），现行挂载以上方 M1 条目为准。
- **验证**：bash -n / node --check / compose config 全过；node 单测 3 文件全过；`/devbox-home` 与聚合视图、sharecode 换票上线实测通过（详见 /workspace 验证报告）；TS peer/LAN 真机用例沙箱 SKIP。

---

## 2026-12-05（六）· v5 整改（H1/H2 + A~F）

> 基线 `9481476`。按《整改方案与执行提示词 v5》执行；执行前 HEAD 已与 origin/deploy/workbuddy 同步。
- **H1 高危**：`docs/认证与凭证管理方案.md` 凭据表真实值全部置 `<deploy-time-generated>`，顶部加"不得记录真实凭据"，加 §2.2 轮换提示（明文曾入 Git 历史，视为泄露，待 P0 解挂后轮换；历史重写挂起）。同步脱敏 CHANGELOG/README/server.js 注释中的明文。`grep -rnE 'WnMPrvs|SRLG5VBY' develop/` 无输出。
- **H2 高危**：`.github/workflows/docker-image.yml` 的 `push.branches` 增加 `deploy/workbuddy`；重环境门禁 job（scan/cleanup-ghcr/smoke-test/e2e-browser）加 `if: github.ref == 'refs/heads/main'`，`build-and-push`/单测/shellcheck 保持必跑。
- **A 文档精简**：删 `VPN-Xray集成说明.md`/`文件浏览器挂载方案.md`/`WP-005-DSH与Magpie升级方案.md`/`docs/archive/`，docs/ 仅留 4 份；修 README/CHANGELOG/认证方案/配置渲染方案的断链为说明性文字。
- **B manifest 合并**：workbuddy 的 `portal-credentials` 段下沉到 `solutions/devbox/config/manifest.yaml`（`disabled: true`），删 workbuddy manifest；宿主脚本读统一清单 + `--only`；模板双副本（workbuddy 权威 + devbox 供容器内 check）由 build.sh 一致性校验；渲染产物逐字节一致。
- **D 配置精简**：Magpie MCP 7→1（仅 magpie-memory，44K→1.4K）；DSH `settings.yaml` 723→79 行、`cordis.patch.yml` 788→119 行（删外观类 patch、保留 magpie 供给链与默认模型）；profiles 加 `DEVBOX_EXTRA_TRUSTED_HOSTS` 并修 compose 空值覆盖，start-devbox.sh 透传。
- **C 系统只读视图**：新增 `/sys-share`（独立 filebrowser 8082，perm 仅 download）；实时 `mount --bind -o ro`（需 CAP_SYS_ADMIN + seccomp/apparmor unconfined），失败自动回落 `cp -a` 快照；Caddyfile 加反代与 308 补斜杠。安全面变差已在部署指南标注。
- **E 凭证与备份**：新增 `ensure-generated-values.sh`（配置优先/缺失随机/600，不改生成语义）；`backup-values.sh` 改按 `<SHARECODE>.yaml` 命名 + `index.yaml`，新增 `backup-restore.sh <SHARECODE>`；文件名即凭据风险已在文档标注。
- **F 入口模块化**：`entrypoint.sh` 521→50 行（只做变量初始化 + 顺序 source + main）；拆出 `entrypoint.d/` 10 模块；`entrypoint-vpn.sh` 合并为 `05-vpn.sh` 并删除；Dockerfile final 段 COPY entrypoint.d/、ENTRYPOINT 改 entrypoint.sh。bash -n 全通过，容器实测服务齐全、日志与原脚本一致。

---

## 2026-12-05（六）· 部署验收与修复（v4）+ 浏览器实测 + BAT-06/W7 折中

> 按 S3 要求合并同日三段为一段，按主题列点。基线 `5b64b96`。

**A. BAT-06/W7 折中（订阅规则修正改为生成时分模式应用）**
- 背景：W7「Clash alipay.com 去重 + singbox 补 7 差集」与 BAT-06「公网订阅与 a8c9440 逐字节一致」冲突。裁决折中——规则修正保留价值但不污染公网字节。
- `portal/lib/subscription.js` + `solutions/devbox/tools/subscription.js`（两副本逐字节一致）：`buildClash`/`buildSingbox` 增 `cleanRules=false`；默认（公网）保持基线字节，`cleanRules=true`（本地）应用 W7 去重/补齐。
- `tools/vpn-sub.sh`：本地订阅传 `cleanRules:true`；`tests/subscription.test.js`（新增）5 单测锁定双模式。
- 验证：subscription 5/5、基线字节 diff 全 PASS、portal-core 36/36、portal-location-rewrite 11/11。

**B. 浏览器实测修复 DSH token 失效与 Magpie 首次跳转**（真实 Chromium/Playwright 6/6 PASS）
- `solutions/devbox/entrypoint.sh`：DSH token 从跨次累积的 `/tmp/dsh-web.log` 抓到上次旧 token（旧 token 401、新 token 303）→ 记录启动前行数 `DSH_LOG_LINES_BEFORE`，只在本次新增日志区间抓取。
- `solutions/devbox/config/vpn/Caddyfile`：magpie `?k=` 换 cookie 后 `303 Location: /` 被 `handle_path` 丢前缀 → 加 `header_down Location ^/$ /magpie/`。

**C. v4 部署验收与修复（本轮）**
- N1/N7 `server.js`：Magpie key 改读 `/var/lib/devbox/magpie-web-key` 文件（唯一事实源），正则兜底放宽 `[A-Za-z0-9._~-]+` 且 `tail -1`（旧正则遇 `- _ . ~` 截断导致手输 K）；token/key 分开缓存；卡片注入 `encodeURIComponent`；`/magpie`、`/dsh` 无参时路由级 302 补 key/token。
- N6/对外入口：`proxyHeaders` 的 `x-forwarded-proto` 改读请求头；`REQUIRE_PUBLIC_HOST=1` 缺 `PUBLIC_HOST` 则 exit 1；`/healthz` 增 `publicHost` 与 `upstream.reachable`。
- N2/N3/N8 `compose.workbuddy.yml`：/workspace 可选挂载拆到新 `compose.workspace.yml`（空值不再展开成裸卷）；浏览目录改 `${WB_HOST_BROWSE_DIR:?...}` 强制显式；删重复 `name: devbox`。
- N4 `vpn-sub.sh`：sharecode 为空不拼 `?sharecode=`；N5 `portal-core.js`：`safeNext` 返回归一化串 `probe`。
- N10 `build.sh`：构建前校验两 subscription.js 一致，不一致 exit 1；S3 本段合并同日三段。
- 测试债：`tests/profile-load.test.sh` 的 local 断言同步为 `ENABLE_VPN=1`（W2-5 改配置漏改断言）。
- 验收中发现并修复（路由兜底重定向循环）：N1 路由兜底补 k/token 时，Magpie 换票后设置 `magpie_web_*` cookie 并 303→`/magpie/`（无 k）、DSH 换票后设置 `dsh-auth-*` cookie 并 303→`./`，若兜底不识别这些 cookie 会无限补参形成循环。修复：兜底前先检查 `magpie_web_\d+`/`dsh-auth-` cookie，已换票则放行。浏览器 E4/E5/E6 验收通过。

---

## 2026-12-04（五）· v3 定稿整改（W1~W8）

**依据**：《ai-docker 整改执行提示词 v3 定稿 2026-12-04》，基线 `a8c9440`，执行顺序 W1→W2→W3→W5→W6→W4→W7→W8。本轮覆盖上一轮 W6 的两项决定：挂载收敛（撤销宿主根挂载）、Magpie key 恢复配置优先/空则随机持久化（不再固定 workbuddy-workbuddy）。

| 工作项 | 关键改动 |
|---|---|
| W1 挂载收敛 | 通用 `docker-compose.yml` 删除宿主根与 `/workspace` 挂载；新建 `compose.workbuddy.yml` 叠加（浏览目录默认 `$HOME`、禁止 `/`，`/workspace` 可选）；`install.sh` 导出模板后防御性校验禁止 `- /:`；`start-devbox.sh` 不加宿主根 |
| W2 本地可用性 | LAN_IP 改 `ip route get` 探测；并入信任宿主；`--profile local\|workbuddy` + compose `env_file`；VPN 默认关（local/workbuddy profile 显式开）；配置目录 `--config-dir` 参数化；README 两形态对照表 |
| W3 安全收口 | server.js 删 5 处公开默认值，改 env→credentials.json→交互询问/随机持久化（`/var/lib/devbox/` 600，`STRICT_SECRETS=1` 报错）；sudo 风险三处标注；safeNext 归一化加固 + 7 单测；Magpie web/gateway key 拆分+随机持久化（修复 `set -u` 下 `_2` 未绑定导致 entrypoint 启动失败）；Chrome deb 去 `\|\| true` |
| W5 Tailscale T1 | 删 `ENABLE_TS_EXIT_NODE` 及分支；tailscale-access.md 端口改 8080 + 能力边界节；install.sh TS_HOSTNAME 重名告警；`/healthz` 增 `tailscale:{connected,ip}` |
| W6 功能修复 | F1 build.sh 删 deploy；F2 PUBLIC_HOST 默认空+告警回退；F4 decodeURIComponent try/catch；F5 UID/GID 用 id -u/g；F6 配置解析剥行内 #；F7 compose 前逐个 unset；F8 44 项；F10 正则 [A-Z0-9_]；A10 删死变量；C7 删空转替换 |
| W4 订阅模块 | 新建 `portal/lib/subscription.js`（buildVless/buildClash/buildSingbox，逐字节一致验证通过）；server.js 改调用模块；新建 `tools/vpn-sub.sh`（本地 tls=0/port=WEB_PORT 三格式+ SERVICES.md 段）；entrypoint-vpn.sh Xray 成功后调用；修复 gen-services-md.sh 重写 SERVICES.md 覆盖 VPN 段的时序（entrypoint.sh 生成后再追加） |
| W7 清理 | 删 package-lock.json / ARG DEVBOX_BASE / check-docs-trace.sh 及矩阵引用；两文档归档 docs/archive/；Clash alipay.com 去重 + singbox 补 7 条差集；短 key 全掩码；非交互 DEV_PW_SRC；testing.md 路径；install.bats 用例名；脚本头两行统一 |
| W8 体积优化 | W8-3 缓存清理（node-gyp/npm/pip）已加；W8-1/2/5 因风险/收益不确定按"拿不准就跳过"原则跳过，见回报 |

---

## 2026-12-04（五）· Magpie 默认 key + WorkBuddy 挂载 + 全服务 E2E（W6）

**背景**：用户要求 ① Magpie 访问默认带 key `workbuddy`；② 增加两条挂载（宿主 `/` → 容器 `~/workbuddy` 只读、宿主 `/workspace` → `/workspace` 读写）；③ 增加每个服务的 e2e 网页测试，保证服务不但起来还能正常访问使用；④ 推送代码。

| # | 文件 | 变动 |
|---|---|---|
| 1 | `install.sh`、`solutions/devbox/docker-compose.yml`、`entrypoint.sh`、`tools/{gen-services-md,magpie-restore,upgrade}.sh`、`tests/smoke.bats`、`install.example.env`、`.github/workflows/docker-image.yml` | Magpie 面板 key 默认值由 `devbox-magpie-key`/随机生成改为 **`workbuddy-workbuddy`**（含 workbuddy 语义；Magpie 硬性要求 ≥16 字符，`workbuddy` 仅 9 字符会被拒启动）；即用链接 `/magpie/?k=workbuddy-workbuddy`，env 可覆盖；保留从 SERVICES.md 动态读取（门户首页卡片自动跟随） |
| 2 | `solutions/devbox/docker-compose.yml` | devbox volumes 新增 `- /:/home/dev/workbuddy:ro`（宿主根只读映射，供容器内浏览宿主文件）与 `- /workspace:/workspace:rw`（工作区读写） |
| 3 | `solutions/devbox/entrypoint.sh` | 修复新挂载与 UID 映射 `chown -R /home/$DEV_USER` 的冲突：排除 `workbuddy` 挂载点后逐顶层项 chown，避免递归进整个宿主文件系统（`/proc`/`/sys`/docker overlay）产生海量 EPERM 卡死启动 |
| 4 | `develop/devbox/workbuddy/tests/e2e.mjs` | 扩展为 devbox 全服务 E2E（E1 认证门/E2 首页/E3 终端/E4 文件共享/E5 DSH/E6 Magpie/E7 MCP 网关），逐服务断言真实渲染或 API 应答、独立 page 防级联、截图留证；默认 key=workbuddy-workbuddy。（容器监控/VPN 说明页属门户独立部署，由 `browser-e2e.py` 覆盖） |
| 5 | `.github/workflows/docker-image.yml` | e2e-browser job 启动时带两条挂载并新增宿主侧挂载断言（只读挂载可读+不可写、`/workspace` 可写）；E2E 步骤注释同步 |

**验证**：镜像 `workbuddy:verify4` 重建成功；全服务 E2E 7/7 PASS；smoke 42 ok（B6.3 需在线 GH_TOKEN、B6.6 在 http 环境重测通过，均与改动无关）；门户单测 29/29 + 11/11 PASS；挂载只读/读写属性实测符合预期。

---

## 2026-12-03（四）· DSH 安装重构 + ISO 文档归档 + Dockerfile 优化（M33）

**背景**：用户要求审查 DSH 安装（基于 node 基础镜像做再 COPY）、DSH↔Node 版本绑定、插件动态生成升级到兼容最新版、镜像打 DSH 版本 tag（每版本留 3 个）、历史文件按 ISO 清理、docs 归类、Dockerfile 优化。保持功能不变。

### 文档
| # | 文件 | 变动 |
|---|---|---|
| 1 | `docs/部署问题与解法.md`（WP-001）、`docs/从零部署指南.md`（WP-002）、`docs/历史文件清理清单.md`（WP-003） | 新增：复盘 6 坑 / 8 步 SOP / 历史文件清单 |
| 2 | `docs/配置渲染与镜像整合方案.md` | age 章节加历史横幅 |
| 3 | `solutions/devbox/docs/guides/upgrade.md`（GD-002） | DSH 版本参数改 `DSH_VERSION`/`DSH_NODE_VERSION`，加 DSH↔Node 对应表、动态插件说明、tag 规则 |

### DSH 重构（核心）
| # | 文件 | 变动 |
|---|---|---|
| 4 | `solutions/devbox/Dockerfile` | 新增独立 `dsh-build` 阶段（`node:lts-bookworm-slim`）：解析 DSH latest→具体版本、校验 engines.node、动态生成插件清单、`pnpm install` 产出骨架；final 从该阶段 COPY 插件骨架 + DSH CLI 全局包（ABI 一致合入 nvm node）；加 `/opt/devbox/versions.json` |
| 5 | B1 段 | 移除 DSH 全局安装（迁至 dsh-build） |
| 6 | base 段 | apt 深度清理（man/info/changelog/cache） |

### 工具与 tag
| # | 文件 | 变动 |
|---|---|---|
| 7 | `solutions/devbox/tools/gen-dsh-plugin-list.sh`（新） | 从 `plugin-sources.yaml` 动态生成 package.json + bundles，复用 `plugin-version-match.sh` 选兼容最新版，peer 无果回退 latest |
| 8 | `solutions/devbox/config/dsh/plugin-sources.yaml`（新） | 极简插件清单（包名/url/可选 range），替代静态 profile-package.json 的主导地位 |
| 9 | `deploy/workbuddy/scripts/build-workbuddy.sh` | tag 改 `workbuddy:dsh-<版本>-<时间戳>` / `dsh-<版本>` / `latest`，每 DSH 版本保留最近 3 个时间戳 tag，注入 `--build-arg DSH_VERSION` + `--label dsh.version` |

### ISO 归档
| # | 文件 | 变动 |
|---|---|---|
| 10 | `solutions/devbox/docs/plans/` | 31 份历史任务书/计划 `git mv` 至 `archive/`，README 索引升级 DC-003，修正 2 处旧路径引用 |

---

## 2026-12-03（四）· 部署复盘文档 + 从零部署 SOP

**背景**：2026-12-03 完成一次从0部署（门户发布 + DevBox 容器），把实际踩坑与可复制流程沉淀为受控文档，便于下一个 AI/运维直接接手。

| # | 文件 | 变动 |
|---|---|---|
| 1 | `docs/部署问题与解法.md`（WP-001） | 新增：6 个实踩问题（端口对齐/PUBLIC_HOST 注入/username 字段/sub token/DSH↔Node 依赖/同链接覆盖）及解法，不含明文凭证 |
| 2 | `docs/从零部署指南.md`（WP-002） | 新增：8 步完整 SOP（拉仓库→values→渲染→发布拿码→回填二次发布→起容器→验证→备份留存），每步含命令/预期/排查 |
| 3 | `README.md` | 文档索引补 WP-001/WP-002 |

---

## 2026-12-02（六）· Dockerfile 按类别重组 + 补 A 精简档软件 + 全阶段清缓存

**背景**：参照 `zeek-zhao/docker-sample` 的 `docker/ubuntu24.04` 十类 Dockerfile（base/tool/dev/java/go/python/rust/cpp/fullstack/hexo），把其中「用得上」的软件补入 devbox，并按类别重组 Dockerfile。用户选定 **A 精简档**，确认排除 Python 数据科学栈。

### 采纳（A 精简档）
- **base 阶段按 A1~A10 分类**：系统基础（bc/nano/lsb-release/gnupg/dpkg-dev）、网络终端（net-tools/ping/sshpass）、文件文本（file/xxd/xz-utils/rsync/gawk）、Shell监控（screen/atop/iotop/iftop/nload）、C/C++链（clang-format/autoconf/automake/libtool/patchelf/flex/bison；clang 编译器拉 LLVM ~167MB 按 A 档剔除）、现代 CLI（shfmt）、版本控制（socat/nmap/autossh/expect）、数据库客户端（postgresql/redis-client；mysql 客户端拉 core 60MB 按 A 档剔除）、Python 运行时（python3/pip/dev/venv）。
- **新增 `devtools` 阶段**：Python lint/test 集（ruff/mypy/isort/pylint/flake8/black/pytest/pre-commit/yamllint 等），隔离 prefix `/opt/pytools`，final 用 PATH/PYTHONPATH 激活。
- **排除**：TensorFlow/opencv/jupyter 数据科学栈（+3~4GB）、Hexo 全套、Bazel/Gradle/Maven、Rust、C++ 大库（boost/opencv）、Java。
- **安全红线不引入**：sample 的 SSH 空密码（`PermitEmptyPasswords yes`/`passwd -d root`）、硬编码内网 hosts、固定弱密码用户。

### 结构优化
- 所有阶段的软件安装按类别分块注释（base A / toolchain B / config C / vim-fast D / services E / final F / VPN G）。
- 每个产生缓存的阶段 RUN 末尾清理：apt lists + archives、npm/pnpm/bun 缓存、go build cache、pip 缓存、chrome deb、git `.git` 历史；VPN/deploy 叠加段合并为单一 RUN 减少层数。
- vim-fast 的 gitee clone 加 HTTP/1.1 + 3 次重试，解决大传输偶发 RPC reset（构建健壮性）。
- `design.md` §3 镜像分层表同步为多阶段 + 分类说明。

---

## 2026-12-02（六）· 收尾：清掉 age 时代残留（脚本 + 文档口径）

**背景**：归位与去加密落地后，仍有几处按旧方案描述的操作指引会让新读者走错路（照做会发现文件不存在）。

| 位置 | 处理 |
|---|---|
| `solutions/devbox/scripts/pack.sh` | **删除**。内容即 `tar secrets/*.age \| age -R key.pub`，依赖已删的 `age-keygen.sh`/`decrypt.sh`/`restore.sh`，无可复用价值 |
| `solutions/devbox/.env.example` | 去掉 `TS_AGE_KEY_FILE`；`ENABLE_TAILSCALE` 注释改为「authKey 写在 config/values.yaml」 |
| `solutions/devbox/README.md`、`docs/guides/troubleshooting.md` | 配置步骤/排障点改为 values.yaml 驱动（不再让读者去找 key.txt） |
| `docs/guides/usage.md` §6 | 启用步骤改为「自动渲染 authkey 落位，无需挂载密钥文件」 |
| `deploy/workbuddy/README.md` | §1 组成表补全（渲染/校验/备份/构建脚本 + portal）；§5 安全说明改为 values.yaml 单一事实源 |
| `docs/认证与凭证管理方案.md` | 顶部加历史文档横幅（L1–L4 鉴权模型仍有效，加密/还原章节作废） |
| `docs/配置渲染与镜像整合方案.md`、`docs/重构方案-归位与去加密.md` | 目录树与「保留 pack.sh」结论同步修正 |

**验证**：`tools/env-check.sh` 对 `.env.example` 0 失败；`render-config -mode check` 校验通过。

---

## 2026-12-02（六）· devbox/workbuddy 归位 + Dockerfile 合一 + 废弃 age 加密 + 凭证入私有备份仓

**背景**：四项诉求——①values.yaml 备份到 `zeek-zhao/backup`；②Dockerfile 合成一个且 devbox 自带 VPN；③废弃 age 加密并删代码/文档；④按归属重新归类。

### 归位（devbox 归 devbox，workbuddy 归 workbuddy）
| 从 | 到 |
|---|---|
| `deploy/workbuddy/docker/entrypoint-vpn.sh` | `solutions/devbox/entrypoint-vpn.sh` |
| `deploy/workbuddy/docker/Dockerfile` | 删除（并入 `solutions/devbox/Dockerfile`） |
| `deploy/workbuddy/config/templates/{xray,caddy}` | `solutions/devbox/config/vpn/`（Caddyfile 收敛为含 VPN 路由的单一版本） |
| `deploy/workbuddy/config/templates/devbox` | `solutions/devbox/config/devbox/` |
| `deploy/workbuddy/scripts/{render-config,build-render.sh}` | `solutions/devbox/scripts/` |
| `deploy/workbuddy/config/{values.yaml,values.example.yaml}` | `solutions/devbox/config/` |
| `deploy/workbuddy/config/manifest.yaml` | 拆分为 `solutions/devbox/config/manifest.yaml`（DevBox）+ `deploy/workbuddy/config/manifest.yaml`（门户） |

### Dockerfile 合一
- `solutions/devbox/Dockerfile` 成为唯一文件：源码链 `final` 末尾叠加 VPN（Xray + render-config + 入口 + 内置默认配置），CI `--target final` 发布即含 VPN。
- 新增 `deploy` 阶段：`FROM ${DEVBOX_BASE}` + 同一组叠加，秒级出镜像（本机无基座构建缓存，只能走这条）。
- 叠加层同时更新 `tools/` 与 `tests/`，脚本/用例修复可随 VPN 层发布，无需重建 4.9GB 基座。
- 配置**不 COPY 进镜像**：`config/values.yaml` 被 `.dockerignore` 排除；镜像只带 `values.default.yaml`（空壳默认）与模板。

### 废弃 age 加密
| 删除 | 说明 |
|---|---|
| `solutions/devbox/secrets/`（*.age、key.pub、manifest.json） | 密文与公钥 |
| `scripts/{age-keygen,decrypt,encrypt,restore}.sh` | 加解密与还原 |
| `docs/guides/backup-secrets.md` | 加密备份专文 |
| `deploy/workbuddy/config/secrets/` | 迁移副本 |
| renderer 的 `age`/`age-dir` 类型与 `--age-key` | 渲染器 v2.0.0 |

改造：`entrypoint.sh` 删除 age 还原段；Tailscale authkey 改读渲染产物 `~/.config/devbox/tailscale-authkey`；`ts-cleanup.sh` 读 `~/.config/devbox/tailscale-api-key`；compose 去掉 key.txt/secrets-pkg 挂载；`install.sh` 去掉 key.txt 交互；CI 两个 workflow 移除 age 加密步骤（FR-B4 废弃，制品改明文 tar + sha256）。

### 新增
- `scripts/backup-values.sh`：一键把 values.yaml 同步到私有仓 `zeek-zhao/backup` 的 `devbox-workbuddy/`（内容未变跳过）。
- `config/values.default.yaml`：镜像内置默认值，**VPN 开箱可用**（无挂载也能起 Xray）。
- 渲染器 `skipEmpty`：值为空则跳过，默认值下不写空文件覆盖家目录。

### 实测
- 无挂载启动：渲染 2 项（xray/caddy）+ 10 项按空跳过，Xray `:10001`/`:10000` 监听。
- 挂载真实值：12 项全 OK，SSH 三把私钥可派生公钥、权限 600 dev:dev。
- 公网 E2E：真实 Xray 客户端经网关访问 `ipinfo.io` 返回 SG IP；Mihomo `-t` successful。
- 冒烟测试 36/39 通过、2 跳过；3 项失败均为环境因素（本部署 `ENABLE_TLS=0` 导致 https 断言失败 ×2、无 GH_TOKEN 导致 magpie 备份上传失败 ×1），非本次改动引入。
- 顺带修复：`ts-cleanup.sh` 内含 2 个 SOH 控制字符导致 `command not found`；一次性调用不再常驻空转。

---

## 2026-12-02（五）· 配置渲染体系（values+manifest+render-config）+ Dockerfile 合并与配置外挂

**背景**：配置散落在 `credentials.json`、镜像内 COPY 的 xray/Caddy 配置、`*.age` 密文三套机制里，改一次配置要重建 4.9GB 镜像。目标是「一份值 + 一份声明 + 一个渲染器」，配置外挂、启动时按声明落位。

### 新增
| # | 文件 | 说明 |
|---|------|------|
| 1 | `config/values.yaml` | 全局唯一事实源（敏感，gitignore）。由原 `credentials.json` 迁移，含 portal/devbox(SSH×3/git/tokens/tailscale)/session/vpn/gateway/publicHost。 |
| 2 | `config/values.example.yaml` | 结构示例，全占位，可入库。 |
| 3 | `config/manifest.yaml` | 声明式清单：每条声明 source→target(相对路径+root)→mode/owner→validate，支持 `when`/`backup`/`disabled`。 |
| 4 | `config/templates/**` | 5 个模板：portal credentials.json / xray config.json / Caddyfile / gitconfig / tokens.env。 |
| 5 | `config/secrets/*.age` | age 密文迁入（过渡期并存）。 |
| 6 | `scripts/render-config/` | Go 静态渲染器（3.3MB，零运行时依赖），`--mode check/dry-run/apply`、`--only`、`--force`、原子写、内容未变跳过、可选备份。 |
| 7 | `scripts/build-render.sh` | 编译渲染器。 |
| 8 | `scripts/render-portal-credentials.sh` | 宿主侧渲染 `portal/credentials.json`（容器内 disabled）。 |
| 9 | `docs/配置渲染与镜像整合方案.md` | 方案 + 运维手册 + 实测结论。 |

### 变更
| # | 文件 | 变动 |
|---|------|------|
| 1 | `docker/Dockerfile` | **合并为单一 Dockerfile**：基座 + Xray + render-config；**不再 COPY 任何业务配置**（xray/Caddyfile 全部由挂载渲染）；`SLIM=1` 默认清理缓存。 |
| 2 | `docker/entrypoint-vpn.sh` | 新增渲染门禁（check→apply，失败降级不阻断）；Xray 从 `/etc/devbox/xray/config.json` 启动；写 status.json。 |
| 3 | `scripts/start-devbox.sh` | 新增 `-v $CONFIG_DIR:/run/wb-config:ro` 与 `WB_CONFIG_DIR`。 |
| 4 | `scripts/build-workbuddy.sh` | 构建上下文改为 `deploy/workbuddy`，构建前自动编译渲染器。 |
| 5 | `.dockerignore` | 排除 `values.yaml`、`secrets/`、`credentials.json`、渲染器源码等。 |
| 6 | `.gitignore` | 忽略 `values.yaml`、`portal/credentials.json`、渲染器 bin。 |
| 7 | `portal/credentials.json` | 改为**生成物**，从 git 移除跟踪（`git rm --cached`），由 `render-portal-credentials.sh` 生成。 |

### 实测
- 渲染器：13 项落位、权限/归属正确、SSH 三把私钥 `ssh-keygen -y` 匹配且与容器原文件逐字节一致；幂等复跑 `applied=0 skipped=14`。
- 容器（新镜像 + 只读挂载）：渲染全 OK，Xray `:10001`/`:10000` 监听，`status.json` running；未挂载时降级不阻断。
- Mihomo v1.19.34 `-t`：successful；真实 Xray 客户端经公网网关访问 `ipinfo.io` 返回 SG 出口 IP。
- `verify-credentials.py`：ALL PASS。
- **体积说明**：镜像 4.95→4.96GB；`SLIM` 在派生镜像里 `rm` 不减小拉取体积（whiteout 机制），真减重需从源码重建基座。收益在于改配置不再重建/重推 4.9GB 层。

---

## 2026-12-02（四）· 修复 Clash Meta xhttp-opts 类型错误 + credentials.json 全项加注释

**背景**：用户反馈 Clash Meta 已能导入，但报 `xhttp-opts.path` / `headers[Host]` expected string got `[]interface{}`；并要求 credentials.json 每项加 `_comment` 说明用途/更新/使用。

### 修复
| # | 文件 | 变动 |
|---|------|------|
| 1 | `portal/server.js` | `clashYaml()` 中 XHTTP 回退节点的 `xhttp-opts.path` 与 `headers.Host` 由 YAML 数组改为**字符串标量**（Mihomo 内核要求 string），解决 Clash Meta 导入后的类型校验错误。 |
| 2 | `portal/credentials.json` | 每个分组加 `_comment`、每个字段加 `<字段>_comment`，逐项说明「是干什么/怎么更新/怎么使用」；保留原有 `_source` / `_GH_TOKEN_prefix` 等元键，业务读取键名不变。 |
| 3 | `docs/VPN-Xray集成说明.md` | 新增 §6b.3：xhttp-opts 类型错误根因与真实 Mihomo 内核验证。 |
| 4 | `docs/认证与凭证管理方案.md` | §2 补充 credentials.json 自描述约定（`_comment` / `<字段>_comment`）。 |

### 验证（真实工具）
- **Mihomo 内核**：下载真实 Mihomo v1.19.34，对公网网关返回的 `clash.yaml` 跑 `mihomo -t -f` → `test is successful`；把两字段改回数组即复现用户原报错 `test failed`，证明修复对症。
- **凭证**：`verify-credentials.py` ALL PASS；改注释后 portal 登录成功（302 → `/`，下发 `wb_auth`+`devbox_auth`），确认额外键不影响业务读取。

---

## 2026-12-02（三）· Clash Meta 扫码「不支持的 URL」修复 + DevBox 全部静态凭证纳入 credentials.json

**背景**：用户反馈 v2rayN 已可正常使用，但 Clash Meta 扫描二维码提示「不支持的 URL」、无法下载订阅；并要求把 DevBox 所有要设置的配置加入 `credentials.json` 并测试无误。

### 修复
| # | 文件 | 变动 |
|---|------|------|
| 1 | `portal/vpn.html` | Clash 二维码由 `clash://install-config?url=…`（Clash for Windows 私有 scheme，Clash Meta 扫到即报「不支持的 URL」）改为**直接编码纯 https 订阅链接**（`SUB_INSTALL = SUB_URL`）。Clash Meta / Verge / Mihomo / Stash 通用。 |
| 2 | `portal/vpn.html` | 新增「复制 Meta 安装链接」按钮（`clashmeta://install-config?url=` 深链）作为个别客户端备选；补充说明「不支持的 URL」的成因与三种导入方式。 |
| 3 | `portal/credentials.json` | devbox 段补齐**全部静态凭证**：`ssh.rsa/ed25519/ecdsa`（private+public）、`git`（name/email/defaultBranch）、`tokens.GH_TOKEN`、`tailscale.apiKey/authKey`；与门户凭证共用单一事实源。文件设 `chmod 600`。 |
| 4 | `scripts/verify-credentials.py` | 新增校验脚本：JSON 值与容器 `/home/dev` 实际文件逐项比对，`ssh-keygen -y`/`age-keygen -y` 验证私钥派生公钥匹配。 |
| 5 | `docs/认证与凭证管理方案.md` | 新增 §2.1：DevBox 静态凭证纳入清单与校验方法。 |
| 6 | `docs/VPN-Xray集成说明.md` | 新增 §6b.2：Clash Meta 扫码根因与修复记录。 |

### 验证（真实工具）
- **Clash 扫码**：Playwright 渲染 `/vpn`，`SUB_INSTALL` = 纯 `https://…/clash.yaml?sub=…&sharecode=…`（无 `clash://` 前缀），两枚二维码正常渲染、无占位符；公网带 token 抓订阅 200、无 token 403。
- **凭证一致性**：`verify-credentials.py` **ALL PASS**——SSH 三算法私钥/公钥与容器一致且 `ssh-keygen -y` 派生匹配、git/token/tailscale 逐项一致、age 私钥派生公钥 = `key.pub`。

---

## 2026-12-02（二）· 修复 v2rayN/Clash 连不上（WS 传输）+ devbox age 私钥入库与全量解密还原

**背景**：用户反馈 v2rayN 可导入、TCP 测试通但 HTTP/TLS 超时不可用，Clash Meta 无法导入；要求 credentials.json 新增 devbox age 私钥、把所有加密内容解开使用，并确认一切正常。

### 根因
- XHTTP 传输的 `stream-up`/`stream-down` 模式经本发布网关会超时（实测），v2rayN 默认落到此模式 → "net/http TLS 超时"。
- 旧版 Clash Meta 不支持 `network: xhttp`，订阅导入直接失败。
- XHTTP 把 `?sharecode=` 塞进 path，客户端拼接 session id 后路径处理各异，进一步加剧不兼容。

### 修复
| # | 文件 | 变动 |
|---|------|------|
| 1 | `docker/xray/config.json` | 新增 **VLESS-WS** inbound（:10001，path `/vws`，Host 校验公网域名），与 VLESS-XHTTP（:10000）并存；两者共用 UUID。 |
| 2 | `docker/entrypoint-vpn.sh` | 渲染两个 inbound，新增 `VLESS_WS_PORT`(10001) 覆盖；status.json 报 `wsPort` 与 `VLESS-WS / VLESS-XHTTP`。 |
| 3 | `docker/caddy/Caddyfile` | 新增 `/vws` `/vws/*` 免鉴权路由 → :10001；`@dsh_xhr` 排除 `/vws*`。 |
| 4 | `portal/server.js` | 新增 `wsUpstream()`（动态解析容器 bridge IP，缓存 30s），`/vws` 的 HTTP 与 WS 升级直连容器 :10001（该端口未发布到宿主机），**绕过 Caddy**，不依赖网页会话守卫；`proxyUpgrade` 对 `/vws`/`/vless` 免会话。 |
| 5 | `portal/server.js` | **订阅改用 WS 为主**：`vlessUri()` 默认 `type=ws` + `path=/vws?sharecode=`（新增 `vless-xhttp.txt` 兼容端点）；`clashYaml()` 首节点 `AI-DevBox-WS`(ws-opts)，保留 `AI-DevBox-XHTTP` 回退；`GLOBAL`/`PROXY` 组首项改为 WS；`singboxJson()` 改 `transport.type=ws`。 |
| 6 | `portal/vpn.html` | 协议/路径/传输方式文案改 VLESS-WS；默认节点改 `AI-DevBox-WS`，说明 WS 全客户端兼容、XHTTP 仅回退。 |
| 7 | `portal/credentials.json` | devbox 段新增 `ageSecretKey`（用户提供的 X25519 私钥，对应 `key.pub`），作为全量密文解密的单一凭证；生产建议环境变量 `AGE_SECRET_KEY` 覆盖。 |
| 8 | `docs/认证与凭证管理方案.md` | 新增 age 私钥(#15) 清单与"已解密还原"记录；补充 WS 传输与订阅节点说明。 |
| 9 | `docs/VPN-Xray集成说明.md` | §7/§6b 更新为 WS 主传输 + XHTTP 回退，记录双传输端到端验证。 |

### 验证（真实工具，非占位）
- **WS 端到端**：从公网订阅取回 `vless://…type=ws#AI-DevBox-WS`，真实 Xray 26.11.9 客户端经公网网关连 `ipinfo.io` → 返回合法 JSON（SG 出口），日志 `accepted tcp:ipinfo.io:443 [proxy]`。
- **XHTTP 回退**：`vless-xhttp.txt` 客户端 auto 模式同样连通（IP 正常）。
- **订阅**：公网 `/vpn/sub/clash.yaml` → 200（2 节点：WS 主 + XHTTP 回退，23 条规则，YAML 合法）；无 token → 403；sing-box 配置 `transport.type=ws`。
- **页面**：Playwright 渲染 `/vpn`，协议显示 `VLESS-WS / VLESS-XHTTP`、路径含 `/vws`、两枚二维码、无占位符。
- **解密还原**：用提供的 age 私钥解密 `secrets/*.age`，经修复版 `decrypt.sh`（含 `--strip-components=1` 与越权防护）还原到容器 `/home/dev`：3 把 SSH 私钥 `ssh-keygen -y` 均可导出公钥、`.gitconfig` 身份正确、`tokens.env`/tailscale 双 key 全部到位，属主 `dev:dev`、私钥 0600、无 `.ssh/.ssh` 嵌套。

---

## 2026-12-02 · 修复 VPN 订阅导入 + 单一二维码切换 + 加解密脚本实测修复

**背景**：用户反馈"VPN 无法正常使用"，要求修复并用合适工具测试；全局/局部改为一个二维码、使用时切换；
审视 devbox 加解密逻辑，与认证凭证方案一起提交，其他一并优化。

### 根因与修复

| # | 文件 | 变动 |
|---|------|------|
| 1 | `portal/server.js` | **修复 VPN 无法使用的根因**：订阅端点原在 L2 登录守卫之后，Clash/v2rayN 无浏览器会话抓取时拿到 `302→/login` HTML，导入必失败。新增 `SUB_TOKEN`（由 `session.secret` HMAC 派生，可 `VPN_SUB_TOKEN` 覆盖），把 `/vpn/sub/*` 前移到守卫之前改为 token 鉴权：`?sub=<token>&sharecode=<sc>` 返回订阅，无 token 返回 403。 |
| 2 | `portal/server.js` | **全局/局部合并为单一订阅**：`clashYaml()` 不再分模式，统一 `mode: rule` + `GLOBAL`/`PROXY` 策略组 + 完整分流规则；新路径 `/vpn/sub/clash.yaml`，旧 `clash-global.yaml`/`clash-rule.yaml` 保留为同内容别名。 |
| 3 | `portal/vpn.html` | **单一二维码**：删除 Global/Rule 分段切换与双二维码，改为一个 Clash 订阅二维码 + 一个 vless 节点二维码，页面说明"客户端顶部模式切换 Global/Rule"；vless URI 与 token 由服务端直接注入，去掉二次 fetch。 |
| 4 | `solutions/devbox/scripts/decrypt.sh` | **修复目录还原嵌套 bug**：`encrypt.sh` 打包目录自带顶层目录名，原解密再放进 `$target` 导致 `~/.ssh/.ssh/id_ed25519`；加 `--strip-components=1`。 |
| 5 | `solutions/devbox/scripts/decrypt.sh` | **修复路径越权**：`safe_target` 原未拒绝绝对路径；改为在 `resolve()` 展开前校验原值，空串、绝对路径及含 `..` 组件一律拒绝。 |
| 6 | `docs/认证与凭证管理方案.md` | 新增订阅 token(#14) 清单与轮换流程（§3.6）、DevBox age 加解密体系与两项修复（§6）。 |
| 7 | `docs/VPN-Xray集成说明.md` | 新增订阅鉴权机制（§7.1）与真实客户端/浏览器验证记录（§6b）。 |

### 验证（真实工具，非占位）
- 公网网关：`/vpn/sub/clash.yaml?sub=<token>&sharecode=<sc>` → **200 YAML**；无 token → **403**；`vless.txt` → 正确链接。
- 真实 Xray 26.11.9 客户端（从容器提取）：导入公网订阅 vless URI，socks 入口请求 `ipinfo.io` → 日志 `accepted tcp:ipinfo.io:443 [socks >> proxy]` + 合法 JSON，隧道正常。
- Playwright 浏览器：`/vpn` 页状态正常、单二维码、无旧切换按钮、无占位符残留。
- age 端到端：keygen→encrypt→pack→decrypt→内容比对全通过；目录还原路径扁平、绝对路径越权被拦截。
- YAML 校验：`GLOBAL`/`PROXY` 组齐全，23 条分流规则，`MATCH,PROXY` 存在。

---

## 2026-12-02 · 统一登录鉴权 + VPN 扫码导入（全局/局部）+ 凭证集中管理

**背景**：用户要求：VPN 加二维码扫码导入（支持 Clash Meta 等）、参考网上配置增加域名分流（全局代理 / 局部代理）、整理容器内所有认证账号并给管理方案、通过分享链接进入也需登录且登录后才可访问各服务。

### 变更内容

| # | 文件 | 变动 |
|---|------|------|
| 1 | `portal/credentials.json` | **新增凭证单一事实源**：门户账号/密码、会话密钥、DevBox dev/root 密码、VLESS UUID/path、分享码集中管理；全部支持环境变量覆盖。 |
| 2 | `portal/server.js` | **新增统一登录鉴权**：`/login` 校验凭证 → 签发 HMAC 签名会话 `wb_auth`（7 天，防篡改+过期）；`/logout` 双清；对所有页面/反代服务/Ws 加登录守卫，未登录 302 `/login?next=`；登录成功后后端静默登录 auth-gate 下发 `devbox_auth`，一次登录全局通用。`/vless/*` 免会话守卫（客户端用 UUID+sharecode）。 |
| 3 | `portal/login.html` | **新增登录页**：深色风格、账号密码表单、错误提示、next 回跳。 |
| 4 | `portal/server.js` | **新增 VPN 订阅生成**：`/vpn/sub/clash-global.yaml`（全局代理）、`/vpn/sub/clash-rule.yaml`（局部代理：国内/内网直连、广告拦截、GEOIP:CN 直连、其余走代理）、`/vpn/sub/vless.txt`、`/vpn/sub/singbox.json`；订阅 path 自动携带 sharecode 穿网关。 |
| 5 | `portal/vpn.html` | **重做 VPN 页**：Clash Meta 扫码（`clash://install-config`）+ vless:// 节点二维码（内嵌 qrcode.min.js）、全局/局部模式切换、订阅链接复制与配置下载、分流规则一览表。 |
| 6 | `portal/assets/qrcode.min.js` | **新增**内嵌二维码库（20KB，无外部依赖），静态路由免守卫。 |
| 7 | `portal/index.html` | 更新登录提示（统一登录后免二次登录）、新增退出登录入口、隐藏页面内口令明文。 |
| 8 | `docs/认证与凭证管理方案.md` | **新增**完整方案：四层鉴权架构、12 项凭证清单、分类更新流程、环境变量强化、安全约束、变更登记规范。 |

### 验证
- 未登录访问 `/`、`/term/` → 302 `/login?next=`；`/assets`、`/healthz` 免守卫正常。
- 正确密码登录 → 下发 `wb_auth` + `devbox_auth` 双 cookie；带会话访问导航页/各服务/监控/VPN 均 200。
- 订阅生成：`clash-global.yaml` mode=global、`clash-rule.yaml` mode=rule 且含分流规则；vless 链接 path 正确解码为 `/vless/?sharecode=<sharecode>`（无双重编码）。
- 登录凭证：**`admin` / `<deploy-time-generated>`**（原始明文已于 2026-12-05 脱敏，曾进入 Git 历史视为泄露，详见认证方案 §2.2）。

---

## 2026-12-02 · VPN(Xray) 集成 devbox 镜像 + 时间戳 tag 轮转 + 导航页精简

**背景**：用户提供 `zeek-zhao/ai-server` 的 `deploy/workbuddy-subdomain` 分支作参考，要求把其 VPN(Xray VLESS-XHTTP) 实现集成进 devbox 镜像、优化镜像大小、构建 `workbuddy` tag 镜像（时间戳 tag 保留 3 次、latest 指向最新）、VPN 卡片移入「在线服务」、删除「待接入」区，并完整部署验证。

### 变更内容

| # | 文件 | 变动 |
|---|------|------|
| 1 | `docker/Dockerfile` | **新增增量镜像**：`FROM ghcr.io/zeek-zhao/devbox:latest` + 多阶段从 `ghcr.io/xtls/xray-core:latest` COPY 静态 Xray 二进制，仅 +67MB（不重建 4.88GB 工具链），ENTRYPOINT 指向 VPN 封装脚本。 |
| 2 | `docker/xray/config.json` | **新增 VLESS-XHTTP 配置**：UUID 由凭证库按场景生成并持久化（不记录具体值）、path `/vless`、端口 10000；routing 用内联私网 CIDR 替代 `geoip:private`（精简镜像无 geoip.dat，避免配置校验失败）。 |
| 3 | `docker/caddy/Caddyfile` | **新增覆盖版**：`/vless` 与 `/vless/*` 反代 `127.0.0.1:10000`，置于 `forward_auth` 之前（VPN 客户端无网页会话 cookie）；`@dsh_xhr` 排除路径加 `/vless*`。 |
| 4 | `docker/entrypoint-vpn.sh` | **新增入口封装**：env（VLESS_UUID/PATH/PORT）渲染配置 → `xray -test` 校验 → 后台启动 → 写 `status.json` → exec 原 entrypoint。 |
| 5 | `scripts/build-workbuddy.sh` | **新增构建脚本**：时间戳 tag `YYYYMMDD-HHMM` + `latest`，保留最近 3 个时间戳 tag，清单写 `/run/devbox/workbuddy-builds.log`。已验证轮转逻辑。 |
| 6 | `scripts/start-devbox.sh` | 默认镜像改为 `workbuddy:latest`（可用 `DEVBOX_IMAGE` 回退）；docker run 增加 `ENABLE_VPN` / `VLESS_*` 环境变量。 |
| 7 | `portal/index.html` | VPN 卡片（`/vpn`）移入「AI DevBox · 在线服务」；删除整个「快捷入口·待接入」section 及渲染逻辑与占位标签样式。现 7 张卡片全部在线。 |
| 8 | `portal/vpn.html` | **新增 VPN 说明页**：连接参数、Clash Verge 配置片段（一键复制）、客户端导入步骤；占位符由服务端动态注入。 |
| 9 | `portal/server.js` | 新增 `/vpn` 页与 `/vpn/api/status` 路由；读取容器 `status.json` 动态注入 UUID/path/运行状态。 |
| 10 | `docs/VPN-Xray集成说明.md` | **新增**：架构、目录、体积优化理由、构建/tag 策略、验证记录、客户端接入。 |

### 验证结果（公网域名实测）

- 镜像：`workbuddy:20261202-1711` + `workbuddy:latest`（sha256:918ab0b…），4.95GB（+67MB）。
- tag 轮转：模拟 5 个时间戳 tag，执行后仅保留 3 个最新，`latest` 独立指向最新。
- Caddy `caddy validate` = Valid；Xray `-test` = Configuration OK。
- 容器重启后：Xray 进程运行、监听 `*:10000`；`status.json` running:true。
- 网关：`/login` 200、`/term/` 302、`/file-share/` 302（原服务不受影响）；`/vless/` 经 Caddy 返回 400，与直连 Xray 响应一致（含 `X-Padding` 头），证明 forward_auth 已绕过、协议栈正常。
- 门户：`/vpn` 页无占位符残留、状态「服务运行中」；`/vless/` 经门户透传 400。

### 安全提示
- UUID 为联调默认值，长期公网使用请用 `VLESS_UUID` 注入随机 UUID 后重建。

---

## 2026-12-02 · 快捷入口实现 + 终端/面板故障修复 + 容器监控

**背景**：用户要求把「容器监控 / 文件浏览器 / Shell」三个快捷入口从占位接成真实服务；修复 `/term/` 进不去、`magpie` 进不去；给出文件浏览器挂载方案；所有变动写文档并提交。

### 变更内容

| # | 文件 | 变动 |
|---|------|------|
| 1 | `portal/server.js` | **修复 `/term/` 终端**：`proxyUpgrade` 原手写 101 响应漏传上游 `Sec-WebSocket-Accept`，浏览器 WebSocket 校验失败导致终端连不上。改为原样透传上游 101 全部响应头。已实测经 portal 与直连网关握手头一致。 |
| 2 | `portal/server.js` | **修复 `magpie` 进不去**：magpie key 校验成功后返回 `303 Location: /`，同域门户下浏览器被带回导航首页。新增 `rewriteLocation()`，当请求路径以 `/magpie` 开头且重定向目标为裸 `/` 时改写为 `/magpie/`。实测返回 `location: /magpie/`。 |
| 3 | `portal/server.js` | **新增容器监控 API**：`/monitor/api/stats`（`docker stats --no-stream` + `docker ps` 元数据 + `df`，2 秒缓存）、`/monitor/api/health`。 |
| 4 | `portal/monitor.html` | **新增容器监控页**：`/monitor`，深色风格，每 3 秒刷新，展示容器数/CPU/内存/PID 汇总表 + 磁盘占用，同域复用分享链接鉴权。 |
| 5 | `portal/index.html` | **接上 3 个快捷入口**：容器监控 → `/monitor`、文件浏览器 → `/file-share/`、Shell 网站 → `/term/`；VPN 代理保持「待接入」占位（真实地址待用户提供）。 |
| 6 | `docs/文件浏览器挂载方案.md` | **新增**：现状梳理 + 方案 A（数据目录放内容，推荐）/ B（宿主只读挂载 `:ro`）/ C（挂载点聚合）+ 权限/安全约束 + 快速命令。 |
| 7 | `CHANGELOG.md` | **新增**：本变更记录文件。 |

### 验证结果

- `/monitor/api/stats` → HTTP 200，返回 `workbuddy-devbox` 实时 CPU 0.34% / 内存 1.24GiB(1.01%) / PID 131 / 磁盘 3% 等。
- `/monitor` → HTTP 200，7322 字节。
- `/term/ws` 带 `devbox_auth` cookie → HTTP 101，`sec-websocket-accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=`（与直连网关一致）。
- `/magpie/?k=<key>` → HTTP 303 `location: /magpie/` + `set-cookie: magpie_web_3430=...`。
- 导航页 3 张快捷卡片 `path` 均为真实地址。

### 登录提示
DevBox 服务首次登录：`dev` / `<deploy-time-generated>`（root：`<deploy-time-generated>`，原始明文已脱敏）。分享链接 sharecode 必须保留。

---

## 2026-12-02 · 导航页接入 DevBox 全部服务并公网反代发布（commit `ee655a7`）

**背景**：用户要求把 AI DevBox 里的服务全部放进导航页并公网可访问。

- 导航页改为 6 张 DevBox 在线卡片（控制台 / Web 终端 / 文件共享 / DSH / Magpie / 网关登录）+ 4 张快捷入口占位。
- 发布形态从「纯静态页」升级为 **Node 反向代理应用**：`/` 返回导航页，其余路径同域透传到 DevBox 网关 `127.0.0.1:8080`，支持 WebSocket。
- 修复 DSH/Magpie 401：把公网域名加入 `DEVBOX_EXTRA_TRUSTED_HOSTS`，`PUBLIC_URL/DSH_PUBLIC_URL/MAGPIE_WEB_URL` 指向公网域名；DSH token / Magpie key 由服务端实时读取注入页面（`__DSH_TOKEN__` / `__MG_KEY__`），避免容器重启后链接失效。
- 全部改动提交推送到 `deploy/workbuddy`；devbox 由 supervisor 保持自启动。

---

## 2026-12-02 · 将 ai-devbox 封装为 supervisord 自启动服务（commit `7e8c57b`）

**背景**：用户要求基于 `ai-devbox` 建 `deploy/workbuddy` 分支，拉取 devbox Docker 并封装进发布服务，托管到沙箱 supervisord。

- 克隆 `zeek-zhao/ai-docker`，基于 `ai-devbox` 新建 `deploy/workbuddy`，用 `zeek.zhao / zeek.zhao@foxmail.com` 身份提交并推送。
- 拉取 `ghcr.io/zeek-zhao/devbox:latest`。
- 新增 `scripts/start-devbox.sh`：等 dockerd 就绪 → 校验/拉镜像 → 清理残留 → 前台运行容器；映射 Web `8080`、SSH `2222`，数据挂 `solutions/devbox/data`。
- 新增 `supervisor/devbox.conf`，安装到 `/usr/local/share/supervisor/`（主配置 `[include]` 已含该目录），program `workbuddy-devbox` 开机自启。
- 新增 `README.md` 记录部署说明。
- 凭据（TOKEN）全程走环境变量注入，不落盘、不进提交历史。

---

## 凭据与敏感信息处理约定

- GitHub TOKEN、分享码 sharecode 等仅用于本地操作，**不写入仓库任何文件**。
- 脚本中默认口令（原明文已脱敏，见 `start-devbox.sh`）仅供联调，长期/公网使用须以环境变量 `DEV_PASSWORD` / `ROOT_PASSWORD` 注入强口令后更新线上。
