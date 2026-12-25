import 'package:erode_superapp/services/chitti/windows_uia_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(WindowsUiaBridge.readChannel, null);
    messenger.setMockMethodCallHandler(WindowsUiaBridge.inputChannel, null);
  });

  group('WindowsUiaBridge Phase-0 Calculator proof', () {
    test('discovers Two + Two = by UIA bounds (no hardcoded coords) and reads 4',
        () async {
      var display = 'Display is 0';
      final clickedPixels = <(int, int)>[];

      final calcElements = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'Clear',
          'automationId': 'clearButton',
          'controlType': 'Button',
          'value': '',
          'left': 260,
          'top': 306,
          'right': 356,
          'bottom': 369,
          'enabled': true,
          'offscreen': false,
        },
        <String, Object?>{
          'name': 'Two',
          'automationId': 'num2Button',
          'controlType': 'Button',
          'value': '',
          'left': 161,
          'top': 570,
          'right': 257,
          'bottom': 634,
          'enabled': true,
          'offscreen': false,
        },
        <String, Object?>{
          'name': 'Plus',
          'automationId': 'plusButton',
          'controlType': 'Button',
          'value': '',
          'left': 358,
          'top': 570,
          'right': 454,
          'bottom': 633,
          'enabled': true,
          'offscreen': false,
        },
        <String, Object?>{
          'name': 'Equals',
          'automationId': 'equalButton',
          'controlType': 'Button',
          'value': '',
          'left': 358,
          'top': 636,
          'right': 454,
          'bottom': 700,
          'enabled': true,
          'offscreen': false,
        },
      ];

      messenger.setMockMethodCallHandler(
        WindowsUiaBridge.readChannel,
        (call) async {
          if (call.method == 'readWindow') {
            return <String, Object?>{
              'found': true,
              'elevated': false,
              'hwnd': 9001,
              'pid': 14400,
              'title': 'Calculator',
              'processName': 'CalculatorApp.exe',
              'error': '',
              'screenWidth': 1920,
              'screenHeight': 1080,
              'elements': <Map<String, Object?>>[
                ...calcElements,
                <String, Object?>{
                  'name': display,
                  'automationId': 'CalculatorResults',
                  'controlType': 'Text',
                  'value': '',
                  'left': 59,
                  'top': 170,
                  'right': 459,
                  'bottom': 264,
                  'enabled': true,
                  'offscreen': false,
                },
              ],
            };
          }
          if (call.method == 'findElement') {
            final args = call.arguments as Map<Object?, Object?>;
            final label = (args['label'] as String?) ?? '';
            final autoId = (args['automationId'] as String?) ?? '';
            if (autoId == 'CalculatorResults') {
              return <String, Object?>{
                'found': true,
                'elevated': false,
                'hwnd': 9001,
                'pid': 14400,
                'windowTitle': 'Calculator',
                'processName': 'CalculatorApp.exe',
                'error': '',
                'centerX': 259,
                'centerY': 217,
                'element': <String, Object?>{
                  'name': display,
                  'automationId': 'CalculatorResults',
                  'controlType': 'Text',
                  'value': '',
                  'left': 59,
                  'top': 170,
                  'right': 459,
                  'bottom': 264,
                  'enabled': true,
                  'offscreen': false,
                },
              };
            }
            final found = calcElements.firstWhere(
              (e) => e['name'] == label || e['automationId'] == autoId,
              orElse: () => <String, Object?>{},
            );
            if (found.isEmpty) {
              return <String, Object?>{'found': false, 'error': 'Not found'};
            }
            final cx = ((found['left']! as int) + (found['right']! as int)) ~/ 2;
            final cy = ((found['top']! as int) + (found['bottom']! as int)) ~/ 2;
            return <String, Object?>{
              'found': true,
              'elevated': false,
              'hwnd': 9001,
              'pid': 14400,
              'windowTitle': 'Calculator',
              'processName': 'CalculatorApp.exe',
              'error': '',
              'centerX': cx,
              'centerY': cy,
              'element': found,
            };
          }
          return null;
        },
      );

      messenger.setMockMethodCallHandler(
        WindowsUiaBridge.inputChannel,
        (call) async {
          if (call.method == 'launchApp' || call.method == 'focusWindow') {
            return true;
          }
          if (call.method == 'click') {
            final args = call.arguments as Map<Object?, Object?>;
            final sx = (args['screenX'] as num?)?.toInt() ?? 0;
            final sy = (args['screenY'] as num?)?.toInt() ?? 0;
            clickedPixels.add((sx, sy));
            // Simulate Calculator state machine reacting to UIA bounds clicks.
            if (clickedPixels.length == 5) {
              display = 'Display is 4';
            }
            return true;
          }
          return false;
        },
      );

      final res = await WindowsUiaBridge.instance.runCalculatorTwoPlusTwoProof(
        pollInterval: Duration.zero,
        clickSettleDelay: Duration.zero,
      );

      expect(res.passed, isTrue, reason: res.error);
      expect(res.resultDisplay, 'Display is 4');
      expect(clickedPixels, <(int, int)>[
        (308, 337), // Clear
        (209, 602), // Two
        (406, 601), // Plus
        (209, 602), // Two
        (406, 668), // Equals
      ]);
    });

    test('fails cleanly with uipiBlocked when target window is elevated',
        () async {
      var inputCalled = false;
      messenger.setMockMethodCallHandler(
        WindowsUiaBridge.readChannel,
        (call) async => <String, Object?>{
          'found': true,
          'elevated': true,
          'hwnd': 42,
          'pid': 777,
          'title': 'Administrator: Task Manager',
          'processName': 'Taskmgr.exe',
          'error': '',
          'elements': const <Object?>[],
        },
      );
      messenger.setMockMethodCallHandler(
        WindowsUiaBridge.inputChannel,
        (call) async {
          inputCalled = true;
          return true;
        },
      );

      final res = await WindowsUiaBridge.instance.clickByLabel(
        label: 'End task',
        titleContains: 'Task Manager',
      );

      expect(res.success, isFalse);
      expect(res.uipiBlocked, isTrue);
      expect(inputCalled, isFalse);
    });

    test(
        'enforces dual safety gate: ChittiToolRegistry + ChittiScreenAgent block sensitive clicks',
        () async {
      var inputCalled = false;
      messenger.setMockMethodCallHandler(
        WindowsUiaBridge.readChannel,
        (call) async {
          if (call.method == 'readWindow') {
            return <String, Object?>{
              'found': true,
              'elevated': false,
              'hwnd': 100,
              'pid': 500,
              'title': 'UPI Checkout',
              'processName': 'chrome.exe',
              'error': '',
              'elements': const <Map<String, Object?>>[
                <String, Object?>{
                  'name': 'Continue',
                  'automationId': 'continueBtn',
                  'controlType': 'Button',
                  'value': '',
                  'left': 10,
                  'top': 10,
                  'right': 110,
                  'bottom': 50,
                  'enabled': true,
                  'offscreen': false,
                },
              ],
            };
          }
          if (call.method == 'findElement') {
            return <String, Object?>{
              'found': true,
              'elevated': false,
              'hwnd': 100,
              'pid': 500,
              'windowTitle': 'UPI Checkout',
              'processName': 'chrome.exe',
              'error': '',
              'centerX': 60,
              'centerY': 30,
              'element': const <String, Object?>{
                'name': 'Continue',
                'automationId': 'continueBtn',
                'controlType': 'Button',
                'value': '',
                'left': 10,
                'top': 10,
                'right': 110,
                'bottom': 50,
                'enabled': true,
                'offscreen': false,
              },
            };
          }
          return null;
        },
      );
      messenger.setMockMethodCallHandler(
        WindowsUiaBridge.inputChannel,
        (call) async {
          inputCalled = true;
          return true;
        },
      );

      // Gate 1 (ChittiScreenAgent LAYER 2): bland "Continue" on "UPI Checkout".
      final resScreen = await WindowsUiaBridge.instance.clickByLabel(
        label: 'Continue',
        titleContains: 'UPI',
      );
      expect(resScreen.success, isFalse);
      expect(resScreen.blockedBySafetyGate, isTrue);
      expect(inputCalled, isFalse);

      // Gate 2 (ChittiToolRegistry semantic gate): harmless button mapped to
      // send_whatsapp_message which requiresConfirmation == true.
      final resTool = WindowsUiaBridge.instance.clickByLabel(
        label: 'Continue',
        titleContains: 'Other',
        mappedToolName: 'send_whatsapp_message',
      );
      final toolResult = await resTool;
      expect(toolResult.success, isFalse);
      expect(toolResult.blockedBySafetyGate, isTrue);
      expect(inputCalled, isFalse);
    });

    test('detects sparse UIA trees (Electron/canvas fallback signal)', () {
      final sparse = WindowsUiaWindowSnapshot.fromMap(const <Object?, Object?>{
        'found': true,
        'elevated': false,
        'hwnd': 55,
        'pid': 1234,
        'title': 'Visual Studio Code',
        'processName': 'Code.exe',
        'elements': <Map<String, Object?>>[
          <String, Object?>{
            'name': 'Visual Studio Code',
            'automationId': '',
            'controlType': 'Window',
            'value': '',
            'left': 0,
            'top': 0,
            'right': 1280,
            'bottom': 800,
            'enabled': true,
            'offscreen': false,
          },
        ],
      });
      expect(sparse.isTreeSparse, isTrue);
    });

    test(
        'smartClickWithFeedback requests confirmation on risky screen and verifies post-click UIA delta',
        () async {
      var screenLabel = 'Balance Rs 500';
      var confirmAsked = false;

      messenger.setMockMethodCallHandler(
        WindowsUiaBridge.readChannel,
        (call) async {
          if (call.method == 'readWindow') {
            return <String, Object?>{
              'found': true,
              'elevated': false,
              'hwnd': 200,
              'pid': 800,
              'title': 'Wallet Payment',
              'processName': 'chrome.exe',
              'error': '',
              'elements': <Map<String, Object?>>[
                <String, Object?>{
                  'name': screenLabel,
                  'automationId': 'statusText',
                  'controlType': 'Text',
                  'value': '',
                  'left': 20,
                  'top': 20,
                  'right': 200,
                  'bottom': 50,
                  'enabled': true,
                  'offscreen': false,
                },
                <String, Object?>{
                  'name': 'Continue',
                  'automationId': 'continueBtn',
                  'controlType': 'Button',
                  'value': '',
                  'left': 20,
                  'top': 80,
                  'right': 120,
                  'bottom': 120,
                  'enabled': true,
                  'offscreen': false,
                },
              ],
            };
          }
          if (call.method == 'findElement') {
            return <String, Object?>{
              'found': true,
              'elevated': false,
              'hwnd': 200,
              'pid': 800,
              'windowTitle': 'Wallet Payment',
              'processName': 'chrome.exe',
              'error': '',
              'centerX': 70,
              'centerY': 100,
              'element': const <String, Object?>{
                'name': 'Continue',
                'automationId': 'continueBtn',
                'controlType': 'Button',
                'value': '',
                'left': 20,
                'top': 80,
                'right': 120,
                'bottom': 120,
                'enabled': true,
                'offscreen': false,
              },
            };
          }
          return null;
        },
      );
      messenger.setMockMethodCallHandler(
        WindowsUiaBridge.inputChannel,
        (call) async {
          if (call.method == 'click') {
            screenLabel = 'Payment Confirmed';
            return true;
          }
          return false;
        },
      );

      final smartRes = await WindowsUiaBridge.instance.smartClickWithFeedback(
        label: 'Continue',
        titleContains: 'Wallet',
        settleDelay: Duration.zero,
        onConfirmationRequired: (reason) async {
          confirmAsked = true;
          return true;
        },
      );

      expect(confirmAsked, isTrue);
      expect(smartRes.success, isTrue);
      expect(smartRes.screenChanged, isTrue);
      expect(smartRes.afterSummary, contains('Payment Confirmed'));
    });
  });
}
