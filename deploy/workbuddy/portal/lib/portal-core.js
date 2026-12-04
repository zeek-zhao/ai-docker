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
  // 仅允许站内相对路径，避免开放重定向
  function safeNext(next) {
    if (typeof next === 'string' && next.startsWith('/') && !next.startsWith('//')) return next;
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
      if (i > 0) out[seg.slice(0, i).trim()] = decodeURIComponent(seg.slice(i + 1).trim());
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
  return {
    signSession, verifySession, safeEqualStr, validSubToken,
    safeNext, upstreamPath, parseCookies, csrfToken, csrfValid,
  };
}

module.exports = { createPortalCore };
