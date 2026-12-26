import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Parsed result of checking whether a user instruction explicitly targets
/// the Windows laptop rather than the local phone.
@immutable
class LaptopPrefixParse {
  const LaptopPrefixParse({
    required this.explicitLaptopTarget,
    required this.innerCommand,
  });

  final bool explicitLaptopTarget;
  final String innerCommand;
}

/// Result returned by the Windows Host after executing a remote DataChannel
/// command and reading back UI Automation feedback.
@immutable
class LaptopCommandOutcome {
  const LaptopCommandOutcome({
    required this.sent,
    required this.actionReport,
    this.screenSummary = '',
    this.actionChanged,
    this.needsConfirmation = '',
  });

  final bool sent;
  final String actionReport;
  final String screenSummary;
  final bool? actionChanged;
  final String needsConfirmation;

  String toSpokenSummary() {
    if (needsConfirmation.isNotEmpty) {
      return 'Confirmation required on laptop: $needsConfirmation. Say Approve or Deny.';
    }
    if (actionReport.isNotEmpty && screenSummary.isNotEmpty) {
      final firstLine = screenSummary
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.isNotEmpty, orElse: () => '');
      return firstLine.isEmpty ? actionReport : '$actionReport. $firstLine';
    }
    return actionReport.isNotEmpty ? actionReport : screenSummary;
  }
}

/// Pure parser turning natural English / Tanglish voice instructions into
/// structured WebRTC DataChannel commands for `AdminLaptopHostScreen`.
class LaptopRemoteCommandParser {
  LaptopRemoteCommandParser._();

  static final RegExp _explicitPrefix = RegExp(
    r'^(?:(?:on|in)\s+(?:the\s+)?laptop\s*[:,]?\s+|laptop\s*(?:-|—)?\s*(?:ல|ல்|la|lo|ku|க்கு|me|il)\s*[:,]?\s*|laptop\s*:\s*)',
    caseSensitive: false,
  );

  static final RegExp _verbAfterLaptop = RegExp(
    r'^laptop\s+(?=(?:open|launch|close|read|click|tap|press|scroll|type|write|enter|back|escape|copy|paste|switch|alt)\b)',
    caseSensitive: false,
  );

  /// Extracts an explicit laptop-targeting prefix if present without hijacking
  /// ordinary service queries like "laptop repair status".
  static LaptopPrefixParse stripLaptopPrefix(String raw) {
    final trimmed = raw.trim();
    if (_explicitPrefix.hasMatch(trimmed)) {
      final inner = trimmed.replaceFirst(_explicitPrefix, '').trim();
      return LaptopPrefixParse(
        explicitLaptopTarget: true,
        innerCommand: inner.isEmpty ? 'read screen' : inner,
      );
    }
    if (_verbAfterLaptop.hasMatch(trimmed)) {
      final inner = trimmed.replaceFirst(
        RegExp(r'^laptop\s+', caseSensitive: false),
        '',
      ).trim();
      return LaptopPrefixParse(
        explicitLaptopTarget: true,
        innerCommand: inner,
      );
    }
    return LaptopPrefixParse(
      explicitLaptopTarget: false,
      innerCommand: trimmed,
    );
  }

