// ================================================================
// GroceryOrderStatusScreen — "Order Status" button destination
// ================================================================
// Same bottom page-split pattern as Food Genie (custom_food_order_
// screen.dart) and Hero Booking (hero_booking_status_screen.dart):
// Send Order + Order Status buttons instead of an auto-jump on tile
// tap. Mirrors food_order_status_screen.dart's structure — shows
// every grocery_order request (old + current), tapping opens
// ServiceRequestTrackingScreen for that specific request.
// ================================================================
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/service_request_model.dart';
import '../services/firestore_usage_tracking.dart';
import '../widgets/status_badge.dart';
import 'hero_search_radar_screen.dart';
import 'service_request_tracking_screen.dart';

const Color _kPink = Color(0xFFFF4FA3);

class GroceryOrderStatusScreen extends StatelessWidget {
  const GroceryOrderStatusScreen({super.key});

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
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              color: text, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Order Status',
            style: GoogleFonts.outfit(
                color: text, fontWeight: FontWeight.w800, fontSize: 18)),
        centerTitle: true,
      ),
      body: user == null
          ? Center(
              child: Text('Please sign in to see your orders.',
                  style: GoogleFonts.outfit(color: muted)),
            )
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              // No .orderBy('createdAt') — same composite-index
              // avoidance pattern as food_order_status_screen.dart.
              stream: FirebaseFirestore.instance
                  .collection('service_requests')
                  .where('customerId', isEqualTo: user.uid)
                  .where('requestType', isEqualTo: 'grocery_order')
                  .limit(30)
                  .trackedSnapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                      child: CircularProgressIndicator(color: _kPink));
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text('Could not load your orders.',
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
                          const Text('🛒', style: TextStyle(fontSize: 48)),
                          const SizedBox(height: 12),
                          Text('No grocery orders yet',
                              style: GoogleFonts.outfit(
                                  color: text,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16)),
                          const SizedBox(height: 6),
                          Text(
                            'Orders you send will show up here with live status.',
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
                      _GroceryOrderStatusCard(request: requests[i]),
                );
              },
            ),
    );
  }
}

class _GroceryOrderStatusCard extends StatelessWidget {
  final ServiceRequestModel request;

  const _GroceryOrderStatusCard({required this.request});

  @override
  Widget build(BuildContext context) {
    final details = request.rawDetails;
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final text = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    final status = request.status.isNotEmpty ? request.status : 'pending';

    final listText = (details['listText'] as String?)?.trim() ?? '';
    final title = listText.isNotEmpty ? listText : 'Grocery order';
    final subtitle = (details['deliveryAddress'] as String?)?.trim() ?? '';

    final isStillSearching = status == 'pending' || status == 'admin_review';

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => isStillSearching
              ? HeroSearchRadarScreen(
                  requestId: request.requestId,
                  serviceLabel: 'Grocery Seller',
                  matchedScreenBuilder: (id) => ServiceRequestTrackingScreen(
                    requestId: id,
                    requestType: 'grocery_order',
                  ),
                )
              : ServiceRequestTrackingScreen(
                  requestId: request.requestId,
                  requestType: 'grocery_order',
                ),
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
            StatusBadge(requestType: 'grocery_order', status: status),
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
