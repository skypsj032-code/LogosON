/* LogosON 5.26.220 PWA 서비스 워커 — 앱 셸 캐시 + 안전한 업데이트 전환 */
var CACHE = 'logoson-pwa-5.26.223-v9';
var SHELL = [
  './',
  './index.html',
  './styles.css',
  './app.js',
  './guide.js',
  './guide.css',
  '../iphone/',
  './manifest.webmanifest',
  './apple-touch-icon.png',
  './icon-192.png',
  './icon-512.png'
];

self.addEventListener('install', function (event) {
  // 이미 실행 중인 서비스 워커가 있을 때 재생을 끊지 않도록 대기 상태를 유지하고
  // 사용자 승인(SKIP_WAITING 메시지) 후 전환합니다.
  event.waitUntil(
    caches.open(CACHE).then(function (cache) { return cache.addAll(SHELL); })
  );
});

self.addEventListener('message', function (event) {
  if (event.data && event.data.type === 'SKIP_WAITING') {
    self.skipWaiting();
  }
});

self.addEventListener('activate', function (event) {
  event.waitUntil(
    caches.keys().then(function (keys) {
      return Promise.all(keys.filter(function (k) {
        return k.indexOf('logoson-pwa-') === 0 && k !== CACHE;
      }).map(function (k) { return caches.delete(k); }));
    }).then(function () { return self.clients.claim(); })
  );
});

self.addEventListener('fetch', function (event) {
  var req = event.request;
  if (req.method !== 'GET') return;
  var url = new URL(req.url);
  // 교회 API·영상·YouTube 등 외부 요청은 그대로 네트워크로 보낸다.
  if (url.origin !== self.location.origin) return;

  event.respondWith(
    fetch(req).then(function (res) {
      if (res && res.ok && res.type === 'basic') {
        var copy = res.clone();
        caches.open(CACHE).then(function (cache) { cache.put(req, copy); });
      }
      return res;
    }).catch(function () {
      return caches.match(req, { ignoreSearch: true }).then(function (hit) {
        if (hit) return hit;
        if (req.mode === 'navigate') return caches.match('./index.html');
        return new Response('', { status: 504, statusText: 'Offline' });
      });
    })
  );
});
