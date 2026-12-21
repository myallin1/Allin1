import 'package:erode_superapp/services/admin_foreground_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AdminForegroundService dataSync guard', () {
    test('recognises Android 15 foreground-service quota failures', () {
      expect(
        AdminForegroundService.isDataSyncLimitErrorForTesting(
          PlatformException(
            code: 'ForegroundServiceStartNotAllowedException',
            message: 'Time limit already exhausted for foreground service type dataSync',
          ),
        ),
        isTrue,
      );
    });

    test('does not back off for unrelated platform failures', () {
      expect(
        AdminForegroundService.isDataSyncLimitErrorForTesting(
          PlatformException(code: 'permission_denied', message: 'notification denied'),
        ),
        isFalse,
      );
    });

    test('recognises native exception text even when wrapped', () {
      expect(
        AdminForegroundService.isDataSyncLimitErrorForTesting(
          Exception('ForegroundServiceStartNotAllowedException: dataSync quota'),
        ),
        isTrue,
      );
    });
  });
}
