// LogosON 5.26.214: Cloudflare Worker for bug reports, anonymous stats, and remote notices.
// No external npm dependencies. Secrets (GITHUB_TOKEN, DASHBOARD_TOKEN) come only from
// Worker secrets (wrangler secret put ...); nothing secret is hard-coded here.

export const BUG_REPORT_REPO = 'skypsj032-code/logoson-bug-reports';
const MAX_BODY_BYTES = 32 * 1024;
const RATE_LIMIT_MAX = 5; // bug reports per client per window
const RATE_WINDOW_MS = 10 * 60 * 1000;
const STATS_TTL_SECONDS = 120 * 24 * 60 * 60;

// Best-effort per-isolate rate limit (memory only; IP is never written to storage).
const rateBuckets = new Map();

const EMAIL_RE = /[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/g;

/** Re-masks emails, API keys, and tokens in any text before it is stored or forwarded. */
export function remask(input) {
  let out = String(input ?? '');
  out = out.replace(EMAIL_RE, '[이메일 삭제]');
  out = out.replace(/logoson_key:[^\s"]+/gi, 'logoson_key:[삭제]');
  out = out.replace(/AIza[0-9A-Za-z_\-]{10,}/g, '[API 키 삭제]');
  out = out.replace(/gsk_[0-9A-Za-z_\-]{10,}/g, '[API 키 삭제]');
  out = out.replace(/\bsk-[0-9A-Za-z_\-]{10,}/g, '[API 키 삭제]');
  out = out.replace(/\b(?:ghp|gho|ghu|ghs|ghr)_[0-9A-Za-z]{20,}/g, '[토큰 삭제]');
  out = out.replace(/\bgithub_pat_[0-9A-Za-z_]{20,}/g, '[토큰 삭제]');
  out = out.replace(/\bxox[abprs]-[0-9A-Za-z\-]{10,}/g, '[토큰 삭제]');
  out = out.replace(/\beyJ[0-9A-Za-z_\-]{8,}\.[0-9A-Za-z_\-]{8,}\.[0-9A-Za-z_\-]{8,}/g, '[토큰 삭제]');
  out = out.replace(/\bBearer\s+[0-9A-Za-z._\-~+\/]+=*/gi, 'Bearer [토큰 삭제]');
  out = out.replace(
    /((?:api[_\-]?key|apikey|access[_\-]?token|refresh[_\-]?token|token|secret|password|passwd|authorization)\s*["']?\s*[:=]\s*["']?)([^\s"'&,}]+)/gi,
    '$1[삭제]',
  );
  out = out.replace(/([?&](?:key|api_key|token|access_token)=)([^&\s"]+)/gi, '$1[삭제]');
  return out;
}

const SENSITIVE_KEY_RE = /(api[_\-]?key|secret|token|password|passwd|authorization|cookie|email|e-mail|device[_\-]?id|android[_\-]?id|client[_\-]?id|^ip$|^ip[_-]|[_-]ip$)/i;

/** Deep re-mask of a JSON value; values under sensitive key names are dropped entirely. */
export function remaskDeep(value, depth = 0) {
  if (depth > 8) return '[생략]';
  if (typeof value === 'string') return remask(value).slice(0, 4000);
  if (Array.isArray(value)) return value.slice(0, 50).map((v) => remaskDeep(v, depth + 1));
  if (value && typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value).slice(0, 60)) {
      const key = remask(k).slice(0, 80);
      out[key] = SENSITIVE_KEY_RE.test(k) ? '[삭제]' : remaskDeep(v, depth + 1);
    }
    return out;
  }
  if (typeof value === 'number' || typeof value === 'boolean' || value === null) return value;
  return undefined;
}

function json(data, status = 200, extra = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      ...extra,
    },
  });
}

