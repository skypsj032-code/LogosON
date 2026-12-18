# 로고스박스 (LogosBox) 독립 멀티플랫폼 Flutter 앱

원본 스마트TV APK 패치(`church-tv-mod/`) 의존 없이 완전히 독립 실행되는 멀티플랫폼 앱입니다.  
**A안("따뜻한 성소 · 칸 대비 강화")** 디자인 시스템과 `Pretendard` 서체를 Android · iOS · Web · Windows · macOS · Linux 단일 코드베이스로 제공합니다.

## 현재 범위 (1단계)
- **홈 · 라이브 · 보관함 · 더보기** 메인 탭 (폰 `NavigationBar` / 태블릿·데스크톱 `NavigationRail` 반응형 전환)
- **영상 탐색·검색**: 실시간 방송 확인, CTS 기독교TV, 예배 다시보기(주제/연도 필터), 통합 영상 검색(띄어쓰기 무관 검색·최근 검색어·인기 검색어), YBSTV 6대 분류/37개 세부 목록, 다시보기
- **교회 안내**: 교회 주보, 교우소식, 예배안내 시간표, 연세뉴스(행사·간증·설교) + 글자 크기 조절
- **재생**: 통합 플레이어(16:9 / 전체화면 / 10초 이동 / 배속 / 듣기 모드 전환 / 이어보기 자동 저장 / Android PIP 진입 브릿지)

## 2단계 예정
- Android 네이티브 백그라운드 녹화/녹음 및 끊김 복구, 예약 녹화 알람, 오프라인 저장, 파형 구간 편집, Wear OS (`5.26.25`) 연동 브릿지(`com.church.logosbox/native_engine`)

## 검증 및 빌드
```bash
flutter analyze
flutter test
flutter build apk --release
flutter build web --release
```
