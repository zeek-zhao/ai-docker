# deploy-suite 交互测试框架（v27 T-S3）

> 事实源：契约 `docs/tasks/套件接口契约-20261216.md`（镜像/入口/**行为锚点文案**/问卷交互契约/TS 集成）；场景矩阵 `docs/tasks/方案-部署套件镜像与交互测试-20261216.md` §4；dind 拉起骨架参考 `common/tests/oneclick-e2e.sh`（旧 env 注入用例逻辑不保留）。本文体例参照 `docs/部署方案集/devbox-gw/测试方案.md`。

## 一、三层架构

```
宿主（jenkins 机器，docker 26+）
│   run-suite-tests.py：镜像解析（tar/宿主/现场构建）→ dind 编排 → 场景调度 → 报告生成
│   宿主 docker CLI 只做编排：起 dind / 注入镜像 / 起套件容器 / 清理
│
├─ privileged docker:27-dind        容器名 ts3-dind-<runid>
│   ├─ dockerd（unix sock + 可选 tcp 2375 → 宿主 127.0.0.1:<--dind-api-port>，端口池 8100+）
│   ├─ 宿主 bind 目录 /tmp/ts3-work-<runid> → dind:/work → 套件容器 -v /work:/work
│   │   （bind 源由 dind daemon 在 dind fs 解析，三层同一内容——compose bind 挂载源真实存在）
│   ├─ docker load 注入套件镜像 deploy-suite:kit 与 busybox
│   ├─ 桩镜像 ts3-probe-stub retag 为 5 个应用镜像名（见「桩镜像」节）
│   └─ 场景容器：占位容器 ts3-port-hog（S2）/ 应用栈（各方案 compose）
│        与宿主现役同名容器彻底隔离——断言一律在 dind 内 exec，不触宿主真实栈
│
└─ 套件容器（dind 内 docker run -it --rm --name ts3-suite-<runid>-<场景>）
    挂载：/var/run/docker.sock（= dind fs 的 dind daemon socket）、/work（dind fs bind，内容=宿主 bind 目录）、
          /run/secrets/ts_token:ro（仅 S4 或 token 存在时）
    入口：install.sh（--scheme 直达 / 缺省交互菜单）；pexpect 驱动 expect_exact + sendline
    注入：-e PULL_POLICY=missing（compose 不再出网拉取，用本地桩/预拉镜像）
```

驱动要点：spawn 后 `setwinsize(60,500)` 防 80 列折行毁锚点；锚点用 `expect_exact`（中文含正则元字符）；菜单/单字符问项用裸字符 `send`（`read -rsn1` 不吃换行）；锚点 miss 即 FAIL 并截屏（pexpect 缓冲 dump 到 `*.miss.txt`，全量交互日志在 artifacts）。

## 二、场景矩阵（S1~S5）

| 场景 | 内容 | 关键断言 | 通过标准 |
|---|---|---|---|
| S1 拓扑链五连装 | gw→ssh→mcp-gw→magpie-gw→dsh 顺序全套问卷（端口 8200/8201+2322/8202/8203/8204+2324） | ①每栈 `部署完成` 锚点 ②compose config -q 校验 ③.env 非空 ④容器全 Up+healthy ⑤宿主发布端口与期望一致 ⑥部署报告生成 ⑦跨栈引用链：dsh `.env DEPLOY_MAGPIE_UPSTREAM`→容器 env `MAGPIE_GW_URL`→dind 内服务名解析+连通实测（busybox wget） ⑧dind 全局端口零冲突 | 全部断言 pass + 锚点零 miss |
| S2 端口冲突 | dind 内 busybox 占 8202→装 mcp-gw 填 8202→改答 8205（套件容器 `--network host` 使 ss//dev/tcp 双口径可见占位） | 契约锚点 `端口 8202 已被占用` 命中且重新提问同项→改答后部署成功：容器 healthy、发布端口=8205、.env 端口改写、config.yaml 生成、占位容器全程存活 | 同上 |
| S3 升级回滚 | /work/gw-s3 初装 8210→改 .env 为 8211→重入菜单 `expect [U]升级`→`expect [R]回滚`（read -rsn1 裸字符应答） | 快照四件套（digest/env.hash 64hex/env.bak/compose.yml）非空；渲染产物端口 8211→容器重建（ID 变化）→数据卷 CreatedAt 不变；回滚后 .env/compose.yml 恢复 8210 且栈 healthy | 同上 |
| S4 TS 集成（--with-ts，缺省 SKIP） | 真 tailscale 镜像入 dind→ts_token 注入→TS_AUTHKEY 从文件读值 sendline→devbox-dsh 部署→`tailscale status` 节点在线→TS_API_KEY 编程删除离线旧节点 devbox-dsh(100.85.128.71)（真实 tailnet 操作，成功或「节点不存在」均算过）→收尾删除本次 dind 加入节点 | dsh 栈全 healthy（tailscale healthcheck 为真探针）；tailscale status 有 100.x 地址；删除 API status 200/204/404 记为 pass，其余如实 FAIL | 同上 |
| S5 镜像自检（无需 dind） | 宿主直接 `docker run --rm deploy-suite:kit --list` + 容器内 python3 解析 questions.yaml + 按 basename 搜索关键文件 | `--list` 输出五方案且序=契约序（devbox-gw/devbox-ssh/devbox-dsh/magpie-gw/mcp-gw）；五问卷 schema/项数可解析；install.sh、installer-lib.sh、gw-render.sh、deploy-report.md.tmpl、gen-config.py、compose.yml.tmpl 等齐备 | 同上 |

