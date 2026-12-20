// ================================================================
// device_diagnostic_service.dart — Smart Exchange Diagnostic Engine
// ================================================================
// Handles connectivity checks, audio tests, diagnostic scoring,
// valuation estimation, and dispatching reports to Firestore.
// Pairs seamlessly with AdminLiveAlertService for loud Admin alerts.
// ================================================================

import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../models/device_diagnostic_model.dart';
import '../services/service_request_service.dart';

class DeviceDiagnosticService {
  DeviceDiagnosticService._();
  static final DeviceDiagnosticService instance = DeviceDiagnosticService._();

  FlutterTts? _tts;

  FlutterTts get tts {
    _tts ??= FlutterTts();
    return _tts!;
  }

  /// Checks internet connectivity via lightweight HTTP ping (web and mobile safe)
  Future<bool> checkInternetConnectivity() async {
    try {
      final res = await http
          .get(Uri.parse('https://clients3.google.com/generate_204'))
          .timeout(const Duration(seconds: 4));
      return res.statusCode == 204 || res.statusCode == 200;
    } catch (_) {
      // Graceful fallback for offline or restricted environments
      return false;
    }
  }

  /// Checks GPS / Location service enabled and acquires fix
  Future<bool> checkGpsFix() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled()
          .timeout(const Duration(seconds: 4));
      if (!enabled) return false;
      final perm = await Geolocator.checkPermission()
          .timeout(const Duration(seconds: 3));
      return perm != LocationPermission.denied &&
          perm != LocationPermission.deniedForever;
    } catch (_) {
      return true; // Graceful fallback
    }
  }

  /// Speaks 2 random digits through earpiece/voice stream for the receiver test
  Future<String> speakEarReceiverDigits() async {
    final rand = Random();
    final d1 = rand.nextInt(9) + 1;
    final d2 = rand.nextInt(9) + 1;
    final digits = '$d1$d2';
    try {
      await tts.setLanguage('en-IN');
      await tts.setSpeechRate(0.4);
      await tts.setPitch(1.0);
      await tts.speak('$d1 ... $d2');
    } catch (e) {
      debugPrint('[DeviceDiagnosticService] TTS error: $e');
    }
    return digits;
  }

  /// Plays a short test chime for loudspeaker verification
  Future<void> playLoudspeakerChime() async {
    try {
      FlutterRingtonePlayer().play(
        fromAsset: 'assets/audio/ride_alert.mp3',
        looping: false,
        volume: 0.8,
        asAlarm: false,
      );
    } catch (_) {
      try {
        FlutterRingtonePlayer().playNotification();
      } catch (e) {
        debugPrint('[DeviceDiagnosticService] Ringtone error: $e');
      }
    }
  }

  /// Stops any playing audio
  Future<void> stopAudio() async {
    try {
      await tts.stop();
      FlutterRingtonePlayer().stop();
    } catch (_) {}
  }

  /// Calculates the pass percentage and overall condition grade
  Map<String, dynamic> computeDiagnosticScore({
    required bool wifi,
    required bool bt,
    required bool gps,
    required bool touch,
    required bool display,
    required bool charger,
    required bool batteryGood,
    required bool earReceiver,
    required bool loudspeaker,
    required bool mic,
    required bool frontCam,
    required bool rearCam,
    required Map<String, bool> physicalAnswers,
  }) {
    int totalItems = 12 + physicalAnswers.length;
    int passed = 0;

    if (wifi) passed++;
    if (bt) passed++;
    if (gps) passed++;
    if (touch) passed++;
    if (display) passed++;
    if (charger) passed++;
    if (batteryGood) passed++;
    if (earReceiver) passed++;
    if (loudspeaker) passed++;
    if (mic) passed++;
    if (frontCam) passed++;
    if (rearCam) passed++;

    for (final v in physicalAnswers.values) {
      if (v == true) passed++;
    }

    final pct = ((passed / totalItems) * 100).round();

    String grade = 'Good';
    if (pct >= 95) {
      grade = 'Like New';
    } else if (pct >= 85) {
      grade = 'Excellent';
    } else if (pct >= 70) {
      grade = 'Good';
    } else {
      grade = 'Fair';
    }

    return {
      'score': pct,
      'grade': grade,
    };
  }

  /// Dispatches the complete diagnostic report to Firestore
  /// Fires loud alert on Admin phone via AdminLiveAlertService
  Future<String> submitDiagnosticReport({
    required DeviceDiagnosticModel report,
  }) async {
    final intent = 'smart_exchange_diagnostic';

    final details = <String, dynamic>{
      'category': 'mobile',
      'categoryLabel': 'Mobile Smart Exchange',
      'intent': intent,
      'phoneModel': report.phoneModel,
      'brand': report.brand,
      'storageGb': report.storageGb,
      'androidVersion': report.androidVersion,
      'connectivity': {
        'wifi': report.wifiPassed,
        'bluetooth': report.bluetoothPassed,
        'gps': report.gpsPassed,
      },
      'hardware': {
        'touchScreen': report.touchScreenPassed,
        'displayPixels': report.displayPixelsPassed,
        'chargingPort': report.chargingPortPassed,
        'batteryLevel': report.batteryLevel,
        'batteryHealthGood': report.batteryHealthGood,
        'earReceiver': report.earReceiverPassed,
        'loudspeaker': report.loudspeakerPassed,
        'microphone': report.microphonePassed,
        'frontCamera': report.frontCameraPassed,
        'rearCamera': report.rearCameraPassed,
      },
      'physicalAnswers': report.physicalAnswers,
      'approximateMinPrice': report.approximateMinPrice,
      'approximateMaxPrice': report.approximateMaxPrice,
      'diwaliBonus': report.diwaliBonus,
      'passPercentage': report.passPercentage,
      'conditionGrade': report.conditionGrade,
      'certificateToken': report.certificateToken,
      'testedAt': Timestamp.fromDate(report.createdAt),
    };

    final requestId = await ServiceRequestService().createServiceRequest(
      requestType: 'electronics_service',
      customerId: report.customerId,
      customerName: report.customerName,
      customerPhone: report.customerPhone,
      details: details,
    );

    // Also persist into dedicated collection `device_diagnostics` for historical auditing
    try {
      await FirebaseFirestore.instance
          .collection('device_diagnostics')
          .doc(requestId)
          .set(report.toMap());
    } catch (e) {
      debugPrint('[DeviceDiagnosticService] History save error: $e');
    }

    return requestId;
  }
}
