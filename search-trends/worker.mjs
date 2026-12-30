const DAY = 24 * 60 * 60 * 1000;
const RETAIN_USAGE = 90 * DAY;
const REPEAT_WINDOW = 30 * 60 * 1000;
const TERMS = /^[\p{L} ]{2,36}$/u;
const CLIENT = /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/;
const VERSION = /^[0-9A-Za-z][0-9A-Za-z._-]{0,31}$/;
const fold = value => value.replace(/\s+/gu, '').toLowerCase();

const kstDay = (ts = Date.now()) =>
    new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Seoul', year: 'numeric', month: '2-digit', day: '2-digit' }).format(ts);

const dayOffset = (day, delta) => {
    const [y, m, d] = day.split('-').map(Number);
    const utc = Date.UTC(y, m - 1, d) + delta * DAY;
    return new Intl.DateTimeFormat('en-CA', { timeZone: 'UTC', year: 'numeric', month: '2-digit', day: '2-digit' })
        .format(utc);
};

async function readJsonBody(request, limit = 512) {
    const reader = request.body?.getReader();
    if (!reader) return null;
    const bytes = new Uint8Array(limit);
    let size = 0;
    while (true) {
        const { value, done } = await reader.read();
        if (done) break;
        if (size + value.length > bytes.length) {
            await reader.cancel();
            return null;
        }
        bytes.set(value, size);
        size += value.length;
    }
    try {
        return JSON.parse(new TextDecoder().decode(bytes.subarray(0, size)));
    } catch {
        return null;
    }
}

async function readVote(request) {
    const body = await readJsonBody(request);
    if (!body) return null;
    const { term, client } = body;
    if (typeof term !== 'string' || typeof client !== 'string') return null;
    const label = term.trim().replace(/\s+/gu, ' ');
    const key = fold(label);
    if (TERMS.test(label) && key.length >= 2 && CLIENT.test(client)) return { key, label, client };
    return null;
}

async function readHeartbeat(request) {
    const body = await readJsonBody(request);
    if (!body) return null;
    const { client, version } = body;
    if (typeof client !== 'string' || typeof version !== 'string') return null;
    const trimmed = version.trim();
    if (!CLIENT.test(client) || !VERSION.test(trimmed)) return null;
    return { client, version: trimmed };
}

async function isPublicTitle(label, key) {
    const url = new URL('https://app.yonsei.or.kr/pro/tv_list.php');
    url.search = new URLSearchParams({ mt: '', pg: '1', key: 'S000', sw: label, list_qty: '30' });
    const reply = await fetch(url, { signal: AbortSignal.timeout(5000) });
    if (!reply.ok) throw new Error('Public catalog unavailable');
    const entries = await reply.json();
    return Array.isArray(entries) && entries.some(entry =>
        typeof entry?.title === 'string' && fold(entry.title).includes(key));
}

function adminAuthorized(request, env) {
    const email = request.headers.get('Cf-Access-Authenticated-User-Email');
    // The allowed admin address lives only in the ADMIN_EMAIL Worker secret.
    const adminEmail = (env.ADMIN_EMAIL ?? '').trim().toLowerCase();
    if (email && adminEmail && email.trim().toLowerCase() === adminEmail) return 'access';
    const auth = request.headers.get('Authorization') ?? '';
    if (auth.startsWith('Bearer ') && env.ADMIN_TOKEN && auth.slice(7) === env.ADMIN_TOKEN) return 'token';
    return null;
}

function parsePeriod(url) {
    const raw = url.searchParams.get('period') ?? '7';
    const period = Number(raw);
    if (period === 7 || period === 30 || period === 90) return period;
    return 7;
}

async function trendsGet(env, ctx, url, now) {
    url.search = '';
    const key = new Request(url);
    const cached = await caches.default.match(key);
    if (cached) return cached;
    const { results } = await env.DB.prepare(
        "SELECT MIN(label) AS term FROM votes WHERE seen >= ? GROUP BY term " +
        "HAVING COUNT(*) >= 3 ORDER BY COUNT(*) DESC, MAX(seen) DESC, votes.term LIMIT 10"
    ).bind(now - DAY).all();
    const response = Response.json({ terms: results.map(row => row.term) },
        { headers: { 'Cache-Control': 'public, max-age=60' } });
    ctx.waitUntil(caches.default.put(key, response.clone()));
    return response;
}

