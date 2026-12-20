// ================================================================
// chitti_whatsapp_image_broadcast_service.dart — Full-auto WhatsApp
// image broadcast engine with Accessibility send.
// ================================================================
// ARCHITECTURE:
//   1. Admin picks image from gallery (image_picker)
//   2. Admin selects contacts (flutter_contacts OR manual numbers)
//   3. For each contact, Chitti:
//      a. Calls MethodChannel 'shareWhatsAppImage' →
//         Native ChittiAccessibilityService shares via Intent.ACTION_SEND
//         (WhatsApp opens with image+caption pre-filled)
//      b. Waits up to 8s for WhatsApp to become foreground
//      c. Auto mode: reads screen, finds "Send" / "அனுப்பு" button,
//         calls ChittiAccessibilityService.performClick() — bypass is
//         WhatsApp-context-only (isWhatsAppActive() must return true)
//      d. Manual mode: leaves WhatsApp open; admin taps Send manually
//      e. Waits delaySeconds, moves to next contact
// DAILY CAP: 100/day, stored in SharedPreferences, resets at midnight.
// SAFETY: Screen must be on; if WhatsApp doesn't become foreground
//         in 8s, marks contact as FAILED and continues.
// ================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ── Enums ────────────────────────────────────────────────────────

enum BroadcastState { idle, running, paused, stopped }

enum ContactSendState { queued, sending, sent, failed, skipped }

// ── Data models ──────────────────────────────────────────────────

@immutable
class BroadcastContact {
  const BroadcastContact({
    required this.phoneNumber,
    this.name,
    this.state = ContactSendState.queued,
    this.sentAt,
    this.failReason,
  });

  final String phoneNumber;
  final String? name;
  final ContactSendState state;
  final DateTime? sentAt;
  final String? failReason;

  BroadcastContact copyWith({
    String? phoneNumber,
    String? name,
    ContactSendState? state,
    DateTime? sentAt,
    String? failReason,
  }) =>
      BroadcastContact(
        phoneNumber: phoneNumber ?? this.phoneNumber,
        name: name ?? this.name,
        state: state ?? this.state,
        sentAt: sentAt ?? this.sentAt,
        failReason: failReason ?? this.failReason,
      );

  String get displayName => name?.isNotEmpty == true ? name! : phoneNumber;
}

// ── Service ──────────────────────────────────────────────────────

class ChittiWhatsAppImageBroadcastService extends ChangeNotifier {
  static const _channel = MethodChannel('com.allin1/accessibility');
  static const _kDailyCapKey = 'wa_broadcast_daily_count';
  static const _kDailyDateKey = 'wa_broadcast_daily_date';
  static const _kQueueKey = 'wa_broadcast_queue_v1';
  static const kDailyCap = 100;
  static const kMinDelaySec = 15;
  static const kMaxDelaySec = 300;

  // ── State ────────────────────────────────────────────────────────
  BroadcastState _state = BroadcastState.idle;
  BroadcastState get state => _state;

  List<BroadcastContact> _queue = [];
  List<BroadcastContact> get queue => List.unmodifiable(_queue);

  int _currentIndex = 0;
  int get currentIndex => _currentIndex;

  File? _selectedImage;
  File? get selectedImage => _selectedImage;

  String _caption = '';
  String get caption => _caption;

  int _delaySeconds = 30;
  int get delaySeconds => _delaySeconds;

  // Manual confirmation is the safe default. Auto-clicking WhatsApp's Send
  // button must never be enabled just by opening the broadcaster.
  bool _autoSendMode = false;
  bool get autoSendMode => _autoSendMode;

  int _dailySentCount = 0;
  int get dailySentCount => _dailySentCount;

  Timer? _delayTimer;

  // ── Init ─────────────────────────────────────────────────────────

  Future<void> init() async {
    await _loadDailyCount();
    await _loadQueue();
  }

