// ================================================================
// FoodOrderStatusScreen — "Order Status" button destination
// ================================================================
// Per Nizam's request: the Food Genie page bottom is split into two
// buttons — "Order Food" (place a new order) and "Order Status" (jump
// straight here instead of scrolling down to "My Orders"). Shows every
// food order this customer has placed, from BOTH pipelines that exist
// in this app: the free-text 'custom_food_order' ("tell us what you
// want") and the catalog/menu-based 'catalog_food_order' (ordering
// directly off a seller's menu via seller_detail_screen.dart) — a
// single where-in query covers both, so nothing is missed regardless
// of which flow the customer used. Tapping any order opens the same
// graphical step tracker (ServiceRequestTrackingScreen) already used
// elsewhere in the app.
// ================================================================
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/service_request_model.dart';
import '../services/firestore_usage_tracking.dart';
import '../widgets/status_badge.dart';
import 'service_request_tracking_screen.dart';

const Color _kPink = Color(0xFFFF4FA3);

const List<String> _kFoodOrderRequestTypes = [
  'custom_food_order',
  'catalog_food_order'
];

class FoodOrderStatusScreen extends StatelessWidget {
  const FoodOrderStatusScreen({super.key});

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
              // NOTE: deliberately no .orderBy('createdAt') here — an
              // equality/whereIn filter combined with orderBy on a
              // DIFFERENT field needs a Firestore composite index (the
              // exact "requires an index" crash already root-caused and
              // fixed once this session in usage_billing_service.dart).
              // Sorted client-side below instead, on what's normally a
              // small per-customer result set.
              stream: FirebaseFirestore.instance
                  .collection('service_requests')
                  .where('customerId', isEqualTo: user.uid)
                  .where('requestType', whereIn: _kFoodOrderRequestTypes)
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
                          const Text('🍽️', style: TextStyle(fontSize: 48)),
                          const SizedBox(height: 12),
                          Text('No food orders yet',
                              style: GoogleFonts.outfit(
                                   color: text,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16)),
                          const SizedBox(height: 6),
                          Text(
                            'Orders you place will show up here with live status.',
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
                      _FoodOrderStatusCard(request: requests[i]),
                );
              },
            ),
    );
  }
}

class _FoodOrderStatusCard extends StatelessWidget {
  final ServiceRequestModel request;

  const _FoodOrderStatusCard({required this.request});

  @override
  Widget build(BuildContext context) {
    final requestType = request.requestType.isNotEmpty
        ? request.requestType
        : 'custom_food_order';
    final details = request.rawDetails;
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final text = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    final status = request.status.isNotEmpty ? request.status : 'pending';

    // The two pipelines shape `details` differently — this renders
    // whichever shape is present without assuming one or the other.
    String title;
    String subtitle;
    if (requestType == 'catalog_food_order') {
      title = (details['sellerName'] as String?)?.trim().isNotEmpty ?? false
          ? details['sellerName'] as String
          : 'Shop order';
      final items = (details['items'] as List<dynamic>?) ?? [];
      subtitle = items
          .whereType<Map>()
          .map((it) => '${it['quantity'] ?? 1} × ${it['name'] ?? 'Item'}')
          .join(', ');
    } else {
      final shop = (details['restaurantOrPreference'] as String?)?.trim();
      title = (shop != null && shop.isNotEmpty) ? shop : 'Custom food order';
      // details['items'] may now be the structured List<Map>
      // {sNo, name, qty} shape (see quick_order_line_items.dart) or the
      // legacy plain String — handle both.
      final itemsRaw = details['items'];
      if (itemsRaw is List) {
        subtitle = itemsRaw
            .whereType<Map>()
            .map((it) => '${it['qty'] ?? ''} ${it['name'] ?? ''}'.trim())
            .where((s) => s.isNotEmpty)
            .join(', ');
      } else {
        subtitle = (itemsRaw as String?)?.trim() ?? '';
      }
    }

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ServiceRequestTrackingScreen(
            requestId: request.requestId,
            requestType: requestType,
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
            StatusBadge(requestType: requestType, status: status),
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
