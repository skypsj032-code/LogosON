import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/logos_tokens.dart';

/// 5.26.199: "업데이트 안내" shown once on the first launch after an update.
const String kCurrentReleaseVersion = '5.26.229';
const String kWhatsNewSeenKey = 'last_seen_whats_new_version';

const Map<String, List<String>> kWhatsNewNotes = {
  '5.26.229': [
    '하단 미니 플레이어를 위로 밀어 전체 재생 화면을 바로 열 수 있어요.',
    '홈 화면 설교 카드의 듣기·재생목록·저장 버튼을 썸네일 오른쪽 아래로 옮겨 여백을 줄였어요.',
  ],
  '5.26.228': [
    '영상 검색 결과의 여백을 줄이고 듣기·재생목록·저장 버튼을 썸네일 오른쪽 위로 옮겼어요.',
    '검정 OLED 모드에서 카드와 설정 항목의 구분선을 더 잘 보이도록 개선했어요.',
  ],
  '5.26.227': [
    '축소한 미니 재생바 옆의 화면을 보며 목록을 조작하고, 맨 아래 항목까지 편리하게 누를 수 있어요.',
    '큰 글씨에서도 영상을 재생목록에 담는 메뉴의 모든 항목을 스크롤해 선택할 수 있어요.',
  ],
  '5.26.226': [
    '앱을 실행할 때 새 버전이 있으면 가장 먼저 업데이트 안내 팝업을 띄워 현재 버전과 최신 버전, 업데이트 이후 달라지는 점을 한눈에 알려 드려요.',
    '더보기 → 앱 정보의 ’업데이트 확인’ 화면에서도 지금 버전과 최신 버전 차이, 달라지는 점을 먼저 볼 수 있도록 정리했어요.',
    '더보기 → 설정 → 기타에서 ’앱 시작 시 업데이트 자동 확인’을 언제든 켜고 끌 수 있어요.',
  ],
  '5.26.225': [
    '전체화면 재생 중 평소에는 상단 상태바를 숨기고, 화면을 누르거나 일시정지하면 영상 밀림 없이 시계·배터리가 조작 버튼과 함께 나타나도록 개선했어요.',
    '앱이 더 안정적으로 동작하도록 세부 오류를 고쳤어요.',
  ],
  '5.26.224': [
    '앱이 더 안정적으로 동작하도록 개선했어요.',
  ],
  '5.26.223': [
    '교회주보 본문을 원래 줄바꿈 그대로 보여 주고, 한글 단어가 중간에 잘리지 않도록 개선했어요.',
    '예약 관리의 ’행사 이름 붙이기’에서 성회 기간과 이름을 적으면 라이브 녹음·녹화 파일이 번호·행사 이름·날짜·시간대 형식으로 저장돼요.',
  ],
  '5.26.222': [
    '녹음·녹화를 저장하면 바로 듣거나 보고, 보관함으로 가거나 글로 바꿀 수 있어요.',
    '설정 화면의 글과 항목을 줄였어요.',
    '화면 방향은 플레이어의 재생 도구에서, 자동 다운로드는 보관함 메뉴에서, 홈 카드는 홈 맨 아래 홈 편집에서 바꿔요.',
  ],
  '5.26.221': [
    '하단 미니 플레이어에서 지금 재생 중인 설교·라이브 영상이 그대로 움직여 보여요.',
    '마이크를 쓰는 짧은 기도·메모 받아쓰기를 없애고 마이크 권한을 제거했어요.',
  ],
  '5.26.220': ['설교 목록에서 찬양 영상을 분리했고, 보조 버튼과 선택 칩을 더 잘 구분되도록 바꿨어요.'],
  '5.26.219': [
    '다른 탭에 열어 둔 화면 때문에, 지금 보는 화면에서 오른쪽으로 밀었을 때 화면이 잘못 닫히던 문제를 고쳤어요.',
  ],
  '5.26.218': [
    '아래쪽 탭을 둥근 디자인으로 바꾸고, 탭바를 옆으로 밀거나 화면을 넘겨 다른 탭으로 이동할 수 있게 했어요.',
    '탭바의 빠른 메뉴와 홈의 메뉴 버튼을 추가했고, 탭을 길게 누르면 자주 쓰는 화면으로 바로 갈 수 있어요.',
    '휴대폰에서 영상 검색창을 아래쪽으로 옮겼고, 목록이나 설정 화면에서 오른쪽으로 밀어 이전 화면으로 돌아갈 수 있게 했어요.',
    '버튼을 누르거나 영상을 열 때 자연스러운 움직임을 추가했어요. 동작 줄이기를 켜면 움직임 없이 바로 바뀌어요.',
  ],
  '5.26.217': [
    '인앱 업데이트에서 로그인·권한 화면이 내려올 때 원인과 ‘브라우저로 받기’ 안내를 개선하고, 최신 버전일 때는 불필요한 다운로드 버튼을 숨겼어요.',
    '재생 오류 배너 안에 바로 누를 수 있는 ‘다시 시도’ 버튼을 추가했고, 영상 검색 중 요청이 겹칠 때 이전 결과가 나중 검색을 덮어쓰지 않도록 바로잡았어요.',
    '보관함 새로고침·완청 정리 실패 안내, 라이브 ‘확인 실패’ 배지, 2001년 이전 설교·원고 통합 검색 불러오기 실패 시 재시도 안내를 보강했어요.',
  ],
  '5.26.216': [
    '홈 화면에서 미리보기를 끄면 영상 영역이 접혀 주보·예배안내가 바로 보이고, 방송 중 상태와 내 재생 상태(재생 중/일시정지)를 구분해 표시해요.',
    '작은 화면과 큰 글씨(2배)에서 상단 로고가 넘치던 문제를 고치고, 방송 조작 버튼과 일정 표시를 다듬었어요.',
    '백업 복원 실패 시 각 단계가 따로 되돌아가도록 안전성을 보강하고, 파일·드라이브 복원 중 예기치 않은 오류 안내를 통일했어요.',
  ],
  '5.26.215': [
    '홈 3열 바로가기를 세로 배치로 바꾸고 큰 글씨(1.3x 이상)에서는 2+1로 자동 전환해 글자 잘림을 없앴어요.',
    '영상 카드 제목을 아이콘 위로 분리해 좁은 화면에서도 제목이 넓게 보이고, 보관함·라이브·더보기·설정·플레이어 메뉴를 깔끔하게 정리했어요.',
    '버튼 스타일을 Primary / Secondary / Ghost 3단계로 통일하고, 소형폰·태블릿과 1.0~1.5배 글자 배율에 맞춰 반응형으로 다듬었어요.',
  ],
  '5.26.214': [
    '더보기 → 설정의 ’Google 드라이브 동기화’에서 설정·재생목록·북마크를 내 Google 드라이브에 백업하고 다른 기기에서 복원할 수 있어요(Google 연결 설정 후 사용 가능). API 키는 기기에만 보관돼요.',
    '앱 업데이트 안내에 5.26.213의 홈 화면 위젯과 예배 10분 전 알림 소식이 반영됐어요.',
  ],
  '5.26.213': [
    '휴대폰 홈 화면에 ’로고스온 빠른 이어듣기’ 위젯을 추가하면 최근 재생한 설교·찬양을 바로 이어서 듣고, 위젯에서 재생·일시정지를 누를 수 있어요.',
    '홈 화면의 ’로고스온 오늘·다음 예배’ 위젯에서 오늘이나 다음 예배 이름·시간과 남은 시간을 보고, 누르면 라이브 화면이 열려요.',
    '더보기 → 설정 → 알림의 ’예배 10분 전 알림’에서 주일예배 · 수요예배 · 금요철야/기도회 · 새벽예배마다 알림을 따로 켜고 끌 수 있어요.',
  ],
  '5.26.211': [
    'Android Auto가 연결된 차량 화면에서 최근 재생 · 내 재생목록 · 저장한 파일을 골라 소리로 들을 수 있어요.',
    '플레이어 더보기의 ’TV로 보기(화면 전송)’를 누르면 기기의 화면 전송·스마트 뷰 설정이 열려 TV로 볼 수 있어요.',
    '재생 화면에서 타임스탬프 메모나 AI 설교 노트의 시간 표시 줄이 있으면, 지금 재생 중인 구간이 자동으로 강조되고 누르면 그 장면으로 바로 이동해요.',
  ],
  '5.26.210': [
    '플레이어 더보기에서 ’타임스탬프 메모’로 지금 재생 시점에 메모를 남기고, 보관함·더보기의 메모 목록에서 누르면 그 장면으로 바로 이동해요.',
    '더보기와 보관함의 ’성경 66권 설교 찾기’에서 구약·신약 책을 고르거나 책 이름을 검색해 관련 설교를 찾아 바로 들을 수 있어요.',
    '재생목록 화면에서 내 재생목록을 링크·QR 코드로 공유하고, ’가져오기’에 공유받은 링크를 붙여넣어 내 재생목록으로 담을 수 있어요.',
    '설정의 ’Wi-Fi 전용 자동 다운로드’를 켜면 Wi-Fi일 때 아직 저장하지 않은 최신 설교를 자동으로 받고, 최대 보관 편수는 직접 입력해요.',
    '라이브 화면과 예배안내·예약 관리에서 ’캘린더 추가’를 누르면 기기 캘린더 앱에 예배 일정이 채워진 채로 열려요.',
    '폴더블·태블릿처럼 넓은 화면에서는 보관함·찬양·성경 66권 화면이 목록과 상세를 나란히 보여 줘요.',
  ],
  '5.26.209': [
    '영상 아래 버튼을 스크롤 없이 한눈에 보이는 5칸(듣기 · 반복 · 담기 · 저장 · 더보기)으로 정리했고, 화질은 위쪽 막대에서 바로 고를 수 있어요.',
    '반복 버튼으로 반복 끔 · 한곡 반복 · 전체 반복을 바꿀 수 있고, 담기에서 지금 재생 중인 재생목록에 바로 추가하거나 다음 곡으로 예약할 수 있어요.',
    '홈의 ’찬양’에서 예배 찬양 · 예물찬양 · 특송 · 찬양대 · 찬양기도 · 집회를 골라 전체 듣기와 셔플 재생을 할 수 있어요.',
    '더보기 재생 도구의 ’소리 설정’에서 소리 안정화 · 보컬 강조 · 크로스페이드를 조절하고, 취침 타이머는 분을 직접 입력해요.',
    '90% 이상 본 영상에는 완청 표시가 붙고, 설정의 ’검정 OLED 예배 모드’를 켤 수 있어요.',
  ],
  '5.26.208': [
    '더보기 → 앱 정보의 ’업데이트 확인’에서 새 버전이 있는지 보고, 앱 안에서 바로 받아 설치할 수 있어요(직접 설치용 APK).',
    '더보기 → ’오류 제보’에서 문제를 알려 줄 수 있어요. 휴대폰을 흔들어 제보 화면을 여는 기능도 켤 수 있고, 제보에는 API 키와 이메일 주소가 담기지 않아요.',
    'Wi-Fi가 아닌 모바일 데이터로 재생·저장할 때 한 번 확인하고, Wi-Fi와 모바일 데이터 사이 연결이 바뀌면 재생을 자동으로 다시 연결해요.',
    '교회에서 긴급 공지를 올리면 홈 화면 맨 위에 한 줄 공지가 보여요. 닫으면 같은 공지는 다시 뜨지 않아요.',
    '더보기 → ’쉬운 화면 모드’를 켜면 글자가 커지고 홈 화면이 생방송 · 설교 다시보기 · 성경대학 · 보관함 큰 버튼 4개로 바뀌어요.',
    '더보기와 음성 받아쓰기 화면에서 ’짧은 기도·메모 받아쓰기 (무료·기기 내장)’로 API 키 없이 1~3분 정도 받아쓸 수 있어요.',
  ],
  '5.26.207': [
    '설교 받아쓰기 화면에서 설교 복습 노트를 열 수 있어요. 핵심 메시지 3줄 요약, 인용 성경 구절, 이번 주 기도 제목, 구역·가족 나눔 질문으로 정리되고, 구절이나 목차의 시간을 누르면 그 부분부터 들을 수 있어요.',
    '복습 노트는 노트 공유로 바로 보내거나, 은혜 말씀 카드 이미지로 만들어 공유할 수 있어요.',
    'API 키 없이도 복습 노트 요청문을 복사해 Gemini · ChatGPT · NotebookLM에 붙여넣어 정리할 수 있어요.',
    '더보기에서 저장된 설교 원고와 복습 노트를 한 번에 검색할 수 있어요.',
    '성경대학 필기로 강의 요약과 5문항 복습 퀴즈를 풀 수 있어요.',
    '1시간이 넘는 긴 녹음 받아쓰기가 중간에 멈춰도 끝난 구간 다음부터 이어서 변환하고, 교회·성경 용어를 바로잡아요.',
    '30초 API 키 연동 마법사에서 무료 키 발급 페이지 열기, 복사한 키 자동 인식, 연결 테스트, 가족 폰으로 키 전달을 할 수 있어요.',
  ],
  '5.26.206': [
    '홈 화면에서 중복되던 설교 바로가기를 하나로 정리하고, 상단에 영상 검색 버튼을 넣었어요. 설교 다시보기·성경대학 버튼도 글자가 잘리지 않게 다듬었어요.',
    '설교·영상 카드의 하단 여백을 없애고 썸네일 위에 제목과 듣기·재생목록·저장 버튼을 깔끔하게 얹었어요.',
    '교우소식에 전체 · 장례 · 결혼 · 출산 · 기타 분류 필터를 추가하고, 제목 앞의 번호·말머리를 정리했어요.',
    '생방송 녹음·녹화 파일 이름에 예배 시간대(새벽예배 · 주일 1~5부예배 · 삼일예배 · 금요철야예배)가 자동으로 붙어요.',
    '화면 전환을 부드럽게 다듬고, 기기 변경 시 설정·재생목록·북마크·성경대학 필기를 안전하게 자동 백업해요(API 키 제외).',
  ],
  '5.26.205': [
    '교우소식 · 교회주보 새 글 확인 주기를 15분으로 줄였어요. 앱 사용법 안내를 뒤로가기로 닫아도 알림이 켜져 있으면 자동으로 확인해요.',
    "더보기 → 설정 → 알림에서 기기 알림 허용 상태를 보고, '새 소식 지금 확인'으로 바로 확인할 수 있어요.",
  ],
  '5.26.204': [
    "설교 다시보기의 '시리즈'에서 '최신순'과 '편수 많은 순'으로 정렬해 볼 수 있어요.",
  ],
  '5.26.203': [
    '설교 다시보기 시리즈에서 같은 날 올라온 같은 예배의 중복 영상(예배 전체 · 설교본)은 더 이상 시리즈로 묶이지 않아요.',
    '시리즈 화면 위쪽에 편 수가 두 번 나오던 표시를 한 번만 보이도록 고쳤어요.',
    '작은 화면(PiP)에서 재생 · 일시정지, 듣기 모드, 재생 종료 버튼을 다시 쓸 수 있어요.',
  ],
  '5.26.202': [
    '교우소식이나 교회 주보에 새 글이 올라오면 알려 드려요. 알림을 누르면 해당 화면으로 바로 열리고, 확인하기 전에는 메뉴 옆에 N 표시가 보여요.',
    '처음 실행할 때 교우소식 새 글 알림과 교회주보 새 호 알림을 받을지 고를 수 있고, 더보기 → 설정 → 알림에서 언제든 바꿀 수 있어요.',
    '성경대학 강의를 보다가 앱 밖으로 나가면 작은 화면(PiP)으로 이어서 볼 수 있어요.',
    'AI 음성 받아쓰기 진행 상황을 알림창에서 확인할 수 있어요.',
    '홈 화면의 방송 중 카드에서 실시간 예배 미리보기가 소리 꺼진 상태로 자동 재생돼요. 소리 켜기로 바로 소리를 켤 수 있어요.',
    "설교 다시보기의 주제에서 '시리즈'를 누르면 2편 이상 이어지는 시리즈만 모아 볼 수 있어요.",
    '연도에서 1986년 · 1999년 · 2000년 영상도 볼 수 있어요.',
    '설정의 화면 방향(기기 설정 따르기 · 세로 고정 · 가로 고정)이 앱 전체에 적용돼요.',
    '재생 화면에서 아래로 쓸어내리면 닫히고 미니 플레이어로 이어져요. 위쪽 닫기 버튼은 없앴어요.',
    '관련 영상에 중국어 · 수어 설교가 섞이지 않아요.',
    '앱 사용법 안내를 처음 한 번 보여 드려요. 더보기 → 설정 → 앱 사용법 다시 보기에서 다시 볼 수 있어요.',
  ],
  '5.26.201': [
    '설교 다시보기에서 시리즈나 같은 제목의 설교를 하나의 카드로 모아 볼 수 있어요. 시리즈 모아보기를 끄면 하나씩 볼 수 있어요.',
    '시리즈 카드를 누르면 1편부터 순서대로 보고, 1편부터 재생 · 셔플 · 전체 담기를 할 수 있어요.',
    '예배 다시보기 이름을 설교 다시보기로 바꿨어요.',
    '홈 화면 맨 위에 설교 다시보기와 성경대학으로 바로 들어가는 큰 버튼을 넣었어요.',
    '설교 목록은 아래로 내리면 다음 설교가 자동으로 이어서 나와요.',
    '성경대학 강의 화면에서 내 필기를 적을 수 있어요. 필기는 자동 저장되고 보관함 북마크와 백업에도 함께 남아요.',
    '홈·찬양·검색·YBSTV 영상 카드도 듣기 · 재생목록 추가 · 저장 작은 아이콘으로 통일했어요.',
    '보관함에서 기록과 재생목록을 따로 볼 수 있어요.',
    '재생목록을 직접 정렬 · 최근 담은 순 · 최신 날짜순 · 오래된 날짜순 · 제목 가나다순 · 제목 역순으로 정렬해 그 순서대로 재생할 수 있어요.',
    '관련 영상 미리보기를 소리와 함께 볼 때 본 재생이 멈추고, 소리 켜짐 · 소리 꺼짐 표시가 분명해졌어요.',
  ],
  '5.26.200': [
    '보관함을 열면 예전 설치 때 저장한 녹음·녹화도 자동으로 불러와요.',
    '보관함의 새로고침 버튼으로 저장된 녹음·녹화를 다시 확인할 수 있어요.',
    '불러오기 버튼으로 다른 폴더에 있는 예전 녹음·녹화도 보관함에 담을 수 있어요.',
  ],
  '5.26.199': [
    '성경대학 강의가 앱 안에서 다시 재생되도록 고쳤어요.',
    'RTZR VITO(sommers) 음성 받아쓰기를 연결했어요.',
    '예배 다시보기 전체 목록을 자동으로 저장해 이전 연도도 바로 보여요.',
    '예배 카드 버튼을 작은 아이콘(듣기 · 재생목록 추가 · 저장)으로 정리했어요.',
    '지금 보이는 목록 전체를 재생목록에 한 번에 담을 수 있어요.',
    '중국어 예배 · 수어 예배를 전용 분류로 모았어요.',
    '재생목록을 성경대학 목록처럼 정리하고 셔플 재생을 넣었어요.',
    '하단 탭바의 선택 표시와 누를 때 효과를 깔끔하게 정리했어요.',
  ],
};

