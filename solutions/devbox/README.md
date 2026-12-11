# devbox（退役中 · 仅保留 Magpie 构建物）

v19 RF devbox 拆分（IMG-LAYER-002）后本方案退役：

- 基座/服务面/部署编排面 → `solutions/dvbox-ssh`（镜像 `ghcr.io/zeek-zhao/dvbox-ssh`）
- Tailscale sidecar → `solutions/dvbox-ts`（镜像 `ghcr.io/zeek-zhao/dvbox-ts`）
- DSH 应用层 → `solutions/devbox-dsh`（镜像 `ghcr.io/zeek-zhao/devbox-dsh`）
- 历史文档（v13–v18 过程记录/验收报告）→ `solutions/dvbox-ssh/docs/devbox-archive/`

本目录仅保留 **Magpie 自研构建物**（`magpie/`、构建清单引用的 `tools/build/gen-magpie-plugin-list.sh` 已随拆分迁出——
由独立分支接管 Magpie 镜像构建与 CI，接管完成后本目录整体删除）。
