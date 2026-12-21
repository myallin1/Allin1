// ================================================================
// admin_foreground_service.dart — Android "Admin Monitoring Active"
// persistent foreground service.
// ================================================================
// NEW (per Nizam's request — free alternative to Cloud Functions,
// since Blaze/billing is off the table): exact same "Option D" pattern
// already proven for Hero (see hero_foreground_service.dart's own
// comment block) — instead of paying for a Cloud Function to wake a
// KILLED Admin app via FCM, this keeps the Admin app process from
// being killed by Android in the first place whenever an admin is
// logged in, via a persistent low-priority notification. The app's own
// Firestore listeners (see admin_live_alert_service.dart) then keep
// running continuously in the same process and can fire a LOUD local
// notification the instant a new ride/service request document is
// created — no server, no billing, no Cloud Functions involved.
//
// Deliberately Android-only, same reasoning as HeroForegroundService:
// iOS has no equivalent, and the Admin PWA/web build has no OS process
// to protect (a closed browser tab genuinely cannot run code without a
// service worker + push subscription, which is its own separate, much
// larger project — out of scope for this free-tier fix).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chitti/chitti_orchestrator_service.dart';

@pragma('vm:entry-point')
class _AdminKeepAliveTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    debugPrint('[AdminForegroundService] Keep-alive service started');
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    // Intentionally empty — see HeroForegroundService's identical note.
  }

  @override
  Future<void> onDestroy(DateTime timestamp) async {
    debugPrint('[AdminForegroundService] Keep-alive service stopped');
  }
}

@pragma('vm:entry-point')
void _adminForegroundTaskCallback() {
  FlutterForegroundTask.setTaskHandler(_AdminKeepAliveTaskHandler());
}

class AdminForegroundService {
  AdminForegroundService._();

  static const String _backoffPrefsKey = 'admin_fgs_backoff_until_ms';
  static const Duration _quotaBackoffDuration = Duration(hours: 1);

  static bool _initialized = false;
  static bool _orchestratorListenerAttached = false;
  static bool _quotaExhausted = false;
  static String _lastNotifTitle = '';
  static String _lastNotifText = '';

  static void _onOrchestratorChanged() {
    final orch = ChittiOrchestratorService.instance;
    final active = orch.activeCount;
    final waiting = orch.waitingApprovalCount;
    final String title;
    final String text;
    if (active == 0 && waiting == 0) {
      title = 'NJ TECH Admin — Monitoring Active';
      text = 'Watching for new rides and service requests...';
    } else if (waiting > 0) {
      title = 'Chitti: $active active • $waiting waiting approval';
      final firstWaiting = orch.slots.firstWhere(
        (s) => s.status == ChittiSubAgentStatus.waitingApproval,
      );
      text = 'Agent ${firstWaiting.slot}: ${firstWaiting.goal}';
    } else {
      title = 'Chitti: $active background agent${active == 1 ? '' : 's'} running';
      final firstActive = orch.slots.firstWhere((s) => s.isActive);
      text = 'Agent ${firstActive.slot}: ${firstActive.goal}';
    }
    if (title == _lastNotifTitle && text == _lastNotifText) return;
    _lastNotifTitle = title;
    _lastNotifText = text;
    unawaited(updateStatus(title: title, text: text));
  }

