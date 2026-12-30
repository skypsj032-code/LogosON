import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';
import worker from './worker.mjs';

test('ranks matching public titles by distinct recent installs', async () => {
    const db = new DatabaseSync(':memory:');
    db.exec(readFileSync(new URL('./schema.sql', import.meta.url), 'utf8'));
    const env = {
        DB: { prepare: sql => ({ bind: (...args) => ({
            first: async () => db.prepare(sql).get(...args),
            all: async () => ({ results: db.prepare(sql).all(...args) }),
            run: async () => db.prepare(sql).run(...args),
        }) }) },
        VOTE_LIMIT: { limit: async () => ({ success: true }) },
    };
    globalThis.caches = { default: { match: async () => null, put: async () => {} } };
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async () => Response.json([{ title: '생축같이 드려진 예수 그리스도와 찬양' }]);
    try {
        const context = { waitUntil() {} };
        const url = 'https://test.example/v1/trends';
        const install = n => 'fe43ff4f-83f7-42d7-aeb9-' + String(n).padStart(12, '0');
        const vote = (term, n) => worker.fetch(new Request(url, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ term, client: install(n) }),
        }), env, context);
        const ranks = async () => (await (await worker.fetch(new Request(url), env, context)).json()).terms;
        assert.equal((await vote('예수 그리스도', 1)).status, 204);
        await vote('예수그리스도', 1);
        await vote('예수 그리스도', 2);
        assert.deepEqual(await ranks(), []);
        await vote('예수그리스도', 3);
        for (let n = 1; n <= 4; n++) await vote('찬양', n);
        assert.deepEqual(await ranks(), ['찬양', '예수 그리스도']);
        assert.equal((await vote('010 1234 5678', 4)).status, 400);
        for (let n = 1; n <= 4; n++) await vote('비공개 정보', n);
        assert.equal(db.prepare("SELECT COUNT(*) AS total FROM votes WHERE term = '비공개정보'").get().total, 0);
        db.prepare('UPDATE votes SET seen = ?').run(Date.now() - 25 * 60 * 60 * 1000);
        assert.deepEqual(await ranks(), []);
        await worker.scheduled({}, env);
        assert.equal(db.prepare('SELECT COUNT(*) AS total FROM votes').get().total, 0);
    } finally {
        globalThis.fetch = originalFetch;
        delete globalThis.caches;
        db.close();
    }
});

test('heartbeat and admin stats stay compatible with trends', async () => {
    const db = new DatabaseSync(':memory:');
    db.exec(readFileSync(new URL('./schema.sql', import.meta.url), 'utf8'));
    const env = {
        DB: { prepare: sql => ({ bind: (...args) => ({
            first: async () => db.prepare(sql).get(...args),
            all: async () => ({ results: db.prepare(sql).all(...args) }),
            run: async () => db.prepare(sql).run(...args),
        }) }) },
        VOTE_LIMIT: { limit: async () => ({ success: true }) },
        ADMIN_TOKEN: 'qa-admin-token',
    };
    globalThis.caches = { default: { match: async () => null, put: async () => {} } };
    const client = 'a603294a-1336-4884-8610-63c8f3a6fd1a';
    const context = { waitUntil() {} };
  const beat = await worker.fetch(new Request('https://test.example/v1/heartbeat', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ client, version: '5.26.63' }),
    }), env, context);
    assert.equal(beat.status, 204);
    assert.equal(
        db.prepare('SELECT COUNT(*) AS total FROM daily_active WHERE client = ?').get(client).total,
        1,
    );
    const unauthorized = await worker.fetch(new Request('https://test.example/v1/admin/stats?period=7'), env, context);
    assert.equal(unauthorized.status, 401);
    const stats = await worker.fetch(new Request('https://test.example/v1/admin/stats?period=7', {
        headers: { Authorization: 'Bearer qa-admin-token' },
    }), env, context);
    assert.equal(stats.status, 200);
    const payload = await stats.json();
    assert.ok(Array.isArray(payload.series));
    assert.ok(Array.isArray(payload.searchTerms));
    const accessHeaders = { 'Cf-Access-Authenticated-User-Email': 'admin@example.com' };
    const noSecret = await worker.fetch(new Request('https://test.example/v1/admin/stats?period=7', {
        headers: accessHeaders,
    }), env, context);
    assert.equal(noSecret.status, 401);
    const withSecret = await worker.fetch(new Request('https://test.example/v1/admin/stats?period=7', {
        headers: accessHeaders,
    }), { ...env, ADMIN_EMAIL: 'Admin@Example.com' }, context);
    assert.equal(withSecret.status, 200);
    const otherUser = await worker.fetch(new Request('https://test.example/v1/admin/stats?period=7', {
        headers: { 'Cf-Access-Authenticated-User-Email': 'other@example.com' },
    }), { ...env, ADMIN_EMAIL: 'admin@example.com' }, context);
    assert.equal(otherUser.status, 401);
    delete globalThis.caches;
    db.close();
});
