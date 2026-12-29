# Google 드라이브 동기화 · Cloudflare Worker · Play Store 연동 설정 안내

이 문서는 LogosON `5.26.215`에 구현된 외부 연동 뼈대를 실제 운영 계정과 연결하는 절차입니다. 비밀 키, 토큰, OAuth 클라이언트 ID는 저장소에 커밋하지 않습니다.

## 1. Google 드라이브 동기화 (`appDataFolder`) 활성화

앱 쪽 백업·복원·병합·비밀정보 제거 클라이언트(`drive_backup_sync_214.dart`)와 네이티브 채널(`DriveOAuthBridge214.kt`)은 준비되어 있습니다.

1. Google Cloud Console에서 프로젝트를 생성하고 **Google Drive API**를 활성화합니다.
2. OAuth 동의 화면에 범위 `https://www.googleapis.com/auth/drive.appdata`를 등록합니다.
3. Android OAuth 2.0 클라이언트 ID를 생성합니다.
   - `direct` 배포본: 패키지 `yonsei_church.yonsei.tv.mod` + 릴리스 키 SHA-1 지문
   - `playstore` 배포본: 패키지 `app.logoson.player` + Play App Signing SHA-1 지문
4. `logosbox_app/android/app/src/main/res/values/drive_oauth.xml`(git 추적 제외 권장)에 아래 리소스를 넣고, `DriveOAuthBridge214.kt`의 `getAccessToken`에 Google Sign-In / Credential Manager 토큰 발급 코드를 연결합니다.

```xml
<resources>
    <string name="logoson_drive_oauth_client_id">발급된_클라이언트_ID</string>
</resources>
```

설정 전에는 앱 설정의 **Google 드라이브 동기화** 화면이 `Play Console / Google Cloud OAuth 설정 후 활성화됩니다` 문구와 함께 버튼을 비활성으로 표시합니다.

## 2. Cloudflare Worker 배포 및 앱 연결

`cloudflare-worker/` 아래에 오류 제보 중계, 익명 카운터, 주간 대시보드, 긴급 공지 Worker가 준비되어 있습니다.

```bash
cd cloudflare-worker
npx wrangler kv namespace create STATS_KV
npx wrangler kv namespace create NOTICE_KV
# cloudflare-worker/wrangler.toml의 KV id 채우기
npx wrangler secret put GITHUB_TOKEN
npx wrangler secret put DASHBOARD_TOKEN
npx wrangler deploy
```

배포 후 앱 빌드 시 아래 옵션을 전달합니다.

```bash
flutter build apk --release --dart-define=WORKER_BASE_URL=https://<배포된-worker-주소>
```

기본 빌드(`WORKER_BASE_URL` 미지정)는 GitHub Pages(`docs/notice.json`)와 로컬 기능만 사용합니다.

## 3. 직접 설치용 인앱 업데이트 (`docs/update.json`) 갱신

`docs/update.json`은 Google Drive에 실제 업로드 및 SHA-256 검증이 끝난 APK(`5.26.213`) 정보를 가리킵니다. 새 버전을 올릴 때는 CI 산출물 `logoson-signed-arm64`의 `app-release.apk`를 Google Drive에 업로드한 뒤, 파일 ID와 SHA-256 해시를 계산해 `docs/update.json`의 `versionName`, `versionCode`, `driveFileId`, `downloadUrl`, `sha256`, `notes`, `changelog`를 함께 갱신합니다.