  /// Updates the persistent foreground notification text (no-op if not running).
  static Future<void> updateStatus({
    required String title,
    required String text,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final running = await FlutterForegroundTask.isRunningService;
      if (!running) return;
      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: text,
      );
    } catch (e) {
      debugPrint('[AdminForegroundService] updateStatus() failed: $e');
    }
  }

  static void initialize() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        FlutterForegroundTask.init(
          androidNotificationOptions: AndroidNotificationOptions(
            channelId: 'admin_online_status',
            channelName: 'Admin Monitoring Active',
            channelDescription:
                'Keeps the Admin app watching for new rides and service '
                'requests in the background so alerts still arrive with '
                'the app closed.',
          ),
          iosNotificationOptions: const IOSNotificationOptions(),
          foregroundTaskOptions: ForegroundTaskOptions(
            eventAction: ForegroundTaskEventAction.repeat(60000),
          ),
        );
        _initialized = true;
      } catch (e) {
        debugPrint('[AdminForegroundService] init failed (non-fatal): $e');
      }
    }
  }

  /// Call once the admin is signed in — keeps running for the whole
  /// session (unlike Hero's start/stop-per-online-toggle, an admin
  /// should always be reachable while logged in).
  static Future<bool> _isInPersistedBackoff() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final untilMs = prefs.getInt(_backoffPrefsKey) ?? 0;
      if (untilMs <= 0) return false;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs < untilMs) return true;
      await prefs.remove(_backoffPrefsKey);
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _setPersistedBackoff() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final untilMs = DateTime.now()
          .add(_quotaBackoffDuration)
          .millisecondsSinceEpoch;
      await prefs.setInt(_backoffPrefsKey, untilMs);
    } catch (_) {
      // Non-fatal: in-memory guard still protects this session.
    }
  }

  static Future<void> _clearPersistedBackoff() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_backoffPrefsKey);
    } catch (_) {
      // Non-fatal.
    }
  }

  static bool _isDataSyncLimitError(Object e) {
    if (e is PlatformException) {
      final code = e.code.toLowerCase();
      final msg = (e.message ?? '').toLowerCase();
      if (code.contains('foreground') ||
          code.contains('datasync') ||
          msg.contains('foregroundservicestartnotallowedexception') ||
          msg.contains('time limit already exhausted') ||
          msg.contains('datasync')) {
        return true;
      }
    }
    final msg = e.toString().toLowerCase();
    return msg.contains('foregroundservicestartnotallowedexception') ||
        msg.contains('time limit already exhausted') ||
        msg.contains('datasync');
  }

  /// Test seam for the Android 15 failure classification. The actual start
  /// call remains platform-owned; this keeps the dangerous retry decision
  /// deterministic and unit-testable without starting an Android service.
  @visibleForTesting
  static bool isDataSyncLimitErrorForTesting(Object error) =>
      _isDataSyncLimitError(error);

  static Future<void> start() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (_quotaExhausted || await _isInPersistedBackoff()) {
      _quotaExhausted = true;
      debugPrint(
        '[AdminForegroundService] Skipping start(): Android 15 dataSync backoff active',
      );
      return;
    }
    if (!_initialized) initialize();
    try {
      final permission = await FlutterForegroundTask.checkNotificationPermission();
      if (permission != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      final alreadyRunning = await FlutterForegroundTask.isRunningService;
      if (!alreadyRunning) {
        await FlutterForegroundTask.startService(
          notificationTitle: 'NJ TECH Admin — Monitoring Active',
          notificationText: 'Watching for new rides and service requests...',
          callback: _adminForegroundTaskCallback,
        );
        debugPrint('[AdminForegroundService] Started');
      }
      if (!_orchestratorListenerAttached) {
        _orchestratorListenerAttached = true;
        ChittiOrchestratorService.instance.addListener(_onOrchestratorChanged);
      }
    } catch (e) {
      if (_isDataSyncLimitError(e)) {
        _quotaExhausted = true;
        await _setPersistedBackoff();
        debugPrint(
          '[AdminForegroundService] Android 15 dataSync limit hit — persisted 1h backoff: $e',
        );
      } else {
        debugPrint('[AdminForegroundService] start() failed (non-fatal): $e');
      }
    }
  }

  /// Call on logout.
  static Future<void> stop() async {
    _quotaExhausted = false;
    await _clearPersistedBackoff();
    if (_orchestratorListenerAttached) {
      _orchestratorListenerAttached = false;
      ChittiOrchestratorService.instance.removeListener(_onOrchestratorChanged);
    }
    _lastNotifTitle = '';
    _lastNotifText = '';
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final running = await FlutterForegroundTask.isRunningService;
      if (!running) return;
      await FlutterForegroundTask.stopService();
      debugPrint('[AdminForegroundService] Stopped');
    } catch (e) {
      debugPrint('[AdminForegroundService] stop() failed (non-fatal): $e');
    }
  }
}
