// lib/services/chitti/chitti_orchestrator_service.dart
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'chitti_knowledge_graph_service.dart';
import 'chitti_screen_loop.dart';
import 'windows_uia_bridge.dart';

/// Lifecycle states for each sub-agent slot managed by [ChittiOrchestratorService].
enum ChittiSubAgentStatus {
  idle,
  queued,
  running,
  waitingApproval,
  completed,
  failed,
  cancelled,
}

/// Kind of work a sub-agent runs. Tasks of kind [uiAutomation] are serialized
/// through a screen lock so two agents never tap the phone UI at the same time.
enum ChittiSubAgentKind {
  ai,
  bridge,
  uiAutomation,
  call,
  whatsapp,
}

/// Immutable snapshot of one sub-agent slot for UI, voice summaries, and Hive.
@immutable
class ChittiSubAgentTask {
  const ChittiSubAgentTask({
    required this.slot,
    required this.taskId,
    required this.goal,
    required this.kind,
    required this.status,
    required this.updatedAt,
    this.lastUpdate = '',
    this.result = '',
    this.error = '',
    this.needsScreenLock = false,
  });

  final int slot; // 1..4
  final String taskId;
  final String goal;
  final ChittiSubAgentKind kind;
  final ChittiSubAgentStatus status;
  final DateTime updatedAt;
  final String lastUpdate;
  final String result;
  final String error;
  final bool needsScreenLock;

  bool get isActive =>
      status == ChittiSubAgentStatus.queued ||
      status == ChittiSubAgentStatus.running ||
      status == ChittiSubAgentStatus.waitingApproval;

  ChittiSubAgentTask copyWith({
    String? taskId,
    String? goal,
    ChittiSubAgentKind? kind,
    ChittiSubAgentStatus? status,
    DateTime? updatedAt,
    String? lastUpdate,
    String? result,
    String? error,
    bool? needsScreenLock,
  }) {
    return ChittiSubAgentTask(
      slot: slot,
      taskId: taskId ?? this.taskId,
      goal: goal ?? this.goal,
      kind: kind ?? this.kind,
      status: status ?? this.status,
      updatedAt: updatedAt ?? this.updatedAt,
      lastUpdate: lastUpdate ?? this.lastUpdate,
      result: result ?? this.result,
      error: error ?? this.error,
      needsScreenLock: needsScreenLock ?? this.needsScreenLock,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'slot': slot,
        'taskId': taskId,
        'goal': goal,
        'kind': kind.name,
        'status': status.name,
        'updatedAt': updatedAt.toIso8601String(),
        'lastUpdate': lastUpdate,
        'result': result,
        'error': error,
        'needsScreenLock': needsScreenLock,
      };

  factory ChittiSubAgentTask.fromMap(Map<dynamic, dynamic> map) {
    final slotRaw = map['slot'];
    final slot = slotRaw is int ? slotRaw : 1;
    final kindName = (map['kind'] ?? 'ai').toString();
    final statusName = (map['status'] ?? 'idle').toString();
    final kind = ChittiSubAgentKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => ChittiSubAgentKind.ai,
    );
    var status = ChittiSubAgentStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => ChittiSubAgentStatus.idle,
    );
    // Process restart cannot resume an in-flight isolate closure automatically.
    if (status == ChittiSubAgentStatus.running ||
        status == ChittiSubAgentStatus.queued) {
      status = ChittiSubAgentStatus.failed;
    }
    return ChittiSubAgentTask(
      slot: slot,
      taskId: (map['taskId'] ?? '').toString(),
      goal: (map['goal'] ?? '').toString(),
      kind: kind,
      status: status,
      updatedAt: DateTime.tryParse((map['updatedAt'] ?? '').toString()) ??
          DateTime.now(),
      lastUpdate: (map['lastUpdate'] ?? '').toString(),
      result: (map['result'] ?? '').toString(),
      error: status == ChittiSubAgentStatus.failed &&
              (map['error'] ?? '').toString().isEmpty
          ? 'Interrupted before completion (app restarted)'
          : (map['error'] ?? '').toString(),
      needsScreenLock: map['needsScreenLock'] == true,
    );
  }
}

/// Callback executed by a sub-agent slot. Returns a concise human-readable
/// summary string, or throws on failure.
typedef ChittiSubAgentRunner = Future<String> Function(
  bool Function() isCancelled,
  void Function(String update) reportProgress,
);

