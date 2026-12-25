import 'package:erode_superapp/services/chitti/chitti_consensus_orchestrator.dart';
import 'package:erode_superapp/services/chitti/chitti_model_provider.dart';
import 'package:erode_superapp/services/chitti/chitti_screen_loop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const accessibilityChannel = MethodChannel('com.allin1/accessibility');

  const models = <ChittiModel>[
    ChittiModel(
      id: 'groq',
      label: 'Groq Speed',
      endpoint: '',
      textModel: 'qwen/qwen3.8-27b',
      visionModel: '',
      envKeyName: '',
      prefsKeyName: '',
    ),
    ChittiModel(
      id: 'gemini',
      label: 'Gemini Reasoning',
      endpoint: '',
      textModel: 'gemini-3.8-flash',
      visionModel: '',
      envKeyName: '',
      prefsKeyName: '',
    ),
    ChittiModel(
      id: 'deepseek',
      label: 'DeepSeek Judge',
      endpoint: '',
      textModel: 'deepseek-flash',
      visionModel: '',
      envKeyName: '',
      prefsKeyName: '',
    ),
  ];

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(accessibilityChannel, null);
  });

  group('Voice intent -> Consensus plan -> Executor -> Verified result', () {
    test(
      'generates multi-model candidates, judges winner, converts to validated steps, executes via Accessibility, and verifies screen state after each step',
      () async {
        const voiceGoal = 'Open Chrome then search Erode superapp';
        final channelCalls = <MethodCall>[];
        var screenStage = 0;
        const screens = <String>[
          'Home Screen: Chrome WhatsApp Settings',
          'Chrome Browser: Search Box Address Bar',
          'Chrome Browser: Search Box Erode superapp Results',
        ];

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(accessibilityChannel, (call) async {
          channelCalls.add(call);
          switch (call.method) {
            case 'readScreen':
              return screens[screenStage.clamp(0, screens.length - 1)];
            case 'launchApp':
              screenStage = 1;
              return true;
            case 'inputText':
              screenStage = 2;
              return true;
            default:
              return true;
          }
        });

        final orchestrator = ChittiConsensusOrchestrator(
          models: models,
          generate: (model, task) async {
            expect(task, voiceGoal);
            if (model.id == 'groq') {
              return ChittiPlanCandidate.tryParse(
                model.id,
                '{"summary":"Open Chrome and type query",'
                '"steps":['
                '{"action":"launch_app","target":"Chrome"},'
                '{"action":"type","target":"Search Box","text":"Erode superapp"}'
                ']}',
              );
            }
            if (model.id == 'gemini') {
              return ChittiPlanCandidate.tryParse(
                model.id,
                '{"summary":"Open Chrome then search Erode superapp",'
                '"steps":['
                '{"action":"launch_app","target":"Chrome"},'
                '{"action":"type","target":"Search Box","text":"Erode superapp"}'
                '],"confidence":0.95}',
              );
            }
            return null;
          },
          judge: (task, candidates) async {
            expect(task, voiceGoal);
            expect(candidates, hasLength(2));
            return ChittiConsensusDecision(
              plan: candidates.last,
              reason: 'Highest confidence matching user goal',
              score: 0.95,
            );
          },
          execute: (plan) async {
            final validatedSteps =
                ChittiConsensusOrchestrator.toExecutableSteps(plan);
            expect(validatedSteps, isNotNull);
            expect(validatedSteps, hasLength(2));
            return ChittiScreenLoop.executePlanSteps(
              validatedSteps!,
              goal: voiceGoal,
            );
          },
        );

        final consensusResult =
            await orchestrator.run<ChittiLoopResult>(voiceGoal);
        final loopResult = consensusResult.execution;

        expect(consensusResult.decision.plan.modelId, 'gemini');
        expect(loopResult.ending, ChittiLoopEnding.goalReached);
        expect(loopResult.stepsTaken, 2);
        expect(
          loopResult.transcript,
          <String>['launch_app Chrome', 'type Search Box'],
        );

        // Verify exact Accessibility sequence:
        // readScreen -> launchApp -> readScreen (post-step verify)
        // -> readScreen -> inputText -> readScreen (post-step verify)
        expect(
          channelCalls.map((c) => c.method).toList(),
          <String>[
            'readScreen',
            'launchApp',
            'readScreen',
            'readScreen',
            'inputText',
            'readScreen',
          ],
        );
        expect(
          channelCalls[1].arguments,
          <String, dynamic>{'label': 'Chrome'},
        );
        expect(
          channelCalls[4].arguments,
          <String, dynamic>{'label': 'Search Box', 'text': 'Erode superapp'},
        );
      },
    );

    test(
      'stops immediately at safety gate when a selected plan step requires confirmation',
      () async {
        final executed = <String>[];
        var readCount = 0;

        const plan = ChittiPlanCandidate(
          modelId: 'gemini',
          summary: 'Open cart then pay',
          steps: <String>[
            'click Cart',
            'click Pay Now',
          ],
        );
        final steps = ChittiConsensusOrchestrator.toExecutableSteps(plan);
        expect(steps, isNotNull);
        expect(steps, hasLength(2));

        final result = await ChittiScreenLoop.executePlanSteps(
          steps!,
          goal: 'Open cart then pay',
          readScreenForTest: () async {
            readCount++;
            return readCount <= 1
                ? 'Home: Cart Orders'
                : 'Checkout UPI: Pay Now ₹500';
          },
          performStepForTest: (step) async {
            executed.add('${step.action}:${step.target}');
            return true;
          },
        );

        expect(result.ending, ChittiLoopEnding.awaitingConfirmation);
        expect(result.stepsTaken, 1);
        expect(executed, <String>['click:Cart']);
        expect(result.pendingStep?.action, 'click');
        expect(result.pendingStep?.target, 'Pay Now');
        expect(result.pendingReason, isNotEmpty);
      },
    );

    test(
      'stops immediately on mid-plan action failure and skips remaining steps',
      () async {
        final executed = <String>[];

        const plan = ChittiPlanCandidate(
          modelId: 'groq',
          summary: 'Click Orders then Export then Share',
          steps: <String>[
            'click Orders',
            'click MissingButton',
            'scroll down',
          ],
        );
        final steps = ChittiConsensusOrchestrator.toExecutableSteps(plan);
        expect(steps, hasLength(3));

        final result = await ChittiScreenLoop.executePlanSteps(
          steps!,
          goal: 'Open orders then export',
          readScreenForTest: () async => 'Admin Orders Screen',
          performStepForTest: (step) async {
            executed.add('${step.action}:${step.target}');
            return step.target != 'MissingButton';
          },
        );

        expect(result.ending, ChittiLoopEnding.actionFailed);
        expect(result.stepsTaken, 2);
        expect(executed, <String>['click:Orders', 'click:MissingButton']);
      },
    );

    test(
      'rejects plans containing unvalidated or unsupported actions (fail-closed)',
      () {
        const unsafePlan = ChittiPlanCandidate(
          modelId: 'groq',
          summary: 'Run arbitrary shell command',
          steps: <String>[
            '{"action":"delete_database","target":"all"}',
          ],
        );
        expect(
          ChittiConsensusOrchestrator.toExecutableSteps(unsafePlan),
          isNull,
        );
      },
    );
  });
}