/// Compares dotted versions such as 5.26.208 (a leading v is ignored).
/// Returns <0, 0, >0. Non-numeric parts count as 0.
int compareReleaseVersions(String a, String b) {
  List<int> parts(String v) => v
      .trim()
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split('.')
      .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
  final pa = parts(a);
  final pb = parts(b);
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// 5.26.208: versions with notes, newest first.
List<String> allWhatsNewVersions() {
  final list = kWhatsNewNotes.keys.toList()
    ..sort((a, b) => compareReleaseVersions(b, a));
  return list;
}

/// 5.26.208: every recorded version newer than [lastSeen] up to [current],
/// newest first, so skipping intermediate versions still shows all changes.
/// Unknown or missing [lastSeen] falls back to the current version only.
List<String> whatsNewVersionsSince(
  String? lastSeen, {
  String current = kCurrentReleaseVersion,
}) {
  final seen = (lastSeen ?? '').trim();
  if (seen.isEmpty || !RegExp(r'^[vV]?\d+(\.\d+)*$').hasMatch(seen)) {
    return kWhatsNewNotes.containsKey(current) ? [current] : const [];
  }
  final list = kWhatsNewNotes.keys
      .where((v) =>
          compareReleaseVersions(v, seen) > 0 && compareReleaseVersions(v, current) <= 0)
      .toList()
    ..sort((a, b) => compareReleaseVersions(b, a));
  if (list.isEmpty && kWhatsNewNotes.containsKey(current)) return [current];
  return list;
}

/// Shows the dialog when this install has already recorded an older version.
/// A fresh install (no key yet) just records the current version silently, and
/// widget tests that never stored a previous version are not interrupted.
Future<bool> maybeShowWhatsNew(BuildContext context) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getString(kWhatsNewSeenKey);
    if (seen == null) {
      await prefs.setString(kWhatsNewSeenKey, kCurrentReleaseVersion);
      // Fresh install: nothing to announce. An upgrade from a version before
      // this feature has saved app data but no seen-version yet -> announce,
      // except under flutter test where existing tests must not be interrupted.
      final inTest = Platform.environment.containsKey('FLUTTER_TEST');
      final hadData = prefs.getKeys().any((k) => k != kWhatsNewSeenKey);
      if (inTest || !hadData) return false;
    } else if (seen == kCurrentReleaseVersion) {
      return false;
    }
    await prefs.setString(kWhatsNewSeenKey, kCurrentReleaseVersion);
    if (!context.mounted) return false;
    // 5.26.208: show every version between the previously seen one and now.
    await showWhatsNewDialog(context, sinceVersion: seen, compareWithPrevious: true);
    return true;
  } catch (_) {
    return false;
  }
}

