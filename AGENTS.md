# 로고스박스 — 다음 세션이 읽을 것

제품은 로고스박스다. 이 저장소 이름은 바꾸지 않는다. 폰 수정은 **`logosbox/android`에서만** 한다. `main`에서 시작하지 않는다.

## 지금 상태

- 브랜치: `logosbox/android`
- 최신 수정: `logosbox/android` **5.26.215 (11072)**, Wear OS **5.26.26** (`logosbox_app/pubspec.yaml`과 `church-tv-mod/logosbox_version.properties` 동기화). Android 통합판(`logosbox_app/`)에서는 Flutter와 5.26.157 폰 기능이 Java 소스, 리소스, 워치 통신 규격을 공유한다. 원본 TV 앱 없이 실행하므로 TV 전용 재생 엔진은 제외한다.
- 직접 설치 APK ABI 규칙: `playstore`를 제외한 직접 설치(`direct`) 릴리스 빌드는 `packaging.jniLibs.excludes`로 `lib/armeabi-v7a/**`, `lib/x86_64/**`를 제외해 **`arm64-v8a` 단독 APK**로 유지한다.
- 자동 회귀 테스트: `logosbox_app/test/home_preview_ux_test.dart`를 포함한 위젯·단위 테스트와 정적 분석, ARM64 APK, Play Store AAB, Wear OS APK 빌드를 `.github/workflows/logoson-android.yml`에서 검증한다.
- 디자인·토큰: A안(따뜻한 성소 · 칸 대비 강화) 기준. 색/토큰/모서리는 `church-tv-mod/design/tokens.json`을 수정하고 `python3 church-tv-mod/design/design_sync.py`로 `ThemePalette`와 XML을 동기화한다.
- Flutter 한글 화면·문구 기준: `docs/flutter-korean-ui.md`를 따른다(기존 Pretendard·테마·시스템 글자 배율 유지, 자연스러운 한글 줄바꿈·자간·행간과 상황+다음 행동 안내 문구, 48dp 터치 영역).
- 서명 고정 규칙: 앞으로 모든 로고스박스 폰·워치 빌드는 **원래 키 `66280b273e979dda66da5fa96d3d1db9f04fdf075cde35e85ff034a7e1cac1aa` 단일 서명(v1/v2/v3)**으로만 만든다. 12월 9일 시험 키(`10b8a781…`)와 v3 서명 회전(proof-of-rotation/lineage)은 쓰지 않는다.
- 2026-12-13 실기기 검증 (Galaxy S23+ 폰 + 워치 5.26.25):
  - 5.26.109 (서명 회전: v1/v2 `10b8a781…` → v3 `66280b27…`): 워치에 "휴대폰에 로고스박스를 설치하고 연결해 주세요."가 그대로 떠서 워치 연동 복구 **실패**.
  - 5.26.108 (원래 키 `66280b27…` v1/v2/v3 단일 서명): 폰의 기존 시험 키 앱을 완전히 삭제한 뒤 새로 설치하고 워치 5.26.25는 그대로 두니 워치 연동 **성공**.
  - 시험 키 앱이 깔린 폰은 그 앱을 지우고 원래 키 단일 서명 APK를 새로 설치한다. 워치 앱은 지우지 않는다.
- 버전 파일: `church-tv-mod/logosbox_version.properties`
- `versionCode`와 `versionName`은 같이 올린다. 자바에 버전을 하드코딩하지 않는다. `patch.py`가 이 파일을 읽어 매니페스트와 `apktool.yml`에 넣는다.

## 브랜치

폰 수정은 `logosbox/android`만. `main`은 2026-11-11 스냅샷이고 GitHub 기본 화면이다.

남겨 둔 다른 줄: `cursor/ios-logosbox-polish-96eb`, `logosbox/cloud-audio-qa`, `logosbox/windows-playback`. 11월 스냅샷 브랜치(`feature/*`, `fix/*`, `qa/*`, `cursor/phase*`, `docs/logosbox-planning-*`)는 지웠다.

## 어디를 여나

패키지는 `com.church.recordmod`. 소스는 `church-tv-mod/src/com/church/recordmod/`.

