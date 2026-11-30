// 某处 · 高德安全密钥中转（高德官方推荐的“代理服务器转发”方式）
// 安全密钥只放在这里（环境变量 AMAP_JSCODE），网页里不再出现。
// 可以部署到阿里云函数计算（Web 函数，Node.js 18+），也可以在任何电脑上 `node server.js` 运行。
const http = require('http');
const JSCODE = process.env.AMAP_JSCODE || '';
const WSKEY = process.env.AMAP_WS_KEY || '';   // 高德“Web服务”类型的 Key：查询完全在服务器上做
const ALLOW = (process.env.ALLOW_ORIGIN || 'https://guiyuzheshang.github.io,https://appassets.androidplatform.net').split(',');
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
  if (req.url === '/' ) { res.writeHead(200, {'Content-Type':'text/plain; charset=utf-8'}); return res.end('mouchu proxy ok' + (WSKEY ? '' : '（还没设置 AMAP_WS_KEY 环境变量）')); }
  if (!okOrigin) { res.writeHead(403); return res.end('forbidden'); }
  // /log：同学主动分享的到达地点（只有地点名称和昵称，不含坐标），写进函数日志，在阿里云“日志”里搜 ARRIVAL 查看
  if (req.url === '/log' && req.method === 'POST') {
    let body = ''; req.on('data', c => { if (body.length < 2000) body += c; });
    req.on('end', () => { try { const d = JSON.parse(body); console.log('ARRIVAL ' + JSON.stringify({ 昵称: String(d.n||'').slice(0,20), 地点: String(d.p||'').slice(0,60), 地址: String(d.a||'').slice(0,80), 状态: d.s === 'hold' ? '保留' : '到达', 时间: new Date().toLocaleString('zh-CN', { timeZone: 'Asia/Shanghai' }) })); } catch (e) {} res.writeHead(204); res.end(); });
    return;
  }
  // /search：直接在杭州的服务器上调用高德 Web 服务接口，手机只拿结果
  if (req.url.startsWith('/search?')) {
    if (!WSKEY) { res.writeHead(200, {'Content-Type':'application/json'}); return res.end(JSON.stringify({status:'0',info:'NO_WS_KEY'})); }
    const q = new URL(req.url, 'http://x').searchParams;
    const t = new URL('https://restapi.amap.com/v3/place/around');
    t.searchParams.set('key', WSKEY);
    for (const k of ['location','radius','types','page']) if (q.get(k)) t.searchParams.set(k, q.get(k));
    t.searchParams.set('offset', '25'); t.searchParams.set('extensions', 'all'); t.searchParams.set('sortrule', 'distance');
    try { const r = await fetch(t); res.writeHead(200, {'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'}); return res.end(Buffer.from(await r.arrayBuffer())); }
    catch (e) { res.writeHead(502); return res.end('upstream error'); }
  }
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
