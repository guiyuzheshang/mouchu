// 某处 · 高德安全密钥中转（高德官方推荐的“代理服务器转发”方式）
// 安全密钥只放在这里（环境变量 AMAP_JSCODE），网页里不再出现。
// 可以部署到阿里云函数计算（Web 函数，Node.js 18+），也可以在任何电脑上 `node server.js` 运行。
const http = require('http');
const JSCODE = process.env.AMAP_JSCODE || '';
const ALLOW = (process.env.ALLOW_ORIGIN || 'https://guiyuzheshang.github.io').split(',');
const PORT = process.env.FC_SERVER_PORT || process.env.PORT || 9000;
const ROUTES = [
  ['/_AMapService/v4/map/styles', 'https://webapi.amap.com/v4/map/styles'],
  ['/_AMapService/v3/vectormap', 'https://fmap01.amap.com/v3/vectormap'],
  ['/_AMapService/', 'https://restapi.amap.com/'],
];
http.createServer(async (req, res) => {
  const origin = req.headers.origin || '';
  const referer = req.headers.referer || '';
  const okOrigin = ALLOW.some(a => origin === a || referer.startsWith(a + '/'));
  if (okOrigin && origin) res.setHeader('Access-Control-Allow-Origin', origin);
  if (req.method === 'OPTIONS') { res.writeHead(204); return res.end(); }
  if (req.url === '/' ) { res.writeHead(200, {'Content-Type':'text/plain; charset=utf-8'}); return res.end('mouchu proxy ok' + (JSCODE ? '' : '（还没设置 AMAP_JSCODE 环境变量）')); }
  if (!okOrigin) { res.writeHead(403); return res.end('forbidden'); }
  const route = ROUTES.find(([p]) => req.url.startsWith(p));
  if (!route || !JSCODE) { res.writeHead(404); return res.end('not found'); }
  const target = new URL(route[1] + req.url.slice(route[0].length));
  target.searchParams.set('jscode', JSCODE);
  try {
    // 把网页的来源转给高德，否则高德的“域名白名单”会拒绝
    const h = { 'User-Agent': req.headers['user-agent'] || 'mouchu', 'Referer': referer || (ALLOW[0] + '/') };
    if (origin) h['Origin'] = origin;
    const r = await fetch(target, { headers: h });
    res.writeHead(r.status, { 'Content-Type': r.headers.get('content-type') || 'application/json', 'Cache-Control': 'no-store' });
    res.end(Buffer.from(await r.arrayBuffer()));
  } catch (e) { res.writeHead(502); res.end('upstream error'); }
}).listen(PORT, () => console.log('mouchu proxy on', PORT));