/// Optional approval callback run when the admin approves a waiting sub-agent.
typedef ChittiApprovalHandler = Future<String> Function();

/// Background 4-sub-agent orchestrator for Chitti.
///
/// - Main chat/voice never blocks waiting for a task to finish.
/// - Up to [maxAgents] (4) sub-agents run concurrently for AI/API/bridge work.
/// - UI/Accessibility tasks share a single phone screen and are serialized
///   through an async FIFO screen lock so agents never collide.
class ChittiOrchestratorService extends ChangeNotifier {
  ChittiOrchestratorService._();

  static final ChittiOrchestratorService instance =
      ChittiOrchestratorService._();

  /// Creates an isolated instance for unit tests.
  @visibleForTesting
  ChittiOrchestratorService.forTesting({bool enablePersistence = false})
      : _enablePersistence = enablePersistence;

  static const int maxAgents = 4;
  static const String _hiveBoxName = 'chitti_orchestrator_state';

  bool _enablePersistence = true;
  bool _initialized = false;
  Box<dynamic>? _box;

  final List<ChittiSubAgentTask> _slots = List<ChittiSubAgentTask>.generate(
    maxAgents,
    (index) => ChittiSubAgentTask(
      slot: index + 1,
      taskId: '',
      goal: '',
      kind: ChittiSubAgentKind.ai,
      status: ChittiSubAgentStatus.idle,
      updatedAt: DateTime.now(),
    ),
  );

  final Map<int, bool> _cancelledFlags = <int, bool>{};
  final Map<int, ChittiApprovalHandler> _approvalHandlers =
      <int, ChittiApprovalHandler>{};
  final List<_PendingDispatch> _overflowQueue = <_PendingDispatch>[];

  // Shared conversation memory. Every voice/chat entry point records here so
  // a new command can be related to work already running in another slot.
  final List<String> _conversationTurns = <String>[];

  // Serializes UI/Accessibility actions so only one agent touches the screen.
  Future<void> _screenLockChain = Future<void>.value();

  bool get isWindowsDesktop =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  Future<WindowsUiaWindowSnapshot> readDesktopScreenSnapshot({
    String titleContains = '',
  }) =>
      WindowsUiaBridge.instance.readWindow(titleContains: titleContains);

  /// Dispatches a screen-locked desktop automation task through UIA when
  /// running on Windows, or falls back to the standard screen loop elsewhere.
  Future<int> dispatchDesktopUiaTask({
    required String goal,
    void Function(int slot)? onAssigned,
  }) =>
      dispatch(
        goal: goal,
        kind: ChittiSubAgentKind.uiAutomation,
        needsScreenLock: true,
        onAssigned: onAssigned,
        runner: (isCancelled, reportProgress) async {
          if (isWindowsDesktop) {
            reportProgress('Reading desktop UIA tree for "$goal"...');
            if (goal.trim().toLowerCase() == 'phase0_calculator_proof') {
              final proof =
                  await WindowsUiaBridge.instance.runCalculatorTwoPlusTwoProof();
              return proof.passed
                  ? 'Phase-0 Calculator Proof PASSED (${proof.resultDisplay}, ${proof.elapsedMs}ms)'
                  : 'Phase-0 Calculator Proof FAILED: ${proof.error}';
            }
            final res = await ChittiScreenLoop.run(
              goal,
              isCancelled: isCancelled,
            );
            return res.summaryFor();
          }
          reportProgress('Running mobile Accessibility loop for "$goal"...');
          final res = await ChittiScreenLoop.run(
            goal,
            isCancelled: isCancelled,
          );
          return res.summaryFor();
        },
      );

  /// Unmodifiable snapshot of all 4 slots (index 0 = Agent 1 .. index 3 = Agent 4).
  List<ChittiSubAgentTask> get slots =>
      List<ChittiSubAgentTask>.unmodifiable(_slots);

  /// The most recently used UI-automation goal. This is the continuation
  /// anchor for voice/overlay commands after the original task completed.
  String? get latestUiAutomationGoal {
    final uiTasks = _slots
        .where(
          (task) =>
              task.kind == ChittiSubAgentKind.uiAutomation &&
              task.goal.trim().isNotEmpty,
        )
        .toList(growable: false);
    if (uiTasks.isEmpty) return null;
    uiTasks.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return uiTasks.first.goal;
  }

  int get activeCount => _slots.where((s) => s.isActive).length;