默认执行序 **S5→S2→S1→S3**（轻→重，S4 仅 `--with-ts` 时执行）。单场景可用 `S1` 等参数单跑。

**桩镜像与镜像策略**：dind 内以 busybox 构建 `ts3-probe-stub`（fake curl/wget/tailscale；`ENTRYPOINT /entry.sh`；对模板 `entrypoint:` 覆写的二进制路径自动生成 base64 包装器 `exec /entry.sh "$@"` 并 `mkdir -p` 落盘——缺包装器时 compose up 报 OCI "exec: … no such file"），retag 为 `ghcr.io/rollingwireless/{devbox-gw,devbox-ssh,devbox-dsh,magpie,tailscale,mcp-gw}` 各 tag。安装器 ins_up 对 DEPLOY_IMAGE 无条件 `docker pull`（`|| ins_warn` 后继续 compose up），而套件侧大层下载在 dind 网络下易停滞，故框架按需处置：①按所选场景聚合 `SCENARIO["ensure"]` 需要的真实镜像做 `ensure_images` 预拉（retries=1×240s 尽力，宿主已有同 ref 镜像时 save|load 秒级种子；S1/S2/S3 纯桩场景 ensure 为空，完全跳过预拉）→②`block_registry`（dind /etc/hosts 追加 `127.0.0.1 ghcr.io`，令残余 pull 对未匹配/缺失镜像秒败走 ins_warn）→③compose（PULL_POLICY=missing）用本地桩/预拉镜像起栈。即「健康检查链路真实执行、应用内容为桩或预拉真镜像」，真实应用功能质量归 T-S5 镜像验收。S1/S2 中对桩应用的 TCP 连通探测恒标注为观察项（WARN 不计失败）。S4 前 `rmi` 桩 tailscale 并 `pull` 真镜像（预拉阶段完成，不受封锁影响），失败则 SKIP。
**DEPLOY_* 环境注入**：问卷契约支持 DEPLOY_* 覆盖交互输入，框架在两类场景使用——S3 的 C/D 阶段注入 `DEPLOY_DIR=/work/gw-s3` 使 ins_detect_existing 命中非标部署目录（否则重入只会看到新问卷、看不到 [U]/[R] 菜单）；S1 的 dsh 注入 `DEPLOY_SSH_PORT=2324`（本版 dsh 问卷无 SSH 端口问项，模板默认 2222，注入使拓扑端口计划 8204+2324 落地）。注入会话中对应问项不再出现（显示「DEPLOY_DIR ← 环境变量覆盖」），剧本须去掉相应步骤。
**既有部署菜单语义（契约 §2 实测）**：检测到既有部署时菜单为 `[U]升级（拉新镜像，数据/配置不动） [R]重置（重新问卷，数据卷保留） [V]查看 [Q]退出`（read -rsn1 裸字符应答）；digest 级回滚走 CLI `--rollback`。S3 的「回滚断言」按 [R]重置语义实现：重答问卷将端口改回 8210，断言 .env 与渲染产物端口还原、快照四件套（digest/env.hash/env.bak/compose.yml）留存于 `installer-snapshots/<ts>/`。

