import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('library screen distinguishes read failures from success or empty state', () {
    final src = File('lib/screens/library_screen.dart').readAsStringSync();
    expect(
      src,
      contains('저장 파일을 불러오지 못했어요. 잠시 후 다시 시도해 주세요.'),
    );
    expect(src, contains('var failed = false;'));
    expect(src, contains('failed = true;'));
  });

  test('live screen shows 확인 실패 badge on error and guards check button while loading', () {
    final src = File('lib/screens/live_screen.dart').readAsStringSync();
    expect(src, contains("_error != null ? '확인 실패' : '방송 대기'"));
    expect(src, contains('onPressed: _loading ? null : _checkLive'));
  });
}
