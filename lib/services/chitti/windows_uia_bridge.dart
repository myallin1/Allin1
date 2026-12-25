import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'chitti_screen_agent.dart';
import 'chitti_tool_registry.dart';

/// Represents a single node returned by Windows UI Automation (`IUIAutomation`).
@immutable
class WindowsUiaElement {
  const WindowsUiaElement({
    required this.name,
    required this.automationId,
    required this.controlType,
    required this.value,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.enabled,
    required this.offscreen,
  });

  factory WindowsUiaElement.fromMap(Map<Object?, Object?> map) {
    return WindowsUiaElement(
      name: (map['name'] as String?) ?? '',
      automationId: (map['automationId'] as String?) ?? '',
      controlType: (map['controlType'] as String?) ?? 'Control',
      value: (map['value'] as String?) ?? '',
      left: (map['left'] as num?)?.toInt() ?? 0,
      top: (map['top'] as num?)?.toInt() ?? 0,
      right: (map['right'] as num?)?.toInt() ?? 0,
      bottom: (map['bottom'] as num?)?.toInt() ?? 0,
      enabled: map['enabled'] == true,
      offscreen: map['offscreen'] == true,
    );
  }

  final String name;
  final String automationId;
  final String controlType;
  final String value;
  final int left;
  final int top;
  final int right;
  final int bottom;
  final bool enabled;
  final bool offscreen;

  int get centerX => (left + right) ~/ 2;
  int get centerY => (top + bottom) ~/ 2;
  bool get hasValidBounds => right > left && bottom > top;
  bool get hasTextOrId =>
      name.trim().isNotEmpty ||
      automationId.trim().isNotEmpty ||
      value.trim().isNotEmpty;
}

/// Read-only snapshot of a Windows top-level window's UI Automation tree.
@immutable
class WindowsUiaWindowSnapshot {
  const WindowsUiaWindowSnapshot({
    required this.found,
    required this.elevated,
    required this.hwnd,
    required this.pid,
    required this.title,
    required this.processName,
    required this.error,
    required this.elements,
    this.screenWidth = 0,
    this.screenHeight = 0,
  });

  factory WindowsUiaWindowSnapshot.fromMap(Map<Object?, Object?> map) {
    final rawList = map['elements'] as List<Object?>? ?? const <Object?>[];
    return WindowsUiaWindowSnapshot(
      found: map['found'] == true,
      elevated: map['elevated'] == true,
      hwnd: (map['hwnd'] as num?)?.toInt() ?? 0,
      pid: (map['pid'] as num?)?.toInt() ?? 0,
      title: (map['title'] as String?) ?? '',
      processName: (map['processName'] as String?) ?? '',
      error: (map['error'] as String?) ?? '',
      screenWidth: (map['screenWidth'] as num?)?.toInt() ?? 0,
      screenHeight: (map['screenHeight'] as num?)?.toInt() ?? 0,
      elements: rawList
          .whereType<Map<Object?, Object?>>()
          .map(WindowsUiaElement.fromMap)
          .toList(growable: false),
    );
  }

  final bool found;
  final bool elevated;
  final int hwnd;
  final int pid;
  final String title;
  final String processName;
  final String error;
  final int screenWidth;
  final int screenHeight;
  final List<WindowsUiaElement> elements;

  /// True when a window was found, yet exposes fewer than 3 visible labelled
  /// controls — typical for sparse Electron / canvas / game surfaces that need
  /// OCR or Vision fallback rather than UIA alone.
  bool get isTreeSparse =>
      found &&
      elements.where((e) => !e.offscreen && e.hasTextOrId).length < 3;

  String plainTextSummary() {
    final buf = StringBuffer();
    if (title.isNotEmpty) buf.writeln('Window: $title ($processName)');
    for (final e in elements) {
      if (e.offscreen) continue;
      final label = e.name.isNotEmpty ? e.name : e.automationId;
      if (label.isEmpty && e.value.isEmpty) continue;
      buf.writeln('${e.controlType}: $label ${e.value}'.trim());
    }
    return buf.toString();
  }
}

/// Match returned by `remote_read/findElement`.
@immutable
class WindowsUiaMatch {
  const WindowsUiaMatch({
    required this.found,
    required this.elevated,
    required this.hwnd,
    required this.pid,
    required this.windowTitle,
    required this.processName,
    required this.error,
    required this.centerX,
    required this.centerY,
    required this.element,
  });

