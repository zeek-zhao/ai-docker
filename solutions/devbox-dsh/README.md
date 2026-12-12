# devbox-dsh —— DSH 应用层方案

v19 RF devbox 拆分：`devbox` 旧方案退役，DSH 差量收敛到本目录；基座/服务面/部署编排面在 `solutions/devbox-ssh`，Tailscale sidecar 在 `solutions/devbox-ts`。

**镜像依赖链（彼此只能有镜像依赖）**：

```
devbox-ssh (core→toolchain→base→ssh)
   └─ devbox-ts   :FROM devbox-ssh:ssh (digest 固定)
   └─ devbox-dsh :FROM devbox-ssh:ssh (digest 固定)
```

- 本目录只放 DSH 差量：`60-dsh/45-gw/70-tailscale` 钩子真身（覆盖基线桩）、
  `90-smoke` 全探测覆盖版、DSH 配置（cordis/patch/settings/plugin-sources）、
  两容器 compose（v20 D2 起 magpie 面板/网关改走 magpie-gw 栈，kit values 注入
  `magpie_gw.{url,usage_key,panel_base}`；兼容模式保留内嵌路径）、bats 全套、DSH 专属工具。
- CI：`devbox-dsh-build.yml`（构建 + verify 门禁 + 滚动别名 + retention）。
- 镜像：`ghcr.io/zeek-zhao/devbox-dsh:{dsh-<hash12>,latest,<yyyyMMdd-HHmm>}`。
- 本地构建：`bash scripts/build.sh`（或 `LAYER=dsh bash scripts/build.sh`）。
- 校验：`bash layered/verify.sh dsh <tag>`。
