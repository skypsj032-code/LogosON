import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');

function read(relPath) {
  return fs.readFileSync(path.join(ROOT, relPath), 'utf8');
}

const pwaHtml = read('docs/pwa/index.html');
const iphoneHtml = read('docs/iphone/index.html');
const appJs = read('docs/pwa/app.js');
const guideJs = read('docs/pwa/guide.js');
const swJs = read('docs/pwa/sw.js');
const stylesCss = read('docs/pwa/styles.css');
const guideCss = read('docs/pwa/guide.css');
const manifestRaw = read('docs/pwa/manifest.webmanifest');

function loadPureApi() {
  delete globalThis.__LOGOSON_PWA_PURE__;
  vm.runInThisContext(appJs, { filename: 'docs/pwa/app.js' });
  const exported = globalThis.__LOGOSON_PWA_PURE__;
  delete globalThis.__LOGOSON_PWA_PURE__;
  assert.ok(exported, '__LOGOSON_PWA_PURE__ should be exported');
  return exported;
}

const pure = loadPureApi();

test('JS files parse cleanly without syntax errors', () => {
  assert.doesNotThrow(() => new vm.Script(appJs, { filename: 'docs/pwa/app.js' }));
  assert.doesNotThrow(() => new vm.Script(guideJs, { filename: 'docs/pwa/guide.js' }));
  assert.doesNotThrow(() => new vm.Script(swJs, { filename: 'docs/pwa/sw.js' }));
});

test('IPW-02: microphone / ambient recording APIs are completely absent from docs/pwa and docs/iphone', () => {
  const files = [
    ['docs/pwa/index.html', pwaHtml],
    ['docs/iphone/index.html', iphoneHtml],
    ['docs/pwa/app.js', appJs],
    ['docs/pwa/guide.js', guideJs],
    ['docs/pwa/sw.js', swJs],
    ['docs/pwa/styles.css', stylesCss],
    ['docs/pwa/guide.css', guideCss]
  ];
  for (const [name, content] of files) {
    assert.doesNotMatch(content, /getUserMedia/i, `${name} must not contain getUserMedia`);
    assert.doesNotMatch(content, /MediaRecorder/i, `${name} must not contain MediaRecorder`);
  }
});

test('DOM structure, single player stage, preserved IDs, and iPhone contracts', () => {
  assert.match(pwaHtml, /5\.26\.220/);

  // Preserved legacy IDs and guide contracts
  for (const id of [
    'search-form', 'bible66-card', 'church-guide-card', 'pwa-backup-card',
    'home-sermon-replays', 'sermon-list', 'praise-list', 'live-card',
    'bible-card', 'sleep-form', 'guide-open', 'guide-troubleshooting'
  ]) {
    assert.ok(pwaHtml.includes(`id="${id}"`), `index.html must keep id="${id}"`);
  }

  // Single <video id="player"> outside <section class="screen"> and no duplicate slots
  const videoMatches = pwaHtml.match(/<video\b/g) || [];
  assert.equal(videoMatches.length, 1, 'Exactly one <video> element must exist');
  assert.ok(pwaHtml.includes('id="player"'));
  assert.ok(!pwaHtml.includes('player-slot-praise'), '#player-slot-praise must be removed');
  assert.ok(!pwaHtml.includes('id="home-sermons"'), '#home-sermons duplicate section must be removed');

  const stagePos = pwaHtml.indexOf('id="player-stage"');
  const firstScreenPos = pwaHtml.indexOf('<section class="screen"');
  assert.ok(stagePos > 0 && stagePos < firstScreenPos, '#player-stage must sit above <section class="screen">');

  // New core elements
  for (const id of [
    'mini-player', 'oled-overlay', 'confirm-dialog', 'offline-banner',
    'update-toast', 'speed-picker', 'ab-section', 'notes-section',
    'wakelock-section', 'sleep-presets', 'sermon-year-filters',
    'sermon-category-filters', 'recent-searches', 'search-controls',
    'ios-home-banner'
  ]) {
    assert.ok(pwaHtml.includes(`id="${id}"`), `index.html must include id="${id}"`);
  }

  assert.ok(pwaHtml.includes('role="alertdialog"'));
  assert.ok(!appJs.includes('window.confirm'), 'app.js must use custom alertdialog instead of window.confirm');

  // VoiceOver: all 4 screen sections labelled by screen-title
  const labelledScreens = pwaHtml.match(/<section class="screen"[^>]*aria-labelledby="screen-title"/g) || [];
  assert.equal(labelledScreens.length, 4, 'All 4 .screen sections must have aria-labelledby="screen-title"');

  // guide.js contracts & /iphone/ metadata
  assert.ok(pwaHtml.includes('data-ios-guide'));
  assert.ok(pwaHtml.includes('data-screen-capture'));
  assert.ok(iphoneHtml.includes('data-guide-page="shared"'));
  assert.ok(iphoneHtml.includes('og:description'));
  assert.ok(iphoneHtml.includes('prefers-color-scheme: dark'));
  assert.ok(iphoneHtml.includes('apple-mobile-web-app-status-bar-style'));
  assert.ok(iphoneHtml.includes('id="shared-share"'));
  assert.ok(guideJs.includes('ios-home-banner'));
  assert.ok(guideJs.includes('무음 스위치'));
  assert.ok(guideJs.includes('Apple Watch'));
  assert.ok(guideJs.includes('파일에 저장'));
  assert.ok(guideJs.includes('성경대학'));
});