  Future<void> _saveQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = _queue
        .map((c) => <String, dynamic>{
              'phone': c.phoneNumber,
              'name': c.name,
              'state': c.state.name,
              'sentAt': c.sentAt?.toIso8601String(),
              'failReason': c.failReason,
            })
        .toList();
    await prefs.setString(_kQueueKey, jsonEncode(<String, dynamic>{
      'index': _currentIndex,
      'items': encoded,
    }));
  }

  Future<void> _loadQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kQueueKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final items = (data['items'] as List<dynamic>? ?? <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map((item) => BroadcastContact(
                phoneNumber: '${item['phone'] ?? ''}',
                name: item['name'] as String?,
                state: ContactSendState.values.firstWhere(
                  (s) => s.name == item['state'],
                  orElse: () => ContactSendState.queued,
                ),
                sentAt: DateTime.tryParse('${item['sentAt'] ?? ''}'),
                failReason: item['failReason'] as String?,
              ))
          .where((c) => c.phoneNumber.isNotEmpty)
          .toList();
      _queue = items;
      _currentIndex = (data['index'] as num?)?.toInt() ?? 0;
      if (_currentIndex > _queue.length) _currentIndex = _queue.length;
    } catch (_) {
      // Corrupt persisted queue must never block the Admin screen.
      _queue = <BroadcastContact>[];
      _currentIndex = 0;
    }
  }

  // ── Daily cap ────────────────────────────────────────────────────

  Future<void> _loadDailyCount() async {
    final prefs = await SharedPreferences.getInstance();
    final savedDate = prefs.getString(_kDailyDateKey) ?? '';
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (savedDate != today) {
      await prefs.setInt(_kDailyCapKey, 0);
      await prefs.setString(_kDailyDateKey, today);
      _dailySentCount = 0;
    } else {
      _dailySentCount = prefs.getInt(_kDailyCapKey) ?? 0;
    }
  }

  Future<void> _incrementDailyCount() async {
    _dailySentCount++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kDailyCapKey, _dailySentCount);
  }

  bool get isCapReached => _dailySentCount >= kDailyCap;

  // ── Image picker ─────────────────────────────────────────────────

  Future<bool> pickImage() async {
    final picker = ImagePicker();
    final xFile = await picker.pickImage(source: ImageSource.gallery);
    if (xFile == null) return false;
    _selectedImage = File(xFile.path);
    notifyListeners();
    return true;
  }

  void setCaption(String v) {
    _caption = v;
    notifyListeners();
  }

  void setDelay(int sec) {
    _delaySeconds = sec.clamp(kMinDelaySec, kMaxDelaySec);
    notifyListeners();
  }

  void setAutoSendMode(bool v) {
    _autoSendMode = v;
    notifyListeners();
  }

  // ── Contacts ─────────────────────────────────────────────────────

  Future<List<BroadcastContact>> pickFromContacts() async {
    final granted = await FlutterContacts.requestPermission(readonly: true);
    if (!granted) return [];
    final contacts = await FlutterContacts.getContacts(withProperties: true);
    final List<BroadcastContact> result = [];
    for (final c in contacts) {
      for (final phone in c.phones) {
        final clean = _formatNumber(phone.number);
        if (clean.length >= 10) {
          result.add(BroadcastContact(phoneNumber: clean, name: c.displayName));
          break; // one number per contact
        }
      }
    }
    return result;
  }

  List<BroadcastContact> parseManualNumbers(String raw) {
    final lines = raw.split(RegExp(r'[\n,;]+'));
    final seen = <String>{};
    final result = <BroadcastContact>[];
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      String? name;
      String numPart = trimmed;
      if (trimmed.contains(':') || trimmed.contains('-')) {
        final parts = trimmed.split(RegExp(r'[:\-]'));
        if (parts.length >= 2) {
          name = parts[0].trim();
          numPart = parts.sublist(1).join('-').trim();
        }
      }
      final clean = _formatNumber(numPart);
      if (clean.length >= 10 && !seen.contains(clean)) {
        seen.add(clean);
        result.add(BroadcastContact(phoneNumber: clean, name: name));
      }
    }
    return result;
  }

  void setQueue(List<BroadcastContact> contacts) {
    final seen = <String>{};
    _queue = contacts.where((c) => seen.add(c.phoneNumber)).toList();
    _currentIndex = 0;
    unawaited(_saveQueue());
    notifyListeners();
  }

  void removeContact(int index) {
    if (index < 0 || index >= _queue.length) return;
    _queue.removeAt(index);
    unawaited(_saveQueue());
    notifyListeners();
  }

  static String _formatNumber(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 10) return '91$digits';
    if (digits.startsWith('0') && digits.length == 11) return '91${digits.substring(1)}';
    if (digits.startsWith('91') && digits.length == 12) return digits;
    return digits;
  }

  // ── Broadcast control ────────────────────────────────────────────

  Future<void> start() async {
    if (_state == BroadcastState.running) return;
    if (_selectedImage == null) return;
    if (_queue.isEmpty) return;
    await _loadDailyCount();
    _state = BroadcastState.running;
    notifyListeners();
    await _processNext();
  }

  void pause() {
    if (_state != BroadcastState.running) return;
    _delayTimer?.cancel();
    _state = BroadcastState.paused;
    notifyListeners();
  }

  Future<void> resume() async {
    if (_state != BroadcastState.paused) return;
    _state = BroadcastState.running;
    notifyListeners();
    await _processNext();
  }

  void stop() {
    _delayTimer?.cancel();
    _state = BroadcastState.stopped;
    // Mark remaining queued as skipped
    for (var i = _currentIndex; i < _queue.length; i++) {
      if (_queue[i].state == ContactSendState.queued) {
        _queue[i] = _queue[i].copyWith(state: ContactSendState.skipped);
      }
    }
    unawaited(_saveQueue());
    notifyListeners();
  }

  void reset() {
    _delayTimer?.cancel();
    _state = BroadcastState.idle;
    _currentIndex = 0;
    _queue = _queue
        .map((c) => c.copyWith(
              state: ContactSendState.queued,
              sentAt: null,
              failReason: null,
            ))
        .toList();
    unawaited(_saveQueue());
    notifyListeners();
  }

  // ── Core loop ────────────────────────────────────────────────────

  Future<void> _processNext() async {
    if (_state != BroadcastState.running) return;
    if (_currentIndex >= _queue.length) {
      _state = BroadcastState.stopped;
      notifyListeners();
      return;
    }
    if (isCapReached) {
      _state = BroadcastState.stopped;
      notifyListeners();
      return;
    }

    final contact = _queue[_currentIndex];
    _queue[_currentIndex] = contact.copyWith(state: ContactSendState.sending);
    notifyListeners();

    final success = await _sendToContact(contact);

    // Manual mode stops after opening one recipient. The admin must confirm
    // that WhatsApp's Send button was tapped before the queue advances.
    if (!_autoSendMode) {
      _state = BroadcastState.paused;
      notifyListeners();
      return;
    }

    _queue[_currentIndex] = _queue[_currentIndex].copyWith(
      state: success ? ContactSendState.sent : ContactSendState.failed,
      sentAt: success ? DateTime.now() : null,
      failReason: success ? null : 'WhatsApp did not respond in time',
    );
    if (success) await _incrementDailyCount();
    _currentIndex++;
    await _saveQueue();
    notifyListeners();

    if (_state != BroadcastState.running) return;

    // Delay before next
    _delayTimer = Timer(Duration(seconds: _delaySeconds), () {
      if (_state == BroadcastState.running) {
        _processNext();
      }
    });
  }

  Future<void> confirmCurrentSent() async {
    if (_autoSendMode || _state != BroadcastState.paused) return;
    if (_currentIndex >= _queue.length) return;
    _queue[_currentIndex] = _queue[_currentIndex].copyWith(
      state: ContactSendState.sent,
      sentAt: DateTime.now(),
    );
    await _incrementDailyCount();
    _currentIndex++;
    _state = BroadcastState.running;
    notifyListeners();
    await _processNext();
  }

  Future<bool> _sendToContact(BroadcastContact contact) async {
    if (_selectedImage == null) return false;
    // Step 1: Share image+caption to WhatsApp via native Intent
    try {
      final result = await _channel.invokeMethod<bool>('shareWhatsAppImage', {
        'phone': contact.phoneNumber,
        'caption': _caption,
        'imagePath': _selectedImage!.path,
      });
      if (result != true) return false;
    } catch (e) {
      debugPrint('[WA Broadcast] shareWhatsAppImage error: $e');
      return false;
    }

    if (!_autoSendMode) {
      // Manual mode: just open WhatsApp, let admin tap Send
      return true; // assume admin will send; mark as sent optimistically
    }

    // Step 2: Wait up to 8s for WhatsApp to become foreground
    var attempts = 0;
    while (attempts < 8) {
      await Future<void>.delayed(const Duration(seconds: 1));
      final isActive =
          await _channel.invokeMethod<bool>('isWhatsAppActive') ?? false;
      if (isActive) break;
      attempts++;
    }

    final isActive =
        await _channel.invokeMethod<bool>('isWhatsAppActive') ?? false;
    if (!isActive) return false;

    // Step 3: Auto-tap the Send button (WhatsApp-context bypass)
    // Try multiple known Send button labels in WhatsApp
    final sendLabels = ['Send', 'அனுப்பு', 'Send message', 'send'];
    for (final label in sendLabels) {
      try {
        final clicked =
            await _channel.invokeMethod<bool>('performClick', {'text': label}) ??
                false;
        if (clicked) return true;
      } catch (_) {}
    }

    // Fallback: could not find Send button via accessibility
    return false;
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    super.dispose();
  }
}
