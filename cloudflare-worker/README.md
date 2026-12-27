# LogosON Cloudflare Worker (5.26.214)

흔들기/오류 제보 중계, 익명 통계, 주간 대시보드, 긴급 원격 공지를 위한 Worker입니다. 외부 npm 의존성이 없습니다.

> 아직 배포하지 않았습니다. Cloudflare 계정 연결과 KV·비밀값 설정이 끝난 뒤 배포합니다.

## 엔드포인트

| 메서드 | 경로 | 설명 |
| --- | --- | --- |
| POST | `/api/bug-report` | 앱 오류 제보 수신 → 이메일·API 키·토큰 재마스킹 → `skypsj032-code/logoson-bug-reports`에 Issue 생성. 입력 검증, 32KB 제한, 클라이언트별 10분 5회 제한 |
| POST | `/api/stats/event` | `{ "event": "app_open" \| "feature_use", "version": "5.26.214", "feature": "drive_backup" }` 익명 카운터. IP·이메일·기기 ID는 저장하지 않음 |
| GET | `/api/stats/weekly` | 주간 익명 통계 JSON (`DASHBOARD_TOKEN` 필요, `?week=2026-W52` 선택) |
| GET | `/dashboard` | 읽기 전용 HTML 대시보드 (`DASHBOARD_TOKEN` 필요) |
| GET | `/api/notice` | 긴급 공지 JSON. `NOTICE_KV`의 `notice` 키, 없으면 빈 공지 |
| GET | `/health` | 상태 확인 |

대시보드 토큰은 `Authorization: Bearer <token>`, `X-Dashboard-Token` 헤더 또는 `?token=` 쿼리로 전달합니다.

## 설정

```bash
npx wrangler kv namespace create STATS_KV
npx wrangler kv namespace create NOTICE_KV
# wrangler.toml의 id를 채운 뒤
npx wrangler secret put GITHUB_TOKEN
npx wrangler secret put DASHBOARD_TOKEN
npx wrangler deploy
```

`GITHUB_TOKEN`은 제보 저장소의 Issues 쓰기 권한만 가진 fine-grained 토큰을 권장합니다. 비밀값은 저장소에 커밋하지 않습니다.

공지 예시 (`NOTICE_KV` 키 `notice`):

```json
{ "id": "2026-12-27", "active": true, "text": "오늘 예배 안내", "url": "" }
```

## 앱 연결

앱은 빌드 시 `--dart-define=WORKER_BASE_URL=https://<worker 주소>`를 줄 때만 Worker를 사용합니다. 기본값은 비어 있어 기존 로컬/GitHub Pages 동작을 그대로 유지합니다.

## 테스트

```bash
node --test test/worker.test.mjs
```
