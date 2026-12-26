import 'dart:async';

import 'package:flutter/foundation.dart';

import 'chitti_accessibility_bridge.dart';

/// A single deduplicated snapshot observed by Chitti from the external
/// Google Gemini Android app via Accessibility.
class ChittiGeminiObservation {
  const ChittiGeminiObservation({
    required this.packageName,
    required this.extractedText,
    required this.rawScreen,
    required this.capturedAt,
  });

  final String packageName;
  final String extractedText;
  final String rawScreen;
  final DateTime capturedAt;
}

/// Passive Accessibility observer that watches the external Google Gemini app
/// while it is in the foreground and forwards meaningful on-screen responses /
/// live captions to Chitti without executing anything automatically.
class ChittiGeminiAppObserver {
  ChittiGeminiAppObserver({
    required this.onObservation,
    this.onStatusChanged,
    this.pollInterval = const Duration(milliseconds: 1800),
    Future<String?> Function()? activePackageReader,
    Future<String> Function()? screenReader,
    Future<bool> Function(String?)? statusMirror,
  })  : _activePackageReader =
            activePackageReader ?? ChittiAccessibilityBridge.instance.activePackageName,
        _screenReader =
            screenReader ?? ChittiAccessibilityBridge.instance.readScreen,
        _statusMirror =
            statusMirror ?? ChittiAccessibilityBridge.instance.setChittiStatus;

  static const String geminiAppPackage = 'com.google.android.apps.bard';
  static const String googleAppPackage =
      'com.google.android.googlequicksearchbox';

  static const Set<String> _uiNoiseLines = {
    'ask gemini',
    'gemini',
    'gemini live',
    'gemini helium',
    'gemini is ai and can make mistakes.',
    'open gemini live',
    'open sidebar',
    'list of conversations',
    'add attachments',
    'more options',
    'response complete',
    "what's next?",
    'live',
    'send',
    'stop',
    'share',
    'copy',
    'good response',
    'bad response',
    'more',
    'menu',
    'new chat',
    'microphone',
    'camera',
    'screen share',
    'end',
    'hold',
    'mute',
    'unmute',
    'pause',
    'resume',
    'close',
    'back',
    'settings',
    'screen is empty',
  };

  final void Function(ChittiGeminiObservation observation) onObservation;
  final void Function(String status)? onStatusChanged;
  final Duration pollInterval;
  final Future<String?> Function() _activePackageReader;
  final Future<String> Function() _screenReader;
  final Future<bool> Function(String?) _statusMirror;

  Timer? _timer;
  bool _running = false;
  bool _polling = false;
  String _lastEmittedNormalized = '';
  bool _inGeminiForeground = false;

  bool get isRunning => _running;

  /// Starts observing the external Google Gemini app in the background.
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _lastEmittedNormalized = '';
    _inGeminiForeground = false;
    debugPrint('[ChittiGeminiObserver] started');
    onStatusChanged?.call('Waiting for Gemini app...');
    await _safeMirrorStatus('Chitti observing Gemini...');
    _timer = Timer.periodic(pollInterval, (_) {
      unawaited(pollOnce());
    });
    await pollOnce();
  }

  /// Stops observing and clears the native floating status mirror.
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _timer?.cancel();
    _timer = null;
    _inGeminiForeground = false;
    debugPrint('[ChittiGeminiObserver] stopped');
    onStatusChanged?.call('Observer stopped');
    await _safeMirrorStatus(null);
  }

  /// Runs a single poll cycle. Exposed for deterministic unit testing.
  @visibleForTesting
  Future<void> pollOnce() async {
    if (!_running || _polling) return;
    _polling = true;
    try {
      final pkg = (await _activePackageReader())?.trim() ?? '';
      if (pkg != geminiAppPackage && pkg != googleAppPackage) {
        if (_inGeminiForeground) {
          _inGeminiForeground = false;
          onStatusChanged?.call('Waiting for Gemini app...');
          await _safeMirrorStatus('Chitti waiting for Gemini...');
        }
        return;
      }

      final rawScreen = (await _screenReader()).trim();
      if (rawScreen.isEmpty ||
          rawScreen.startsWith('Could not read screen:') ||
          rawScreen.toLowerCase() == 'screen is empty') {
        return;
      }

      // Google Quick Search Box hosts both Search and Gemini; require a
      // clear Gemini indicator before treating it as a Gemini session.
      if (pkg == googleAppPackage && !_looksLikeGeminiScreen(rawScreen)) {
        return;
      }

      if (!_inGeminiForeground) {
        _inGeminiForeground = true;
        onStatusChanged?.call('Observing Gemini app');
        await _safeMirrorStatus('Chitti observing Gemini');
      }

      final extracted = extractMeaningfulText(rawScreen);
      if (extracted.isEmpty) return;

      final normalized = _normalizeForDedup(extracted);
      if (normalized.length < 12 || normalized == _lastEmittedNormalized) {
        return;
      }

      _lastEmittedNormalized = normalized;
      debugPrint(
        '[ChittiGeminiObserver] captured ${extracted.length} chars from $pkg',
      );
      await _safeMirrorStatus('Chitti captured Gemini update');
      onObservation(
        ChittiGeminiObservation(
          packageName: pkg,
          extractedText: extracted,
          rawScreen: rawScreen,
          capturedAt: DateTime.now(),
        ),
      );
    } catch (e) {
      debugPrint('[ChittiGeminiObserver] poll error: ${e.runtimeType}');
    } finally {
      _polling = false;
    }
  }

  static bool _looksLikeGeminiScreen(String rawScreen) {
    final lower = rawScreen.toLowerCase();
    return lower.contains('gemini') ||
        lower.contains('ஜெமினி') ||
        lower.contains('ask gemini') ||
        lower.contains('open gemini live') ||
        lower.contains('response complete') ||
        lower.contains('gemini live');
  }

  /// Extracts readable response/caption lines from an Android Accessibility
  /// screen dump while stripping repetitive UI chrome and status-bar noise.
  @visibleForTesting
  static String extractMeaningfulText(String rawScreen) {
    final lines = rawScreen
        .split(RegExp(r'[\r\n|]+'))
        .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final seen = <String>{};
    final kept = <String>[];
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (_uiNoiseLines.contains(lower)) continue;
      if (line.length <= 2) continue;
      // Skip bare clock / battery percentage indicators like "14:43" or "85%".
      if (RegExp(r'^\d{1,2}:\d{2}(\s?[ap]m)?$', caseSensitive: false)
          .hasMatch(line)) {
        continue;
      }
      if (RegExp(r'^\d{1,3}%$').hasMatch(line)) continue;
      if (seen.add(lower)) {
        kept.add(line);
      }
    }
    if (kept.isEmpty) return '';
    final joined = kept.join('\n');
    const maxLen = 900;
    return joined.length <= maxLen
        ? joined
        : '${joined.substring(0, maxLen).trimRight()}...';
  }

  static String _normalizeForDedup(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<void> _safeMirrorStatus(String? status) async {
    try {
      await _statusMirror(status);
    } catch (_) {}
  }
}
