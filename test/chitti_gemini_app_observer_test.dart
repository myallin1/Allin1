import 'package:erode_superapp/services/chitti/chitti_gemini_app_observer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChittiGeminiAppObserver', () {
    test('captures Gemini app response, strips UI chrome, and deduplicates',
        () async {
      final captured = <ChittiGeminiObservation>[];
      final statuses = <String?>[];
      const currentPkg = ChittiGeminiAppObserver.geminiAppPackage;
      var currentScreen = '''
14:43
85%
Ask Gemini
Gemini
Open WhatsApp and message Kumar that the order is ready.
Copy
Good response
''';

      final observer = ChittiGeminiAppObserver(
        pollInterval: const Duration(hours: 1),
        activePackageReader: () async => currentPkg,
        screenReader: () async => currentScreen,
        statusMirror: (status) async {
          statuses.add(status);
          return true;
        },
        onObservation: captured.add,
      );

      await observer.start();
      // Polling the exact same screen again must not duplicate.
      await observer.pollOnce();

      expect(captured, hasLength(1));
      expect(
        captured.single.packageName,
        ChittiGeminiAppObserver.geminiAppPackage,
      );
      expect(
        captured.single.extractedText,
        'Open WhatsApp and message Kumar that the order is ready.',
      );

      // New Gemini response on screen emits a fresh observation.
      currentScreen = '''
Gemini Live
Tap Confirm Order on the checkout screen next.
Stop
''';
      await observer.pollOnce();

      expect(captured, hasLength(2));
      expect(
        captured.last.extractedText,
        'Tap Confirm Order on the checkout screen next.',
      );

      await observer.stop();
      expect(observer.isRunning, isFalse);
      expect(statuses.last, isNull);
    });

    test('ignores non-Gemini apps and plain Google Search screens', () async {
      final captured = <ChittiGeminiObservation>[];
      var currentPkg = 'com.whatsapp';
      var currentScreen = 'Hello Kumar, order is dispatched.';

      final observer = ChittiGeminiAppObserver(
        pollInterval: const Duration(hours: 1),
        activePackageReader: () async => currentPkg,
        screenReader: () async => currentScreen,
        statusMirror: (_) async => true,
        onObservation: captured.add,
      );

      await observer.start();
      expect(captured, isEmpty);

      // Google App without Gemini context must be ignored.
      currentPkg = ChittiGeminiAppObserver.googleAppPackage;
      currentScreen = 'Weather in Erode today is 32C partly cloudy';
      await observer.pollOnce();
      expect(captured, isEmpty);

      // Google App hosting Gemini Live overlay must be captured.
      currentScreen = '''
Gemini Live
Check the pending orders list in Admin panel.
''';
      await observer.pollOnce();
      expect(captured, hasLength(1));
      expect(
        captured.single.extractedText,
        'Check the pending orders list in Admin panel.',
      );

      await observer.stop();
    });
  });
}