  int get waitingApprovalCount => _slots
      .where((s) => s.status == ChittiSubAgentStatus.waitingApproval)
      .length;

  /// Pending tasks waiting because all 4 slots are currently busy.
  int get overflowQueueLength => _overflowQueue.length;

  List<String> get conversationTurns =>
      List<String>.unmodifiable(_conversationTurns);

  /// Records the user's latest instruction for the shared Chitti workspace.
  /// This is deliberately bounded so prompt context cannot grow forever.
  void recordConversationTurn(String text) {
    final value = text.trim();
    if (value.isEmpty) return;
    _conversationTurns.add(value);
    if (_conversationTurns.length > 24) {
      _conversationTurns.removeRange(0, _conversationTurns.length - 24);
    }
    unawaited(_persist());
    notifyListeners();
  }

  /// Returns active work that shares meaningful words with [command].
  /// The caller can ask Chitti to continue that work instead of creating an
  /// unrelated plan for every new utterance.
  List<ChittiSubAgentTask> relatedActiveTasks(String command) {
    final tokens = _tokens(command);
    if (tokens.isEmpty) return const <ChittiSubAgentTask>[];
    return _slots.where((task) {
      if (!task.isActive) return false;
      final taskTokens = _tokens('${task.goal} ${task.lastUpdate}');
      return tokens.intersection(taskTokens).length >= 2;
    }).toList(growable: false);
  }

  /// Compact context for the model prompt and human status display.
  String sharedContextFor(String command) {
    final related = relatedActiveTasks(command);
    final recent = _conversationTurns.length > 6
        ? _conversationTurns.sublist(_conversationTurns.length - 6)
        : _conversationTurns;
    final lines = <String>[];
    if (recent.isNotEmpty) {
      lines.add('Recent Chitti turns: ${recent.join(' | ')}');
    }
    if (related.isNotEmpty) {
      lines.add(
        'Related active work: ${related.map((t) => 'Agent ${t.slot}: ${t.goal}').join(' | ')}',
      );
    }
    return lines.join('\n');
  }

