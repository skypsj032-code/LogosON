/* LogosON 5.26.219 — 무료 아이폰 PWA (순수 JS, 외부 라이브러리 없음) */
(function () {
  'use strict';

  // 공식 교회 주소 (logosbox_app/lib/data/church_api.dart, ybs_catalog.dart, bible_college_api.dart 기준)
  var API = 'https://app.yonsei.or.kr/pro/';
  var YBS_HOME = 'https://www.ybstv.com/main/main.html';
  var YOUTUBE_EMBED_LIST = 'https://www.youtube.com/embed/videoseries?list=';
  var YOUTUBE_PLAYLIST = 'https://www.youtube.com/playlist?list=';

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
    positions: 'logoson.pwa.positions'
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

  // 공식 예배 시간표 (0=매일, 1=월..6=토, 7=주일 -> Date.getDay(): 0=일)
  var WORSHIP_SLOTS = [
    [-1, 5, 10, '새벽예배'],
    [0, 7, 50, '주일 1부 예배'], [0, 9, 50, '주일 2부 예배'], [0, 12, 40, '주일 3부 예배'],
    [0, 15, 40, '주일 4부 예배'], [0, 19, 20, '주일 5부 예배'],
    [3, 14, 30, '수요 1부 예배'], [3, 19, 10, '수요 2부 예배'],
    [5, 20, 40, '금요철야예배']
  ];

  var TITLES = { home: '홈', live: '라이브', praise: '찬양', more: '더보기' };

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

  function isHttp(url) { return /^https?:\/\//i.test(url || ''); }
  function httpsify(url) { return (url || '').replace(/^http:\/\//i, 'https://'); }

  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  }

  // ---------- 상태 ----------
  var state = {
    tab: 'home',
    sermons: [],
    praise: [],
    searchResults: [],
    bibleResults: [],
    testament: 'ot',
    selectedBook: '',
    live: null,
    current: null,      // 재생 중인 항목
    queue: [],          // 연속 재생 목록
    queueIndex: -1,
    queueKind: '',      // 'praise' | 'sermon' | 'playlist'
    praiseContinuous: load(KEYS.praiseContinuous, true) !== false
  };

  var player = $('player');

  // ---------- 테마 / 글자 크기 ----------
  function applyTheme(choice) {
    var root = document.documentElement;
    if (choice === 'light' || choice === 'dark') root.setAttribute('data-theme', choice);
    else root.removeAttribute('data-theme');
    document.querySelectorAll('[data-theme-choice]').forEach(function (b) {
      b.setAttribute('aria-pressed', String(b.getAttribute('data-theme-choice') === choice));
    });
  }
  function applyFont(choice) {
    if (choice === 'large') document.documentElement.setAttribute('data-font', 'large');
    else document.documentElement.removeAttribute('data-font');
    document.querySelectorAll('[data-font-choice]').forEach(function (b) {
      b.setAttribute('aria-pressed', String(b.getAttribute('data-font-choice') === choice));
    });
  }
  var themeChoice = load(KEYS.theme, 'system');
  var fontChoice = load(KEYS.font, 'normal');
  applyTheme(themeChoice);
  applyFont(fontChoice);

  // ---------- 탭 ----------
  function showTab(tab, opts) {
    if (!TITLES[tab]) tab = 'home';
    state.tab = tab;
    document.querySelectorAll('.screen').forEach(function (s) {
      s.hidden = s.getAttribute('data-screen') !== tab;
    });
    var tabs = document.querySelectorAll('.tab');
    tabs.forEach(function (b, i) {
      if (b.getAttribute('data-tab') === tab) {
        b.setAttribute('aria-current', 'page');
        document.querySelector('.tabbar').style.setProperty('--tab-index', String(i));
      } else b.removeAttribute('aria-current');
    });
    setTabCompact(false);
    lastScrollY = 0;
    $('screen-title').textContent = TITLES[tab];
    placePlayer(tab);
    if (!(opts && opts.keepScroll)) window.scrollTo(0, 0);
    if (tab === 'more') renderSaved();
    if (tab === 'home') renderContinue();
  }

  // ---------- 탭바: 아래로 스크롤하면 줄이기 ----------
  var lastScrollY = 0;
  var scrollFrame = 0;
  function setTabCompact(on) {
    var bar = document.querySelector('.tabbar');
    if (bar && bar.classList.contains('is-compact') !== on) bar.classList.toggle('is-compact', on);
  }
  window.addEventListener('scroll', function () {
    if (scrollFrame || document.hidden) return;
    scrollFrame = window.requestAnimationFrame(function () {
      scrollFrame = 0;
      if (document.hidden) return;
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

  // 재생기는 하나만 두고 라이브/찬양 화면 사이로 옮긴다 (탭을 옮겨도 재생 유지).
  function placePlayer(tab) {
    var wrap = player.parentElement;
    if (tab === 'praise') {
      var slot = $('player-slot-praise');
      if (slot && wrap.contains(slot)) {
        slot.replaceWith(player);
      } else if (!wrap.classList.contains('praise-player')) {
        var praiseWrap = document.querySelector('.praise-player');
        praiseWrap.appendChild(wrap);
      }
      document.querySelector('.praise-player').hidden = !state.current;
    } else if (tab === 'live') {
      var liveScreen = $('screen-live');
      if (liveScreen.firstElementChild !== wrap) liveScreen.insertBefore(wrap, liveScreen.firstElementChild);
      wrap.hidden = false;
    }
  }

  // ---------- 데이터 ----------
  // 화면이 가려지면 목록·생방송 요청을 중단하고 돌아오면 이어서 불러온다.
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

  // B139에는 설교(sun4), 찬양(sun5), 수어(sign), 중국어(chn)가 섞여 있다.
  function sermonMediaKind(url) {
    var m = /(?:^|\/)se\d{8}(?:_\d+)?-([^/?#]+)\.mp4(?=$|[/?#])/i.exec(String(url || ''));
    return m ? m[1].toLowerCase() : '';
  }

  function isPraiseHubVideo(v) {
    var category = String(v.sourceCategory || '').replace(/\s+/g, '');
    var categories = ['예배찬양', '예물찬양', '특송', '예물찬양·특송', '예배특송·찬양',
      '예배특송·연주', '찬양대', '찬양기도', '찬양기도·집회', '주일5부감사찬양기도', '금요찬양모임', '집회'];
    return sermonMediaKind(v.url) === 'sun5' ||
      categories.indexOf(category) >= 0 ||
      /(?:[?&])cd=(?:BS111|BS20[0-4])(?:&|#|$)/i.test(String(v.url || '')) ||
      /(?:[?&])cd=(?:BS111|BS20[0-4])(?:&|#|$)/i.test(String(v.detailUrl || '')) ||
      /\/so\d+/i.test(v.url) ||
      new RegExp('예배\\s*찬양|예물\\s*찬양|특송|찬양대|찬양\\s*기도').test(v.title) ||
      /^\s*(?:[\[(【]\s*)?집회\s*(?:[\])】]|[:|\-–]|$)/.test(v.title) ||
      /^\s*[\[(【]\s*(?:찬양|찬송|성가대)\s*[\])】]/.test(v.title);
  }

  // 설교와 알 수 없는 형식은 남기고, 찬양·수어·중국어 영상은 뺀다.
  function isGeneralSermon(v) {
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

  var movedPraise = [];
  var basePraise = null;

  function updateMergedPraise() {
    if (basePraise === null) return;
    state.praise = mergePraise(basePraise, movedPraise);
    renderVideoList($('praise-list'), state.praise, 'praise');
  }

  function storeMovedPraise(list) {
    movedPraise = list.filter(isPraiseHubVideo).filter(function (v) {
      var kind = sermonMediaKind(v.url);
      return kind !== 'sign' && kind !== 'chn';
    });
  }

  function loadSermons() {
    ['sermon-list', 'home-sermons'].forEach(function (id) {
      $(id).textContent = '';
      $(id).appendChild(el('p', 'muted', '불러오는 중…'));
    });
    return fetchJson('tv_list.php?mt=&pg=1&key=B139&list_qty=100').then(function (d) {
      var list = flattenList(d, '설교');
      state.sermons = list.filter(isGeneralSermon);
      storeMovedPraise(list);
      renderVideoList($('sermon-list'), state.sermons, 'sermon');
      renderVideoList($('home-sermons'), state.sermons.slice(0, 6), 'sermon');
      updateMergedPraise();
    }).catch(function () {
      var msg = '설교 목록을 불러오지 못했어요. 인터넷 연결을 확인하거나 YBS 홈페이지에서 보실 수 있어요.';
      errorBox($('sermon-list'), msg, 'refresh-sermons');
      errorBox($('home-sermons'), msg, 'refresh-sermons');
    });
  }

  function loadPraise() {
    var c = $('praise-list');
    c.textContent = '';
    c.appendChild(el('p', 'muted', '불러오는 중…'));
    basePraise = null;
    return fetchJson('tv_list.php?mt=&pg=1&key=B140&list_qty=40').then(function (d) {
      basePraise = flattenList(d, '찬양');
      updateMergedPraise();
    }).catch(function () {
      basePraise = null;
      errorBox(c, '찬양 목록을 불러오지 못했어요. 인터넷 연결을 확인하거나 YBS 홈페이지에서 보실 수 있어요.', 'refresh-praise');
    });
  }

  function loadLive() {
    $('live-state').textContent = '생방송 상태를 확인하고 있어요…';
    $('live-play').hidden = true;
    return fetchJson('liveurl.php?userid=').then(function (d) {
      var flag = String((d && d.liveflag) || '').trim().toUpperCase();
      var url = httpsify(String((d && d.url) || '').trim());
      var message = String((d && d.livebr) || '').trim();
      var open = flag === 'Y' && isHttp(url);
      state.live = { open: open, url: open ? url : '', message: message };
      $('live-next-worship').hidden = open;
      if (open) {
        $('live-state').textContent = '지금 생방송 중이에요.' + (message ? ' (' + message + ')' : '');
        $('live-play').hidden = false;
      } else {
        $('live-state').textContent = '지금은 라이브가 없어요.' + (message ? ' (' + message + ')' : '');
        renderNextWorship();
      }
    }).catch(function () {
      state.live = null;
      $('live-next-worship').hidden = true;
      $('live-state').textContent = '생방송 상태를 확인하지 못했어요. 아래 YBS 생방송 페이지에서 확인해 주세요.';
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
      actions.appendChild(iconButton(isBookmarked(item) ? '★' : '☆', '북마크', 'bookmark', item));
      actions.appendChild(iconButton(inPlaylist(item) ? '✓' : '＋', '재생목록에 담기', 'playlist-add', item));
      row.appendChild(actions);
      container.appendChild(row);
    });
  }

  function iconButton(label, aria, action, item) {
    var b = el('button', 'btn icon', label);
    b.type = 'button';
    b.setAttribute('aria-label', aria + ': ' + item.title);
    b.setAttribute('title', aria);
    b.setAttribute('data-action', action);
    b.setAttribute('data-id', item.id);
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
    renderVideoList($('sermon-list'), state.sermons, 'sermon');
    renderVideoList($('home-sermons'), state.sermons.slice(0, 6), 'sermon');
    renderVideoList($('praise-list'), state.praise, 'praise');
  }

  // ---------- 저장 목록 ----------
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
    box.textContent = '';
    var recent = getList(KEYS.recent);
    if (!recent.length) return;
    var card = el('div', 'card');
    card.appendChild(el('h3', 'section-title tight', '이어보기'));
    var ul = el('ul', 'plain-list');
    recent.slice(0, 3).forEach(function (item) { ul.appendChild(savedRow(item, 'recent')); });
    card.appendChild(ul);
    box.appendChild(card);
  }

  function keyForKind(kind) {
    return kind === 'playlist' ? KEYS.playlist : kind === 'bookmarks' ? KEYS.bookmarks : KEYS.recent;
  }

  // ---------- 재생 ----------
  function setStatus(text, isError) {
    var s = $('player-status');
    s.textContent = text || '';
    s.classList.toggle('error', !!isError);
  }

  function showNow(item) {
    $('now-playing').hidden = false;
    $('now-kind').textContent = item.live ? '실시간' : (item.category || '다시보기');
    $('now-title').textContent = item.title;
    $('now-sub').textContent = item.date || '';
    var actions = $('now-actions');
    actions.textContent = '';
    if (!item.live) {
      actions.appendChild(iconButton(isBookmarked(item) ? '★ 북마크됨' : '☆ 북마크', '북마크', 'bookmark', item));
      actions.appendChild(iconButton(inPlaylist(item) ? '✓ 재생목록에 있음' : '＋ 재생목록 담기', '재생목록에 담기', 'playlist-add', item));
    }
    var prev = el('button', 'btn small', '이전');
    prev.type = 'button'; prev.setAttribute('data-action', 'prev');
    var next = el('button', 'btn small', '다음');
    next.type = 'button'; next.setAttribute('data-action', 'next');
    if (state.queue.length > 1 && !item.live) { actions.appendChild(prev); actions.appendChild(next); }
    var open = el('a', 'btn small', 'YBS 홈페이지에서 보기');
    open.href = YBS_HOME; open.target = '_blank'; open.rel = 'noopener';
    actions.appendChild(open);
  }

  function motionReduced() {
    return !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  }
  function playItem(item, queue, index, queueKind, targetTab) {
    if (!item || !isHttp(item.url)) return;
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
    state.current = item;
    state.queue = nextQueue;
    state.queueIndex = nextIndex;
    state.queueKind = queueKind || '';
    if (targetTab && state.tab !== targetTab) showTab(targetTab);
    if (state.tab === 'home' || state.tab === 'more') showTab(item.category === '찬양' && queueKind === 'praise' ? 'praise' : 'live');
    placePlayer(state.tab);
    var wrap = player.parentElement;
    wrap.hidden = false;
    var praiseWrap = document.querySelector('.praise-player');
    if (praiseWrap) praiseWrap.hidden = false;

    player.src = item.url;
    player.load();
    var positions = load(KEYS.positions, {}) || {};
    var resume = !item.live && positions[item.id] > 5 ? positions[item.id] : 0;
    if (resume) {
      player.addEventListener('loadedmetadata', function once() {
        player.removeEventListener('loadedmetadata', once);
        if (player.duration && resume < player.duration - 10) player.currentTime = resume;
      });
    }
    var p = player.play();
    if (p && p.catch) p.catch(function () { setStatus('재생 버튼을 누르면 시작돼요.'); });
    setStatus('');
    showNow(item);
    addRecent(item);
    refreshLists();
    try { wrap.scrollIntoView({ block: 'start', behavior: motionReduced() ? 'auto' : 'smooth' }); } catch (e) { /* noop */ }
  }

  function playFromList(kind, index) {
    if (kind === 'sermon') {
      playItem(state.sermons[index], state.sermons, index, 'sermon', 'live');
    } else if (kind === 'praise') {
      playItem(state.praise[index], state.praise, index, 'praise', 'praise');
    } else if (kind === 'search') {
      playItem(state.searchResults[index], state.searchResults, index, 'search', 'live');
    } else if (kind === 'bible') {
      playItem(state.bibleResults[index], state.bibleResults, index, 'bible', 'live');
    }
  }

  function playLive() {
    if (!state.live || !state.live.open) return;
    playItem({ id: 'live', title: '연세중앙교회 예배 생방송', date: '', url: state.live.url, category: '생방송', live: true }, [], -1, 'live', 'live');
  }

  function step(delta) {
    if (state.queue.length < 2) return;
    var next = state.queueIndex + delta;
    if (next < 0 || next >= state.queue.length) { setStatus(delta > 0 ? '마지막 영상이에요.' : '첫 영상이에요.'); return; }
    playItem(state.queue[next], state.queue, next, state.queueKind, state.tab);
  }

  player.addEventListener('ended', function () {
    var item = state.current;
    if (item && !item.live) {
      var positions = load(KEYS.positions, {}) || {};
      delete positions[item.id];
      save(KEYS.positions, positions);
    }
    var continuous = state.queueKind === 'praise' ? state.praiseContinuous : true;
    if (continuous && state.queueIndex >= 0 && state.queueIndex < state.queue.length - 1) {
      step(1);
    } else {
      setStatus('재생이 끝났어요.');
    }
  });

  var lastSaved = 0;
  player.addEventListener('timeupdate', function () {
    var item = state.current;
    if (!item || item.live) return;
    var now = Date.now();
    if (now - lastSaved < 5000) return;
    lastSaved = now;
    var positions = load(KEYS.positions, {}) || {};
    positions[item.id] = Math.floor(player.currentTime);
    var ids = Object.keys(positions);
    if (ids.length > 100) delete positions[ids[0]];
    save(KEYS.positions, positions);
  });

  player.addEventListener('error', function () {
    if (!state.current) return;
    setStatus('이 영상을 재생하지 못했어요. 잠시 후 다시 시도하거나 YBS 홈페이지에서 보실 수 있어요.', true);
  });

  // ---------- 영상 검색 ----------
  // 전체 검색은 설교와 찬양을 함께 보여 주므로 찬양 영상은 찬양으로 표시한다.
  function labelSearchVideo(v) {
    if (!isPraiseHubVideo(v) || v.category === '찬양') return v;
    var copy = {};
    Object.keys(v).forEach(function (k) { copy[k] = v[k]; });
    copy.category = '찬양';
    return copy;
  }

  function runSearch(query) {
    var q = String(query || '').trim();
    var box = $('search-results');
    if (!q) { state.searchResults = []; box.textContent = ''; return; }
    box.textContent = '';
    box.appendChild(el('p', 'muted small', '“' + q + '” 검색 중…'));
    var encoded = encodeURIComponent(q);
    fetchJson('tv_list.php?mt=&pg=1&key=&list_qty=100&search=' + encoded).then(function (d) {
      var list = flattenList(d, '검색').map(labelSearchVideo);
      var lower = q.replace(/\s+/g, '').toLowerCase();
      var matched = list.filter(function (v) { return v.title.replace(/\s+/g, '').toLowerCase().indexOf(lower) >= 0; });
      state.searchResults = matched.length ? matched : list;
      if (!state.searchResults.length) {
        box.textContent = '';
        box.appendChild(el('p', 'muted small', '검색 결과가 없어요.'));
        return;
      }
      renderVideoList(box, state.searchResults.slice(0, 50), 'search');
    }).catch(function () {
      var lower = q.replace(/\s+/g, '').toLowerCase();
      var localPool = state.sermons.concat(state.praise);
      state.searchResults = localPool.filter(function (v) { return v.title.replace(/\s+/g, '').toLowerCase().indexOf(lower) >= 0; });
      if (!state.searchResults.length) {
        errorBox(box, '검색하지 못했어요. YBS 홈페이지에서 찾아보실 수 있어요.', null);
        return;
      }
      renderVideoList(box, state.searchResults, 'search');
    });
  }

  // ---------- 다음 예배 카운트다운 ----------
  function renderNextWorship() {
    var node = $('worship-next');
    if (!node) return;
    var now = new Date();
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
    node.textContent = '다음 예배: ' + bestName + ' · ' + left;
    var liveNext = $('live-next-worship');
    if (liveNext) liveNext.textContent = node.textContent;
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

  // ---------- JSON 백업 / 복원 ----------
  function exportPwaBackup() {
    var payload = {
      format: 'logoson-pwa-backup',
      version: 1,
      createdAt: new Date().toISOString(),
      bookmarks: getList(KEYS.bookmarks),
      playlist: getList(KEYS.playlist),
      recent: getList(KEYS.recent),
      positions: load(KEYS.positions, {}) || {},
      theme: load(KEYS.theme, 'system'),
      font: load(KEYS.font, 'normal'),
      praiseContinuous: state.praiseContinuous
    };
    var text = JSON.stringify(payload, null, 2);
    var status = $('pwa-backup-status');
    try {
      var now = new Date();
      var pad = function (n) { return (n < 10 ? '0' : '') + n; };
      var fname = 'logoson-pwa-backup-' + now.getFullYear() + pad(now.getMonth() + 1) + pad(now.getDate()) + '.json';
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

  function importPwaBackupFile(file) {
    var status = $('pwa-backup-status');
    if (!file) return;
    var reader = new FileReader();
    reader.onload = function () {
      try {
        var data = JSON.parse(String(reader.result || ''));
        if (!data || data.format !== 'logoson-pwa-backup') {
          status.textContent = '올바른 LogosON 웹앱 백업 파일이 아니에요.';
          return;
        }
        if (Array.isArray(data.bookmarks)) save(KEYS.bookmarks, data.bookmarks.slice(0, 200));
        if (Array.isArray(data.playlist)) save(KEYS.playlist, data.playlist.slice(0, 200));
        if (Array.isArray(data.recent)) save(KEYS.recent, data.recent.slice(0, 30));
        if (data.positions && typeof data.positions === 'object') save(KEYS.positions, data.positions);
        if (data.theme === 'system' || data.theme === 'light' || data.theme === 'dark') {
          themeChoice = data.theme; save(KEYS.theme, themeChoice); applyTheme(themeChoice);
        }
        if (data.font === 'normal' || data.font === 'large') {
          fontChoice = data.font; save(KEYS.font, fontChoice); applyFont(fontChoice);
        }
        if (typeof data.praiseContinuous === 'boolean') {
          state.praiseContinuous = data.praiseContinuous;
          save(KEYS.praiseContinuous, state.praiseContinuous);
        }
        renderSaved(); renderContinue(); refreshLists();
        status.textContent = '백업을 불러왔어요.';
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

  // ---------- 취침 타이머 (직접 입력) ----------
  var sleepEnd = 0;
  var sleepTick = null;
  function renderSleep() {
    if (!sleepEnd) { $('sleep-state').textContent = '타이머가 꺼져 있어요.'; return; }
    var left = Math.max(0, sleepEnd - Date.now());
    var total = Math.ceil(left / 1000);
    var m = Math.floor(total / 60), s = total % 60;
    $('sleep-state').textContent = '남은 시간 ' + m + '분 ' + (s < 10 ? '0' : '') + s + '초 후 재생을 멈춰요.';
  }
  function checkSleep() {
    if (!sleepEnd) return;
    if (Date.now() >= sleepEnd) {
      cancelSleep(true);
      player.pause();
      var frame = $('bible-frame');
      if (frame && frame.src && frame.src !== 'about:blank') { var src = frame.src; frame.src = 'about:blank'; frame.src = src; }
      $('sleep-state').textContent = '취침 타이머가 끝나 재생을 멈췄어요.';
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
    if (!sleepEnd) return;
    // 백그라운드에서도 재생은 정한 시각에 끝나야 하므로 한 번만 예약한다.
    if (document.hidden) {
      sleepTick = setTimeout(function () {
        sleepTick = null;
        checkSleep();
        if (sleepEnd) scheduleSleep();
      }, Math.max(0, sleepEnd - Date.now()));
    } else {
      sleepTick = setInterval(checkSleep, 1000);
    }
  }
  function startSleep(minutes) {
    cancelSleep(true);
    sleepEnd = Date.now() + minutes * 60000;
    scheduleSleep();
    renderSleep();
  }
  function cancelSleep(silent) {
    clearSleepTick();
    sleepEnd = 0;
    if (!silent) $('sleep-state').textContent = '타이머를 취소했어요.';
  }

  $('sleep-form').addEventListener('submit', function (e) {
    e.preventDefault();
    var raw = $('sleep-minutes').value.trim();
    var minutes = Number(raw);
    if (!raw || !isFinite(minutes) || minutes < 1 || minutes > 600 || Math.floor(minutes) !== minutes) {
      $('sleep-state').textContent = '1분부터 600분 사이의 숫자를 입력해 주세요.';
      return;
    }
    startSleep(minutes);
  });

  // ---------- 이벤트 ----------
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
      playFromList(playBtn.getAttribute('data-play-kind'), Number(playBtn.getAttribute('data-play-index')));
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
      case 'play-live': playLive(); break;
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
      case 'remove-saved': {
        var k = keyForKind(btn.getAttribute('data-kind'));
        save(k, getList(k).filter(function (x) { return x.id !== id; }));
        renderSaved(); renderContinue(); refreshLists();
        break;
      }
      case 'play-playlist': {
        var pl = getList(KEYS.playlist);
        if (!pl.length) break;
        playItem(pl[0], pl, 0, 'playlist', pl[0].category === '찬양' ? 'praise' : 'live');
        break;
      }
      case 'clear-playlist':
        if (getList(KEYS.playlist).length && !window.confirm('내 재생목록을 모두 삭제할까요?')) break;
        save(KEYS.playlist, []); renderSaved(); refreshLists();
        break;
      case 'clear-recent':
        save(KEYS.recent, []); renderSaved(); renderContinue();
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
        state.searchResults = [];
        if ($('search-results')) $('search-results').textContent = '';
        break;
      case 'export-backup':
        exportPwaBackup();
        break;
    }
  });

  // 연속 재생 버튼 초기 상태
  (function () {
    var b = $('praise-continuous');
    b.setAttribute('aria-pressed', String(state.praiseContinuous));
    b.textContent = state.praiseContinuous ? '연속 재생 켜짐' : '연속 재생 꺼짐';
  })();

  renderBible();
  renderBible66();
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
  showTab('home');
  loadLive();
  loadSermons();
  loadPraise();


  player.addEventListener('play', function () {
    document.dispatchEvent(new CustomEvent('logoson:video-play'));
  });

  // 일반 백그라운드에서는 미리보기와 화면 갱신만 멈추고, 사용자가 듣는 재생은 유지한다.
  document.addEventListener('visibilitychange', function () {
    if (document.hidden) {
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
    }
    syncUiTimers();
    scheduleSleep();
  });

  if ('serviceWorker' in navigator) {
    window.addEventListener('load', function () {
      navigator.serviceWorker.register('./sw.js', { scope: './' }).catch(function () { /* 오프라인 캐시 없이도 동작 */ });
    });
  }
})();
