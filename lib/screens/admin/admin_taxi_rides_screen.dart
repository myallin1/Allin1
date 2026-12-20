// lib/screens/admin/admin_taxi_rides_screen.dart
// ================================================================
// AdminTaxiRidesScreen — focused "Taxi" monitoring view
// Live Firestore: all `rides` docs across every vehicle category
// (bike/auto/car/parcel/mini_truck/lorry/emergency_manpower) — "Taxi"
// is the umbrella for all vehicle-based rides, not filtered further.
//
// Adapted from AdminDashboardScreen's existing _buildRidesList() tab
// (same query, same row rendering, same helpers, same UTR-verify
// dialog) rather than a shared extraction, so admin_dashboard_screen.dart
// stays completely untouched — see Commit 2 plan discussion. Any
// future fix to this rendering logic needs to be mirrored manually in
// both places; that duplication is the accepted tradeoff for this
// commit's "don't touch the other screen" constraint.
// ================================================================

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/admin_deletion_service.dart';
import '../../services/firestore_usage_tracking.dart';
import '../../services/theme_context_extensions.dart';
import '../../widgets/admin/admin_selection_mixin.dart';

// Ride statuses that mean "no hero has accepted yet" -- these are the
// only ones that show the "Assign Hero Manually (VIP Booking)" action.
// Feeds the VIP Booking fallback: when a customer's sequential hero-ping
// queue times out (ride_search_screen.dart), the customer is shown a
// Call Now / WhatsApp Now panel; when they call, admin looks the ride up
// here and manually assigns an available hero.
const Set<String> _kNeedsHeroAssignment = {'pending', 'searching', 'timeout'};

const Color _green = Color(0xFF00C853);
const Color _gold = Color(0xFFFFBB00);
const Color _red = Color(0xFFFF5252);
const Color _purple = Color(0xFF6C63FF);

// paymentStatus values that mean the ride is fully paid/settled. Kept
// in sync with payment_screen.dart's _settledStatuses and the same
// const added to admin_dashboard_screen.dart — this screen used to
// only recognize 'confirmed', so a ride paid via wallet, UPI-offline,
// or auto-settled would still show a red "PENDING" badge here even
// though the customer had already paid in full.
const Set<String> _settledPaymentStatuses = {
  'paid',
  'paid_by_wallet',
  'paid_offline_p2p',
  'completed',
  'settled',
  'confirmed',
};

class AdminTaxiRidesScreen extends StatefulWidget {
  const AdminTaxiRidesScreen({super.key});

  // Test Data Cleanup (Aug 11 2026): this screen was a plain
  // StatelessWidget — no local state existed anywhere in it, every
  // method below took `context` explicitly and touched nothing but its
  // own parameters. Converted to Stateful ONLY to host
  // AdminSelectionMixin's select-mode/checkbox/filter state; every
  // existing method (build, _buildRidesList, _assignHero,
  // _showUtrDialog, the pure label/color helpers) moved into the State
  // class UNCHANGED — none of them referenced `widget.` anything, so
  // none needed rewriting, only relocating.
  @override
  State<AdminTaxiRidesScreen> createState() => _AdminTaxiRidesScreenState();
}

