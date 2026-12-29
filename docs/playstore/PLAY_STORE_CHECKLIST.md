# LogosON Play Store 출시 체크리스트 (5.26.214)

대상 패키지: `app.logoson.player` (playstore flavor)
상태: 준비 문서입니다. Play Console에 업로드하거나 심사를 제출하지 않았습니다.

## 1. 빌드 · 서명

- [ ] 서명 AAB: CI 산출물 `logoson-playstore-signed-aab` (`flutter build appbundle --release --flavor playstore`)
- [ ] 패키지 이름 `app.logoson.player` 확인
- [ ] playstore flavor `targetSdk = 36` 확인 (direct는 35 유지)
- [ ] Play App Signing 사용, 업로드 키는 업로드 전용
- [ ] `REQUEST_INSTALL_PACKAGES` 권한: playstore AAB **0건** (이 권한은 direct flavor 전용)
  - 확인: `apkanalyzer manifest permissions app-playstore-release.aab` 또는 병합 매니페스트 검사

## 2. 스토어 등록 정보

- [ ] 앱 이름: `LogosON`
- [ ] 짧은 설명 · 자세한 설명 · 출시 노트: `docs/playstore/store-listing-ko.md`
- [ ] 앱 아이콘 512×512 PNG: `/workspace/logosbox-ux/play-store/play_store_icon_512.png` (준비 완료, 512×512 확인)
- [ ] 그래픽 이미지 1024×500 PNG: `/workspace/logosbox-ux/play-store/feature_graphic_1024x500.png` (준비 완료, 1024×500 확인)
- [ ] 휴대전화 스크린샷 최소 2장 (권장 4~6장, 9:16): playstore flavor 실기기/에뮬레이터 캡처 필요
- [ ] 개인 이메일 주소가 설명·스크린샷에 없는지 확인
- [ ] 교회 공식 명칭·공식 로고를 앱 이름, 아이콘, 설명에서 공식 앱처럼 쓰지 않았는지 확인

## 3. 개인정보처리방침

- [ ] URL: https://skypsj032-code.github.io/LogosON/privacy-policy.html (접속 확인)

## 4. 데이터 보안(Data safety) 설문 답변표

| 질문 | 답변 | 근거 |
| --- | --- | --- |
| 앱이 필수 사용자 데이터를 수집하거나 공유하나요? | 아니요 (개발자 서버로 개인 식별 데이터 수집 안 함) | 계정·로그인 없음, 광고 SDK·분석 SDK 없음 |
| 수집: 이름, 이메일, 전화번호, 주소 | 수집 안 함 | 앱이 입력받지 않음 |
| 수집: 위치, 연락처, 사진·동영상, 마이크 녹음 | 수집 안 함 | 해당 권한 없음. 녹화·녹음은 재생 중인 스트림 소리를 기기 안에 저장 |
| 수집: 금융 정보, 건강 정보, 메시지 | 수집 안 함 | 해당 기능 없음 |
| 익명 사용 통계 · 검색 순위 | 기본 빌드(`WORKER_BASE_URL` 미설정)에서는 Worker 통계 이벤트 미전송. 선택 사항(설정 `익명 사용 통계 · 검색 순위 참여`에서 끌 수 있음). 켜져 있을 때 익명 설치 식별자(7일마다 변경), 앱 버전, 날짜, 공개 영상 제목과 맞는 검색어만 전송 | 개인 식별 정보 없음, 광고 ID·계정 없음 |
| 음성 받아쓰기 API 키 | 수집 안 함 · 기기 암호화 전용 | 사용자가 직접 넣은 키는 Android Keystore(AES-256-GCM)로 기기 안에만 암호화 저장, 개발자 서버로 전송 안 함. 받아쓰기 실행 시에만 사용자가 고른 STT 제공자로 전송 |
| Google 드라이브 백업 (5.26.214) | 수집 안 함 | 사용자 본인 Google 드라이브의 앱 전용 공간(appDataFolder)에만 저장, 개발자 서버로 전송 안 함. API 키·이메일 제외. OAuth 설정 전에는 비활성 |
| 전송 중 암호화 | 예 (HTTPS) | |
| 데이터 삭제 요청 방법 | 앱 삭제 시 기기 데이터 삭제. 계정 데이터 없음 | |
| 광고 ID 사용 | 아니요 | |

> 익명 통계를 "수집"으로 볼지는 Play Console 설문 기준에 맞춰 제출 직전에 다시 확인합니다. 기존 메모 `docs/play-console-submission.md`는 통계를 "수집함(선택)"으로 적고 있어, 두 문서 중 하나로 맞춰야 합니다.

> 정합성 메모: 기본 빌드(`WORKER_BASE_URL` 미설정)는 수집 데이터 0건이며, 추후 Cloudflare 익명 카운터를 활성화할 경우 `docs/play-console-submission.md`와 맞춰 선택 수집 항목을 함께 갱신합니다.

## 5. 콘텐츠 등급 · 앱 액세스

- [ ] 콘텐츠 등급 설문: 유틸리티/생산성 또는 해당 카테고리 선택, 폭력·성적 콘텐츠·도박·사용자 간 소통 없음 → 전체이용가 예상
- [ ] 앱 액세스: 로그인 없이 모든 기능 사용 가능 → "모든 기능을 제한 없이 이용 가능"
- [ ] 타겟층: 만 13세 이상 권장 (아동 대상 아님)
- [ ] 광고 포함 여부: 광고 없음
- [ ] 포그라운드 서비스 선언(mediaPlayback, mediaProcessing, dataSync) 설명 영상 준비

## 6. 출시 전 실기기 확인

- [ ] playstore flavor 설치 후 홈 · 라이브 · 보관함 · 더보기 탭 동작
- [ ] 설교 재생, 듣기 모드, 백그라운드 재생, 작은 화면(PiP)
- [ ] 녹화·녹음 시작/중지와 보관함 표시
- [ ] 설정·재생목록·북마크 백업 파일 저장/복원
- [ ] Google 드라이브 동기화: OAuth 설정 전에는 안내 문구만 보이고 버튼이 비활성인지
- [ ] Android 16(API 36) 기기에서 상태 표시줄·내비게이션 바와 화면 겹침 여부
- [ ] 홈 화면 위젯 2종, 예배 10분 전 알림

실기기 확인은 아직 하지 않았습니다.