  /// Restores persisted slot snapshots from Hive (safe to call multiple times).
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    if (!_enablePersistence) return;
    try {
      _box = await Hive.openBox<dynamic>(_hiveBoxName);
      final saved = _box?.get('slots');
      if (saved is List) {
        for (final item in saved.whereType<Map<dynamic, dynamic>>()) {
          final parsed = ChittiSubAgentTask.fromMap(item);
          if (parsed.slot >= 1 && parsed.slot <= maxAgents) {
            _slots[parsed.slot - 1] = parsed;
          }
        }
        notifyListeners();
      }
      final savedTurns = _box?.get('conversationTurns');
      if (savedTurns is List) {
        _conversationTurns
          ..clear()
          ..addAll(savedTurns.whereType<String>().take(24));
      }
    } catch (e) {
      debugPrint('[ChittiOrchestrator] Hive init failed: $e');
    }
  }

  /// Dispatches a task to the first free sub-agent slot (or queues it if all 4
  /// slots are busy). Returns the assigned slot number (1..4), or 0 if queued
  /// in the overflow queue.
  Future<int> dispatch({
    required String goal,
    required ChittiSubAgentKind kind,
    required ChittiSubAgentRunner runner,
    bool needsScreenLock = false,
    void Function(int slot)? onAssigned,
  }) async {
    await init();
    final taskId = 'ag_${DateTime.now().microsecondsSinceEpoch}';
    final req = _PendingDispatch(
      taskId: taskId,
      goal: goal.trim(),
      kind: kind,
      runner: runner,
      needsScreenLock:
          needsScreenLock || kind == ChittiSubAgentKind.uiAutomation,
      onAssigned: onAssigned,
    );
    // Keep a compact episodic link so a later command can retrieve the
    // relevant task neighbourhood. This is bounded Hive retrieval memory,
    // never model training and never a transcript store.
    if (req.goal.isNotEmpty && req.goal.length <= 240) {
      unawaited(_rememberEpisodeBestEffort(req.goal, kind));
    }

    final freeIndex = _findFreeSlotIndex();
    if (freeIndex == -1) {
      _overflowQueue.add(req);
      notifyListeners();
      return 0;
    }

    _startInSlot(freeIndex, req);
    return freeIndex + 1;
  }

  Future<void> _rememberEpisodeBestEffort(
    String goal,
    ChittiSubAgentKind kind,
  ) async {
    try {
      await ChittiKnowledgeGraphService.instance.rememberEpisode(
        label: goal,
        description: '${kind.name} task: $goal',
        type: 'task',
      );
    } catch (error) {
      // Runtime memory is supplementary. Missing platform storage must never
      // break dispatch, especially in headless tests or startup races.
      debugPrint('[ChittiOrchestrator] graph memory skipped: $error');
    }
  }

  /// Marks a slot as waiting for explicit admin approval before continuing.
  void markWaitingApproval({
    required int slot,
    required String reason,
    ChittiApprovalHandler? onApprove,
  }) {
    if (slot < 1 || slot > maxAgents) return;
    final idx = slot - 1;
    _slots[idx] = _slots[idx].copyWith(
      status: ChittiSubAgentStatus.waitingApproval,
      lastUpdate: reason,
      updatedAt: DateTime.now(),
    );
    if (onApprove != null) {
      _approvalHandlers[slot] = onApprove;
    }
    notifyListeners();
    unawaited(_persist());
  }

  /// Approves a slot currently in [ChittiSubAgentStatus.waitingApproval].
  Future<bool> approveAgent(int slot) async {
    if (slot < 1 || slot > maxAgents) return false;
    final idx = slot - 1;
    final current = _slots[idx];
    if (current.status != ChittiSubAgentStatus.waitingApproval) return false;

    final handler = _approvalHandlers.remove(slot);
    if (handler == null) {
      _slots[idx] = current.copyWith(
        status: ChittiSubAgentStatus.completed,
        lastUpdate: 'Approved by admin',
        updatedAt: DateTime.now(),
      );
      notifyListeners();
      unawaited(_persist());
      _drainOverflow();
      return true;
    }

    _slots[idx] = current.copyWith(
      status: ChittiSubAgentStatus.running,
      lastUpdate: 'Approved — executing...',
      updatedAt: DateTime.now(),
    );
    notifyListeners();
    unawaited(_persist());

    try {
      final outcome = await (current.needsScreenLock
          ? _withScreenLock(handler)
          : handler());
      // A screen-loop approval handler may immediately pause again at the
      // next sensitive step. Preserve that waiting state instead of marking
      // the whole multi-step task completed here.
      if (_slots[idx].status == ChittiSubAgentStatus.waitingApproval) {
        notifyListeners();
        unawaited(_persist());
        return true;
      }
      _slots[idx] = _slots[idx].copyWith(
        status: ChittiSubAgentStatus.completed,
        result: outcome,
        lastUpdate: outcome,
        updatedAt: DateTime.now(),
      );
    } catch (e) {
      _slots[idx] = _slots[idx].copyWith(
        status: ChittiSubAgentStatus.failed,
        error: e.toString(),
        lastUpdate: 'Approval step failed: $e',
        updatedAt: DateTime.now(),
      );
    }
    notifyListeners();
    unawaited(_persist());
    _drainOverflow();
    return true;
  }

  /// Cancels an active sub-agent slot.
  bool stopAgent(int slot) {
    if (slot < 1 || slot > maxAgents) return false;
    final idx = slot - 1;
    final current = _slots[idx];
    if (!current.isActive) return false;
    _cancelledFlags[slot] = true;
    _approvalHandlers.remove(slot);
    _slots[idx] = current.copyWith(
      status: ChittiSubAgentStatus.cancelled,
      lastUpdate: 'Stopped by admin',
      updatedAt: DateTime.now(),
    );
    notifyListeners();
    unawaited(_persist());
    _drainOverflow();
    return true;
  }

  /// Returns a crisp, human-readable summary of all 4 sub-agents.
  String statusSummary() {
    final lines = <String>[];
    for (final s in _slots) {
      if (s.status == ChittiSubAgentStatus.idle) {
        lines.add('Agent ${s.slot}: Idle');
        continue;
      }
      final detail = s.lastUpdate.isNotEmpty
          ? s.lastUpdate
          : (s.result.isNotEmpty ? s.result : s.error);
      final trimmed =
          detail.length > 90 ? '${detail.substring(0, 90)}...' : detail;
      lines.add(
        'Agent ${s.slot} [${s.status.name}]: ${s.goal}'
        '${trimmed.isNotEmpty ? ' — $trimmed' : ''}',
      );
    }
    if (_overflowQueue.isNotEmpty) {
      lines.add('Queued behind busy agents: ${_overflowQueue.length}');
    }
    return lines.join('\n');
  }

  int _findFreeSlotIndex() {
    // Prefer truly idle slots first.
    for (var i = 0; i < _slots.length; i++) {
      if (_slots[i].status == ChittiSubAgentStatus.idle) return i;
    }
    // Then reuse the oldest finished/cancelled/failed slot.
    int? oldestIdx;
    DateTime? oldestTime;
    for (var i = 0; i < _slots.length; i++) {
      final s = _slots[i];
      if (!s.isActive) {
        if (oldestTime == null || s.updatedAt.isBefore(oldestTime)) {
          oldestTime = s.updatedAt;
          oldestIdx = i;
        }
      }
    }
    return oldestIdx ?? -1;
  }

  void _startInSlot(int index, _PendingDispatch req) {
    final slot = index + 1;
    req.onAssigned?.call(slot);
    _cancelledFlags[slot] = false;
    _approvalHandlers.remove(slot);
    _slots[index] = ChittiSubAgentTask(
      slot: slot,
      taskId: req.taskId,
      goal: req.goal,
      kind: req.kind,
      status: req.needsScreenLock
          ? ChittiSubAgentStatus.queued
          : ChittiSubAgentStatus.running,
      updatedAt: DateTime.now(),
      lastUpdate:
          req.needsScreenLock ? 'Waiting for screen lock...' : 'Started...',
      needsScreenLock: req.needsScreenLock,
    );
    notifyListeners();
    unawaited(_persist());

    bool isCancelled() => _cancelledFlags[slot] ?? false;

    void reportProgress(String update) {
      if (isCancelled()) return;
      _slots[index] = _slots[index].copyWith(
        status: ChittiSubAgentStatus.running,
        lastUpdate: update,
        updatedAt: DateTime.now(),
      );
      notifyListeners();
    }

    unawaited(
      Future<void>(() async {
        try {
          Future<String> runCore() async {
            if (isCancelled()) return 'Cancelled';
            reportProgress('Working on ${req.goal}');
            return req.runner(isCancelled, reportProgress);
          }

          final result = req.needsScreenLock
              ? await _withScreenLock(runCore)
              : await runCore();

          if (isCancelled()) return;
          // Runner may have placed this slot in waitingApproval itself.
          if (_slots[index].status == ChittiSubAgentStatus.waitingApproval) {
            return;
          }
          _slots[index] = _slots[index].copyWith(
            status: ChittiSubAgentStatus.completed,
            result: result,
            lastUpdate: result,
            updatedAt: DateTime.now(),
          );
        } catch (e) {
          if (isCancelled()) return;
          _slots[index] = _slots[index].copyWith(
            status: ChittiSubAgentStatus.failed,
            error: e.toString(),
            lastUpdate: 'Failed: $e',
            updatedAt: DateTime.now(),
          );
        } finally {
          notifyListeners();
          unawaited(_persist());
          _drainOverflow();
        }
      }),
    );
  }

  Future<T> _withScreenLock<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _screenLockChain = _screenLockChain.then((_) async {
      try {
        final value = await action();
        if (!completer.isCompleted) completer.complete(value);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  void _drainOverflow() {
    while (_overflowQueue.isNotEmpty) {
      final freeIdx = _findFreeSlotIndex();
      if (freeIdx == -1) return;
      final next = _overflowQueue.removeAt(0);
      _startInSlot(freeIdx, next);
    }
  }

  Future<void> _persist() async {
    if (!_enablePersistence) return;
    try {
      _box ??= await Hive.openBox<dynamic>(_hiveBoxName);
      await _box?.put('slots', _slots.map((s) => s.toMap()).toList());
      await _box?.put('conversationTurns', _conversationTurns.toList());
    } catch (e) {
      debugPrint('[ChittiOrchestrator] Hive persist failed: $e');
    }
  }

  Set<String> _tokens(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9\u0B80-\u0BFF]+'))
      .where((word) => word.length >= 3)
      .toSet();
}

class _PendingDispatch {
  const _PendingDispatch({
    required this.taskId,
    required this.goal,
    required this.kind,
    required this.runner,
    required this.needsScreenLock,
    this.onAssigned,
  });

  final String taskId;
  final String goal;
  final ChittiSubAgentKind kind;
  final ChittiSubAgentRunner runner;
  final bool needsScreenLock;
  final void Function(int slot)? onAssigned;
}