test('CSS accessibility, 48px touch targets, single .tabbar declaration, and safe stack', () => {
  assert.match(stylesCss, /font-size:\s*max\(1rem,\s*16px\)/);
  assert.match(stylesCss, /\.btn\.small\s*\{[^}]*min-height:\s*48px/);
  assert.match(stylesCss, /\.btn\.icon\s*\{[^}]*min-height:\s*48px/);
  assert.match(stylesCss, /\.chip\s*\{[^}]*min-height:\s*48px/);
  assert.match(stylesCss, /body\.has-mini-player\s+\.tabbar\.is-compact\s*\{\s*transform:\s*none;/);
  assert.match(stylesCss, /prefers-contrast:\s*more/);
  assert.match(stylesCss, /prefers-reduced-motion:\s*reduce/);

  const hiddenStageRule = stylesCss.match(/\.player-stage\[data-stage="hidden"\]\s*\{([^}]*)\}/);
  assert.ok(hiddenStageRule, '.player-stage[data-stage="hidden"] rule must exist');
  assert.doesNotMatch(hiddenStageRule[1], /display\s*:\s*none/i, 'hidden player stage must not use display: none');

  const topLevelTabbars = stylesCss.match(/^\.tabbar\s*\{/gm) || [];
  assert.equal(topLevelTabbars.length, 1, '.tabbar base rule must be declared once');
});

test('Service Worker cache version and safe SKIP_WAITING update flow', () => {
  assert.ok(swJs.includes("logoson-pwa-5.26.223-v9"));
  assert.ok(swJs.includes('SKIP_WAITING'));
  const installBlock = swJs.match(/addEventListener\('install'[\s\S]*?\}\);/);
  assert.ok(installBlock);
  assert.ok(!installBlock[0].includes('skipWaiting()'), 'install handler must not force skipWaiting()');
  assert.ok(appJs.includes('SKIP_WAITING'));
  assert.ok(appJs.includes('mediaSession'));
});

test('manifest.webmanifest is valid JSON with shortcuts and icons', () => {
  const manifest = JSON.parse(manifestRaw);
  assert.equal(manifest.name, 'LogosON');
  assert.equal(manifest.display, 'standalone');
  assert.equal(manifest.start_url, './');
  assert.ok(Array.isArray(manifest.icons) && manifest.icons.length >= 2);
  assert.ok(Array.isArray(manifest.shortcuts) && manifest.shortcuts.length >= 3);
  const urls = manifest.shortcuts.map((s) => s.url);
  assert.deepEqual(urls, ['./?tab=live', './?tab=praise', './?tab=more']);
});

