'use strict';
// WP-004 F1 回归测试：门户反代 Magpie 3xx Location 改写
// 直接 require 生产模块 lib/location-rewrite.js，测的是真实代码而非副本。
// 运行：node tests/portal-location-rewrite.test.js
const assert = require('assert');
const { rewriteLocation } = require('../deploy/workbuddy/portal/lib/location-rewrite');

const cases = [
  // [说明, reqPathname, statusCode, location, 期望]
  ['settings/about 根路径带 query → 补回 /magpie/ 前缀', '/magpie/', 303, '/?tab=about&view=settings', '/magpie/?tab=about&view=settings'],
  ['根路径带 hash → 补回前缀', '/magpie/', 303, '/#/settings', '/magpie/#/settings'],
  ['裸根路径 → /magpie/', '/magpie/', 303, '/', '/magpie/'],
  ['空 Location → 原样返回（不改写）', '/magpie/', 303, '', ''],
  ['已带 /magpie 前缀 → 原样', '/magpie/', 303, '/magpie/sessions', '/magpie/sessions'],
  ['非 /magpie 请求（/dsh）→ 不改', '/dsh/', 303, '/?tab=x', '/?tab=x'],
  ['非 3xx（200）→ 不改', '/magpie/', 200, '/?tab=about', '/?tab=about'],
  ['非 3xx（4xx）→ 不改', '/magpie/', 404, '/?tab=about', '/?tab=about'],
  ['带 k 的 key 跳转 → 补回前缀', '/magpie/', 302, '/?k=abc', '/magpie/?k=abc'],
  ['location 为空值(null) → 原样返回', '/magpie/', 302, null, null],
  ['多级子路径 query → 原样（非根路径）', '/magpie/work', 303, '/work/?tab=x', '/work/?tab=x'],
];

let pass = 0;
for (const [desc, p, s, loc, exp] of cases) {
  const got = rewriteLocation(p, s, loc);
  try {
    assert.strictEqual(got, exp);
    pass++;
    console.log(`PASS  ${desc}`);
  } catch (e) {
    console.error(`FAIL  ${desc}\n      expect=${JSON.stringify(exp)} got=${JSON.stringify(got)}`);
  }
}
console.log(`\n${pass}/${cases.length} PASS`);
if (pass !== cases.length) process.exit(1);
