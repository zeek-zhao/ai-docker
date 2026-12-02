# =============================================================================
# Caddyfile（workbuddy 增量覆盖版）—— devbox 单端口统一反代 + VPN
# 基于 solutions/devbox/config/caddy/Caddyfile v1.0，新增 /vless/* 路由。
# 文档编号：NT-001-wb · 分支：deploy/workbuddy · 维护人：zeek.zhao
# 路由：/_auth 登录 → forward_auth 统一会话 → / /term / /file-share / /dsh / /magpie
#       /vless/*（免 web 会话鉴权，交 Xray UUID 校验）→ 127.0.0.1:10000
# =============================================================================
{
	admin off
}

:8080 {
	encode zstd gzip

	route {
		# 登录/登出页直连 auth-gate（免鉴权区）
		@auth_free path /login /logout
		handle @auth_free {
			reverse_proxy 127.0.0.1:9090
		}

		# 登录/登出（兼容别名）
		handle_path /_auth/* {
			reverse_proxy 127.0.0.1:9090
		}

		# Magpie 网关 OpenAI 兼容 API 直通（免网页登录，认证交 magpie 自身）
		handle /v1/* {
			reverse_proxy 127.0.0.1:3425 {
				header_up Host 127.0.0.1:3425
			}
		}

		# ---------- VPN: VLESS-WS 入口（主，兼容所有客户端）----------
		# 必须置于 forward_auth 之前：VPN 客户端（Clash Meta/v2rayN）无法携带 devbox 网页会话 cookie，
		# 若被 forward_auth 拦截会 302 到 /login 返回 HTML，客户端握手失败。鉴权交给 Xray 的 UUID。
		# WebSocket 被所有客户端原生支持，path 用 /vws 与 XHTTP 分流；sharecode 走 query 穿过发布网关。
		handle /vws {
			reverse_proxy 127.0.0.1:10001
		}
		handle /vws/* {
			reverse_proxy 127.0.0.1:10001
		}

		# ---------- VPN: VLESS-XHTTP 入口（兼容回退）----------
		# XHTTP 的 stream-up/stream-down 经本发布网关会超时，仅 auto/默认模式可用；保留给已导入的旧客户端。
		handle /vless {
			reverse_proxy 127.0.0.1:10000
		}
		handle /vless/* {
			reverse_proxy 127.0.0.1:10000
		}

		# 统一登录态会话鉴权
		forward_auth 127.0.0.1:9090 {
			uri /verify
		}

		# /term → ttyd Web 终端
		redir /term /term/ 308
	redir /file-share /file-share/ 308
	handle /term/* {
			reverse_proxy 127.0.0.1:7681
		}

		# /file-share → filebrowser
		handle /file-share/* {
			reverse_proxy 127.0.0.1:8081
		}

		# /dsh → DSH Web
		handle_path /dsh/* {
			@dsh_disabled not file /run/devbox/dsh/enabled
			respond @dsh_disabled "DSH 未启用（compose: ENABLE_DSH=1）" 503
			reverse_proxy 127.0.0.1:3081 {
				header_up Host 127.0.0.1:3081
				header_up Origin http://127.0.0.1:3081
			}
		}

		# /magpie → Magpie 面板
		handle_path /magpie/* {
			@magpie_disabled not file /run/devbox/magpie/enabled
			respond @magpie_disabled "Magpie 未启用（compose: ENABLE_MAGPIE=1）" 503
			reverse_proxy 127.0.0.1:3430 {
				header_up Host 127.0.0.1:3430
				header_up Origin http://127.0.0.1:3430
				header_up Referer http://127.0.0.1:3430/
			}
		}

		# magpie 面板 XHR 分流
		@magpie_api {
			path /api/*
			header_regexp Referer "/magpie(/|$)"
		}
		handle @magpie_api {
			reverse_proxy 127.0.0.1:3430 {
				header_up Host 127.0.0.1:3430
				header_up Origin http://127.0.0.1:3430
				header_up Referer http://127.0.0.1:3430/
			}
		}

		# / → HomePage 导航首页（兜底，必须置于 route 末位）
		@dsh_xhr {
			not path /term* /file-share* /v1/* /vless* /vws* /dsh/* /magpie* /_auth* /login /logout /api/*
			header_regexp Referer "/dsh(/|$)"
		}
		handle @dsh_xhr {
			reverse_proxy 127.0.0.1:3081 {
				header_up Host 127.0.0.1:3081
				header_up Origin http://127.0.0.1:3081
				header_up Referer http://127.0.0.1:3081/dsh/
			}
		}
		handle {
			reverse_proxy 127.0.0.1:3000 {
				header_up Host 127.0.0.1:3000
			}
		}

		respond 404
	}
}
