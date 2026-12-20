// ================================================================
// admin_webview_power.dart — stop a hidden WebView from working
// ================================================================
// NEW (Sep 5 2026 — Nizam: "app unwanted heating and mobile battery
// consumption ah maximum ah disturb pannatha architecture build
// pannalam").
//
// THE PROBLEM THIS SOLVES, AND WHY FLUTTER ALONE CANNOT
// Keeping a WebView alive so a tab stays exactly where the admin left
// it has a cost that is invisible until the phone gets warm: the PAGE
// keeps running. GitHub's own JavaScript polls for live updates,
// animations keep ticking, setInterval keeps firing. None of that
// stops when the tab is covered, and none of it stops when the widget
// is unmounted either — unmounting frees the compositing surface, not
// the page.
//
// webview_flutter exposes no pause API of any kind (checked against
// webview_flutter_android 4.14.1: setBackgroundColor and permission
// handlers, nothing for lifecycle). So this goes native.
//
// WHY A THROWAWAY WebView IN KOTLIN IS THE RIGHT TRICK, NOT A HACK
// Android's WebView.pauseTimers() is documented as global: "Pauses all
// layout, parsing, and JavaScript timers for all WebViews. This is a
// global requests, not restricted to this WebView." It is an instance
// method that happens to act process-wide. That means we do not need a
// handle on the plugin's WebView at all — any instance will do, so the
// native side keeps one hidden throwaway and calls through it. This is
// why the feature needs ~20 lines of Kotlin rather than a fork of the
// plugin.
//
// NOT A TIMER, AND NOT A POLL. Every call here is edge-triggered by a
// tab becoming visible or hidden, or by the app being backgrounded. A
// power-saving feature that costs a periodic wakeup would be self-
// defeating.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AdminWebViewPower {
  AdminWebViewPower._();

  static const MethodChannel _channel =
      MethodChannel('com.allin1/webview_power');

  /// Tracks what the native side already believes, so repeated calls
  /// with the same value (a rebuild, a tab switch that lands back where
  /// it started) cost nothing.
  static bool? _active;
  static bool _foreground = true;
  static final Set<String> _activeSources = <String>{};
  static bool _applyScheduled = false;

  @visibleForTesting
  static bool? get debugActive => _active;

  @visibleForTesting
  static Set<String> get debugActiveSources =>
      Set<String>.unmodifiable(_activeSources);

  @visibleForTesting
  static void debugReset() {
    _active = null;
    _foreground = true;
    _activeSources.clear();
    _applyScheduled = false;
  }

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Records whether the app window is currently in the foreground
  /// (visible / interacting) across all mounted WebView hosts.
  static Future<void> setForeground({required bool foreground}) async {
    if (_foreground == foreground) return;
    _foreground = foreground;
    await _scheduleApply();
  }

  /// Registers or releases a named WebView surface (for example
  /// `'web_tabs'`, `'claude_dev_tabs'`, or `'tabbed_browser'`) so hiding
  /// one tab never freezes a different tab that is visibly on screen.
  static Future<void> setSourceActive(
    String source, {
    required bool active,
  }) async {
    final changed =
        active ? _activeSources.add(source) : _activeSources.remove(source);
    if (!changed) return;
    await _scheduleApply();
  }

  static Future<void> _scheduleApply() {
    if (_applyScheduled) return Future<void>.value();
    _applyScheduled = true;
    final completer = Completer<void>();
    Future<void>.microtask(() async {
      _applyScheduled = false;
      try {
        await setActive(active: _foreground && _activeSources.isNotEmpty);
      } finally {
        if (!completer.isCompleted) completer.complete();
      }
    });
    return completer.future;
  }

  /// `true` when a WebView is on screen and should keep running;
  /// `false` when every WebView is hidden or the app is backgrounded.
  ///
  /// Never throws: failing to pause a WebView is a battery cost, not a
  /// correctness problem, and must not take a screen down with it.
  static Future<void> setActive({required bool active}) async {
    if (!_supported || _active == active) return;
    _active = active;
    try {
      await _channel.invokeMethod<void>(active ? 'resume' : 'pause');
    } catch (e) {
      // An older build without the native handler, or a detached
      // engine during teardown. Reset so a later call retries rather
      // than being suppressed by the cache above.
      _active = null;
      debugPrint('[AdminWebViewPower] ${active ? 'resume' : 'pause'}: $e');
    }
  }
}
