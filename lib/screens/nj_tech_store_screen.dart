// ================================================================
// nj_tech_store_screen.dart
// All In One Electronic Services — NJ Tech Store
// Premium Grid UI + Category Modal + WhatsApp Enquiry
// ================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:colorful_iconify_flutter/icons/fluent_emoji_flat.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

// GUEST MODE (Aug 11 2026): requireRealAuth() guard on the submit action.
import '../services/auth_prompt_service.dart';
import '../services/auth_service.dart';
import '../services/firestore_usage_tracking.dart';
import '../services/service_request_cache_service.dart';
import '../services/service_request_service.dart';
import '../services/theme_service.dart';
import '../widgets/status_badge.dart';
import '../widgets/cached_cloud_image.dart';
import '../widgets/location_capture_field.dart';
import 'hero_search_radar_screen.dart';
import 'service_request_tracking_screen.dart';
import '../widgets/skeleton.dart';

// ── Brand Colors (matches dashboard theme) ───────────────────────
const Color _kPink = Color(0xFFFF4FA3);
const Color _kPinkDark = Color(0xFFBE2A7A);
const Color _kNJDark = Color(0xFF130B28);
const Color _kNJDark2 = Color(0xFF2A1060);
const Color _kBg = Color(0xFFFFFFFF);
const Color _kSurface = Color(0xFFF8F8FF);
const Color _kText = Color(0xFF1A1A2E);
const Color _kMuted = Color(0xFF9999BB);
const Color _kBorder = Color(0xFFEEEEF5);
const Color _kGold = Color(0xFFFFBB00);
const Color _kGreen = Color(0xFF00C853);
const Color _kRed = Color(0xFFFF5252);
const Color _kBlue = Color(0xFF1565C0);
const Color _kTeal = Color(0xFF00BFA5);
const Color _kPurple = Color(0xFF7B6FE0);
const Color _kOrange = Color(0xFFFF6B35);

// NJ Tech contact number (used for the direct "Call Now" actions —
// the enquiry form itself now goes through the Broadcast Order System
// instead of a WhatsApp deep link; see _submitRequest()).
const String _kNJPhone = '+919597879191';

// ── Service Category Model ────────────────────────────────────────
class _ServiceCategory {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final IconData icon2;
  final IconData icon3;
  final Color color;

  // FIX (Nizam's "modernize icons" request): a colorful FluentEmojiFlat
  // SVG string, same icon family the rest of the app's main UI already
  // uses (see dashboard_screen.dart's electronics preview row and
  // category tiles). Optional/nullable rather than replacing icon/icon2/
  // icon3 outright -- only categories where a matching FluentEmojiFlat
  // constant is ALREADY confirmed in use elsewhere in this exact
  // codebase get one, so this can't silently reference a name that
  // doesn't exist in the vendored icon set. Categories without a
  // confirmed match keep their existing (still perfectly modern, just
  // monochrome) Material _rounded icon trio unchanged.
  final String? emoji;

  const _ServiceCategory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.icon2,
    required this.icon3,
    required this.color,
    this.emoji,
  });
}

// Maps a category id to its slot in the Home dashboard's Electronic
// Services pink icon set (electronics_1..electronics_5: Mobile, Laptop,
// PC, CCTV, TV) — same 5 categories, same order, so this is a direct
// match. Categories without one (gadgets, etc.) keep their existing
// SvgPicture/Icon.
const Map<String, int> _kElectronicsPinkSlot = {
  'mobile': 1,
  'laptop': 2,
  'pc': 3,
  'cctv': 4,
  'hometheatre': 5,
};

// Photo Realistic theme's per-category photo — covers all 9 categories
// (unlike _kElectronicsPinkSlot above, which only has 5 3D renders
// today) since a real photo needs no bespoke asset production. Same
// CachedCloudImage disk-cache mechanism as dashboard_screen.dart.
const Map<String, String> _kElectronicsPhotoUrl = {
  'mobile':
      'https://images.unsplash.com/photo-1511707171634-5f897ff02aa9?w=200&q=80',
  'laptop':
      'https://images.unsplash.com/photo-1496181133206-80ce9b88a853?w=200&q=80',
  'pc':
      'https://images.unsplash.com/photo-1587831990711-23ca6441447b?w=200&q=80',
  'cctv':
      'https://images.unsplash.com/photo-1557324232-b8917d3c3dcb?w=200&q=80',
  'hometheatre':
      'https://images.unsplash.com/photo-1593359677879-a4bb92f829d1?w=200&q=80',
  'tv':
      'https://images.unsplash.com/photo-1593784991095-a205069470b6?w=200&q=80',
  'gadgets':
      'https://images.unsplash.com/photo-1546868871-7041f2a55e12?w=200&q=80',
  // FIX: old ID 404'd (dead link); swapped for the electrician category's
  // already-verified "technician at work with tools" photo — closest
  // confirmed-working match to an AC service technician on hand.
  'ac_service':
      'https://images.unsplash.com/photo-1621905251189-08b45d6a269e?w=200&q=80',
  'fridge_service':
      'https://images.unsplash.com/photo-1571175443880-49e1d25b2bc5?w=200&q=80',
};

