/* LogosON 5.26.219 — 아이폰에서 쓰는 법 */
(function () {
  'use strict';

  // 안내 문구는 모두 여기에 모아 둡니다.
  var TEXT = {
    title: '아이폰에서 쓰는 법',
    menu: '아이폰에서 쓰는 법',
    sharePageTitle: '로고스온 아이폰에서 쓰는 법',
    shareIntro: '이 주소를 Safari로 열어 주세요',
    installTitle: '홈 화면에 추가',
    install: [
      { text: '**Safari**로 이 페이지를 열어 주세요. (카카오톡·네이버 앱 안에서 열었다면 오른쪽 아래 ~⋯~ → ~Safari로 열기~)', icons: ['safari', 'more'] },
      { text: '화면 아래의 **공유 버튼**(네모에서 화살표가 올라간 모양)을 누르세요. 안 보이면 ~⋯~ 버튼을 먼저 누르세요.', icons: ['share'] },
      { text: '목록을 내려서 **홈 화면에 추가**를 누르세요.', icons: ['add'] },
      { text: '오른쪽 위 **추가**를 누르면 끝이에요. 이제 홈 화면의 로고스온 아이콘으로 열어 주세요.', icons: ['check'] }
    ],
    openSafari: 'Safari로 열어 주세요',
    otherBrowserStep: '카카오톡·네이버 앱 안에서 열었다면 ~⋯~ → ~Safari로 열기~',
    otherBrowserCopy: '주소를 복사한 뒤 Safari 주소창에 붙여 넣어 주세요.',
    copy: '주소 복사',
    copied: '주소를 복사했어요. Safari에 붙여 넣어 주세요.',
    copyFailed: '복사하지 못했어요. 아래 주소를 길게 눌러 복사해 주세요.',
    address: '로고스온 주소',
    captureTitle: '화면 기록으로 녹음하기',
    captureSheetTitle: '아이폰에서는 화면 기록으로 앱 소리를 저장해요',
    captureButton: '화면 기록',
    captureSteps: [
      { text: '화면 오른쪽 위를 아래로 쓸어 제어 센터를 열어요.', icons: ['down'] },
      { text: '동그라미 ~화면 기록~ 버튼을 **길게** 눌러 아래 ~마이크~가 꺼짐(회색)인지 확인하고 ~기록 시작~을 눌러요. 마이크가 켜져 있으면 주변 소리가 같이 녹음되니 꼭 꺼 주세요. 3초 뒤 시작돼요. (버튼이 없으면 설정 → 제어 센터에서 추가)', icons: ['record'] },
      { text: '끝나면 왼쪽 위 빨간 표시를 눌러 멈춰요. 사진 앱에 저장돼요.', icons: ['stop'] }
    ],
    captureNotes: [
      '녹화하는 동안에는 화면을 켜 두세요.',
      '일부 영상은 소리가 담기지 않을 수 있어요.'
    ],
    updateTitle: '업데이트는 자동',
    updateText: '새 버전은 앱을 다시 열 때 저절로 적용돼요. 따로 설치할 필요 없어요.',
    firstCaptureTitle: '녹음은 아이폰 화면 기록으로',
    troubleTitle: '안 될 때 해 볼 것',
    trouble: [
      { q: '홈 화면에 추가가 안 보여요', a: 'Safari로 열었는지 확인해 주세요. 카카오톡·네이버 앱 안에서는 추가할 수 없어요.' },
      { q: '새 기능이 안 보여요', a: '앱을 완전히 닫았다가 다시 열어 주세요.' }
    ],
    later: '나중에',
    ok: '알겠어요',
    close: '닫기',
    skip: '건너뛰기',
    next: '다음',
    start: '시작하기',
    openApp: '로고스온 열기',
    share: '안내 페이지 보기',
    pageCount: function (n, total) { return n + ' / ' + total; }
  };

  var $ = function (id) { return document.getElementById(id); };
  var ua = navigator.userAgent || '';
  var ios = /iPhone|iPad|iPod/.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  var otherBrowser = /CriOS|FxiOS|EdgiOS|OPiOS|OPT\/|YaBrowser|DuckDuckGo|KAKAOTALK|NAVER\(inapp|Naver|Instagram|FBAN|FBAV|FB_IAB|Line\/|everytimeApp|DaumApps|DaumDevice|BAND|Twitter|GSA\/|Whale|SamsungBrowser/i.test(ua);
  var safari = ios && !otherBrowser && /Safari\//.test(ua) && /Version\//.test(ua);
  var standalone = navigator.standalone === true || !!(window.matchMedia && window.matchMedia('(display-mode: standalone)').matches);
  var sharedPage = document.body.getAttribute('data-guide-page') === 'shared';
  var LATER_KEY = 'logoson.pwa.guideLaterUntil';
  var FIRST_KEY = 'logoson.pwa.guideFirstSeen';
  var WEEK = 7 * 24 * 60 * 60 * 1000;
  var APP_URL = 'https://skypsj032-code.github.io/LogosON/pwa/';

  var paths = {
    safari: '<circle cx="12" cy="12" r="9"/><path d="m16 8-2.5 5.5L8 16l2.5-5.5z"/>',
    more: '<circle cx="12" cy="12" r="9"/><circle cx="8" cy="12" r=".8"/><circle cx="12" cy="12" r=".8"/><circle cx="16" cy="12" r=".8"/>',
    share: '<path d="M12 15V3M8 7l4-4 4 4"/><path d="M8 10H6a1 1 0 0 0-1 1v9a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-9a1 1 0 0 0-1-1h-2"/>',
    add: '<rect x="4" y="4" width="16" height="16" rx="3"/><path d="M12 8v8M8 12h8"/>',
    check: '<path d="m5 12 4 4L19 6"/>',
    down: '<path d="M12 4v15M6 13l6 6 6-6"/>',
    record: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/>',
    stop: '<circle cx="12" cy="12" r="9"/><rect x="9" y="9" width="6" height="6" rx="1"/>',
    close: '<path d="M6 6l12 12M18 6 6 18"/>',
    clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    copy: '<rect x="8" y="8" width="12" height="13" rx="2"/><path d="M16 8V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h3"/>',
    next: '<path d="m9 5 7 7-7 7"/>',
    book: '<path d="M12 6c-3-2-6-2-9-1v14c3-1 6-1 9 1 3-2 6-2 9-1V5c-3-1-6-1-9 1zM12 6v14"/>'
  };

  function node(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  }
  function rich(tag, cls, text) {
    var n = node(tag, cls);
    String(text).split(/(\*\*[^*]+\*\*|~[^~]+~)/g).forEach(function (part) {
      if (!part) return;
      if (/^\*\*[^*]+\*\*$/.test(part)) n.appendChild(node('strong', '', part.slice(2, -2)));
      else if (/^~[^~]+~$/.test(part)) n.appendChild(node('span', 'guide-key', part.slice(1, -1)));
      else n.appendChild(document.createTextNode(part));
    });
    return n;
  }
  function icon(name) {
    var s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    var attrs = { 'class': 'guide-icon', viewBox: '0 0 24 24', width: '22', height: '22', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.8', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true', focusable: 'false' };
    Object.keys(attrs).forEach(function (k) { s.setAttribute(k, attrs[k]); });
    s.innerHTML = paths[name];
    return s;
  }
  function fill(b, name, text) {
    b.textContent = '';
    b.appendChild(icon(name));
    b.appendChild(node('span', '', text));
    return b;
  }
  function button(name, text, fn, cls) {
    var b = node('button', 'btn guide-btn' + (cls ? ' ' + cls : ''));
    b.type = 'button';
    fill(b, name, text);
    b.addEventListener('click', fn);
    return b;
  }
  function get(key) {
    try { return localStorage.getItem(key); } catch (e) { return null; }
  }
  function set(key, value) {
    try { localStorage.setItem(key, String(value)); } catch (e) { /* 이번 화면에서만 기억 */ }
  }

  function steps(items) {
    var ol = node('ol', 'guide-steps');
    items.forEach(function (item, i) {
      var li = node('li', 'guide-step');
      var num = node('span', 'guide-number', String(i + 1));
      num.setAttribute('aria-hidden', 'true');
      li.appendChild(num);
      var body = node('div', 'guide-step-body');
      var p = rich('p', '', item.text);
      item.icons.forEach(function (name) {
        var wrap = node('span', 'guide-step-icon');
        wrap.appendChild(icon(name));
        p.appendChild(wrap);
      });
      body.appendChild(p);
      li.appendChild(body);
      ol.appendChild(li);
    });
    return ol;
  }

  function copyPanel(container) {
    var status = node('p', 'guide-copy-status');
    status.setAttribute('role', 'status');
    var actions = node('div', 'guide-copy');
    var copy = button('copy', TEXT.copy, function () {
      function done() { status.textContent = TEXT.copied; }
      function fallback() {
        var ta = node('textarea', 'guide-copy-temp');
        ta.value = APP_URL;
        ta.setAttribute('readonly', '');
        container.appendChild(ta);
        var ok = false;
        try {
          ta.focus({ preventScroll: true });
          ta.select();
          ta.setSelectionRange(0, ta.value.length);
          ok = document.execCommand('copy');
        } catch (e) { ok = false; }
        ta.remove();
        copy.focus({ preventScroll: true });
        if (ok) { done(); return; }
        status.textContent = TEXT.copyFailed;
        var input = container.querySelector('.guide-copy-manual input');
        if (!input) {
          var label = node('label', 'guide-copy-manual', TEXT.address);
          input = node('input', 'input');
          input.type = 'text';
          input.readOnly = true;
          input.value = APP_URL;
          label.appendChild(input);
          container.appendChild(label);
        }
        input.focus({ preventScroll: true });
        input.select();
      }
      if (navigator.clipboard && navigator.clipboard.writeText) {
        try { navigator.clipboard.writeText(APP_URL).then(done, fallback); }
        catch (e) { fallback(); }
      } else fallback();
    }, 'primary');
    actions.appendChild(copy);
    container.appendChild(actions);
    container.appendChild(status);
  }

  function installSteps() {
    var other = ios && !safari && !standalone;
    var items = TEXT.install.map(function (x, i) {
      return other && i === 0 ? { text: TEXT.otherBrowserStep, icons: ['more', 'safari'] } : x;
    });
    var wrapper = node('div', 'guide-install');
    if (other) wrapper.appendChild(node('p', 'guide-other', TEXT.openSafari));
    var list = steps(items);
    if (other) {
      Array.prototype.forEach.call(list.children, function (li, i) {
        li.classList.add(i === 0 ? 'is-highlighted' : 'is-later');
      });
      var first = list.children[0].querySelector('.guide-step-body');
      first.appendChild(node('p', '', TEXT.otherBrowserCopy));
      copyPanel(first);
    }
    wrapper.appendChild(list);
    return wrapper;
  }

  function captureContent() {
    var box = node('div', 'guide-capture');
    box.appendChild(steps(TEXT.captureSteps));
    var notes = node('div', 'guide-notes');
    TEXT.captureNotes.forEach(function (t) { notes.appendChild(node('p', '', t)); });
    box.appendChild(notes);
    return box;
  }

  function troubles() {
    var dl = node('dl', 'guide-trouble');
    TEXT.trouble.forEach(function (t) {
      var row = node('div');
      row.appendChild(node('dt', '', t.q));
      row.appendChild(node('dd', '', t.a));
      dl.appendChild(row);
    });
    return dl;
  }

  function section(title, content) {
    var s = node('section', sharedPage ? 'card guide-section' : 'guide-section');
    s.appendChild(node('h3', '', title));
    s.appendChild(content);
    return s;
  }
  function fullGuide(target) {
    target.appendChild(section(TEXT.installTitle, installSteps()));
    target.appendChild(section(TEXT.captureTitle, captureContent()));
    target.appendChild(section(TEXT.updateTitle, node('p', '', TEXT.updateText)));
    target.appendChild(section(TEXT.troubleTitle, troubles()));
  }

  if (sharedPage) {
    try {
      var theme = JSON.parse(get('logoson.pwa.theme') || 'null');
      if (theme === 'light' || theme === 'dark') document.documentElement.setAttribute('data-theme', theme);
      if (JSON.parse(get('logoson.pwa.font') || 'null') === 'large') document.documentElement.setAttribute('data-font', 'large');
    } catch (e) { /* 기기 설정을 따름 */ }
    document.title = TEXT.sharePageTitle;
    $('shared-title').textContent = TEXT.title;
    $('shared-intro').textContent = TEXT.shareIntro;
    fullGuide($('shared-content'));
    fill($('shared-open'), 'next', TEXT.openApp);
    return;
  }

  if (!ios) return;

  Array.prototype.forEach.call(document.querySelectorAll('[data-ios-guide]'), function (n) { n.hidden = false; });
  var oldInstall = $('legacy-install-card');
  if (oldInstall) oldInstall.hidden = true;

  var overlay = null, sheet = null, previousFocus = null, inertState = [], onDismiss = null;
  function closeSheet(recordDismissal) {
    if (!overlay) return;
    var callback = onDismiss;
    onDismiss = null;
    if (recordDismissal && callback) callback();
    overlay.remove();
    overlay = null;
    sheet = null;
    inertState.forEach(function (x) { x.n.inert = x.inert; });
    inertState = [];
    document.documentElement.classList.remove('guide-open');
    document.removeEventListener('keydown', onKey, true);
    if (previousFocus && document.contains(previousFocus) && typeof previousFocus.focus === 'function') {
      previousFocus.focus({ preventScroll: true });
    }
  }
  function focusable() {
    if (!sheet) return [];
    return Array.prototype.filter.call(sheet.querySelectorAll('button, a[href], input, [tabindex="0"]'), function (n) {
      return !n.disabled && n.getClientRects().length > 0;
    });
  }
  function onKey(e) {
    if (!overlay) return;
    if (e.key === 'Escape') {
      e.preventDefault();
      closeSheet(true);
    } else if (e.key === 'Tab') {
      var items = focusable();
      if (!items.length) { e.preventDefault(); sheet.focus(); return; }
      var first = items[0], last = items[items.length - 1];
      var inside = sheet.contains(document.activeElement);
      if (e.shiftKey && (document.activeElement === first || document.activeElement === sheet || !inside)) {
        e.preventDefault(); last.focus();
      } else if (!e.shiftKey && (document.activeElement === last || document.activeElement === sheet || !inside)) {
        e.preventDefault(); first.focus();
      }
    }
  }
  function openSheet(title, kind, dismiss) {
    closeSheet(false);
    previousFocus = document.activeElement;
    onDismiss = dismiss || null;
    overlay = node('div', 'guide-overlay');
    overlay.id = 'guide-overlay';
    sheet = node('div', 'guide-sheet');
    sheet.id = 'guide-sheet';
    sheet.setAttribute('role', 'dialog');
    sheet.setAttribute('aria-modal', 'true');
    sheet.setAttribute('aria-labelledby', 'guide-sheet-title');
    sheet.setAttribute('data-kind', kind);
    sheet.tabIndex = -1;
    var header = node('div', 'guide-sheet-header');
    var h = node('h2', '', title);
    h.id = 'guide-sheet-title';
    header.appendChild(h);
    sheet.appendChild(header);
    var body = node('div', 'guide-sheet-body');
    sheet.appendChild(body);
    var footer = node('div', 'guide-sheet-footer');
    sheet.appendChild(footer);
    overlay.appendChild(sheet);
    overlay.addEventListener('click', function (e) {
      if (e.target === overlay) closeSheet(true);
    });
    Array.prototype.forEach.call(document.body.children, function (n) {
      if (n.tagName === 'SCRIPT') return;
      inertState.push({ n: n, inert: !!n.inert });
      n.inert = true;
    });
    document.body.appendChild(overlay);
    document.documentElement.classList.add('guide-open');
    document.addEventListener('keydown', onKey, true);
    sheet.focus({ preventScroll: true });
    return { body: body, footer: footer };
  }

  function rememberLater() { set(LATER_KEY, Date.now() + WEEK); }

  function openInstall() {
    var v = openSheet(TEXT.title, 'install', rememberLater);
    v.body.appendChild(installSteps());
    v.footer.appendChild(button('clock', TEXT.later, function () { closeSheet(true); }, 'guide-tertiary'));
    v.footer.appendChild(button('check', TEXT.ok, function () {
      rememberLater();
      closeSheet(false);
    }, 'primary'));
  }

  function openCapture() {
    var v = openSheet(TEXT.captureSheetTitle, 'capture');
    v.body.appendChild(captureContent());
    v.footer.appendChild(button('check', TEXT.ok, function () { closeSheet(false); }, 'primary'));
  }

  function openFull() {
    var v = openSheet(TEXT.title, 'full');
    fullGuide(v.body);
    var link = node('a', 'btn guide-btn guide-share-link');
    link.href = '../iphone/';
    link.target = '_blank';
    link.rel = 'noopener';
    fill(link, 'share', TEXT.share);
    v.body.appendChild(link);
    v.footer.appendChild(button('close', TEXT.close, function () { closeSheet(false); }, 'primary'));
  }

  function openFirst() {
    set(FIRST_KEY, 'true');
    var v = openSheet(TEXT.title, 'first');
    var cards = [
      { title: TEXT.firstCaptureTitle, content: captureContent },
      { title: TEXT.updateTitle, content: function () { return node('p', '', TEXT.updateText); } }
    ];
    var index = 0;
    var track = node('div', 'guide-track');
    track.tabIndex = 0;
    track.setAttribute('role', 'region');
    track.setAttribute('aria-label', TEXT.title);
    var slides = cards.map(function (card) {
      var slide = node('section', 'guide-slide');
      slide.appendChild(node('h3', '', card.title));
      slide.appendChild(card.content());
      track.appendChild(slide);
      return slide;
    });
    var count = node('p', 'guide-count');
    count.setAttribute('aria-live', 'polite');
    v.body.appendChild(track);
    v.body.appendChild(count);

    var skip = button('close', TEXT.skip, function () { closeSheet(false); }, 'guide-tertiary');
    var next = button('next', TEXT.next, function () {
      if (index === cards.length - 1) closeSheet(false);
      else go(index + 1);
    }, 'primary');
    v.footer.appendChild(skip);
    v.footer.appendChild(next);

    function update(i) {
      index = i;
      count.textContent = TEXT.pageCount(i + 1, cards.length);
      slides.forEach(function (s, n) {
        s.setAttribute('aria-hidden', String(n !== i));
        s.inert = n !== i;
      });
      var last = i === cards.length - 1;
      fill(next, last ? 'check' : 'next', last ? TEXT.start : TEXT.next);
      slideHeights();
    }
    function slideHeights() {
      // 현재 카드의 내용에 맞춰 높이를 바꿔 짧은 카드 아래가 비지 않게 합니다.
      track.style.height = '';
      track.style.overflow = 'hidden';
      var height = slides[index].offsetHeight;
      track.style.height = height + 'px';
      track.style.overflow = '';
    }
    function go(i) {
      i = Math.max(0, Math.min(cards.length - 1, i));
      index = i;
      track.scrollLeft = i * track.clientWidth;
      update(i);
    }
    track.addEventListener('scroll', function () {
      if (!track.clientWidth) return;
      var i = Math.round(track.scrollLeft / track.clientWidth);
      i = Math.max(0, Math.min(cards.length - 1, i));
      if (i !== index) update(i);
    }, { passive: true });
    track.addEventListener('keydown', function (e) {
      if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') {
        e.preventDefault();
        go(index + (e.key === 'ArrowRight' ? 1 : -1));
      }
    });
    update(0);
  }

  var menu = $('guide-open');
  fill(menu, 'book', TEXT.menu);
  menu.addEventListener('click', openFull);
  Array.prototype.forEach.call(document.querySelectorAll('[data-screen-capture]'), function (b) {
    fill(b, 'record', TEXT.captureButton);
    b.addEventListener('click', openCapture);
  });

  var bottom = $('guide-troubleshooting');
  bottom.appendChild(node('h3', 'section-title tight', TEXT.troubleTitle));
  bottom.appendChild(troubles());

  if (standalone) {
    if (get(FIRST_KEY) !== 'true') openFirst();
  } else {
    var until = Number(get(LATER_KEY)) || 0;
    if (Date.now() >= until) openInstall();
  }
})();