async function trendsPost(request, env, now) {
    const vote = await readVote(request);
    if (!vote) return new Response(null, { status: 400 });
    const peer = request.headers.get('CF-Connecting-IP') ?? vote.client;
    if (!(await env.VOTE_LIMIT.limit({ key: peer })).success) return new Response(null, { status: 429 });
    const known = await env.DB.prepare('SELECT label FROM votes WHERE term = ? AND seen >= ? LIMIT 1')
        .bind(vote.key, now - DAY).first();
    if (!known && !await isPublicTitle(vote.label, vote.key)) return new Response(null, { status: 202 });
    await env.DB.prepare(
        'INSERT INTO votes (term, client, label, seen) VALUES (?, ?, ?, ?) ' +
        'ON CONFLICT (term, client) DO UPDATE SET seen = excluded.seen WHERE votes.seen < ?'
    ).bind(vote.key, vote.client, known?.label ?? vote.label, now, now - REPEAT_WINDOW).run();
    return new Response(null, { status: 204 });
}

async function heartbeatPost(request, env, now) {
    const beat = await readHeartbeat(request);
    if (!beat) return new Response(null, { status: 400 });
    const peer = request.headers.get('CF-Connecting-IP') ?? beat.client;
    if (!(await env.VOTE_LIMIT.limit({ key: 'hb:' + peer })).success) return new Response(null, { status: 429 });
    const day = kstDay(now);
    await env.DB.prepare(
        'INSERT INTO daily_active (client, day, version, seen) VALUES (?, ?, ?, ?) ' +
        'ON CONFLICT (client, day) DO UPDATE SET version = excluded.version, seen = excluded.seen'
    ).bind(beat.client, day, beat.version, now).run();
    return new Response(null, { status: 204 });
}

async function adminStats(env, period, now) {
    const endDay = kstDay(now);
    const startDay = dayOffset(endDay, -(period - 1));
    const sinceMs = now - period * DAY;
    const { results: dailyRows } = await env.DB.prepare(
        'SELECT day, COUNT(DISTINCT client) AS dau FROM daily_active WHERE day >= ? AND day <= ? GROUP BY day ORDER BY day'
    ).bind(startDay, endDay).all();
    const byDay = new Map(dailyRows.map(row => [row.day, row.dau]));
    const series = [];
    for (let i = 0; i < period; i++) {
        const day = dayOffset(startDay, i);
        const windowStart = dayOffset(day, -6);
        const { results: wauRows } = await env.DB.prepare(
            'SELECT COUNT(DISTINCT client) AS wau FROM daily_active WHERE day >= ? AND day <= ?'
        ).bind(windowStart, day).all();
        series.push({
            day,
            dau: byDay.get(day) ?? 0,
            wau: wauRows[0]?.wau ?? 0,
        });
    }
    const { results: versions } = await env.DB.prepare(
        'SELECT version, COUNT(DISTINCT client) AS users FROM daily_active WHERE day >= ? GROUP BY version ORDER BY users DESC, version'
    ).bind(startDay).all();
    const { results: terms } = await env.DB.prepare(
        'SELECT label AS term, COUNT(*) AS count FROM votes WHERE seen >= ? GROUP BY term ORDER BY count DESC, term LIMIT 30'
    ).bind(sinceMs).all();
    return {
        period,
        timezone: 'Asia/Seoul',
        startDay,
        endDay,
        series,
        versions,
        searchTerms: terms,
    };
}

