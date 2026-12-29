# LogosON Play Console 제출 메모 (playstore flavor)

- 패키지: `app.logoson.player`
- 기존 직접 설치본 `direct` flavor는 `yonsei_church.yonsei.tv.mod` 그대로 둡니다. 워치 5.26.25 연동은 direct 설치본 기준입니다.
- 이 문서는 제출용 초안입니다. Play Console에 올리거나 게시하지 않았습니다.

## 빌드

```bash
flutter build appbundle --release --flavor playstore
```

산출물: `logosbox_app/build/app/outputs/bundle/playstoreRelease/app-playstore-release.aab`

서명: 업로드 키로 AAB를 서명하고, Play App Signing을 사용합니다. Google이 앱 서명 키를 보관하고, 업로드 키는 업로드에만 씁니다. 기존 직접 설치 APK의 단일 서명 규칙(원래 키, v1/v2/v3, 회전 없음)은 direct flavor에만 해당합니다. Play 배포본은 새 패키지이므로 기존 S23+ 설치본을 덮어쓰지 않습니다.

기존 CI(`flutter build apk --release`, flavor 없음)는 `direct`만 빌드하고 `app-release.apk`를 그대로 만듭니다.

## targetSdk

2026년 8월 31일부터 Google Play 신규 앱과 업데이트는 Android 16(API 36) 이상을 타깃해야 합니다. 연장 기한(2026년 11월 1일)도 지났습니다.

- `direct`: `targetSdk = 35` 유지
- `playstore`: `targetSdk = 36`
- `compileSdk = 36`

API 36에서는 edge-to-edge 옵트아웃이 무시됩니다. Play 빌드는 실기기에서 상태 표시줄·내비게이션 바와 화면이 겹치지 않는지 확인해야 합니다.

## 스토어 등록 정보

앱 이름: `LogosON`

짧은 설명:

```
비공식 편의 앱입니다. 연세중앙교회 공식 앱이 아닙니다.
```

전체 설명 끝에 넣을 문구:

```
본 앱은 개인이 제작한 비공식 편의 앱이며, 연세중앙교회 공식 앱이 아닙니다.
```

개인정보처리방침 URL (GitHub Pages에 `docs/privacy-policy.html`을 올린 뒤 사용):

```
https://skypsj032-code.github.io/LogosON/privacy-policy.html
```

업로드할 그래픽 (UX 원본, 저장소 밖):

- 앱 아이콘 512×512: `/workspace/logosbox-ux/play-store/play_store_icon_512.png`
- 그래픽 이미지 1024×500: `/workspace/logosbox-ux/play-store/feature_graphic_1024x500.png`

런처 아이콘은 `logosbox_app/android/app/src/playstore/res/`에만 넣었습니다. `main/res`의 5.26.117 공식 아이콘은 바꾸지 않았습니다.

## 데이터 보안 양식

- 데이터 수집 여부: 기본 빌드(`WORKER_BASE_URL` 미설정)에서는 Cloudflare Worker 통계 이벤트를 전송하지 않습니다. 아래 선택 항목만 활성화 시 수집할 수 있으며 계정 없음, 광고 없음, 판매 없음.
- 앱 활동 > 앱 상호작용: 선택 사항(설정 「익명 사용 통계 · 검색 순위 참여」에서 끌 수 있음). 목적: 분석. 익명 설치 식별자(7일 회전), 앱 버전, 날짜.
- 앱 활동 > 기타 사용자 제작 콘텐츠 또는 검색 기록: 검색 순위용 검색어. 공개 영상 제목과 일치하는 검색어만 전송. 선택 사항, 같은 설정으로 끌 수 있음. 목적: 앱 기능(검색 순위).
- 사용자 식별자: 익명 설치 UUID. 계정·광고 ID 아님.
- 전송 중 암호화: 예(HTTPS).
- 삭제 요청: 계정 데이터가 없습니다. 앱 삭제로 기기 데이터가 삭제됩니다. 서버의 일일 사용 기록은 90일 후 삭제되고, 검색 투표는 1일 후 삭제됩니다.
- 음성 파일: 사용자가 받아쓰기를 실행하고 API 키를 넣은 경우에만 사용자가 고른 STT 제공자로 전송됩니다. 개발자가 수집하지 않습니다. 키는 기기 Android Keystore에 암호화 저장됩니다.
- 위치, 연락처, 사진, 마이크 녹음: 수집하지 않음. 마이크 권한 없음.

## 포그라운드 서비스 선언

선언된 유형:

- `mediaPlayback`: 라이브·저장 영상/음성 재생을 화면 밖에서도 이어 감 (`LivePlaybackNotice`, `ScheduledAudio`, `BackgroundAudioService`, `PlaybackSessionService`).
- `mediaProcessing`: 사용자가 시작한 녹화·녹음 (`RecordingService`).
- `dataSync`: 사용자가 시작한 라이브 저장·다운로드 (`LiveVideoCaptureService`, `LiveCaptureService`, `OfflineDownloadService`, `NotebookWorkService`).

`microphone` 포그라운드 서비스 유형과 `RECORD_AUDIO` 권한은 없습니다. 녹화·녹음은 재생 중인 스트림을 저장합니다. 마이크 선언은 하지 않습니다.

동영상 데모 체크리스트:

1. 설교 또는 라이브를 재생한 뒤 홈으로 나가도 재생 알림이 유지되는지
2. 사용자가 녹화 또는 녹음을 시작하면 진행 알림이 보이는지
3. 다운로드를 시작하면 진행 알림이 보이는지
4. 알림에서 중지할 수 있는지

## 앱 내 고지

더보기 > 앱 정보에 다음 문구와 개인정보처리방침 링크가 있습니다.

```
본 앱은 개인이 제작한 비공식 편의 앱이며, 연세중앙교회 공식 앱이 아닙니다.
```