function corsHeaders(request, env) {
  const origin = request.headers.get('Origin');
  const allowed = String(env.ALLOWED_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean);
  if (!origin || !allowed.includes(origin)) return {};
  return {
    'Access-Control-Allow-Origin': origin,
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-Dashboard-Token',
    Vary: 'Origin',
  };
}

async function readJson(request) {
  const len = Number(request.headers.get('Content-Length') || '0');
  if (len > MAX_BODY_BYTES) return { error: 'too_large' };
  const text = await request.text();
  if (new TextEncoder().encode(text).length > MAX_BODY_BYTES) return { error: 'too_large' };
  try {
    const data = JSON.parse(text);
    if (!data || typeof data !== 'object' || Array.isArray(data)) return { error: 'invalid_json' };
    return { data };
  } catch (_) {
    return { error: 'invalid_json' };
  }
}

function rateLimited(key, now) {
  const bucket = rateBuckets.get(key);
  if (!bucket || now - bucket.start > RATE_WINDOW_MS) {
    rateBuckets.set(key, { start: now, count: 1 });
    if (rateBuckets.size > 5000) rateBuckets.clear();
    return false;
  }
  bucket.count += 1;
  return bucket.count > RATE_LIMIT_MAX;
}

export function resetRateLimits() {
  rateBuckets.clear();
}

const VERSION_RE = /^\d{1,3}\.\d{1,3}\.\d{1,3}$/;

