/* LogosON 5.26.220 — 무료 아이폰 PWA (순수 JS, 외부 라이브러리 없음) */
(function () {
  'use strict';

  // 공식 교회 주소 (logosbox_app/lib/data/church_api.dart, ybs_catalog.dart, bible_college_api.dart 기준)
  var API = 'https://app.yonsei.or.kr/pro/';
  var YBS_HOME = 'https://www.ybstv.com/main/main.html';
  var YOUTUBE_EMBED_LIST = 'https://www.youtube.com/embed/videoseries?list=';
  var YOUTUBE_PLAYLIST = 'https://www.youtube.com/playlist?list=';
  var SPEED_OPTIONS = [0.75, 1, 1.25, 1.5, 1.75, 2];
  var SERMON_CATEGORIES = ['전체', '주일', '수요', '금요', '새벽', '기타'];
  var SERMON_PAGE_SIZE = 12;

  // 성경대학 기본 목록 (bible_college_api.dart fallbackPlaylists, 2026-12-25 확인)
  var BIBLE_PLAYLISTS = [
    ['PLNXuorg4gUD8', '2027 복음의 이해(마가복음 통독)', '동영상 17개', '7N3-SYp2O88'],
    ['PLaxEQMN_PFOk', '2026 신앙의 이해', '동영상 6개', 'WOXjn5bCwvE'],
    ['PLbOYtxKGBLcI', '2026 (8월 로마서 통독) 구원의 이해', '동영상 6개', 'AOOlOum2ex8'],
    ['PLKL8yXIYqFXxGYsR8T43NYanfPuDoME1I', '생명수 침례교회 (마가복음 세미나)', '동영상 6개', 'It0agnRXuyo'],
    ['PLKL8yXIYqFXy5rZ0NcrT3Kf1s6QWxlq-V', '2025 연세성경학교(가을) 주제편2', '동영상 11개', 'i6uP1F1XLUQ'],
    ['PLKL8yXIYqFXyLsOoTU1lc6kpy2o_60XdE', '2025 신앙의 이해 (갈라디아서, 야고보서, 히브리서 통독)', '동영상 5개', 'YVKiQDFtI2I'],
    ['PLKL8yXIYqFXyjAfnhZxWbWAnHahnz6Tz2', '2025 (7월) 로마서 통독', '동영상 6개', 'PPlEMeQUdXw'],
    ['PLKL8yXIYqFXwd_Os5IRPihi9R8i20TkAe', '2025 연세성경학교(봄) 주제편1', '에피소드 12개', 'ekUFsl1SDl4'],
    ['PLKL8yXIYqFXyF0pd2RXXplwTzWNULlM4U', '2025 구원의 이해 (로마서 통독)', '동영상 5개', 'LBCnini5aj0'],
    ['PLKL8yXIYqFXwm82krtMGhK5E9XAIJsMw-', '2025 복음의 이해 (마가복음 통독)', '동영상 6개', 'xeRWxg-9nb8'],
    ['PLKL8yXIYqFXw-tNFU9SSSVqShC2oV6-5x', '2024 연세성경학교(가을) 신약2', '동영상 12개', 'fkE4KaTXkI4'],
    ['PLKL8yXIYqFXy9tFABJ70zzg4f5iUxjvDx', '2024 연세성경학교(봄) 신약1', '에피소드 12개', 'IyW-CF3AReY'],
    ['PLKL8yXIYqFXxf6RLhZK4mZE2Npu7ArOxo', '2024 겨울 계절학기 (로마서)', '동영상 6개', 'X-Qtjpw92-I'],
    ['PLKL8yXIYqFXza8p9wOYRv04dOlKtCrlIb', '2024 겨울 계절학기 (마가복음)', '에피소드 10개', 'Fmc2eOknAWA'],
    ['PLKL8yXIYqFXwcFkOioWSJ_xNv_-DpnHxZ', '2024년 마가복음 세미나(for 대청 새내기)', '동영상 7개', 'lSba6eaMRzU'],
    ['PLKL8yXIYqFXxpCt7Sl_HKvRHvAg3KdN2-', '2023 가울 연세성경학교  가을학기 구약II 지혜서/선지서', '에피소드 11개', '8CWUVYh6kaU'],
    ['PLKL8yXIYqFXzf7zZZUbOXBJo-xrQwO7h3', '2023 로마서 세미나(청년 직분자)', '동영상 12개', '-uf_rbK_K5E'],
    ['PLKL8yXIYqFXyj_4cskPzeKNHY5EtETsQD', '2023 연세성경학교 봄학기 구약I 역사서', '동영상 13개', 'D47-kzHH3JE'],
    ['PLKL8yXIYqFXzfd3xOMTRXwWKZJf3e5dU7', '마가복음 (2022 장년 직분자)여름성경학교', '동영상 8개', 'pyN3W3jjotI'],
    ['PLKL8yXIYqFXz1PJaGOJ9sGy32u0Z1G_HR', '2021 가을 (신약2)', '동영상 10개', '2N0d29WjlV4'],
    ['PLKL8yXIYqFXzePSfntF_s3rXODrNhOM2N', '2021 봄 (신약1)', '동영상 12개', '92t0hNGMKPI'],
    ['PLKL8yXIYqFXy-KEZ_JYt9CTq_c8824gAi', '선지서(2020)', '동영상 20개', 'g0is-yZuGfg'],
    ['PLKL8yXIYqFXwV-3SJ79b8G3J87w_t9ufz', '지혜서(2020)', '동영상 6개', 'Up6YwxZXReQ'],
    ['PLKL8yXIYqFXzNsToJv1Qk2jS0Xb7sasx5', '구약의 역사서 17권(창세기~에스더)', '동영상 40개', 'jc0mbpKJStw'],
    ['PLKL8yXIYqFXwjF_QKyUyt6X1XaX3QN7Zs', '365 평신도성경대학(구약편)', '동영상 86개', 'dCAkSVGhzvM']
  ];

  var KEYS = {
    bookmarks: 'logoson.pwa.bookmarks',
    recent: 'logoson.pwa.recent',
    playlist: 'logoson.pwa.playlist',
    theme: 'logoson.pwa.theme',
    font: 'logoson.pwa.font',
    praiseContinuous: 'logoson.pwa.praiseContinuous',
    positions: 'logoson.pwa.positions',
    speed: 'logoson.pwa.speed',
    notes: 'logoson.pwa.notes',
    sleep: 'logoson.pwa.sleep',
    recentSearches: 'logoson.pwa.recentSearches'
  };

  // 성경 66권 (구약 39권 · 신약 27권)
  var BIBLE_BOOKS = [
    ['창세기', '창', 'ot'], ['출애굽기', '출', 'ot'], ['레위기', '레', 'ot'], ['민수기', '민', 'ot'], ['신명기', '신', 'ot'],
    ['여호수아', '수', 'ot'], ['사사기', '삿', 'ot'], ['룻기', '룻', 'ot'], ['사무엘상', '삼상', 'ot'], ['사무엘하', '삼하', 'ot'],
    ['열왕기상', '왕상', 'ot'], ['열왕기하', '왕하', 'ot'], ['역대상', '대상', 'ot'], ['역대하', '대하', 'ot'], ['에스라', '스', 'ot'],
    ['느헤미야', '느', 'ot'], ['에스더', '에', 'ot'], ['욥기', '욥', 'ot'], ['시편', '시', 'ot'], ['잠언', '잠', 'ot'],
    ['전도서', '전', 'ot'], ['아가', '아', 'ot'], ['이사야', '사', 'ot'], ['예레미야', '렘', 'ot'], ['예레미야애가', '애', 'ot'],
    ['에스겔', '겔', 'ot'], ['다니엘', '단', 'ot'], ['호세아', '호', 'ot'], ['요엘', '욜', 'ot'], ['아모스', '암', 'ot'],
    ['오바댜', '옵', 'ot'], ['요나', '욘', 'ot'], ['미가', '미', 'ot'], ['나훔', '나', 'ot'], ['하박국', '합', 'ot'],
    ['스바냐', '습', 'ot'], ['학개', '학', 'ot'], ['스가랴', '슥', 'ot'], ['말라기', '말', 'ot'],
    ['마태복음', '마', 'nt'], ['마가복음', '막', 'nt'], ['누가복음', '눅', 'nt'], ['요한복음', '요', 'nt'], ['사도행전', '행', 'nt'],
    ['로마서', '롬', 'nt'], ['고린도전서', '고전', 'nt'], ['고린도후서', '고후', 'nt'], ['갈라디아서', '갈', 'nt'], ['에베소서', '엡', 'nt'],
    ['빌립보서', '빌', 'nt'], ['골로새서', '골', 'nt'], ['데살로니가전서', '살전', 'nt'], ['데살로니가후서', '살후', 'nt'],
    ['디모데전서', '딤전', 'nt'], ['디모데후서', '딤후', 'nt'], ['디도서', '딛', 'nt'], ['빌레몬서', '몬', 'nt'], ['히브리서', '히', 'nt'],
    ['야고보서', '약', 'nt'], ['베드로전서', '벧전', 'nt'], ['베드로후서', '벧후', 'nt'], ['요한일서', '요일', 'nt'],
    ['요한이서', '요이', 'nt'], ['요한삼서', '요삼', 'nt'], ['유다서', '유', 'nt'], ['요한계시록', '계', 'nt']
  ];

  // 공식 예배 시간표 (-1=매일, 0=일, 3=수, 5=금)
  var WORSHIP_SLOTS = [
    [-1, 5, 10, '새벽예배'],
    [0, 7, 50, '주일 1부 예배'], [0, 9, 50, '주일 2부 예배'], [0, 12, 40, '주일 3부 예배'],
    [0, 15, 40, '주일 4부 예배'], [0, 19, 20, '주일 5부 예배'],
    [3, 14, 30, '수요 1부 예배'], [3, 19, 10, '수요 2부 예배'],
    [5, 20, 40, '금요철야예배']
  ];

  var TITLES = { home: '홈', live: '라이브', praise: '찬양', more: '더보기' };

  // ---------- 순수 로직 헬퍼 (자동 테스트에서 직접 검증) ----------
  function isHttp(url) { return /^https?:\/\//i.test(url || ''); }
  function httpsify(url) { return (url || '').replace(/^http:\/\//i, 'https://'); }

  function sermonMediaKind(url) {
    var m = /(?:^|\/)se\d{8}(?:_\d+)?-([^/?#]+)\.mp4(?=$|[/?#])/i.exec(String(url || ''));
    return m ? m[1].toLowerCase() : '';
  }

  function isPraiseHubVideo(v) {
    if (!v || typeof v !== 'object') return false;
    var category = String(v.sourceCategory || '').replace(/\s+/g, '');
    var categories = ['예배찬양', '예물찬양', '특송', '예물찬양·특송', '예배특송·찬양',
      '예배특송·연주', '찬양대', '찬양기도', '찬양기도·집회', '주일5부감사찬양기도', '금요찬양모임', '집회'];
    return sermonMediaKind(v.url) === 'sun5' ||
      categories.indexOf(category) >= 0 ||
      /(?:[?&])cd=(?:BS111|BS20[0-4])(?:&|#|$)/i.test(String(v.url || '')) ||
      /(?:[?&])cd=(?:BS111|BS20[0-4])(?:&|#|$)/i.test(String(v.detailUrl || '')) ||
      /\/so\d+/i.test(String(v.url || '')) ||
      new RegExp('예배\\s*찬양|예물\\s*찬양|특송|찬양대|찬양\\s*기도').test(String(v.title || '')) ||
      /^\s*(?:[\[(【]\s*)?집회\s*(?:[\])】]|[:|\-–]|$)/.test(String(v.title || '')) ||
      /^\s*[\[(【]\s*(?:찬양|찬송|성가대)\s*[\])】]/.test(String(v.title || ''));
  }

  function isGeneralSermon(v) {
    if (!v || typeof v !== 'object') return false;
    var kind = sermonMediaKind(v.url);
    if (kind === 'sun5' || kind === 'sign' || kind === 'chn') return false;
    return !isPraiseHubVideo(v);
  }

  function mergePraise(praise, extra) {
    var urls = Object.create(null);
    var ids = Object.create(null);
    praise.forEach(function (v) { urls[v.url] = true; ids[v.id] = true; });
    var out = praise.slice();
    var added = false;
    extra.forEach(function (v) {
      if (sermonMediaKind(v.url) !== 'sun5' && !isPraiseHubVideo(v)) return;
      if (urls[v.url] || ids[v.id]) return;
      urls[v.url] = true;
      ids[v.id] = true;
      var copy = {};
      Object.keys(v).forEach(function (k) { copy[k] = v[k]; });
      copy.category = '찬양';
      out.push(copy);
      added = true;
    });
    if (added) {
      out = out.map(function (v, i) { return { v: v, i: i }; }).sort(function (a, b) {
        if (a.v.date !== b.v.date) return a.v.date < b.v.date ? 1 : -1;
        return a.i - b.i;
      }).map(function (x) { return x.v; });
    }
    return out;
  }

  function labelSearchVideo(v) {
    if (!v || !isPraiseHubVideo(v) || v.category === '찬양') return v;
    var copy = {};
    Object.keys(v).forEach(function (k) { copy[k] = v[k]; });
    copy.category = '찬양';
    return copy;
  }

  function extractSermonYear(item) {
    if (!item) return '';
    var m = /(?:^|\D)(20\d{2}|19\d{2})(?:\D|$)/.exec(String(item.date || ''));
    if (m) return m[1];
    m = /(?:^|\D)(20\d{2}|19\d{2})(?:\D|$)/.exec(String(item.title || ''));
    return m ? m[1] : '';
  }

  function extractAvailableYears(items) {
    var seen = Object.create(null);
    var years = [];
    (items || []).forEach(function (item) {
      var y = extractSermonYear(item);
      if (y && !seen[y]) {
        seen[y] = true;
        years.push(y);
      }
    });
    return years.sort(function (a, b) { return a < b ? 1 : a > b ? -1 : 0; });
  }

  function classifySermonCategory(item) {
    var text = String((item && item.title) || '') + ' ' + String((item && item.sourceCategory) || '');
    if (/주일/.test(text)) return '주일';
    if (/수요/.test(text)) return '수요';
    if (/금요/.test(text)) return '금요';
    if (/새벽/.test(text)) return '새벽';
    return '기타';
  }

  function filterSermons(items, year, category) {
    return (items || []).filter(function (item) {
      if (year && year !== 'all' && extractSermonYear(item) !== year) return false;
      if (category && category !== '전체' && classifySermonCategory(item) !== category) return false;
      return true;
    });
  }

  function filterAndSortSearch(items, typeFilter, sortOrder) {
    var list = (items || []).filter(function (v) {
      if (typeFilter === 'praise') return v.category === '찬양' || isPraiseHubVideo(v);
      if (typeFilter === 'sermon') return v.category !== '찬양' && !isPraiseHubVideo(v);
      return true;
    });
    var indexed = list.map(function (v, i) { return { v: v, i: i }; });
    indexed.sort(function (a, b) {
      var da = String(a.v.date || '');
      var db = String(b.v.date || '');
      if (da !== db) {
        if (sortOrder === 'oldest') return da < db ? -1 : 1;
        return da < db ? 1 : -1;
      }
      return sortOrder === 'oldest' ? b.i - a.i : a.i - b.i;
    });
    return indexed.map(function (x) { return x.v; });
  }

  function normalizePositionRecord(raw) {
    if (typeof raw === 'number') {
      if (!isFinite(raw) || raw <= 0) return null;
      return { pos: Math.floor(raw), dur: 0, updatedAt: 0 };
    }
    if (raw && typeof raw === 'object') {
      var pos = Number(raw.pos);
      if (!isFinite(pos) || pos <= 0) return null;
      var dur = Number(raw.dur);
      var updatedAt = Number(raw.updatedAt);
      return {
        pos: Math.floor(pos),
        dur: isFinite(dur) && dur > 0 ? Math.floor(dur) : 0,
        updatedAt: isFinite(updatedAt) && updatedAt > 0 ? updatedAt : 0
      };
    }
    return null;
  }

  function isCompletedPosition(pos, dur) {
    var p = Number(pos) || 0;
    var d = Number(dur) || 0;
    if (!isFinite(p) || !isFinite(d) || d <= 0) return false;
    return (p / d >= 0.95) || ((d - p) < 10);
  }

  function prunePositions(map, maxCount) {
    var limit = typeof maxCount === 'number' && maxCount > 0 ? maxCount : 100;
    var out = {};
    if (!map || typeof map !== 'object') return out;
    var entries = Object.keys(map).map(function (id) {
      var rec = normalizePositionRecord(map[id]);
      return rec ? { id: id, rec: rec } : null;
    }).filter(Boolean);
    entries.sort(function (a, b) { return b.rec.updatedAt - a.rec.updatedAt; });
    entries.slice(0, limit).forEach(function (entry) { out[entry.id] = entry.rec; });
    return out;
  }

  function formatClock(sec) {
    var total = Math.max(0, Math.floor(Number(sec) || 0));
    var h = Math.floor(total / 3600);
    var m = Math.floor((total % 3600) / 60);
    var s = total % 60;
    var pad = function (n) { return (n < 10 ? '0' : '') + n; };
    return h > 0 ? (h + ':' + pad(m) + ':' + pad(s)) : (pad(m) + ':' + pad(s));
  }

  function formatRemaining(pos, dur) {
    var p = Math.max(0, Math.floor(Number(pos) || 0));
    var d = Math.max(0, Math.floor(Number(dur) || 0));
    if (d > 0) {
      var rem = Math.max(0, d - p);
      if (rem < 60) return formatClock(p) + ' / ' + formatClock(d) + ' · 거의 다 들었어요';
      var mins = Math.ceil(rem / 60);
      return formatClock(p) + ' / ' + formatClock(d) + ' · ' + mins + '분 남음';
    }
    return formatClock(p) + '부터 이어보기';
  }

  function normalizeAbRange(a, b) {
    if (typeof a === 'number' && typeof b === 'number' && isFinite(a) && isFinite(b)) {
      if (a > b) return { a: b, b: a, swapped: true };
      return { a: a, b: b, swapped: false };
    }
    return { a: a, b: b, swapped: false };
  }

  function validateBackupPayload(data) {
    if (!data || typeof data !== 'object') return false;
    if (data.format !== 'logoson-pwa-backup') return false;
    return data.version === 1 || data.version === 2;
  }

  function summarizeBackupPayload(data) {
    var bookmarks = Array.isArray(data && data.bookmarks) ? data.bookmarks.length : 0;
    var playlist = Array.isArray(data && data.playlist) ? data.playlist.length : 0;
    var recent = Array.isArray(data && data.recent) ? data.recent.length : 0;
    var positions = data && data.positions && typeof data.positions === 'object' ? Object.keys(data.positions).length : 0;
    var notes = 0;
    if (data && data.notes && typeof data.notes === 'object') {
      Object.keys(data.notes).forEach(function (k) {
        if (Array.isArray(data.notes[k])) notes += data.notes[k].length;
      });
    }
    return { bookmarks: bookmarks, playlist: playlist, recent: recent, positions: positions, notes: notes };
  }

  function formatSpeedLabel(rate) {
    var val = Number(rate);
    if (!isFinite(val) || val <= 0) val = 1;
    var text = val % 1 === 0 ? val.toFixed(1) : val.toFixed(2).replace(/0$/, '');
    return text + 'x';
  }

  function parseDeepLink(searchStr) {
    var out = { tab: '', video: '', search: '', book: '' };
    var raw = String(searchStr || '');
    if (!raw) return out;
    var params;
    try {
      params = new URLSearchParams(raw.charAt(0) === '?' ? raw.slice(1) : raw);
    } catch (e) {
      return out;
    }
    var tab = (params.get('tab') || '').trim().toLowerCase();
    if (TITLES[tab]) out.tab = tab;
    out.video = (params.get('video') || '').trim();
    out.search = (params.get('search') || '').trim();
    out.book = (params.get('book') || '').trim();
    return out;
  }

  function computeNextWorship(nowDate) {
    var now = nowDate instanceof Date ? nowDate : new Date();
    var bestDiff = Infinity;
    var bestName = '새벽예배';
    for (var i = 0; i < WORSHIP_SLOTS.length; i++) {
      var slot = WORSHIP_SLOTS[i];
      for (var d = 0; d <= 7; d++) {
        var dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + d, slot[1], slot[2], 0, 0);
        if (slot[0] !== -1 && dt.getDay() !== slot[0]) continue;
        var diff = dt.getTime() - now.getTime();
        if (diff > 0 && diff < bestDiff) {
          bestDiff = diff;
          bestName = slot[3];
          break;
        }
      }
    }
    var mins = Math.max(1, Math.ceil(bestDiff / 60000));
    var hours = Math.floor(mins / 60);
    var rem = mins % 60;
    var left = hours > 0 ? (rem > 0 ? hours + '시간 ' + rem + '분 후' : hours + '시간 후') : (mins + '분 후');
    return { name: bestName, mins: mins, text: '다음 예배: ' + bestName + ' · ' + left };
  }

  var PURE_API = {
    BIBLE_BOOKS: BIBLE_BOOKS,
    WORSHIP_SLOTS: WORSHIP_SLOTS,
    SPEED_OPTIONS: SPEED_OPTIONS,
    SERMON_CATEGORIES: SERMON_CATEGORIES,
    isHttp: isHttp,
    httpsify: httpsify,
    sermonMediaKind: sermonMediaKind,
    isPraiseHubVideo: isPraiseHubVideo,
    isGeneralSermon: isGeneralSermon,
    mergePraise: mergePraise,
    labelSearchVideo: labelSearchVideo,
    extractSermonYear: extractSermonYear,
    extractAvailableYears: extractAvailableYears,
    classifySermonCategory: classifySermonCategory,
    filterSermons: filterSermons,
    filterAndSortSearch: filterAndSortSearch,
    normalizePositionRecord: normalizePositionRecord,
    isCompletedPosition: isCompletedPosition,
    prunePositions: prunePositions,
    formatClock: formatClock,
    formatRemaining: formatRemaining,
    normalizeAbRange: normalizeAbRange,
    validateBackupPayload: validateBackupPayload,
    summarizeBackupPayload: summarizeBackupPayload,
    parseDeepLink: parseDeepLink,
    formatSpeedLabel: formatSpeedLabel,
    computeNextWorship: computeNextWorship
  };

  if (typeof globalThis !== 'undefined') globalThis.__LOGOSON_PWA_PURE__ = PURE_API;
  if (typeof document === 'undefined') return;

  function $(id) { return document.getElementById(id); }

  function load(key, fallback) {
    try {
      var raw = localStorage.getItem(key);
      return raw == null ? fallback : JSON.parse(raw);
    } catch (e) { return fallback; }
  }
  function save(key, value) {
    try { localStorage.setItem(key, JSON.stringify(value)); } catch (e) { /* 저장 공간 없음 */ }
  }

  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  }

  function motionReduced() {
    return !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  }

  // ---------- 상태 ----------
  var savedSpeed = Number(load(KEYS.speed, 1));
  if (SPEED_OPTIONS.indexOf(savedSpeed) < 0) savedSpeed = 1;

  var state = {
    tab: 'home',
    sermons: [],
    praise: [],
    searchQuery: '',
    searchResults: [],
    searchType: 'all',
    searchSort: 'newest',
    sermonYear: 'all',
    sermonCategory: '전체',
    sermonLimit: SERMON_PAGE_SIZE,
    bibleResults: [],
    testament: 'ot',
    selectedBook: '',
    live: null,
    liveStatus: 'loading', // 'loading' | 'open' | 'closed' | 'error'
    current: null,
    queue: [],
    queueIndex: -1,
    queueKind: '',
    praiseContinuous: load(KEYS.praiseContinuous, true) !== false,
    speed: savedSpeed,
    ab: { a: null, b: null },
    airplayAvailable: false,
    wakeLockWanted: false,
    wakeLockSentinel: null,
    oledOpen: false,
    pendingVideoId: '',
    sermonsDone: false,
    praiseDone: false,
    booted: false
  };

  var player = $('player');

  // ---------- 테마 / 글자 크기 / 동적 theme-color ----------
  function syncThemeMeta() {
    var prefersDark = !!(window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches);
    var prefersContrast = !!(window.matchMedia && window.matchMedia('(prefers-contrast: more)').matches);
    var isDark = themeChoice === 'dark' || (themeChoice !== 'light' && prefersDark);
    var color = isDark ? '#000000' : (prefersContrast ? '#FFFFFF' : '#F7F5F2');
    var themeMeta = document.querySelector('meta[name="theme-color"]');
    if (themeMeta) themeMeta.setAttribute('content', color);
    var statusMeta = document.querySelector('meta[name="apple-mobile-web-app-status-bar-style"]');
    if (statusMeta) statusMeta.setAttribute('content', isDark ? 'black' : 'default');
  }

  function applyTheme(choice) {
    var root = document.documentElement;
    if (choice === 'light' || choice === 'dark') root.setAttribute('data-theme', choice);
    else root.removeAttribute('data-theme');
    document.querySelectorAll('[data-theme-choice]').forEach(function (b) {
      b.setAttribute('aria-pressed', String(b.getAttribute('data-theme-choice') === choice));
    });
    syncThemeMeta();
  }

  function applyFont(choice) {
    if (choice === 'large') document.documentElement.setAttribute('data-font', 'large');
    else document.documentElement.removeAttribute('data-font');
    document.querySelectorAll('[data-font-choice]').forEach(function (b) {
      b.setAttribute('aria-pressed', String(b.getAttribute('data-font-choice') === choice));
    });
    measureBottomStack();
  }

  var themeChoice = load(KEYS.theme, 'system');
  var fontChoice = load(KEYS.font, 'normal');
  applyTheme(themeChoice);
  applyFont(fontChoice);

  if (window.matchMedia) {
    var darkMq = window.matchMedia('(prefers-color-scheme: dark)');
    var contrastMq = window.matchMedia('(prefers-contrast: more)');
    if (darkMq.addEventListener) darkMq.addEventListener('change', syncThemeMeta);
    if (contrastMq.addEventListener) contrastMq.addEventListener('change', syncThemeMeta);
  }

  // ---------- 하단 안전 스택 실측 (ResizeObserver) ----------
  function measureBottomStack() {
    var root = document.documentElement;
    var tabbar = document.querySelector('.tabbar');
    var mini = $('mini-player');
    if (tabbar) {
      var th = Math.max(68, Math.ceil(tabbar.getBoundingClientRect().height || 68));
      root.style.setProperty('--tabbar-actual-h', th + 'px');
    }
    if (mini && !mini.hidden) {
      var mh = Math.ceil(mini.getBoundingClientRect().height || 0);
      root.style.setProperty('--mini-player-h', (mh > 0 ? mh + 8 : 0) + 'px');
    } else {
      root.style.setProperty('--mini-player-h', '0px');
    }
  }

  if (typeof window.ResizeObserver === 'function') {
    var stackObserver = new ResizeObserver(measureBottomStack);
    var tb = document.querySelector('.tabbar');
    var mp = $('mini-player');
    if (tb) stackObserver.observe(tb);
    if (mp) stackObserver.observe(mp);
  }
  window.addEventListener('resize', measureBottomStack, { passive: true });

  // ---------- 커스텀 확인 대화상자 (alertdialog) ----------
  var confirmState = {
    open: false,
    onConfirm: null,
    returnFocus: null,
    inertNodes: []
  };

  function closeConfirmDialog(accepted) {
    if (!confirmState.open) return;
    var cb = confirmState.onConfirm;
    var prev = confirmState.returnFocus;
    confirmState.open = false;
    confirmState.onConfirm = null;
    confirmState.returnFocus = null;
    $('confirm-overlay').hidden = true;
    confirmState.inertNodes.forEach(function (x) { x.n.inert = x.inert; });
    confirmState.inertNodes = [];
    if (!state.oledOpen) document.documentElement.classList.remove('modal-open');
    document.removeEventListener('keydown', onConfirmKey, true);
    if (accepted && typeof cb === 'function') cb();
    if (prev && document.contains(prev) && typeof prev.focus === 'function') {
      prev.focus({ preventScroll: true });
    }
  }

  function onConfirmKey(e) {
    if (!confirmState.open) return;
    var dialog = $('confirm-dialog');
    if (e.key === 'Escape') {
      e.preventDefault();
      closeConfirmDialog(false);
    } else if (e.key === 'Tab') {
      var btns = [ $('confirm-cancel'), $('confirm-ok') ];
      var first = btns[0], last = btns[1];
      if (e.shiftKey && (document.activeElement === first || !dialog.contains(document.activeElement))) {
        e.preventDefault(); last.focus();
      } else if (!e.shiftKey && (document.activeElement === last || !dialog.contains(document.activeElement))) {
        e.preventDefault(); first.focus();
      }
    }
  }

  function openConfirmDialog(opts) {
    closeConfirmDialog(false);
    confirmState.open = true;
    confirmState.onConfirm = opts.onConfirm || null;
    confirmState.returnFocus = opts.returnFocusEl || document.activeElement;
    $('confirm-title').textContent = opts.title || '확인';
    $('confirm-desc').textContent = opts.message || '';
    var cancelBtn = $('confirm-cancel');
    var okBtn = $('confirm-ok');
    cancelBtn.textContent = opts.cancelText || '취소';
    okBtn.textContent = opts.confirmText || '삭제';
    okBtn.className = 'btn confirm-ok ' + (opts.danger === false ? 'primary' : 'danger');

    var overlay = $('confirm-overlay');
    confirmState.inertNodes = [];
    Array.prototype.forEach.call(document.body.children, function (n) {
      if (n === overlay || n.tagName === 'SCRIPT') return;
      confirmState.inertNodes.push({ n: n, inert: !!n.inert });
      n.inert = true;
    });
    overlay.hidden = false;
    document.documentElement.classList.add('modal-open');
    document.addEventListener('keydown', onConfirmKey, true);
    cancelBtn.focus({ preventScroll: true });
  }

  $('confirm-cancel').addEventListener('click', function () { closeConfirmDialog(false); });
  $('confirm-ok').addEventListener('click', function () { closeConfirmDialog(true); });
  $('confirm-overlay').addEventListener('click', function (e) {
    if (e.target === $('confirm-overlay')) closeConfirmDialog(false);
  });

  // ---------- 단일 플레이어 스테이지 & 미니 플레이어 ----------
  function updatePlayerStage() {
    var stage = $('player-stage');
    if (!stage) return;
    var visible = state.tab === 'live' || (state.tab === 'praise' && !!state.current);
    stage.setAttribute('data-stage', visible ? 'visible' : 'hidden');
    stage.inert = !visible;
    stage.setAttribute('aria-hidden', String(!visible));
    var praiseGuide = $('praise-guide-entry');
    if (praiseGuide && window.__LOGOSON_GUIDE__ && window.__LOGOSON_GUIDE__.isIos) {
      praiseGuide.hidden = state.tab === 'praise' && !!state.current;
    }
    updateMiniPlayer();
  }

  function updateMiniPlayer() {
    var mini = $('mini-player');
    if (!mini) return;
    var item = state.current;
    var visible = !!item && (state.tab === 'home' || state.tab === 'more');
    mini.hidden = !visible;
    document.body.classList.toggle('has-mini-player', visible);
    if (visible) {
      setTabCompact(false);
      $('mini-title').textContent = item.title;
      var thumbWrap = $('mini-thumb-wrap');
      thumbWrap.textContent = '';
      if (item.live) {
        thumbWrap.appendChild(el('span', 'mini-live-badge', 'LIVE'));
      } else if (item.thumbnail && isHttp(item.thumbnail)) {
        var img = el('img', 'mini-thumb');
        img.src = item.thumbnail; img.alt = '';
        thumbWrap.appendChild(img);
      } else {
        thumbWrap.appendChild(el('span', '', item.category === '찬양' ? '♪' : '▶'));
      }
      var backBtn = $('mini-back');
      if (backBtn) backBtn.hidden = !!item.live;
      syncPlaybackUi();
    }
    measureBottomStack();
  }

  // ---------- 탭 & 히스토리 ----------
  function pushTabHistory(tab) {
    if (!window.history || !window.history.pushState) return;
    try {
      var u = new URL(window.location.href);
      if (tab === 'home') u.searchParams.delete('tab');
      else u.searchParams.set('tab', tab);
      u.searchParams.delete('video');
      window.history.pushState({ tab: tab }, '', u.pathname + u.search + u.hash);
    } catch (e) { /* noop */ }
  }

  function showTab(tab, opts) {
    if (!TITLES[tab]) tab = 'home';
    var changed = state.tab !== tab;
    if (changed && state.tab === 'live' && relayResetGesture) relayResetGesture();
    state.tab = tab;
    document.querySelectorAll('.screen').forEach(function (s) {
      s.hidden = s.getAttribute('data-screen') !== tab;
    });
    var tabs = document.querySelectorAll('.tab');
    var tabbar = document.querySelector('.tabbar');
    tabs.forEach(function (b, i) {
      if (b.getAttribute('data-tab') === tab) {
        b.setAttribute('aria-current', 'page');
        if (tabbar) tabbar.style.setProperty('--tab-index', String(i));
      } else {
        b.removeAttribute('aria-current');
      }
    });
    setTabCompact(false);
    lastScrollY = 0;
    var titleEl = $('screen-title');
    titleEl.textContent = TITLES[tab];
    updatePlayerStage();
    if (!(opts && opts.keepScroll)) window.scrollTo(0, 0);
    if (tab === 'more') renderSaved();
    if (tab === 'home') { renderContinue(); renderHero(); }
    if (state.booted && changed && !(opts && opts.fromHistory)) {
      pushTabHistory(tab);
    }
    if (state.booted && !(opts && opts.skipFocus)) {
      titleEl.focus({ preventScroll: true });
    }
  }

  window.addEventListener('popstate', function (e) {
    var tab = (e.state && e.state.tab) || parseDeepLink(window.location.search).tab || 'home';
    showTab(tab, { fromHistory: true });
  });

  // ---------- 탭바: 아래로 스크롤하면 줄이기 (미니 플레이어 활성 시 축소 비활성) ----------
  var lastScrollY = 0;
  var scrollFrame = 0;
  function setTabCompact(on) {
    var bar = document.querySelector('.tabbar');
    var effective = on && !document.body.classList.contains('has-mini-player');
    if (bar && bar.classList.contains('is-compact') !== effective) {
      bar.classList.toggle('is-compact', effective);
    }
  }
  window.addEventListener('scroll', function () {
    if (scrollFrame || document.hidden) return;
    scrollFrame = window.requestAnimationFrame(function () {
      scrollFrame = 0;
      if (document.hidden || document.body.classList.contains('has-mini-player')) {
        setTabCompact(false);
        return;
      }
      var max = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
      var y = Math.max(0, Math.min(max, window.scrollY || 0));
      var delta = y - lastScrollY;
      if (y <= 2 || y >= max - 2) {
        setTabCompact(false);
        lastScrollY = y;
      } else if (delta > 6 && y > 24) {
        setTabCompact(true);
        lastScrollY = y;
      } else if (delta < -6) {
        setTabCompact(false);
        lastScrollY = y;
      }
    });
  }, { passive: true });

  document.querySelector('.tabbar').addEventListener('focusin', function (e) {
    if (e.target && e.target.matches(':focus-visible')) setTabCompact(false);
  });

  // ---------- 오프라인 / 온라인 배너 ----------
  var onlineBannerTimer = null;
  function syncOnlineStatus(fromEvent) {
    var banner = $('offline-banner');
    if (!banner) return;
    if (onlineBannerTimer) { clearTimeout(onlineBannerTimer); onlineBannerTimer = null; }
    if (navigator.onLine === false) {
      banner.classList.remove('is-online');
      banner.textContent = '인터넷 연결이 끊겼어요. 저장된 목록과 메모만 볼 수 있어요.';
      banner.hidden = false;
    } else if (fromEvent) {
      banner.classList.add('is-online');
      banner.textContent = '인터넷에 다시 연결됐어요.';
      banner.hidden = false;
      onlineBannerTimer = setTimeout(function () {
        banner.hidden = true;
      }, 3000);
    } else {
      banner.hidden = true;
    }
  }
  window.addEventListener('offline', function () { syncOnlineStatus(true); });
  window.addEventListener('online', function () { syncOnlineStatus(true); });
  syncOnlineStatus(false);

  // ---------- 데이터 통신 ----------
  var pendingRequests = [];
  function fetchJson(path) {
    return new Promise(function (resolve, reject) {
      function run() {
        if (document.hidden) { pendingRequests.push({ run: run, controller: null }); return; }
        var controller = window.AbortController ? new AbortController() : null;
        var request = { run: run, controller: controller, canceled: false };
        pendingRequests.push(request);
        var opts = { cache: 'no-store', credentials: 'omit' };
        if (controller) opts.signal = controller.signal;
        fetch(API + path, opts).then(function (res) {
          if (!res.ok) throw new Error('HTTP ' + res.status);
          return res.text();
        }).then(function (text) {
          var data = JSON.parse(text);
          if (request.canceled) return;
          if (document.hidden) { defer(); return; }
          remove();
          resolve(data);
        }).catch(function (err) {
          if (request.canceled) return;
          remove();
          reject(err);
        });
        function remove() {
          var i = pendingRequests.indexOf(request);
          if (i >= 0) pendingRequests.splice(i, 1);
        }
        function defer() {
          remove();
          request.canceled = true;
          pendingRequests.push({ run: run, controller: null });
        }
        request.defer = function () {
          defer();
          if (controller) controller.abort();
        };
      }
      run();
    });
  }

  function normalizeVideo(v, category) {
    if (!v || typeof v !== 'object') return null;
    var url = httpsify(String(v.url || '').trim());
    var title = String(v.title || '').trim();
    if (!title || !isHttp(url)) return null;
    return {
      id: v.seq != null ? String(v.seq) : url,
      title: title,
      date: String(v.date || '').trim(),
      url: url,
      thumbnail: httpsify(String(v.thumbnail || '').trim()),
      category: category || '',
      sourceCategory: v.category != null ? String(v.category) : '',
      detailUrl: v.detail_url != null ? String(v.detail_url) : ''
    };
  }

  function flattenList(decoded, category) {
    var out = [];
    if (!Array.isArray(decoded)) return out;
    decoded.forEach(function (node) {
      if (!node || typeof node !== 'object') return;
      if (Array.isArray(node.items)) {
        node.items.forEach(function (g) {
          var vids = g && Array.isArray(g.videos) ? g.videos : (g && g.url ? [g] : []);
          vids.forEach(function (v) { var n = normalizeVideo(v, category); if (n) out.push(n); });
        });
      } else if (Array.isArray(node.videos)) {
        node.videos.forEach(function (v) { var n = normalizeVideo(v, category); if (n) out.push(n); });
      } else if (node.url) {
        var n = normalizeVideo(node, category);
        if (n) out.push(n);
      }
    });
    var seen = {};
    return out.filter(function (v) { if (seen[v.id]) return false; seen[v.id] = true; return true; });
  }

  function errorBox(container, message, retryAction) {
    container.textContent = '';
    container.appendChild(el('p', 'muted', message));
    var row = el('div', 'row wrap');
    if (retryAction) {
      var b = el('button', 'btn small', '다시 시도');
      b.type = 'button';
      b.setAttribute('data-action', retryAction);
      row.appendChild(b);
    }
    var a = el('a', 'btn small', 'YBS 홈페이지에서 보기');
    a.href = YBS_HOME; a.target = '_blank'; a.rel = 'noopener';
    row.appendChild(a);
    container.appendChild(row);
  }

  // ---------- 홈 히어로 카드 (생방송 승격 / 다음 예배 / 오류) ----------
  function renderHero() {
    var badge = $('hero-badge');
    var title = $('hero-title');
    var sub = $('hero-sub');
    var primaryBtn = $('hero-primary-btn');
    var refreshBtn = $('hero-refresh-btn');
    if (!badge || !title || !sub || !primaryBtn) return;

    badge.textContent = '';
    if (state.live && state.live.open) {
      badge.classList.add('is-live');
      var dot = el('span', 'live-dot');
      dot.setAttribute('aria-hidden', 'true');
      badge.appendChild(dot);
      badge.appendChild(document.createTextNode('지금 생방송 중'));
      title.textContent = state.live.message || '연세중앙교회 예배 생방송';
      sub.textContent = '지금 실시간 예배가 방송되고 있어요. 바로 들어가서 함께 예배해요.';
      primaryBtn.textContent = '생방송 바로 보기';
      primaryBtn.setAttribute('data-action', 'play-live');
      if (refreshBtn) refreshBtn.hidden = true;
    } else if (state.liveStatus === 'error') {
      badge.classList.remove('is-live');
      badge.textContent = '확인 실패';
      title.textContent = '말씀과 찬양을 언제 어디서나';
      sub.textContent = '생방송 상태를 확인하지 못했어요. 새로고침하거나 라이브 탭에서 확인해 주세요.';
      primaryBtn.textContent = '실시간 예배 보기';
      primaryBtn.setAttribute('data-action', 'open-live');
      if (refreshBtn) refreshBtn.hidden = false;
    } else {
      badge.classList.remove('is-live');
      badge.textContent = '다음 예배';
      title.textContent = '말씀과 찬양을 언제 어디서나';
      sub.textContent = computeNextWorship(new Date()).text;
      primaryBtn.textContent = '실시간 예배 보기';
      primaryBtn.setAttribute('data-action', 'open-live');
      if (refreshBtn) refreshBtn.hidden = false;
    }
  }

  // ---------- 설교 / 찬양 / 라이브 로드 ----------
  var movedPraise = [];
  var basePraise = null;

  function updateMergedPraise() {
    if (basePraise === null) return;
    state.praise = mergePraise(basePraise, movedPraise);
    renderVideoList($('praise-list'), state.praise, 'praise');
    tryResolvePendingVideo();
  }

  function storeMovedPraise(list) {
    movedPraise = list.filter(isPraiseHubVideo).filter(function (v) {
      var kind = sermonMediaKind(v.url);
      return kind !== 'sign' && kind !== 'chn';
    });
  }

  function renderSermonFilters() {
    var yearBox = $('sermon-year-filters');
    var catBox = $('sermon-category-filters');
    if (yearBox) {
      yearBox.textContent = '';
      var years = ['all'].concat(extractAvailableYears(state.sermons));
      if (years.indexOf(state.sermonYear) < 0) state.sermonYear = 'all';
      years.forEach(function (y) {
        var b = el('button', 'chip', y === 'all' ? '전체 연도' : (y + '년'));
        b.type = 'button';
        b.setAttribute('data-sermon-year', y);
        b.setAttribute('aria-pressed', String(state.sermonYear === y));
        yearBox.appendChild(b);
      });
    }
    if (catBox) {
      catBox.textContent = '';
      SERMON_CATEGORIES.forEach(function (c) {
        var b = el('button', 'chip', c);
        b.type = 'button';
        b.setAttribute('data-sermon-cat', c);
        b.setAttribute('aria-pressed', String(state.sermonCategory === c));
        catBox.appendChild(b);
      });
    }
  }

  function renderSermonsSection() {
    renderSermonFilters();
    var filtered = filterSermons(state.sermons, state.sermonYear, state.sermonCategory);
    var visible = filtered.slice(0, state.sermonLimit);
    renderVideoList($('sermon-list'), visible, 'sermon', filtered);
    var moreWrap = $('sermon-more-wrap');
    var moreBtn = $('sermon-more-btn');
    if (moreWrap && moreBtn) {
      var remaining = filtered.length - visible.length;
      if (remaining > 0) {
        moreWrap.hidden = false;
        moreBtn.textContent = '더 보기 (남은 ' + remaining + '건)';
      } else {
        moreWrap.hidden = true;
      }
    }
  }

  function loadSermons() {
    var listEl = $('sermon-list');
    listEl.textContent = '';
    listEl.appendChild(el('p', 'muted', '불러오는 중…'));
    if ($('sermon-more-wrap')) $('sermon-more-wrap').hidden = true;
    state.sermonLimit = SERMON_PAGE_SIZE;
    return fetchJson('tv_list.php?mt=&pg=1&key=B139&list_qty=100').then(function (d) {
      var list = flattenList(d, '설교');
      state.sermons = list.filter(isGeneralSermon);
      storeMovedPraise(list);
      renderSermonsSection();
      updateMergedPraise();
      state.sermonsDone = true;
      tryResolvePendingVideo();
    }).catch(function () {
      state.sermonsDone = true;
      tryResolvePendingVideo();
      var msg = '설교 목록을 불러오지 못했어요. 인터넷 연결을 확인하거나 YBS 홈페이지에서 보실 수 있어요.';
      errorBox($('sermon-list'), msg, 'refresh-sermons');
    });
  }

  function loadPraise() {
    var c = $('praise-list');
    c.textContent = '';
    c.appendChild(el('p', 'muted', '불러오는 중…'));
    basePraise = null;
    return fetchJson('tv_list.php?mt=&pg=1&key=B140&list_qty=40').then(function (d) {
      basePraise = flattenList(d, '찬양');
      state.praiseDone = true;
      updateMergedPraise();
    }).catch(function () {
      basePraise = null;
      state.praiseDone = true;
      tryResolvePendingVideo();
      errorBox(c, '찬양 목록을 불러오지 못했어요. 인터넷 연결을 확인하거나 YBS 홈페이지에서 보실 수 있어요.', 'refresh-praise');
    });
  }

  var relayResetGesture = function () {};
  // ---------- 비밀번호로 여는 라이브 (방송 주소는 메모리에만 보관) ----------
  var RELAY_KEY = 'logoson.pwa.displayPref';
  var relayGeneration = 0;
  var liveLoadSequence = 0;
  var officialLiveFlag = '';
  var relayWrong = 0;
  var relayBlockedUntil = 0;
  var relayDialog = null;

  function relayPassword() {
    try { return localStorage.getItem(RELAY_KEY) || ''; } catch (e) { return ''; }
  }

  function relayFetch(url, options, read) {
    return new Promise(function (resolve, reject) {
      var controller = window.AbortController ? new AbortController() : null;
      var opts = Object.assign({ cache: 'no-store', credentials: 'omit', referrerPolicy: 'no-referrer' }, options || {});
      if (controller) opts.signal = controller.signal;
      var timer = setTimeout(function () {
        if (controller) controller.abort();
        reject(new Error('timeout'));
      }, 4000);
      fetch(url, opts).then(read).then(function (value) {
        clearTimeout(timer);
        resolve(value);
      }, function (err) {
        clearTimeout(timer);
        reject(err);
      });
    });
  }

  function relayDecode(data) {
    try {
      if (!data || data.v !== 1 || typeof data.s !== 'string') return '';
      var binary = atob(data.s);
      var escaped = '';
      for (var i = 0; i < binary.length; i++) {
        escaped += '%' + ('0' + binary.charCodeAt(i).toString(16)).slice(-2);
      }
      var url = decodeURIComponent(escaped);
      if (url.indexOf('https://') !== 0 || url.slice(-5) !== '.m3u8' || /[\s\\]/.test(url)) return '';
      var parsed = new URL(url);
      if (parsed.protocol !== 'https:' || !parsed.hostname || parsed.username || parsed.password) return '';
      return url;
    } catch (e) { return ''; }
  }

  function relayRequest(password) {
    return relayFetch('https://logoson-live.search-trends.workers.dev/v1/live', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ p: password })
    }, function (res) {
      if (res.status !== 200) return { status: res.status, url: '' };
      return res.json().then(function (data) {
        return { status: 200, url: relayDecode(data) };
      });
    });
  }

  function relayPlaylist(url) {
    return relayFetch(url, null, function (res) {
      if (res.status !== 200) throw new Error('playlist unavailable');
      return res.text();
    });
  }

  function relayIsActive(url) {
    return relayPlaylist(url).then(function (master) {
      var lines = master.split(/\r?\n/);
      var expectUri = false;
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line) continue;
        if (line.indexOf('#EXT-X-STREAM-INF') === 0) { expectUri = true; continue; }
        if (expectUri && line.charAt(0) !== '#') {
          var variant = new URL(line, url);
          if (variant.protocol !== 'https:') return false;
          return relayPlaylist(variant.href);
        }
      }
      return master;
    }).then(function (body) {
      if (!body) return false;
      var lines = body.split(/\r?\n/);
      var hasSegment = false;
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (line.indexOf('#EXT-X-ENDLIST') === 0) return false;
        if (line.indexOf('#EXTINF:') === 0) hasSegment = true;
      }
      return hasSegment;
    }).catch(function () { return false; });
  }

  function renderLiveStatus() {
    var live = state.live;
    var open = !!(live && live.open);
    var message = live ? live.message : '';
    $('live-next-worship').hidden = open;
    if (open) {
      $('live-state').textContent = '지금 생방송 중이에요.' + (message ? ' (' + message + ')' : '');
      $('live-play').hidden = false;
    } else {
      $('live-state').textContent = '지금은 라이브가 없어요.' + (message ? ' (' + message + ')' : '');
      $('live-play').hidden = true;
      renderNextWorship();
    }
    renderHero();
  }

  function relayLock() {
    try { localStorage.removeItem(RELAY_KEY); } catch (e) { /* noop */ }
    relayGeneration++;
    if (state.current && state.current.relay) stopPlayer();
    if (state.live && state.live.relay) {
      state.live = { open: false, url: '', message: state.live.message };
      state.liveStatus = 'closed';
      renderLiveStatus();
    }
  }

  function relayLoad(sequence) {
    var password = relayPassword();
    var generation = relayGeneration;
    var initialLive = state.live;
    if (!password || !initialLive) return;
    function current() {
      return sequence === liveLoadSequence && generation === relayGeneration &&
        officialLiveFlag === 'N' && relayPassword() === password;
    }
    return relayRequest(password).then(function (result) {
      if (generation !== relayGeneration || relayPassword() !== password) return null;
      if (result.status === 403) {
        relayLock();
        return null;
      }
      if (!current() || !result.url) return null;
      return relayIsActive(result.url).then(function (active) {
        return active ? result.url : null;
      });
    }).then(function (url) {
      if (!url || !current() || state.liveStatus === 'error') return;
      state.live = { open: true, url: url, message: initialLive.message, relay: true };
      state.liveStatus = 'open';
      renderLiveStatus();
    }).catch(function () { /* 기존 대기 화면과 저장된 설정을 유지 */ });
  }

  function relayBlocked() {
    if (!relayBlockedUntil) return false;
    if (Date.now() < relayBlockedUntil) return true;
    relayBlockedUntil = 0;
    relayWrong = 0;
    return false;
  }

  function openRelayDialog() {
    if (relayDialog) return;
    var previousFocus = document.activeElement;
    var overlay = el('div', 'confirm-overlay');
    var dialog = el('div', 'confirm-dialog live-entry-dialog');
    dialog.setAttribute('role', 'dialog');
    dialog.setAttribute('aria-modal', 'true');
    dialog.setAttribute('aria-label', '비밀번호');
    dialog.tabIndex = -1;
    overlay.appendChild(dialog);
    var timer = null;
    var closed = false;

    function close() {
      if (closed) return;
      closed = true;
      if (timer) clearTimeout(timer);
      var input = dialog.querySelector('input');
      if (input) input.value = '';
      overlay.remove();
      relayDialog = null;
      if (previousFocus && previousFocus.focus) previousFocus.focus({ preventScroll: true });
    }
    relayDialog = overlay;

    overlay.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(); return; }
      if (e.key !== 'Tab') return;
      var items = Array.prototype.filter.call(dialog.querySelectorAll('input, button'), function (n) { return !n.disabled; });
      if (!items.length) { e.preventDefault(); dialog.focus(); return; }
      var first = items[0], last = items[items.length - 1];
      if (e.shiftKey && (document.activeElement === first || !dialog.contains(document.activeElement))) {
        e.preventDefault(); last.focus();
      } else if (!e.shiftKey && (document.activeElement === last || !dialog.contains(document.activeElement))) {
        e.preventDefault(); first.focus();
      }
    });

    if (relayPassword()) {
      dialog.setAttribute('aria-label', '잠금 다시 걸기');
      var lock = el('button', 'btn full-btn', '잠금 다시 걸기');
      lock.type = 'button';
      lock.addEventListener('click', function () {
        relayLock();
        close();
      });
      dialog.appendChild(lock);
      overlay.addEventListener('click', function (e) { if (e.target === overlay) close(); });
      document.body.appendChild(overlay);
      lock.focus();
      return;
    }

    var form = el('form');
    var input = el('input', 'live-entry-input');
    input.type = 'password';
    input.placeholder = '비밀번호';
    input.setAttribute('aria-label', '비밀번호');
    input.autocomplete = 'off';
    input.setAttribute('autocorrect', 'off');
    input.setAttribute('autocapitalize', 'off');
    input.setAttribute('spellcheck', 'false');
    var error = el('p', 'confirm-desc live-entry-error');
    error.setAttribute('role', 'alert');
    error.hidden = true;
    var actions = el('div', 'confirm-actions');
    var cancel = el('button', 'btn', '취소');
    cancel.type = 'button';
    var ok = el('button', 'btn primary', '확인');
    ok.type = 'submit';
    actions.appendChild(cancel);
    actions.appendChild(ok);
    form.appendChild(input);
    form.appendChild(error);
    form.appendChild(actions);
    dialog.appendChild(form);
    var busy = false;

    function sync() {
      if (timer) { clearTimeout(timer); timer = null; }
      if (closed) return;
      var blocked = relayBlocked();
      input.disabled = busy || blocked;
      ok.disabled = busy || blocked;
      if (blocked) {
        error.textContent = '비밀번호가 맞지 않아요';
        error.hidden = false;
        timer = setTimeout(sync, Math.max(1, relayBlockedUntil - Date.now()));
      }
    }

    cancel.addEventListener('click', close);
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      if (closed || busy || relayBlocked()) return;
      var password = input.value;
      busy = true;
      error.hidden = true;
      error.textContent = '';
      sync();
      relayRequest(password).catch(function () { return { status: 0, url: '' }; }).then(function (result) {
        busy = false;
        if (result.status === 403) {
          relayWrong++;
          if (relayWrong >= 5) relayBlockedUntil = Date.now() + 60000;
        }
        if (closed) return;
        if (result.status === 200 && result.url) {
          try {
            localStorage.setItem(RELAY_KEY, password);
          } catch (err) {
            result = { status: 0, url: '' };
          }
          if (result.status === 200) {
            relayGeneration++;
            relayWrong = 0;
            relayBlockedUntil = 0;
            close();
            loadLive();
            return;
          }
        }
        error.textContent = result.status === 403
          ? '비밀번호가 맞지 않아요'
          : '확인하지 못했어요. 잠시 후 다시 시도해 주세요.';
        error.hidden = false;
        sync();
        if (!input.disabled) input.focus();
      });
    });

    document.body.appendChild(overlay);
    sync();
    if (!input.disabled) input.focus(); else dialog.focus();
  }

  (function bindRelayGesture() {
    var card = $('live-card');
    if (!card) return;
    var hold = null;
    var pointer = null;
    var startX = 0, startY = 0;
    var count = 0;
    var last = null;
    var triggered = false;

    function eligible() {
      if (relayDialog || $('screen-live').hidden) return false;
      if (relayPassword()) return state.liveStatus === 'closed' || state.liveStatus === 'open' || state.liveStatus === 'error';
      return officialLiveFlag === 'N' && state.liveStatus === 'closed';
    }
    function reset() { count = 0; last = null; }
    function cancelHold() {
      if (hold) clearTimeout(hold);
      hold = null;
      pointer = null;
    }

    // 길게 누를 때 브라우저의 메뉴와 텍스트 선택(돋보기)을 이 카드에서만 막는다.
    card.addEventListener('contextmenu', function (e) { e.preventDefault(); });
    card.addEventListener('selectstart', function (e) { e.preventDefault(); });
    card.addEventListener('dragstart', function (e) { e.preventDefault(); });

    card.addEventListener('pointerdown', function (e) {
      if (pointer !== null) { cancelHold(); triggered = false; return; }
      triggered = false;
      if (e.isPrimary === false || (e.pointerType === 'mouse' && e.button !== 0)) return;
      if (e.target.closest && e.target.closest('button, a, input, select, textarea')) return;
      if (!eligible()) return;
      pointer = e.pointerId;
      startX = e.clientX;
      startY = e.clientY;
      hold = setTimeout(function () {
        hold = null;
        if (!eligible()) { reset(); return; }
        triggered = true;
        var now = Date.now();
        count = last === null || now - last > 3000 || now < last ? 1 : count + 1;
        last = now;
        var selection = window.getSelection && window.getSelection();
        if (selection && selection.rangeCount && card.contains(selection.anchorNode)) selection.removeAllRanges();
      }, 500);
    });

    document.addEventListener('pointermove', function (e) {
      if (e.pointerId !== pointer) return;
      var dx = e.clientX - startX, dy = e.clientY - startY;
      if (dx * dx + dy * dy > 144) cancelHold();
    });

    function finish(e) {
      if (e.pointerId !== pointer) return;
      cancelHold();
      if (count >= 10) {
        reset();
        if (eligible()) {
          // 손을 뗀 뒤 발생하는 click이 대화상자에 전달되지 않도록 다음 턴에 연다.
          setTimeout(function () { if (eligible()) openRelayDialog(); }, 0);
        }
      }
    }
    document.addEventListener('pointerup', finish);
    document.addEventListener('pointercancel', function (e) {
      if (e.pointerId !== pointer) return;
      cancelHold();
      if (count >= 10) {
        reset();
        if (eligible()) openRelayDialog();
      }
    });
    card.addEventListener('click', function (e) {
      if (!triggered) return;
      triggered = false;
      e.preventDefault();
      e.stopPropagation();
    }, true);
    window.addEventListener('blur', function () { cancelHold(); reset(); });
    document.addEventListener('visibilitychange', function () {
      if (document.hidden) { cancelHold(); reset(); }
    });
    relayResetGesture = function () { cancelHold(); reset(); };

    window.addEventListener('storage', function (e) {
      if (e.key !== RELAY_KEY && e.key !== null) return;
      if (!relayPassword()) {
        relayGeneration++;
        if (state.current && state.current.relay) stopPlayer();
        if (state.live && state.live.relay) {
          state.live = { open: false, url: '', message: state.live.message };
          state.liveStatus = 'closed';
          renderLiveStatus();
        }
      }
    });
  })();

  function loadLive() {
    var sequence = ++liveLoadSequence;
    state.liveStatus = 'loading';
    $('live-state').textContent = '생방송 상태를 확인하고 있어요…';
    $('live-play').hidden = true;
    return fetchJson('liveurl.php?userid=').then(function (d) {
      var flag = String((d && d.liveflag) || '').trim().toUpperCase();
      var url = httpsify(String((d && d.url) || '').trim());
      var message = String((d && d.livebr) || '').trim();
      var open = flag === 'Y' && isHttp(url);
      officialLiveFlag = flag;
      state.live = { open: open, url: open ? url : '', message: message };
      state.liveStatus = open ? 'open' : 'closed';
      $('live-next-worship').hidden = open;
      if (open) {
        $('live-state').textContent = '지금 생방송 중이에요.' + (message ? ' (' + message + ')' : '');
        $('live-play').hidden = false;
      } else {
        $('live-state').textContent = '지금은 라이브가 없어요.' + (message ? ' (' + message + ')' : '');
        renderNextWorship();
      }
      renderHero();
      if (flag === 'N' && relayPassword()) return relayLoad(sequence);
      if (flag === 'N' && state.current && state.current.relay) stopPlayer();
    }).catch(function () {
      state.live = null;
      state.liveStatus = 'error';
      $('live-next-worship').hidden = true;
      $('live-state').textContent = '생방송 상태를 확인하지 못했어요. 아래 YBS 생방송 페이지에서 확인해 주세요.';
      renderHero();
    });
  }

  // ---------- 목록 렌더 ----------
  function renderVideoList(container, items, kind) {
    container.textContent = '';
    if (!items.length) {
      container.appendChild(el('p', 'muted', '표시할 영상이 없어요.'));
      return;
    }
    items.forEach(function (item, index) {
      var row = el('div', 'item');
      row.setAttribute('data-id', item.id);
      if (state.current && state.current.id === item.id) row.classList.add('playing');

      var main = el('button', 'item-main');
      main.type = 'button';
      main.setAttribute('data-play-kind', kind);
      main.setAttribute('data-play-index', String(index));
      main.setAttribute('data-play-id', item.id);
      if (item.thumbnail && isHttp(item.thumbnail)) {
        var img = el('img', 'thumb');
        img.src = item.thumbnail; img.alt = ''; img.loading = 'lazy';
        main.appendChild(img);
      } else {
        main.appendChild(el('div', 'thumb'));
      }
      var text = el('span', 'item-text');
      text.appendChild(el('span', 'item-title', item.title));
      text.appendChild(el('span', 'item-meta', [item.date, item.category].filter(Boolean).join(' · ')));
      main.appendChild(text);
      row.appendChild(main);

      var actions = el('div', 'item-actions');
      var bm = isBookmarked(item);
      var pl = inPlaylist(item);
      actions.appendChild(iconButton(bm ? '★' : '☆', '북마크', 'bookmark', item, bm));
      actions.appendChild(iconButton(pl ? '✓' : '＋', '재생목록에 담기', 'playlist-add', item, pl));
      row.appendChild(actions);
      container.appendChild(row);
    });
  }

  function iconButton(label, aria, action, item, pressed) {
    var b = el('button', 'btn icon', label);
    b.type = 'button';
    b.setAttribute('aria-label', aria + ': ' + item.title);
    b.setAttribute('title', aria);
    b.setAttribute('data-action', action);
    b.setAttribute('data-id', item.id);
    if (typeof pressed === 'boolean') b.setAttribute('aria-pressed', String(pressed));
    return b;
  }

  function findItem(id) {
    var pools = [state.sermons, state.praise, state.searchResults, state.bibleResults, getList(KEYS.playlist), getList(KEYS.bookmarks), getList(KEYS.recent)];
    for (var i = 0; i < pools.length; i++) {
      for (var j = 0; j < pools[i].length; j++) if (pools[i][j].id === id) return pools[i][j];
    }
    return null;
  }

  function refreshLists() {
    renderSermonsSection();
    renderVideoList($('praise-list'), state.praise, 'praise');
    if (state.searchQuery) renderSearchResults();
  }

  // ---------- 저장 목록 & 이어보기 위치 ----------
  function getList(key) {
    var v = load(key, []);
    return Array.isArray(v) ? v.filter(function (x) { return x && x.id && isHttp(x.url); }) : [];
  }
  function isBookmarked(item) { return getList(KEYS.bookmarks).some(function (x) { return x.id === item.id; }); }
  function inPlaylist(item) { return getList(KEYS.playlist).some(function (x) { return x.id === item.id; }); }

  function toggleBookmark(item) {
    var list = getList(KEYS.bookmarks);
    var idx = list.findIndex(function (x) { return x.id === item.id; });
    if (idx >= 0) list.splice(idx, 1); else list.unshift(item);
    save(KEYS.bookmarks, list.slice(0, 200));
    refreshLists(); renderSaved();
  }
  function togglePlaylist(item) {
    var list = getList(KEYS.playlist);
    var idx = list.findIndex(function (x) { return x.id === item.id; });
    if (idx >= 0) list.splice(idx, 1); else list.push(item);
    save(KEYS.playlist, list.slice(0, 200));
    refreshLists(); renderSaved();
  }
  function addRecent(item) {
    if (item.live) return;
    var list = getList(KEYS.recent).filter(function (x) { return x.id !== item.id; });
    list.unshift(item);
    save(KEYS.recent, list.slice(0, 30));
  }

  function getPositionsMap() {
    var raw = load(KEYS.positions, {}) || {};
    var out = {};
    if (!raw || typeof raw !== 'object') return out;
    Object.keys(raw).forEach(function (k) {
      var rec = normalizePositionRecord(raw[k]);
      if (rec) out[k] = rec;
    });
    return out;
  }

  function saveCurrentPosition(force) {
    var item = state.current;
    if (!item || item.live) return;
    var pos = Math.floor(player.currentTime || 0);
    var dur = isFinite(player.duration) && player.duration > 0 ? Math.floor(player.duration) : 0;
    if (!force && pos < 1) return;
    var positions = getPositionsMap();
    if (isCompletedPosition(pos, dur)) {
      delete positions[item.id];
    } else if (pos >= 1) {
      positions[item.id] = { pos: pos, dur: dur, updatedAt: Date.now() };
      positions = prunePositions(positions, 100);
    }
    save(KEYS.positions, positions);
  }

  function savedRow(item, kind) {
    var li = el('li');
    var b = el('button', 'grow');
    b.type = 'button';
    b.setAttribute('data-action', 'play-saved');
    b.setAttribute('data-kind', kind);
    b.setAttribute('data-id', item.id);
    b.appendChild(el('span', 'item-title', item.title));
    b.appendChild(el('span', 'item-meta', [item.date, item.category].filter(Boolean).join(' · ')));
    li.appendChild(b);
    var del = el('button', 'btn icon', '삭제');
    del.type = 'button';
    del.setAttribute('aria-label', '삭제: ' + item.title);
    del.setAttribute('data-action', 'remove-saved');
    del.setAttribute('data-kind', kind);
    del.setAttribute('data-id', item.id);
    li.appendChild(del);
    return li;
  }

  function renderSavedList(id, key, kind, emptyText) {
    var ul = $(id);
    ul.textContent = '';
    var list = getList(key);
    if (!list.length) { ul.appendChild(el('li', 'muted small', emptyText)); return; }
    list.forEach(function (item) { ul.appendChild(savedRow(item, kind)); });
  }

  function renderSaved() {
    renderSavedList('playlist-list', KEYS.playlist, 'playlist', '재생목록이 비어 있어요. 영상 옆 ＋ 버튼으로 담아 보세요.');
    renderSavedList('bookmark-list', KEYS.bookmarks, 'bookmarks', '북마크한 영상이 없어요. 영상 옆 ☆ 버튼으로 저장해 보세요.');
    renderSavedList('recent-list', KEYS.recent, 'recent', '최근 본 항목이 없어요.');
  }

  function renderContinue() {
    var box = $('home-continue');
    if (!box) return;
    box.textContent = '';
    var positions = getPositionsMap();
    var recent = getList(KEYS.recent);
    var items = recent.map(function (item) {
      var rec = positions[item.id];
      if (!rec || rec.pos < 1 || isCompletedPosition(rec.pos, rec.dur)) return null;
      return { item: item, rec: rec };
    }).filter(Boolean).slice(0, 3);
    if (!items.length) return;

    var card = el('div', 'card surface-standard');
    card.appendChild(el('h3', 'section-title tight', '이어보기'));
    var list = el('div', 'continue-list');
    items.forEach(function (entry) {
      var item = entry.item;
      var rec = entry.rec;
      var row = el('div', 'continue-item');

      var head = el('div', 'continue-head');
      var info = el('div', 'continue-info');
      info.appendChild(el('div', 'item-title', item.title));
      info.appendChild(el('div', 'item-meta', [item.date, item.category].filter(Boolean).join(' · ')));
      head.appendChild(info);

      var del = el('button', 'btn icon', '삭제');
      del.type = 'button';
      del.setAttribute('aria-label', '이어보기에서 삭제: ' + item.title);
      del.setAttribute('data-action', 'remove-continue');
      del.setAttribute('data-id', item.id);
      head.appendChild(del);
      row.appendChild(head);

      var pct = rec.dur > 0 ? Math.max(2, Math.min(100, Math.round((rec.pos / rec.dur) * 100))) : 15;
      var bar = el('div', 'continue-progress');
      bar.setAttribute('aria-hidden', 'true');
      var fillBar = el('span', 'continue-progress-fill');
      fillBar.style.width = pct + '%';
      bar.appendChild(fillBar);
      row.appendChild(bar);

      row.appendChild(el('p', 'continue-time', formatRemaining(rec.pos, rec.dur)));

      var actions = el('div', 'continue-actions');
      var isPraise = item.category === '찬양';
      var resumeBtn = el('button', 'btn primary');
      resumeBtn.type = 'button';
      resumeBtn.setAttribute('data-action', 'play-continue-resume');
      resumeBtn.setAttribute('data-id', item.id);
      var playIco = el('span', '', '▶');
      playIco.setAttribute('aria-hidden', 'true');
      resumeBtn.appendChild(playIco);
      resumeBtn.appendChild(el('span', '', isPraise ? '이어서 듣기' : '이어서 보기'));
      actions.appendChild(resumeBtn);

      var startBtn = el('button', 'btn outline');
      startBtn.type = 'button';
      startBtn.setAttribute('data-action', 'play-continue-start');
      startBtn.setAttribute('data-id', item.id);
      var restartIco = el('span', '', '↺');
      restartIco.setAttribute('aria-hidden', 'true');
      startBtn.appendChild(restartIco);
      startBtn.appendChild(el('span', '', '처음부터'));
      actions.appendChild(startBtn);

      row.appendChild(actions);
      list.appendChild(row);
    });
    card.appendChild(list);
    box.appendChild(card);
  }

  function keyForKind(kind) {
    return kind === 'playlist' ? KEYS.playlist : kind === 'bookmarks' ? KEYS.bookmarks : KEYS.recent;
  }

  // ---------- Media Session 연동 ----------
  function syncMediaSessionMetadata(item) {
    if (!('mediaSession' in navigator) || typeof window.MediaMetadata !== 'function') return;
    if (!item) {
      try { navigator.mediaSession.metadata = null; } catch (e) { /* noop */ }
      return;
    }
    var artwork = [];
    if (item.thumbnail && isHttp(item.thumbnail)) {
      artwork.push({ src: item.thumbnail, sizes: '480x270', type: 'image/jpeg' });
    }
    try {
      artwork.push({ src: new URL('./icon-192.png', window.location.href).href, sizes: '192x192', type: 'image/png' });
      artwork.push({ src: new URL('./icon-512.png', window.location.href).href, sizes: '512x512', type: 'image/png' });
    } catch (e) {
      artwork.push({ src: './icon-192.png', sizes: '192x192', type: 'image/png' });
      artwork.push({ src: './icon-512.png', sizes: '512x512', type: 'image/png' });
    }
    try {
      navigator.mediaSession.metadata = new window.MediaMetadata({
        title: item.title,
        artist: '연세중앙교회',
        album: item.live ? '예배 생방송' : (item.category || '다시보기'),
        artwork: artwork
      });
    } catch (e) { /* noop */ }
  }

  function setMediaHandler(action, fn) {
    if (!('mediaSession' in navigator) || typeof navigator.mediaSession.setActionHandler !== 'function') return;
    try { navigator.mediaSession.setActionHandler(action, fn); } catch (e) { /* 미지원 액션 무시 */ }
  }

  function syncMediaSessionHandlers() {
    if (!('mediaSession' in navigator)) return;
    var item = state.current;
    var isVod = !!item && !item.live;
    var hasQueue = isVod && state.queue.length > 1;
    setMediaHandler('play', item ? function () { player.play().catch(function () {}); } : null);
    setMediaHandler('pause', item ? function () { player.pause(); } : null);
    setMediaHandler('stop', item ? function () { stopPlayer(); } : null);
    setMediaHandler('previoustrack', hasQueue ? function () { step(-1); } : null);
    setMediaHandler('nexttrack', hasQueue ? function () { step(1); } : null);
    setMediaHandler('seekbackward', isVod ? function (details) {
      seekBy(-((details && details.seekOffset) || 10));
    } : null);
    setMediaHandler('seekforward', isVod ? function (details) {
      seekBy((details && details.seekOffset) || 10);
    } : null);
    setMediaHandler('seekto', isVod ? function (details) {
      if (details && typeof details.seekTime === 'number') seekTo(details.seekTime);
    } : null);
  }

  function syncMediaSessionPlaybackState() {
    if (!('mediaSession' in navigator)) return;
    try {
      if (!state.current) navigator.mediaSession.playbackState = 'none';
      else navigator.mediaSession.playbackState = player.paused ? 'paused' : 'playing';
    } catch (e) { /* noop */ }
  }

  function syncMediaSessionPosition() {
    if (!('mediaSession' in navigator) || typeof navigator.mediaSession.setPositionState !== 'function') return;
    var item = state.current;
    if (!item || item.live) return;
    var dur = player.duration;
    if (!isFinite(dur) || dur <= 0) return;
    var pos = Math.max(0, Math.min(player.currentTime || 0, dur));
    try {
      navigator.mediaSession.setPositionState({
        duration: dur,
        playbackRate: player.playbackRate || 1,
        position: pos
      });
    } catch (e) { /* noop */ }
  }

  // ---------- PiP · AirPlay · 배속 · 탐색 · 공유 ----------
  function supportsPiP() {
    if (!player) return false;
    if (typeof player.webkitSupportsPresentationMode === 'function') {
      try { if (player.webkitSupportsPresentationMode('picture-in-picture')) return true; } catch (e) { /* noop */ }
    }
    return !!(document.pictureInPictureEnabled && !player.disablePictureInPicture);
  }

  function togglePiP() {
    if (!player || !state.current) return;
    if (typeof player.webkitSupportsPresentationMode === 'function' &&
        typeof player.webkitSetPresentationMode === 'function' &&
        player.webkitSupportsPresentationMode('picture-in-picture')) {
      try {
        var nextMode = player.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture';
        player.webkitSetPresentationMode(nextMode);
        return;
      } catch (e) { /* fallback */ }
    }
    if (document.pictureInPictureElement) {
      document.exitPictureInPicture().catch(function () {});
    } else if (typeof player.requestPictureInPicture === 'function') {
      player.requestPictureInPicture().catch(function () {
        setStatus('이 영상은 화면 속 화면(PiP)을 열 수 없어요.');
      });
    }
  }

  function supportsAirPlay() {
    return !!(player && typeof player.webkitShowPlaybackTargetPicker === 'function' && state.airplayAvailable);
  }

  function openAirPlay() {
    if (player && typeof player.webkitShowPlaybackTargetPicker === 'function') {
      try { player.webkitShowPlaybackTargetPicker(); } catch (e) { setStatus('AirPlay 기기를 찾지 못했어요.'); }
    }
  }

  if (player && 'WebKitPlaybackTargetAvailabilityEvent' in window) {
    player.addEventListener('webkitplaybacktargetavailabilitychanged', function (e) {
      state.airplayAvailable = !!(e && e.availability === 'available');
      if (state.current) showNow(state.current);
    });
  }

  function applySpeedUi() {
    var label = formatSpeedLabel(state.speed);
    if ($('btn-speed-label')) $('btn-speed-label').textContent = label;
    document.querySelectorAll('[data-speed]').forEach(function (chip) {
      var val = Number(chip.getAttribute('data-speed'));
      chip.setAttribute('aria-pressed', String(val === state.speed));
    });
  }

  function setPlaybackSpeed(rate) {
    var val = Number(rate);
    if (SPEED_OPTIONS.indexOf(val) < 0) val = 1;
    state.speed = val;
    save(KEYS.speed, val);
    if (state.current && !state.current.live) {
      player.playbackRate = val;
    }
    applySpeedUi();
    syncPlaybackUi();
    syncMediaSessionPosition();
  }

  function seekTo(sec) {
    if (!state.current || state.current.live) return;
    var dur = isFinite(player.duration) && player.duration > 0 ? player.duration : Infinity;
    var target = Math.max(0, Math.min(dur, Number(sec) || 0));
    player.currentTime = target;
    syncPlaybackUi();
    syncMediaSessionPosition();
  }

  function seekBy(delta) {
    if (!state.current || state.current.live) return;
    seekTo((player.currentTime || 0) + delta);
  }

  function togglePlay() {
    if (!state.current) return;
    if (player.paused) {
      var p = player.play();
      if (p && p.catch) p.catch(function () { setStatus('재생 버튼을 누르면 시작돼요.'); });
    } else {
      player.pause();
    }
  }

  function buildShareUrl(item) {
    var base = window.location.origin + window.location.pathname;
    if (item && item.live) return base + '?tab=live';
    if (item && item.id) return base + '?video=' + encodeURIComponent(item.id);
    return base;
  }

  function shareCurrentVideo() {
    var item = state.current;
    if (!item) return;
    var shareUrl = buildShareUrl(item);
    var shareTitle = item.title + ' — LogosON';
    if (navigator.share) {
      navigator.share({ title: shareTitle, text: item.title, url: shareUrl }).then(function () {
        setStatus('영상 링크를 공유했어요.');
      }).catch(function (err) {
        if (err && err.name === 'AbortError') return;
        copyShareFallback(shareUrl);
      });
    } else {
      copyShareFallback(shareUrl);
    }
  }

  function copyShareFallback(url) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(url).then(function () {
        setStatus('영상 링크를 클립보드에 복사했어요.');
      }).catch(function () {
        setStatus('링크를 복사하지 못했어요.');
      });
    } else {
      setStatus('공유 링크: ' + url);
    }
  }

  // ---------- A-B 구간 반복 ----------
  function clearAb(silent) {
    state.ab = { a: null, b: null };
    if (!silent) renderAbStatus();
  }

  function renderAbStatus() {
    var node = $('ab-status');
    if (!node) return;
    var isLive = !!(state.current && state.current.live);
    if (isLive) {
      node.textContent = '생방송 중에는 A-B 구간 반복을 사용할 수 없어요.';
      return;
    }
    if (state.ab.a != null && state.ab.b != null) {
      node.textContent = '반복 중: ' + formatClock(state.ab.a) + ' ~ ' + formatClock(state.ab.b);
    } else if (state.ab.a != null) {
      node.textContent = '시작(A): ' + formatClock(state.ab.a) + ' — 끝(B) 지점을 지정해 주세요.';
    } else if (state.ab.b != null) {
      node.textContent = '끝(B): ' + formatClock(state.ab.b) + ' — 시작(A) 지점을 지정해 주세요.';
    } else {
      node.textContent = '원하는 시작(A)과 끝(B) 지점을 지정해 반복해 들을 수 있어요.';
    }
  }

  function setAbPoint(which) {
    if (!state.current || state.current.live) return;
    var nowSec = Math.floor(player.currentTime || 0);
    if (which === 'a') state.ab.a = nowSec;
    else state.ab.b = nowSec;
    var normalized = normalizeAbRange(state.ab.a, state.ab.b);
    state.ab.a = normalized.a;
    state.ab.b = normalized.b;
    if (state.ab.a != null && state.ab.b != null && state.ab.a === state.ab.b) {
      state.ab.b = state.ab.a + 1;
    }
    renderAbStatus();
    if (normalized.swapped) {
      $('ab-status').textContent += ' (A와 B 순서를 자동으로 맞췄어요.)';
    }
  }

  // ---------- 타임스탬프 메모 ----------
  function getNotesMap() {
    var raw = load(KEYS.notes, {}) || {};
    return raw && typeof raw === 'object' ? raw : {};
  }

  function getNotesForVideo(videoId) {
    var map = getNotesMap();
    var arr = map[videoId];
    return Array.isArray(arr) ? arr.slice().sort(function (a, b) { return (a.time || 0) - (b.time || 0); }) : [];
  }

  function renderNotes() {
    var ul = $('note-list');
    if (!ul) return;
    ul.textContent = '';
    var item = state.current;
    if (!item || item.live) {
      ul.appendChild(el('li', 'muted small', item && item.live ? '생방송 중에는 타임스탬프 메모를 사용할 수 없어요.' : '영상을 재생하면 이 지점에 메모를 남길 수 있어요.'));
      return;
    }
    var list = getNotesForVideo(item.id);
    if (!list.length) {
      ul.appendChild(el('li', 'muted small', '아직 저장된 메모가 없어요.'));
      return;
    }
    list.forEach(function (note) {
      var li = el('li');
      var jump = el('button', 'note-jump-btn');
      jump.type = 'button';
      jump.setAttribute('data-action', 'jump-note');
      jump.setAttribute('data-time', String(note.time || 0));
      jump.appendChild(el('span', 'note-time-badge', formatClock(note.time || 0)));
      jump.appendChild(el('span', 'note-text', note.text));
      li.appendChild(jump);

      var del = el('button', 'btn icon', '삭제');
      del.type = 'button';
      del.setAttribute('aria-label', '메모 삭제: ' + formatClock(note.time || 0) + ' ' + note.text);
      del.setAttribute('data-action', 'delete-note');
      del.setAttribute('data-note-id', note.id);
      li.appendChild(del);
      ul.appendChild(li);
    });
  }

  function addNote(text) {
    var item = state.current;
    if (!item || item.live) return;
    var clean = String(text || '').trim();
    if (!clean) return;
    var map = getNotesMap();
    var list = Array.isArray(map[item.id]) ? map[item.id] : [];
    list.push({
      id: Date.now() + '-' + Math.random().toString(36).slice(2, 6),
      time: Math.floor(player.currentTime || 0),
      text: clean,
      createdAt: Date.now(),
      title: item.title
    });
    map[item.id] = list.slice(0, 100);
    save(KEYS.notes, map);
    renderNotes();
  }

  function deleteNote(noteId) {
    var item = state.current;
    if (!item) return;
    var map = getNotesMap();
    var list = Array.isArray(map[item.id]) ? map[item.id].filter(function (n) { return n.id !== noteId; }) : [];
    if (list.length) map[item.id] = list;
    else delete map[item.id];
    save(KEYS.notes, map);
    renderNotes();
  }

  $('note-form').addEventListener('submit', function (e) {
    e.preventDefault();
    var input = $('note-input');
    if (!input) return;
    addNote(input.value);
    input.value = '';
  });

  // ---------- 화면 켜짐 유지 (Wake Lock) ----------
  function syncWakeLockUi(msg) {
    var btn = $('btn-wakelock');
    var status = $('wakelock-status');
    var supported = !!(navigator.wakeLock && typeof navigator.wakeLock.request === 'function');
    if (btn) {
      btn.disabled = !supported;
      btn.setAttribute('aria-pressed', String(state.wakeLockWanted && !!state.wakeLockSentinel));
      btn.textContent = (state.wakeLockWanted && state.wakeLockSentinel) ? '화면 켜짐 유지 켜짐' : '화면 켜짐 유지';
    }
    if (status) {
      if (msg) status.textContent = msg;
      else if (!supported) status.textContent = '이 브라우저에서는 화면 켜짐 유지를 지원하지 않아요.';
      else if (state.wakeLockWanted && state.wakeLockSentinel) status.textContent = '화면 켜짐 유지가 켜져 있어요. 화면을 벗어나면 자동으로 해제됐다가 돌아오면 다시 켜져요.';
      else status.textContent = '재생 중 화면이 꺼지지 않도록 유지하거나, 검은 OLED 절전 화면으로 들을 수 있어요.';
    }
  }

  function requestWakeLock() {
    if (!navigator.wakeLock || typeof navigator.wakeLock.request !== 'function') {
      syncWakeLockUi();
      return;
    }
    navigator.wakeLock.request('screen').then(function (sentinel) {
      state.wakeLockSentinel = sentinel;
      sentinel.addEventListener('release', function () {
        if (state.wakeLockSentinel === sentinel) state.wakeLockSentinel = null;
        syncWakeLockUi();
      });
      syncWakeLockUi();
    }).catch(function () {
      state.wakeLockSentinel = null;
      syncWakeLockUi('지금은 화면 켜짐 유지를 켤 수 없어요. 절전 모드가 켜져 있는지 확인해 주세요.');
    });
  }

  function releaseWakeLock() {
    state.wakeLockWanted = false;
    var s = state.wakeLockSentinel;
    state.wakeLockSentinel = null;
    if (s && typeof s.release === 'function') s.release().catch(function () {});
    syncWakeLockUi();
  }

  function toggleWakeLock() {
    if (state.wakeLockWanted) {
      releaseWakeLock();
    } else {
      state.wakeLockWanted = true;
      requestWakeLock();
    }
  }
  syncWakeLockUi();

  // ---------- OLED 절전 듣기 화면 ----------
  var oledPrevFocus = null;
  var oledInertNodes = [];

  function syncOledUi() {
    if (!state.oledOpen) return;
    var item = state.current;
    $('oled-title').textContent = item ? item.title : '재생 중인 영상 없음';
    var isLive = !!(item && item.live);
    $('oled-back').hidden = isLive;
    $('oled-forward').hidden = isLive;
    var playing = !!item && !player.paused;
    $('oled-toggle').setAttribute('aria-pressed', String(playing));
    $('oled-toggle').setAttribute('aria-label', playing ? '일시정지' : '재생');
    $('oled-toggle-label').textContent = playing ? '일시정지' : '재생';
    if (!item) {
      $('oled-time').textContent = '00:00';
    } else if (isLive) {
      $('oled-time').textContent = '● 실시간 방송 중';
    } else {
      var dur = isFinite(player.duration) && player.duration > 0 ? formatClock(player.duration) : '--:--';
      $('oled-time').textContent = formatClock(player.currentTime || 0) + ' / ' + dur;
    }
  }

  function onOledKey(e) {
    if (!state.oledOpen || confirmState.open) return;
    if (e.key === 'Escape') {
      e.preventDefault();
      closeOled();
    }
  }

  function openOled() {
    if (state.oledOpen) return;
    state.oledOpen = true;
    oledPrevFocus = document.activeElement;
    var ov = $('oled-overlay');
    oledInertNodes = [];
    Array.prototype.forEach.call(document.body.children, function (n) {
      if (n === ov || n === $('confirm-overlay') || n.tagName === 'SCRIPT') return;
      oledInertNodes.push({ n: n, inert: !!n.inert });
      n.inert = true;
    });
    ov.hidden = false;
    document.documentElement.classList.add('modal-open');
    document.addEventListener('keydown', onOledKey, true);
    syncOledUi();
    renderSleep();
    $('oled-exit').focus({ preventScroll: true });
  }

  function closeOled() {
    if (!state.oledOpen) return;
    state.oledOpen = false;
    $('oled-overlay').hidden = true;
    oledInertNodes.forEach(function (x) { x.n.inert = x.inert; });
    oledInertNodes = [];
    if (!confirmState.open) document.documentElement.classList.remove('modal-open');
    document.removeEventListener('keydown', onOledKey, true);
    if (oledPrevFocus && document.contains(oledPrevFocus) && typeof oledPrevFocus.focus === 'function') {
      oledPrevFocus.focus({ preventScroll: true });
    }
  }

  // ---------- 재생 ----------
  function setStatus(text, isError) {
    var s = $('player-status');
    s.textContent = text || '';
    s.classList.toggle('error', !!isError);
  }

  function syncPlaybackUi() {
    var item = state.current;
    var playing = !!item && !player.paused;
    var isLive = !!(item && item.live);

    var toggleBtn = $('btn-play-toggle');
    if (toggleBtn) {
      toggleBtn.setAttribute('aria-pressed', String(playing));
      toggleBtn.setAttribute('aria-label', playing ? '일시정지' : '재생');
      var ico = toggleBtn.querySelector('.core-ico');
      if (ico) ico.textContent = playing ? '❚❚' : '▶';
      if ($('btn-play-label')) $('btn-play-label').textContent = playing ? '일시정지' : '재생';
    }

    var miniToggle = $('mini-toggle');
    if (miniToggle) {
      miniToggle.setAttribute('aria-pressed', String(playing));
      miniToggle.setAttribute('aria-label', playing ? '일시정지' : '재생');
      miniToggle.textContent = playing ? '❚❚' : '▶';
    }

    var cur = Math.floor(player.currentTime || 0);
    var dur = isFinite(player.duration) && player.duration > 0 ? Math.floor(player.duration) : 0;
    var timeLine = $('now-time-line');
    if (timeLine) {
      if (!item) timeLine.textContent = '';
      else if (isLive) timeLine.textContent = '● 실시간 방송';
      else timeLine.textContent = formatClock(cur) + (dur > 0 ? ' / ' + formatClock(dur) : '');
    }

    if ($('note-current-time')) {
      $('note-current-time').textContent = isLive ? '--:--' : formatClock(cur);
    }

    var miniSub = $('mini-sub');
    var miniFill = $('mini-progress-fill');
    if (item && miniSub && miniFill) {
      if (isLive) {
        miniSub.textContent = playing ? '● 실시간 방송 중' : '실시간 · 일시정지';
        miniFill.style.width = '100%';
      } else {
        var speedTxt = state.speed !== 1 ? ' · ' + state.speed + 'x' : '';
        var timeTxt = dur > 0 ? (formatClock(cur) + ' / ' + formatClock(dur)) : formatClock(cur);
        miniSub.textContent = (playing ? timeTxt : '일시정지 · ' + timeTxt) + speedTxt;
        miniFill.style.width = dur > 0 ? Math.min(100, (cur / dur) * 100) + '%' : '0%';
      }
    }

    syncOledUi();
  }

  function showNow(item) {
    $('now-playing').hidden = false;
    $('now-kind').textContent = item.live ? '실시간' : (item.category || '다시보기');
    $('now-title').textContent = item.title;
    $('now-sub').textContent = item.date || '';

    var isLive = !!item.live;
    $('btn-seek-back').disabled = isLive;
    $('btn-seek-forward').disabled = isLive;
    $('btn-speed').disabled = isLive;
    if (isLive) {
      $('speed-picker').hidden = true;
      $('btn-speed').setAttribute('aria-expanded', 'false');
    }
    applySpeedUi();

    var abBtns = ['btn-ab-a', 'btn-ab-b', 'btn-ab-clear'];
    abBtns.forEach(function (id) { if ($(id)) $(id).disabled = isLive; });
    if ($('note-input')) $('note-input').disabled = isLive;
    if ($('btn-note-save')) $('btn-note-save').disabled = isLive;
    renderAbStatus();
    renderNotes();

    var actions = $('now-actions');
    actions.textContent = '';

    if (state.queue.length > 1 && !isLive) {
      var prev = el('button', 'btn small', '이전');
      prev.type = 'button'; prev.setAttribute('data-action', 'prev');
      var next = el('button', 'btn small', '다음');
      next.type = 'button'; next.setAttribute('data-action', 'next');
      actions.appendChild(prev);
      actions.appendChild(next);
    }

    if (!isLive) {
      var bm = isBookmarked(item);
      var bmBtn = el('button', 'btn small', bm ? '★ 북마크됨' : '☆ 북마크');
      bmBtn.type = 'button';
      bmBtn.setAttribute('data-action', 'bookmark');
      bmBtn.setAttribute('data-id', item.id);
      bmBtn.setAttribute('aria-pressed', String(bm));
      actions.appendChild(bmBtn);

      var pl = inPlaylist(item);
      var plBtn = el('button', 'btn small', pl ? '✓ 재생목록됨' : '＋ 재생목록');
      plBtn.type = 'button';
      plBtn.setAttribute('data-action', 'playlist-add');
      plBtn.setAttribute('data-id', item.id);
      plBtn.setAttribute('aria-pressed', String(pl));
      actions.appendChild(plBtn);
    }

    var shareBtn = el('button', 'btn small', '공유');
    shareBtn.type = 'button';
    shareBtn.setAttribute('data-action', 'share-current');
    actions.appendChild(shareBtn);

    if (supportsPiP()) {
      var pipBtn = el('button', 'btn small', '화면 속 화면(PiP)');
      pipBtn.type = 'button';
      pipBtn.id = 'btn-pip';
      pipBtn.setAttribute('data-action', 'toggle-pip');
      actions.appendChild(pipBtn);
    }

    if (supportsAirPlay()) {
      var airBtn = el('button', 'btn small', 'AirPlay');
      airBtn.type = 'button';
      airBtn.id = 'btn-airplay';
      airBtn.setAttribute('data-action', 'open-airplay');
      actions.appendChild(airBtn);
    }

    if (window.__LOGOSON_GUIDE__ && window.__LOGOSON_GUIDE__.isIos) {
      var capBtn = el('button', 'btn small', '화면 기록');
      capBtn.type = 'button';
      capBtn.setAttribute('data-screen-capture', '');
      actions.appendChild(capBtn);
    }

    var open = el('a', 'btn small', 'YBS 홈페이지');
    open.href = YBS_HOME; open.target = '_blank'; open.rel = 'noopener';
    actions.appendChild(open);

    syncPlaybackUi();
  }

  function stopPlayer() {
    saveCurrentPosition(true);
    player.pause();
    player.removeAttribute('src');
    player.load();
    state.current = null;
    state.queue = [];
    state.queueIndex = -1;
    clearAb(true);
    $('now-playing').hidden = true;
    setStatus('');
    closeOled();
    syncMediaSessionMetadata(null);
    syncMediaSessionHandlers();
    syncMediaSessionPlaybackState();
    updatePlayerStage();
    renderContinue();
    refreshLists();
  }

  function playItem(item, queue, index, queueKind, targetTab, opts) {
    if (!item || !isHttp(item.url)) return;
    if (state.current) saveCurrentPosition(true);

    var nextQueue = queue || [item];
    var nextIndex = typeof index === 'number' ? index : 0;
    var currentKind = sermonMediaKind(item.url);
    if ((queueKind === 'sermon' || queueKind === 'bible' || currentKind === 'sun4') &&
        queueKind !== 'playlist' && queueKind !== 'saved' && queueKind !== 'praise' &&
        currentKind !== 'sign' && currentKind !== 'chn' && isGeneralSermon(item)) {
      var filteredQueue = nextQueue.filter(function (v) { return v === item || isGeneralSermon(v); });
      if (filteredQueue.length !== nextQueue.length) {
        nextIndex = filteredQueue.indexOf(item);
        nextQueue = filteredQueue;
      }
    }

    clearAb(true);
    state.current = item;
    state.queue = nextQueue;
    state.queueIndex = nextIndex;
    state.queueKind = queueKind || '';

    var desiredTab = targetTab || (state.tab === 'home' || state.tab === 'more'
      ? (item.category === '찬양' && queueKind === 'praise' ? 'praise' : 'live')
      : state.tab);
    if (state.tab !== desiredTab) showTab(desiredTab, { skipFocus: true });
    else updatePlayerStage();

    player.src = item.url;
    player.load();

    var startFromZero = !!(opts && opts.startFromZero);
    var positions = getPositionsMap();
    var rec = positions[item.id];
    var resume = (!item.live && !startFromZero && rec && rec.pos > 5 && !isCompletedPosition(rec.pos, rec.dur)) ? rec.pos : 0;

    player.addEventListener('loadedmetadata', function once() {
      player.removeEventListener('loadedmetadata', once);
      if (!item.live) {
        player.playbackRate = state.speed;
        if (resume && player.duration && resume < player.duration - 10) {
          player.currentTime = resume;
        } else if (startFromZero) {
          player.currentTime = 0;
        }
      } else {
        player.playbackRate = 1;
      }
      syncPlaybackUi();
      syncMediaSessionPosition();
    });

    var p = player.play();
    if (p && p.catch) p.catch(function () { setStatus('재생 버튼을 누르면 시작돼요.'); });
    setStatus('');
    showNow(item);
    addRecent(item);
    syncMediaSessionMetadata(item);
    syncMediaSessionHandlers();
    syncMediaSessionPlaybackState();
    updatePlayerStage();
    renderSleep();
    refreshLists();
    try {
      $('player-stage').scrollIntoView({ block: 'start', behavior: motionReduced() ? 'auto' : 'smooth' });
    } catch (e) { /* noop */ }
  }

  function playFromList(kind, index, itemId) {
    if (kind === 'sermon') {
      var filtered = filterSermons(state.sermons, state.sermonYear, state.sermonCategory);
      var idx = itemId ? filtered.findIndex(function (x) { return x.id === itemId; }) : index;
      if (idx < 0) idx = index;
      playItem(filtered[idx], filtered, idx, 'sermon', 'live');
    } else if (kind === 'praise') {
      playItem(state.praise[index], state.praise, index, 'praise', 'praise');
    } else if (kind === 'search') {
      var sList = filterAndSortSearch(state.searchResults, state.searchType, state.searchSort);
      playItem(sList[index], sList, index, 'search', 'live');
    } else if (kind === 'bible') {
      playItem(state.bibleResults[index], state.bibleResults, index, 'bible', 'live');
    }
  }

  function playLive() {
    if (!state.live || !state.live.open) {
      showTab('live');
      loadLive();
      return;
    }
    var item = {
      id: 'live',
      title: state.live.message ? ('예배 생방송 · ' + state.live.message) : '연세중앙교회 예배 생방송',
      date: '',
      url: state.live.url,
      category: '생방송',
      live: true
    };
    if (state.live.relay) {
      item.relay = true;
      checkRelayForPlayback();
    }
    playItem(item, [], -1, 'live', 'live');
  }

  function checkRelayForPlayback() {
    var password = relayPassword();
    if (!password) return;
    var generation = relayGeneration;
    relayRequest(password).then(function (result) {
      if (result.status === 403 && generation === relayGeneration && relayPassword() === password) relayLock();
    }).catch(function () { /* 네트워크 오류는 잠금 해제 상태를 유지 */ });
  }

  function step(delta) {
    if (state.queue.length < 2) return;
    var next = state.queueIndex + delta;
    if (next < 0 || next >= state.queue.length) { setStatus(delta > 0 ? '마지막 영상이에요.' : '첫 영상이에요.'); return; }
    playItem(state.queue[next], state.queue, next, state.queueKind, state.tab);
  }

  player.addEventListener('play', function () {
    document.dispatchEvent(new CustomEvent('logoson:video-play'));
    if (state.current && !state.current.live) player.playbackRate = state.speed;
    syncPlaybackUi();
    syncMediaSessionPlaybackState();
    syncMediaSessionPosition();
  });

  player.addEventListener('pause', function () {
    saveCurrentPosition(true);
    syncPlaybackUi();
    syncMediaSessionPlaybackState();
    syncMediaSessionPosition();
    if (state.tab === 'home') renderContinue();
  });

  player.addEventListener('seeked', function () {
    syncPlaybackUi();
    syncMediaSessionPosition();
  });

  player.addEventListener('ratechange', function () {
    syncPlaybackUi();
    syncMediaSessionPosition();
  });

  player.addEventListener('ended', function () {
    var item = state.current;
    clearAb(false);
    if (item && !item.live) {
      var positions = getPositionsMap();
      delete positions[item.id];
      save(KEYS.positions, positions);
    }
    if (sleepState.mode === 'end_of_video') {
      cancelSleep(true);
      player.pause();
      $('sleep-state').textContent = '이번 영상이 끝나 재생을 멈췄어요.';
      if ($('oled-sleep')) $('oled-sleep').textContent = '이번 영상이 끝나 재생을 멈췄어요.';
      setStatus('이번 영상이 끝나 재생을 멈췄어요.');
      syncPlaybackUi();
      syncMediaSessionPlaybackState();
      return;
    }
    var continuous = state.queueKind === 'praise' ? state.praiseContinuous : true;
    if (continuous && state.queueIndex >= 0 && state.queueIndex < state.queue.length - 1) {
      step(1);
    } else {
      setStatus('재생이 끝났어요.');
      syncPlaybackUi();
      syncMediaSessionPlaybackState();
    }
  });

  var lastSaved = 0;
  var lastMediaPosSync = 0;
  player.addEventListener('timeupdate', function () {
    var item = state.current;
    if (!item) return;
    if (!item.live && state.ab.a != null && state.ab.b != null && player.currentTime >= state.ab.b) {
      player.currentTime = state.ab.a;
    }
    syncPlaybackUi();
    if (item.live) return;
    var now = Date.now();
    if (now - lastMediaPosSync >= 3000) {
      lastMediaPosSync = now;
      syncMediaSessionPosition();
    }
    if (now - lastSaved < 5000) return;
    lastSaved = now;
    saveCurrentPosition(false);
  });

  player.addEventListener('error', function () {
    if (!state.current) return;
    setStatus('이 영상을 재생하지 못했어요. 잠시 후 다시 시도하거나 YBS 홈페이지에서 보실 수 있어요.', true);
  });

  window.addEventListener('pagehide', function () {
    saveCurrentPosition(true);
  });

  // ---------- 영상 검색 + 최근 검색어 + 필터/정렬 ----------
  function getRecentSearches() {
    var list = load(KEYS.recentSearches, []);
    return Array.isArray(list) ? list.filter(function (s) { return typeof s === 'string' && s.trim(); }).slice(0, 8) : [];
  }

  function addRecentSearch(q) {
    var clean = String(q || '').trim();
    if (!clean) return;
    var list = getRecentSearches().filter(function (s) { return s !== clean; });
    list.unshift(clean);
    save(KEYS.recentSearches, list.slice(0, 8));
    renderRecentSearches();
  }

  function renderRecentSearches() {
    var box = $('recent-searches');
    if (!box) return;
    box.textContent = '';
    var list = getRecentSearches();
    if (!list.length) { box.hidden = true; return; }
    box.hidden = false;
    list.forEach(function (term) {
      var chip = el('button', 'chip', term);
      chip.type = 'button';
      chip.setAttribute('data-recent-search', term);
      box.appendChild(chip);
    });
    var clear = el('button', 'btn small', '기록 지우기');
    clear.type = 'button';
    clear.setAttribute('data-action', 'clear-recent-searches');
    box.appendChild(clear);
  }

  function renderSearchResults() {
    var box = $('search-results');
    var controls = $('search-controls');
    var countEl = $('search-count');
    if (!box) return;
    if (!state.searchQuery) {
      box.textContent = '';
      if (controls) controls.hidden = true;
      return;
    }
    document.querySelectorAll('[data-search-type]').forEach(function (b) {
      b.setAttribute('aria-pressed', String(b.getAttribute('data-search-type') === state.searchType));
    });
    document.querySelectorAll('[data-search-sort]').forEach(function (b) {
      b.setAttribute('aria-pressed', String(b.getAttribute('data-search-sort') === state.searchSort));
    });
    var filtered = filterAndSortSearch(state.searchResults, state.searchType, state.searchSort);
    if (controls) controls.hidden = false;
    if (countEl) countEl.textContent = '검색 결과 ' + filtered.length + '건';
    if (!filtered.length) {
      box.textContent = '';
      box.appendChild(el('p', 'muted small', '선택한 조건에 맞는 검색 결과가 없어요.'));
      return;
    }
    renderVideoList(box, filtered.slice(0, 50), 'search');
  }

  function runSearch(query) {
    var q = String(query || '').trim();
    var box = $('search-results');
    state.searchQuery = q;
    if (!q) {
      state.searchResults = [];
      renderSearchResults();
      return;
    }
    addRecentSearch(q);
    box.textContent = '';
    box.appendChild(el('p', 'muted small', '“' + q + '” 검색 중…'));
    var encoded = encodeURIComponent(q);
    fetchJson('tv_list.php?mt=&pg=1&key=&list_qty=100&search=' + encoded).then(function (d) {
      var list = flattenList(d, '검색').map(labelSearchVideo);
      var lower = q.replace(/\s+/g, '').toLowerCase();
      var matched = list.filter(function (v) { return v.title.replace(/\s+/g, '').toLowerCase().indexOf(lower) >= 0; });
      state.searchResults = matched.length ? matched : list;
      renderSearchResults();
    }).catch(function () {
      var lower = q.replace(/\s+/g, '').toLowerCase();
      var localPool = state.sermons.concat(state.praise);
      state.searchResults = localPool.filter(function (v) { return v.title.replace(/\s+/g, '').toLowerCase().indexOf(lower) >= 0; });
      if (!state.searchResults.length) {
        if ($('search-controls')) $('search-controls').hidden = true;
        errorBox(box, '검색하지 못했어요. YBS 홈페이지에서 찾아보실 수 있어요.', null);
        return;
      }
      renderSearchResults();
    });
  }

  // ---------- 다음 예배 카운트다운 ----------
  function renderNextWorship() {
    var next = computeNextWorship(new Date());
    var node = $('worship-next');
    if (node) node.textContent = next.text;
    var liveNext = $('live-next-worship');
    if (liveNext) liveNext.textContent = next.text;
    if (state.liveStatus !== 'open' && state.liveStatus !== 'error') {
      var heroSub = $('hero-sub');
      if (heroSub) heroSub.textContent = next.text;
    }
  }

  // ---------- 성경 66권 설교 찾기 ----------
  function renderBible66() {
    var grid = $('bible66-grid');
    if (!grid) return;
    var q = ($('bible66-filter') ? $('bible66-filter').value : '').trim().replace(/\s+/g, '');
    document.querySelectorAll('[data-testament]').forEach(function (b) {
      b.setAttribute('aria-pressed', String(b.getAttribute('data-testament') === state.testament));
    });
    grid.textContent = '';
    var books = BIBLE_BOOKS.filter(function (b) {
      if (q) return b[0].indexOf(q) >= 0 || b[1].indexOf(q) >= 0;
      return b[2] === state.testament;
    });
    books.forEach(function (b) {
      var chip = el('button', 'chip', b[0]);
      chip.type = 'button';
      chip.setAttribute('data-book', b[0]);
      chip.setAttribute('aria-pressed', String(state.selectedBook === b[0]));
      grid.appendChild(chip);
    });
  }

  function searchBibleBook(bookName) {
    state.selectedBook = bookName;
    renderBible66();
    var box = $('bible66-results');
    box.textContent = '';
    box.appendChild(el('p', 'muted small', bookName + ' 설교를 찾는 중…'));
    fetchJson('tv_list.php?mt=&pg=1&key=B139&list_qty=100&search=' + encodeURIComponent(bookName)).then(function (d) {
      var list = flattenList(d, '설교').filter(isGeneralSermon);
      var matched = list.filter(function (v) { return v.title.replace(/\s+/g, '').indexOf(bookName) >= 0; });
      state.bibleResults = matched;
      if (!state.bibleResults.length) {
        box.textContent = '';
        box.appendChild(el('p', 'muted small', bookName + ' 관련 설교를 찾지 못했어요.'));
        return;
      }
      renderVideoList(box, state.bibleResults.slice(0, 40), 'bible');
    }).catch(function () {
      state.bibleResults = state.sermons.filter(isGeneralSermon).filter(function (v) { return v.title.replace(/\s+/g, '').indexOf(bookName) >= 0; });
      if (!state.bibleResults.length) {
        errorBox(box, bookName + ' 설교를 불러오지 못했어요.', null);
        return;
      }
      renderVideoList(box, state.bibleResults, 'bible');
    });
  }

  // ---------- JSON 백업 / 복원 (iOS 파일 공유 우선, v1/v2 호환, 복원 확인창) ----------
  function fallbackDownloadBackup(text, fname, status) {
    try {
      var blob = new Blob([text], { type: 'application/json' });
      var url = URL.createObjectURL(blob);
      var a = document.createElement('a');
      a.href = url; a.download = fname;
      document.body.appendChild(a); a.click(); a.remove();
      setTimeout(function () { URL.revokeObjectURL(url); }, 1000);
      status.textContent = '백업 파일을 저장했어요 (' + fname + ').';
    } catch (e) {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(function () {
          status.textContent = '백업 내용을 클립보드에 복사했어요.';
        }).catch(function () {
          status.textContent = '백업 파일을 만들지 못했어요.';
        });
      } else {
        status.textContent = '백업 파일을 만들지 못했어요.';
      }
    }
  }

  function exportPwaBackup() {
    var payload = {
      format: 'logoson-pwa-backup',
      version: 2,
      createdAt: new Date().toISOString(),
      bookmarks: getList(KEYS.bookmarks),
      playlist: getList(KEYS.playlist),
      recent: getList(KEYS.recent),
      positions: getPositionsMap(),
      notes: getNotesMap(),
      speed: state.speed,
      recentSearches: getRecentSearches(),
      theme: load(KEYS.theme, 'system'),
      font: load(KEYS.font, 'normal'),
      praiseContinuous: state.praiseContinuous
    };
    var text = JSON.stringify(payload, null, 2);
    var status = $('pwa-backup-status');
    var now = new Date();
    var pad = function (n) { return (n < 10 ? '0' : '') + n; };
    var fname = 'logoson-pwa-backup-' + now.getFullYear() + pad(now.getMonth() + 1) + pad(now.getDate()) + '.json';

    if (typeof window.File === 'function' && navigator.share && navigator.canShare) {
      try {
        var file = new window.File([text], fname, { type: 'application/json' });
        if (navigator.canShare({ files: [file] })) {
          navigator.share({
            files: [file],
            title: 'LogosON 백업',
            text: '파일 앱에 저장해 두세요.'
          }).then(function () {
            status.textContent = '백업 파일을 공유했어요. 파일 앱에 저장해 두세요.';
          }).catch(function (err) {
            if (err && err.name === 'AbortError') {
              status.textContent = '백업 공유를 취소했어요.';
              return;
            }
            fallbackDownloadBackup(text, fname, status);
          });
          return;
        }
      } catch (e) { /* fallback below */ }
    }
    fallbackDownloadBackup(text, fname, status);
  }

  function applyBackupPayload(data) {
    if (Array.isArray(data.bookmarks)) save(KEYS.bookmarks, data.bookmarks.slice(0, 200));
    if (Array.isArray(data.playlist)) save(KEYS.playlist, data.playlist.slice(0, 200));
    if (Array.isArray(data.recent)) save(KEYS.recent, data.recent.slice(0, 30));
    if (data.positions && typeof data.positions === 'object') {
      save(KEYS.positions, prunePositions(data.positions, 100));
    }
    if (data.notes && typeof data.notes === 'object') {
      save(KEYS.notes, data.notes);
    }
    if (typeof data.speed === 'number' && SPEED_OPTIONS.indexOf(data.speed) >= 0) {
      setPlaybackSpeed(data.speed);
    }
    if (Array.isArray(data.recentSearches)) {
      save(KEYS.recentSearches, data.recentSearches.filter(function (s) { return typeof s === 'string' && s.trim(); }).slice(0, 8));
      renderRecentSearches();
    }
    if (data.theme === 'system' || data.theme === 'light' || data.theme === 'dark') {
      themeChoice = data.theme; save(KEYS.theme, themeChoice); applyTheme(themeChoice);
    }
    if (data.font === 'normal' || data.font === 'large') {
      fontChoice = data.font; save(KEYS.font, fontChoice); applyFont(fontChoice);
    }
    if (typeof data.praiseContinuous === 'boolean') {
      state.praiseContinuous = data.praiseContinuous;
      save(KEYS.praiseContinuous, state.praiseContinuous);
      var pb = $('praise-continuous');
      if (pb) {
        pb.setAttribute('aria-pressed', String(state.praiseContinuous));
        pb.textContent = state.praiseContinuous ? '연속 재생 켜짐' : '연속 재생 꺼짐';
      }
    }
    renderSaved(); renderContinue(); refreshLists(); renderNotes();
    $('pwa-backup-status').textContent = '백업을 불러왔어요.';
  }

  function importPwaBackupFile(file) {
    var status = $('pwa-backup-status');
    if (!file) return;
    var reader = new FileReader();
    reader.onload = function () {
      try {
        var data = JSON.parse(String(reader.result || ''));
        if (!validateBackupPayload(data)) {
          status.textContent = '올바른 LogosON 웹앱 백업 파일이 아니에요.';
          return;
        }
        var sum = summarizeBackupPayload(data);
        var msg = '북마크 ' + sum.bookmarks + '개 · 재생목록 ' + sum.playlist + '개 · 최근 본 항목 ' + sum.recent + '개 · 이어보기 ' + sum.positions + '개 · 메모 ' + sum.notes + '개를 불러올까요? 현재 기기의 기록은 백업 파일 내용으로 바뀌어요.';
        openConfirmDialog({
          title: '백업 파일 불러오기',
          message: msg,
          confirmText: '불러오기',
          cancelText: '취소',
          danger: false,
          onConfirm: function () { applyBackupPayload(data); }
        });
      } catch (e) {
        status.textContent = '백업 파일을 읽지 못했어요.';
      }
    };
    reader.readAsText(file, 'utf-8');
  }

  // ---------- 성경대학 ----------
  function renderBible() {
    var ul = $('bible-list');
    ul.textContent = '';
    BIBLE_PLAYLISTS.forEach(function (p) {
      var li = el('li');
      var img = el('img', 'bible-thumb');
      img.src = 'https://i.ytimg.com/vi/' + p[3] + '/hqdefault.jpg';
      img.alt = ''; img.loading = 'lazy';
      li.appendChild(img);
      var b = el('button', 'grow');
      b.type = 'button';
      b.setAttribute('data-action', 'bible-open');
      b.setAttribute('data-list', p[0]);
      b.appendChild(el('span', 'item-title', p[1]));
      b.appendChild(el('span', 'item-meta', p[2]));
      li.appendChild(b);
      ul.appendChild(li);
    });
  }

  function openBible(listId) {
    var p = BIBLE_PLAYLISTS.filter(function (x) { return x[0] === listId; })[0];
    if (!p) return;
    $('bible-player-title').textContent = p[1];
    $('bible-frame').src = YOUTUBE_EMBED_LIST + encodeURIComponent(p[0]) + '&enablejsapi=1';
    $('bible-open').href = YOUTUBE_PLAYLIST + encodeURIComponent(p[0]);
    $('bible-player-card').hidden = false;
    $('bible-player-card').scrollIntoView({ block: 'start', behavior: motionReduced() ? 'auto' : 'smooth' });
  }
  function closeBible() {
    $('bible-frame').src = 'about:blank';
    $('bible-player-card').hidden = true;
  }

  // ---------- 취침 타이머 (프리셋 · 이번 영상 끝나면 종료 · 영속화) ----------
  var sleepState = { mode: 'off', endAt: 0, preset: '' };
  var sleepTick = null;

  function persistSleep() {
    if (sleepState.mode === 'off') {
      try { localStorage.removeItem(KEYS.sleep); } catch (e) { /* noop */ }
    } else {
      save(KEYS.sleep, { mode: sleepState.mode, endAt: sleepState.endAt, preset: sleepState.preset });
    }
  }

  function renderSleepPresets() {
    var isLive = !!(state.current && state.current.live);
    var endBtn = $('sleep-end-video-btn');
    if (endBtn) endBtn.disabled = isLive;
    document.querySelectorAll('[data-sleep-preset]').forEach(function (b) {
      var p = b.getAttribute('data-sleep-preset');
      var active = (sleepState.mode === 'end_of_video' && p === 'end_of_video') ||
                   (sleepState.mode === 'timer' && sleepState.preset === p);
      b.setAttribute('aria-pressed', String(active));
    });
  }

  function renderSleep() {
    renderSleepPresets();
    var text = '타이머가 꺼져 있어요.';
    if (sleepState.mode === 'end_of_video') {
      text = '이번 영상이 끝나면 재생을 멈춰요.';
    } else if (sleepState.mode === 'timer' && sleepState.endAt > 0) {
      var left = Math.max(0, sleepState.endAt - Date.now());
      var total = Math.ceil(left / 1000);
      var m = Math.floor(total / 60), s = total % 60;
      text = '남은 시간 ' + m + '분 ' + (s < 10 ? '0' : '') + s + '초 후 재생을 멈춰요.';
    }
    $('sleep-state').textContent = text;
    if ($('oled-sleep')) $('oled-sleep').textContent = text;
  }

  function stopAllPlaybackForSleep() {
    player.pause();
    var frame = $('bible-frame');
    if (frame && frame.src && frame.src !== 'about:blank') {
      var src = frame.src; frame.src = 'about:blank'; frame.src = src;
    }
  }

  function checkSleep() {
    if (sleepState.mode !== 'timer' || !sleepState.endAt) return;
    if (Date.now() >= sleepState.endAt) {
      cancelSleep(true);
      stopAllPlaybackForSleep();
      var doneMsg = '취침 타이머가 끝나 재생을 멈췄어요.';
      $('sleep-state').textContent = doneMsg;
      if ($('oled-sleep')) $('oled-sleep').textContent = doneMsg;
      return;
    }
    if (!document.hidden) renderSleep();
  }

  function clearSleepTick() {
    if (sleepTick) { clearInterval(sleepTick); clearTimeout(sleepTick); }
    sleepTick = null;
  }

  function scheduleSleep() {
    clearSleepTick();
    if (sleepState.mode !== 'timer' || !sleepState.endAt) return;
    if (document.hidden) {
      sleepTick = setTimeout(function () {
        sleepTick = null;
        checkSleep();
        if (sleepState.mode === 'timer') scheduleSleep();
      }, Math.max(0, sleepState.endAt - Date.now()));
    } else {
      sleepTick = setInterval(checkSleep, 1000);
    }
  }

  function startSleep(minutes, presetKey) {
    clearSleepTick();
    sleepState = { mode: 'timer', endAt: Date.now() + minutes * 60000, preset: presetKey || '' };
    persistSleep();
    scheduleSleep();
    renderSleep();
  }

  function startSleepEndOfVideo() {
    if (state.current && state.current.live) {
      $('sleep-state').textContent = '생방송 중에는 "이번 영상 끝나면 종료"를 쓸 수 없어요. 분 단위 타이머를 선택해 주세요.';
      return;
    }
    clearSleepTick();
    sleepState = { mode: 'end_of_video', endAt: 0, preset: 'end_of_video' };
    persistSleep();
    renderSleep();
  }

  function cancelSleep(silent) {
    clearSleepTick();
    sleepState = { mode: 'off', endAt: 0, preset: '' };
    persistSleep();
    renderSleepPresets();
    if (!silent) {
      $('sleep-state').textContent = '타이머를 취소했어요.';
      if ($('oled-sleep')) $('oled-sleep').textContent = '취침 타이머 꺼짐';
    }
  }

  function restoreSleepState() {
    var saved = load(KEYS.sleep, null);
    if (!saved || typeof saved !== 'object') { renderSleep(); return; }
    if (saved.mode === 'end_of_video') {
      sleepState = { mode: 'end_of_video', endAt: 0, preset: 'end_of_video' };
      renderSleep();
    } else if (saved.mode === 'timer' && Number(saved.endAt) > 0) {
      sleepState = { mode: 'timer', endAt: Number(saved.endAt), preset: String(saved.preset || '') };
      if (Date.now() >= sleepState.endAt) {
        cancelSleep(true);
        stopAllPlaybackForSleep();
        $('sleep-state').textContent = '저장해 둔 취침 타이머 시각이 지나 재생을 멈췄어요.';
      } else {
        scheduleSleep();
        renderSleep();
      }
    } else {
      renderSleep();
    }
  }

  $('sleep-form').addEventListener('submit', function (e) {
    e.preventDefault();
    var raw = $('sleep-minutes').value.trim();
    var minutes = Number(raw);
    if (!raw || !isFinite(minutes) || minutes < 1 || minutes > 600 || Math.floor(minutes) !== minutes) {
      $('sleep-state').textContent = '1분부터 600분 사이의 숫자를 입력해 주세요.';
      return;
    }
    startSleep(minutes, '');
  });

  // ---------- 딥링크 처리 ----------
  function tryResolvePendingVideo() {
    if (!state.pendingVideoId) return;
    var item = findItem(state.pendingVideoId);
    if (!item) {
      if (state.sermonsDone && state.praiseDone) {
        state.pendingVideoId = '';
        setStatus('공유된 영상을 현재 목록에서 찾지 못했어요. 홈 검색에서 찾아보실 수 있어요.');
      }
      return;
    }
    state.pendingVideoId = '';
    var target = item.category === '찬양' ? 'praise' : 'live';
    var queue = target === 'praise' ? state.praise : state.sermons;
    var idx = queue.findIndex(function (x) { return x.id === item.id; });
    playItem(item, idx >= 0 ? queue : [item], idx >= 0 ? idx : 0, target === 'praise' ? 'praise' : 'sermon', target);
  }

  function applyInitialDeepLink() {
    var link = parseDeepLink(window.location.search);
    if (link.search) {
      showTab('home', { skipFocus: true });
      if ($('search-input')) $('search-input').value = link.search;
      runSearch(link.search);
      if ($('search-card')) $('search-card').scrollIntoView({ block: 'start', behavior: 'auto' });
      return;
    }
    if (link.book) {
      showTab('more', { skipFocus: true });
      var matchedBook = BIBLE_BOOKS.filter(function (b) { return b[0] === link.book || b[1] === link.book; })[0];
      if (matchedBook) {
        state.testament = matchedBook[2];
        searchBibleBook(matchedBook[0]);
      } else {
        searchBibleBook(link.book);
      }
      if ($('bible66-card')) $('bible66-card').scrollIntoView({ block: 'start', behavior: 'auto' });
      return;
    }
    if (link.video) {
      state.pendingVideoId = link.video;
      showTab('live', { skipFocus: true });
      setStatus('공유된 영상을 불러오는 중이에요…');
      tryResolvePendingVideo();
      return;
    }
    showTab(link.tab || 'home', { skipFocus: true });
  }

  // ---------- 이벤트 위임 ----------
  document.querySelectorAll('.tab').forEach(function (b) {
    b.addEventListener('click', function () { showTab(b.getAttribute('data-tab')); });
  });

  var searchForm = $('search-form');
  if (searchForm) {
    searchForm.addEventListener('submit', function (e) {
      e.preventDefault();
      runSearch($('search-input').value);
    });
  }
  var bibleFilter = $('bible66-filter');
  if (bibleFilter) bibleFilter.addEventListener('input', renderBible66);
  var backupInput = $('backup-file-input');
  if (backupInput) {
    backupInput.addEventListener('change', function () {
      importPwaBackupFile(backupInput.files && backupInput.files[0]);
      backupInput.value = '';
    });
  }

  document.addEventListener('click', function (e) {
    var speedBtn = e.target.closest('[data-speed]');
    if (speedBtn) {
      setPlaybackSpeed(Number(speedBtn.getAttribute('data-speed')));
      $('speed-picker').hidden = true;
      $('btn-speed').setAttribute('aria-expanded', 'false');
      return;
    }
    var sermonYearBtn = e.target.closest('[data-sermon-year]');
    if (sermonYearBtn) {
      state.sermonYear = sermonYearBtn.getAttribute('data-sermon-year');
      state.sermonLimit = SERMON_PAGE_SIZE;
      renderSermonsSection();
      return;
    }
    var sermonCatBtn = e.target.closest('[data-sermon-cat]');
    if (sermonCatBtn) {
      state.sermonCategory = sermonCatBtn.getAttribute('data-sermon-cat');
      state.sermonLimit = SERMON_PAGE_SIZE;
      renderSermonsSection();
      return;
    }
    var searchTypeBtn = e.target.closest('[data-search-type]');
    if (searchTypeBtn) {
      state.searchType = searchTypeBtn.getAttribute('data-search-type');
      renderSearchResults();
      return;
    }
    var searchSortBtn = e.target.closest('[data-search-sort]');
    if (searchSortBtn) {
      state.searchSort = searchSortBtn.getAttribute('data-search-sort');
      renderSearchResults();
      return;
    }
    var recentSearchBtn = e.target.closest('[data-recent-search]');
    if (recentSearchBtn) {
      var term = recentSearchBtn.getAttribute('data-recent-search');
      if ($('search-input')) $('search-input').value = term;
      runSearch(term);
      return;
    }
    var sleepPresetBtn = e.target.closest('[data-sleep-preset]');
    if (sleepPresetBtn) {
      var preset = sleepPresetBtn.getAttribute('data-sleep-preset');
      if (preset === 'end_of_video') startSleepEndOfVideo();
      else startSleep(Number(preset), preset);
      return;
    }
    var testamentBtn = e.target.closest('[data-testament]');
    if (testamentBtn) {
      state.testament = testamentBtn.getAttribute('data-testament');
      renderBible66();
      return;
    }
    var bookBtn = e.target.closest('[data-book]');
    if (bookBtn) {
      searchBibleBook(bookBtn.getAttribute('data-book'));
      return;
    }
    var playBtn = e.target.closest('[data-play-kind]');
    if (playBtn) {
      playFromList(
        playBtn.getAttribute('data-play-kind'),
        Number(playBtn.getAttribute('data-play-index')),
        playBtn.getAttribute('data-play-id')
      );
      return;
    }
    var themeBtn = e.target.closest('[data-theme-choice]');
    if (themeBtn) {
      themeChoice = themeBtn.getAttribute('data-theme-choice');
      save(KEYS.theme, themeChoice); applyTheme(themeChoice);
      return;
    }
    var fontBtn = e.target.closest('[data-font-choice]');
    if (fontBtn) {
      fontChoice = fontBtn.getAttribute('data-font-choice');
      save(KEYS.font, fontChoice); applyFont(fontChoice);
      return;
    }

    var btn = e.target.closest('[data-action]');
    if (!btn) return;
    var action = btn.getAttribute('data-action');
    var id = btn.getAttribute('data-id');
    var item;
    switch (action) {
      case 'open-live': showTab('live'); loadLive(); break;
      case 'open-sermons':
        showTab('home', { keepScroll: true });
        $('home-sermon-replays').scrollIntoView({ block: 'start', behavior: motionReduced() ? 'auto' : 'smooth' });
        break;
      case 'open-praise': showTab('praise'); break;
      case 'open-bible':
        showTab('more');
        $('bible-card').scrollIntoView({ block: 'start' });
        break;
      case 'refresh-live': loadLive(); break;
      case 'refresh-sermons': loadSermons(); break;
      case 'refresh-praise': loadPraise(); break;
      case 'more-sermons':
        state.sermonLimit += SERMON_PAGE_SIZE;
        renderSermonsSection();
        break;
      case 'play-live': playLive(); break;
      case 'toggle-play': togglePlay(); break;
      case 'seek-back': seekBy(-10); break;
      case 'seek-forward': seekBy(10); break;
      case 'toggle-speed-panel': {
        var picker = $('speed-picker');
        var nextHidden = !picker.hidden;
        picker.hidden = nextHidden;
        btn.setAttribute('aria-expanded', String(!nextHidden));
        break;
      }
      case 'share-current': shareCurrentVideo(); break;
      case 'toggle-pip': togglePiP(); break;
      case 'open-airplay': openAirPlay(); break;
      case 'ab-set-a': setAbPoint('a'); break;
      case 'ab-set-b': setAbPoint('b'); break;
      case 'ab-clear': clearAb(false); break;
      case 'jump-note':
        seekTo(Number(btn.getAttribute('data-time')));
        if (player.paused) player.play().catch(function () {});
        break;
      case 'delete-note': {
        var noteId = btn.getAttribute('data-note-id');
        openConfirmDialog({
          title: '메모 삭제',
          message: '이 타임스탬프 메모를 삭제할까요?',
          confirmText: '삭제',
          cancelText: '취소',
          danger: true,
          returnFocusEl: $('note-input'),
          onConfirm: function () { deleteNote(noteId); }
        });
        break;
      }
      case 'toggle-wakelock': toggleWakeLock(); break;
      case 'open-oled': openOled(); break;
      case 'close-oled': closeOled(); break;
      case 'mini-expand':
        if (state.current) {
          showTab(state.current.category === '찬양' && state.queueKind === 'praise' ? 'praise' : 'live');
        }
        break;
      case 'stop-player': stopPlayer(); break;
      case 'bookmark':
        item = findItem(id); if (item) { toggleBookmark(item); if (state.current) showNow(state.current); }
        break;
      case 'playlist-add':
        item = findItem(id); if (item) { togglePlaylist(item); if (state.current) showNow(state.current); }
        break;
      case 'play-saved': {
        var kind = btn.getAttribute('data-kind');
        var list = getList(keyForKind(kind));
        var idx = list.findIndex(function (x) { return x.id === id; });
        if (idx >= 0) {
          var target = list[idx].category === '찬양' ? 'praise' : 'live';
          playItem(list[idx], list, idx, kind === 'playlist' ? 'playlist' : 'saved', target);
        }
        break;
      }
      case 'play-continue-resume':
      case 'play-continue-start': {
        var recentList = getList(KEYS.recent);
        var rIdx = recentList.findIndex(function (x) { return x.id === id; });
        if (rIdx >= 0) {
          var rItem = recentList[rIdx];
          var rTarget = rItem.category === '찬양' ? 'praise' : 'live';
          playItem(rItem, recentList, rIdx, 'saved', rTarget, { startFromZero: action === 'play-continue-start' });
        }
        break;
      }
      case 'remove-continue': {
        var cItem = findItem(id);
        openConfirmDialog({
          title: '이어보기 삭제',
          message: (cItem ? '“' + cItem.title + '”의 ' : '') + '이어보기 진행 위치를 삭제할까요?',
          confirmText: '삭제',
          cancelText: '취소',
          danger: true,
          returnFocusEl: $('screen-title'),
          onConfirm: function () {
            var map = getPositionsMap();
            delete map[id];
            save(KEYS.positions, map);
            renderContinue();
          }
        });
        break;
      }
      case 'remove-saved': {
        var sKind = btn.getAttribute('data-kind');
        var sKey = keyForKind(sKind);
        var sItem = findItem(id);
        var label = sKind === 'playlist' ? '재생목록' : sKind === 'bookmarks' ? '북마크' : '최근 본 항목';
        openConfirmDialog({
          title: label + ' 삭제',
          message: (sItem ? '“' + sItem.title + '” 항목을 ' : '이 항목을 ') + label + '에서 삭제할까요?',
          confirmText: '삭제',
          cancelText: '취소',
          danger: true,
          returnFocusEl: $('screen-title'),
          onConfirm: function () {
            save(sKey, getList(sKey).filter(function (x) { return x.id !== id; }));
            if (sKind === 'recent') {
              var map = getPositionsMap();
              delete map[id];
              save(KEYS.positions, map);
            }
            renderSaved(); renderContinue(); refreshLists();
            if (state.current) showNow(state.current);
          }
        });
        break;
      }
      case 'play-playlist': {
        var pl = getList(KEYS.playlist);
        if (!pl.length) break;
        playItem(pl[0], pl, 0, 'playlist', pl[0].category === '찬양' ? 'praise' : 'live');
        break;
      }
      case 'clear-playlist':
        if (!getList(KEYS.playlist).length) break;
        openConfirmDialog({
          title: '재생목록 전체 삭제',
          message: '내 재생목록에 담긴 모든 영상을 삭제할까요?',
          confirmText: '전체 삭제',
          cancelText: '취소',
          danger: true,
          returnFocusEl: btn,
          onConfirm: function () {
            save(KEYS.playlist, []); renderSaved(); refreshLists();
            if (state.current) showNow(state.current);
          }
        });
        break;
      case 'clear-recent':
        if (!getList(KEYS.recent).length) break;
        openConfirmDialog({
          title: '최근 본 항목 전체 삭제',
          message: '최근 본 항목과 이어보기 기록을 모두 삭제할까요?',
          confirmText: '전체 삭제',
          cancelText: '취소',
          danger: true,
          returnFocusEl: btn,
          onConfirm: function () {
            save(KEYS.recent, []);
            save(KEYS.positions, {});
            renderSaved(); renderContinue();
          }
        });
        break;
      case 'praise-continuous':
        state.praiseContinuous = !state.praiseContinuous;
        save(KEYS.praiseContinuous, state.praiseContinuous);
        btn.setAttribute('aria-pressed', String(state.praiseContinuous));
        btn.textContent = state.praiseContinuous ? '연속 재생 켜짐' : '연속 재생 꺼짐';
        break;
      case 'prev': step(-1); break;
      case 'next': step(1); break;
      case 'bible-open': openBible(btn.getAttribute('data-list')); break;
      case 'close-bible': closeBible(); break;
      case 'sleep-cancel': cancelSleep(false); break;
      case 'clear-search':
        if ($('search-input')) $('search-input').value = '';
        state.searchQuery = '';
        state.searchResults = [];
        renderSearchResults();
        break;
      case 'clear-recent-searches':
        save(KEYS.recentSearches, []);
        renderRecentSearches();
        break;
      case 'export-backup':
        exportPwaBackup();
        break;
      case 'sw-update':
        applyPendingSwUpdate();
        break;
      case 'sw-later':
        if ($('update-toast')) $('update-toast').hidden = true;
        break;
    }
  });

  // ---------- 안전한 서비스 워커 업데이트 토스트 ----------
  var waitingWorker = null;
  var swRefreshing = false;
  var userRequestedUpdate = false;

  function showUpdateToast(worker) {
    waitingWorker = worker;
    var toast = $('update-toast');
    if (toast) toast.hidden = false;
  }

  function applyPendingSwUpdate() {
    if (!waitingWorker) {
      if ($('update-toast')) $('update-toast').hidden = true;
      return;
    }
    userRequestedUpdate = true;
    waitingWorker.postMessage({ type: 'SKIP_WAITING' });
  }

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.addEventListener('controllerchange', function () {
      if (swRefreshing || !userRequestedUpdate) return;
      swRefreshing = true;
      window.location.reload();
    });
    window.addEventListener('load', function () {
      navigator.serviceWorker.register('./sw.js', { scope: './' }).then(function (reg) {
        if (reg.waiting && navigator.serviceWorker.controller) {
          showUpdateToast(reg.waiting);
        }
        reg.addEventListener('updatefound', function () {
          var installing = reg.installing;
          if (!installing) return;
          installing.addEventListener('statechange', function () {
            if (installing.state === 'installed' && navigator.serviceWorker.controller) {
              showUpdateToast(installing);
            }
          });
        });
      }).catch(function () { /* 오프라인 캐시 없이도 동작 */ });
    });
  }

  // ---------- 초기화 ----------
  (function () {
    var b = $('praise-continuous');
    if (b) {
      b.setAttribute('aria-pressed', String(state.praiseContinuous));
      b.textContent = state.praiseContinuous ? '연속 재생 켜짐' : '연속 재생 꺼짐';
    }
  })();

  applySpeedUi();
  renderRecentSearches();
  renderBible();
  renderBible66();
  restoreSleepState();

  var worshipTick = null;
  function syncUiTimers() {
    var quiet = document.hidden;
    if (quiet) {
      if (worshipTick) clearInterval(worshipTick);
      worshipTick = null;
    } else if (!worshipTick) {
      renderNextWorship();
      worshipTick = setInterval(renderNextWorship, 60000);
    }
  }
  renderNextWorship();
  syncUiTimers();
  renderSaved();
  renderHero();
  applyInitialDeepLink();
  state.booted = true;
  measureBottomStack();

  loadLive();
  loadSermons();
  loadPraise();

  // 일반 백그라운드에서는 미리보기와 화면 갱신만 멈추고, 사용자가 듣는 재생은 유지한다.
  document.addEventListener('visibilitychange', function () {
    if (document.hidden) {
      saveCurrentPosition(true);
      if (scrollFrame) { window.cancelAnimationFrame(scrollFrame); scrollFrame = 0; }
      pendingRequests.slice().forEach(function (r) { if (r.defer) r.defer(); });
      Array.prototype.forEach.call(document.querySelectorAll('video'), function (v) {
        if (v.muted && !v.paused) v.pause();
      });
    } else {
      var waiting = pendingRequests.filter(function (r) { return !r.defer; });
      pendingRequests = pendingRequests.filter(function (r) { return !!r.defer; });
      waiting.forEach(function (r) { r.run(); });
      checkSleep();
      if (worshipTick) renderNextWorship();
      if (state.wakeLockWanted && !state.wakeLockSentinel) requestWakeLock();
    }
    syncUiTimers();
    scheduleSleep();
  });
})();
