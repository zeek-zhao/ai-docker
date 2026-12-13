'use strict';
// =============================================================================
// subscription.js —— VPN 订阅三格式公共模块（W4）
// 分支：deploy/workbuddy
// 从 server.js 抽出 vlessUri/clashYaml/singboxJson 的拼装逻辑，默认输出与改动前逐字节一致（BAT-06）。
// 规则修正（W7：Clash alipay 去重 + singbox 补 7 差集）仅在 cleanRules=true 时生效，供本地订阅使用。
// 默认 host=PUBLIC_HOST, port=443, tls=true（workbuddy 公网形态）；本地订阅可传 tls=false/port=WEB_PORT。
// 纯函数：所有外部值（uuid/path/host/sharecode）由参数注入，便于 server.js 与 vpn-sub.sh 共用。
// =============================================================================

const WS_NODE = 'AI-DevBox-WS';
const XHTTP_NODE = 'AI-DevBox-XHTTP';

// vless 链接（WS 或 XHTTP 传输）
function buildVless({ host, port = 443, tls = true, uuid, path, sharecode = '', transport = 'ws' }) {
  const useWs = transport !== 'xhttp';
  // URLSearchParams.toString() 会对每个值编码一次；这里传原始 path，避免双重编码
  const q = new URLSearchParams({
    encryption: 'none', security: tls ? 'tls' : 'none',
    type: useWs ? 'ws' : 'xhttp', network: useWs ? 'ws' : 'xhttp',
    host, path, sni: host, fp: 'chrome',
  });
  return `vless://${uuid}@${host}:${port}?${q.toString()}#${useWs ? WS_NODE : XHTTP_NODE}`;
}