class _AdminTaxiRidesScreenState extends State<AdminTaxiRidesScreen>
    with AdminSelectionMixin {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        title: Text(
          'Taxi',
          style: GoogleFonts.outfit(color: context.colors.appBarForeground, fontWeight: FontWeight.w800),
        ),
      ),
      body: _buildRidesList(context),
      bottomNavigationBar: buildDeleteBar(
        subjectPlural: 'Test Rides',
        onDelete: () => _deleteSelectedRides(context),
      ),
    );
  }

  // ── Rides list — same query/rendering as AdminDashboardScreen's
  // "Rides" tab (_buildRidesList), copied verbatim (not extracted) so
  // that screen is left completely untouched per the approved plan.
  Widget _buildRidesList(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('rides')
          .orderBy('createdAt', descending: true)
          .limit(100)
          .trackedSnapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: _gold));
        }
        final allDocs = snap.data?.docs ?? [];
        // Test Data Cleanup (Aug 11 2026): the select-mode toolbar and
        // phone filter live HERE, inside the StreamBuilder, rather than
        // in the AppBar — the filtered list only exists once the
        // snapshot has data, and build() (where the AppBar is
        // constructed) runs before that data is available. Placing it
        // where the data actually lives avoids a stale/empty filter.
        final docs = allDocs
            .where((doc) => matchesPhoneFilter(
                ((doc.data()! as Map<String, dynamic>)['customerPhone']
                        as String?) ??
                    '',),)
            .toList();
        final toolbar = Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: buildSelectionToolbar(
            context: context,
            visibleIds: docs.map((d) => d.id).toList(),
            onFilterChanged: () {},
          ),
        );
        if (docs.isEmpty) {
          return Column(
            children: [
              toolbar,
              Expanded(
                child: _emptyCard(
                  context,
                  allDocs.isEmpty ? 'No rides found' : 'No matches for that number',
                  '🏍️',
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            toolbar,
            Expanded(
              child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final doc = docs[i];
            final d = doc.data()! as Map<String, dynamic>;
            final status = d['status'] as String? ?? 'unknown';
            final pickup = d['pickup'] as String? ??
                d['pickupAddress'] as String? ?? '—';
            final drop = d['drop'] as String? ??
                d['dropAddress'] as String? ?? '—';
            final fare = (d['fare'] as num?)?.toInt() ?? 0;
            final tip = (d['tipAmount'] as num?)?.toInt() ?? 0;
            final finalFare = (d['finalFare'] as num?)?.toInt() ?? (fare + tip);
            final rating = (d['customerRating'] as num?)?.toInt();
            final captain = d['captainName'] as String? ??
                d['heroName'] as String? ?? '—';
            final cust = d['customerName'] as String? ?? '—';
            final ts = d['createdAt'] as Timestamp?;
            final time = ts != null
                ? '${ts.toDate().day}/${ts.toDate().month} '
                    '${ts.toDate().hour}:${ts.toDate().minute.toString().padLeft(2, '0')}'
                : '—';
            final rawCategory =
                (d['category'] as String? ?? d['vehicleType'] as String? ?? '')
                    .trim()
                    .toLowerCase();
            final categoryEmoji = _categoryEmoji(rawCategory);
            final categoryLabel = _categoryLabel(rawCategory);
            final color = _statusColor(context, status);
            // Test Data Cleanup (Aug 11 2026): select-mode toggles the
            // row's checkbox on tap instead of doing nothing (this row
            // has no onTap at all outside select mode — the card itself
            // is not interactive; only its inner "Verify UTR"/assign
            // buttons are), so select mode adds behaviour rather than
            // taking any away.
            return GestureDetector(
              onTap: selectMode ? () => toggleItemSelected(doc.id) : null,
              child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: color.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Test Data Cleanup (Aug 11 2026): checkbox in select
                  // mode, individual delete always available otherwise —
                  // same pattern as admin_service_requests_screen.dart.
                  Row(
                    children: [
                      if (selectMode) buildSelectionCheckbox(doc.id),
                      const Spacer(),
                      IconButton(
                        onPressed: () => _deleteOneRide(context, doc.id),
                        tooltip: 'Delete this ride',
                        icon: const Icon(Icons.delete_outline_rounded,
                            color: _red, size: 18,),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                            minWidth: 32, minHeight: 32,),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '🟢 $pickup',
                              style: TextStyle(
                                fontSize: 11,
                                color: context.colors.text,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '🔴 $drop',
                              style: TextStyle(
                                fontSize: 11,
                                color: context.colors.text,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      _statusBadge(status, color),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _pill(context, '👤 $cust', context.colors.mutedText),
                      const SizedBox(width: 6),
                      _pill(context, '🏍️ $captain', context.colors.mutedText),
                      const Spacer(),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '₹$finalFare',
                            style: const TextStyle(
                              fontSize: 14,
                              color: _gold,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (tip > 0)
                            Text(
                              'Fare: ₹$fare + Tip: ₹$tip',
                              style: TextStyle(
                                fontSize: 9,
                                color: context.colors.mutedText,
                              ),
                            ),
                          if (rating != null && rating > 0)
                            Text(
                              '⭐' * rating,
                              style: const TextStyle(fontSize: 9),
                            ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _purple.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: _purple.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          '$categoryEmoji $categoryLabel',
                          style: const TextStyle(
                            fontSize: 9,
                            color: _purple,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: _settledPaymentStatuses.contains(d['paymentStatus'] as String? ?? 'pending')
                              ? _green.withValues(alpha: 0.12)
                              : _red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: _settledPaymentStatuses.contains(d['paymentStatus'] as String? ?? 'pending')
                                ? _green.withValues(alpha: 0.3)
                                : _red.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          '💳 ${(d['paymentStatus'] as String? ?? 'pending').toUpperCase()}',
                          style: TextStyle(
                            fontSize: 9,
                            color: _settledPaymentStatuses.contains(d['paymentStatus'] as String? ?? 'pending') ? _green : _red,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!_settledPaymentStatuses.contains(d['paymentStatus'] as String? ?? 'pending'))
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: TextButton(
                            onPressed: () => _showUtrDialog(context, doc.id, cust, (d['finalFare'] as num?)?.toDouble() ?? 0),
                            style: TextButton.styleFrom(
                              backgroundColor: _purple.withValues(alpha: 0.12),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Verify UTR',
                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: _purple),
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'ID: ${doc.id.substring(0, 12)}…  •  $time',
                          style: TextStyle(fontSize: 9, color: context.colors.mutedText),
                        ),
                      ),
                      if (rating != null && rating > 0)
                        Text(
                          '⭐ $rating/5',
                          style: TextStyle(fontSize: 9, color: context.colors.mutedText),
                        ),
                    ],
                  ),
                  if (_kNeedsHeroAssignment.contains(status)) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => _assignHero(context, doc.id),
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 14, color: _gold),
                        label: const Text(
                          'Assign Hero Manually (VIP Booking)',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _gold),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: _gold.withValues(alpha: 0.4)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          minimumSize: Size.zero,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            );
          },
              ),
            ),
          ],
        );
      },
    );
  }

  // Test Data Cleanup (Aug 11 2026) ─────────────────────────────────
  Future<void> _deleteOneRide(BuildContext context, String rideId) async {
    final confirmed = await confirmSingleDelete(context, subject: 'Test Ride');
    if (!confirmed) return;
    await AdminDeletionService.instance.deleteRide(rideId);
    // No local list mutation needed — the StreamBuilder above re-renders
    // from the live snapshot the instant Firestore reflects the delete.
  }

  Future<void> _deleteSelectedRides(BuildContext context) async {
    if (selectedIds.isEmpty) return;
    final confirmed = await confirmBulkDelete(
      context,
      count: selectedIds.length,
      subjectPlural: 'Test Rides',
    );
    if (!confirmed) return;
    await AdminDeletionService.instance.bulkDeleteRides(selectedIds.toList());
    clearSelection();
  }

  // ── VIP Booking manual hero assignment ──────────────────────────
  // Customer calls/WhatsApps the call center after their sequential
  // hero-ping queue times out with no acceptance (see the "Heroes are
  // busy now!" VIP Booking panel in ride_search_screen.dart). Admin
  // picks an available online hero here and this writes the EXACT
  // same fields hero_home_screen.dart's _acceptRide() writes to
  // active_ride_requests/$rideId, so the customer's ride_search_screen
  // -- if still open -- picks it up automatically via its existing
  // _listenForAcceptance RTDB listener, transitioning to the normal
  // "hero found" flow with no customer-side code changes needed. The
  // rides/$rideId Firestore doc is also finalized directly here (not
  // left to the customer's _finalizeRideToFirestore) so the ride is
  // correctly marked accepted even if the customer isn't currently on
  // that screen.
  Future<void> _assignHero(BuildContext context, String rideId) async {
    final snapshot = await FirebaseDatabase.instance.ref('online_heroes').get();
    if (!snapshot.exists || snapshot.value == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No heroes online right now.'), backgroundColor: _red),
        );
      }
      return;
    }

    final raw = snapshot.value! as Map<dynamic, dynamic>;
    final heroes = <Map<String, String>>[];
    raw.forEach((key, value) {
      if (value is Map && value['isAvailable'] != false) {
        heroes.add({
          'id': key.toString(),
          'name': value['name']?.toString() ?? 'Hero',
          'phone': value['phone']?.toString() ?? '',
          'vehicleType': value['vehicleType']?.toString() ?? value['vehicleNumber']?.toString() ?? '—',
        });
      }
    });

    if (heroes.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No available heroes online right now.'), backgroundColor: _red),
        );
      }
      return;
    }

    if (!context.mounted) return;
    final selected = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A2A),
        title: const Text('Assign Hero', style: TextStyle(color: _gold, fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: heroes.length,
            itemBuilder: (c, i) {
              final h = heroes[i];
              return ListTile(
                title: Text(h['name']!, style: TextStyle(color: context.colors.text)),
                subtitle: Text('${h['vehicleType']}  •  ${h['phone']}', style: TextStyle(color: context.colors.mutedText, fontSize: 11)),
                trailing: Icon(Icons.arrow_forward_ios_rounded, size: 14, color: context.colors.mutedText),
                onTap: () => Navigator.pop(ctx, h),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: TextStyle(color: context.colors.mutedText))),
        ],
      ),
    );
    if (selected == null) return;

    final heroId = selected['id']!;
    final heroName = selected['name']!;
    final heroPhone = selected['phone']!;
    final heroVehicle = selected['vehicleType']!;

    try {
      await FirebaseDatabase.instance.ref('active_ride_requests/$rideId').update({
        'status': 'accepted',
        'acceptedHeroId': heroId,
        'acceptedHeroName': heroName,
        'acceptedHeroPhone': heroPhone,
        'acceptedHeroVehicle': heroVehicle,
      });
      await FirebaseDatabase.instance.ref('online_heroes/$heroId').update({'isAvailable': false});
      await FirebaseFirestore.instance.collection('heroes').doc(heroId).update({'isAvailable': false});
      await FirebaseFirestore.instance.collection('rides').doc(rideId).update({
        'status': 'accepted',
        'heroId': heroId,
        'heroName': heroName,
        'heroPhone': heroPhone,
        'heroVehicleNumber': heroVehicle,
        'paymentStatus': 'pending',
        'acceptedAt': FieldValue.serverTimestamp(),
        'assignedByAdmin': true,
        'assignedByAdminUid': FirebaseAuth.instance.currentUser?.uid ?? 'admin',
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✅ $heroName assigned to this ride!'), backgroundColor: _green),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ Assign failed: $e'), backgroundColor: _red),
        );
      }
    }
  }

  // ── UTR verification dialog — copied as-is from AdminDashboardScreen's
  // _showUtrDialog; self-contained (own StatefulBuilder), only needs
  // BuildContext + the ride's docId/customerName/amount.
  Future<void> _showUtrDialog(BuildContext context, String rideDocId, String customerName, double amount) async {
    final TextEditingController utrController = TextEditingController();
    bool isLoading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1A1A2A),
          title: const Text(
            '✅ Verify Payment',
            style: TextStyle(color: Color(0xFFFFBB00), fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Customer: $customerName\nAmount: ₹${amount.toStringAsFixed(2)}',
                style: const TextStyle(color: Color(0xFFEEEEF5)),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: utrController,
                keyboardType: TextInputType.text,
                style: const TextStyle(color: Color(0xFFEEEEF5)),
                decoration: InputDecoration(
                  labelText: '📋 UTR Number (Transaction ID)',
                  hintText: 'e.g., 123456789012',
                  labelStyle: const TextStyle(color: Color(0xFF7777A0)),
                  filled: true,
                  fillColor: const Color(0xFF0A0A12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel', style: TextStyle(color: Color(0xFF7777A0))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00C853)),
              onPressed: isLoading ? null : () async {
                final utr = utrController.text.trim();
                if (utr.isEmpty || utr.length < 6) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('⚠️ Enter a valid UTR number (min 6 chars)'), backgroundColor: Color(0xFFFF5252)),
                  );
                  return;
                }
                setDialogState(() => isLoading = true);
                try {
                  await FirebaseFirestore.instance.collection('rides').doc(rideDocId).update({
                    'paymentStatus': 'confirmed',
                    'utrNumber': utr,
                    'confirmedAt': FieldValue.serverTimestamp(),
                    'confirmedBy': FirebaseAuth.instance.currentUser?.uid ?? 'admin',
                  });
                  if (context.mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('✅ Payment confirmed!'), backgroundColor: Color(0xFF00C853)),
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('❌ Error: ${e.toString()}'), backgroundColor: const Color(0xFFFF5252)),
                    );
                  }
                } finally {
                  setDialogState(() => isLoading = false);
                }
              },
              child: isLoading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text('Confirm Payment ✅', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  // ── Category / status helpers — copied as-is from AdminDashboardScreen.
  String _categoryEmoji(String category) {
    switch (category) {
      case 'auto':       return '🛺';
      case 'car':
      case 'cab':        return '🚘';
      case 'parcel':     return '📦';
      case 'mini_truck': return '🚚';
      case 'lorry':      return '🚛';
      case 'emergency_manpower':
      case 'manpower':   return '🚨';
      case 'bike':
      default:           return '🏍️';
    }
  }

  String _categoryLabel(String category) {
    switch (category) {
      case 'auto':             return 'Auto';
      case 'car':
      case 'cab':              return 'Cab/Mini';
      case 'parcel':           return 'Parcel';
      case 'mini_truck':       return 'Mini Truck';
      case 'lorry':            return 'Lorry';
      case 'emergency_manpower':
      case 'manpower':         return 'Emergency';
      case 'bike':
      default:                 return 'Bike';
    }
  }

  Color _statusColor(BuildContext context, String status) {
    switch (status) {
      case 'completed':
        return _green;
      case 'accepted':
      case 'arriving':
      case 'in_progress':
        return _orange;
      case 'searching':
        return _gold;
      case 'cancelled':
      case 'cancelled_by_captain':
        return _red;
      // NEW (Recovery System, Aug 11 2026): a hero released this ride
      // back to admin via the Incomplete/Stuck Tasks hub — distinct
      // pink so it doesn't blend into the plain-grey "unknown status"
      // default and admin notices it needs a follow-up call.
      case 'admin_review':
        return const Color(0xFFFF4FA3);
      default:
        return context.colors.mutedText;
    }
  }

  Widget _statusBadge(String status, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          status.toUpperCase().replaceAll('_', ' '),
          style:
              TextStyle(fontSize: 8, color: color, fontWeight: FontWeight.w800),
        ),
      );

  Widget _pill(BuildContext context, String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: context.colors.border),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 9, color: color),
          overflow: TextOverflow.ellipsis,
        ),
      );

  Widget _emptyCard(BuildContext context, String msg, String emoji) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 36)),
            const SizedBox(height: 8),
            Text(msg, style: TextStyle(fontSize: 13, color: context.colors.mutedText)),
          ],
        ),
      );
}

const Color _orange = Color(0xFFFF6B35);