function adminHtml(period) {
    const p = String(period);
    return `<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1"/>
<title>로고스박스 사용 통계</title>
<style>
  body{font-family:system-ui,sans-serif;margin:1.2rem;background:#0f1419;color:#e8eef5}
  h1{font-size:1.25rem;margin:0 0 .5rem}
  .muted{color:#9ab; font-size:.9rem}
  nav a{margin-right:.6rem;color:#8cf}
  table{border-collapse:collapse;width:100%;margin:.8rem 0;font-size:.92rem}
  th,td{border-bottom:1px solid #2a3544;padding:.35rem .5rem;text-align:left}
  .bar{height:6px;background:#3d8bfd;border-radius:3px;margin-top:2px}
  #err{color:#f88}
</style>
</head>
<body>
<h1>로고스박스 사용 통계</h1>
<p class="muted">익명 설치 ID·버전·검색어 건수만 표시합니다. 기기별 연결은 하지 않습니다.</p>
<nav>
  <a href="?period=7" data-p="7">7일</a>
  <a href="?period=30" data-p="30">30일</a>
  <a href="?period=90" data-p="90">90일</a>
</nav>
<div id="err"></div>
<div id="charts"></div>
<div id="versions"></div>
<div id="terms"></div>
<script>
const period=${p};
function bar(max,val){return '<div class="bar" style="width:'+(max?Math.round(100*val/max):0)+'%"></div>';}
async function load(){
  const r=await fetch('/v1/admin/stats?period='+period,{credentials:'include'});
  if(!r.ok){document.getElementById('err').textContent='통계를 불러오지 못했습니다 ('+r.status+'). Cloudflare Access 또는 관리 토큰이 필요합니다.';return;}
  const d=await r.json();
  let maxDau=0; d.series.forEach(s=>{if(s.dau>maxDau)maxDau=s.dau;});
  let html='<h2>DAU / WAU (KST)</h2><table><tr><th>날짜</th><th>DAU</th><th>WAU(7일)</th></tr>';
  d.series.forEach(s=>{
    html+='<tr><td>'+s.day+'</td><td>'+s.dau+bar(maxDau,s.dau)+'</td><td>'+s.wau+'</td></tr>';
  });
  html+='</table>';
  document.getElementById('charts').innerHTML=html;
  let v='<h2>버전별 사용자(기간 내 distinct)</h2><table><tr><th>버전</th><th>사용자 수</th></tr>';
  d.versions.forEach(row=>{v+='<tr><td>'+row.version+'</td><td>'+row.users+'</td></tr>';});
  v+='</table>';
  document.getElementById('versions').innerHTML=v;
  let t='<h2>검색어 건수 (집계)</h2><table><tr><th>검색어</th><th>건수</th></tr>';
  d.searchTerms.forEach(row=>{t+='<tr><td>'+row.term+'</td><td>'+row.count+'</td></tr>';});
  t+='</table>';
  document.getElementById('terms').innerHTML=t;
}
load();
</script>
</body>
</html>`;
}

export default {
    async fetch(request, env, ctx) {
        const url = new URL(request.url);
        const now = Date.now();
        if (url.pathname === '/v1/trends') {
            if (request.method === 'GET') return trendsGet(env, ctx, url, now);
            if (request.method === 'POST') return trendsPost(request, env, now);
            return new Response(null, { status: 405, headers: { Allow: 'GET, POST' } });
        }
        if (url.pathname === '/v1/heartbeat' && request.method === 'POST') {
            if (!request.headers.get('Content-Type')?.includes('application/json')) return new Response(null, { status: 415 });
            return heartbeatPost(request, env, now);
        }
        if (url.pathname === '/v1/admin/stats' && request.method === 'GET') {
            if (!adminAuthorized(request, env)) return new Response(null, { status: 401 });
            const period = parsePeriod(url);
            return Response.json(await adminStats(env, period, now));
        }
        if (url.pathname === '/admin' && request.method === 'GET') {
            if (!adminAuthorized(request, env)) {
                return new Response('Unauthorized — Cloudflare Access or Bearer ADMIN_TOKEN required', {
                    status: 401,
                    headers: { 'Content-Type': 'text/plain; charset=utf-8' },
                });
            }
            const period = parsePeriod(url);
            return new Response(adminHtml(period), { headers: { 'Content-Type': 'text/html; charset=utf-8' } });
        }
        return new Response(null, { status: 404 });
    },
    async scheduled(_event, env) {
        const now = Date.now();
        await env.DB.prepare('DELETE FROM votes WHERE seen < ?').bind(now - DAY).run();
        await env.DB.prepare('DELETE FROM daily_active WHERE seen < ?').bind(now - RETAIN_USAGE).run();
    },
};