// Clash Meta / Mihomo 统一配置（WS 主节点 + XHTTP 回退节点 + 智能分流规则）
// cleanRules=true：仅在「本地订阅生成时」去重/补齐规则（W7 修正），workbuddy 公网订阅默认 false 保持基线字节不变（BAT-06）。
function buildClash({ host, port = 443, tls = true, uuid, wsPath, xhttpPath, sharecode = '', generatedAt = '', cleanRules = false }) {
  const stamp = generatedAt || new Date().toISOString();
  return [
    '# AI DevBox · VLESS-WS 订阅（单一配置，全局/局部在客户端切换）',
    '# 生成时间：' + stamp,
    '# 用法：客户端顶部「模式」选 Global=全局代理 / Rule=智能分流；节点默认 AI-DevBox-WS（WS 全版本兼容）。',
    '# 若 WS 不可用可切换节点 AI-DevBox-XHTTP（XHTTP 仅 auto 模式可用）。',
    'port: 7890',
    'socks-port: 7891',
    'allow-lan: false',
    'mode: rule',
    'log-level: info',
    '',
    'proxies:',
    '  - name: "' + WS_NODE + '"',
    '    type: vless',
    `    server: ${host}`,
    `    port: ${port}`,
    `    uuid: ${uuid}`,
    `    tls: ${tls ? 'true' : 'false'}`,
    `    servername: ${host}`,
    '    network: ws',
    '    udp: true',
    '    ws-opts:',
    `      path: "${wsPath}"`,
    '      headers:',
    `        Host: ${host}`,
    '  - name: "' + XHTTP_NODE + '"',
    '    type: vless',
    `    server: ${host}`,
    `    port: ${port}`,
    `    uuid: ${uuid}`,
    `    tls: ${tls ? 'true' : 'false'}`,
    `    servername: ${host}`,
    '    network: xhttp',
    '    udp: true',
    // Clash Meta / Mihomo 严格要求 xhttp-opts.path 与 headers.* 为字符串标量，
    // 写成 YAML 数组会报 "expected type 'string', got unconvertible type '[]interface {}'" 导致导入失败。
    '    xhttp-opts:',
    '      method: GET',
    `      path: "${xhttpPath}"`,
    '      headers:',
    `        Host: ${host}`,
    '',
    'proxy-groups:',
    // GLOBAL 组：客户端切到 Global 模式时，全部流量走该组所选节点
    '  - name: "GLOBAL"',
    '    type: select',
    '    proxies:',
    '      - "' + WS_NODE + '"',
    '      - "' + XHTTP_NODE + '"',
    '      - DIRECT',
    // PROXY 组：Rule 模式下未命中规则的流量走该组（首项为默认节点）
    '  - name: "PROXY"',
    '    type: select',
    '    proxies:',
    '      - "' + WS_NODE + '"',
    '      - "' + XHTTP_NODE + '"',
    '      - DIRECT',
    '',
    '# 智能分流规则：切到 Global 模式时全部忽略规则走 GLOBAL 节点',
    'rules:',
    '  # 局域网与本地直连',
    '  - IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
    '  - IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
    '  - IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
    '  - IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
    '  - DOMAIN-SUFFIX,localhost,DIRECT',
    '  # 国内常见域名直连',
    '  - DOMAIN-SUFFIX,baidu.com,DIRECT',
    '  - DOMAIN-SUFFIX,qq.com,DIRECT',
    '  - DOMAIN-SUFFIX,taobao.com,DIRECT',
    '  - DOMAIN-SUFFIX,tmall.com,DIRECT',
    '  - DOMAIN-SUFFIX,jd.com,DIRECT',
    // 基线的重复 alipay.com：公网订阅保留（BAT-06 字节一致）；本地订阅 cleanRules 时去重（W7）。
    ...(cleanRules ? [] : ['  - DOMAIN-SUFFIX,alipay.com,DIRECT']),
    '  - DOMAIN-SUFFIX,163.com,DIRECT',
    '  - DOMAIN-SUFFIX,mi.com,DIRECT',
    '  - DOMAIN-SUFFIX,zhihu.com,DIRECT',
    '  - DOMAIN-SUFFIX,bilibili.com,DIRECT',
    '  - DOMAIN-SUFFIX,ctrip.com,DIRECT',
    '  - DOMAIN-SUFFIX,amap.com,DIRECT',
    '  - DOMAIN-SUFFIX,127.0.0.1.nip.io,DIRECT',
    // P2-4：扩充常见国内直连域名（不改变节点/端口/策略组与连接参数）
    '  - DOMAIN-SUFFIX,baidu.cn,DIRECT',
    '  - DOMAIN-SUFFIX,sogou.com,DIRECT',
    '  - DOMAIN-SUFFIX,so.com,DIRECT',
    '  - DOMAIN-SUFFIX,sina.com.cn,DIRECT',
    '  - DOMAIN-SUFFIX,weibo.com,DIRECT',
    '  - DOMAIN-SUFFIX,news.cn,DIRECT',
    '  - DOMAIN-SUFFIX,people.com.cn,DIRECT',
    '  - DOMAIN-SUFFIX,xinhuanet.com,DIRECT',
    '  - DOMAIN-SUFFIX,weixin.qq.com,DIRECT',
    '  - DOMAIN-SUFFIX,tencent.com,DIRECT',
    '  - DOMAIN-SUFFIX,bytedance.com,DIRECT',
    '  - DOMAIN-SUFFIX,douyin.com,DIRECT',
    '  - DOMAIN-SUFFIX,toutiao.com,DIRECT',
    '  - DOMAIN-SUFFIX,meituan.com,DIRECT',
    '  - DOMAIN-SUFFIX,dianping.com,DIRECT',
    '  - DOMAIN-SUFFIX,pinduoduo.com,DIRECT',
    '  - DOMAIN-SUFFIX,1688.com,DIRECT',
    '  - DOMAIN-SUFFIX,alipay.com,DIRECT',
    '  - DOMAIN-SUFFIX,antgroup.com,DIRECT',
    '  - DOMAIN-SUFFIX,126.com,DIRECT',
    '  - DOMAIN-SUFFIX,139.com,DIRECT',
    '  - DOMAIN-SUFFIX,outlook.com.cn,DIRECT',
    '  - DOMAIN-SUFFIX,huawei.com,DIRECT',
    '  - DOMAIN-SUFFIX,honor.com,DIRECT',
    '  - DOMAIN-SUFFIX,oppo.com,DIRECT',
    '  - DOMAIN-SUFFIX,vivo.com,DIRECT',
    '  - DOMAIN-SUFFIX,lenovo.com,DIRECT',
    '  - DOMAIN-SUFFIX,12306.cn,DIRECT',
    '  - DOMAIN-SUFFIX,gov.cn,DIRECT',
    '  - DOMAIN-SUFFIX,edu.cn,DIRECT',
    '  - DOMAIN-SUFFIX,net.cn,DIRECT',
    '  - DOMAIN-SUFFIX,org.cn,DIRECT',
    '  - DOMAIN-SUFFIX,com.cn,DIRECT',
    '  - DOMAIN-SUFFIX,cn,DIRECT',
    '  # 广告拦截（P2-4：扩充常见广告/追踪域名）',
    '  - DOMAIN-KEYWORD,adservice,REJECT',
    '  - DOMAIN-KEYWORD,adsby,REJECT',
    '  - DOMAIN-KEYWORD,advertising,REJECT',
    '  - DOMAIN-SUFFIX,doubleclick.net,REJECT',
    '  - DOMAIN-SUFFIX,googleadservices.com,REJECT',
    '  - DOMAIN-SUFFIX,googlesyndication.com,REJECT',
    '  - DOMAIN-SUFFIX,google-analytics.com,REJECT',
    '  - DOMAIN-SUFFIX,googletagmanager.com,REJECT',
    '  - DOMAIN-SUFFIX,facebook.net,REJECT',
    '  - DOMAIN-SUFFIX,connect.facebook.net,REJECT',
    '  - DOMAIN-SUFFIX,scorecardresearch.com,REJECT',
    '  - DOMAIN-SUFFIX,quantserve.com,REJECT',
    '  - DOMAIN-SUFFIX,amazon-adsystem.com,REJECT',
    '  - DOMAIN-SUFFIX,adnxs.com,REJECT',
    '  - DOMAIN-SUFFIX,criteo.com,REJECT',
    '  - DOMAIN-SUFFIX,taboola.com,REJECT',
    '  - DOMAIN-SUFFIX,outbrain.com,REJECT',
    '  # 其余走代理',
    '  - GEOIP,CN,DIRECT,no-resolve',
    '  - MATCH,PROXY',
    '',
  ].join('\n');
}

