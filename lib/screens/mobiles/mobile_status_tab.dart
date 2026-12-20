// ================================================================
// MobileStatusTab — "Order & Service Status"
// ================================================================
// Everything the customer has going with the Mobile Hub in one list:
// purchase enquiries, repair bookings, and sell-your-phone enquiries.
//
// All three are 'electronics_service' requests carrying
// details.category == 'mobile', so this is ONE equality-filtered query
// (customerId + requestType) with a client-side category filter — no
// composite index, no second query, no new collection.
//
// One-shot .get() with pull-to-refresh rather than a live listener:
// a customer checking status doesn't need sub-second updates, and the
// per-request tracking screen (which they open to actually watch
// progress) already attaches a live listener for the one request they
// care about.
// ================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/signature_mobile_models.dart';
import '../../services/db_usage_tracker.dart';
import '../../services/auth_service.dart';
import '../../widgets/auth/auth_gate_sheet.dart';
import '../service_request_tracking_screen.dart';
import 'mobile_hub_screen.dart';
import 'mobile_diwali_banner.dart';
import 'signature_order_tracking_sheet.dart';

class MobileStatusTab extends StatefulWidget {
  const MobileStatusTab({super.key});

  @override
  State<MobileStatusTab> createState() => _MobileStatusTabState();
}

