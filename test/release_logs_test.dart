import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/services/app_log.dart';

void main() {
  test('store builds keep only cleaned APP_TRACE lines', () {
    final saved = debugPrint;
    final seen = <String>[];
    debugPrint = (String? m, {int? wrapWidth}) => seen.add(m ?? '');
    addTearDown(() => debugPrint = saved);

    AppLog.limitReleaseLogs(release: true);
    debugPrint('Exception: user a@b.com token xyz');
    debugPrint('APP_TRACE event=x area=y');

    expect(seen, ['APP_TRACE event=x area=y']);
  });
}
