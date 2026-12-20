// ================================================================
// used_phone_customer_chitti_service.dart — Chitti Phone Valuation Announcement
// ================================================================
// Listens for verified phone valuations from the Admin AI on the customer side.
// When an evaluation is verified and posted to the customer's notifications,
// Chitti opens the overlay bubble and announces the verified market range
// ("Unga phone market-la ₹X–₹Y varai pogum") with voice and interactive chips.
// ================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'guru_overlay_service.dart';
import 'firestore_usage_tracking.dart';

class UsedPhoneCustomerChittiService {
  UsedPhoneCustomerChittiService._();
  static final UsedPhoneCustomerChittiService instance =
      UsedPhoneCustomerChittiService._();

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  final Set<String> _handledDocIds = <String>{};

  void start() {
    stop();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final since = Timestamp.fromDate(
      DateTime.now().subtract(const Duration(minutes: 5)),
    );

    _sub = FirebaseFirestore.instance
        .collection('notifications')
        .where('userId', isEqualTo: user.uid)
        // Keep the live query to a single equality filter.  The previous
        // four-field query required a composite Firestore index and silently
        // disabled this customer-side announcement on projects where that
        // index had not been deployed.  The remaining, small result set is
        // filtered locally below.
        .limit(50)
        .trackedSnapshots(
          screen: 'used_phone_chitti',
          action: 'verified_notifications',
        )
        .listen(
      (snap) {
        for (final change in snap.docChanges) {
          if (change.type != DocumentChangeType.added) continue;
          final data = change.doc.data() ?? const <String, dynamic>{};
          final createdAt = data['createdAt'];
          final createdAtDate = createdAt is Timestamp
              ? createdAt.toDate()
              : createdAt is DateTime
                  ? createdAt
                  : null;
          if (data['type'] != 'used_phone_verified' ||
              data['read'] != false ||
              createdAtDate == null ||
              createdAtDate.isBefore(since.toDate())) {
            continue;
          }
          final docId = change.doc.id;
          if (_handledDocIds.add(docId)) {
            _announceValuation(docId, data);
          }
        }
      },
      onError: (Object e) {
        debugPrint('[UsedPhoneCustomerChitti] notifications error: $e');
      },
    );
  }

  void _announceValuation(String docId, Map<String, dynamic> data) {
    try {
      final phoneModel = (data['phoneModel'] as String?) ?? 'Your phone';
      final rangeText = (data['rangeText'] as String?) ?? 'market rate';
      final intent = data['intent'] as String?;
      final isExchange = intent == 'exchange_used_mobile';

      final customMessage = data['message'] as String?;
      final announcement = (customMessage?.isNotEmpty ?? false)
          ? customMessage!
          : 'வணக்கம் boss! Unga $phoneModel-oda photos-ai verify pannittom. Market-la idhu $rangeText varai pogum! NJ Tech team ungalukku call panni pickup arrange pannuvom.';

      // Announce via Chitti overlay with text and speech
      GuruOverlayService.instance.announceAssistantMessage(
        announcement,
        suggestions: [
          'Track request',
          if (isExchange) 'Store mobiles' else 'Exchange phone',
        ],
      );

      // Mark notification as read so it isn't announced again
      unawaited(
        FirebaseFirestore.instance
            .collection('notifications')
            .doc(docId)
            .update({'read': true}),
      );
    } catch (e) {
      debugPrint('[UsedPhoneCustomerChitti] announce failed: $e');
    }
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _handledDocIds.clear();
  }
}
