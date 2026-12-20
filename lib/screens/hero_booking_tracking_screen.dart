// ================================================================
// hero_booking_tracking_screen.dart — Broadcast Order System:
// Hero Booking detail tracking screen.
//
// Unlike service_request_tracking_screen.dart (keyed by a single
// requestId passed in by the caller), this screen is keyed by the
// current customer: it queries their most recent, not-yet-completed
// hero_booking request live, the same way the dashboard's
// _ActiveHeroBookingCard resolves which request to show. This means
// it stays correct even if a newer hero-booking request is created
// while this screen is open, and callers never need to already know
// a requestId to open it (e.g. reachable directly from the dashboard
// card with zero extra reads beyond what the card itself already
// does to render).
// ================================================================
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/service_request_model.dart';
import '../services/firestore_usage_tracking.dart';
import '../services/service_request_service.dart';
import '../services/theme_context_extensions.dart';
import '../utils/service_request_labels.dart';
import '../widgets/cancellation_reason_sheet.dart';
import '../widgets/estimate_approval_card.dart';
import '../widgets/rating_feedback_sheet.dart';
import '../widgets/stage_progress_tracker.dart';
import 'service_request_live_map_screen.dart';
import 'service_request_payment_screen.dart';
import '../widgets/status_badge.dart';

class HeroBookingTrackingScreen extends StatelessWidget {
  /// Which booking to show.
  ///
  /// Null keeps the original behaviour — track whichever hero_booking is
  /// the customer's most recent not-yet-finished one. That was fine when
  /// a customer could only ever have one live booking, but they can book
  /// several tasks at once, and then "most recent" is the wrong answer
  /// for every card except the newest. The booking list now passes the
  /// specific id it was tapped on.
  final String? requestId;