Widget _themedCategoryIcon(
  BuildContext context,
  _ServiceCategory cat,
  double size,
  Widget fallback,
) {
  final iconTheme = context.watch<ThemeService>().iconThemeKey;
  final photoUrl = _kElectronicsPhotoUrl[cat.id];
  if (iconTheme == 'photo_realistic' && photoUrl != null) {
    // CHANGED (Nizam: "photo theme ah innum vera level la set pannlam")
    // — premium shadow+ring treatment matching dashboard_screen.dart's
    // mega-card photo tiles, for one consistent elevated-photo look
    // across the whole app.
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: CachedCloudImage(
          photoUrl,
          width: size,
          height: size,
          cacheWidth: (size * 4).round(),
          errorWidget: fallback,
        ),
      ),
    );
  }
  final pinkSlot = _kElectronicsPinkSlot[cat.id];
  final isPink = pinkSlot != null && iconTheme == 'pink_white_3d';
  if (!isPink) return fallback;
  return Image.asset(
    'assets/images/pink_icons/electronics_${pinkSlot}_a.webp',
    width: size,
    height: size,
    fit: BoxFit.contain,
    errorBuilder: (_, __, ___) => fallback,
  );
}

const _categories = [
  _ServiceCategory(
    id: 'mobile',
    title: 'Mobile',
    subtitle: 'Repair · Service · Unlocking',
    icon: Icons.smartphone_rounded,
    icon2: Icons.phonelink_setup_rounded,
    icon3: Icons.phone_android_rounded,
    color: _kPink,
    emoji: FluentEmojiFlat.mobile_phone,
  ),
  _ServiceCategory(
    id: 'laptop',
    title: 'Laptop',
    subtitle: 'Repair · Upgrade · Data Recovery',
    icon: Icons.laptop_rounded,
    icon2: Icons.laptop_chromebook_rounded,
    icon3: Icons.memory_rounded,
    color: _kBlue,
    emoji: FluentEmojiFlat.laptop,
  ),
  _ServiceCategory(
    id: 'pc',
    title: 'PC / Desktop',
    subtitle: 'Build · Repair · Upgrade',
    icon: Icons.desktop_windows_rounded,
    icon2: Icons.computer_rounded,
    icon3: Icons.developer_board_rounded,
    color: _kPurple,
    emoji: FluentEmojiFlat.desktop_computer,
  ),
  _ServiceCategory(
    id: 'cctv',
    title: 'CCTV',
    subtitle: 'Installation · Maintenance · DVR',
    icon: Icons.videocam_rounded,
    icon2: Icons.camera_outdoor_rounded,
    icon3: Icons.monitor_rounded,
    color: _kTeal,
    emoji: FluentEmojiFlat.video_camera,
  ),
  _ServiceCategory(
    id: 'hometheatre',
    title: 'Home Theatre',
    subtitle: 'Setup · Wiring · Surround Sound',
    icon: Icons.surround_sound_rounded,
    icon2: Icons.speaker_rounded,
    icon3: Icons.home_rounded,
    color: _kOrange,
  ),
  _ServiceCategory(
    id: 'tv',
    title: 'TV',
    subtitle: 'LED · Smart TV · Panel Repair',
    icon: Icons.tv_rounded,
    icon2: Icons.cast_rounded,
    icon3: Icons.settings_input_antenna_rounded,
    color: _kGold,
    emoji: FluentEmojiFlat.television,
  ),
  _ServiceCategory(
    id: 'gadgets',
    title: 'Gadgets',
    subtitle: 'Earbuds · Tablets · Accessories',
    icon: Icons.headphones_rounded,
    icon2: Icons.tablet_rounded,
    icon3: Icons.watch_rounded,
    color: _kGreen,
  ),
  // NEW (per Nizam/CTO's approved feature batch): AC + Fridge service
  // booking tiles.
  _ServiceCategory(
    id: 'ac_service',
    title: 'AC Service',
    subtitle: 'Installation · Gas Refill · Repair',
    icon: Icons.ac_unit_rounded,
    icon2: Icons.thermostat_rounded,
    icon3: Icons.hvac_rounded,
    color: _kBlue,
    emoji: FluentEmojiFlat.snowflake,
  ),
  _ServiceCategory(
    id: 'fridge_service',
    title: 'Fridge Service',
    subtitle: 'Repair · Gas Refill · Maintenance',
    icon: Icons.kitchen_rounded,
    icon2: Icons.ac_unit_rounded,
    icon3: Icons.build_rounded,
    color: _kTeal,
  ),
];

