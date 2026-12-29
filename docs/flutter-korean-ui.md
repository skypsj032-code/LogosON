# 로고스온 Flutter 한글 화면 검토 기준

홈, 검색, 재생, 보관함과 설정을 수정할 때 실제 앱에서 아래 항목을 확인한다. 기존 메뉴 이름과 이용 기록을 유지한다.

## 읽기와 조작

- 앱에 포함된 Pretendard와 현재 테마 색을 사용한다. 본문은 글자 사이를 억지로 좁히지 않는다. 검색 화면의 기준은 입력 16, 안내 15, 줄 높이 각각 1.4와 1.5다. 시스템 글자 배율을 그대로 반영한다.
- 제목과 설명의 시작점을 맞춘다. 설명은 상황과 다음 행동으로 나누고, 같은 뜻을 반복하지 않는다. 예를 들어 검색 결과가 비었을 때는 “검색 결과가 없어요.”와 “다른 검색어로 찾아보세요.”를 구분한다. 불러오지 못한 경우에는 빈 결과로 안내하지 않는다.
- 버튼은 누른 뒤 일어날 일을 짧게 쓴다. 한 줄에 들어가지 않으면 글씨를 줄이기 전에 버튼을 다음 줄로 옮긴다. 제목과 보조 동작에는 OverflowBar, 입력칸과 검색 버튼에는 LayoutBuilder를 활용할 수 있다. 터치 영역은 가로·세로 48dp 이상을 확보한다.
- 방송 상태, 시간 범위, 날짜와 단위는 의미가 끊기지 않게 배치한다. 꼭 읽어야 하는 문구를 말줄임표로 숨기지 않는다. 긴 검색어와 제목은 자연스럽게 여러 줄을 허용한다. 데이터에 보이지 않는 구분 문자나 임의의 줄바꿈을 삽입하지 않는다.
- 삭제·권한·복원은 실제 영향과 취소 방법을 명시한다. 오류의 원인을 추측하거나 성공을 보장하지 않는다. 아이콘에 화면 읽기 이름을 제공하고 색상 이외의 구분 수단을 둔다.

## 변경 확인

1. 320dp 안팎의 휴대폰과 넓은 화면에서 글씨 100%, 150%, 200%를 비교한다. 밝은 테마와 어두운 테마에서 줄 끝, 잘림, 겹침, 키보드와 하단 제스처 영역을 점검한다.
2. 예시 검색어 “함께 드리는 주일 예배”, 띄어쓰기 없는 긴 제목, “09:00~13:30”을 사용한다. 검색·지우기·다시 시도·뒤로 가기와 화면 읽기 순서를 확인한다. 실사용 기록을 지우지 않는다.
3. logosbox_app에서 `flutter test test/search_and_library_polish_test.dart test/home_live_resilience_test.dart`를 실행한다. 실제 기기 화면의 한글 모양과 음성 안내는 별도 확인한다.
4. 비교 자료에 커밋, 판본, 기기, 배율, 테마와 실행 결과를 남긴다. Play 시험판, 서명된 직접 설치판, 실제 휴대폰의 결과를 섞지 않는다.

## 참고한 자료와 범위

- [oh-my-design의 hangul](https://github.com/kwakseongjae/oh-my-design/tree/53aa61fdb68e97ace831b90ea2911e924968c9df/skills/hangul) · [MIT](https://github.com/kwakseongjae/oh-my-design/blob/53aa61fdb68e97ace831b90ea2911e924968c9df/LICENSE) · [별도 출처 고지](https://github.com/kwakseongjae/oh-my-design/blob/53aa61fdb68e97ace831b90ea2911e924968c9df/skills/hangul/NOTICE.md). 웹용 규칙에서 가독성 원칙만 참고했다. CSS 수치, Node 검사기, 브라우저 자동화와 외부 글꼴은 도입하지 않았다.
- [douinc의 ux-writing-korean](https://github.com/douinc/agent-skills/tree/ca3eac0b11fc20cd2b48581b87e18eb1bbceb030/skills/ux-writing-korean) · [MIT](https://github.com/douinc/agent-skills/blob/ca3eac0b11fc20cd2b48581b87e18eb1bbceb030/LICENSE). 별도 실행 파일이 없는 문구 가이드다. 친근하고 간결한 한국어를 사용하되 성경 인용, 고유 명사, 사실과 위험 안내의 의미를 보존한다.
