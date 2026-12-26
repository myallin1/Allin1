import 'dart:async';
import 'dart:io';

import 'package:erode_superapp/config/app_variant.dart';
import 'package:erode_superapp/screens/admin/chitti_multi_chat_screen.dart';
import 'package:erode_superapp/services/chitti/chitti_action_executor.dart';
import 'package:erode_superapp/services/localization_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const accessibilityChannel = MethodChannel('com.allin1/accessibility');
  const voiceSessionChannel = MethodChannel('com.allin1/voice_session');
  const audioGlobalChannel = MethodChannel('xyz.luan/audioplayers.global');
  const audioGlobalEventsChannel =
      MethodChannel('xyz.luan/audioplayers.global/events');
  const audioPlayersChannel = MethodChannel('xyz.luan/audioplayers');
  const ttsChannel = MethodChannel('flutter_tts');

  late Directory tempDir;
  late String previousVariant;
  final accessibilityCalls = <MethodCall>[];

  Widget withAdminContext(Widget screen) =>
      ChangeNotifierProvider<LocalizationService>(
        create: (_) => LocalizationService(),
        child: MaterialApp(home: screen),
      );

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    previousVariant = currentAppVariant;
    currentAppVariant = 'admin';
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = Directory.systemTemp.createTempSync('chitti_multichat_test');

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      switch (call.method) {
        case 'getApplicationDocumentsDirectory':
        case 'getApplicationSupportDirectory':
        case 'getTemporaryDirectory':
          return tempDir.path;
        default:
          return null;
      }
    });
    messenger.setMockMethodCallHandler(
      voiceSessionChannel,
      (call) async => true,
    );
    messenger.setMockMethodCallHandler(
      audioGlobalChannel,
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(
      audioGlobalEventsChannel,
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(
      audioPlayersChannel,
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(ttsChannel, (call) async => 1);
  });

  setUp(() async {
    accessibilityCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(accessibilityChannel, (call) async {
      accessibilityCalls.add(call);
      switch (call.method) {
        case 'isPermissionGranted':
          return true;
        case 'clickElement':
        case 'inputText':
        case 'scroll':
        case 'goBack':
        case 'goHome':
          return true;
        default:
          return null;
      }
    });
  });

  tearDownAll(() async {
    currentAppVariant = previousVariant;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(accessibilityChannel, null);
    messenger.setMockMethodCallHandler(voiceSessionChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalChannel, null);
    messenger.setMockMethodCallHandler(audioGlobalEventsChannel, null);
    messenger.setMockMethodCallHandler(audioPlayersChannel, null);
    messenger.setMockMethodCallHandler(ttsChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<void> flushRealIo(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pumpAndSettle();
  }

  group('ChittiMultiChatScreen action-extraction integration', () {
    testWidgets(
      'normalizes navigate_to_admin_section and dispatches to executor',
      (tester) async {
        String? extractedPrompt;
        Map<String, dynamic>? executedArgs;
        final done = Completer<void>();

        await tester.pumpWidget(
          withAdminContext(
            ChittiMultiChatScreen(
              disablePersistenceForTest: true,
              actionExtractorForTest: (message) async {
                extractedPrompt = message;
                return <String, dynamic>{
                  'action': 'navigate_to_admin_section',
                  'section': 'orders',
                };
              },
              actionExecutorForTest: (args, _) async {
                executedArgs = Map<String, dynamic>.from(args);
                if (!done.isCompleted) done.complete();
                return const ChittiActionResult(
                  text: 'Opened Admin Orders.',
                );
              },
            ),
          ),
        );
        await flushRealIo(tester);

        await tester.enterText(
          find.byType(TextField),
          'please inspect the pending order queue',
        );
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send));
        await tester.pump();
        await tester.runAsync(
          () => done.future.timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          ),
        );
        await flushRealIo(tester);

        expect(extractedPrompt, 'please inspect the pending order queue');
        expect(executedArgs, isNotNull);
        expect(executedArgs!['action'], 'navigate_to_section');
        expect(executedArgs!['section'], 'admin_orders');
        expect(find.text('Opened Admin Orders.'), findsOneWidget);
        expect(find.text('Status: completed'), findsOneWidget);
      },
    );

    testWidgets(
      'normalizes legacy open_external_app appName to canonical target',
      (tester) async {
        Map<String, dynamic>? executedArgs;
        final done = Completer<void>();

        await tester.pumpWidget(
          withAdminContext(
            ChittiMultiChatScreen(
              disablePersistenceForTest: true,
              actionExtractorForTest: (_) async => <String, dynamic>{
                'action': 'open_external_app',
                'appName': 'WhatsApp',
              },
              actionExecutorForTest: (args, _) async {
                executedArgs = Map<String, dynamic>.from(args);
                if (!done.isCompleted) done.complete();
                return const ChittiActionResult(
                  text: 'Launched WhatsApp.',
                );
              },
            ),
          ),
        );
        await flushRealIo(tester);

        await tester.enterText(
          find.byType(TextField),
          'please launch whatsapp messenger for support',
        );
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send));
        await tester.pump();
        await tester.runAsync(
          () => done.future.timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          ),
        );
        await flushRealIo(tester);

        expect(executedArgs, isNotNull);
        expect(executedArgs!['action'], 'open_external_app');
        expect(executedArgs!['target'], 'whatsapp');
        expect(executedArgs!.containsKey('appName'), isFalse);
        expect(find.text('Launched WhatsApp.'), findsOneWidget);
        expect(find.text('Status: completed'), findsOneWidget);
      },
    );
  });

  group('Function-call -> confirmation gate -> ChittiActionExecutor E2E', () {
    testWidgets(
      'gates Gemini function_call click, executes via real ChittiActionExecutor after approval, and verifies result',
      (tester) async {
        void Function(Map<String, dynamic>)? injectGeminiEvent;

        await tester.pumpWidget(
          withAdminContext(
            ChittiMultiChatScreen(
              disablePersistenceForTest: true,
              onBindGeminiEventForTest: (fn) => injectGeminiEvent = fn,
            ),
          ),
        );
        await flushRealIo(tester);
        expect(injectGeminiEvent, isNotNull);

        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'click',
              'targetText': 'Confirm Order',
              // The args map cannot override the named Gemini tool.
              'action': 'navigate_to_section',
            },
          },
        });
        // A second proposal cannot replace the first while it awaits approval.
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'click',
              'targetText': 'Different Button',
            },
          },
        });
        await tester.pumpAndSettle();

        // Gate check: must await approval and make ZERO accessibility calls yet.
        expect(accessibilityCalls, isEmpty);
        expect(find.text('Status: awaiting_approval'), findsOneWidget);
        expect(find.text('Approve & Execute'), findsOneWidget);
        expect(
          find.text(
            'Gemini suggested system_perform_action. Confirm before I execute it.',
          ),
          findsOneWidget,
        );

        // Approve & verify real ChittiActionExecutor -> AccessibilityBridge flow.
        await tester.tap(find.text('Approve & Execute'));
        await flushRealIo(tester);

        expect(
          accessibilityCalls.map((c) => c.method).toList(),
          <String>['isPermissionGranted', 'clickElement'],
        );
        expect(
          accessibilityCalls.last.arguments,
          <String, dynamic>{'text': 'Confirm Order'},
        );
        expect(find.text('Clicked Confirm Order'), findsOneWidget);
        expect(find.text('Status: completed'), findsOneWidget);
      },
    );

    testWidgets(
      'auto-executes non-sensitive Gemini function_call type immediately without approval gate',
      (tester) async {
        void Function(Map<String, dynamic>)? injectGeminiEvent;

        await tester.pumpWidget(
          withAdminContext(
            ChittiMultiChatScreen(
              disablePersistenceForTest: true,
              onBindGeminiEventForTest: (fn) => injectGeminiEvent = fn,
            ),
          ),
        );
        await flushRealIo(tester);

        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'type',
              'targetText': 'Search Box',
              'text': 'Erode',
            },
          },
        });
        await flushRealIo(tester);

        expect(find.text('Approve & Execute'), findsNothing);
        expect(
          accessibilityCalls.map((c) => c.method).toList(),
          <String>['isPermissionGranted', 'inputText'],
        );
        expect(
          accessibilityCalls.last.arguments,
          <String, dynamic>{'label': 'Search Box', 'text': 'Erode'},
        );
        expect(find.text('Typed Erode in Search Box'), findsOneWidget);
        expect(find.text('Status: completed'), findsOneWidget);
      },
    );

    testWidgets(
      'safely ignores malformed Gemini function_call payloads without crashing',
      (tester) async {
        void Function(Map<String, dynamic>)? injectGeminiEvent;

        await tester.pumpWidget(
          withAdminContext(
            ChittiMultiChatScreen(
              disablePersistenceForTest: true,
              onBindGeminiEventForTest: (fn) => injectGeminiEvent = fn,
            ),
          ),
        );
        await flushRealIo(tester);

        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': 'invalid_payload',
        });
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'name': 'system_perform_action',
            'args': 'not_a_map',
          },
        });
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'name': 42,
            'args': <String, dynamic>{},
          },
        });
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'name': 'system_perform_action',
            'args': <dynamic, dynamic>{42: 'invalid key'},
          },
        });
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'name': 'seller_set_shop_open',
            'args': <String, dynamic>{},
          },
        });
        await tester.pumpAndSettle();

        expect(accessibilityCalls, isEmpty);
        expect(find.text('Status: draft'), findsOneWidget);
        expect(find.text('Approve & Execute'), findsNothing);
      },
    );

    testWidgets(
      'sends two-way Gemini toolResponse on approval and on user rejection',
      (tester) async {
        void Function(Map<String, dynamic>)? injectGeminiEvent;
        final toolResponses = <Map<String, dynamic>>[];

        await tester.pumpWidget(
          withAdminContext(
            ChittiMultiChatScreen(
              disablePersistenceForTest: true,
              onBindGeminiEventForTest: (fn) => injectGeminiEvent = fn,
              onGeminiToolResponseForTest: toolResponses.add,
            ),
          ),
        );
        await flushRealIo(tester);

        // 1) Approve flow -> sends success=true toolResponse with matching id.
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'id': 'call_approve_1',
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'click',
              'targetText': 'Pay Now',
            },
          },
        });
        await tester.pumpAndSettle();
        await tester.tap(find.text('Approve & Execute'));
        await flushRealIo(tester);

        expect(toolResponses, hasLength(1));
        expect(toolResponses.last['id'], 'call_approve_1');
        expect(toolResponses.last['name'], 'system_perform_action');
        expect(toolResponses.last['success'], isTrue);

        // 2) Reject flow -> sends success=false toolResponse without executing.
        accessibilityCalls.clear();
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'id': 'call_reject_2',
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'click',
              'targetText': 'Delete All',
            },
          },
        });
        await tester.pumpAndSettle();
        expect(find.text('Reject'), findsOneWidget);
        await tester.tap(find.text('Reject'));
        await flushRealIo(tester);

        expect(accessibilityCalls, isEmpty);
        expect(toolResponses, hasLength(2));
        expect(toolResponses.last['id'], 'call_reject_2');
        expect(toolResponses.last['name'], 'system_perform_action');
        expect(toolResponses.last['success'], isFalse);
      },
    );

    testWidgets(
      'expires stale pending Gemini action after TTL and allows subsequent tool call to execute',
      (tester) async {
        void Function(Map<String, dynamic>)? injectGeminiEvent;
        final toolResponses = <Map<String, dynamic>>[];

        await tester.pumpWidget(
          withAdminContext(
            ChittiMultiChatScreen(
              disablePersistenceForTest: true,
              pendingActionTtlForTest: const Duration(milliseconds: 60),
              onBindGeminiEventForTest: (fn) => injectGeminiEvent = fn,
              onGeminiToolResponseForTest: toolResponses.add,
            ),
          ),
        );
        await flushRealIo(tester);

        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'id': 'stale_pay_1',
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'click',
              'targetText': 'Confirm Payment',
            },
          },
        });
        await tester.pump();
        expect(find.text('Status: awaiting_approval'), findsOneWidget);

        // Wait past the short TTL so the unapproved action expires cleanly.
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Status: cancelled'), findsOneWidget);
        expect(toolResponses, hasLength(1));
        expect(toolResponses.single['id'], 'stale_pay_1');
        expect(toolResponses.single['success'], isFalse);

        // A fresh system_perform_action must now be accepted & executable.
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'id': 'fresh_click_2',
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'click',
              'targetText': 'Confirm Order',
            },
          },
        });
        // The replacement proposal is synchronous. Avoid pumpAndSettle here:
        // the test intentionally uses a 60ms TTL and pumpAndSettle can advance
        // fake time past the new proposal's expiry before the approval tap.
        await tester.pump();
        expect(find.text('Approve & Execute'), findsOneWidget);

        await tester.tap(find.text('Approve & Execute'));
        await flushRealIo(tester);

        expect(
          accessibilityCalls.map((c) => c.method).toList(),
          <String>['isPermissionGranted', 'clickElement'],
        );
        expect(toolResponses.last['id'], 'fresh_click_2');
        expect(toolResponses.last['success'], isTrue);
      },
    );

    testWidgets(
      'supersedes older pending Gemini action when a fresh tool call arrives after guard window',
      (tester) async {
        void Function(Map<String, dynamic>)? injectGeminiEvent;
        final toolResponses = <Map<String, dynamic>>[];

        await tester.pumpWidget(
          withAdminContext(
            ChittiMultiChatScreen(
              disablePersistenceForTest: true,
              pendingActionTtlForTest: const Duration(seconds: 25),
              pendingActionSupersedeGuardForTest: Duration.zero,
              onBindGeminiEventForTest: (fn) => injectGeminiEvent = fn,
              onGeminiToolResponseForTest: toolResponses.add,
            ),
          ),
        );
        await flushRealIo(tester);

        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'id': 'old_pay_1',
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'click',
              'targetText': 'Confirm Payment',
            },
          },
        });
        await tester.pumpAndSettle();
        expect(find.text('Status: awaiting_approval'), findsOneWidget);

        // Fresh sensitive tool call supersedes the old unapproved proposal.
        injectGeminiEvent!(<String, dynamic>{
          'event_type': 'function_call',
          'function_call': <String, dynamic>{
            'id': 'new_click_2',
            'name': 'system_perform_action',
            'args': <String, dynamic>{
              'actionType': 'click',
              'targetText': 'Send WhatsApp Bulk',
            },
          },
        });
        await tester.pumpAndSettle();

        expect(toolResponses, hasLength(1));
        expect(toolResponses.single['id'], 'old_pay_1');
        expect(toolResponses.single['success'], isFalse);

        await tester.tap(find.text('Approve & Execute'));
        await flushRealIo(tester);

        expect(
          accessibilityCalls.map((c) => c.method).toList(),
          <String>['isPermissionGranted', 'clickElement'],
        );
        expect(
          accessibilityCalls.last.arguments,
          <String, dynamic>{'text': 'Send WhatsApp Bulk'},
        );
        expect(toolResponses.last['id'], 'new_click_2');
        expect(toolResponses.last['success'], isTrue);
      },
    );
  });
}
