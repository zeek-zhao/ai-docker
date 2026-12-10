'use strict';
// P1-7：门户核心纯逻辑（无 I/O、依赖注入）——供 server.js 与单测共用同一份真实实现。
// 工厂接收凭证/配置，返回一组纯函数；测试用固定值注入，生产用 loadCreds() 结果注入。
// 不引入任何测试框架或外部依赖。
const crypto = require('crypto');

function createPortalCore({ secret, portalUser, maxAgeSec, subToken }) {
  // 会话签发：payload = base64url(json).base64url(hmac-sha256)，防篡改、带过期
  function signSession(user) {
    const payload = Buffer.from(JSON.stringify({ u: user, exp: Date.now() + maxAgeSec * 1000 })).toString('base64url');
    const sig = crypto.createHmac('sha256', secret).update(payload).digest('base64url');
    return payload + '.' + sig;
  }
  // 会话校验：常量时间签名比较 + 过期 + 用户一致性
  function verifySession(token) {
    if (!token || typeof token !== 'string') return null;
    const parts = token.split('.');
    if (parts.length !== 2) return null;
    const [payload, sig] = parts;
    const expect = crypto.createHmac('sha256', secret).update(payload).digest('base64url');
    const a = Buffer.from(sig), b = Buffer.from(expect);
    if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
    try {
      const data = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
      if (!data.exp || data.exp < Date.now()) return null;
      if (data.u !== portalUser) return null;
      return data.u;
    } catch (_) { return null; }
  }
  // P1-2：通用常量时间字符串比较；长度不等时做等长哑比较弱化长度侧信道。
  function safeEqualStr(a, b) {
    const x = Buffer.from(String(a == null ? '' : a));
    const y = Buffer.from(String(b == null ? '' : b));
    if (x.length !== y.length) {
      crypto.timingSafeEqual(Buffer.alloc(32), Buffer.alloc(32));
      return false;
    }
    return crypto.timingSafeEqual(x, y);
  }
  // 订阅 token 常量时间校验
  function validSubToken(url) {
    const got = url.searchParams.get('sub') || '';
    return safeEqualStr(got, subToken);
  }
  // W3-3：仅允许站内相对路径，避免开放重定向（/\evil.com、//evil、/%00//x、http://evil 全回落 /）
  // 先归一化用于判定：反斜杠→/、百分号解码、去控制字符（含 \t\r\n）；N5 起判定通过后返回归一化串 probe
  // （返回值与判定口径一致，避免"按归一化判定却返回原串"的语义不一致）。
  function safeNext(next) {
    if (typeof next !== 'string') return '/';
    let probe = next.replace(/\\/g, '/');
    try { probe = decodeURIComponent(probe); } catch (_) { /* F4：非法编码保留原样，仍按后续规则判定 */ }
    probe = probe.replace(/[\x00-\x1F\x7F]/g, '');
    if (probe.startsWith('/') && !probe.startsWith('//') && !probe.includes(':')) return probe;
    return '/';
  }
  // 反代路径映射
  function upstreamPath(pathname, search) {
    if (pathname === '/devbox-home' || pathname === '/devbox-home/') return '/' + (search || '');
    return pathname + (search || '');
  }
  function parseCookies(header) {
    const out = {};
    (header || '').split(';').forEach((seg) => {
      const i = seg.indexOf('=');
      if (i > 0) {
        const raw = seg.slice(i + 1).trim();
        try { out[seg.slice(0, i).trim()] = decodeURIComponent(raw); } catch (_) { out[seg.slice(0, i).trim()] = ''; } // F4：非法编码返回空值
      }
    });
    return out;
  }
  // P1-3：CSRF token = HMAC(secret, nonce)
  function csrfToken(nonce) {
    return crypto.createHmac('sha256', secret).update('wb-login-csrf-v1:' + nonce).digest('base64url');
  }
  function csrfValid(cookieHeader, tokenFromForm) {
    const nonce = parseCookies(cookieHeader)['wb_csrf'] || '';
    if (!nonce || !tokenFromForm) return false;
    return safeEqualStr(tokenFromForm, csrfToken(nonce));
  }
  // W4/R2：HTML 文本上下文转义——防配置值（UUID/分享码/token 等）注入 HTML。
  function escapeHtml(v) {
    return String(v == null ? '' : v)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }
  // W4/R2：JS 单引号字符串上下文转义——防注入 <script> var X='__V__' 场景。
  //   转义反斜杠/单引号/换行/回车/行分隔符/段落分隔符，并把 </ 拆开避免提前闭合 script。
  function escapeJsStr(v) {
    return String(v == null ? '' : v)
      .replace(/\\/g, '\\\\').replace(/'/g, "\\'")
      .replace(/\n/g, '\\n').replace(/\r/g, '\\r')
      .replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029')
      .replace(/<\//g, '<\\/');
  }
  return {
    signSession, verifySession, safeEqualStr, validSubToken,
    safeNext, upstreamPath, parseCookies, csrfToken, csrfValid,
    escapeHtml, escapeJsStr,
  };
}

// W5/R5：登录失败限流器（纯逻辑，注入时钟便于单测；零外部依赖）。
//   nowFn() 返回毫秒时间戳，生产传 Date.now，测试传可控假时钟。
function createLoginLimiter({ maxFails = 5, windowMs = 5 * 60 * 1000, nowFn = Date.now } = {}) {
  const fails = new Map();
  const key = (ip, user) => String(ip) + '\u0000' + String(user);
  function isLocked(ip, user) {
    const k = key(ip, user), rec = fails.get(k);
    if (!rec) return false;
    const now = nowFn();
    if (rec.lockedUntil && now < rec.lockedUntil) return true;
    if (now - rec.firstAt >= windowMs) { fails.delete(k); return false; }
    return false;
  }
  function noteFail(ip, user) {
    const k = key(ip, user), now = nowFn();
    let rec = fails.get(k);
    if (!rec || now - rec.firstAt >= windowMs) rec = { fails: 0, firstAt: now, lockedUntil: 0 };
    rec.fails += 1;
    if (rec.fails >= maxFails) rec.lockedUntil = now + windowMs;
    fails.set(k, rec);
  }
  function clear(ip, user) { fails.delete(key(ip, user)); }
  // 锁定剩余毫秒（未锁定返回 0）：供登录页展示"请 X 分钟后再试"，与凭证错误提示区分
  function lockedFor(ip, user) {
    const rec = fails.get(key(ip, user));
    if (!rec || !rec.lockedUntil) return 0;
    const now = nowFn();
    return now < rec.lockedUntil ? rec.lockedUntil - now : 0;
  }
  function sweep() {
    const now = nowFn();
    for (const [k, rec] of fails) {
      if (now - rec.firstAt >= windowMs && (!rec.lockedUntil || now >= rec.lockedUntil)) fails.delete(k);
    }
  }
  return { isLocked, noteFail, clear, lockedFor, sweep, _size: () => fails.size };
}

// R35：DevBox 网关（Caddy:8080）在 ENABLE_TLS=1（默认）时只接受 HTTPS（自签证书），
// portal 必须用 https 反代，否则 Caddy 回 400「Client sent an HTTP request to an HTTPS server.」。
// 纯函数：给定上游端口与 TLS 开关，决定该端口应使用的传输协议。
//   - Caddy 网关端口（默认 8080，由 UPSTREAM_PORT 传入）：TLS 开→https，关→http
//   - VPN WS 直连端口（10001，Xray 明文）：恒为 http，不受 TLS 开关影响
function upstreamProtocol({ port, caddyPort, enableTls }) {
  const sameAsCaddy = String(port) === String(caddyPort);
  return sameAsCaddy && enableTls ? 'https' : 'http';
}

module.exports = { createPortalCore, createLoginLimiter, upstreamProtocol };