| 파일 | 역할 |
|---|---|
| `MobileHomeActivity.java` | 홈 틀, 탭, 화면 전환, 홈 카드 편집 |
| `HomeVideoCards.java` | 영상 카드. 포스터, 다운로드, 이어듣기 |
| `PosterImages.java` | 설교·검색 포스터. 크기와 주소는 여기서만 |
| `SermonBrowser.java` | 예배 목록. 검색, 연도, 필터 |
| `HomeVideoSearch.java` | 영상 검색, 최근 검색, 실시간 순위 |
| `YbsBrowser.java` | YBSTV 분류와 검색 |
| `CategoryBrowser.java` | 찬양·뉴스 등 분류 목록, 다시보기 |
| `LiveScreen.java` | 라이브 대기와 입장 |
| `MobilePlayerActivity.java` | 폰 영상 화면. 인라인 컨트롤 `videoChrome` |
| `PersistentVideoSurface.java` | SurfaceView. 재생은 여기서 끝내지 않음 |
| `PlaybackSessionService.java` | MediaPlayer 소유. 위치·길이의 기준 |
| `FullscreenPlayer.java` | 전체화면만의 시크와 제스처 |
| `PlaybackSizeGesture.java` | 짧은 탭은 `performClick`. 밀면 전체화면 |
| `RecordingService.java` `RecordingLibraryActivity.java` | 녹화·보관함 |
| `RecordedMediaActivity.java` | 저장 영상. 패널 안 시크 하나 |
| `patch.py` | 디코드된 원본 APK의 smali·매니페스트·버전 |
| `build_linux.sh` | apktool → patch → javac → d8 |

`ios/`는 `LogosBox.xcodeproj`. 폰 APK에 넣지 않는다. `search-trends/`는 Worker이고 운영 주소는 그 폴더 README에 있다. `logosbox_app/`은 원본 APK 없이 빌드한다. Android 빌드에는 같은 저장소의 `church-tv-mod/src`, `android-res`, `wear/src/shared/java`를 함께 둔다.

## 플레이어 규칙

2026-12-08에 고친 버그: 시스템 `MediaController`가 영상 밖 두 번째 창이라 시크가 `00:04` / `00:03`으로 갈라졌다.

- `MobilePlayerActivity`와 `RecordedMediaActivity`에 `MediaController`를 다시 달지 않는다.
- 영상 위 컨트롤은 `videoChrome` 하나. 10초, 재생, 시크, 전체화면, 작은 화면. 시간은 `video.getCurrentPosition()` 하나.
- `listenTimeline`은 듣기 모드에서만 보인다.
- 전체화면·작은 화면·라이브에서는 `videoChrome`을 숨긴다. 전체화면 시크는 `FullscreenPlayer`만.
- 라이브는 영상 아래 전체화면·작은 화면 버튼을 쓴다. 듣기 모드는 그 버튼이 "영상으로 돌아가기"다.
- 영상 아래 재생 버튼은 듣기·라이브에서만 보인다.

## 빌드

`church-tv-mod/build_linux.sh`. `work/original.apk`와 `work/apktool.jar`는 스크립트 안의 sha256과 맞아야 한다. `ANDROID_HOME`이 필요하다. 워치 라이브러리는 `church-tv-mod/wear/gradlew`만 쓴다. Gradle은 **8.14.3**이다. 러너의 Gradle 9.6 이상은 Android Gradle Plugin 8.11.1과 맞지 않는다. 원본 APK와 서명 키는 저장소에 없다.

개인 테스트용이다. DRM이나 비공개 인증을 우회하는 변경은 하지 않는다 (`patch.py` 첫머리).

## 고칠 때

한 가지 증상만 고친다. 버전을 올리면 properties의 두 값을 같이 올린다. 커밋은 `logosbox/android`에만 푸시한다. QA 워크플로를 증상과 무관하게 추가하지 않는다.

푸시마다 Actions가 빨간 것은 빌드 실패가 아니다. APK 빌드는 통과하고, 에뮬레이터 검사가 아래 문장을 그대로 찾는다. 화면 문구를 다듬을 때 이 문장을 지우지 않는다.

- 하단 탭: `홈` `라이브` `보관함` `더보기`. 설명은 `더보기 탭`.
- 음성 편집: 버튼 글자 `선택 구간 저장`, `시작 00:00:00.000`, `끝 00:00:00.000`. 저장 후 상태에는 `저장 완료`.
- 저장 영상 재생 설명: `저장 영상 재생 중`, `영상 정상 재생 중`.
- 저장 음성 재생 설명: `녹음 재생 중` 또는 `녹음 재생 완료`.
- 녹화 알림: 끊겼다 이어지면 `일부`. 복구에 실패하면 `녹화가 중단되어 일부만 저장됨`.
