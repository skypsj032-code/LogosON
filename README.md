# LogosON (로고스온)

**LogosON(로고스온)** 은 예전 이름 **LogosBox / 로고스박스** 로 개발하던 연세중앙교회 TV 기반 설교·예배 앱입니다.
저장소 주소는 [`https://github.com/skypsj032-code/LogosON`](https://github.com/skypsj032-code/LogosON) 입니다(예전 저장소 이름: `codex-automation-workspace`).

- **활성 개발 브랜치**: [`logosbox/android`](https://github.com/skypsj032-code/LogosON/tree/logosbox/android) (GitHub 기본 브랜치)
- **최신 버전**: **5.26.228 (11085)** — Flutter 통합 Android 앱 기준 (Wear OS **5.26.27**)
- **버전 파일**: `logosbox_app/pubspec.yaml` 과 `church-tv-mod/logosbox_version.properties` (두 파일을 같은 버전으로 맞춤)

```sh
git clone -b logosbox/android https://github.com/skypsj032-code/LogosON.git
```

이어서 작업하기 전에 루트의 [AGENTS.md](AGENTS.md)를 읽습니다.

## 프로젝트 구조

| 경로 | 역할 |
|---|---|
| `logosbox_app/` | Flutter 통합 Android 앱 (현재 메인 앱, 5.26.175부터) |
| `church-tv-mod/` | 공유 Android 네이티브 코드·리소스 및 Wear OS(`wear/`) 모듈. 예전 Java 앱 소스 포함 |
| `ios/` | iOS 초안(SwiftUI). macOS/Xcode 빌드가 필요하며 현재 보류 중 |
| `docs/` | 인앱 업데이트 메타데이터(`update.json`) 및 iPhone용 무료 웹앱(`pwa/`) |
| `search-trends/` | 검색 순위 Cloudflare Worker |
| `.github/workflows/` | CI·QA 워크플로 (`logoson-android.yml`이 메인) |

## 주요 기능

- **홈 · 설교 검색 · 다시보기**: 실시간 방송 확인, 설교 다시보기(주제/연도/시리즈 필터), 띄어쓰기 무관 통합 검색, 최근·인기 검색어
- **라이브**: 라이브 미리보기(기본 음소거, 소리 켜기/끄기 토글), 시간 제한 없는 수동 녹화·녹음, 예약 녹화·녹음
- **보관함**: 저장 파일 검색·정렬, 이름 변경, 북마크·메모, 이어보기, 재생목록, JSON 백업·복원, 다운로드
- **플레이어 UX**: 배속 선택, 더블탭 ±10초 이동, 길게 누르기 임시 2배속, 취침 타이머(「이번 설교 끝나면 종료」 포함), 화질 선택, 관련 영상 자동재생
- **폴더블 커버 화면** 지원
- **Wear OS 연동**: 워치에서 녹음 시작·종료 및 재생 조작
- **업데이트**: 더보기 → 앱 정보의 '업데이트 확인'과 앱 시작 시 새 버전 안내(직접 설치 `direct` flavor 전용, `playstore` flavor는 제외). `docs/update.json`의 `downloadUrl`이 GitHub Releases의 `LogosON-<버전>.apk`를 가리킴

## 검증 · CI

GitHub Actions [`LogosOn Android checks`](https://github.com/skypsj032-code/LogosON/actions/workflows/logoson-android.yml) 워크플로가 `logosbox/android` 푸시 시 정적 분석, Flutter·위젯 회귀 테스트(`logosbox_app/test/home_preview_ux_test.dart` 등), 단일 서명 ARM64(`arm64-v8a` 단독) APK, Play Store AAB, Wear OS APK 빌드·검증을 수행합니다.
CI·로컬 테스트 통과와 별개로 실기기(Galaxy S23+) 검증은 따로 진행합니다.