  /// Converts a clean desktop voice command into the DataChannel payload map.
  static Map<String, dynamic> parseVoiceCommand(String command) {
    final raw = command.trim();
    final lower = raw.toLowerCase();

    if (lower.isEmpty ||
        lower == 'read' ||
        lower == 'read screen' ||
        lower == 'screen படி' ||
        lower.contains('what is on screen') ||
        lower.contains('what is on the screen')) {
      return <String, dynamic>{'type': 'read_screen'};
    }

    final calcMatch = RegExp(
      r'^(?:open|launch|start)\s+(calculator|calc)\b(?:\s|$)|^(calculator)\s+(?:open|திற)\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (calcMatch != null && !lower.contains('2') && !lower.contains('plus')) {
      return <String, dynamic>{'type': 'launch_app', 'app': 'calculator'};
    }

    final notepadMatch = RegExp(
      r'^(?:open|launch|start)\s+notepad\b|^notepad\s+(?:open|திற)\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (notepadMatch != null && !lower.contains('type') && !lower.contains('write')) {
      return <String, dynamic>{'type': 'launch_app', 'app': 'notepad'};
    }

    final desktopAppMatch = RegExp(
      r'^(?:open|launch|start)\s+(chrome|edge|explorer|settings)\b|^(chrome|edge|explorer|settings)\s+(?:open|open\s*pannu|திற)\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (desktopAppMatch != null) {
      final app = (desktopAppMatch.group(1) ?? desktopAppMatch.group(2))!
          .toLowerCase();
      return <String, dynamic>{'type': 'launch_app', 'app': app};
    }

    if (lower == 'scroll down' || lower == 'down' || lower == 'கீழே போ') {
      return <String, dynamic>{
        'type': 'scroll',
        'dy': -240,
        'verifyUia': true,
      };
    }
    if (lower == 'scroll up' || lower == 'up' || lower == 'மேலே போ') {
      return <String, dynamic>{
        'type': 'scroll',
        'dy': 240,
        'verifyUia': true,
      };
    }

    const keyMap = <String, String>{
      'enter': 'enter',
      'press enter': 'enter',
      'backspace': 'backspace',
      'escape': 'escape',
      'esc': 'escape',
      'back': 'escape',
      'tab': 'tab',
      'copy': 'ctrl_c',
      'paste': 'ctrl_v',
      'switch window': 'alt_tab',
      'alt tab': 'alt_tab',
    };
    final mappedKey = keyMap[lower];
    if (mappedKey != null) {
      return <String, dynamic>{
        'type': 'key',
        'code': mappedKey,
        'verifyUia': true,
      };
    }

    final typeMatch =
        RegExp(r'^(?:type|write)\s+(.+)$', caseSensitive: false).firstMatch(raw);
    if (typeMatch != null) {
      return <String, dynamic>{
        'type': 'text',
        'text': typeMatch.group(1)!.trim(),
        'verifyUia': true,
      };
    }

    final clickMatch = RegExp(
      r'^(?:click|tap|press)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(raw);
    if (clickMatch != null) {
      final target = clickMatch.group(1)!.trim();
      return <String, dynamic>{
        'type': 'smart_click',
        'label': target,
        'window': '',
      };
    }

    final tamilTapMatch = RegExp(
      r'^(.+?)\s+(?:அழுத்து|தட்டு|click\s*pannu|press\s*pannu)$',
      caseSensitive: false,
    ).firstMatch(raw);
    if (tamilTapMatch != null) {
      return <String, dynamic>{
        'type': 'smart_click',
        'label': tamilTapMatch.group(1)!.trim(),
        'window': '',
      };
    }

    return <String, dynamic>{
      'type': 'uia_goal',
      'goal': raw,
    };
  }
}

/// Shared WebRTC DataChannel command bridge between `AdminLaptopScreenViewScreen`
/// and `ChittiMultiChatScreen`, so authorized mobile voice can drive the laptop
/// safely from either screen.
class LaptopRemoteBridge extends ChangeNotifier {
  LaptopRemoteBridge._();

  static final LaptopRemoteBridge instance = LaptopRemoteBridge._();

  @visibleForTesting
  LaptopRemoteBridge.forTesting();

  RTCDataChannel? _channel;
  RTCPeerConnection? _ownedPc;
  bool _hostAllowsControl = false;
  bool _pinAuthorized = false;
  String _lastReport = '';
  String _lastScreenSummary = '';
  String _pendingConfirmationReason = '';
  Completer<LaptopCommandOutcome>? _pendingOutcome;
  void Function(Map<String, dynamic> payload)? _testSender;

  bool get isChannelOpen =>
      _testSender != null ||
      (_channel != null &&
          _channel!.state == RTCDataChannelState.RTCDataChannelOpen);

  bool get hostAllowsControl => _hostAllowsControl;
  bool get pinAuthorized => _pinAuthorized;
  bool get isReady => isChannelOpen && _hostAllowsControl && _pinAuthorized;
  bool get hasPendingConfirmation => _pendingConfirmationReason.isNotEmpty;
  String get pendingConfirmationReason => _pendingConfirmationReason;
  String get lastReport => _lastReport;
  String get lastScreenSummary => _lastScreenSummary;
  bool get hasBackgroundSession => _ownedPc != null;

  @visibleForTesting
  void Function(Map<String, dynamic> payload)? get testSender => _testSender;

  @visibleForTesting
  set testSender(void Function(Map<String, dynamic> payload)? sender) {
    _testSender = sender;
  }

  void attachChannel(RTCDataChannel channel, {RTCPeerConnection? ownedPc}) {
    _channel = channel;
    if (ownedPc != null) {
      _ownedPc = ownedPc;
    }
    notifyListeners();
  }

