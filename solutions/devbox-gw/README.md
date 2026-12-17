# devbox-gw —— Tailscale sidecar 方案

> 定位见 REQ-005 设计文档（仓库根 docs/）与 GAP-005 差距登记；本文为方案内 README
> （docs/规范/16 §10 G-07 交付，2026-12-15）。基座在 `solutions/devbox-ssh`（本镜像 FROM
> devbox-ssh:ssh，digest 固定），DSH 应用层在 `solutions/devbox-dsh`。

## 1 定位

Tailscale sidecar：与主容器共享网络栈（宿主栈形态写法乙——主容器 devbox-dsh 以
`network_mode: "service:devbox-gw"` 挂接本容器，端口发布写在本容器侧）；
本镜像内嵌 tailscaled/tailscale CLI、serve 配置与 common/ts 工具链、凭证库。

## 2 目录结构

| 路径 | 说明 |
|---|---|
| `config/ts-serve.json` | serve 文件轨配置（443→127.0.0.1:8000；AllowFunnel false；容器内挂载消费） |
| `config/ts-serve.example.json` | 上件的占位契约模板（端口/回源值以 `<...>` 占位） |
| `deploy-state.yaml.example` | 独立部署 env 样例（真实 .env 不入库） |
| `docker-compose.yml` | **独立部署样例（非宿主编排事实源）**——写法甲样例：本容器 `network_mode: "container:${UPSTREAM_CONTAINER:?...}"`（v28-P0″：取消幻影默认值，必须显式指定在役容器精确名），端口全部由主容器栈发布；宿主栈正式编排事实源为 `solutions/devbox-dsh/docker-compose.yml`（写法乙）。两形态统一随 REQ-004 裁决（GAP-005 GAP-05） |
| `dockerfiles/Dockerfile.gw` | 镜像定义（COPY common-ts / credentials 两层，见 §3） |
| `dockerfiles/ts-entrypoint.sh` | 容器入口（初始化→up→serve→调度） |
| `layered/config/layers.yaml` | 分层清单（copy_entries：context/common-ts/ + context/credentials/） |
| `layered/verify.sh` | 镜像内校验壳 |
| `scripts/build.sh` | 构建入口薄壳（委托 `common/layered-image-build/scripts/build-layer.sh`；负责把 common/ts 与 credentials.sh staging 进 `layered/context/`——该目录为构建暂存，**不入库**，见 layered/.gitignore） |
| `tools/runtime/ts-cleanup.sh` | 主机名清理工具（API Key 驱动） |
| `tools/runtime/ts-extract-hosts.sh` | extract-hosts 薄壳（本体已下沉 `common/ts/extract-hosts.sh`） |
| `tests/` | 入口 `run-tests.sh` + 4 个 bats（§6）+ `bin/` mock 垫片 |

## 3 构建与 common/ts 接入（TS-04，commit e5cb647）

```
LAYER=ts bash scripts/build.sh
  ├─ staging：common/ts/ → layered/context/common-ts/（10 件，含可执行位）
  ├─ staging：common/config/credentials.sh → layered/context/credentials/credentials.sh（KEY-03）
  └─ 内容寻址：引擎 hash.sh → tag devbox-gw:ts-<hash12>（实测 ts-937a612dc7f8）
Dockerfile.gw：
  COPY context/common-ts/  /opt/devbox/common/ts/
  COPY context/credentials/credentials.sh /opt/devbox/common/config/credentials.sh
  ENV PATH=/opt/devbox/common/ts:$PATH
```

- 运行期统一走**镜像内副本**：入口/工具调用点不再引用构建机路径；
  `tools/runtime/ts-extract-hosts.sh` 为薄壳，转发 `/opt/devbox/common/ts/extract-hosts.sh`。
- 遗留：真镜像构建与 hadolint 校验待 CI（本链无 docker build 权限，已登记）；
  `devbox-gw-build.yml` workflow paths 未含 `common/ts/**`（超出本链权限，已登记待 CI 域）。

## 4 凭证注入链（KEY-03，commit 5f254bd；对齐 common/config/credentials.sh）

| 凭证 | 三级通道（env 优先） | 说明 |
|---|---|---|
| TS_AUTHKEY（入口 up） | `TS_AUTHKEY` → `TS_AUTHKEY_FILE` → `~/.config/devbox/tailscale-authkey`（`cred_channel_get`） | env 优先；文件路径经变量注入；零硬编码 |
| API Key（cleanup） | `TAILSCALE_API_KEY`（登记名）→ `cred_ts_api_key`（`TS_API_KEY` → `TS_API_KEY_FILE`）→ `$KEY_FILE` 文件兜底 | 归一名走 `common/config/credentials.sh` 便捷封装；库缺失时文件兜底并告警 |

- 验收：`tests/ts-credentials.bats` 9 用例（含 secret-scan：方案内零真实凭证值、
  零裸凭证变量默认值）；容器内库路径 `/opt/devbox/common/config/credentials.sh`。
- compose 注入面：`TS_AUTHKEY` 经 `.env`（`deploy-state.yaml.example` 口径）传入，不入库。

## 5 serve 机制现状（双轨并存，GAP-06 待镜像升版裁决）

- 文件轨：`config/ts-serve.json`（入口挂载消费，本镜像机制）。
- CLI 轨：宿主栈 v20-P1 注记——tailscale 1.104.x 起文件机制失效，serve 改部署后钩子
  CLI 设置、配置持久化 tailscale-state 卷。
- 裁决前两轨各自有效、不互删；单轨化随下一镜像升版批次（GAP-005 GAP-06）。

## 6 测试

```
bash tests/run-tests.sh        # 29 用例（2026-12-15 全绿）
  ├─ ts-common.bats       9  （工具/secret-scan）
  ├─ ts-entry.bats        4  （入口链）
  ├─ ts-credentials.bats  9  （凭证三级链，KEY-03）
  └─ ts-lan.bats          7  （TL1 镜像冒烟独立跑；TL2–TL7 需宿主栈/真机第二台
                              TS 设备，环境性 SKIP——集成用例不声称通过）
```

镜像/CI 冒烟只跑 TL1 口径（REQ-005 §4.1/§4.2）；ts-lan.bats 自 devbox-dsh/tests 迁入
（GAP-02，git mv 保历史，commit e5cb647）。

## 7 差距与归属注记（GAP-005 互引）

| 差距 | 现状 | 归属 |
|---|---|---|
| GAP-01 渲染函数迁移 | 函数本体仍在上游 devbox-ssh（gen-homepage-yaml/gen-services-md），宿主 70-tailscale.sh 直调 | T-19 域（需求方批示），本链未实施 |
| GAP-05 compose 形态 | 本文 §2 已落「独立部署样例」降格声明；形态统一待 REQ-004 | 本方案域（部分完成） |
| GAP-08 方案内 docs 族 | 本 README 承载方案内文档职能；独立成族 vs 并入 devbox-ssh 文档族互引，待 K-2 拍板（docs/规范/16 §10.1）后决定，当前不建 docs/ 目录 | 待确认（K-2） |
| GAP-02 tests 归属 | 已迁入 `tests/`（见 §6） | 已完成（TS-04） |

## 修订历史

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-15 | 首版：定位/结构/构建接入（TS-04）/凭证链（KEY-03）/serve 双轨/测试矩阵/GAP 互引（docs/规范/16 §10 G-07） |