// ================================================================
// MAIN SCREEN — now a Scaffold with its own bottom nav (Book /
// Status), matching dashboard_screen.dart's _buildBottomNav style
// exactly (Row of InkWell icon+label items, easy to extend with more
// tabs later — same convention as the main app's 5-item bottom bar).
// ================================================================
class NJTechStoreScreen extends StatefulWidget {
  const NJTechStoreScreen({super.key});

  @override
  State<NJTechStoreScreen> createState() => _NJTechStoreScreenState();
}

class _NJTechStoreScreenState extends State<NJTechStoreScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildBookTab(context),
          _buildStatusTab(context),
        ],
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  // ── Bottom Nav — 2 items today (Book / Status), same visual
  // convention as dashboard_screen.dart's _buildBottomNav so this page
  // reads as part of the same app. The `items` list is written so
  // adding a 3rd tab later (e.g. "Warranty") is a one-line addition.
  Widget _buildBottomNav() {
    const items = [
      {'icon': Icons.grid_view_rounded, 'label': 'Book'},
      {'icon': Icons.timeline_rounded, 'label': 'Status'},
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _kBg,
        border: const Border(top: BorderSide(color: _kBorder)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: List.generate(items.length, (i) {
            final active = _tabIndex == i;
            final icon = items[i]['icon']! as IconData;
            final label = items[i]['label']! as String;
            return Expanded(
              child: InkWell(
                onTap: () => setState(() => _tabIndex = i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: active ? _kPink : _kMuted, size: 24),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 9.5,
                          color: active ? _kPink : _kMuted,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  // ── Book tab — the original category grid + banners, unchanged
  // content, just moved into its own tab body.
  Widget _buildBookTab(BuildContext context) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        _buildSliverAppBar(context),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          sliver: SliverToBoxAdapter(child: _buildTopBanner()),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Text(
              'What do you need?',
              style: GoogleFonts.outfit(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: _kText,
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, i) => _CategoryTile(
                category: _categories[i],
                onTap: () => _showCategoryModal(context, _categories[i]),
              ),
              childCount: _categories.length,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 3,
              childAspectRatio: 1.1,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          sliver: SliverToBoxAdapter(child: _buildWhyNJCard()),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          sliver: SliverToBoxAdapter(child: _buildCallBanner(context)),
        ),
      ],
    );
  }

  // ── Status tab — full-page version of "My Enquiries": every
  // request this customer sent, newest first. Completed requests read
  // straight from ServiceRequestCacheService's local Hive cache with
  // NO Firestore listener attached (see _StatusEnquiryCard below) —
  // only requests still in progress stay on a live snapshot listener,
  // since only those can still change.
  Widget _buildStatusTab(BuildContext context) {
    return SafeArea(
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Service Status',
                style: GoogleFonts.outfit(
                  color: _kText,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
            sliver: SliverToBoxAdapter(child: _buildMyEnquiries(context)),
          ),
        ],
      ),
    );
  }

  // ── Sliver AppBar ─────────────────────────────────────────────
  Widget _buildSliverAppBar(BuildContext context) {
    return SliverAppBar(
      expandedHeight: 160,
      pinned: true,
      backgroundColor: _kNJDark,
      leading: IconButton(
        icon: const Icon(
          Icons.arrow_back_ios_new_rounded,
          color: Colors.white,
          size: 20,
        ),
        onPressed: () => Navigator.pop(context),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [_kNJDark, _kNJDark2, Color(0xFF3D1560)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 48, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _kPink.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _kPink.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          'NJ TECH',
                          style: GoogleFonts.outfit(
                            color: _kPink,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _kGreen.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 5,
                              height: 5,
                              decoration: const BoxDecoration(
                                color: _kGreen,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Open Now',
                              style: GoogleFonts.outfit(
                                color: _kGreen,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'All In One\nElectronic Services',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Erode · Sales · Service · Installation',
                    style: GoogleFonts.outfit(
                      color: Colors.white54,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── My Enquiries ───────────────────────────────────────────────
  // Database-efficient by design:
  //  - COMPLETED requests: once this device has seen a request reach
  //    'completed', it's written to ServiceRequestCacheService's local
  //    Hive box (see _StatusEnquiryLive below) and every later render
  //    reads that cached copy — no Firestore listener stays attached
  //    to a request whose data will never change again.
  //  - IN-PROGRESS requests (pending/hero_assigned/in_progress/
  //    nearing_completion/admin_review): kept on a live Firestore
  //    listener, since only these can still change.
  // The two sources are combined into one list, newest first.
  Widget _buildMyEnquiries(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'My Enquiries',
          style: GoogleFonts.outfit(
            color: _kText,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        _EnquiriesList(customerId: user.uid),
      ],
    );
  }

  // ── Top Banner ────────────────────────────────────────────────
  Widget _buildTopBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            _kPink.withValues(alpha: 0.08),
            _kPurple.withValues(alpha: 0.05),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kPink.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: _kPink.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.electric_bolt_rounded,
              color: _kPink,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Free Diagnosis for First Visit!',
                  style: GoogleFonts.outfit(
                    color: _kText,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tap any category to book or send an enquiry',
                  style: GoogleFonts.outfit(
                    color: _kMuted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Why NJ Tech Card ──────────────────────────────────────────
  Widget _buildWhyNJCard() {
    final points = [
      (Icons.verified_rounded, _kGreen, 'Certified Technicians'),
      (Icons.timer_rounded, _kBlue, 'Same Day Service'),
      (Icons.currency_rupee_rounded, _kGold, 'Transparent Pricing'),
      (Icons.shield_rounded, _kPurple, '6 Month Warranty'),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _kSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Why NJ Tech?',
            style: GoogleFonts.outfit(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: _kText,
            ),
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 4,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            children: points
                .map(
                  (p) => Row(
                    children: [
                      Icon(p.$1, color: p.$2, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          p.$3,
                          style: GoogleFonts.outfit(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _kText,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  // ── Bottom Call Banner ────────────────────────────────────────
  Widget _buildCallBanner(BuildContext context) {
    return GestureDetector(
      onTap: () async {
        final uri = Uri.parse('tel:$_kNJPhone');
        if (await canLaunchUrl(uri)) launchUrl(uri);
      },
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [_kNJDark, _kNJDark2],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: _kPink.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.phone_rounded, color: _kPink, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Call Us Directly',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '+91 95978 79191 · Mon–Sat 9am–8pm',
                    style: GoogleFonts.outfit(
                      color: Colors.white54,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _kPink,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.arrow_forward_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Show Category Modal ───────────────────────────────────────
  void _showCategoryModal(BuildContext context, _ServiceCategory cat) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CategoryModal(category: cat),
    );
  }
}

// ================================================================
// CATEGORY TILE WIDGET
// ================================================================
class _CategoryTile extends StatefulWidget {
  final _ServiceCategory category;
  final VoidCallback onTap;
  const _CategoryTile({required this.category, required this.onTap});

  @override
  State<_CategoryTile> createState() => _CategoryTileState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<_ServiceCategory>('category', category));
    properties.add(ObjectFlagProperty<VoidCallback>.has('onTap', onTap));
  }
}

class _CategoryTileState extends State<_CategoryTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  int _iconIndex = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _iconIndex = (_iconIndex + 1) % 3);
        _ctrl.forward(from: 0);
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  IconData get _currentIcon {
    switch (_iconIndex) {
      case 0:
        return widget.category.icon;
      case 1:
        return widget.category.icon2;
      default:
        return widget.category.icon3;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.category;
    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        decoration: BoxDecoration(
          color: cat.color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cat.color.withValues(alpha: 0.15)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.only(top: 10, left: 6, right: 6, bottom: 6),
        child: Stack(
          children: [
            Column(
              children: [
                // Title
                Text(
                  cat.title,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _kText,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 8),
                // Animated Icon
                Expanded(
                  child: Center(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: cat.color.withValues(alpha: 0.3),
                            blurRadius: 12,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.all(12),
                      // FIX (Nizam's "modernize icons" request): categories
                      // with a confirmed FluentEmojiFlat match (the colorful
                      // icon family the rest of the app's main UI already
                      // uses) show that single static icon instead of the
                      // old monochrome 3-icon cycling animation. Categories
                      // without one keep the original animation unchanged.
                      child: _themedCategoryIcon(
                        context,
                        cat,
                        32,
                        cat.emoji != null
                            ? SvgPicture.string(
                                cat.emoji!,
                                width: 32,
                                height: 32,
                              )
                            : AnimatedSwitcher(
                                duration: const Duration(milliseconds: 500),
                                transitionBuilder: (child, anim) =>
                                    ScaleTransition(
                                  scale: CurvedAnimation(
                                    parent: anim,
                                    curve: Curves.elasticOut,
                                  ),
                                  child: FadeTransition(
                                    opacity: anim,
                                    child: child,
                                  ),
                                ),
                                child: Icon(
                                  _currentIcon,
                                  key: ValueKey<int>(_iconIndex),
                                  size: 32,
                                  color: cat.color,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            // Tap hint arrow
            Positioned(
              bottom: 0,
              right: 0,
              child: Icon(
                Icons.arrow_forward_ios_rounded,
                size: 10,
                color: cat.color.withValues(alpha: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ================================================================
// CATEGORY MODAL BOTTOM SHEET
// ================================================================
class _CategoryModal extends StatefulWidget {
  final _ServiceCategory category;
  const _CategoryModal({required this.category});

  @override
  State<_CategoryModal> createState() => _CategoryModalState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<_ServiceCategory>('category', category));
  }
}

class _CategoryModalState extends State<_CategoryModal> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _issueCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  // NEW (per Nizam's request): pickup/inspection location, same
  // Use-My-Location + Select-on-Map pattern as every other order form.
  final _addressCtrl = TextEditingController();
  double? _addressLat;
  double? _addressLng;
  bool _sending = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _issueCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  // Submits the enquiry as a real service_requests doc (same Broadcast
  // Order System used by Hero Booking / Food / Grocery — see
  // service_request_service.dart) instead of launching a visible
  // wa.me link. The category the customer tapped (widget.category) is
  // carried straight into `details.category` — the customer never has
  // to re-select it. After creation, this pushes into
  // ServiceRequestTrackingScreen, the SAME graphical step tracker
  // Hero Booking and Food Genie already use, requestType:
  // 'electronics_service'.
  //
  // NOTE: sending an admin-side WhatsApp/push alert for this request
  // type is a separate, not-yet-built piece (needs either a WhatsApp
  // Business API/Twilio account, or an admin FCM push — neither exists
  // in this codebase yet). For now the request simply appears in the
  // admin dashboard's live service_requests list like every other
  // Broadcast Order System request.
  Future<void> _submitRequest() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    // GUEST MODE (Aug 11 2026): guard after form validation, before the
    // currentUser read. The "Please sign in to send an enquiry" snackbar
    // below is now only a safety net — a guest gets the sheet, not a
    // dead end. See auth_prompt_service.dart.
    if (!await requireRealAuth(
      context,
      reason: 'Sign in so our service team can call you back',
    )) {
      return;
    }
    if (!mounted) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) {
        // GUEST MODE: was _kRed. Needing an account is not an error.
        showSignInRequiredSnack(
          context,
          message: 'Sign in to send your enquiry',
        );
      }
      return;
    }

    setState(() => _sending = true);

    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final issue = _issueCtrl.text.trim();

    try {
      final resolvedCustomerPhone = phone.isNotEmpty
          ? phone
          : await AuthService().resolveCustomerPhone(user);
      final requestId = await ServiceRequestService().createServiceRequest(
        requestType: 'electronics_service',
        customerId: user.uid,
        customerName: name.isNotEmpty ? name : (user.displayName ?? 'Customer'),
        customerPhone: resolvedCustomerPhone,
        details: {
          'category': widget.category.id,
          'categoryLabel': widget.category.title,
          'issue': issue,
          if (_addressCtrl.text.trim().isNotEmpty)
            'address': _addressCtrl.text.trim(),
          if (_addressLat != null) 'locationLat': _addressLat,
          if (_addressLng != null) 'locationLng': _addressLng,
        },
      );

      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => HeroSearchRadarScreen(
            requestId: requestId,
            serviceLabel: widget.category.title,
            matchedScreenBuilder: (id) => ServiceRequestTrackingScreen(
              requestId: id,
              requestType: 'electronics_service',
            ),
          ),
        ),
      );
      if (mounted) Navigator.pop(context); // close this bottom sheet
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to send enquiry: $e'),
            backgroundColor: _kRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _callNow() async {
    final uri = Uri.parse('tel:$_kNJPhone');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.category;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return Container(
      margin: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 60,
        bottom: bottom + 12,
      ),
      decoration: BoxDecoration(
        color: _kBg,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 40,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── Modal Header ────────────────────────────────────
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [_kNJDark, cat.color.withValues(alpha: 0.8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Drag handle
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.white30,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: _themedCategoryIcon(
                            context,
                            cat,
                            28,
                            cat.emoji != null
                                ? SvgPicture.string(
                                    cat.emoji!,
                                    width: 28,
                                    height: 28,
                                  )
                                : Icon(
                                    cat.icon,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                cat.title,
                                style: GoogleFonts.outfit(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                cat.subtitle,
                                style: GoogleFonts.outfit(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close_rounded,
                              color: Colors.white70,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    // ── Call Button ──────────────────────────────────
                    GestureDetector(
                      onTap: _callNow,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [_kGreen, Color(0xFF009624)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: _kGreen.withValues(alpha: 0.35),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.phone_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Call for Enquiry / Booking',
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // ── Divider ──────────────────────────────────────
                    Row(
                      children: [
                        const Expanded(child: Divider(color: _kBorder)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'or send an enquiry',
                            style: GoogleFonts.outfit(
                              color: _kMuted,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const Expanded(child: Divider(color: _kBorder)),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // ── Enquiry Form ─────────────────────────────────
                    Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          // Service (auto-filled display)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: cat.color.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: cat.color.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              children: [
                                _themedCategoryIcon(
                                  context,
                                  cat,
                                  18,
                                  cat.emoji != null
                                      ? SvgPicture.string(
                                          cat.emoji!,
                                          width: 18,
                                          height: 18,
                                        )
                                      : Icon(
                                          cat.icon,
                                          color: cat.color,
                                          size: 18,
                                        ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Service: ${cat.title}',
                                  style: GoogleFonts.outfit(
                                    color: cat.color,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cat.color.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Auto',
                                    style: GoogleFonts.outfit(
                                      color: cat.color,
                                      fontSize: 8,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),

                          // Name field
                          _FormField(
                            controller: _nameCtrl,
                            hint: 'Your Name',
                            icon: Icons.person_outline_rounded,
                            validator: (v) => (v?.trim().isEmpty ?? true)
                                ? 'Please enter your name'
                                : null,
                          ),

                          const SizedBox(height: 10),

                          // Phone field
                          _FormField(
                            controller: _phoneCtrl,
                            hint: 'Phone Number',
                            icon: Icons.phone_outlined,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(10),
                            ],
                            validator: (v) {
                              final val = v?.trim() ?? '';
                              if (val.isEmpty) {
                                return 'Please enter phone number';
                              }
                              if (val.length < 10) {
                                return 'Enter valid 10-digit number';
                              }
                              return null;
                            },
                          ),

                          const SizedBox(height: 10),

                          // Issue field
                          TextFormField(
                            controller: _issueCtrl,
                            maxLines: 3,
                            style: GoogleFonts.outfit(
                              color: _kText,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              hintText:
                                  'Describe your issue or service needed...',
                              hintStyle: GoogleFonts.outfit(
                                color: _kMuted,
                                fontSize: 13,
                              ),
                              prefixIcon: const Padding(
                                padding: EdgeInsets.only(bottom: 40),
                                child: Icon(
                                  Icons.edit_note_rounded,
                                  color: _kMuted,
                                  size: 20,
                                ),
                              ),
                              filled: true,
                              fillColor: _kSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: cat.color.withValues(alpha: 0.5),
                                ),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 14,
                              ),
                            ),
                            validator: (v) => (v?.trim().isEmpty ?? true)
                                ? 'Please describe your issue'
                                : null,
                          ),

                          const SizedBox(height: 10),

                          // Pickup/inspection address — NEW (per Nizam's
                          // request): this form previously collected zero
                          // location data, so a hero assigned to pick up the
                          // device or inspect it on-site had nowhere to
                          // navigate to. Optional (not validated) since some
                          // enquiries are drop-off-at-shop only.
                          TextFormField(
                            controller: _addressCtrl,
                            maxLines: 2,
                            style:
                                GoogleFonts.outfit(color: _kText, fontSize: 14),
                            decoration: InputDecoration(
                              hintText:
                                  'Pickup / inspection address (optional)',
                              hintStyle: GoogleFonts.outfit(
                                color: _kMuted,
                                fontSize: 13,
                              ),
                              filled: true,
                              fillColor: _kSurface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          LocationCaptureField(
                            addressController: _addressCtrl,
                            pickerTitle: 'Pickup / inspection location',
                            accentColor: cat.color,
                            onLocationPicked: (lat, lng) {
                              setState(() {
                                _addressLat = lat;
                                _addressLng = lng;
                              });
                            },
                          ),

                          const SizedBox(height: 16),

                          // Submit Button — creates a trackable service request
                          GestureDetector(
                            onTap: _sending ? null : _submitRequest,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: _sending
                                      ? [_kMuted, _kMuted]
                                      : [_kPink, _kPinkDark],
                                ),
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: _sending
                                    ? []
                                    : [
                                        BoxShadow(
                                          color: _kPink.withValues(alpha: 0.4),
                                          blurRadius: 14,
                                          offset: const Offset(0, 5),
                                        ),
                                      ],
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (_sending)
                                    const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  else ...[
                                    const Icon(
                                      Icons.send_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Send Enquiry',
                                      style: GoogleFonts.outfit(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),

                          const SizedBox(height: 8),
                          Text(
                            "Track your request's progress right after submitting",
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                              color: _kMuted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ================================================================
// REUSABLE FORM FIELD
// ================================================================
class _FormField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;

  const _FormField({
    required this.controller,
    required this.hint,
    required this.icon,
    this.keyboardType,
    this.inputFormatters,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      style: GoogleFonts.outfit(color: _kText, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.outfit(color: _kMuted, fontSize: 13),
        prefixIcon: Icon(icon, color: _kMuted, size: 20),
        filled: true,
        fillColor: _kSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _kPink, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _kRed),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      validator: validator,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      DiagnosticsProperty<TextEditingController>('controller', controller),
    );
    properties.add(StringProperty('hint', hint));
    properties.add(DiagnosticsProperty<IconData>('icon', icon));
    properties
        .add(DiagnosticsProperty<TextInputType?>('keyboardType', keyboardType));
    properties.add(
      IterableProperty<TextInputFormatter>(
        'inputFormatters',
        inputFormatters,
      ),
    );
    properties.add(
      ObjectFlagProperty<String? Function(String?)?>.has(
        'validator',
        validator,
      ),
    );
  }
}

// ================================================================
// _EnquiriesList — merges cached-completed + live in-progress
// requests. Terminal statuses ('completed') never listen on
// Firestore beyond confirming the terminal state once; everything
// else stays live. See ServiceRequestCacheService for the local
// storage layer this reads/writes.
// ================================================================
class _EnquiriesList extends StatefulWidget {
  final String customerId;
  const _EnquiriesList({required this.customerId});

  @override
  State<_EnquiriesList> createState() => _EnquiriesListState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('customerId', customerId));
  }
}

class _EnquiriesListState extends State<_EnquiriesList> {
  // One-time discovery query (not a live listener) — finds every
  // electronics_service request id this customer has ever sent, plus
  // that request's status as of right now. Requests already known
  // completed (in the Hive cache) skip straight to the cached render
  // path below and never get a live listener attached; requests NOT
  // yet completed get one via _LiveEnquiryCard.
  late Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _discoverFuture;

  @override
  void initState() {
    super.initState();
    _discoverFuture = _discover();
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _discover() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('service_requests')
        .where('customerId', isEqualTo: widget.customerId)
        .where('requestType', isEqualTo: 'electronics_service')
        .orderBy('createdAt', descending: true)
        .get();
    return snapshot.docs;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      future: _discoverFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SkeletonCardList(
            itemCount: 3,
            padding: EdgeInsets.zero,
            shrinkWrap: true,
          );
        }
        if (snapshot.hasError) {
          return const Text(
            'Could not load your enquiries.',
            style: TextStyle(color: _kMuted, fontSize: 12),
          );
        }
        final docs = snapshot.data ?? [];
        if (docs.isEmpty) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _kSurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'No enquiries yet. Tap any category above to send one! 🔧',
              style: TextStyle(color: _kMuted, fontSize: 13),
            ),
          );
        }
        return ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, i) => _EnquiryCardRouter(doc: docs[i]),
        );
      },
    );
  }
}

// Decides, per request, whether to render from the permanent local
// cache (completed — zero Firestore reads) or attach a live listener
// (still in progress — status can still change).
class _EnquiryCardRouter extends StatefulWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  const _EnquiryCardRouter({required this.doc});

  @override
  State<_EnquiryCardRouter> createState() => _EnquiryCardRouterState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      DiagnosticsProperty<QueryDocumentSnapshot<Map<String, dynamic>>>(
        'doc',
        doc,
      ),
    );
  }
}

class _EnquiryCardRouterState extends State<_EnquiryCardRouter> {
  late Future<Map<String, dynamic>?> _cachedFuture;

  @override
  void initState() {
    super.initState();
    _cachedFuture =
        ServiceRequestCacheService().getCachedRequest(widget.doc.id);
  }

  @override
  Widget build(BuildContext context) {
    final initialData = widget.doc.data();
    final initialStatus = initialData['status'] as String? ?? 'pending';

    return FutureBuilder<Map<String, dynamic>?>(
      future: _cachedFuture,
      builder: (context, snapshot) {
        final cached = snapshot.data;
        if (cached != null) {
          // Already cached as completed on this device — render
          // straight from Hive, no Firestore listener at all.
          return _EnquiryCardView(
            requestId: widget.doc.id,
            data: cached,
            fromCache: true,
          );
        }
        if (initialStatus == 'completed') {
          // Completed (seen via the discovery query) but not cached
          // yet on this device (e.g. completed on another device, or
          // the cache write below hasn't finished) — cache it now so
          // future opens skip Firestore entirely for this request.
          unawaited(
            ServiceRequestCacheService()
                .cacheCompletedRequest(widget.doc.id, _withMillis(initialData)),
          );
          return _EnquiryCardView(
            requestId: widget.doc.id,
            data: initialData,
            fromCache: false,
          );
        }
        // Still in progress — live listener, since status can change.
        return _LiveEnquiryCard(
          requestId: widget.doc.id,
          initialData: initialData,
        );
      },
    );
  }
}

// Live Firestore listener — used ONLY while a request has not yet
// reached 'completed'. The instant it does, this widget performs the
// single write into ServiceRequestCacheService (the "same time as
// completion" write Nizam asked for) and from then on this specific
// request never needs another Firestore read.
class _LiveEnquiryCard extends StatefulWidget {
  final String requestId;
  final Map<String, dynamic> initialData;
  const _LiveEnquiryCard({required this.requestId, required this.initialData});

  @override
  State<_LiveEnquiryCard> createState() => _LiveEnquiryCardState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('requestId', requestId));
    properties.add(
      DiagnosticsProperty<Map<String, dynamic>>('initialData', initialData),
    );
  }
}

class _LiveEnquiryCardState extends State<_LiveEnquiryCard> {
  bool _cachedOnce = false;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('service_requests')
          .doc(widget.requestId)
          .trackedSnapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? widget.initialData;
        final status = data['status'] as String? ?? 'pending';

        if (status == 'completed' && !_cachedOnce) {
          _cachedOnce = true;
          // Fires exactly once, right as this device first observes
          // completion — the same moment triggers both the UI update
          // (this StreamBuilder rebuild) and the local Hive write.
          unawaited(
            ServiceRequestCacheService()
                .cacheCompletedRequest(widget.requestId, _withMillis(data)),
          );
        }

        return _EnquiryCardView(
          requestId: widget.requestId,
          data: data,
          fromCache: false,
        );
      },
    );
  }
}

// Pure rendering widget — identical look whether the data came from
// Firestore or the local cache.
class _EnquiryCardView extends StatelessWidget {
  final String requestId;
  final Map<String, dynamic> data;
  final bool fromCache;
  const _EnquiryCardView({
    required this.requestId,
    required this.data,
    required this.fromCache,
  });

  @override
  Widget build(BuildContext context) {
    final details =
        (data['details'] as Map).map((k, v) => MapEntry(k.toString(), v));
    final categoryLabel = (details['categoryLabel'] as String?)?.trim();
    final issue = (details['issue'] as String?)?.trim();
    final status = (data['status'] as String?) ?? 'pending';

    final isStillSearching = status == 'pending' || status == 'admin_review';

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => isStillSearching
              ? HeroSearchRadarScreen(
                  requestId: requestId,
                  serviceLabel: categoryLabel?.isNotEmpty ?? false
                      ? categoryLabel!
                      : 'Repair Hero',
                  matchedScreenBuilder: (id) => ServiceRequestTrackingScreen(
                    requestId: id,
                    requestType: 'electronics_service',
                  ),
                )
              : ServiceRequestTrackingScreen(
                  requestId: requestId,
                  requestType: 'electronics_service',
                ),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _kSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _kBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (categoryLabel != null && categoryLabel.isNotEmpty)
                        ? categoryLabel
                        : 'Electronics enquiry',
                    style: GoogleFonts.outfit(
                      color: _kText,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (issue != null && issue.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      issue,
                      style: const TextStyle(color: _kMuted, fontSize: 12),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            StatusBadge(requestType: 'electronics_service', status: status),
          ],
        ),
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('requestId', requestId));
    properties.add(DiagnosticsProperty<Map<String, dynamic>>('data', data));
    properties.add(DiagnosticsProperty<bool>('fromCache', fromCache));
  }
}

/// Converts Firestore Timestamp fields to plain epoch-millis ints
/// before handing the map to ServiceRequestCacheService, which stores
/// it in Hive (Timestamps don't survive Hive's binary serialization).
Map<String, dynamic> _withMillis(Map<String, dynamic> data) {
  final result = Map<String, dynamic>.from(data);
  for (final key in ['createdAt', 'updatedAt']) {
    final value = result[key];
    if (value is Timestamp) {
      result['${key}Ms'] = value.millisecondsSinceEpoch;
      result.remove(key);
    }
  }
  if (result['createdAtMs'] == null) {
    result['createdAtMs'] = DateTime.now().millisecondsSinceEpoch;
  }
  return result;
}
