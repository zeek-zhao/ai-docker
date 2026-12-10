'use strict';
// P1-7：门户核心纯逻辑单测（Node 内置 assert，零框架、零容器）。
// 直接 require 生产模块 lib/portal-core.js，用固定测试凭证注入，测的是真实实现。
// 覆盖：会话签发/校验（过期、篡改、用户不符）、订阅 token 常量时间校验、
//       safeNext 开放重定向、upstreamPath 路径映射、CSRF、safeEqualStr。
// 运行：node tests/portal-core.test.js
const assert = require('assert');
const crypto = require('crypto');
const { createPortalCore, createLoginLimiter } = require('../portal/lib/portal-core');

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
// W3-3：归一化后拒绝反斜杠/控制字符/编码穿越（BAT-08）
t('safeNext 反斜杠 /\\evil.com → /', () => assert.strictEqual(C.safeNext('/\\evil.com'), '/'));
t('safeNext 双反斜杠 /\\/\\evil → /', () => assert.strictEqual(C.safeNext('/\\/\\evil'), '/'));
t('safeNext 编码NUL /%00//x → /', () => assert.strictEqual(C.safeNext('/%00//x'), '/'));
t('safeNext 编码制表 /%09//evil → /', () => assert.strictEqual(C.safeNext('/%09//evil'), '/'));
t('safeNext 协议相对 //evil → /', () => assert.strictEqual(C.safeNext('//evil'), '/'));
t('safeNext 绝对 URL http://evil → /', () => assert.strictEqual(C.safeNext('http://evil'), '/'));
t('safeNext 合法 /ok → 放行', () => assert.strictEqual(C.safeNext('/ok'), '/ok'));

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

// ---- W5/R5：登录限流（锁定/解锁/过期/清零，假时钟）----
t('限流：连续失败达阈值后锁定', () => {
  let now = 100000;
  const L = createLoginLimiter({ maxFails: 3, windowMs: 1000, nowFn: () => now });
  assert.strictEqual(L.isLocked('1.2.3.4', 'u'), false);
  L.noteFail('1.2.3.4', 'u'); L.noteFail('1.2.3.4', 'u');
  assert.strictEqual(L.isLocked('1.2.3.4', 'u'), false);
  L.noteFail('1.2.3.4', 'u');  // 第 3 次 → 锁定
  assert.strictEqual(L.isLocked('1.2.3.4', 'u'), true);
});
t('限流：窗口过期后自动解锁', () => {
  let now = 100000;
  const L = createLoginLimiter({ maxFails: 2, windowMs: 1000, nowFn: () => now });
  L.noteFail('ip', 'u'); L.noteFail('ip', 'u');
  assert.strictEqual(L.isLocked('ip', 'u'), true);
  now += 1001;
  assert.strictEqual(L.isLocked('ip', 'u'), false);
});
t('限流：成功登录后清零', () => {
  const L = createLoginLimiter({ maxFails: 2, windowMs: 100000, nowFn: () => 1 });
  L.noteFail('ip', 'u');
  L.clear('ip', 'u');
  L.noteFail('ip', 'u');
  assert.strictEqual(L.isLocked('ip', 'u'), false);  // 清零后重新计数，未达阈值
  assert.strictEqual(L._size(), 1);
});
t('限流：按 ip+user 维度隔离', () => {
  const L = createLoginLimiter({ maxFails: 1, windowMs: 100000, nowFn: () => 1 });
  L.noteFail('ip1', 'u');
  assert.strictEqual(L.isLocked('ip1', 'u'), true);
  assert.strictEqual(L.isLocked('ip2', 'u'), false);
  assert.strictEqual(L.isLocked('ip1', 'u2'), false);
});

// ---- W4/R2：注入转义（HTML 文本 / JS 字符串上下文）----
t('escapeHtml 转义 & < > " \'', () => {
  assert.strictEqual(C.escapeHtml(`<a href="x">&'</a>`), '&lt;a href=&quot;x&quot;&gt;&amp;&#39;&lt;/a&gt;');
});
t('escapeHtml 正常值不变', () => {
  assert.strictEqual(C.escapeHtml('abc123_-.'), 'abc123_-.');
  assert.strictEqual(C.escapeHtml(null), '');
});
t('escapeJsStr 转义引号/反斜杠/换行', () => {
  assert.strictEqual(C.escapeJsStr("a'b\\c\nd"), "a\\'b\\\\c\\nd");
});
t('escapeJsStr 拆开 </script 闭合', () => {
  const r = C.escapeJsStr('</script><img>');
  assert.ok(!r.includes('</'), '不得含原生 </');
  assert.ok(r.includes('<\\/script>'));
});
t('escapeJsStr 正常值不变', () => {
  assert.strictEqual(C.escapeJsStr('vless://abc?x=1#n'), 'vless://abc?x=1#n');
});

// ---- rewriteLocation（既有，回归保留）----
const { rewriteLocation } = require('../portal/lib/location-rewrite');
t('rewriteLocation settings/about 补前缀', () => {
  assert.strictEqual(rewriteLocation('/magpie/', 303, '/?tab=about&view=settings'), '/magpie/?tab=about&view=settings');
});

// ---- upstreamProtocol（R35：反代协议感知，修 Caddy TLS 400）----
const { upstreamProtocol } = require('../portal/lib/portal-core');
t('Caddy 端口 + TLS 开 → https', () => {
  assert.strictEqual(upstreamProtocol({ port: 8080, caddyPort: 8080, enableTls: true }), 'https');
});
t('Caddy 端口 + TLS 关 → http', () => {
  assert.strictEqual(upstreamProtocol({ port: 8080, caddyPort: 8080, enableTls: false }), 'http');
});
t('VPN WS 端口(10001) + TLS 开 → 仍 http（Xray 明文不受影响）', () => {
  assert.strictEqual(upstreamProtocol({ port: 10001, caddyPort: 8080, enableTls: true }), 'http');
});
t('自定义 Caddy 端口 + TLS 开 → https（端口以 caddyPort 为准）', () => {
  assert.strictEqual(upstreamProtocol({ port: 9090, caddyPort: 9090, enableTls: true }), 'https');
  assert.strictEqual(upstreamProtocol({ port: 9090, caddyPort: 8080, enableTls: true }), 'http');
});
t('端口字符串/数字等价', () => {
  assert.strictEqual(upstreamProtocol({ port: '8080', caddyPort: 8080, enableTls: true }), 'https');
});

console.log(`\n${pass}/${total} PASS`);
if (pass !== total) process.exit(1);
