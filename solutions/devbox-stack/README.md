# devbox-stack —— 一栈式部署套件（kit）

> IMG-LAYER-002 · E2-A3 · v0.4（2026-12-11）
> 定位：唯一部署形态的编排清单 + 两阶段 installer + Stack 展示页。
> 只编排既有方案（引用 `solutions/<方案>/` 的 compose/caddy），不复制实现。

## 结构

| 路径 | 说明 |
|---|---|
| `manifest.yaml` | 编排清单：values 契约（必填/缺省）、服务引用、健康门禁、Stack 页 URL 模板 |
| `Dockerfile` | kit 镜像（FROM docker:27-cli + bash/python3/py3-yaml/openssl），构建上下文=仓库根 |
| `installer/entry.sh` | kit 入口：`config`（阶段①）/ `deploy`（阶段②）分发 |
| `installer/config.sh` | 阶段①：读 values → 渲染 .env（600）→ 落位方案材料 → compose 校验 → config-summary.json |
| `installer/deploy.sh` | 阶段②：compose up -d → 健康门禁（未过=非零退出）→ 渲染 stack-state.json → 起 Stack 页 :8090 |
| `stack-page/index.html` | Stack 展示页（单文件，读 stack-state.json 渲染） |
| `tests/config.bats` | S1 manifest 契约（纯静态）+ S2–S5 config 渲染契约（kit 镜像内） |

## 用法（宿主机两阶段）

```bash
# 阶段① 配置（不拉镜像不建容器）
mkdir -p <目标目录>/work
docker run --rm --user "$(id -u):$(id -g)" \
  -v <目标目录>/work:/stack/work -v <values目录>:/stack/values:ro \
  ghcr.io/zeek-zhao/devbox-stack:kit config

# 阶段② 部署（需 docker.sock）
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -e KIT_IMAGE=ghcr.io/zeek-zhao/devbox-stack:kit \
  -v <目标目录>/work:/stack/work \
  ghcr.io/zeek-zhao/devbox-stack:kit deploy

# Stack 页：http://<宿主IP>:8090/
```

values.yaml（`/stack/values/values.yaml`）：

```yaml
TS_AUTHKEY: tskey-auth-…   # 必填（Tailscale 预授权密钥）
LAN_IP: 10.0.0.5           # 必填（局域网 :8000 发布地址）
WEB_KEY: auto              # 可选，auto/留空=自动生成
GK_DEPLOY: auto            # 可选
GK_USAGE: auto             # 可选
GK_DEV: auto               # 可选
TS_HOSTNAME: magpie-ts     # 可选
MAGPIE_IMAGE: ghcr.io/zeek-zhao/magpie:stable          # 可选
GATEWAY_IMAGE: ghcr.io/zeek-zhao/magpie-gw:gw          # 可选
GATEWAY_IMAGE_DIGEST: ""   # 可选（CI 内容锚点）
```

## CI（.github/workflows/devbox-stack-ci.yml）

validate（bash -n + manifest + bats S1）→ build-kit → e2e-kit（bats S2–S5 + 真实两阶段
部署临时栈 + 网关/Stack 页探针）→ push-kit（main/dispatch：`kit-<short7>` / `kit-<时间>` /
`kit` 三 tag + GC 保留 3）。e2e 未过不推 tag（红不入库）。

## 修订历史

| 日期 | 版本 | 说明 |
|---|---|---|
| 2026-12-11 | v0.4 | 首版：A 阶段仅收编 magpie-gw；两阶段 installer + Stack 页 + CI |
