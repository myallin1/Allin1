// ================================================================
// HeroBookingStatusScreen — "Booking Status" button destination
// ================================================================
// Per Nizam's correction: hero_booking, custom_food_order,
// electronics_service and grocery_order must all use the SAME bottom
// page-split pattern already proven for Food Genie (custom_food_
// order_screen.dart) and NJ Tech (nj_tech_store_screen.dart) — a
// "Book" button on one side, a "Booking Status" button on the other
// that opens a LIST of the customer's past + current tasks. Tapping a
// list item opens that task's own detail/tracking page. This is
// deliberately NOT an auto-redirect on tile tap — the customer always
// lands on the form first and chooses to check status themselves,
// exactly like Food Genie's "Order Status" button.
//
// Mirrors food_order_status_screen.dart's structure. Shows every
// hero_booking request (old + active) — not just the still-open ones
// the inline _ActiveHeroBookingCard used to show — so nothing from a
// customer's history goes missing. Tapping opens
// HeroBookingTrackingScreen(requestId), the richer tracker with
// task-details, estimate-approval, payment and rating UI.
// ================================================================
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/service_request_model.dart';
import '../services/firestore_usage_tracking.dart';
import '../utils/service_request_labels.dart';
import '../widgets/status_badge.dart';
import 'hero_booking_tracking_screen.dart';
import 'hero_search_radar_screen.dart';

const Color _kPink = Color(0xFFFF4FA3);

class HeroBookingStatusScreen extends StatelessWidget {
  const HeroBookingStatusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final theme = Theme.of(context);
    final bg = theme.scaffoldBackgroundColor;
    final text = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: text, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Booking Status',
            style: GoogleFonts.outfit(
                color: text, fontWeight: FontWeight.w800, fontSize: 18)),
        centerTitle: true,
      ),
      body: user == null
          ? Center(
              child: Text('Please sign in to see your bookings.',
                  style: GoogleFonts.outfit(color: muted)),
            )
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              // No .orderBy('createdAt') — combining it with the two
              // equality filters below needs a composite index. Sorted
              // client-side instead, same pattern as
              // food_order_status_screen.dart.
              stream: FirebaseFirestore.instance
                  .collection('service_requests')
                  .where('customerId', isEqualTo: user.uid)
                  .where('requestType', isEqualTo: 'hero_booking')
                  .limit(30)
                  .trackedSnapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                      child: CircularProgressIndicator(color: _kPink));
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text('Could not load your bookings.',
                        style: GoogleFonts.outfit(color: muted)),
                  );
                }
                final requests = (snapshot.data?.docs ?? [])
                    .map((d) =>
                        ServiceRequestModel.fromFirestore(d.data(), d.id))
                    .toList()
                  ..sort((a, b) {
                    final at = a.createdAt;
                    final bt = b.createdAt;
                    if (at == null || bt == null) return 0;
                    return bt.compareTo(at);
                  });
                if (requests.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('🦸', style: TextStyle(fontSize: 48)),
                          const SizedBox(height: 12),
                          Text('No Hero Bookings yet',
                              style: GoogleFonts.outfit(
                                  color: text,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16)),
                          const SizedBox(height: 6),
                          Text(
                            'Tasks you book will show up here with live status.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                                color: muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: requests.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, i) =>
                      _HeroBookingStatusCard(request: requests[i]),
                );
              },
            ),
    );
  }
}

class _HeroBookingStatusCard extends StatelessWidget {
  final ServiceRequestModel request;

  const _HeroBookingStatusCard({required this.request});

  @override
  Widget build(BuildContext context) {
    final details = request.rawDetails;
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final text = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    final status = request.status.isNotEmpty ? request.status : 'pending';

    final category = (details['category'] as String?)?.trim();
    final title = (category != null && category.isNotEmpty)
        ? category.replaceAll('_', ' ')
        : 'Hero Booking';
    final subtitle = (details['taskDescription'] as String?)?.trim() ?? '';

    // Still searching for a hero — reopen the radar screen so the
    // customer picks up exactly where they left off, instead of a bare
    // status stepper with no live search visual. Any other status
    // (hero_assigned onward) opens the full tracker as before.
    final isStillSearching = status == 'pending' || status == 'admin_review';

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => isStillSearching
              ? HeroSearchRadarScreen(
                  requestId: request.requestId,
                  serviceLabel: heroBookingCategoryLabel(category) ?? 'Hero',
                )
              : HeroBookingTrackingScreen(requestId: request.requestId),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFEEEEF5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.outfit(
                        color: text,
                        fontSize: 14,
                        fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(subtitle,
                        style: TextStyle(color: muted, fontSize: 12),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            StatusBadge(requestType: 'hero_booking', status: status),
          ],
        ),
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
        .add(DiagnosticsProperty<ServiceRequestModel>('request', request));
  }
}
