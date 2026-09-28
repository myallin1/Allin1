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
        .where('type', isEqualTo: 'used_phone_verified')
        .where('read', isEqualTo: false)
        .where('createdAt', isGreaterThan: since)
        .snapshots()
        .listen(
      (snap) {
        for (final change in snap.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final docId = change.doc.id;
            if (_handledDocIds.add(docId)) {
              _announceValuation(docId, change.doc.data() ?? {});
            }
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