test('Pure logic: Bible 66 books count (39 OT + 27 NT)', () => {
  assert.equal(pure.BIBLE_BOOKS.length, 66);
  assert.equal(pure.BIBLE_BOOKS.filter((b) => b[2] === 'ot').length, 39);
  assert.equal(pure.BIBLE_BOOKS.filter((b) => b[2] === 'nt').length, 27);
});

test('Pure logic: sermon, praise, sign, and Chinese separation', () => {
  const sun4 = { id: '1', title: '주일 2부 예배 설교', date: '2026-12-27', url: 'https://cdn.example/se20261227-sun4.mp4', category: '설교' };
  const sun5 = { id: '2', title: '주일 5부 감사찬양', date: '2026-12-27', url: 'https://cdn.example/se20261227-sun5.mp4', category: '설교' };
  const sign = { id: '3', title: '주일 2부 예배(수어)', date: '2026-12-27', url: 'https://cdn.example/se20261227-sign.mp4', category: '설교' };
  const chn = { id: '4', title: '주일 2부 예배(중국어)', date: '2026-12-27', url: 'https://cdn.example/se20261227-chn.mp4', category: '설교' };

  assert.equal(pure.sermonMediaKind(sun4.url), 'sun4');
  assert.equal(pure.isGeneralSermon(sun4), true);
  assert.equal(pure.isGeneralSermon(sun5), false);
  assert.equal(pure.isPraiseHubVideo(sun5), true);
  assert.equal(pure.isGeneralSermon(sign), false);
  assert.equal(pure.isGeneralSermon(chn), false);

  const merged = pure.mergePraise([], [sun4, sun5]);
  assert.equal(merged.length, 1);
  assert.equal(merged[0].id, '2');
  assert.equal(merged[0].category, '찬양');
});

test('Pure logic: sermon year/category extraction and filtering', () => {
  const items = [
    { id: '1', title: '주일 2부 예배 말씀', date: '2026-12-27', sourceCategory: '' },
    { id: '2', title: '수요 2부 예배', date: '2026-12-23', sourceCategory: '' },
    { id: '3', title: '금요철야예배 설교', date: '2025-11-14', sourceCategory: '' },
    { id: '4', title: '새벽예배 기도', date: '2025-10-01', sourceCategory: '' },
    { id: '5', title: '특별 부흥성회', date: '2024-08-05', sourceCategory: '' }
  ];
  assert.deepEqual(pure.extractAvailableYears(items), ['2026', '2025', '2024']);
  assert.equal(pure.classifySermonCategory(items[0]), '주일');
  assert.equal(pure.classifySermonCategory(items[1]), '수요');
  assert.equal(pure.classifySermonCategory(items[2]), '금요');
  assert.equal(pure.classifySermonCategory(items[3]), '새벽');
  assert.equal(pure.classifySermonCategory(items[4]), '기타');

  assert.equal(pure.filterSermons(items, '2026', '전체').length, 2);
  assert.equal(pure.filterSermons(items, '2026', '수요').length, 1);
  assert.equal(pure.filterSermons(items, 'all', '기타').length, 1);
});

test('Pure logic: search type filter and sort order', () => {
  const items = [
    { id: 'a', title: '주일 설교', date: '2025-01-01', url: 'https://cdn.example/se20250101-sun4.mp4', category: '검색' },
    { id: 'b', title: '특송 찬양', date: '2026-06-01', url: 'https://cdn.example/so123.mp4', category: '찬양' },
    { id: 'c', title: '수요 설교', date: '2026-03-01', url: 'https://cdn.example/se20260301-sun4.mp4', category: '검색' }
  ];
  assert.deepEqual(pure.filterAndSortSearch(items, 'all', 'newest').map((x) => x.id), ['b', 'c', 'a']);
  assert.deepEqual(pure.filterAndSortSearch(items, 'all', 'oldest').map((x) => x.id), ['a', 'c', 'b']);
  assert.deepEqual(pure.filterAndSortSearch(items, 'sermon', 'newest').map((x) => x.id), ['c', 'a']);
  assert.deepEqual(pure.filterAndSortSearch(items, 'praise', 'newest').map((x) => x.id), ['b']);
});