class _MobileStatusTabState extends State<MobileStatusTab>
    with AutomaticKeepAliveClientMixin {
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs = const [];
  // Signature Allin1 store purchases live in their own collection, so
  // they never appeared here — a customer who bought a phone had no
  // place in the hub to find that order again.
  List<SignatureOrder> _storeOrders = const [];
  bool _loading = true;
  String? _error;
  StreamSubscription<User?>? _authSubscription;
  int _loadVersion = 0;
  String? _lastAuthUid;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _lastAuthUid = FirebaseAuth.instance.currentUser?.uid;
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      // Firebase emits the current auth state immediately when the listener
      // is attached. Avoid repeating the initial status read for the same
      // UID; a real sign-in/sign-out still changes the UID and reloads.
      if (user?.uid == _lastAuthUid) return;
      _lastAuthUid = user?.uid;
      _load();
    });
    _load();
  }

  @override
  void dispose() {
    _loadVersion++;
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    final user = FirebaseAuth.instance.currentUser;
    if (!AuthService().isRealUser || user == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _docs = const [];
          _storeOrders = const [];
          _error = null;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    final failures = <String>[];
    var mobileDocs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    var storeOrders = <SignatureOrder>[];
    try {
      // Equality filters only, no orderBy — avoids needing a composite
      // index (same convention as streamCustomerRequests). Sorted below.
      final snap = await FirebaseFirestore.instance
          .collection('service_requests')
          .where('customerId', isEqualTo: user.uid)
          .where('requestType', isEqualTo: 'electronics_service')
          .get();

      DbUsageTracker.instance
          .recordRead(snap.docs.length, 'mobile_hub', 'my_status');

      // Keep only the Mobile Hub's own requests — an NJ Tech Store
      // laptop/TV booking is also 'electronics_service' and belongs in
      // that screen's status tab, not here.
      mobileDocs = snap.docs.where((d) {
        final details = d.data()['details'];
        if (details is! Map) return false;
        return details['category'] == 'mobile';
      }).toList();

      mobileDocs.sort((a, b) {
        final at = a.data()['createdAt'];
        final bt = b.data()['createdAt'];
        if (at is! Timestamp && bt is! Timestamp) return 0;
        if (at is! Timestamp) return 1;
        if (bt is! Timestamp) return -1;
        return bt.compareTo(at);
      });
    } catch (e) {
      debugPrint('[MobileStatusTab] service requests load failed: $e');
      failures.add('Service requests could not be loaded.');
    }
    // Fetch independently: either collection can still be shown if the other fails.
    try {
      final orderSnap = await FirebaseFirestore.instance
          .collection('signature_orders')
          .where('customerId', isEqualTo: user.uid)
          .get();
      DbUsageTracker.instance
          .recordRead(orderSnap.docs.length, 'mobile_hub', 'my_store_orders');
      storeOrders = orderSnap.docs.map(SignatureOrder.fromFirestore).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (e) {
      debugPrint('[MobileStatusTab] store orders load failed: $e');
      failures.add('Store orders could not be loaded.');
    }

    if (!mounted ||
        version != _loadVersion ||
        FirebaseAuth.instance.currentUser?.uid != user.uid) return;
    setState(() {
      _docs = mobileDocs;
      _storeOrders = storeOrders;
      _loading = false;
      _error =
          failures.isEmpty ? null : '${failures.join(' ')} Pull down to retry.';
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        MobileHubHeader(
          title: 'Order & Service Status',
          subtitle: 'Store orders, repairs and sell / exchange enquiries',
          trailing: IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
          ),
        ),
        const MobileDiwaliBanner(
          asset: 'assets/images/mobile_diwali/orders.png',
          title: 'Your Diwali orders',
          subtitle: 'Orders, repairs and exchange requests in one place',
        ),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: kMobPink, strokeWidth: 2),
      );
    }

    if (!AuthService().isRealUser) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _emptyState(
              Icons.lock_outline_rounded,
              'Sign in to see your mobile orders and repairs.',
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () async {
                final signedIn = await showAuthGateSheet(
                  context,
                  reason: 'Sign in to see your mobile orders and repairs',
                );
                if (signedIn && mounted) await _load();
              },
              icon: const Icon(Icons.login_rounded),
              label: const Text('Sign in'),
            ),
          ],
        ),
      );
    }

    if (_docs.isEmpty && _storeOrders.isEmpty) {
      return RefreshIndicator(
        color: kMobPink,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 60),
            _emptyState(
              _error != null
                  ? Icons.cloud_off_rounded
                  : Icons.receipt_long_rounded,
              _error ??
                  'Nothing here yet.\nYour phone orders and repairs will show up here.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: kMobPink,
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        itemCount:
            _storeOrders.length + _docs.length + (_error == null ? 0 : 1),
        itemBuilder: (context, index) {
          if (_error != null && index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(_error!, style: const TextStyle(color: kMobMuted)),
            );
          }
          final i = index - (_error == null ? 0 : 1);
          return i < _storeOrders.length
              ? _buildStoreOrderCard(_storeOrders[i])
              : _buildCard(_docs[i - _storeOrders.length]);
        },
      ),
    );
  }

  Widget _emptyState(IconData icon, String message) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: kMobMuted, size: 54),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(color: kMobMuted, fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildCard(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final details = (data['details'] is Map)
        ? data['details'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final intent = (details['intent'] as String?) ?? '';
    final status = (data['status'] as String?) ?? 'pending';
    final ts = data['createdAt'];
    final when = ts is Timestamp
        ? '${ts.toDate().day}/${ts.toDate().month}/${ts.toDate().year}'
        : '';

    final meta = _intentMeta(intent);
    final statusColor = _statusColor(status);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ServiceRequestTrackingScreen(
              requestId: doc.id,
              requestType: 'electronics_service',
            ),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kMobSurface,
            borderRadius: BorderRadius.circular(kMobRadius),
            border: Border.all(color: kMobBorder),
            boxShadow: kMobCardShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: meta.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(meta.icon, color: meta.color, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meta.label,
                      style: GoogleFonts.outfit(
                        color: kMobText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (details['phoneModel'] as String?)?.trim().isNotEmpty ??
                              false
                          ? details['phoneModel'] as String
                          : ((details['issue'] as String?) ?? '')
                              .split('\n')
                              .first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          GoogleFonts.outfit(color: kMobMuted, fontSize: 11.5),
                    ),
                    if (when.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        when,
                        style:
                            GoogleFonts.outfit(color: kMobMuted, fontSize: 10),
                      ),
                    ],
                    if (details['adminVerifiedMin'] != null &&
                        details['adminVerifiedMax'] != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.verified_rounded,
                            color: kMobGreen,
                            size: 13,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Verified: ₹${details['adminVerifiedMin']} – ₹${details['adminVerifiedMax']}',
                            style: GoogleFonts.outfit(
                              color: kMobGreen,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _statusLabel(status),
                  style: GoogleFonts.outfit(
                    color: statusColor,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStoreOrderCard(SignatureOrder order) {
    final first = order.items.isNotEmpty ? order.items.first : null;
    final more =
        order.items.length > 1 ? ' +${order.items.length - 1} more' : '';
    final d = order.createdAt;
    final statusColor = switch (order.status) {
      SignatureOrderStatus.delivered => kMobGreen,
      SignatureOrderStatus.cancelled => kMobRed,
      SignatureOrderStatus.placed => kMobMuted,
      _ => kMobPink,
    };
    final statusLabel = switch (order.status) {
      SignatureOrderStatus.placed => 'PLACED',
      SignatureOrderStatus.confirmed => 'CONFIRMED',
      SignatureOrderStatus.dispatched => 'ON THE WAY',
      SignatureOrderStatus.delivered => 'DELIVERED',
      SignatureOrderStatus.cancelled => 'CANCELLED',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () =>
            SignatureOrderTrackingSheet.show(context, orderId: order.orderId),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kMobSurface,
            borderRadius: BorderRadius.circular(kMobRadius),
            border: Border.all(color: kMobPink.withValues(alpha: 0.35)),
            boxShadow: kMobCardShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: kMobPink.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.shopping_bag_rounded,
                    color: kMobPink, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Signature Allin1 order',
                      style: GoogleFonts.outfit(
                        color: kMobText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${first?.productName ?? 'Order'}$more · ₹${order.totalAmount.toStringAsFixed(0)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          GoogleFonts.outfit(color: kMobMuted, fontSize: 11.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${d.day}/${d.month}/${d.year}',
                      style: GoogleFonts.outfit(color: kMobMuted, fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  statusLabel,
                  style: GoogleFonts.outfit(
                    color: statusColor,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  _IntentMeta _intentMeta(String intent) {
    switch (intent) {
      case 'buy_new_mobile':
        return const _IntentMeta(
          'New phone purchase',
          Icons.smartphone_rounded,
          kMobPink,
        );
      case 'buy_used_mobile':
        return const _IntentMeta(
          'Used phone purchase',
          Icons.autorenew_rounded,
          kMobBlue,
        );
      case 'sell_used_mobile':
        return const _IntentMeta(
          'Sell your phone',
          Icons.sell_rounded,
          kMobGold,
        );
      case 'exchange_used_mobile':
        return const _IntentMeta(
          'Exchange your phone',
          Icons.swap_horiz_rounded,
          kMobPink,
        );
      case 'mobile_repair':
        return const _IntentMeta(
          'Mobile repair',
          Icons.build_circle_outlined,
          kMobGreen,
        );
      default:
        return const _IntentMeta(
          'Mobile request',
          Icons.smartphone_rounded,
          kMobMuted,
        );
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'completed':
        return kMobGreen;
      case 'cancelled':
        return kMobRed;
      case 'pending':
      case 'admin_review':
        return kMobGold;
      default:
        return kMobBlue;
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'pending':
        return 'PENDING';
      case 'admin_review':
        return 'IN REVIEW';
      case 'hero_assigned':
        return 'ASSIGNED';
      case 'in_progress':
        return 'IN PROGRESS';
      case 'nearing_completion':
        return 'ALMOST DONE';
      case 'completed':
        return 'COMPLETED';
      case 'cancelled':
        return 'CANCELLED';
      default:
        return status.toUpperCase().replaceAll('_', ' ');
    }
  }
}

class _IntentMeta {
  final String label;
  final IconData icon;
  final Color color;
  const _IntentMeta(this.label, this.icon, this.color);
}