  factory WindowsUiaMatch.fromMap(Map<Object?, Object?> map) {
    final rawElem = map['element'] as Map<Object?, Object?>?;
    return WindowsUiaMatch(
      found: map['found'] == true,
      elevated: map['elevated'] == true,
      hwnd: (map['hwnd'] as num?)?.toInt() ?? 0,
      pid: (map['pid'] as num?)?.toInt() ?? 0,
      windowTitle: (map['windowTitle'] as String?) ?? '',
      processName: (map['processName'] as String?) ?? '',
      error: (map['error'] as String?) ?? '',
      centerX: (map['centerX'] as num?)?.toInt() ?? 0,
      centerY: (map['centerY'] as num?)?.toInt() ?? 0,
      element: rawElem != null
          ? WindowsUiaElement.fromMap(rawElem)
          : const WindowsUiaElement(
              name: '',
              automationId: '',
              controlType: 'Control',
              value: '',
              left: 0,
              top: 0,
              right: 0,
              bottom: 0,
              enabled: false,
              offscreen: true,
            ),
    );
  }

  final bool found;
  final bool elevated;
  final int hwnd;
  final int pid;
  final String windowTitle;
  final String processName;
  final String error;
  final int centerX;
  final int centerY;
  final WindowsUiaElement element;
}

/// Outcome of a guarded Windows UIA click / focus attempt.
@immutable
class WindowsUiaActionResult {
  const WindowsUiaActionResult({
    required this.success,
    required this.message,
    this.uipiBlocked = false,
    this.blockedBySafetyGate = false,
    this.confirmationReason = '',
    this.match,
  });

  final bool success;
  final String message;
  final bool uipiBlocked;
  final bool blockedBySafetyGate;
  final String confirmationReason;
  final WindowsUiaMatch? match;
}

/// Outcome of a guarded Windows UIA click with pre/post UIA verification.
@immutable
class WindowsUiaSmartClickResult {
  const WindowsUiaSmartClickResult({
    required this.actionResult,
    required this.beforeSummary,
    required this.afterSummary,
    required this.screenChanged,
  });

  final WindowsUiaActionResult actionResult;
  final String beforeSummary;
  final String afterSummary;
  final bool screenChanged;

  bool get success => actionResult.success;
}

/// Outcome of the Phase-0 Calculator `2 + 2 = 4` label-based UIA proof.
@immutable
class WindowsUiaProofResult {
  const WindowsUiaProofResult({
    required this.passed,
    required this.resultDisplay,
    required this.steps,
    required this.elapsedMs,
    this.uipiBlocked = false,
    this.error = '',
  });

  final bool passed;
  final String resultDisplay;
  final List<String> steps;
  final int elapsedMs;
  final bool uipiBlocked;
  final String error;
}

/// Dual-channel bridge separating Windows UI Automation ("Eyes", strictly
/// read-only on `com.allin1.admin/remote_read`) from physical input ("Hands",
/// guarded on `com.allin1.admin/remote_input`).
class WindowsUiaBridge {
  WindowsUiaBridge._();

  static final WindowsUiaBridge instance = WindowsUiaBridge._();

  static const MethodChannel readChannel =
      MethodChannel('com.allin1.admin/remote_read');
  static const MethodChannel inputChannel =
      MethodChannel('com.allin1.admin/remote_input');

  /// Strictly read-only: dumps UIA controls of the foreground window or the
  /// first uncloaked top-level window matching [titleContains].
  Future<WindowsUiaWindowSnapshot> readWindow({
    String titleContains = '',
    int maxDepth = 8,
    int maxElements = 160,
  }) async {
    try {
      final raw = await readChannel.invokeMapMethod<Object?, Object?>(
        'readWindow',
        <String, Object?>{
          'titleContains': titleContains,
          'maxDepth': maxDepth,
          'maxElements': maxElements,
        },
      );
      if (raw == null) {
        return const WindowsUiaWindowSnapshot(
          found: false,
          elevated: false,
          hwnd: 0,
          pid: 0,
          title: '',
          processName: '',
          error: 'No response from remote_read/readWindow',
          elements: <WindowsUiaElement>[],
        );
      }
      return WindowsUiaWindowSnapshot.fromMap(raw);
    } on PlatformException catch (e) {
      return WindowsUiaWindowSnapshot(
        found: false,
        elevated: false,
        hwnd: 0,
        pid: 0,
        title: '',
        processName: '',
        error: e.message ?? e.code,
        elements: const <WindowsUiaElement>[],
      );
    } on MissingPluginException {
      return const WindowsUiaWindowSnapshot(
        found: false,
        elevated: false,
        hwnd: 0,
        pid: 0,
        title: '',
        processName: '',
        error: 'Windows UIA reader is only available on Windows desktop.',
        elements: <WindowsUiaElement>[],
      );
    }
  }

