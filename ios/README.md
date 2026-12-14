# 로고스박스 iPhone

iOS 17 이상을 대상으로 하는 첫 번째 SwiftUI 앱이다. 홈에서 설교를 검색하고, 라이브 또는 파일 앱에서 가져온 영상을 재생할 수 있다. 하단 메뉴를 이동해도 앱의 AVPlayer 인스턴스가 유지된다.

Mac의 Xcode에서 `ios/LogosBox.xcodeproj`를 연 뒤 `LogosBox` 앱 대상을 iPhone 시뮬레이터(또는 기기)에서 실행한다. 홈·영상 검색은 같은 검색 기록(`video_search_history`)을 쓰고, 하단 미니 플레이어는 탭을 바꿔도 유지된다. 실제 iPhone에 설치할 때는 Signing & Capabilities에서 사용할 팀을 선택하고, 필요하면 번들 ID를 변경한다.