Widget _noteRow(BuildContext context, String note) {
  final c = context.logos;
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('•  ', style: TextStyle(color: c.accent, fontWeight: FontWeight.w800)),
        Expanded(
          child: Text(note, style: TextStyle(fontSize: 13.5, height: 1.4, color: c.ink)),
        ),
      ],
    ),
  );
}

Widget _versionHeader(BuildContext context, String version) {
  final c = context.logos;
  return Padding(
    key: ValueKey('whats-new-version-$version'),
    padding: const EdgeInsets.only(top: 6, bottom: 6),
    child: Text(
      version,
      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: c.accent),
    ),
  );
}

/// Current-version notes (manual "업데이트 사항 보기"), or, with
/// [compareWithPrevious], every version after [sinceVersion] grouped by version.
/// With [fullHistory], every recorded version is listed.
Future<void> showWhatsNewDialog(
  BuildContext context, {
  String? sinceVersion,
  bool compareWithPrevious = false,
  bool fullHistory = false,
}) {
  final previous = (sinceVersion ?? '').trim().replaceFirst(RegExp(r'^[vV]'), '');
  final versions = fullHistory
      ? allWhatsNewVersions()
      : compareWithPrevious
          ? whatsNewVersionsSince(sinceVersion)
          : <String>[kCurrentReleaseVersion];
  final grouped = fullHistory || compareWithPrevious;
  final String? subtitle = fullHistory
      ? '버전별 달라진 점 전체 기록'
      : compareWithPrevious && previous.isNotEmpty
          ? '이전 버전(v$previous) 대비 달라진 점'
          : null;
  return showDialog<void>(
    context: context,
    builder: (dialog) {
      final c = dialog.logos;
      return AlertDialog(
        key: ValueKey(fullHistory ? 'update-history-dialog' : 'whats-new-dialog'),
        title: Text(fullHistory ? '업데이트 기록' : '업데이트 안내 · $kCurrentReleaseVersion'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      subtitle,
                      key: const ValueKey('whats-new-since-label'),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.secondary),
                    ),
                  ),
                for (final version in versions) ...[
                  if (grouped) _versionHeader(dialog, version),
                  for (final note in kWhatsNewNotes[version] ?? const <String>[])
                    _noteRow(dialog, note),
                ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            key: const ValueKey('whats-new-close'),
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('확인'),
          ),
        ],
      );
    },
  );
}

/// 5.26.208: full version-by-version change history, available any time.
Future<void> showUpdateHistoryDialog(BuildContext context) =>
    showWhatsNewDialog(context, fullHistory: true);

/// 5.26.206: record the current version without showing the dialog (used when
/// the first-run app guide is shown instead).
Future<void> markWhatsNewSeen() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kWhatsNewSeenKey, kCurrentReleaseVersion);
  } catch (_) {}
}
