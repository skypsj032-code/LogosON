# 로고스박스 실시간 검색 순위

Cloudflare Workers와 D1 무료 플랜에서 운영한다. `GET /v1/trends`는 최근 24시간 동안 세 기기 이상에서 검색한 공개 영상 제목 관련 검색어를 최대 10개 반환한다. 순위는 검색한 기기 수로 정하며 응답은 1분간 캐시된다.

앱은 검색 순위 집계에 기본으로 참여한다. 사용자가 실제 검색을 실행해 공개 영상 제목과 일치하는 결과를 찾으면, 앱은 해당 제목에서 검색어와 일치하는 부분과 7일마다 바뀌는 임의 식별값을 보낸다. 서버는 교회 공개 영상 목록에서 검색어를 확인한다. 동일 검색어를 반복한 기기는 한 번만 집계하며 한 시간이 지날 때마다 24시간이 지난 기록을 정리한다.

## 로컬 실행

이 폴더에서 다음 명령을 실행한다.

```sh
node --test worker.test.mjs
npx wrangler d1 execute logosbox-search-trends --local --file schema.sql
npx wrangler dev
```

## 운영 주소 및 배포

운영 주소는 https://logosbox-search-trends.search-trends.workers.dev/v1/trends 이다. `wrangler.toml`에는 운영 데이터베이스 연결이 설정돼 있다.

```sh
npx wrangler login --scopes account:read user:read workers:write workers_scripts:write d1:write
npx wrangler deploy
```

새 계정에 별도로 설치할 때는 D1 데이터베이스를 생성하고 `wrangler.toml`의 ID를 교체한 뒤 `npx wrangler d1 execute logosbox-search-trends --remote --file schema.sql`로 스키마를 초기화한다.

APK는 운영 주소를 기본으로 사용한다. 다른 서버를 연결할 때는 APK 패치 시 `LOGOSBOX_TRENDS_URL`에 HTTPS 주소를 지정한다. 빈 값으로 설정하면 순위 화면을 비활성화한다.

## 익명 사용 통계 (5.26.63+)

- `POST /v1/heartbeat` — JSON `{ "client", "version" }` (앱은 QA용으로 `"day"`(KST)도 보냄). 서버는 KST 기준 일자로 `daily_active`에 저장하며 IP는 DB에 넣지 않는다. 성공 시 **204**.
- `GET /v1/admin/stats?period=7|30|90` — DAU/WAU 시계열, 버전별 사용자 수, 검색어 건수(기기 연결 없음). JSON.
- `GET /admin?period=7|30|90` — 위 데이터를 보여 주는 간단한 HTML 대시보드.
- 보존: `daily_active` **90일**, `votes` **24시간**(기존). cron이 매시 정각에 정리한다.

### 관리자 인증

1. **권장:** Cloudflare Zero Trust Access로 Worker 경로 `/admin`, `/v1/admin/*` 보호. 허용 이메일(Google 로그인 계정 1개)은 Access 정책과 Worker 비밀값 `ADMIN_EMAIL`(`npx wrangler secret put ADMIN_EMAIL`)에만 넣고 코드·문서에는 적지 않는다.
2. **대체:** `npx wrangler secret put ADMIN_TOKEN` 로 토큰 설정 후 `Authorization: Bearer <토큰>` (토큰 값은 문서·로그에 출력하지 않음).

원격 D1 마이그레이션(기존 vote 데이터 유지, additive):

```sh
npx wrangler d1 execute logosbox-search-trends --remote --file schema-migration-usage.sql
```
