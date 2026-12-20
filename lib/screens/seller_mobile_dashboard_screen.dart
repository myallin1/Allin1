// ================================================================
// SellerMobileDashboardScreen — mobile shop's own stock manager
// ================================================================
// Unlike Grocery and Electronics (which are deliberately catalog-free,
// broadcast/booking-only verticals), a mobile shop DOES get a real
// catalog: customers browse specific phones at specific prices, so the
// seller needs to list them.
//
// PopScope + AppMinimizer is wired from the start here, not bolted on
// later — seller_dashboard_screen.dart reaches this screen via
// Navigator.pushReplacement(), which destroys the route below it, so
// this becomes a mobile seller's literal app root. Without a PopScope,
// any back-press would hit Flutter's default un-intercepted behaviour
// and hard-close the app. That was exactly the bug fixed across the
// other dashboards in the Aug 18 2026 navigation audit; this screen
// ships correct.
// ================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/food_models.dart';
import '../models/mobile_models.dart';
import '../services/app_minimizer_service.dart';
import '../services/cloudinary_upload_service.dart';
import '../services/firestore_usage_tracking.dart';
import '../services/food_seller_service.dart';
import '../services/mobile_catalog_service.dart';
import '../services/mobile_listing_service.dart';
import '../services/session_service.dart';
import '../widgets/cached_cloud_image.dart';
import '../widgets/menu_photo_pick_crop.dart';
import 'mobiles/mobile_listings_tab.dart' show MobileListingImage;
import 'seller_mobile_listing_editor.dart';

const Color _bg = Color(0xFFF7FAF8);
const Color _card = Color(0xFFFFFFFF);
const Color _pink = Color(0xFFE0418F);
const Color _green = Color(0xFF2E9E63);
const Color _text = Color(0xFF1A1A1A);
const Color _muted = Color(0xFF6B7280);
const Color _border = Color(0x1A11998E);

class SellerMobileDashboardScreen extends StatefulWidget {
  const SellerMobileDashboardScreen({super.key});

  @override
  State<SellerMobileDashboardScreen> createState() =>
      _SellerMobileDashboardScreenState();
}

