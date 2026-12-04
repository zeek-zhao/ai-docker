'use strict';

// ---------------------------------------------------------------------------
// rewriteLocation —— 门户反代时修正 Magpie 的 3xx Location
// ---------------------------------------------------------------------------
// 背景（WP-004 F1）：Magpie 的 settings/about 等面板会 303 到根路径带
// query/hash 的地址（如 /?tab=about&view=settings）。门户把 Magpie 挂在
// /magpie/ 前缀下，若把 Location 原样回给浏览器，会跳到门户首页
// /?tab=about&view=settings，表现为"settings 显示不正常"。
//
// 纯函数，便于单元测试（tests/portal-location-rewrite.test.js）。
// 仅对 /magpie* 请求生效；其它路径（如 /dsh）的行为完全不变。
// ---------------------------------------------------------------------------
function rewriteLocation(reqPathname, statusCode, location) {
  if (!location) return location;
  if (statusCode < 300 || statusCode >= 400) return location;
  if (!reqPathname.startsWith('/magpie')) return location;
  if (location === '/' || location === '') return '/magpie/';
  // 根路径带 query/hash：把前缀补回 /magpie/，保留原 query/hash
  if (location.startsWith('/?') || location.startsWith('/#')) {
    return '/magpie/' + location.slice(1);
  }
  return location;
}

module.exports = { rewriteLocation };