async function handleBugReport(request, env, deps) {
  const now = deps.now();
  const client = request.headers.get('CF-Connecting-IP') || 'unknown';
  if (rateLimited('bug:' + client, now)) {
    return json({ ok: false, error: 'rate_limited' }, 429, { 'Retry-After': '600' });
  }
  const { data, error } = await readJson(request);
  if (error) return json({ ok: false, error }, error === 'too_large' ? 413 : 400);

  const description = typeof data.description === 'string' ? data.description.trim() : '';
  const errors = Array.isArray(data.recentErrors) ? data.recentErrors : [];
  if (!description && errors.length === 0) {
    return json({ ok: false, error: 'empty_report' }, 400);
  }
  if (description.length > 4000) return json({ ok: false, error: 'description_too_long' }, 400);
  const version = typeof data.versionName === 'string' && VERSION_RE.test(data.versionName)
    ? data.versionName
    : '';

  if (!env.GITHUB_TOKEN) return json({ ok: false, error: 'not_configured' }, 503);

  const clean = remaskDeep(data);
  const titleDesc = remask(description).replace(/\s+/g, ' ').slice(0, 60);
  const title = `[제보] LogosON ${version}${titleDesc ? ' · ' + titleDesc : ''}`.trim();
  const body = [
    '앱에서 보낸 오류 제보입니다. 이메일·API 키·토큰은 앱과 서버에서 가렸습니다.',
    '',
    '```json',
    JSON.stringify(clean, null, 2).slice(0, 20000),
    '```',
  ].join('\n');

  const repo = env.BUG_REPORT_REPO || BUG_REPORT_REPO;
  let res;
  try {
    res = await deps.fetch(`https://api.github.com/repos/${repo}/issues`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${env.GITHUB_TOKEN}`,
        Accept: 'application/vnd.github+json',
        'Content-Type': 'application/json',
        'User-Agent': 'logoson-bug-report-worker',
        'X-GitHub-Api-Version': '2022-11-28',
      },
      body: JSON.stringify({ title, body, labels: ['bug-report'] }),
    });
  } catch (_) {
    return json({ ok: false, error: 'upstream_unreachable' }, 502);
  }
  if (!res.ok) return json({ ok: false, error: 'upstream_failed' }, 502);
  let number = null;
  try {
    const created = await res.json();
    number = typeof created.number === 'number' ? created.number : null;
  } catch (_) {}
  return json({ ok: true, issue: number }, 201);
}

const FEATURE_RE = /^[a-z][a-z0-9_]{0,39}$/;
const ALLOWED_EVENTS = new Set(['app_open', 'feature_use']);

function kstParts(ms) {
  const d = new Date(ms + 9 * 60 * 60 * 1000);
  return d;
}

export function kstDay(ms) {
  return kstParts(ms).toISOString().slice(0, 10);
}

/** ISO week key (e.g. 2026-W52) in KST. */
export function kstWeek(ms) {
  const d = kstParts(ms);
  const day = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
  const dow = day.getUTCDay() || 7;
  day.setUTCDate(day.getUTCDate() + 4 - dow);
  const yearStart = new Date(Date.UTC(day.getUTCFullYear(), 0, 1));
  const week = Math.ceil(((day - yearStart) / 86400000 + 1) / 7);
  return `${day.getUTCFullYear()}-W${String(week).padStart(2, '0')}`;
}

async function bump(kv, key) {
  const cur = Number((await kv.get(key)) || '0');
  await kv.put(key, String((Number.isFinite(cur) ? cur : 0) + 1), { expirationTtl: STATS_TTL_SECONDS });
}

async function handleStatsEvent(request, env, deps) {
  const { data, error } = await readJson(request);
  if (error) return json({ ok: false, error }, error === 'too_large' ? 413 : 400);
  const event = typeof data.event === 'string' ? data.event : '';
  const version = typeof data.version === 'string' ? data.version : '';
  const feature = typeof data.feature === 'string' ? data.feature : '';
  if (!ALLOWED_EVENTS.has(event)) return json({ ok: false, error: 'invalid_event' }, 400);
  if (!VERSION_RE.test(version)) return json({ ok: false, error: 'invalid_version' }, 400);
  if (event === 'feature_use' && !FEATURE_RE.test(feature)) {
    return json({ ok: false, error: 'invalid_feature' }, 400);
  }
  if (!env.STATS_KV) return json({ ok: false, error: 'not_configured' }, 503);
  const now = deps.now();
  const day = kstDay(now);
  const week = kstWeek(now);
  const name = event === 'feature_use' ? `feature:${feature}` : event;
  // Only counters keyed by day/week, version and feature. No IP, email, or device id.
  await bump(env.STATS_KV, `d:${day}:v:${version}:${name}`);
  await bump(env.STATS_KV, `w:${week}:v:${version}:${name}`);
  await bump(env.STATS_KV, `w:${week}:total:${name}`);
  return json({ ok: true }, 202);
}

function timingSafeEqual(a, b) {
  const x = String(a ?? '');
  const y = String(b ?? '');
  if (!y) return false;
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    diff |= (x.charCodeAt(i) || 0) ^ (y.charCodeAt(i) || 0);
  }
  return diff === 0;
}

function dashboardAuthorized(request, url, env) {
  if (!env.DASHBOARD_TOKEN) return false;
  const auth = request.headers.get('Authorization') || '';
  const bearer = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  const header = request.headers.get('X-Dashboard-Token') || '';
  const query = url.searchParams.get('token') || '';
  return [bearer, header, query].some((t) => t && timingSafeEqual(t, env.DASHBOARD_TOKEN));
}

async function listAll(kv, prefix) {
  const out = [];
  let cursor;
  do {
    const page = await kv.list({ prefix, cursor });
    out.push(...(page.keys || []));
    cursor = page.list_complete === false ? page.cursor : undefined;
  } while (cursor);
  return out;
}

export async function weeklyStats(env, week) {
  const result = { week, totals: {}, byVersion: {} };
  if (!env.STATS_KV) return result;
  const prefix = `w:${week}:`;
  for (const k of await listAll(env.STATS_KV, prefix)) {
    const rest = k.name.slice(prefix.length);
    const count = Number((await env.STATS_KV.get(k.name)) || '0') || 0;
    if (rest.startsWith('total:')) {
      result.totals[rest.slice(6)] = count;
    } else if (rest.startsWith('v:')) {
      const parts = rest.split(':');
      const version = parts[1];
      const name = parts.slice(2).join(':');
      result.byVersion[version] ??= {};
      result.byVersion[version][name] = count;
    }
  }
  return result;
}

function esc(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
}

function dashboardHtml(stats) {
  const rows = [];
  for (const [version, counts] of Object.entries(stats.byVersion).sort()) {
    for (const [name, count] of Object.entries(counts).sort()) {
      rows.push(`<tr><td>${esc(version)}</td><td>${esc(name)}</td><td>${esc(count)}</td></tr>`);
    }
  }
  const totals = Object.entries(stats.totals).sort()
    .map(([n, c]) => `<li>${esc(n)}: <strong>${esc(c)}</strong></li>`).join('');
  return `<!doctype html><html lang="ko"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex"><title>LogosON 주간 익명 통계</title>
<style>body{font-family:sans-serif;max-width:760px;margin:24px auto;padding:0 16px;color:#1d1b1a}table{border-collapse:collapse;width:100%}td,th{border-bottom:1px solid #ddd;padding:6px 8px;text-align:left}</style></head>
<body><h1>LogosON 주간 익명 통계</h1><p>주: ${esc(stats.week)} · 개인 식별 정보 없이 앱 버전·기능별 횟수만 집계합니다.</p>
<h2>합계</h2><ul>${totals || '<li>기록 없음</li>'}</ul>
<h2>버전별</h2><table><thead><tr><th>버전</th><th>항목</th><th>횟수</th></tr></thead><tbody>${rows.join('') || '<tr><td colspan="3">기록 없음</td></tr>'}</tbody></table></body></html>`;
}

async function handleNotice(env) {
  const empty = { id: '', active: false, text: '', url: '' };
  if (!env.NOTICE_KV) return json(empty);
  try {
    const raw = await env.NOTICE_KV.get('notice');
    if (!raw) return json(empty);
    const n = JSON.parse(raw);
    if (!n || typeof n !== 'object') return json(empty);
    const url = typeof n.url === 'string' && /^https:\/\//.test(n.url) ? n.url : '';
    return json({
      id: String(n.id ?? '').trim().slice(0, 80),
      active: n.active === true || n.active === 'true',
      text: remask(String(n.text ?? '')).replace(/\s+/g, ' ').trim().slice(0, 300),
      url,
    });
  } catch (_) {
    return json(empty);
  }
}

export async function handleRequest(request, env, deps = {}) {
  const d = { fetch: deps.fetch || ((...a) => fetch(...a)), now: deps.now || (() => Date.now()) };
  const url = new URL(request.url);
  const path = url.pathname.replace(/\/+$/, '') || '/';
  const cors = corsHeaders(request, env);
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });

  let res;
  if (path === '/api/bug-report' && request.method === 'POST') res = await handleBugReport(request, env, d);
  else if (path === '/api/stats/event' && request.method === 'POST') res = await handleStatsEvent(request, env, d);
  else if ((path === '/api/stats/weekly' || path === '/dashboard') && request.method === 'GET') {
    if (!dashboardAuthorized(request, url, env)) res = json({ ok: false, error: 'unauthorized' }, 401);
    else {
      const weekParam = url.searchParams.get('week') || '';
      const week = /^\d{4}-W\d{2}$/.test(weekParam) ? weekParam : kstWeek(d.now());
      const stats = await weeklyStats(env, week);
      if (path === '/dashboard') {
        res = new Response(dashboardHtml(stats), {
          headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' },
        });
      } else res = json(stats);
    }
  } else if (path === '/api/notice' && request.method === 'GET') res = await handleNotice(env);
  else if (path === '/health' && request.method === 'GET') res = json({ ok: true });
  else res = json({ ok: false, error: 'not_found' }, 404);

  for (const [k, v] of Object.entries(cors)) res.headers.set(k, v);
  return res;
}

export default {
  fetch(request, env) {
    return handleRequest(request, env);
  },
};