  /// Strictly read-only: locates a control by [label] or [automationId].
  Future<WindowsUiaMatch> findElement({
    String label = '',
    String automationId = '',
    String titleContains = '',
    bool exact = false,
  }) async {
    try {
      final raw = await readChannel.invokeMapMethod<Object?, Object?>(
        'findElement',
        <String, Object?>{
          'label': label,
          'automationId': automationId,
          'titleContains': titleContains,
          'exact': exact,
        },
      );
      if (raw == null) {
        return WindowsUiaMatch.fromMap(const <Object?, Object?>{
          'found': false,
          'error': 'No response from remote_read/findElement',
        });
      }
      return WindowsUiaMatch.fromMap(raw);
    } on PlatformException catch (e) {
      return WindowsUiaMatch.fromMap(<Object?, Object?>{
        'found': false,
        'error': e.message ?? e.code,
      });
    } on MissingPluginException {
      return WindowsUiaMatch.fromMap(const <Object?, Object?>{
        'found': false,
        'error': 'Windows UIA reader is only available on Windows desktop.',
      });
    }
  }

  /// Chains BOTH Qwen-audited gates:
  /// 1. [ChittiToolRegistry.requiresConfirmation] (semantic action risk)
  /// 2. [ChittiScreenAgent.assess] (per-tap caption + screen context risk)
  static String? evaluateSafetyGates({
    required String actionType,
    required String targetText,
    required String screenText,
    String? mappedToolName,
  }) {
    if (mappedToolName != null &&
        ChittiToolRegistry.requiresConfirmation(mappedToolName)) {
      return 'Semantic tool "$mappedToolName" requires explicit admin confirmation.';
    }
    final decision = ChittiScreenAgent.assess(
      actionType: actionType,
      targetText: targetText,
      screenText: screenText,
    );
    if (decision.needsConfirmation) {
      return decision.reason;
    }
    return null;
  }