// sing-box 配置（WS 传输，规则与 Clash 对齐）
function buildSingbox({ host, port = 443, tls = true, uuid, wsPath, sharecode = '', cleanRules = false }) {
  return JSON.stringify({
    log: { level: 'info' },
    inbounds: [{ type: 'mixed', tag: 'mixed-in', listen: '127.0.0.1', listen_port: 7890 }],
    outbounds: [
      {
        type: 'vless', tag: 'proxy', server: host, server_port: port, uuid,
        tls: { enabled: tls, server_name: host },
        transport: { type: 'ws', path: wsPath, headers: { Host: host } },
      },
      { type: 'direct', tag: 'direct' },
      { type: 'block', tag: 'block' },
    ],
    route: {
      rules: [
        // P2-4：顺序与 Clash 对齐 —— 私网 → 国内域名直连 → 广告拦截 → GEOIP:CN → default(proxy)。
        { ip_cidr: ['127.0.0.0/8', '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16'], outbound: 'direct' },
        { domain_suffix: [
          'baidu.com', 'qq.com', 'taobao.com', 'tmall.com', 'jd.com', 'alipay.com', '163.com',
          'mi.com', 'zhihu.com', 'bilibili.com', 'ctrip.com', 'amap.com', 'sogou.com', 'so.com',
          'sina.com.cn', 'weibo.com', 'news.cn', 'people.com.cn', 'xinhuanet.com', 'tencent.com',
          'bytedance.com', 'douyin.com', 'toutiao.com', 'meituan.com', 'pinduoduo.com', '1688.com',
          '126.com', '139.com', 'huawei.com', 'honor.com', 'oppo.com', 'vivo.com', 'lenovo.com',
          '12306.cn', 'gov.cn', 'edu.cn', 'com.cn', 'cn',
          // 公网订阅保持基线字节（BAT-06）；本地订阅 cleanRules 时补齐 7 条差集（W7）。
          ...(cleanRules ? ['localhost', 'baidu.cn', 'weixin.qq.com', 'antgroup.com', 'net.cn', 'org.cn', 'outlook.com.cn'] : []),
        ], outbound: 'direct' },
        { domain_keyword: ['adservice', 'adsby', 'advertising'], outbound: 'block' },
        { domain_suffix: [
          'doubleclick.net', 'googleadservices.com', 'googlesyndication.com', 'google-analytics.com',
          'googletagmanager.com', 'facebook.net', 'scorecardresearch.com', 'quantserve.com',
          'amazon-adsystem.com', 'adnxs.com', 'criteo.com', 'taboola.com', 'outbrain.com',
        ], outbound: 'block' },
        { geoip: ['cn'], outbound: 'direct' },
      ],
      default_outbound: 'proxy',
    },
  }, null, 2) + '\n';
}

module.exports = { buildVless, buildClash, buildSingbox, WS_NODE, XHTTP_NODE };