class _SellerMobileDashboardScreenState
    extends State<SellerMobileDashboardScreen> {
  final FoodSellerService _sellerService = FoodSellerService();
  final MobileListingService _listingService = MobileListingService();

  SellerModel? _seller;
  bool _loading = true;
  bool _loadFailed = false;
  Stream<List<MobileListing>>? _sellerListingsStream;

  /// 0 = New stock, 1 = Used stock, 2 = Enquiries, 3 = Offers, 4 = Repairs.
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    MobileCatalogService.instance.ensureLoaded();
    _load();
  }

  Future<void> _load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      var seller = await _sellerService.getSeller(uid);
      if (seller == null) {
        // Fallback: migrate legacy mob_* doc if needed, else fall back by storeCode.
        final email = FirebaseAuth.instance.currentUser?.email;
        if (email != null && email.contains('@seller.allin1.in')) {
          final code = email.split('@').first.toUpperCase();
          await _sellerService.migratePlaceholderSellerIfNeeded(
            uid: uid,
            storeCode: code,
            email: email,
          );
          seller = await _sellerService.getSeller(uid);
          if (seller == null) {
            final snap = await FirebaseFirestore.instance
                .collection('sellers')
                .where('storeCode', isEqualTo: code)
                .limit(1)
                .get();
            if (snap.docs.isNotEmpty) {
              final doc = snap.docs.first;
              final data = doc.data();
              data['id'] = doc.id;
              seller = SellerModel.fromJson(data);
            }
          }
        }
      }
      if (mounted) {
        final isTech = seller?.serviceRole == 'technician';
        setState(() {
          _seller = seller;
          if (isTech && _tab == 0) _tab = 4;
          _loading = false;
          _loadFailed = false;
        });
      }
    } catch (e) {
      debugPrint('[SellerMobileDashboard] Shop load failed: $e');
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  void _handleBackPress() {
    if (_tab != 0) {
      setState(() => _tab = 0);
      return;
    }
    if (kIsWeb) {
      if (AppMinimizer.consumeWebHintOnce()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Press your device's Home button to minimize"),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    unawaited(AppMinimizer.moveToBackground());
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackPress();
      },
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Scaffold(
        backgroundColor: _bg,
        body: Center(child: CircularProgressIndicator(color: _pink)),
      );
    }

    final seller = _seller;
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _card,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              seller?.name ?? 'Mobile Shop',
              style: GoogleFonts.outfit(
                color: _text,
                fontWeight: FontWeight.w600,
                fontSize: 17,
              ),
            ),
            if (seller != null)
              Text(
                seller.isOpen
                    ? 'Shop Open (Visible to Customers)'
                    : 'Shop Closed',
                style: GoogleFonts.outfit(
                  color: seller.isOpen ? _green : _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        actions: [
          if (seller != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Switch(
                value: seller.isOpen,
                activeThumbColor: _green,
                onChanged: (val) async {
                  await _sellerService.toggleSellerOpen(
                    seller.id,
                    isOpen: val,
                  );
                  if (mounted) await _load();
                },
              ),
            ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: _muted),
            tooltip: 'Logout',
            onPressed: () async {
              await SessionService().clearSession();
              if (context.mounted) {
                Navigator.of(context)
                    .pushNamedAndRemoveUntil('/', (route) => false);
              }
            },
          ),
        ],
      ),
      floatingActionButton:
          (seller == null || uid == null || _tab == 2 || _tab == 4)
              ? null
              : FloatingActionButton.extended(
                  backgroundColor: _pink,
                  onPressed: () => _tab == 3
                      ? _openOfferEditor(uid, seller.name)
                      : _openEditor(seller, uid, null),
                  icon: const Icon(Icons.add_rounded, color: Colors.white),
                  label: Text(
                    _tab == 3 ? 'Add Offer' : 'Add Phone',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
      body: (seller == null || uid == null)
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _loadFailed
                        ? 'Could not load your shop profile.'
                        : 'Shop profile unavailable.',
                    style: GoogleFonts.outfit(color: _muted),
                  ),
                  if (_loadFailed)
                    TextButton.icon(
                      onPressed: () {
                        setState(() => _loading = true);
                        _load();
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                    ),
                ],
              ),
            )
          : Column(
              children: [
                _buildTabs(),
                Expanded(
                  child: _tab == 2
                      ? _buildEnquiries(uid)
                      : _tab == 3
                          ? _buildOffers(uid, seller.name)
                          : _tab == 4
                              ? _buildRepairs(uid)
                              : _buildList(uid, seller),
                ),
              ],
            ),
    );
  }

  Widget _buildTabs() {
    final isTechOnly = _seller?.serviceRole == 'technician';
    final tabs = isTechOnly
        ? const [
            (4, 'Repairs 🛠️'),
            (2, 'Enquiries'),
            (0, 'New Stock'),
            (1, 'Used Stock'),
          ]
        : const [
            (0, 'New Stock'),
            (1, 'Used Stock'),
            (4, 'Repairs 🛠️'),
            (2, 'Enquiries'),
            (3, 'Offers'),
          ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: tabs.map((t) {
            final idx = t.$1;
            final label = t.$2;
            final active = _tab == idx;
            return GestureDetector(
              onTap: () => setState(() => _tab = idx),
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: active ? _pink : _card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: active ? _pink : _border),
                ),
                child: Center(
                  child: Text(
                    label,
                    style: GoogleFonts.outfit(
                      color: active ? Colors.white : _muted,
                      fontSize: 13,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildEnquiries(String uid) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('service_requests')
          .where('details.sellerId', isEqualTo: uid)
          .trackedSnapshots(
            screen: 'seller_mobile_dashboard',
            action: 'enquiries',
          ),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
              child: Text('Could not load enquiries. Pull back and try again.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(color: _muted)));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(color: _pink));
        }
        final items = snapshot.data!.docs.where((doc) {
          final data = doc.data();
          final details = data['details'];
          return data['requestType'] == 'electronics_service' &&
              details is Map &&
              details['category'] == 'mobile' &&
              (details['intent'] == 'buy_new_mobile' ||
                  details['intent'] == 'buy_used_mobile');
        }).toList()
          ..sort((a, b) {
            final aTime = a.data()['createdAt'];
            final bTime = b.data()['createdAt'];
            if (aTime is! Timestamp || bTime is! Timestamp) return 0;
            return bTime.compareTo(aTime);
          });
        if (items.isEmpty) {
          return Center(
              child: Text('No phone enquiries yet.',
                  style: GoogleFonts.outfit(color: _muted)));
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final doc = items[index];
            final data = doc.data();
            final details = data['details'] as Map;
            final title =
                '${details['brand'] ?? ''} ${details['model'] ?? ''}'.trim();
            final customer = data['customerName']?.toString() ?? 'Customer';
            final phone = data['customerPhone']?.toString() ?? '';
            final status = data['status']?.toString() ?? 'pending';
            final sellerStage = data['sellerStage']?.toString().trim() ?? '';
            final notes = details['notes']?.toString().trim() ??
                details['issue']?.toString().trim() ??
                '';
            final address = data['pickupAddress']?.toString().trim() ??
                details['address']?.toString().trim() ??
                '';

            return Card(
              color: _card,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: _border),
              ),
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title.isEmpty ? 'Phone enquiry' : title,
                            style: GoogleFonts.outfit(
                              color: _text,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _pink.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            sellerStage.isNotEmpty
                                ? sellerStage.replaceAll('_', ' ')
                                : status,
                            style: GoogleFonts.outfit(
                              color: _pink,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$customer${phone.isEmpty ? '' : '  ·  $phone'}',
                            style: GoogleFonts.outfit(
                              color: _text,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        if (phone.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => _callCustomer(phone),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: _green,
                            ),
                            icon: const Icon(Icons.call_rounded, size: 16),
                            label: Text(
                              'Call',
                              style: GoogleFonts.outfit(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      details['intent'] == 'buy_used_mobile'
                          ? 'Used phone enquiry'
                          : 'New phone enquiry',
                      style: GoogleFonts.outfit(color: _muted, fontSize: 12),
                    ),
                    if (address.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Location: $address',
                        style: GoogleFonts.outfit(color: _muted, fontSize: 12),
                      ),
                    ],
                    if (notes.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        notes,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(color: _muted, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _stageChip(
                          doc.reference,
                          label: 'Confirm Stock',
                          stage: 'confirmed',
                          selected: sellerStage == 'confirmed',
                          color: _pink,
                        ),
                        _stageChip(
                          doc.reference,
                          label: 'Ready for Pickup',
                          stage: 'ready_for_pickup',
                          selected: sellerStage == 'ready_for_pickup',
                          color: const Color(0xFF0EA5E9),
                        ),
                        _stageChip(
                          doc.reference,
                          label: 'Sold / Completed',
                          stage: 'completed',
                          selected: sellerStage == 'completed' ||
                              status == 'completed',
                          color: _green,
                        ),
                        _stageChip(
                          doc.reference,
                          label: 'Out of Stock',
                          stage: 'unavailable',
                          selected: sellerStage == 'unavailable' ||
                              status == 'cancelled',
                          color: Colors.redAccent,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildRepairs(String uid) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('service_requests')
          .where('requestType', isEqualTo: 'electronics_service')
          .trackedSnapshots(
            screen: 'seller_mobile_dashboard',
            action: 'repairs',
          ),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Could not load repairs. Pull back and try again.',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(color: _muted),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(color: _pink));
        }
        final items = snapshot.data!.docs.where((doc) {
          final data = doc.data();
          final details = data['details'];
          if (details is! Map) return false;
          final isRepair = details['category'] == 'mobile' &&
              (details['intent'] == 'mobile_repair' ||
                  details['intent'] == 'repair');
          if (!isRepair) return false;

          // If assigned to this specific technician or shop
          final assignedSellerId = details['sellerId']?.toString();
          if (assignedSellerId != null && assignedSellerId.isNotEmpty) {
            return assignedSellerId == uid;
          }
          // Otherwise, if open/unassigned, show in pool
          return true;
        }).toList()
          ..sort((a, b) {
            final aTime = a.data()['createdAt'];
            final bTime = b.data()['createdAt'];
            if (aTime is! Timestamp || bTime is! Timestamp) return 0;
            return bTime.compareTo(aTime);
          });

        if (items.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.build_circle_outlined,
                    size: 48, color: _muted),
                const SizedBox(height: 12),
                Text(
                  'No repair jobs assigned yet.',
                  style: GoogleFonts.outfit(color: _muted, fontSize: 14),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final doc = items[index];
            final data = doc.data();
            final details = data['details'] as Map;
            final phoneModel = details['phoneModel']?.toString().trim() ?? '';
            final issueTitle = details['issue']?.toString().trim() ?? '';
            final customer = data['customerName']?.toString() ?? 'Customer';
            final phone = data['customerPhone']?.toString() ?? '';
            final status = data['status']?.toString() ?? 'pending';
            final sellerStage = data['sellerStage']?.toString().trim() ?? '';
            final address = data['pickupAddress']?.toString().trim() ??
                details['address']?.toString().trim() ??
                '';

            return Card(
              color: _card,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: _border),
              ),
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _pink.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.phonelink_setup_rounded,
                            size: 20,
                            color: _pink,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                phoneModel.isNotEmpty
                                    ? phoneModel
                                    : 'Mobile Repair Job',
                                style: GoogleFonts.outfit(
                                  color: _text,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              if (issueTitle.isNotEmpty)
                                Text(
                                  issueTitle,
                                  style: GoogleFonts.outfit(
                                    color: _pink,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _pink.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            sellerStage.isNotEmpty
                                ? sellerStage.replaceAll('_', ' ')
                                : status,
                            style: GoogleFonts.outfit(
                              color: _pink,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(color: _border, height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$customer${phone.isEmpty ? '' : '  ·  $phone'}',
                            style: GoogleFonts.outfit(
                              color: _text,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (phone.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => _callCustomer(phone),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: _green,
                            ),
                            icon: const Icon(Icons.call_rounded, size: 16),
                            label: Text(
                              'Call',
                              style: GoogleFonts.outfit(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (address.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.location_on_outlined,
                              size: 14, color: _muted),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              address,
                              style: GoogleFonts.outfit(
                                color: _muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _stageChip(
                          doc.reference,
                          label: 'Diagnosing',
                          stage: 'diagnosing',
                          selected: sellerStage == 'diagnosing',
                          color: const Color(0xFFF59E0B),
                        ),
                        _stageChip(
                          doc.reference,
                          label: 'Spare Parts',
                          stage: 'spare_parts',
                          selected: sellerStage == 'spare_parts',
                          color: const Color(0xFF0EA5E9),
                        ),
                        _stageChip(
                          doc.reference,
                          label: 'In Progress',
                          stage: 'in_progress',
                          selected: sellerStage == 'in_progress',
                          color: _pink,
                        ),
                        _stageChip(
                          doc.reference,
                          label: 'Ready for Delivery',
                          stage: 'ready_for_pickup',
                          selected: sellerStage == 'ready_for_pickup',
                          color: const Color(0xFF10B981),
                        ),
                        _stageChip(
                          doc.reference,
                          label: 'Completed',
                          stage: 'completed',
                          selected: sellerStage == 'completed' ||
                              status == 'completed',
                          color: _green,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _callCustomer(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone.trim());
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Widget _stageChip(
    DocumentReference<Map<String, dynamic>> ref, {
    required String label,
    required String stage,
    required bool selected,
    required Color color,
  }) {
    return ActionChip(
      label: Text(
        label,
        style: GoogleFonts.outfit(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : color,
        ),
      ),
      backgroundColor: selected ? color : color.withValues(alpha: 0.1),
      side: BorderSide(color: color.withValues(alpha: 0.35)),
      onPressed: () async {
        final payload = <String, dynamic>{
          'sellerStage': stage,
          'sellerStageAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (stage == 'completed') {
          payload['status'] = 'completed';
        } else if (stage == 'unavailable') {
          payload['status'] = 'cancelled';
        }
        try {
          await ref.update(payload);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not update enquiry: $e')),
            );
          }
        }
      },
    );
  }

  // ── OFFERS TAB ────────────────────────────────────────────────────────────
  // Streams sellers/{uid}/shop_offers via MobileListingService.
  Widget _buildOffers(String uid, String sellerName) {
    return StreamBuilder<List<ShopOffer>>(
      stream: _listingService.streamSellerOffers(uid),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Text(
              'Could not load offers.',
              style: GoogleFonts.outfit(color: _muted),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator(color: _pink));
        }
        final offers = snap.data!;
        if (offers.isEmpty) {
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.local_offer_rounded, color: _muted, size: 48),
              const SizedBox(height: 12),
              Text(
                'No offers yet',
                style: GoogleFonts.outfit(color: _muted, fontSize: 15),
              ),
              const SizedBox(height: 6),
              Text(
                'Post an offer banner or image URL for customers',
                style: GoogleFonts.outfit(color: _muted, fontSize: 12),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () => _openOfferEditor(uid, sellerName),
                style: ElevatedButton.styleFrom(backgroundColor: _pink),
                icon: const Icon(Icons.add, color: Colors.white),
                label: Text(
                  'Create Offer',
                  style: GoogleFonts.outfit(color: Colors.white),
                ),
              ),
            ],
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          itemCount: offers.length,
          itemBuilder: (ctx, i) {
            final offer = offers[i];
            return Card(
              color: _card,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              elevation: 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (offer.imageUrl.isNotEmpty)
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(16),
                      ),
                      child: CachedCloudImage(
                        offer.imageUrl,
                        height: 160,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        cacheWidth: 800,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                offer.title,
                                style: GoogleFonts.outfit(
                                  color: _text,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (offer.promoCode != null)
                              Container(
                                margin: const EdgeInsets.only(right: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: _pink.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  offer.promoCode!,
                                  style: GoogleFonts.outfit(
                                    color: _pink,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            Switch(
                              value: offer.isActive,
                              activeThumbColor: _pink,
                              onChanged: (val) =>
                                  _listingService.setOfferActive(
                                uid,
                                offer.id,
                                isActive: val,
                              ),
                            ),
                          ],
                        ),
                        if (offer.description.isNotEmpty)
                          Text(
                            offer.description,
                            style: GoogleFonts.outfit(
                              color: _muted,
                              fontSize: 13,
                            ),
                          ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: () => _openOfferEditor(
                                uid,
                                sellerName,
                                existing: offer,
                              ),
                              icon: const Icon(
                                Icons.edit_outlined,
                                size: 16,
                                color: _muted,
                              ),
                              label: Text(
                                'Edit',
                                style: GoogleFonts.outfit(
                                  color: _muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    backgroundColor: _card,
                                    title: Text(
                                      'Delete offer?',
                                      style: GoogleFonts.outfit(color: _text),
                                    ),
                                    content: Text(
                                      offer.title,
                                      style: GoogleFonts.outfit(color: _muted),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: Text(
                                          'Cancel',
                                          style:
                                              GoogleFonts.outfit(color: _muted),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: Text(
                                          'Delete',
                                          style: GoogleFonts.outfit(
                                            color: Colors.red,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok ?? false) {
                                  await _listingService.deleteSellerOffer(
                                    uid,
                                    offer.id,
                                  );
                                }
                              },
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                                color: Colors.red,
                              ),
                              label: Text(
                                'Delete',
                                style: GoogleFonts.outfit(
                                  color: Colors.red,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openOfferEditor(
    String uid,
    String sellerName, {
    ShopOffer? existing,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SellerOfferEditor(
        uid: uid,
        sellerName: sellerName,
        listingService: _listingService,
        existing: existing,
      ),
    );
  }

  Widget _buildList(String uid, SellerModel seller) {
    final wantUsed = _tab == 1;
    return StreamBuilder<List<MobileListing>>(
      stream: _sellerListingsStream ??=
          _listingService.streamSellerListings(uid),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: _pink, strokeWidth: 2),
          );
        }
        final all = snap.data ?? const <MobileListing>[];
        final items =
            all.where((l) => l.isUsed == wantUsed).toList(growable: false);

        final attention = _listingAttentionCount(items);

        if (items.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.smartphone_rounded,
                    color: _muted,
                    size: 54,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    wantUsed
                        ? 'No used phones listed yet.'
                        : 'No new phones listed yet.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(color: _text, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tap "Add Phone" to list your first one — customers '
                    'will see it in the Allin1 Mobile Hub straight away.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(color: _muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
          itemCount: items.length + (attention == 0 ? 0 : 1),
          itemBuilder: (context, i) {
            if (attention != 0 && i == 0) {
              return _buildListingAttentionBanner(
                attention,
                used: wantUsed,
              );
            }
            final itemIndex = attention == 0 ? i : i - 1;
            return _buildCard(items[itemIndex], seller, uid);
          },
        );
      },
    );
  }

  /// Uses the already-open seller listing stream; it does not create an
  /// additional Firestore read. Used phones are checked for the fields that
  /// help a customer judge the actual device, while new phones are checked
  /// only for identity and price. A missing new-phone image is not treated as
  /// an error because the customer UI can use the shared catalog image.
  int _listingAttentionCount(List<MobileListing> listings) {
    return listings.where((listing) {
      final identityMissing =
          listing.brand.trim().isEmpty || listing.model.trim().isEmpty;
      final priceMissing = listing.price <= 0;
      final usedDetailsMissing = listing.isUsed &&
          (listing.imageUrl == null ||
              listing.imageUrl!.trim().isEmpty ||
              listing.conditionGrade == null ||
              listing.conditionGrade!.trim().isEmpty);
      return identityMissing || priceMissing || usedDetailsMissing;
    }).length;
  }

  Widget _buildListingAttentionBanner(int count, {required bool used}) {
    final label = used
        ? 'Add real-phone photo, grade and valid price to $count used listing'
        : 'Check brand, model and valid price on $count new listing';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF2C66D)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: Color(0xFFB7791F)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.outfit(
                color: const Color(0xFF7A5310),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(MobileListing listing, SellerModel seller, String uid) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            SizedBox(
              width: 84,
              height: 92,
              child: MobileListingImage(listing: listing, cacheWidth: 200),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      listing.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        color: _text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          '₹${listing.price.toInt()}',
                          style: GoogleFonts.outfit(
                            color: _pink,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (listing.discountPercent != null) ...[
                          const SizedBox(width: 6),
                          Text(
                            '${listing.discountPercent}% off',
                            style: GoogleFonts.outfit(
                              color: _green,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        // Stock toggle — by far the most frequent action
                        // a shop takes, so it's one tap here rather than
                        // buried in the editor.
                        GestureDetector(
                          onTap: () => _listingService.setInStock(
                            uid,
                            listing.id,
                            !listing.inStock,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: (listing.inStock ? _green : _muted)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              listing.inStock ? 'In stock' : 'Sold out',
                              style: GoogleFonts.outfit(
                                color: listing.inStock ? _green : _muted,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.edit_outlined,
                            color: _muted,
                            size: 18,
                          ),
                          onPressed: () => _openEditor(seller, uid, listing),
                          tooltip: 'Edit',
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: Color(0xFFFF5252),
                            size: 18,
                          ),
                          onPressed: () => _confirmDelete(uid, listing),
                          tooltip: 'Delete',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditor(
    SellerModel seller,
    String uid,
    MobileListing? existing,
  ) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SellerMobileListingEditor(
          sellerId: uid,
          sellerName: seller.name,
          sellerPhone: seller.phone,
          existing: existing,
          initialCondition:
              _tab == 1 ? MobileCondition.used : MobileCondition.isNew,
        ),
      ),
    );
    // The list is a live stream, so it refreshes itself — nothing to do
    // on return.
  }

  Future<void> _confirmDelete(String uid, MobileListing listing) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card,
        title: Text(
          'Remove listing?',
          style: GoogleFonts.outfit(color: _text),
        ),
        content: Text(
          '${listing.displayName} will no longer be visible to customers.',
          style: GoogleFonts.outfit(color: _muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: GoogleFonts.outfit(color: _muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Remove',
              style: GoogleFonts.outfit(
                color: const Color(0xFFFF5252),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      await _listingService.deleteListing(uid, listing.id);
    }
  }
}

// ── Seller Offer Editor ────────────────────────────────────────────────────
// Modal bottom-sheet to create or edit a shop offer.
// Fields: Title, Description, Image (via Cloudinary / URL), Active toggle.
class _SellerOfferEditor extends StatefulWidget {
  const _SellerOfferEditor({
    required this.uid,
    required this.sellerName,
    required this.listingService,
    this.existing,
  });

  final String uid;
  final String sellerName;
  final MobileListingService listingService;
  final ShopOffer? existing;

  @override
  State<_SellerOfferEditor> createState() => _SellerOfferEditorState();
}

class _SellerOfferEditorState extends State<_SellerOfferEditor> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _promoCtrl = TextEditingController();
  final _imageUrlCtrl = TextEditingController();
  bool _isActive = true;
  bool _saving = false;
  bool _uploadingImage = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _titleCtrl.text = existing.title;
      _descCtrl.text = existing.description;
      _promoCtrl.text = existing.promoCode ?? '';
      _imageUrlCtrl.text = existing.imageUrl;
      _isActive = existing.isActive;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _promoCtrl.dispose();
    _imageUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadImage() async {
    if (!mounted) return;
    try {
      final picked = await pickAndCropMenuPhoto(context, askShape: false);
      if (picked == null || !mounted) return;
      setState(() => _uploadingImage = true);
      final url = await CloudinaryUploadService().uploadImageBytes(
        picked.bytes,
        fileName:
            'offer_${widget.uid}_${DateTime.now().millisecondsSinceEpoch}',
        folder: 'seller_offers',
      );
      if (!mounted) return;
      setState(() {
        _imageUrlCtrl.text = url;
        _uploadingImage = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _uploadingImage = false;
          _error = 'Image upload failed: $e';
        });
      }
    }
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Title is required');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.listingService.saveSellerOffer(
        sellerId: widget.uid,
        sellerName: widget.sellerName,
        offerId: widget.existing?.id,
        title: title,
        description: _descCtrl.text.trim(),
        imageUrl: _imageUrlCtrl.text.trim(),
        promoCode: _promoCtrl.text.trim(),
        isActive: _isActive,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Save failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE5E7EB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Row(
                children: [
                  Text(
                    widget.existing != null ? 'Edit Offer' : 'New Offer',
                    style: GoogleFonts.outfit(
                      color: _text,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: _muted),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  // Image picker tile + live URL preview
                  GestureDetector(
                    onTap: _uploadingImage ? null : _pickAndUploadImage,
                    child: AnimatedBuilder(
                      animation: _imageUrlCtrl,
                      builder: (_, __) {
                        final previewUrl = _imageUrlCtrl.text.trim();
                        return Container(
                          height: 160,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _uploadingImage
                              ? const Center(
                                  child:
                                      CircularProgressIndicator(color: _pink),
                                )
                              : previewUrl.isEmpty
                                  ? Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.add_photo_alternate_rounded,
                                          color: _muted,
                                          size: 36,
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          'Tap to upload offer image',
                                          style: GoogleFonts.outfit(
                                            color: _muted,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        CachedCloudImage(
                                          previewUrl,
                                          fit: BoxFit.cover,
                                          cacheWidth: 800,
                                          errorBuilder: (_, __, ___) => Center(
                                            child: Text(
                                              'Invalid image URL preview',
                                              style: GoogleFonts.outfit(
                                                color: _muted,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Align(
                                          alignment: Alignment.topRight,
                                          child: Padding(
                                            padding: const EdgeInsets.all(8),
                                            child: CircleAvatar(
                                              radius: 16,
                                              backgroundColor: Colors.black
                                                  .withValues(alpha: 0.55),
                                              child: const Icon(
                                                Icons.edit_rounded,
                                                color: Colors.white,
                                                size: 16,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Title
                  TextField(
                    controller: _titleCtrl,
                    decoration: InputDecoration(
                      labelText: 'Offer Title *',
                      hintText: 'e.g. Weekend Sale — 10% Off',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _pink),
                      ),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 12),
                  // Description
                  TextField(
                    controller: _descCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: 'Description (optional)',
                      hintText: 'Terms, details, validity...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _pink),
                      ),
                    ),
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 12),
                  // Promo code (optional)
                  TextField(
                    controller: _promoCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'Offer Code (optional)',
                      hintText: 'e.g. ERODE500',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _pink),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Manual URL input (matching Admin's pattern)
                  TextField(
                    controller: _imageUrlCtrl,
                    decoration: InputDecoration(
                      labelText: 'Image URL (or upload above)',
                      hintText: 'https://...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _pink),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Active toggle
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.toggle_on_rounded,
                          color: _muted,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Show offer to customers',
                          style: GoogleFonts.outfit(color: _text, fontSize: 14),
                        ),
                        const Spacer(),
                        Switch(
                          value: _isActive,
                          activeThumbColor: _pink,
                          onChanged: (val) => setState(() => _isActive = val),
                        ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: GoogleFonts.outfit(
                        color: Colors.red,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  // Save
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _pink,
                        disabledBackgroundColor: _pink.withValues(alpha: 0.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Text(
                              widget.existing != null
                                  ? 'Save Changes'
                                  : 'Create Offer',
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