  void updateOwnedPeer(RTCPeerConnection? pc, {bool notify = false}) {
    if (identical(_ownedPc, pc)) return;
    _ownedPc = pc;
    if (notify) {
      notifyListeners();
    }
  }

  Future<void> releaseOwnedPeer() async {
    final ch = _channel;
    final pc = _ownedPc;
    _channel = null;
    _ownedPc = null;
    _hostAllowsControl = false;
    _pinAuthorized = false;
    _pendingConfirmationReason = '';
    _completePending(
      const LaptopCommandOutcome(
        sent: false,
        actionReport: 'Laptop session closed.',
      ),
    );
    notifyListeners();
    try {
      await ch?.close();
    } catch (_) {}
    try {
      await pc?.close();
    } catch (_) {}
  }

  void detachChannel(RTCDataChannel channel) {
    if (!identical(_channel, channel)) return;
    _channel = null;
    _hostAllowsControl = false;
    _pinAuthorized = false;
    _pendingConfirmationReason = '';
    _completePending(
      const LaptopCommandOutcome(
        sent: false,
        actionReport: 'Laptop remote channel disconnected.',
      ),
    );
    notifyListeners();
  }

  void handleHostStatusMessage(Map<String, dynamic> data) {
    if (data['type'] != 'status') return;
    _hostAllowsControl = data['controlEnabled'] == true;
    _pinAuthorized = data['pinAuthorized'] == true;

    final needsConfirm = (data['needsConfirmation'] as String? ?? '').trim();
    final report = (data['actionReport'] as String? ?? '').trim();
    final summary = (data['screenSummary'] as String? ?? '').trim();
    final changed = data['actionChanged'] as bool?;

    if (needsConfirm.isNotEmpty) {
      _pendingConfirmationReason = needsConfirm;
    }
    if (report.isNotEmpty) {
      _lastReport = report;
    }
    if (summary.isNotEmpty) {
      _lastScreenSummary = summary;
    }

    if (needsConfirm.isNotEmpty || report.isNotEmpty || summary.isNotEmpty) {
      _completePending(
        LaptopCommandOutcome(
          sent: true,
          actionReport: report,
          screenSummary: summary,
          actionChanged: changed,
          needsConfirmation: needsConfirm,
        ),
      );
    }
    notifyListeners();
  }

  Future<bool> sendRaw(Map<String, dynamic> payload) async {
    if (_testSender != null) {
      _testSender!(payload);
      return true;
    }
    final dc = _channel;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) {
      return false;
    }
    await dc.send(RTCDataChannelMessage(jsonEncode(payload)));
    return true;
  }

  Future<void> sendConfirmationDecision({required bool approved}) async {
    _pendingConfirmationReason = '';
    await sendRaw(<String, dynamic>{
      'type': 'confirm_response',
      'approved': approved,
    });
    notifyListeners();
  }

  Future<LaptopCommandOutcome> sendCommandWithFeedback(
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (!isChannelOpen) {
      return const LaptopCommandOutcome(
        sent: false,
        actionReport:
            'Laptop is not connected. Open Laptop Control → View and connect first.',
      );
    }
    if (!_hostAllowsControl || !_pinAuthorized) {
      return const LaptopCommandOutcome(
        sent: false,
        actionReport:
            'Laptop control is locked. Enable remote control on laptop and enter the 4-digit PIN.',
      );
    }

    _completePending(
      const LaptopCommandOutcome(
        sent: false,
        actionReport: 'Superseded by newer laptop command.',
      ),
    );
    final completer = Completer<LaptopCommandOutcome>();
    _pendingOutcome = completer;

    final sent = await sendRaw(payload);
    if (!sent) {
      if (identical(_pendingOutcome, completer)) {
        _pendingOutcome = null;
      }
      return const LaptopCommandOutcome(
        sent: false,
        actionReport: 'Failed to transmit command over DataChannel.',
      );
    }

    final outcome = await completer.future.timeout(
      timeout,
      onTimeout: () => LaptopCommandOutcome(
        sent: true,
        actionReport: 'Sent ${payload['type']} to laptop.',
      ),
    );
    if (identical(_pendingOutcome, completer)) {
      _pendingOutcome = null;
    }
    return outcome;
  }

  void _completePending(LaptopCommandOutcome outcome) {
    final pending = _pendingOutcome;
    _pendingOutcome = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(outcome);
    }
  }
}
