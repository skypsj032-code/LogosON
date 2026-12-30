/* LogosON 5.26.219 — 마이크 녹음 (이 기기에만 저장) */
(function () {
  'use strict';
  var $ = function (id) { return document.getElementById(id); };
  var INTRO_KEY = 'logoson.pwa.recordingIntroSeen';
  var INTERRUPTED = '녹화가 중단되어 일부만 저장됨';
  var paths = {
    mic: '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3M8 21h8"/>',
    stop: '<rect x="6" y="6" width="12" height="12" rx="1" fill="currentColor"/>',
    play: '<path d="M8 5l11 7-11 7z"/>',
    pause: '<path d="M8 5v14M16 5v14"/>',
    edit: '<path d="M4 20h4L19 9l-4-4L4 16v4zM13 7l4 4"/>',
    trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v5M14 11v5"/>',
    share: '<path d="M12 16V3M7 8l5-5 5 5M5 13v7h14v-7"/>',
    back: '<path d="M15 5l-7 7 7 7"/>',
    check: '<path d="M5 12l4 4L19 6"/>',
    close: '<path d="M6 6l12 12M18 6L6 18"/>',
    save: '<path d="M12 3v12M7 10l5 5 5-5M5 20h14"/>'
  };
  function icon(name) {
    return '<svg class="rec-icon" viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">' + paths[name] + '</svg>';
  }
  function setButton(b, name, text) {
    b.innerHTML = icon(name);
    var s = document.createElement('span');
    s.textContent = text;
    b.appendChild(s);
  }
  function button(name, text, fn, cls, aria) {
    var b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn rec-btn' + (cls ? ' ' + cls : '');
    setButton(b, name, text);
    if (aria) b.setAttribute('aria-label', aria);
    b.addEventListener('click', fn);
    return b;
  }
  function node(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  }
  function timeText(ms) {
    var t = Math.max(0, Math.floor((ms || 0) / 1000));
    var h = Math.floor(t / 3600), m = Math.floor((t % 3600) / 60), s = t % 60;
    var p = function (n) { return (n < 10 ? '0' : '') + n; };
    return (h ? h + ':' + p(m) : p(m)) + ':' + p(s);
  }
  function defaultName(ts) {
    var d = new Date(ts);
    var p = function (n) { return (n < 10 ? '0' : '') + n; };
    return '녹음 ' + (d.getMonth() + 1) + '월 ' + d.getDate() + '일 ' + p(d.getHours()) + ':' + p(d.getMinutes());
  }
  function baseType(type) { return String(type || '').split(';')[0].trim().toLowerCase(); }
  function extension(type) {
    var t = baseType(type);
    if (t === 'audio/mp4' || t === 'audio/aac') return t === 'audio/aac' ? 'aac' : 'm4a';
    if (t === 'audio/ogg') return 'ogg';
    if (t === 'audio/mpeg') return 'mp3';
    if (t === 'audio/wav') return 'wav';
    return 'webm';
  }

  // ---------- IndexedDB ----------
  var dbPromise = null;
  function db() {
    if (!dbPromise) {
      dbPromise = new Promise(function (resolve, reject) {
        if (!window.indexedDB) { reject(new Error('IndexedDB unavailable')); return; }
        var req;
        try { req = indexedDB.open('logoson-pwa-recordings', 1); }
        catch (e) { reject(e); return; }
        req.onupgradeneeded = function () {
          var d = req.result;
          d.createObjectStore('recordings', { keyPath: 'id' });
          var c = d.createObjectStore('chunks', { keyPath: ['recId', 'seq'] });
          c.createIndex('recId', 'recId');
        };
        req.onsuccess = function () {
          var d = req.result;
          d.onversionchange = function () { d.close(); dbPromise = null; };
          resolve(d);
        };
        req.onerror = function () { reject(req.error); };
        req.onblocked = function () { reject(new Error('IndexedDB blocked')); };
      }).catch(function (e) { dbPromise = null; throw e; });
    }
    return dbPromise;
  }
  function transaction(stores, mode, fn) {
    return db().then(function (d) {
      return new Promise(function (resolve, reject) {
        var tx, result;
        try {
          tx = d.transaction(stores, mode);
          fn(tx, function (v) { result = v; });
        } catch (e) { reject(e); return; }
        tx.oncomplete = function () { resolve(result); };
        tx.onerror = function () { reject(tx.error || new Error('저장 실패')); };
        tx.onabort = function () { reject(tx.error || new Error('저장 취소')); };
      });
    });
  }
  var allStores = ['recordings', 'chunks'];
  function removeChunks(tx, id) {
    var req = tx.objectStore('chunks').index('recId').openCursor(IDBKeyRange.only(id));
    req.onsuccess = function () {
      var c = req.result;
      if (c) { c.delete(); c.continue(); }
    };
  }
  function putFinal(rec) {
    return transaction(allStores, 'readwrite', function (tx) {
      tx.objectStore('recordings').put(rec);
      removeChunks(tx, rec.id);
    });
  }
  function getRecord(id) {
    return transaction(['recordings'], 'readonly', function (tx, done) {
      var r = tx.objectStore('recordings').get(id);
      r.onsuccess = function () { done(r.result); };
    });
  }
  function listRecords() {
    return transaction(['recordings'], 'readonly', function (tx, done) {
      var r = tx.objectStore('recordings').getAll();
      r.onsuccess = function () { done(r.result || []); };
    });
  }

  var records = [];
  var session = null;
  var unsaved = [];
  var introSeenMemory = false;
  var wake = null;
  var wakePending = false;
  var dimTimer = null;
  var dimmed = false;
  var returnContext = null;
  var currentTabProvider = null;
  var audio = $('rec-audio');
  var audioUrl = null;
  var playingId = null;
  var renderSeq = 0;

  function setMessage(text, error) {
    var m = $('rec-status');
    m.textContent = text || '';
    m.classList.toggle('error', !!error);
  }
  function supported() {
    return !!(window.isSecureContext !== false && navigator.mediaDevices &&
      navigator.mediaDevices.getUserMedia && window.MediaRecorder && window.indexedDB);
  }
  function introSeen() {
    if (introSeenMemory) return true;
    try { return localStorage.getItem(INTRO_KEY) === 'true'; } catch (e) { return false; }
  }
  function chooseType() {
    var list = ['audio/mp4', 'audio/webm;codecs=opus', 'audio/webm', 'audio/ogg;codecs=opus', 'audio/ogg'];
    if (typeof MediaRecorder.isTypeSupported !== 'function') return '';
    for (var i = 0; i < list.length; i++) {
      try { if (MediaRecorder.isTypeSupported(list[i])) return list[i]; } catch (e) { /* 다음 형식 */ }
    }
    return '';
  }
  function releaseStream(stream) {
    if (stream) stream.getTracks().forEach(function (t) { try { t.stop(); } catch (e) { /* 무시 */ } });
  }
  function wakeNotice() {
    if (session && session.phase === 'recording') $('rec-wake').textContent = '녹음 중에는 화면을 켜 두세요';
  }
  function releaseWake() {
    var w = wake;
    wake = null;
    if (w) { try { Promise.resolve(w.release()).catch(function () {}); } catch (e) { /* 무시 */ } }
  }
  function acquireWake() {
    if (!session || session.phase !== 'recording' || document.hidden) return;
    if (!navigator.wakeLock || typeof navigator.wakeLock.request !== 'function') { wakeNotice(); return; }
    if ((wake && !wake.released) || wakePending) return;
    wakePending = true;
    var requested;
    try { requested = navigator.wakeLock.request('screen'); }
    catch (e) { wakePending = false; wakeNotice(); return; }
    Promise.resolve(requested).then(function (lock) {
      wakePending = false;
      if (!session || session.phase !== 'recording' || document.hidden) {
        try { Promise.resolve(lock.release()).catch(function () {}); } catch (e) { /* 무시 */ }
        if (session && session.phase === 'recording' && !document.hidden) acquireWake();
        return;
      }
      wake = lock;
      $('rec-wake').textContent = '';
      lock.addEventListener('release', function () {
        if (wake !== lock) return;
        wake = null;
        if (session && session.phase === 'recording') wakeNotice();
      });
    }).catch(function () {
      wakePending = false;
      wakeNotice();
    });
  }

  function elapsed(s) {
    if (!s || !s.startedAt) return 0;
    return Math.max(0, (s.endedAt || Date.now()) - s.startedAt);
  }
  function updateTime() {
    if (!session) return;
    var t = timeText(elapsed(session));
    if ($('rec-time').textContent !== t) $('rec-time').textContent = t;
    if (dimmed && $('rec-dim-time').textContent !== t) $('rec-dim-time').textContent = t;
  }

  // 어둡게 보는 동안 배경 요소는 키보드 포커스에서도 제외한다.
  var inertState = [];
  function setInert(root, on) {
    if (on) {
      inertState = [];
      Array.prototype.forEach.call(document.body.children, function (n) {
        if (n === root || n.tagName === 'SCRIPT') return;
        inertState.push({ n: n, inert: n.inert });
        n.inert = true;
      });
    } else {
      inertState.forEach(function (x) { x.n.inert = !!x.inert; });
      inertState = [];
    }
  }
  function clearDimTimer() {
    if (dimTimer) clearTimeout(dimTimer);
    dimTimer = null;
  }
  function enterDim() {
    dimTimer = null;
    if (!session || session.phase !== 'recording' || document.hidden || dimmed) return;
    dimmed = true;
    dimFocus = document.activeElement;
    $('rec-dim-time').textContent = timeText(elapsed(session));
    $('rec-dim').hidden = false;
    setInert($('rec-dim'), true);
    $('rec-dim').focus({ preventScroll: true });
  }
  function scheduleDim() {
    clearDimTimer();
    if (session && session.phase === 'recording' && !document.hidden) dimTimer = setTimeout(enterDim, 10000);
  }
  var dimFocus = null;
  function leaveDim() {
    clearDimTimer();
    if (!dimmed) return;
    dimmed = false;
    $('rec-dim').hidden = true;
    setInert($('rec-dim'), false);
    if (dimFocus && document.contains(dimFocus) && !dimFocus.hidden) {
      try { dimFocus.focus({ preventScroll: true }); } catch (e) { /* 무시 */ }
    }
    dimFocus = null;
    scheduleDim();
  }

  function controls() {
    var phase = session ? session.phase : '';
    $('rec-start').hidden = !!session;
    $('rec-start').disabled = !supported();
    $('rec-stop').hidden = phase !== 'recording';
    $('rec-stop').disabled = false;
    $('rec-cancel').hidden = phase !== 'requesting';
    if (phase === 'requesting' || phase === 'saving') $('rec-intro').hidden = true;
    var active = phase === 'recording' || phase === 'stopping' || phase === 'saving';
    $('rec-banner').hidden = !active || phase !== 'recording';
    var busy = phase === 'recording' || phase === 'stopping' || phase === 'saving';
    document.body.classList.toggle('recording-active', busy);
    document.dispatchEvent(new CustomEvent('logoson:recording', { detail: { active: busy } }));
  }

  function stopPlaybackAudio() {
    audio.pause();
    syncPlayButtons();
  }
  function syncPlayButtons() {
    Array.prototype.forEach.call(document.querySelectorAll('[data-rec-play]'), function (b) {
      var playing = b.getAttribute('data-rec-play') === playingId && !audio.paused;
      setButton(b, playing ? 'pause' : 'play', playing ? '일시정지' : '재생');
      var rec = records.concat(unsaved).filter(function (r) { return r.id === b.getAttribute('data-rec-play'); })[0];
      if (rec) b.setAttribute('aria-label', rec.name + (playing ? ' 일시정지' : ' 재생'));
    });
  }

  function begin() {
    if (session) return;
    if (!supported()) {
      setMessage('이 브라우저에서는 녹음할 수 없어요. 아이폰의 Safari를 최신 버전으로 업데이트한 뒤 다시 열어 주세요.', true);
      return;
    }
    if (unsaved.length) {
      setMessage('저장하지 못한 녹음이 있어요. 먼저 다시 저장하거나 파일로 저장해 주세요.', true);
      return;
    }
    if (document.hidden) return;
    var s = {
      id: Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 10),
      phase: 'requesting', stream: null, recorder: null, chunks: [], writes: Promise.resolve(),
      startedAt: 0, endedAt: 0, interrupted: false, tick: null, type: '', finished: false
    };
    session = s;
    stopPlaybackAudio();
    setMessage('마이크 사용을 허용해 주세요.');
    controls();
    var request;
    try {
      request = navigator.mediaDevices.getUserMedia({ audio: { channelCount: { ideal: 1 } }, video: false });
    } catch (e) { session = null; permissionError(e); controls(); return; }
    Promise.resolve(request).then(function (stream) {
      if (session !== s) { releaseStream(stream); return; }
      if (document.hidden) {
        releaseStream(stream);
        session = null;
        setMessage('화면을 벗어나서 녹음을 시작하지 않았어요. 다시 시작해 주세요.');
        controls();
        return;
      }
      s.stream = stream;
      var type = chooseType();
      var recorder;
      try {
        var options = { audioBitsPerSecond: 64000 };
        if (type) options.mimeType = type;
        try { recorder = new MediaRecorder(stream, options); }
        catch (e) {
          try { recorder = type ? new MediaRecorder(stream, { mimeType: type }) : new MediaRecorder(stream); }
          catch (e2) { recorder = new MediaRecorder(stream); }
        }
        s.recorder = recorder;
        recorder.ondataavailable = function (e) {
          if (!e.data || !e.data.size || s.finished) return;
          var seq = s.chunks.length;
          s.chunks.push(e.data);
          var meta = {
            id: s.id, name: defaultName(s.createdAt || Date.now()), createdAt: s.createdAt || Date.now(),
            duration: elapsed(s), type: recorder.mimeType || e.data.type || type || '', complete: false
          };
          // 비정상 종료에 대비해 받은 조각만 순서대로 보관한다.
          s.writes = s.writes.catch(function () {}).then(function () {
            return transaction(allStores, 'readwrite', function (tx) {
              tx.objectStore('chunks').put({ recId: s.id, seq: seq, blob: e.data });
              tx.objectStore('recordings').put(meta);
            });
          });
          s.writes.catch(function () {
            if (session === s) setMessage('저장 공간이 부족할 수 있어요. 녹음을 멈춰 주세요.', true);
          });
        };
        recorder.onstop = function () { finish(s); };
        recorder.onerror = function () { stop(true); };
        s.createdAt = Date.now();
        recorder.start(10000);
        s.startedAt = Date.now();
        s.createdAt = s.startedAt;
        s.type = recorder.mimeType || type;
        s.phase = 'recording';
        document.dispatchEvent(new CustomEvent('logoson:recording-start'));
        stream.getAudioTracks().forEach(function (track) {
          track.addEventListener('ended', function () {
            if (session === s && s.phase === 'recording') stop(true);
          });
        });
        $('rec-time').textContent = '00:00';
        $('rec-wake').textContent = '';
        $('rec-notice').hidden = true;
        setMessage('');
        controls();
        acquireWake();
        scheduleTick(s);
        scheduleDim();
      } catch (e) {
        s.finished = true;
        releaseStream(stream);
        session = null;
        setMessage('녹음을 시작하지 못했어요. 다시 시도하거나 Safari를 업데이트해 주세요.', true);
        controls();
      }
    }).catch(function (e) {
      if (session !== s) return;
      session = null;
      permissionError(e);
      controls();
    });
  }
  function scheduleTick(s) {
    var delay = 1000 - (elapsed(s) % 1000);
    s.tick = setTimeout(function () {
      s.tick = null;
      if (session !== s || s.phase !== 'recording') return;
      updateTime();
      scheduleTick(s);
    }, delay);
  }
  function permissionError(e) {
    var name = e && e.name;
    if (name === 'NotAllowedError' || name === 'PermissionDeniedError' || name === 'SecurityError') {
      setMessage('마이크 사용이 허용되지 않았어요. 아이폰 설정이나 Safari에서 마이크를 허용한 뒤 다시 시도해 주세요.', true);
    } else if (name === 'NotFoundError' || name === 'DevicesNotFoundError') {
      setMessage('사용할 수 있는 마이크를 찾지 못했어요. 마이크 연결을 확인해 주세요.', true);
    } else if (name === 'NotReadableError' || name === 'TrackStartError' || name === 'AbortError') {
      setMessage('마이크를 사용할 수 없어요. 다른 앱에서 마이크를 쓰고 있다면 닫고 다시 시도해 주세요.', true);
    } else {
      setMessage('녹음을 시작하지 못했어요. 잠시 후 다시 시도해 주세요.', true);
    }
  }

  function stop(interrupted) {
    var s = session;
    if (!s) return;
    if (s.phase === 'requesting') {
      session = null;
      releaseStream(s.stream);
      setMessage('녹음 시작을 취소했어요.');
      controls();
      return;
    }
    if (s.phase !== 'recording') {
      if (interrupted && (s.phase === 'stopping')) s.interrupted = true;
      return;
    }
    s.phase = 'stopping';
    s.endedAt = Date.now();
    s.interrupted = !!interrupted;
    if (s.tick) clearTimeout(s.tick);
    s.tick = null;
    updateTime();
    leaveDim();
    clearDimTimer();
    releaseWake();
    $('rec-banner').hidden = true;
    setMessage('녹음을 저장하고 있어요…');
    try {
      if (s.recorder.state !== 'inactive') s.recorder.stop();
      else finish(s);
    } catch (e) {
      finish(s);
    }
    // 마지막 조각은 stop 이벤트 전에 전달된다.
    if (s.phase === 'stopping') controls();
  }

  function finish(s) {
    if (s.finished) return;
    s.finished = true;
    s.phase = 'saving';
    releaseStream(s.stream);
    var size = s.chunks.reduce(function (n, c) { return n + c.size; }, 0);
    if (!size) {
      s.writes.catch(function () {}).then(function () {
        return transaction(allStores, 'readwrite', function (tx) {
          tx.objectStore('recordings').delete(s.id);
          removeChunks(tx, s.id);
        });
      }).catch(function () {}).then(function () {
        if (session === s) session = null;
        setMessage('저장된 소리가 없어요. 다시 녹음해 주세요.', true);
        controls();
        refresh();
      });
      return;
    }
    var type = (s.recorder && s.recorder.mimeType) || s.chunks[0].type || s.type || 'audio/mp4';
    var rec = {
      id: s.id, name: defaultName(s.createdAt), createdAt: s.createdAt,
      duration: elapsed(s), type: type, blob: new Blob(s.chunks, { type: type }),
      complete: true, interrupted: s.interrupted
    };
    controls();
    s.writes.catch(function () {}).then(function () {
      // 저장 직전에 백그라운드로 전환된 경우에도 최신 상태를 반영한다.
      if (s.interrupted) rec.interrupted = true;
      return putFinal(rec);
    }).then(function () {
      if (session === s) session = null;
      if (rec.interrupted) showInterrupted();
      else setMessage('녹음을 이 기기에 저장했어요.');
      controls();
      return refresh();
    }).catch(function () {
      if (session === s) session = null;
      unsaved.push(rec);
      setMessage('녹음을 저장하지 못했어요. 저장 공간을 확보한 뒤 다시 저장하거나 파일로 저장해 주세요.', true);
      controls();
      refresh();
    });
  }

  function showInterrupted() {
    setMessage(INTERRUPTED);
    $('rec-notice-text').textContent = INTERRUPTED;
    $('rec-notice').hidden = false;
  }

  function openRecorder() {
    if ($('screen-record').hidden) {
      returnContext = {
        tab: currentTabProvider ? currentTabProvider() : 'more',
        y: window.scrollY || 0
      };
    }
    document.dispatchEvent(new CustomEvent('logoson:open-recording'));
    window.scrollTo(0, 0);
    document.querySelector('.topbar').scrollIntoView({ block: 'start' });
    $('rec-back').focus({ preventScroll: true });
    refresh();
  }

  async function recover() {
    var list = await listRecords();
    var recovered = false;
    for (var i = 0; i < list.length; i++) {
      var r = list[i];
      if (r.complete !== false) continue;
      if (session && session.id === r.id) continue;
      if (unsaved.some(function (u) { return u.id === r.id; })) continue;
      var parts = await transaction(['chunks'], 'readonly', function (tx, done) {
        var q = tx.objectStore('chunks').index('recId').getAll(IDBKeyRange.only(r.id));
        q.onsuccess = function () { done(q.result || []); };
      });
      parts.sort(function (a, b) { return a.seq - b.seq; });
      if (session && session.id === r.id) continue;
      if (parts.length) {
        var type = r.type || parts[0].blob.type || 'audio/mp4';
        r.blob = new Blob(parts.map(function (p) { return p.blob; }), { type: type });
        r.type = type;
        r.complete = true;
        r.interrupted = true;
        await putFinal(r);
        recovered = true;
      } else {
        await transaction(allStores, 'readwrite', function (tx) {
          tx.objectStore('recordings').delete(r.id);
          removeChunks(tx, r.id);
        });
      }
    }
    if (recovered) showInterrupted();
  }
  var ready = null;

  function refresh() {
    var seq = ++renderSeq;
    return (ready || Promise.resolve()).catch(function () {}).then(listRecords).then(function (list) {
      if (seq !== renderSeq) return;
      records = list.filter(function (r) {
        return r.complete !== false && !unsaved.some(function (u) { return u.id === r.id; });
      });
      records.sort(function (a, b) { return b.createdAt - a.createdAt; });
      renderList();
    }).catch(function () {
      if (seq !== renderSeq) return;
      renderList();
      setMessage('저장된 녹음을 불러오지 못했어요. Safari의 개인정보 보호 모드에서는 저장이 제한될 수 있어요.', true);
    });
  }

  function updateRecordName(id, name) {
    return transaction(['recordings'], 'readwrite', function (tx) {
      var store = tx.objectStore('recordings');
      var q = store.get(id);
      q.onsuccess = function () {
        if (q.result) { q.result.name = name; store.put(q.result); }
      };
    });
  }

  function removeRecord(rec) {
    if (!window.confirm('“' + rec.name + '” 녹음을 삭제할까요? 삭제한 녹음은 되돌릴 수 없어요.')) return;
    transaction(allStores, 'readwrite', function (tx) {
      tx.objectStore('recordings').delete(rec.id);
      removeChunks(tx, rec.id);
    }).then(function () {
      unsaved = unsaved.filter(function (r) { return r.id !== rec.id; });
      if (playingId === rec.id) clearAudio();
      setMessage('녹음을 삭제했어요.');
      return refresh();
    }).catch(function () { setMessage('녹음을 삭제하지 못했어요. 다시 시도해 주세요.', true); });
  }

  function clearAudio() {
    audio.pause();
    audio.removeAttribute('src');
    audio.load();
    audio.hidden = true;
    if (audioUrl) URL.revokeObjectURL(audioUrl);
    audioUrl = null;
    playingId = null;
    var empty = document.querySelector('#rec-player-home');
    if (empty) empty.appendChild(audio);
  }

  function play(rec, li) {
    if (session) { setMessage('녹음을 멈춘 뒤 재생해 주세요.'); return; }
    if (playingId === rec.id && !audio.paused) { audio.pause(); return; }
    document.dispatchEvent(new CustomEvent('logoson:recording-playback'));
    if (playingId !== rec.id) {
      clearAudio();
      audioUrl = URL.createObjectURL(rec.blob);
      audio.src = audioUrl;
      playingId = rec.id;
    }
    li.appendChild(audio);
    audio.hidden = false;
    var p = audio.play();
    if (p && p.catch) p.catch(function () { setMessage('녹음을 재생하지 못했어요. 다시 재생을 눌러 주세요.', true); });
    syncPlayButtons();
  }

  function fileName(rec) {
    var name = String(rec.name || '녹음').replace(/[\\/:*?"<>|\u0000-\u001f]/g, '_').trim() || '녹음';
    return name + '.' + extension(rec.type);
  }
  function download(rec) {
    try {
      var url = URL.createObjectURL(rec.blob);
      var a = document.createElement('a');
      a.href = url;
      a.download = fileName(rec);
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(function () { URL.revokeObjectURL(url); }, 60000);
      setMessage('녹음 파일 다운로드를 시작했어요.');
    } catch (e) {
      setMessage('파일을 저장하지 못했어요. 다시 시도해 주세요.', true);
    }
  }
  function share(rec) {
    var file = null;
    try {
      if (navigator.share && navigator.canShare && window.File) {
        var shareType = baseType(rec.type) || 'audio/mp4';
        file = new File([rec.blob], fileName(rec), { type: shareType });
        if (!navigator.canShare({ files: [file] })) file = null;
      }
    } catch (e) { file = null; }
    if (!file) { download(rec); return; }
    var result;
    try { result = navigator.share({ files: [file], title: rec.name }); }
    catch (e) { download(rec); return; }
    Promise.resolve(result).catch(function (e) {
      if (e && e.name === 'AbortError') return;
      download(rec);
    });
  }

  function renameForm(rec, li) {
    var existing = li.querySelector('.rec-rename');
    if (existing) { existing.querySelector('input').focus(); return; }
    var form = node('form', 'rec-rename');
    var label = node('label', 'sr-only', '녹음 이름');
    var input = node('input', 'input');
    input.id = 'rename-' + rec.id;
    label.htmlFor = input.id;
    input.type = 'text';
    input.maxLength = 80;
    input.value = rec.name;
    input.required = true;
    var saveBtn = button('check', '저장', function () {});
    saveBtn.type = 'submit';
    saveBtn.classList.add('primary');
    var cancel = button('close', '취소', function () { form.remove(); });
    form.appendChild(label);
    form.appendChild(input);
    form.appendChild(saveBtn);
    form.appendChild(cancel);
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var name = input.value.trim();
      if (!name) { setMessage('녹음 이름을 입력해 주세요.', true); input.focus(); return; }
      saveBtn.disabled = true;
      var op;
      if (unsaved.indexOf(rec) >= 0) { rec.name = name; op = Promise.resolve(); }
      else op = updateRecordName(rec.id, name);
      op.then(function () {
        setMessage('녹음 이름을 바꿨어요.');
        return refresh();
      }).catch(function () {
        saveBtn.disabled = false;
        setMessage('이름을 바꾸지 못했어요. 다시 시도해 주세요.', true);
      });
    });
    li.appendChild(form);
    input.focus();
    input.select();
  }

  function renderList() {
    var list = $('rec-list');
    // 재생 중인 오디오 요소는 유지한다.
    $('rec-player-home').appendChild(audio);
    list.textContent = '';
    var all = unsaved.map(function (r) { return { rec: r, unsaved: true }; })
      .concat(records.map(function (r) { return { rec: r, unsaved: false }; }));
    if (!all.length) {
      list.appendChild(node('p', 'muted', '아직 저장된 녹음이 없어요.'));
      return;
    }
    all.forEach(function (entry) {
      var rec = entry.rec;
      var li = node('li', 'rec-item');
      li.setAttribute('data-rec-id', rec.id);
      li.appendChild(node('p', 'rec-name', rec.name));
      var d = new Date(rec.createdAt);
      var date = d.getFullYear() + '.' + (d.getMonth() + 1) + '.' + d.getDate();
      li.appendChild(node('p', 'muted small', date + ' · ' + timeText(rec.duration) + (entry.unsaved ? ' · 저장되지 않음' : '')));
      var actions = node('div', 'rec-actions');
      var p = button('play', '재생', function () { play(rec, li); }, '', rec.name + ' 재생');
      p.setAttribute('data-rec-play', rec.id);
      actions.appendChild(p);
      actions.appendChild(button('edit', '이름 변경', function () { renameForm(rec, li); }, '', rec.name + ' 이름 변경'));
      actions.appendChild(button('share', '공유', function () { share(rec); }, '', rec.name + ' 공유'));
      actions.appendChild(button('trash', '삭제', function () { removeRecord(rec); }, 'rec-delete', rec.name + ' 삭제'));
      if (entry.unsaved) {
        actions.appendChild(button('save', '다시 저장', function () {
          putFinal(rec).then(function () {
            unsaved = unsaved.filter(function (r) { return r !== rec; });
            if (rec.interrupted) showInterrupted(); else setMessage('녹음을 이 기기에 저장했어요.');
            return refresh();
          }).catch(function () { setMessage('아직 저장하지 못했어요. 파일로 따로 저장해 주세요.', true); });
        }, 'primary'));
        actions.appendChild(button('save', '파일 저장', function () { download(rec); }));
      }
      li.appendChild(actions);
      list.appendChild(li);
      if (playingId === rec.id) li.appendChild(audio);
    });
    syncPlayButtons();
  }

  Array.prototype.forEach.call(document.querySelectorAll('[data-rec-icon]'), function (b) {
    var name = b.getAttribute('data-rec-icon');
    var text = b.textContent.trim();
    setButton(b, name, text);
  });
  Array.prototype.forEach.call(document.querySelectorAll('[data-open-record]'), function (b) {
    b.addEventListener('click', openRecorder);
  });
  $('rec-start').addEventListener('click', function () {
    if (session) return;
    if (!introSeen()) {
      $('rec-intro').hidden = false;
      $('rec-start').hidden = true;
      $('rec-intro-ok').focus({ preventScroll: true });
      return;
    }
    begin();
  });
  $('rec-intro-ok').addEventListener('click', function () {
    introSeenMemory = true;
    try { localStorage.setItem(INTRO_KEY, 'true'); } catch (e) { /* 이번 화면에서만 기억 */ }
    $('rec-intro').hidden = true;
    begin();
  });
  $('rec-intro-cancel').addEventListener('click', function () {
    $('rec-intro').hidden = true;
    controls();
    $('rec-start').focus({ preventScroll: true });
  });
  $('rec-stop').addEventListener('click', function () { stop(false); });
  $('rec-cancel').addEventListener('click', function () { stop(false); });
  $('rec-dim-stop').addEventListener('click', function (e) {
    e.stopPropagation();
    stop(false);
  });
  $('rec-dim').addEventListener('click', function () { leaveDim(); });
  $('rec-dim').addEventListener('keydown', function (e) {
    if (e.target === $('rec-dim') && (e.key === 'Enter' || e.key === ' ' || e.key === 'Escape')) {
      e.preventDefault();
      leaveDim();
    }
  });
  $('rec-notice-open').addEventListener('click', function () {
    $('rec-notice').hidden = true;
    openRecorder();
  });
  $('rec-notice-close').addEventListener('click', function () { $('rec-notice').hidden = true; });
  $('rec-back').addEventListener('click', function () {
    document.dispatchEvent(new CustomEvent('logoson:close-recording', { detail: returnContext || { tab: 'more', y: 0 } }));
  });

  audio.addEventListener('play', syncPlayButtons);
  audio.addEventListener('pause', syncPlayButtons);
  audio.addEventListener('ended', syncPlayButtons);
  document.addEventListener('logoson:video-play', function () { if (!audio.paused) audio.pause(); });

  function background() {
    if (session && (session.phase === 'recording' || session.phase === 'requesting')) stop(true);
  }
  document.addEventListener('visibilitychange', function () {
    if (document.hidden) {
      background();
      if (!audio.paused) audio.pause();
    } else if (session && session.phase === 'recording') {
      acquireWake();
    }
  });
  window.addEventListener('pagehide', background);

  window.LogosRecorder = {
    isActive: function () {
      return !!session && (session.phase === 'recording' || session.phase === 'stopping' || session.phase === 'saving');
    },
    isRecording: function () { return !!session && session.phase === 'recording'; },
    setTabProvider: function (fn) { currentTabProvider = fn; }
  };

  if (!supported()) setMessage('이 브라우저에서는 녹음할 수 없어요. 아이폰의 Safari를 최신 버전으로 업데이트한 뒤 다시 열어 주세요.', true);
  controls();
  // 녹음 화면을 처음 열 때만 저장소를 읽는다.
  window.LogosRecorder.initRecovery = function () {
    if (!ready) {
      ready = window.indexedDB ? recover() : Promise.resolve();
      ready.then(refresh).catch(function () {});
    }
    return ready;
  };
  // 이전 녹음이 비정상 종료됐는지 확인할 수 있게 표시를 남긴다.
  if (window.indexedDB && typeof indexedDB.databases === 'function') {
    indexedDB.databases().then(function (dbs) {
      if (dbs.some(function (d) { return d.name === 'logoson-pwa-recordings'; })) window.LogosRecorder.initRecovery();
    }).catch(function () {});
  } else {
    var hadRecording = false;
    try { hadRecording = localStorage.getItem(INTRO_KEY) === 'true'; } catch (e) {}
    if (hadRecording) window.LogosRecorder.initRecovery();
  }
  document.addEventListener('logoson:open-recording', function () { window.LogosRecorder.initRecovery(); });
})();