  Future<bool> launchAllowlistedApp(String appKey) async {
    try {
      final res = await inputChannel.invokeMethod<bool>(
        'launchApp',
        <String, Object?>{'app': appKey},
      );
      return res ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<WindowsUiaActionResult> focusWindow(int hwnd) async {
    if (hwnd == 0) {
      return const WindowsUiaActionResult(
        success: false,
        message: 'Invalid window handle (0).',
      );
    }
    try {
      final ok = await inputChannel.invokeMethod<bool>(
            'focusWindow',
            <String, Object?>{'hwnd': hwnd},
          ) ??
          false;
      return WindowsUiaActionResult(
        success: ok,
        message: ok ? 'Focused target window.' : 'SetForegroundWindow returned false.',
      );
    } on PlatformException catch (e) {
      final isUipi = e.code == 'UIPI_BLOCKED';
      return WindowsUiaActionResult(
        success: false,
        uipiBlocked: isUipi,
        message: e.message ?? e.code,
      );
    } on MissingPluginException {
      return const WindowsUiaActionResult(
        success: false,
        message: 'remote_input channel is only available on Windows desktop.',
      );
    }
  }

  /// Finds a UIA element by [label] or [automationId], enforces UIPI and BOTH
  /// safety gates (`ChittiToolRegistry.requiresConfirmation` +
  /// `ChittiScreenAgent.assess`), then sends a physical `SendInput` click at
  /// the element's UIA bounding-box center (zero hardcoded coordinates).
  Future<WindowsUiaActionResult> clickByLabel({
    String label = '',
    String automationId = '',
    String titleContains = '',
    bool exact = true,
    String? mappedToolName,
    Future<bool> Function(String reason)? onConfirmationRequired,
  }) async {
    final snapshot = await readWindow(titleContains: titleContains);
    if (!snapshot.found) {
      return WindowsUiaActionResult(
        success: false,
        message: snapshot.error.isNotEmpty
            ? snapshot.error
            : 'Target window not found.',
      );
    }
    if (snapshot.elevated) {
      return WindowsUiaActionResult(
        success: false,
        uipiBlocked: true,
        message:
            'UIPI_BLOCKED: "${snapshot.title}" runs elevated — automated input blocked.',
      );
    }

    final match = await findElement(
      label: label,
      automationId: automationId,
      titleContains: titleContains,
      exact: exact,
    );
    if (!match.found || !match.element.hasValidBounds) {
      return WindowsUiaActionResult(
        success: false,
        uipiBlocked: match.elevated,
        match: match,
        message: match.error.isNotEmpty
            ? match.error
            : 'Target element "${label.isNotEmpty ? label : automationId}" not found.',
      );
    }
    if (match.elevated) {
      return WindowsUiaActionResult(
        success: false,
        uipiBlocked: true,
        match: match,
        message: 'UIPI_BLOCKED: target element belongs to an elevated window.',
      );
    }
    if (!match.element.enabled) {
      return WindowsUiaActionResult(
        success: false,
        match: match,
        message: 'Element "${match.element.name}" is disabled.',
      );
    }

    final targetLabel = match.element.name.isNotEmpty
        ? match.element.name
        : match.element.automationId;
    final gateReason = evaluateSafetyGates(
      actionType: 'click',
      targetText: targetLabel,
      screenText: snapshot.plainTextSummary(),
      mappedToolName: mappedToolName,
    );
    if (gateReason != null) {
      final approved =
          onConfirmationRequired != null && await onConfirmationRequired(gateReason);
      if (!approved) {
        return WindowsUiaActionResult(
          success: false,
          blockedBySafetyGate: true,
          confirmationReason: gateReason,
          match: match,
          message: gateReason,
        );
      }
    }

    try {
      final ok = await inputChannel.invokeMethod<bool>(
            'click',
            <String, Object?>{
              'screenX': match.centerX,
              'screenY': match.centerY,
              'button': 'left',
            },
          ) ??
          false;
      return WindowsUiaActionResult(
        success: ok,
        match: match,
        message: ok
            ? 'Clicked "$targetLabel" at (${match.centerX}, ${match.centerY}).'
            : 'Click failed for "$targetLabel".',
      );
    } on PlatformException catch (e) {
      return WindowsUiaActionResult(
        success: false,
        uipiBlocked: e.code == 'UIPI_BLOCKED',
        match: match,
        message: e.message ?? e.code,
      );
    }
  }

  /// Finds a UIA element by [label] or [automationId], clicks it through all
  /// dual safety/UIPI gates, waits [settleDelay], re-reads UIA, and reports
  /// whether the desktop UI actually changed.
  Future<WindowsUiaSmartClickResult> smartClickWithFeedback({
    String label = '',
    String automationId = '',
    String titleContains = '',
    bool exact = false,
    String? mappedToolName,
    Future<bool> Function(String reason)? onConfirmationRequired,
    Duration settleDelay = const Duration(milliseconds: 140),
  }) async {
    final beforeSnap = await readWindow(titleContains: titleContains);
    final beforeSummary =
        beforeSnap.found ? beforeSnap.plainTextSummary().trim() : '';

    final actionRes = await clickByLabel(
      label: label,
      automationId: automationId,
      titleContains: titleContains,
      exact: exact,
      mappedToolName: mappedToolName,
      onConfirmationRequired: onConfirmationRequired,
    );

    if (!actionRes.success) {
      return WindowsUiaSmartClickResult(
        actionResult: actionRes,
        beforeSummary: beforeSummary,
        afterSummary: beforeSummary,
        screenChanged: false,
      );
    }

    if (settleDelay > Duration.zero) {
      await Future<void>.delayed(settleDelay);
    }
    final afterSnap = await readWindow(titleContains: titleContains);
    final afterSummary =
        afterSnap.found ? afterSnap.plainTextSummary().trim() : '';
    final screenChanged =
        afterSnap.found && afterSummary.isNotEmpty && afterSummary != beforeSummary;

    return WindowsUiaSmartClickResult(
      actionResult: actionRes,
      beforeSummary: beforeSummary,
      afterSummary: afterSummary,
      screenChanged: screenChanged,
    );
  }

  /// Phase-0 Proof of Concept (per Qwen + Gemini locked plan):
  /// Launches Calculator, discovers `Two`, `Plus`, `Two`, `Equals` solely via
  /// Windows UI Automation labels/bounds (zero hardcoded coordinates), clicks
  /// each via `SendInput`, and verifies Calculator's result element reads `4`.
  Future<WindowsUiaProofResult> runCalculatorTwoPlusTwoProof({
    Duration pollInterval = const Duration(milliseconds: 250),
    Duration clickSettleDelay = const Duration(milliseconds: 120),
    int maxLaunchPolls = 12,
  }) async {
    final sw = Stopwatch()..start();
    final steps = <String>[];

    final launched = await launchAllowlistedApp('calculator');
    steps.add('launchAllowlistedApp(calculator) -> $launched');

    WindowsUiaWindowSnapshot? calcSnap;
    for (var i = 0; i < maxLaunchPolls; i++) {
      final snap = await readWindow(titleContains: 'Calculator');
      if (snap.found && snap.elements.isNotEmpty) {
        calcSnap = snap;
        break;
      }
      if (pollInterval > Duration.zero) {
        await Future<void>.delayed(pollInterval);
      }
    }

    if (calcSnap == null || !calcSnap.found) {
      sw.stop();
      return WindowsUiaProofResult(
        passed: false,
        resultDisplay: '',
        steps: steps,
        elapsedMs: sw.elapsedMilliseconds,
        error: 'Calculator window did not appear in UIA tree.',
      );
    }

    if (calcSnap.elevated) {
      sw.stop();
      return WindowsUiaProofResult(
        passed: false,
        resultDisplay: '',
        steps: steps,
        elapsedMs: sw.elapsedMilliseconds,
        uipiBlocked: true,
        error: 'Calculator window is elevated (UIPI_BLOCKED).',
      );
    }

    final focusRes = await focusWindow(calcSnap.hwnd);
    steps.add('focusWindow(${calcSnap.hwnd}) -> ${focusRes.success}');
    if (focusRes.uipiBlocked) {
      sw.stop();
      return WindowsUiaProofResult(
        passed: false,
        resultDisplay: '',
        steps: steps,
        elapsedMs: sw.elapsedMilliseconds,
        uipiBlocked: true,
        error: focusRes.message,
      );
    }

    const sequence = <(String label, String automationId)>[
      ('Clear', 'clearButton'),
      ('Two', 'num2Button'),
      ('Plus', 'plusButton'),
      ('Two', 'num2Button'),
      ('Equals', 'equalButton'),
    ];

    for (final (label, autoId) in sequence) {
      final clickRes = await clickByLabel(
        label: label,
        automationId: autoId,
        titleContains: 'Calculator',
      );
      steps.add(
        'clickByLabel($label) -> ok=${clickRes.success} (${clickRes.message})',
      );
      if (!clickRes.success) {
        sw.stop();
        return WindowsUiaProofResult(
          passed: false,
          resultDisplay: '',
          steps: steps,
          elapsedMs: sw.elapsedMilliseconds,
          uipiBlocked: clickRes.uipiBlocked,
          error: clickRes.message,
        );
      }
      if (clickSettleDelay > Duration.zero) {
        await Future<void>.delayed(clickSettleDelay);
      }
    }

    final resultMatch = await findElement(
      automationId: 'CalculatorResults',
      titleContains: 'Calculator',
      exact: true,
    );
    final displayText = resultMatch.found ? resultMatch.element.name : '';
    final verified = RegExp(r'\b4\b').hasMatch(displayText) ||
        displayText.trim() == '4';
    steps.add('verify(CalculatorResults) -> "$displayText" passed=$verified');

    sw.stop();
    return WindowsUiaProofResult(
      passed: verified,
      resultDisplay: displayText,
      steps: steps,
      elapsedMs: sw.elapsedMilliseconds,
      error: verified ? '' : 'Expected display 4, got "$displayText".',
    );
  }
}
