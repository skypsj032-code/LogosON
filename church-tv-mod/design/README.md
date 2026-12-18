# LogosBox Design System (`church-tv-mod/design/`)

로고스박스 Android 앱의 색상·모서리·여백·위젯/스플래시 XML 테마를 **단일 진실 원천(`tokens.json`)**에서 관리합니다.  
디자인을 수정할 때 여러 Java/XML 파일을 일일이 찾지 않고 아래 순서로 한 번에 반영·검증할 수 있습니다.

## 1. 파일 구성
- `tokens.json`: 라이트/다크 색상 토큰 + 카드/버튼/입력창 반경·여백 규격 (현재 **A안 따뜻한 성소 · 칸 대비 강화**)
- `design_sync.py`:
  - `ThemePalette.java` 자동 생성
  - `android-res/` 아래 테마·대화상자·스플래시·홈 위젯 XML 9개 동기화
  - WCAG AA 가독성 + 칸/카드 대비 자동 검증 및 레거시 색/모서리 잔재 감사(`--check`)
  - 즉시 브라우저에서 확인 가능한 인터랙티브 HTML 미리보기 생성(`--preview`)

## 2. 사용법
```bash
# 1) tokens.json 수정 후 Java/XML 일괄 동기화 + 감사 실행
python3 church-tv-mod/design/design_sync.py

# 2) 파일 수정 없이 대비/레거시 코드만 감사
python3 church-tv-mod/design/design_sync.py --check

# 3) 현재 tokens.json 기준 HTML 프리뷰 생성
python3 church-tv-mod/design/design_sync.py --preview /tmp/logosbox_preview.html

# 4) 컴파일 및 테스트 검증
bash church-tv-mod/qa_jvm_smoke.sh
bash church-tv-mod/qa_javac_all_sources.sh
```

## 3. UI 컴포넌트 작성 규칙 (`AppleStyle`)
새 화면이나 카드를 만들 때 하드코딩 숫자/색 대신 `AppleStyle` 헬퍼를 사용합니다.
- 카드 컨테이너: `AppleStyle.card(context)` 또는 `AppleStyle.cardBackground(context)` (`18dp` + `CARD_BORDER` 1dp 테두리 + 라이트 미세 그림자)
- 카드 내부 보조 칸: `AppleStyle.subCardBackground(context, AppleStyle.SUB_CARD)` (`SURFACE_MUTED` + `SEPARATOR` 테두리)
- 칸 구분선: `AppleStyle.addDivider(parent, startMarginDp)` (`1dp` `SEPARATOR`)
- 섹션 제목: `AppleStyle.sectionLabel(context, "제목")`
- 전체 폭 버튼: `AppleStyle.fullWidth(context, topDp, bottomDp)`
