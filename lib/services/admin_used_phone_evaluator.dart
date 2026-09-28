// ================================================================
// AdminUsedPhoneEvaluator — Admin Auto-Evaluation for Used Mobiles
// ================================================================
// When a customer submits a sell or exchange request with phone photos,
// this service runs on the admin device (in the background via
// AdminLiveAlertService) to:
//   1. Download the customer's front/back photos from Cloudinary.
//   2. Run PhoneConditionVisionService using the Admin's Gemini API key.
//   3. Calculate the official verified valuation range using
//      used_phone_valuation.dart (deterministic Erode market pricing).
//   4. Update Firestore `service_requests/{id}` with verified numbers
//      and AI vision findings.
//   5. Post a notification to the customer's `notifications` feed
//      so Chitti can announce the verified range to the customer.
//   6. Trigger a local Admin notification on the admin device.
// ================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/mobile_models.dart';
import 'admin_alert_notification_service.dart';
import 'phone_condition_vision_service.dart';
import 'used_phone_valuation.dart';

class AdminUsedPhoneEvaluator {
  AdminUsedPhoneEvaluator._();
  static final AdminUsedPhoneEvaluator instance = AdminUsedPhoneEvaluator._();

  static const Duration _downloadTimeout = Duration(seconds: 15);

  /// Evaluates a newly received service request if it is a sell/exchange enquiry.
  /// Returns true if it was evaluated and notified, false otherwise.
  Future<bool> evaluateAndNotify({
    required String requestId,
    required Map<String, dynamic> data,
  }) async {
    final details = (data['details'] as Map<String, dynamic>?) ?? {};
    final intent = (details['intent'] as String?) ?? '';

    // Only process sell/exchange enquiries
    if (intent != 'sell_used_mobile' && intent != 'exchange_used_mobile') {
      return false;
    }

    // Skip if already evaluated
    if (details['adminAutoEvaluated'] == true) {
      return false;
    }

    final customerId = (data['customerId'] as String?) ?? '';
    final customerName = (data['customerName'] as String?) ?? 'Customer';
    final phoneModel = (details['phoneModel'] as String?) ?? 'Phone';
    final brand = details['brand'] as String?;
    final storageGb = (details['storageGb'] as num?)?.toInt();
    final conditionGrade = (details['conditionGrade'] as String?) ?? 'Good';
    final declaredIssues = (details['issues'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    final declaredAccessories = (details['accessories'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    final frontUrl = details['phonePhotoUrl'] as String?;
    final backUrl = details['phoneBackPhotoUrl'] as String?;

    debugPrint(
      '[AdminUsedPhoneEvaluator] Evaluating request $requestId for $phoneModel ($customerName)...',
    );

    // 1. Download photos
    final photos = <Uint8List>[];
    if (frontUrl != null && frontUrl.isNotEmpty) {
      try {
        final res = await http.get(Uri.parse(frontUrl)).timeout(_downloadTimeout);
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          photos.add(res.bodyBytes);
        }
      } catch (e) {
        debugPrint('[AdminUsedPhoneEvaluator] Front photo download failed: $e');
      }
    }
    if (backUrl != null && backUrl.isNotEmpty) {
      try {
        final res = await http.get(Uri.parse(backUrl)).timeout(_downloadTimeout);
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          photos.add(res.bodyBytes);
        }
      } catch (e) {
        debugPrint('[AdminUsedPhoneEvaluator] Back photo download failed: $e');
      }
    }

    // 2. Vision assessment via Gemini
    PhoneVisionReport? report;
    if (photos.isNotEmpty) {
      try {
        report = await PhoneConditionVisionService.instance.assess(
          photos: photos,
          declaredModel: phoneModel,
        );
      } catch (e) {
        debugPrint('[AdminUsedPhoneEvaluator] Vision assessment failed: $e');
      }
    }

    // 3. Compute effective condition grade (vision can lower, never raise)
    String effectiveGrade = conditionGrade;
    if (report?.suggestedGrade != null) {
      const order = kUsedConditionGrades;
      final aiIdx = order.indexOf(report!.suggestedGrade!);
      final curIdx = order.indexOf(conditionGrade);
      if (aiIdx >= 0 && curIdx >= 0 && aiIdx > curIdx) {
        effectiveGrade = report.suggestedGrade!;
      }
    }

    // 4. Combine issues
    final allIssues = <PhoneIssue>{};
    for (final issue in PhoneIssue.values) {
      if (declaredIssues.contains(issue.label) ||
          declaredIssues.contains(issue.name)) {
        allIssues.add(issue);
      }
    }
    if (report != null) {
      allIssues.addAll(report.issues);
    }

    // 5. Combine accessories
    final allAccessories = <PhoneAccessory>{};
    for (final acc in PhoneAccessory.values) {
      if (declaredAccessories.contains(acc.label) ||
          declaredAccessories.contains(acc.name)) {
        allAccessories.add(acc);
      }
    }

    // 6. Valuation calculation via used_phone_valuation
    int? verifiedMin;
    int? verifiedMax;
    final isExchange = intent == 'exchange_used_mobile';

    if (brand != null && storageGb != null) {
      final brandCatalog = kUsedPhoneCatalog[brand];
      if (brandCatalog != null) {
        final catalogModel = brandCatalog.cast<UsedPhoneModel?>().firstWhere(
              (m) =>
                  m != null &&
                  phoneModel.toLowerCase().contains(m.name.toLowerCase()),
              orElse: () => null,
            );
        if (catalogModel != null) {
          final valuation = estimateUsedPhone(
            brand: brand,
            model: catalogModel,
            storageGb: storageGb,
            grade: effectiveGrade,
            issues: allIssues,
            accessories: allAccessories,
          );
          if (valuation != null) {
            verifiedMin =
                isExchange ? valuation.exchangeMin : valuation.minPrice;
            verifiedMax =
                isExchange ? valuation.exchangeMax : valuation.maxPrice;
          }
        }
      }
    }

    // Fallback to customer estimate or range in details if catalog didn't match
    verifiedMin ??= (details['estimateMin'] as num?)?.toInt();
    verifiedMax ??= (details['estimateMax'] as num?)?.toInt();

    final rangeStr = (verifiedMin != null && verifiedMax != null)
        ? '₹${formatRupees(verifiedMin)} – ₹${formatRupees(verifiedMax)}'
        : 'market rate';

    // 7. Update Firestore service request document
    try {
      await FirebaseFirestore.instance
          .collection('service_requests')
          .doc(requestId)
          .update({
        'details.adminAutoEvaluated': true,
        if (verifiedMin != null) 'details.adminVerifiedMin': verifiedMin,
        if (verifiedMax != null) 'details.adminVerifiedMax': verifiedMax,
        'details.adminVerifiedGrade': effectiveGrade,
        'details.adminAiNotes': report?.notes ?? '',
        'details.adminAiModel': report?.modelLabel ?? 'Allin1 Rule Engine',
        if (report?.screen != null) 'details.adminAiScreen': report!.screen,
        if (report?.body != null) 'details.adminAiBody': report!.body,
        if (report?.matchesModel != null)
          'details.adminAiMatches': report!.matchesModel,
        'details.adminEvaluatedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('[AdminUsedPhoneEvaluator] Firestore update failed: $e');
    }

    // 8. Send notification to Customer's notifications feed
    if (customerId.isNotEmpty) {
      try {
        final message =
            'Unga $phoneModel market-la $rangeStr varai pogum! NJ Tech team direct-aa ungalukku call panni pickup arrange pannuvom.';

        await FirebaseFirestore.instance.collection('notifications').add(
          <String, dynamic>{
            'userId': customerId,
            'title': '📱 Chitti: Phone Valuation Verified!',
            'message': message,
            'type': 'used_phone_verified',
            'requestId': requestId,
            'phoneModel': phoneModel,
            if (verifiedMin != null) 'verifiedMin': verifiedMin,
            if (verifiedMax != null) 'verifiedMax': verifiedMax,
            'rangeText': rangeStr,
            'intent': intent,
            'read': false,
            'createdAt': FieldValue.serverTimestamp(),
            'sentBy': 'chitti_admin_ai',
          },
        );
      } catch (e) {
        debugPrint(
          '[AdminUsedPhoneEvaluator] Customer notification failed: $e',
        );
      }
    }

    // 9. Alert Admin on Foreground
    unawaited(
      AdminAlertNotificationService.showForegroundAlert(
        title: '📱 Used Phone Evaluated: $phoneModel',
        body: '$customerName • $rangeStr (Verified by Gemini)',
        payloadId: 'request_$requestId',
        type: 'admin_phone_evaluated',
      ),
    );

    return true;
  }
}
