import 'dart:async';
import 'dart:io';

import 'package:erode_superapp/services/chitti/chitti_orchestrator_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDir;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('chitti_orch_test');
    Hive.init(tempDir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      switch (call.method) {
        case 'getApplicationDocumentsDirectory':
        case 'getApplicationSupportDirectory':
        case 'getTemporaryDirectory':
          return tempDir.path;
        default:
          return null;
      }
    });
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('ChittiOrchestratorService', () {
    test('dispatches up to 4 parallel AI agents and queues overflow', () async {
      final orch = ChittiOrchestratorService.forTesting();
      final gates = List<Completer<String>>.generate(
        5,
        (_) => Completer<String>(),
      );

      final s1 = await orch.dispatch(
        goal: 'Task 1',
        kind: ChittiSubAgentKind.ai,
        runner: (_, __) => gates[0].future,
      );
      final s2 = await orch.dispatch(
        goal: 'Task 2',
        kind: ChittiSubAgentKind.ai,
        runner: (_, __) => gates[1].future,
      );
      final s3 = await orch.dispatch(
        goal: 'Task 3',
        kind: ChittiSubAgentKind.ai,
        runner: (_, __) => gates[2].future,
      );
      final s4 = await orch.dispatch(
        goal: 'Task 4',
        kind: ChittiSubAgentKind.ai,
        runner: (_, __) => gates[3].future,
      );
      final s5 = await orch.dispatch(
        goal: 'Task 5',
        kind: ChittiSubAgentKind.ai,
        runner: (_, __) => gates[4].future,
      );

      expect([s1, s2, s3, s4], [1, 2, 3, 4]);
      expect(s5, 0);
      expect(orch.activeCount, 4);
      expect(orch.overflowQueueLength, 1);

      gates[0].complete('Done 1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(orch.overflowQueueLength, 0);
      expect(orch.slots[0].goal, 'Task 5');

      for (var i = 1; i < gates.length; i++) {
        gates[i].complete('Done ${i + 1}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(orch.activeCount, 0);
    });

    test('reports the real slot when a queued task starts', () async {
      final orch = ChittiOrchestratorService.forTesting();
      final gates = List<Completer<String>>.generate(
        5,
        (_) => Completer<String>(),
      );
      var assignedSlot = 0;

      for (var i = 0; i < 4; i++) {
        await orch.dispatch(
          goal: 'Busy ${i + 1}',
          kind: ChittiSubAgentKind.ai,
          runner: (_, __) => gates[i].future,
        );
      }
      expect(
        await orch.dispatch(
          goal: 'Queued UI task',
          kind: ChittiSubAgentKind.uiAutomation,
          onAssigned: (slot) => assignedSlot = slot,
          runner: (_, __) => gates[4].future,
        ),
        0,
      );
      expect(assignedSlot, 0);

      gates[0].complete('free slot');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(assignedSlot, 1);

      for (final gate in gates.skip(1)) {
        gate.complete('done');
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    test('serializes uiAutomation tasks with screen lock', () async {
      final orch = ChittiOrchestratorService.forTesting();
      final events = <String>[];
      final firstGate = Completer<void>();

      await orch.dispatch(
        goal: 'UI A',
        kind: ChittiSubAgentKind.uiAutomation,
        runner: (_, __) async {
          events.add('A_start');
          await firstGate.future;
          events.add('A_end');
          return 'UI A done';
        },
      );
      await orch.dispatch(
        goal: 'UI B',
        kind: ChittiSubAgentKind.uiAutomation,
        runner: (_, __) async {
          events.add('B_start');
          events.add('B_end');
          return 'UI B done';
        },
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(events, ['A_start']);

      firstGate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(events, ['A_start', 'A_end', 'B_start', 'B_end']);
    });

    test('supports stopAgent and approveAgent workflows', () async {
      final orch = ChittiOrchestratorService.forTesting();
      final blocker = Completer<String>();

      final slot1 = await orch.dispatch(
        goal: 'Long AI task',
        kind: ChittiSubAgentKind.ai,
        runner: (isCancelled, _) async {
          final res = await blocker.future;
          return isCancelled() ? 'ignored' : res;
        },
      );
      expect(orch.stopAgent(slot1), isTrue);
      expect(orch.slots[slot1 - 1].status, ChittiSubAgentStatus.cancelled);
      blocker.complete('late');

      final slot2 = await orch.dispatch(
        goal: 'Needs approval',
        kind: ChittiSubAgentKind.bridge,
        runner: (_, __) => Completer<String>().future,
      );
      orch.markWaitingApproval(
        slot: slot2,
        reason: 'Confirm action',
        onApprove: () async => 'Executed after approval',
      );
      expect(orch.waitingApprovalCount, 1);
      expect(await orch.approveAgent(slot2), isTrue);
      expect(orch.slots[slot2 - 1].status, ChittiSubAgentStatus.completed);
      expect(orch.slots[slot2 - 1].result, 'Executed after approval');

      final summary = orch.statusSummary();
      expect(summary, contains('Agent 1'));
      expect(summary, contains('Agent 2'));
    });

    test('shares conversation context and routes related follow-ups', () async {
      final orch = ChittiOrchestratorService.forTesting();
      final gate = Completer<String>();
      await orch.dispatch(
        goal: 'Send the product image to WhatsApp customer',
        kind: ChittiSubAgentKind.whatsapp,
        runner: (_, __) => gate.future,
      );

      orch.recordConversationTurn(
          'Send the product image to WhatsApp customer');
      orch.recordConversationTurn('Use the same customer and add the price');

      final related = orch.relatedActiveTasks(
        'send the price to the WhatsApp customer',
      );
      expect(related, hasLength(1));
      expect(orch.sharedContextFor('send the price'),
          contains('Recent Chitti turns'));
      expect(orch.sharedContextFor('send the price'), contains('Agent 1'));

      gate.complete('done');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    test('keeps the latest UI automation goal as a continuation anchor',
        () async {
      final orch = ChittiOrchestratorService.forTesting();
      final gate = Completer<String>();
      await orch.dispatch(
        goal: 'Open Chrome and search the product',
        kind: ChittiSubAgentKind.uiAutomation,
        runner: (_, __) => gate.future,
      );

      expect(
        orch.latestUiAutomationGoal,
        'Open Chrome and search the product',
      );
      gate.complete('done');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        orch.latestUiAutomationGoal,
        'Open Chrome and search the product',
      );
    });
  });
}
