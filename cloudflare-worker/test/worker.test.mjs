import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import worker, { handleRequest, remask, remaskDeep, resetRateLimits, kstWeek, BUG_REPORT_REPO } from '../src/index.js';

class MemoryKV {
  constructor(init = {}) { this.map = new Map(Object.entries(init)); }
  async get(k) { return this.map.has(k) ? this.map.get(k) : null; }
  async put(k, v) { this.map.set(k, String(v)); }
  async list({ prefix = '' } = {}) {
    return { keys: [...this.map.keys()].filter((k) => k.startsWith(prefix)).map((name) => ({ name })), list_complete: true };
  }
}

const NOW = Date.parse('2026-12-27T09:00:00Z');

function env(extra = {}) {
  return { STATS_KV: new MemoryKV(), NOTICE_KV: new MemoryKV(), DASHBOARD_TOKEN: 'dash-test-token', GITHUB_TOKEN: 'gh-test-token', ...extra };
}

function githubMock(status = 201) {
  const calls = [];
  const fn = async (url, init) => {
    calls.push({ url, init });
    return new Response(JSON.stringify({ number: 42 }), { status });
  };
  fn.calls = calls;
  return fn;
}

const deps = (fetch) => ({ fetch, now: () => NOW });

function post(path, body, headers = {}) {
  return new Request('https://worker.example' + path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'CF-Connecting-IP': '203.0.113.9', ...headers },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

beforeEach(() => resetRateLimits());

test('default export has fetch handler', () => {
  assert.equal(typeof worker.fetch, 'function');
});

test('remask removes emails, API keys and tokens', () => {
  const out = remask('문의 me@example.com 키 AIzaSyABCDEFGHIJKLMNOP gsk_abcdefghijklmnop sk-abcdefghijklmn token=zzz ghp_' + 'b'.repeat(36));
  assert.ok(!out.includes('me@example.com'));
  assert.ok(!out.includes('AIzaSy'));
  assert.ok(!out.includes('gsk_abc'));
  assert.ok(!out.includes('sk-abc'));
  assert.ok(!out.includes('zzz'));
  assert.ok(!out.includes('ghp_bbb'));
  const deep = remaskDeep({ description: 'ok', email: 'x@y.zz', nested: { apiKey: 'abc' }, device: 'SM' });
  assert.equal(deep.description, 'ok');
  assert.equal(deep.email, '[삭제]');
  assert.equal(deep.nested.apiKey, '[삭제]');
  assert.equal(deep.device, 'SM');
});

test('bug report creates a re-masked GitHub issue in the private repo', async () => {
  const gh = githubMock();
  const res = await handleRequest(post('/api/bug-report', {
    versionName: '5.26.214',
    description: '재생이 멈춰요 me@example.com AIzaSyABCDEFGHIJKLMNOP',
    recentErrors: ['Bearer abcdef123456'],
    apiKey: 'should-not-leak',
  }), env(), deps(gh));
  assert.equal(res.status, 201);
  assert.deepEqual(await res.json(), { ok: true, issue: 42 });
  assert.equal(gh.calls.length, 1);
  assert.equal(gh.calls[0].url, `https://api.github.com/repos/${BUG_REPORT_REPO}/issues`);
  assert.equal(gh.calls[0].init.headers.Authorization, 'Bearer gh-test-token');
  const sent = gh.calls[0].init.body;
  assert.ok(!sent.includes('me@example.com'));
  assert.ok(!sent.includes('AIzaSy'));
  assert.ok(!sent.includes('abcdef123456'));
  assert.ok(!sent.includes('should-not-leak'));
});

test('bug report validates input', async () => {
  const gh = githubMock();
  assert.equal((await handleRequest(post('/api/bug-report', 'not json'), env(), deps(gh))).status, 400);
  assert.equal((await handleRequest(post('/api/bug-report', { description: '   ' }), env(), deps(gh))).status, 400);
  assert.equal((await handleRequest(post('/api/bug-report', { description: 'x'.repeat(4001) }), env(), deps(gh))).status, 400);
  assert.equal((await handleRequest(post('/api/bug-report', { description: 'y'.repeat(40 * 1024) }), env(), deps(gh))).status, 413);
  assert.equal(gh.calls.length, 0);
});

test('bug report is rate limited per client', async () => {
  const gh = githubMock();
  const e = env();
  for (let i = 0; i < 5; i++) {
    assert.equal((await handleRequest(post('/api/bug-report', { description: '문제 ' + i }), e, deps(gh))).status, 201);
  }
  const limited = await handleRequest(post('/api/bug-report', { description: '또 문제' }), e, deps(gh));
  assert.equal(limited.status, 429);
  const other = await handleRequest(post('/api/bug-report', { description: '다른 기기' }, { 'CF-Connecting-IP': '203.0.113.10' }), e, deps(gh));
  assert.equal(other.status, 201);
});

test('bug report without GITHUB_TOKEN or with upstream failure is not a fake success', async () => {
  const gh = githubMock();
  const missing = await handleRequest(post('/api/bug-report', { description: '문제' }), env({ GITHUB_TOKEN: undefined }), deps(gh));
  assert.equal(missing.status, 503);
  assert.equal(gh.calls.length, 0);
  const failed = await handleRequest(post('/api/bug-report', { description: '문제' }), env(), deps(githubMock(401)));
  assert.equal(failed.status, 502);
});

test('stats event stores anonymous counters by day and week only', async () => {
  const e = env();
  const gh = githubMock();
  for (let i = 0; i < 3; i++) {
    const r = await handleRequest(post('/api/stats/event', { event: 'app_open', version: '5.26.214' }), e, deps(gh));
    assert.equal(r.status, 202);
  }
  await handleRequest(post('/api/stats/event', { event: 'feature_use', version: '5.26.214', feature: 'drive_backup' }), e, deps(gh));
  const keys = [...e.STATS_KV.map.keys()];
  assert.ok(keys.includes('d:2026-12-27:v:5.26.214:app_open'));
  assert.equal(e.STATS_KV.map.get(`w:${kstWeek(NOW)}:v:5.26.214:app_open`), '3');
  assert.ok(keys.every((k) => !k.includes('203.0.113')));
  assert.ok(keys.every((k) => !k.includes('@')));
});

test('stats event rejects invalid or identifying input', async () => {
  const e = env();
  const gh = githubMock();
  assert.equal((await handleRequest(post('/api/stats/event', { event: 'track', version: '5.26.214' }), e, deps(gh))).status, 400);
  assert.equal((await handleRequest(post('/api/stats/event', { event: 'app_open', version: 'me@example.com' }), e, deps(gh))).status, 400);
  assert.equal((await handleRequest(post('/api/stats/event', { event: 'feature_use', version: '5.26.214', feature: 'Device-ID 123' }), e, deps(gh))).status, 400);
  assert.equal(e.STATS_KV.map.size, 0);
});

test('weekly stats and dashboard require the dashboard token', async () => {
  const e = env();
  await handleRequest(post('/api/stats/event', { event: 'app_open', version: '5.26.214' }), e, deps(githubMock()));
  const week = kstWeek(NOW);
  assert.equal((await handleRequest(new Request('https://worker.example/api/stats/weekly'), e, deps())).status, 401);
  assert.equal((await handleRequest(new Request('https://worker.example/api/stats/weekly', { headers: { Authorization: 'Bearer wrong' } }), e, deps())).status, 401);
  assert.equal((await handleRequest(new Request('https://worker.example/dashboard?token=wrong'), e, deps())).status, 401);
  assert.equal((await handleRequest(new Request('https://worker.example/dashboard'), env({ DASHBOARD_TOKEN: undefined }), deps())).status, 401);

  const ok = await handleRequest(new Request(`https://worker.example/api/stats/weekly?week=${week}`, { headers: { Authorization: 'Bearer dash-test-token' } }), e, deps());
  assert.equal(ok.status, 200);
  const data = await ok.json();
  assert.equal(data.week, week);
  assert.equal(data.totals.app_open, 1);
  assert.equal(data.byVersion['5.26.214'].app_open, 1);

  const html = await handleRequest(new Request('https://worker.example/dashboard', { headers: { 'X-Dashboard-Token': 'dash-test-token' } }), e, deps());
  assert.equal(html.status, 200);
  assert.match(html.headers.get('Content-Type'), /text\/html/);
  assert.match(await html.text(), /주간 익명 통계/);
  const q = await handleRequest(new Request('https://worker.example/dashboard?token=dash-test-token'), e, deps());
  assert.equal(q.status, 200);
});

test('notice returns stored notice or an empty default', async () => {
  const empty = await handleRequest(new Request('https://worker.example/api/notice'), env(), deps());
  assert.deepEqual(await empty.json(), { id: '', active: false, text: '', url: '' });
  const none = await handleRequest(new Request('https://worker.example/api/notice'), env({ NOTICE_KV: undefined }), deps());
  assert.deepEqual(await none.json(), { id: '', active: false, text: '', url: '' });
  const kv = new MemoryKV({ notice: JSON.stringify({ id: 'n1', active: true, text: '주일 예배  안내 문의 a@example.com', url: 'javascript:alert(1)' }) });
  const got = await (await handleRequest(new Request('https://worker.example/api/notice'), env({ NOTICE_KV: kv }), deps())).json();
  assert.equal(got.id, 'n1');
  assert.equal(got.active, true);
  assert.equal(got.text, '주일 예배 안내 문의 [이메일 삭제]');
  assert.equal(got.url, '');
});

test('unknown routes return 404', async () => {
  assert.equal((await handleRequest(new Request('https://worker.example/nope'), env(), deps())).status, 404);
  assert.equal((await handleRequest(new Request('https://worker.example/api/bug-report'), env(), deps())).status, 404);
});
