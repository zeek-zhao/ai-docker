# syntax=docker/dockerfile:1
# =============================================================================
# Dockerfile —— devbox-ssh 配置层镜像（v4 · SP-DVBOX-004 / IMG-LAYER-001）
# FROM base 层固定内容寻址标签（build-layer.sh 以 BASE_LAYER_TAG 注入，禁浮动别名）。
# 内容：入口脚本/entrypoint.d/tools/tests/compose/config/render-config + 目录准备
#       + versions.json（v4：无 DSH/Magpie/console）+ ENV/EXPOSE/ENTRYPOINT。
# 变更面仅本层 → base 层不动（哈希 SKIP），重建秒级。
# =============================================================================
ARG BASE_LAYER_TAG=devbox-ssh-base:latest
FROM ${BASE_LAYER_TAG}

ENV LANG=zh_CN.UTF-8

# ── Git 全局预设（运行时可被渲染产物 ~/.gitconfig 覆盖）──
COPY config/gitconfig /etc/gitconfig

# ── tmuxs（TD-009 鼠标默认开启的用户覆写层）──
COPY config/tmux/tmuxs /usr/local/bin/tmuxs
COPY config/tmux/tmux.conf.local /etc/skel/.tmux.conf.local

# ── 配置与启动入口（v4：无 config/dsh）──
COPY config/vpn/Caddyfile /etc/devbox/caddy/Caddyfile
COPY config/homepage/ /opt/homepage/config/
# v20-AC：values.* 退役，manifest 模板层保留
COPY config/manifest.yaml /opt/devbox/config/
COPY config/vpn/ /opt/devbox/config/vpn/
COPY config/devbox/ /opt/devbox/config/devbox/
COPY config/templates/ /opt/devbox/config/templates/
# v20-AC：唯一配置源模板随镜像（values.* 退役）
COPY devbox-ssh-config.yaml.example /opt/devbox/devbox-ssh-config.yaml.example
COPY config/zsh/ /opt/devbox/config/zsh/
COPY tools/ /usr/local/share/devbox/tools/
COPY tools/runtime/*.sh tools/runtime/*.js tools/ops/*.sh /usr/local/bin/
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY entrypoint.d/ /usr/local/bin/entrypoint.d/
COPY docker-compose.yml /opt/devbox/compose.yaml
COPY tests/ /usr/local/share/devbox/tests/
COPY scripts/render-config/bin/render-config /usr/local/bin/render-config

# ── 权限与目录准备 ──
RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/entrypoint.d/*.sh \
      /usr/local/bin/ttyd /usr/local/bin/filebrowser \
      /usr/local/bin/caddy /usr/local/bin/auth-gate \
 && chmod +x /usr/local/bin/*.sh /usr/local/bin/entrypoint.d/*.sh 2>/dev/null || true \
 && chmod 0755 /usr/local/bin/xray /usr/local/bin/render-config /usr/local/bin/tmuxs \
 && mkdir -p /etc/devbox/xray /etc/devbox/caddy /run/devbox /run/wb-config \
             /home/dev/.config/devbox /home/dev/.ssh /home/dev/data \
 && chmod 755 /home/dev/data \
 && chown -R dev:dev /home/dev/.config/devbox /home/dev/.ssh 2>/dev/null || true

# ── 版本清单（v4：组件边界记录）──
RUN BASE_REF="${BASE_LAYER_TAG}" BD="$(date -u +%FT%TZ)" python3 - <<'PY'
import json, os
p = "/opt/devbox/versions.json"
json.dump({
    "image": "devbox-ssh",
    "base_ref": os.environ.get("BASE_REF", ""),
    "built_at": os.environ.get("BD", ""),
    "components": {
        "dsh": "removed", "magpie": "removed", "console": "removed",
        "tailscale": "moved-to-devbox-ts",
    },
}, open(p, "w"), ensure_ascii=False, indent=2)
os.chmod(p, 0o644)
PY

# ── 运行时默认（compose 可覆盖）──
ENV ENABLE_VPN=0 VLESS_PORT=10000 VLESS_WS_PORT=10001 \
    DEVBOX_CONFIG_DIR=/opt/devbox/config WB_CONFIG_DIR=/run/wb-config \
    WEB_PORT=8000 SSH_PORT=2222
EXPOSE 22 8000 10000 10001
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
