import 'dart:convert';

import 'chitti_model_provider.dart';
import 'chitti_screen_loop.dart';

/// A bounded, structured proposal from one planning model.
class ChittiPlanCandidate {
  const ChittiPlanCandidate({
    required this.modelId,
    required this.summary,
    required this.steps,
    this.risks = const <String>[],
    this.confidence = 0,
  });

  final String modelId;
  final String summary;
  final List<String> steps;
  final List<String> risks;
  final double confidence;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'modelId': modelId,
        'summary': summary,
        'steps': steps,
        'risks': risks,
        'confidence': confidence,
      };

  static ChittiPlanCandidate? tryParse(String modelId, String raw) {
    try {
      var body = raw.trim();
      final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)\s*```');
      final fenced = fence.firstMatch(body);
      if (fenced != null) body = fenced.group(1)!.trim();
      if (!body.startsWith('{')) {
        final start = body.indexOf('{');
        final end = body.lastIndexOf('}');
        if (start == -1 || end <= start) return null;
        body = body.substring(start, end + 1);
      }
      final value = jsonDecode(body);
      if (value is! Map<String, dynamic>) return null;
      final summary = value['summary']?.toString().trim() ?? '';
      final rawSteps = value['steps'];
      if (summary.isEmpty || rawSteps is! List || rawSteps.isEmpty) return null;
      return ChittiPlanCandidate(
        modelId: modelId,
        summary: summary,
        steps: rawSteps
            .map((e) => e is Map ? jsonEncode(e) : e.toString())
            .toList(growable: false),
        risks: (value['risks'] is List)
            ? (value['risks'] as List)
                .map((e) => e.toString())
                .toList(growable: false)
            : const <String>[],
        confidence: (value['confidence'] as num?)?.toDouble() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

class ChittiConsensusDecision {
  const ChittiConsensusDecision({
    required this.plan,
    required this.reason,
    this.score = 0,
  });

  final ChittiPlanCandidate plan;
  final String reason;
  final double score;
}

class ChittiConsensusResult<T> {
  const ChittiConsensusResult({
    required this.decision,
    required this.execution,
    required this.candidates,
  });

  final ChittiConsensusDecision decision;
  final T execution;
  final List<ChittiPlanCandidate> candidates;
}

typedef ChittiPlanGenerator = Future<ChittiPlanCandidate?> Function(
  ChittiModel model,
  String task,
);

typedef ChittiPlanJudge = Future<ChittiConsensusDecision?> Function(
  String task,
  List<ChittiPlanCandidate> candidates,
);

typedef ChittiPlanExecutor<T> = Future<T> Function(ChittiPlanCandidate plan);

/// Runs consensus only for explicitly complex work.
///
/// This class is deliberately not wired into chat/UI routing. Callers decide
/// whether a task is complex, preserving the zero-network local fast-path.
class ChittiConsensusOrchestrator {
  const ChittiConsensusOrchestrator({
    required this.models,
    required this.generate,
    required this.judge,
    required this.execute,
    this.maxCandidates = 3,
  }) : assert(maxCandidates > 0, 'maxCandidates must be positive');

  final List<ChittiModel> models;
  final ChittiPlanGenerator generate;
  final ChittiPlanJudge judge;
  final ChittiPlanExecutor<dynamic> execute;
  final int maxCandidates;

  Future<ChittiConsensusResult<T>> run<T>(String task) async {
    final cleanTask = task.trim();
    if (cleanTask.isEmpty) throw ArgumentError.value(task, 'task');
    final ids = <String>{};
    final selectedModels = models.where((m) => ids.add(m.id)).take(maxCandidates);
    final proposals = await Future.wait(selectedModels.map((model) async {
      try {
        final candidate = await generate(model, cleanTask)
            .timeout(const Duration(seconds: 6));
        if (candidate == null || candidate.modelId != model.id ||
            candidate.summary.trim().isEmpty || candidate.steps.isEmpty ||
            candidate.steps.length > 8 ||
            candidate.steps.any((s) => s.trim().isEmpty || s.length > 300)) {
          return null;
        }
        return candidate;
      } on Exception {
        return null;
      }
    }),);
    final candidates = proposals.whereType<ChittiPlanCandidate>().toList();
    if (candidates.isEmpty) {
      throw StateError('No valid consensus plan was produced.');
    }
    final decision = await judge(cleanTask, List.unmodifiable(candidates));
    if (decision == null || !candidates.contains(decision.plan)) {
      throw StateError('Consensus judge did not select a valid plan.');
    }
    final value = await execute(decision.plan);
    return ChittiConsensusResult<T>(
      decision: decision,
      execution: value as T,
      candidates: List.unmodifiable(candidates),
    );
  }

  static const Set<String> _allowedActions = <String>{
    'click',
    'type',
    'scroll',
    'go_back',
    'go_home',
    'launch_app',
  };

  /// Converts a judge-selected [ChittiPlanCandidate] into validated
  /// [ChittiScreenStep]s. Returns `null` if any step is unparsable, uses an
  /// unapproved action, or is missing required parameters (fail-closed).
  static List<ChittiScreenStep>? toExecutableSteps(ChittiPlanCandidate plan) {
    if (plan.steps.isEmpty || plan.steps.length > ChittiScreenLoop.kMaxSteps) {
      return null;
    }
    final out = <ChittiScreenStep>[];
    for (final raw in plan.steps) {
      final step = _parseValidatedStep(raw);
      if (step == null) return null;
      out.add(step);
    }
    return List<ChittiScreenStep>.unmodifiable(out);
  }

  static ChittiScreenStep? _parseValidatedStep(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // 1. Structured JSON step object: {"action":"click","target":"Orders",...}
    if (trimmed.startsWith('{')) {
      final parsed = ChittiScreenStep.parse(trimmed);
      if (parsed == null || parsed.done) return null;
      return _validateStep(parsed);
    }

    // 2. Concise validated action string: "click Orders", "type Search: Erode",
    //    "scroll down", "launch_app WhatsApp", "go_back", "go_home".
    final lower = trimmed.toLowerCase();
    if (lower == 'go_back' || lower == 'go back' || lower == 'back') {
      return const ChittiScreenStep(action: 'go_back');
    }
    if (lower == 'go_home' || lower == 'go home' || lower == 'home') {
      return const ChittiScreenStep(action: 'go_home');
    }
    final scrollMatch =
        RegExp(r'^scroll(?:\s+(up|down))?$', caseSensitive: false)
            .firstMatch(trimmed);
    if (scrollMatch != null) {
      return ChittiScreenStep(
        action: 'scroll',
        target: (scrollMatch.group(1) ?? 'down').toLowerCase(),
      );
    }
    final launchMatch =
        RegExp(r'^(?:launch_app|launch|open)\s+(.+)$', caseSensitive: false)
            .firstMatch(trimmed);
    if (launchMatch != null) {
      return _validateStep(
        ChittiScreenStep(
          action: 'launch_app',
          target: launchMatch.group(1)!.trim(),
        ),
      );
    }
    final clickMatch =
        RegExp(r'^(?:click|tap|press)\s+(.+)$', caseSensitive: false)
            .firstMatch(trimmed);
    if (clickMatch != null) {
      return _validateStep(
        ChittiScreenStep(
          action: 'click',
          target: clickMatch.group(1)!.trim(),
        ),
      );
    }
    final typeMatch =
        RegExp(r'^(?:type|input)\s+([^:]+):\s*(.+)$', caseSensitive: false)
            .firstMatch(trimmed);
    if (typeMatch != null) {
      return _validateStep(
        ChittiScreenStep(
          action: 'type',
          target: typeMatch.group(1)!.trim(),
          text: typeMatch.group(2)!.trim(),
        ),
      );
    }
    return null;
  }

  static ChittiScreenStep? _validateStep(ChittiScreenStep step) {
    final normalizedAction = switch (step.action.trim().toLowerCase()) {
      'input' || 'inputtext' => 'type',
      'goback' => 'go_back',
      'gohome' => 'go_home',
      'launchapp' => 'launch_app',
      final other => other,
    };
    if (!_allowedActions.contains(normalizedAction)) return null;
    final target = step.target.trim();
    final text = step.text.trim();
    if ((normalizedAction == 'click' || normalizedAction == 'launch_app') &&
        target.isEmpty) {
      return null;
    }
    if (normalizedAction == 'type' && text.isEmpty) {
      return null;
    }
    return ChittiScreenStep(
      action: normalizedAction,
      target: normalizedAction == 'scroll' && target.isEmpty ? 'down' : target,
      text: text,
      say: step.say,
    );
  }
}