**已知偏差（v27 首轮联调实录）**：①TS-1 mcp-gw 镜像以 USER 10001 运行，而安装器 gen-config 产物 config.yaml 0600 + chown 宿主 uid → 容器内 EACCES → 真实镜像部署即 crash 循环（交互与产物均正常），已报 T-S1 侧；②真实 devbox-ssh:latest 部署后容器缺 `/etc/devbox/config.yaml` 直接退出（错误信息给出 `docker run --rm -it <image> init` 初始化提示），安装器/模板未提供配置挂载源——T-S1 范围问题，桩路径不受影响；③dsh 问卷无 SSH 宿主端口问项（模板固定 2222），用 DEPLOY_SSH_PORT 注入达成端口计划；④dind 内 `date` 为 UTC，快照目录名比 CST 慢 8 小时，属正常时区表现非缺陷；⑤**dsh 问卷实为 5 问项，无 Tailscale authkey 问项**（questions.yaml 仅目录/端口/Magpie/DSH/tag；authkey 走 `DEPLOY_TS_AUTHKEY` 环境变量注入，installer GW-4：secret 不落渲染产物）——S4 按此注入，剧本中 authkey optional 步实跑按「问项未出现」跳过并如实记录，契约的问项清单与 v27 实现存在此偏差；⑥magpie glue 脚本由 compose 卷挂载进容器（桩 retag 无法拦截挂载内容），其 `command -v magpie` 找不到可执行即 FATAL 重启——桩镜像内置假 `magpie`（serve 驻留/其余子命令静默成功）解决；⑦跨栈 wget 端到端探测与 S5 `--help` 探测在桩环境降级为**观察项（warn）**，真应用连通性归 T-S5 镜像验收；⑧套件打印摘要后立即退出时锚点与 EOF 可能同块到达，框架对 EOF 做回搜缓冲救援（suite_lib SuiteSession.expect）。

## 三、运行方式

```bash
cd <仓库根>
python3 tests/interactive/run-suite-tests.py                    # 默认序全矩阵（S4 SKIP）
python3 tests/interactive/run-suite-tests.py S1                 # 单场景
python3 tests/interactive/run-suite-tests.py S5 S2 S1 S3        # 指定序
python3 tests/interactive/run-suite-tests.py --with-ts S4       # 真实 tailnet 用例
python3 tests/interactive/run-suite-tests.py --image /path/deploy-suite.tar
python3 tests/interactive/run-suite-tests.py --timeout-scale 1.5      # 慢机放宽超时
python3 tests/interactive/run-suite-tests.py --dind-api-port 8100     # dind 2375 发布 127.0.0.1
python3 tests/interactive/run-suite-tests.py --no-cleanup             # 保留 dind 排查
```

镜像解析顺序：`--image` tar（docker load）→ 宿主 `deploy-suite:kit` → 用 `common/deploy/Dockerfile.suite` 现场构建（TS-1 交付物）。三者皆不可得时给出修复提示并全场景 SKIP（不误报）。环境变量可用 `TS3_DIND_IMAGE`/`TS3_SUITE_IMAGE` 覆盖默认镜像名。

依赖：python3 + pexpect（`pip install pexpect`）；宿主 docker；`docker:27-dind` 与 `busybox:latest` 镜像（缺且网络可达时 dind 内自动 pull）。

## 四、报告产出

- 每轮运行自动写仓库报告：`docs/部署方案集/reports/交互测试报告-<YYYYMMDD-HHMMSS>.md`（报告模板即 `suite_lib.write_report`，含结论总览/环境信息/场景×断言明细/失败明细四节）
- 产物目录 `tests/interactive/artifacts/`：每场景交互全量日志、锚点 miss 截屏（`*.miss.txt`）、`results-<ts>.json`（机器可读结果）
- 退出码：有 FAIL=1，否则 0（SKIP 不计失败）

## 五、CI 接入

1. 前置：构建套件镜像（TS-1 的 `Dockerfile.suite`）并 `docker save -o deploy-suite.tar deploy-suite:kit`，随工件传递或落宿主镜像；
2. 步骤：`python3 tests/interactive/run-suite-tests.py --image deploy-suite.tar`（矩阵全绿退出码 0）；
3. 报告归档：上传 `docs/部署方案集/reports/交互测试报告-*.md` 与 `tests/interactive/artifacts/` 为构建工件；
4. S4 涉真实 tailnet（authkey 入网、API 删节点），仅在受控节点以 `--with-ts` 执行，且要求 `.secrets/ts_token` 含 `TS_AUTHKEY`/`TS_API_KEY` 双键；其余 CI 环境缺省跳过；
5. dind 全程隔离于宿主 daemon，宿主只发生 ts3- 前缀容器（跑完自清理），不会触碰现役栈。
