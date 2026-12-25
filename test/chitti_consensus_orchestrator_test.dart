import 'package:erode_superapp/services/chitti/chitti_consensus_orchestrator.dart';
import 'package:erode_superapp/services/chitti/chitti_model_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const models = <ChittiModel>[
    ChittiModel(
      id: 'fast',
      label: 'Fast',
      endpoint: '',
      textModel: 'fast',
      visionModel: '',
      envKeyName: '',
      prefsKeyName: '',
    ),
    ChittiModel(
      id: 'reasoning',
      label: 'Reasoning',
      endpoint: '',
      textModel: 'deep',
      visionModel: '',
      envKeyName: '',
      prefsKeyName: '',
    ),
    ChittiModel(
      id: 'third',
      label: 'Third',
      endpoint: '',
      textModel: 'third',
      visionModel: '',
      envKeyName: '',
      prefsKeyName: '',
    ),
  ];

  test('collects bounded candidates, judges one, and executes only the winner',
      () async {
    final generated = <String>[];
    ChittiPlanCandidate? selected;
    var executions = 0;
    final orchestrator = ChittiConsensusOrchestrator(
      models: models,
      maxCandidates: 2,
      generate: (model, task) async {
        generated.add(model.id);
        return ChittiPlanCandidate(
          modelId: model.id,
          summary: '$task by ${model.id}',
          steps: <String>['inspect', 'act'],
        );
      },
      judge: (task, candidates) async {
        selected = candidates.last;
        return ChittiConsensusDecision(
          plan: selected!,
          reason: 'best fit',
          score: .9,
        );
      },
      execute: (plan) async {
        executions++;
        return plan.modelId;
      },
    );
    final result = await orchestrator.run<String>('complex task');
    expect(generated, <String>['fast', 'reasoning']);
    expect(result.execution, 'reasoning');
    expect(executions, 1);
  });

  test('rejects invalid or empty plans before judging', () async {
    var judged = false;
    final orchestrator = ChittiConsensusOrchestrator(
      models: models,
      generate: (model, task) async => null,
      judge: (task, candidates) async {
        judged = true;
        return null;
      },
      execute: (plan) async => true,
    );
    expect(
      () => orchestrator.run<bool>('task'),
      throwsStateError,
    );
    await Future<void>.delayed(Duration.zero);
    expect(judged, isFalse);
  });

  test('does not execute a plan returned by the judge from outside the set',
      () async {
    const outsider = ChittiPlanCandidate(
      modelId: 'outsider',
      summary: 'bad',
      steps: <String>['bad'],
    );
    final orchestrator = ChittiConsensusOrchestrator(
      models: models,
      generate: (model, task) async => ChittiPlanCandidate(
        modelId: model.id,
        summary: 'ok',
        steps: <String>['safe'],
      ),
      judge: (task, candidates) async =>
          const ChittiConsensusDecision(plan: outsider, reason: 'invalid'),
      execute: (plan) async => true,
    );
    expect(() => orchestrator.run<bool>('task'), throwsStateError);
  });

  test('parses only structured plans with required steps', () {
    expect(ChittiPlanCandidate.tryParse('qwen', '{"summary":"x"}'), isNull);
    final plan = ChittiPlanCandidate.tryParse(
      'qwen',
      '{"summary":"x","steps":["a"],"confidence":0.8}',
    );
    expect(plan!.modelId, 'qwen');
    expect(plan.confidence, .8);
  });
}