  const HeroBookingTrackingScreen({this.requestId, super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: context.colors.appBarForeground,
            size: 20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Hero Booking Status',
          style: GoogleFonts.outfit(
            color: context.colors.appBarForeground,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
      ),
      body: user == null
          ? Center(
              child: Text(
                'Please sign in to view your booking.',
                style: TextStyle(color: context.colors.mutedText),
              ),
            )
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              // Same 2-equality + orderBy(createdAt) shape already proven
              // in production by custom_food_order_screen.dart's
              // _buildMyOrders() — reuses that existing composite index,
              // no new index required. Limit 5 + client-side filter for
              // "not completed" avoids needing a 3rd inequality-filter
              // composite index just for this screen.
              stream: FirebaseFirestore.instance
                  .collection('service_requests')
                  .where('customerId', isEqualTo: user.uid)
                  .where('requestType', isEqualTo: 'hero_booking')
                  .orderBy('createdAt', descending: true)
                  // Was 5. A customer can queue up several tasks at
                  // once, and anything past the cap simply vanished.
                  .limit(20)
                  .trackedSnapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: CircularProgressIndicator(color: context.colors.accent),
                  );
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text(
                      'Could not load your booking.',
                      style: TextStyle(color: context.colors.mutedText),
                    ),
                  );
                }

                final docs = snapshot.data?.docs ?? [];
                QueryDocumentSnapshot<Map<String, dynamic>>? active;

                // Caller named a specific booking — show exactly that
                // one, regardless of how many others are live.
                if (requestId != null) {
                  for (final doc in docs) {
                    if (doc.id == requestId) {
                      active = doc;
                      break;
                    }
                  }
                }

                for (final doc in docs) {
                  if (active != null) break;
                  final docModel =
                      ServiceRequestModel.fromFirestore(doc.data(), doc.id);
                  final status = docModel.status;
                  // A cancelled task is finished, not "active" — without
                  // this it was picked as the current booking and stayed
                  // on screen with a live Cancel button.
                  if (status == 'cancelled') continue;
                  final paymentStatus = docModel.paymentStatus;
                  // customerRating has no model field (not even via
                  // rawDetails, which only covers the `details` submap) —
                  // it's written at document root, so read it directly.
                  final customerRating = doc.data()['customerRating'];
                  // A 'completed' task still counts as "active" here
                  // until it's actually paid — otherwise the customer
                  // could never reach the bill/pay step through this
                  // screen (Unified Hero Task System: completed tasks
                  // need a payment-collection phase before they're
                  // truly done, mirroring the ride flow's
                  // 'pending_collection' → 'paid' pattern). Also stays
                  // "active" once paid but not yet rated, so the rating
                  // prompt is reachable even on the cash-close path
                  // (hero's markServiceRequestPaymentReceived() never
                  // routes the customer through the payment screen, so
                  // this screen — which the customer is already on/
                  // returns to — is the only surface that can show it).
                  final fullyDone = status == 'completed' &&
                      paymentStatus == 'paid' &&
                      customerRating != null;
                  if (!fullyDone) {
                    active = doc;
                    break;
                  }
                }

                if (active == null) {
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No active Hero Booking right now.',
                        style: TextStyle(color: context.colors.mutedText, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                final model =
                    ServiceRequestModel.fromFirestore(active.data(), active.id);
                final status = model.status;
                final currentIndex = serviceRequestStatusIndex(status);
                final labels = serviceRequestLabelsFor('hero_booking');
                final etaLabel = heroBookingEtaLabel(status);
                final isAdminReview = status == 'admin_review';
                final isCancelled = status == 'cancelled';
                final heroName = model.assignedHeroName;
                final heroPhone = model.assignedHeroPhone;
                final details = model.rawDetails;
                final taskDescription =
                    (details['taskDescription'] as String?)?.trim();
                final categoryLabel =
                    heroBookingCategoryLabel(details['category'] as String?);
                final fromLocation =
                    (details['fromLocation'] as String?)?.trim();
                final location = (details['location'] as String?)?.trim();
                final specialInstructions =
                    (details['specialInstructions'] as String?)?.trim();
                final preferredTiming =
                    (details['preferredTiming'] as String?)?.trim();
                final scheduledLabel =
                    (preferredTiming != null && preferredTiming != 'asap')
                        ? DateTime.tryParse(preferredTiming)
                        : null;
                final createdAt = model.createdAt;
                final bookedAtLabel = createdAt != null
                    ? DateFormat('d MMM yyyy, h:mm a').format(createdAt)
                    : null;
                final estimatedAmount = model.estimatedAmount?.toDouble();
                final finalAmount = model.finalAmount?.toDouble();
                final paymentStatus = model.paymentStatus;
                final needsPayment =
                    status == 'completed' && paymentStatus != 'paid';
                final assignedHeroId = model.assignedHeroId;
                final estimateApprovedByCustomer =
                    model.estimateApprovedByCustomer;
                // Only relevant while the hero hasn't started yet — once
                // in_progress, the hero already got past the gate (see
                // hero_home_screen.dart's _advanceTo), so this card
                // stops being shown even if the field is somehow still
                // null/stale.
                final needsEstimateApproval = status == 'hero_assigned' &&
                    estimatedAmount != null &&
                    estimateApprovedByCustomer != true;
                // Covers the cash-close path: the hero's "Mark Payment
                // Received" action sets paymentStatus:'paid' directly
                // with no customer-facing screen involved, so this
                // screen (which the customer is already viewing, or
                // returns to) is what surfaces the rating prompt.
                final needsRating = status == 'completed' &&
                    paymentStatus == 'paid' &&
                    active.data()['customerRating'] == null;

                // Subtitles are index-aligned with `labels`; only the
                // currently-active stage's subtitle is ever shown by
                // StageProgressTracker, so it's fine that the others
                // are null.
                final subtitles = List<String?>.filled(labels.length, null);
                if (currentIndex < subtitles.length) {
                  subtitles[currentIndex] = etaLabel;
                }

                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Task details — what the customer asked for ────
                      // Requirement 3: the detail screen must show both
                      // "what I asked for" and "what stage it's at", not
                      // just the stage tracker.
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        margin: const EdgeInsets.only(bottom: 20),
                        decoration: BoxDecoration(
                          color: context.colors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: context.colors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (categoryLabel != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: context.colors.accent.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  categoryLabel,
                                  style: GoogleFonts.outfit(
                                    color: context.colors.accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (taskDescription != null &&
                                taskDescription.isNotEmpty) ...[
                              Text(
                                taskDescription,
                                style: GoogleFonts.outfit(
                                  color: context.colors.text,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            if (fromLocation != null && fromLocation.isNotEmpty)
                              _detailRow(context,
                                Icons.trip_origin_rounded,
                                'From',
                                fromLocation,
                              ),
                            if (location != null && location.isNotEmpty)
                              _detailRow(context,
                                Icons.place_rounded,
                                fromLocation != null ? 'To' : 'Location',
                                location,
                              ),
                            if (specialInstructions != null &&
                                specialInstructions.isNotEmpty)
                              _detailRow(context,
                                Icons.notes_rounded,
                                'Instructions',
                                specialInstructions,
                              ),
                            if (scheduledLabel != null)
                              _detailRow(context,
                                Icons.schedule_rounded,
                                'Scheduled for',
                                DateFormat('d MMM, h:mm a')
                                    .format(scheduledLabel),
                              ),
                            // Unified Hero Task System: manually-entered
                            // amount, shown as soon as the hero (or admin)
                            // sets it — before that, nothing is shown here
                            // rather than a misleading ₹0.
                            if (finalAmount != null)
                              _detailRow(context,
                                Icons.receipt_long_rounded,
                                'Final bill',
                                '₹${finalAmount.toStringAsFixed(0)}',
                              )
                            else if (estimatedAmount != null)
                              _detailRow(context,
                                Icons.payments_outlined,
                                'Estimated',
                                '₹${estimatedAmount.toStringAsFixed(0)}',
                              ),
                            if (bookedAtLabel != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Booked on $bookedAtLabel',
                                style: TextStyle(
                                  color: context.colors.mutedText,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (needsEstimateApproval)
                        EstimateApprovalCard(
                          requestId: active.id,
                          amount: estimatedAmount,
                        ),
                      if (needsPayment)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () => Navigator.push<void>(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => ServiceRequestPaymentScreen(
                                    requestId: active!.id,
                                  ),
                                ),
                              ),
                              icon: const Icon(
                                Icons.payments_rounded,
                                color: Colors.white,
                              ),
                              label: Text(
                                'View Bill & Pay',
                                style: GoogleFonts.outfit(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: context.colors.accent,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (needsRating)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          margin: const EdgeInsets.only(bottom: 20),
                          decoration: BoxDecoration(
                            color: context.colors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: context.colors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Rate your Hero',
                                style: GoogleFonts.outfit(
                                  color: context.colors.text,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              RatingFeedbackSheet(
                                completionCollection: 'service_requests',
                                docId: active.id,
                                rateeCollection:
                                    assignedHeroId != null ? 'heroes' : null,
                                rateeId: assignedHeroId,
                                onSubmitted: (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Thanks for rating your Hero!',
                                        ),
                                      ),
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      if (isAdminReview)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          margin: const EdgeInsets.only(bottom: 20),
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.orange.withValues(alpha: 0.3),
                            ),
                          ),
                          child: const Text(
                            'Our team is personally arranging a Hero for you — this may take a little longer than usual.',
                            style: TextStyle(
                              color: Colors.orange,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (heroName != null && heroName.isNotEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          margin: const EdgeInsets.only(bottom: 20),
                          decoration: BoxDecoration(
                            color: context.colors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: context.colors.border),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: context.colors.accent.withValues(alpha: 0.15),
                                child: Text(
                                  heroName.isNotEmpty
                                      ? heroName[0].toUpperCase()
                                      : 'H',
                                  style: TextStyle(
                                    color: context.colors.accent,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      heroName,
                                      style: GoogleFonts.outfit(
                                        color: context.colors.text,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'Your assigned Hero',
                                      style: TextStyle(
                                        color: context.colors.mutedText,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (heroPhone != null && heroPhone.isNotEmpty)
                                IconButton(
                                  onPressed: () async {
                                    final uri = Uri.parse('tel:$heroPhone');
                                    if (await canLaunchUrl(uri)) {
                                      await launchUrl(uri);
                                    }
                                  },
                                  icon: Icon(
                                    Icons.call_rounded,
                                    color: context.colors.accentTertiary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (status != 'completed' && status != 'admin_review')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () => Navigator.push<void>(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => ServiceRequestLiveMapScreen(
                                    requestId: active!.id,
                                  ),
                                ),
                              ),
                              icon: Icon(
                                Icons.map_rounded,
                                color: context.colors.accent,
                              ),
                              label: Text(
                                'Open in Maps',
                                style: GoogleFonts.outfit(
                                  color: context.colors.accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: context.colors.accent),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (isCancelled)
                        const CancelledRequestBanner()
                      else
                        StageProgressTracker(
                          stages: labels,
                          currentIndex: currentIndex,
                          stageSubtitles: subtitles,
                          compact: true,
                        ),
                      // Cancellable only up through 'hero_assigned' (index
                      // <= 1: pending/admin_review both map to 0, hero_
                      // assigned maps to 1) — once the hero has actually
                      // started (in_progress/nearing_completion), the
                      // customer can no longer self-cancel.
                      if (!isCancelled && currentIndex <= 1) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: () =>
                                _confirmAndCancel(context, active!.id),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                              side: const BorderSide(color: Colors.red),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text('Cancel Task'),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  // FIX (Cancellation Reason Analytics, Aug 11 2026): the reason sheet
  // replaces the old plain "Keep Task / Cancel Task" confirm dialog —
  // picking a reason IS the confirmation now, consistent with the ride
  // cancel flows. Backing out of the sheet without picking a reason
  // means no cancellation happens.
  Future<void> _confirmAndCancel(BuildContext context, String requestId) async {
    final reason = await showCancellationReasonSheet(context);
    if (reason == null || !context.mounted) return;

    try {
      await ServiceRequestService()
          .cancelServiceRequest(requestId, reason: reason);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Task cancelled.')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Could not cancel: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  // Requirement 4 support: small icon + label + value row used inside
  // the compact task-details card above.
  Widget _detailRow(BuildContext context, IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: context.colors.mutedText, size: 14),
          const SizedBox(width: 8),
          Expanded(
            child: RichText(
              text: TextSpan(
                children: [
                  TextSpan(
                    text: '$label: ',
                    style: TextStyle(
                      color: context.colors.mutedText,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(
                    text: value,
                    style: TextStyle(color: context.colors.text, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('requestId', requestId));
  }
}