test('Pure logic: continue watching legacy compatibility, completion threshold, pruning, and formatting', () => {
  // Legacy numeric position
  assert.deepEqual(pure.normalizePositionRecord(125.9), { pos: 125, dur: 0, updatedAt: 0 });
  assert.equal(pure.normalizePositionRecord(0), null);
  // Modern object position
  assert.deepEqual(pure.normalizePositionRecord({ pos: 600, dur: 3600, updatedAt: 1700000000000 }), {
    pos: 600, dur: 3600, updatedAt: 1700000000000
  });

  // Completion rules: >= 95% OR < 10s left
  assert.equal(pure.isCompletedPosition(950, 1000), true);
  assert.equal(pure.isCompletedPosition(991, 1000), true);
  assert.equal(pure.isCompletedPosition(900, 1000), false);
  assert.equal(pure.isCompletedPosition(900, 0), false);

  // Prune keeps newest 100 by updatedAt
  const bigMap = {};
  for (let i = 1; i <= 120; i++) {
    bigMap[`v${i}`] = { pos: 30, dur: 600, updatedAt: i * 1000 };
  }
  const pruned = pure.prunePositions(bigMap, 100);
  assert.equal(Object.keys(pruned).length, 100);
  assert.ok(pruned.v120 && pruned.v21 && !pruned.v20);

  assert.equal(pure.formatClock(65), '01:05');
  assert.equal(pure.formatClock(3661), '1:01:01');
  assert.equal(pure.formatRemaining(600, 1800), '10:00 / 30:00 · 20분 남음');
  assert.equal(pure.formatRemaining(1760, 1800), '29:20 / 30:00 · 거의 다 들었어요');
  assert.equal(pure.formatRemaining(120, 0), '02:00부터 이어보기');
});

test('Pure logic: A-B repeat auto-swap, backup v1/v2 validation, deep link parsing, and next worship', () => {
  assert.deepEqual(pure.normalizeAbRange(120, 45), { a: 45, b: 120, swapped: true });
  assert.deepEqual(pure.normalizeAbRange(30, 90), { a: 30, b: 90, swapped: false });

  const v1 = { format: 'logoson-pwa-backup', version: 1, bookmarks: [{ id: '1' }], playlist: [], recent: [], positions: { '1': 42 } };
  const v2 = { format: 'logoson-pwa-backup', version: 2, bookmarks: [{ id: '1' }], playlist: [{ id: '2' }], recent: [{ id: '3' }], positions: { '3': { pos: 10, dur: 100, updatedAt: 1 } }, notes: { '3': [{ id: 'n1', time: 10, text: '아멘' }, { id: 'n2', time: 20, text: '기도' }] } };
  assert.equal(pure.validateBackupPayload(v1), true);
  assert.equal(pure.validateBackupPayload(v2), true);
  assert.equal(pure.validateBackupPayload({ format: 'wrong', version: 2 }), false);
  assert.equal(pure.validateBackupPayload({ format: 'logoson-pwa-backup', version: 99 }), false);
  assert.deepEqual(pure.summarizeBackupPayload(v2), { bookmarks: 1, playlist: 1, recent: 1, positions: 1, notes: 2 });

  assert.deepEqual(pure.parseDeepLink('?tab=praise&video=999&search=로마서&book=시편'), {
    tab: 'praise', video: '999', search: '로마서', book: '시편'
  });
  assert.deepEqual(pure.parseDeepLink('?tab=invalid'), {
    tab: '', video: '', search: '', book: ''
  });

  assert.equal(pure.formatSpeedLabel(0.75), '0.75x');
  assert.equal(pure.formatSpeedLabel(1), '1.0x');
  assert.equal(pure.formatSpeedLabel(1.25), '1.25x');
  assert.equal(pure.formatSpeedLabel(1.5), '1.5x');
  assert.equal(pure.formatSpeedLabel(1.75), '1.75x');
  assert.equal(pure.formatSpeedLabel(2), '2.0x');

  const next = pure.computeNextWorship(new Date(2026, 11, 30, 10, 0, 0));
  assert.ok(next.text.startsWith('다음 예배: '));
  assert.ok(next.mins > 0);
});
