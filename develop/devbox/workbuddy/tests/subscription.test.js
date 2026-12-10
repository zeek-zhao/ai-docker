'use strict';
// 订阅双模式回归单测（Node 内置 assert，零框架）。
// 直接 require 生产模块 portal/lib/subscription.js，锁定两件事：
//   1) BAT-06：公网订阅默认输出保持基线字节 —— Clash 保留重复 alipay.com、singbox 不补 7 条差集；
//   2) W7：本地订阅 cleanRules=true 时 Clash 去重、singbox 补 7 条差集，规则修正价值不丢失。
// 运行：node tests/subscription.test.js
const assert = require('assert');
const { buildClash, buildSingbox } = require('../portal/lib/subscription');

const base = { host: 'sub.example.com', port: 443, tls: true, uuid: 'test-uuid-1234', sharecode: 'testcode' };
const wsPath = '/vws?sharecode=testcode', xhttpPath = '/vless/?sharecode=testcode';
const FIXED_TS = '2020-01-01T00:00:00.000Z';

let pass = 0, total = 0;
function t(desc, fn) {
  total++;
  try { fn(); pass++; console.log('PASS  ' + desc); }
  catch (e) { console.error('FAIL  ' + desc + '\n      ' + e.message); }
}

const clashCount = (s) => (s.match(/DOMAIN-SUFFIX,alipay\.com,DIRECT/g) || []).length;
const singbox = (s) => JSON.parse(s);
const directSuffixes = (s) => singbox(s).route.rules.find(r => r.domain_suffix && r.outbound === 'direct').domain_suffix;

// ---- BAT-06：公网默认保持基线字节 ----
t('公网 Clash 默认保留重复 alipay.com（2 次，基线字节）', () => {
  const y = buildClash({ ...base, wsPath, xhttpPath, generatedAt: FIXED_TS });
  assert.strictEqual(clashCount(y), 2);
});
t('公网 singbox 默认不补 7 条差集（无 localhost/baidu.cn/...）', () => {
  const d = directSuffixes(buildSingbox({ ...base, wsPath }));
  for (const x of ['localhost', 'baidu.cn', 'weixin.qq.com', 'antgroup.com', 'net.cn', 'org.cn', 'outlook.com.cn']) {
    assert.ok(!d.includes(x), `基线不应含 ${x}`);
  }
});

// ---- W7：本地 cleanRules 应用规则修正 ----
t('本地 Clash cleanRules=true 仅保留 1 条 alipay.com（去重）', () => {
  const y = buildClash({ ...base, wsPath, xhttpPath, generatedAt: FIXED_TS, cleanRules: true });
  assert.strictEqual(clashCount(y), 1);
});
t('本地 singbox cleanRules=true 补齐 7 条差集', () => {
  const d = directSuffixes(buildSingbox({ ...base, wsPath, cleanRules: true }));
  for (const x of ['localhost', 'baidu.cn', 'weixin.qq.com', 'antgroup.com', 'net.cn', 'org.cn', 'outlook.com.cn']) {
    assert.ok(d.includes(x), `应含 ${x}`);
  }
});

// ---- 结构不变量（双模式都成立）----
t('双模式 singbox 均为合法 JSON 且 default_outbound=proxy', () => {
  for (const c of [false, true]) {
    const j = singbox(buildSingbox({ ...base, wsPath, cleanRules: c }));
    assert.strictEqual(j.route.default_outbound, 'proxy');
    assert.strictEqual(j.outbounds[0].tag, 'proxy');
  }
});

console.log(`\n${pass}/${total} PASS`);
process.exit(pass === total ? 0 : 1);
