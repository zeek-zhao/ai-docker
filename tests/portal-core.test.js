'use strict';
// P1-7：门户核心纯逻辑单测（Node 内置 assert，零框架、零容器）。
// 直接 require 生产模块 lib/portal-core.js，用固定测试凭证注入，测的是真实实现。
// 覆盖：会话签发/校验（过期、篡改、用户不符）、订阅 token 常量时间校验、
//       safeNext 开放重定向、upstreamPath 路径映射、CSRF、safeEqualStr。
// 运行：node tests/portal-core.test.js
const assert = require('assert');
const crypto = require('crypto');
const { createPortalCore } = require('../deploy/workbuddy/portal/lib/portal-core');

const C = createPortalCore({
  secret: 'test-secret-for-unit',
  portalUser: 'admin',
  maxAgeSec: 7 * 24 * 3600,
  subToken: 'abc123SUBTOKEN',
});

let pass = 0, total = 0;
function t(desc, fn) {
  total++;
  try { fn(); pass++; console.log('PASS  ' + desc); }
  catch (e) { console.error('FAIL  ' + desc + '\n      ' + e.message); }
}

// ---- 会话签发/校验 ----
t('signSession→verifySession 正常往返', () => {
  const tok = C.signSession('admin');
  assert.strictEqual(C.verifySession(tok), 'admin');
});
t('verifySession 篡改签名 → null', () => {
  const tok = C.signSession('admin');
  const [p, s] = tok.split('.');
  const bad = s.slice(0, -1) + (s.slice(-1) === 'a' ? 'b' : 'a');
  assert.strictEqual(C.verifySession(p + '.' + bad), null);
});
t('verifySession 篡改 payload（用户不符）→ null', () => {
  const tok = C.signSession('admin');
  const p = Buffer.from(JSON.stringify({ u: 'hacker', exp: Date.now() + 60000 })).toString('base64url');
  const sig = crypto.createHmac('sha256', 'test-secret-for-unit').update(p).digest('base64url');
  assert.strictEqual(C.verifySession(p + '.' + sig), null);
});
t('verifySession 过期 token → null', () => {
  const p = Buffer.from(JSON.stringify({ u: 'admin', exp: Date.now() - 1000 })).toString('base64url');
  const sig = crypto.createHmac('sha256', 'test-secret-for-unit').update(p).digest('base64url');
  assert.strictEqual(C.verifySession(p + '.' + sig), null);
});
t('verifySession  malformed（无点/多点/空）→ null', () => {
  assert.strictEqual(C.verifySession(''), null);
  assert.strictEqual(C.verifySession('nodots'), null);
  assert.strictEqual(C.verifySession('a.b.c'), null);
  assert.strictEqual(C.verifySession(null), null);
});

// ---- 订阅 token 常量时间校验 ----
function url(sub) { return new URL('https://x/vpn/sub/clash.yaml?sub=' + sub); }
t('validSubToken 正确 token → true', () => assert.strictEqual(C.validSubToken(url('abc123SUBTOKEN')), true));
t('validSubToken 错误 token → false', () => assert.strictEqual(C.validSubToken(url('wrong')), false));
t('validSubToken 缺失 token → false', () => assert.strictEqual(C.validSubToken(new URL('https://x/v')), false));

// ---- safeNext 开放重定向防护 ----
t('safeNext 站内路径原样', () => assert.strictEqual(C.safeNext('/magpie/'), '/magpie/'));
t('safeNext 协议相对 //evil → /', () => assert.strictEqual(C.safeNext('//evil.com'), '/'));
t('safeNext 绝对 URL → /', () => assert.strictEqual(C.safeNext('https://evil.com'), '/'));
t('safeNext 非字符串 → /', () => assert.strictEqual(C.safeNext(undefined), '/'));

// ---- upstreamPath 路径映射 ----
t('upstreamPath /devbox-home → 根路径', () => assert.strictEqual(C.upstreamPath('/devbox-home', '?k=1'), '/?k=1'));
t('upstreamPath 普通路径原样', () => assert.strictEqual(C.upstreamPath('/magpie/', '?tab=about'), '/magpie/?tab=about'));

// ---- safeEqualStr 常量时间比较 ----
t('safeEqualStr 相等/不等/长度不等', () => {
  assert.strictEqual(C.safeEqualStr('admin', 'admin'), true);
  assert.strictEqual(C.safeEqualStr('admin', 'admiN'), false);
  assert.strictEqual(C.safeEqualStr('a', 'ab'), false);
  assert.strictEqual(C.safeEqualStr(null, ''), true);
});

// ---- CSRF ----
t('csrfValid 合法 nonce+token → true', () => {
  const nonce = 'nonce-abc';
  const tok = C.csrfToken(nonce);
  assert.strictEqual(C.csrfValid('wb_csrf=' + nonce, tok), true);
});
t('csrfValid token 不匹配 → false', () => {
  assert.strictEqual(C.csrfValid('wb_csrf=nonce-abc', 'wrong'), false);
});
t('csrfValid 缺 cookie → false', () => {
  assert.strictEqual(C.csrfValid('', C.csrfToken('x')), false);
});
t('csrfValid 缺表单 token → false', () => {
  assert.strictEqual(C.csrfValid('wb_csrf=x', ''), false);
});

// ---- rewriteLocation（既有，回归保留）----
const { rewriteLocation } = require('../deploy/workbuddy/portal/lib/location-rewrite');
t('rewriteLocation settings/about 补前缀', () => {
  assert.strictEqual(rewriteLocation('/magpie/', 303, '/?tab=about&view=settings'), '/magpie/?tab=about&view=settings');
});

console.log(`\n${pass}/${total} PASS`);
if (pass !== total) process.exit(1);
