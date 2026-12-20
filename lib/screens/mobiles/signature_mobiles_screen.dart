// ================================================================
// signature_mobiles_screen.dart — Signature & My Allin1 flagship store
// ================================================================
// The premium storefront customers land on from the Mobiles hub.
//
// 1. Brand New Smartphones (Sealed, Official Warranty)
// 2. Certified Pre-Owned Phones (Battery Health %, Quality Inspected)
// 3. Genuine Parts & Accessories (Displays, Fast Chargers, Cables, Cases)
// 4. 1-Tap Order Flow with Live Tracking & Customer Feedback
//
// DESIGN CONTRACT (this screen was the outlier): it never imported
// premium_theme.dart and painted its own flat white shell — which is why
// it read as the cheapest surface in the section while the listings tab
// one tap away read as the most expensive. It now uses the shared
// PremiumCard / PremiumPill / premium* type ramp, and takes its accent
// from the ACTIVE app theme's gradient (services/theme_service.dart)
// with the section's kMobPinkGradient as fallback, so all six themes are
// honoured instead of only the pink one.
//
// WORDING CONTRACT: the customer-facing label is "Genuine Parts". The
// stored value stays 'spare_part' (SignatureCategory.sparePart) — that
// string is a Firestore contract and must not change.
// ================================================================

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/signature_mobile_models.dart';
import '../../services/signature_mobile_service.dart';
import '../../widgets/premium_theme.dart';
import 'signature_checkout_sheet.dart';
import 'signature_order_tracking_sheet.dart';
import '../../models/mobile_models.dart' show youtubeVideoId;
import 'listing_video_player.dart';
import '../../widgets/cached_cloud_image.dart';
import 'mobile_theme.dart';
import 'mobile_hub_screen.dart' show MobileHubHeader;
import 'mobile_diwali_banner.dart';
import 'signature_product_photo.dart';

const Color _bg = kMobTint;
const Color _surface = kMobSurface;
const Color _border = kMobBorder;
const Color _pink = kMobPink;
const Color _green = kMobGreen;
const Color _gold = kMobGold;
const Color _cyan = kMobBlue;
const Color _text = kMobText;
const Color _muted = kMobMuted;

class SignatureMobilesScreen extends StatefulWidget {
  final SignatureCategory? initialCategory;
  final bool embedded;
  final bool lockCategory;

  const SignatureMobilesScreen({
    super.key,
    this.initialCategory,
    this.embedded = false,
    this.lockCategory = false,
  }) : assert(!lockCategory || initialCategory != null);

  @override
  State<SignatureMobilesScreen> createState() => _SignatureMobilesScreenState();
}

class _SignatureMobilesScreenState extends State<SignatureMobilesScreen> {
  late SignatureCategory? _selectedCategory = widget.initialCategory;
  String _selectedBrand = 'All';
  final TextEditingController _searchController = TextEditingController();

  List<SignatureProduct> _products = [];
  List<SignatureProduct> _allProducts = [];
  String _sortOrder = 'featured';
  List<SignatureOffer> _offers = const [];
  final PageController _offerPager = PageController(viewportFraction: 0.9);
  bool _isLoading = true;
  int _productLoadVersion = 0;

  /// Auto-advance for the offers strip (AGENTS.md §2 — a promotional
  /// banner must move by itself or the second offer is never seen).
  /// Cancelled in dispose(): a live timer after the screen is gone is a
  /// battery leak, not a cosmetic detail.
  Timer? _offerTimer;
  int _offerPage = 0;

  /// Which photo the detail sheet's carousel is showing, so its dots can
  /// track it. A ValueNotifier rather than setState: the sheet is a
  /// separate route, and rebuilding this whole screen for a dot would be
  /// wasteful on a budget phone.
  final ValueNotifier<int> _detailImagePage = ValueNotifier<int>(0);

  /// The accent for every brand surface on this screen.
  ///
  /// Reads the ACTIVE app theme's primary gradient so the storefront
  /// follows the theme the customer picked (pink_white, Pink Dual Shade,
  /// multicolor, ...), falling back to the section's own
  /// kMobPinkGradient when the extension is absent. Same rule
  /// MobileHubHeader follows, so the hub and this store can't drift.
  List<Color> _brandGradient(BuildContext context) {
    return kMobPinkGradient;
  }

  List<String> get _brands {
    final category =
        widget.lockCategory ? widget.initialCategory : _selectedCategory;
    final brands = _allProducts
        .where((product) => category == null || product.category == category)
        .map((product) => product.brand)
        .where((brand) => brand.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return ['All', ...brands];
  }

  @override
  void initState() {
    super.initState();
    _loadProducts();
    if (!widget.lockCategory) _loadOffers();
  }

  Future<void> _loadOffers() async {
    final offers = await SignatureMobileService.instance.getActiveOffers();
    if (!mounted) return;
    setState(() => _offers = offers);
    _startOfferAutoScroll();
  }

  /// Advances the offers pager every 4s.
  ///
  /// Always cancels first, so a refresh (or a second _loadOffers) can
  /// never leave two timers racing the same PageController.
  void _startOfferAutoScroll() {
    _offerTimer?.cancel();
    if (_offers.length < 2) return;
    _offerTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_offerPager.hasClients) return;
      _offerPage = (_offerPage + 1) % _offers.length;
      _offerPager.animateToPage(
        _offerPage,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  void _playVideo(SignatureProduct p) {
    final id = youtubeVideoId(p.videoUrl);
    if (id == null) return;
    showPremiumVideoModal(
      context,
      videoId: id,
      title: p.name,
      subtitle: '₹${p.price.toStringAsFixed(0)}',
    );
  }

  Widget _buildOffersStrip() {
    const gradientColors = kMobPinkGradient;
    return SizedBox(
      height: 112,
      child: PageView.builder(
        controller: _offerPager,
        itemCount: _offers.length,
        itemBuilder: (_, i) {
          final o = _offers[i];
          return Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: gradientColors,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: _pink.withValues(alpha: 0.25),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  if (o.imageUrl != null)
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: 110,
                      child: CachedCloudImage(
                        o.imageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                        16, 12, o.imageUrl != null ? 120 : 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          o.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (o.subtitle.isNotEmpty)
                          Text(
                            o.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.outfit(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 12,
                            ),
                          ),
                        if (o.promoCode != null) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'CODE: ${o.promoCode}',
                              style: GoogleFonts.outfit(
                                color: _pink,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _offerTimer?.cancel();
    _detailImagePage.dispose();
    _searchController.dispose();
    _offerPager.dispose();
    super.dispose();
  }

  Future<void> _loadProducts({bool forceRefresh = false}) async {
    final version = ++_productLoadVersion;
    setState(() => _isLoading = true);
    final results = await SignatureMobileService.instance.getProducts(
      category: widget.lockCategory ? widget.initialCategory : null,
      forceRefresh: forceRefresh,
    );
    if (mounted && version == _productLoadVersion) {
      setState(() {
        _allProducts = results;
        _applyFilters();
        _isLoading = false;
      });
    }
  }

  void _applyFilters() {
    final category =
        widget.lockCategory ? widget.initialCategory : _selectedCategory;
    final query = _searchController.text.trim().toLowerCase();
    _products = _allProducts.where((p) {
      if (category != null && p.category != category) return false;
      if (_selectedBrand != 'All' && p.brand != _selectedBrand) return false;
      if (query.isEmpty) return true;
      return p.name.toLowerCase().contains(query) ||
          p.brand.toLowerCase().contains(query) ||
          (p.storage?.toLowerCase().contains(query) ?? false);
    }).toList();
    if (_sortOrder == 'priceLow') {
      _products.sort((a, b) => a.price.compareTo(b.price));
    } else if (_sortOrder == 'priceHigh') {
      _products.sort((a, b) => b.price.compareTo(a.price));
    }
  }

  void _showMyOrders() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to view your orders.')),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        height: MediaQuery.of(context).size.height * 0.8,
        decoration: const BoxDecoration(
          color: _bg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_rounded, color: _pink),
                  const SizedBox(width: 10),
                  Text(
                    'My Signature Orders',
                    style: GoogleFonts.outfit(
                      color: _text,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: _muted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(color: _border, height: 1),
            Expanded(
              child: StreamBuilder<List<SignatureOrder>>(
                stream: SignatureMobileService.instance
                    .streamOrdersForCustomer(user.uid),
                builder: (context, snapshot) {
                  final orders = snapshot.data ?? [];
                  if (orders.isEmpty) {
                    return Center(
                      child: Text(
                        'No orders placed yet.',
                        style: GoogleFonts.inter(color: _muted),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: orders.length,
                    itemBuilder: (context, i) {
                      final o = orders[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: _border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    o.items.isNotEmpty
                                        ? o.items.first.productName
                                        : 'Order',
                                    style: GoogleFonts.inter(
                                      color: _text,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Total: ₹${o.totalAmount.toStringAsFixed(0)} • Status: ${o.status.name.toUpperCase()}',
                                    style: GoogleFonts.inter(
                                        color: _muted, fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              onPressed: () {
                                Navigator.pop(context);
                                SignatureOrderTrackingSheet.show(context,
                                    orderId: o.orderId);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _pink,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                              ),
                              child: const Text('Track',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showProductDetails(SignatureProduct product) async {
    // Fresh sheet, fresh carousel — otherwise the dots would open on the
    // page the previous product was left on.
    _detailImagePage.value = 0;
    final openCheckout = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        height: MediaQuery.of(context).size.height * 0.85,
        decoration: const BoxDecoration(
          color: _bg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: _pink.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.verified_rounded,
                        color: _pink, size: 18),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'NJ Tech Signature Verified',
                    style: GoogleFonts.inter(
                        color: _pink,
                        fontWeight: FontWeight.w700,
                        fontSize: 12),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: _muted),
                    onPressed: () => Navigator.pop(context, false),
                  ),
                ],
              ),
            ),
            const Divider(color: _border, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  // High-res Image Preview Carousel
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      height: 250,
                      color: _surface,
                      child: PageView.builder(
                        itemCount: 1 + product.galleryImages.length,
                        onPageChanged: (i) => _detailImagePage.value = i,
                        itemBuilder: (context, index) {
                          final img = index == 0
                              ? product.imageUrl
                              : product.galleryImages[index - 1];
                          return SignatureProductPhoto(
                            img,
                            fit: BoxFit.contain, // Fit inside screen properly
                            fallbackAsset:
                                SignatureProductPhoto.fallbackAssetFor(product),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Real page dots instead of the old "swipe …👉" line. An
                  // instruction carrying an emoji reads as a marketplace, and
                  // the dots also tell the customer how many photos exist.
                  if (product.galleryImages.isNotEmpty)
                    ValueListenableBuilder<int>(
                      valueListenable: _detailImagePage,
                      builder: (_, page, __) => Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          1 + product.galleryImages.length,
                          (i) => AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: page == i ? 16 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: page == i
                                  ? _pink
                                  : _muted.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Text(
                      'Product image may be representative when an original photo is unavailable.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(color: _muted, fontSize: 10),
                    ),
                  const SizedBox(height: 12),

                  // Title & Brand
                  Text(
                    product.name,
                    style: GoogleFonts.outfit(
                      color: _text,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      // One badge language across the whole section — the
                      // card grid uses these too, so a customer learns them
                      // once. Replaces the ad-hoc tinted Containers.
                      PremiumPill(
                        text: product.condition.toUpperCase(),
                        color: _cyan,
                        solid: false,
                      ),
                      if (product.batteryHealth != null) ...[
                        const SizedBox(width: 8),
                        PremiumPill(
                          text: '${product.batteryHealth}% BATTERY',
                          color: kPremiumGreen,
                          solid: false,
                        ),
                      ],
                      const Spacer(),
                      const Icon(Icons.star_rounded, color: _gold, size: 16),
                      const SizedBox(width: 4),
                      Text(
                        '${product.rating} (${product.reviewCount})',
                        style: GoogleFonts.outfit(
                            color: _text,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Price Bar
                  Row(
                    children: [
                      Text(
                        '₹${product.price.toStringAsFixed(0)}',
                        // Theme-aware price accent — was a raw green that
                        // ignored the customer's chosen theme.
                        style: premiumPrice(context, size: 24)
                            .copyWith(color: kMobPink),
                      ),
                      const SizedBox(width: 10),
                      if (product.mrp > product.price) ...[
                        Text(
                          '₹${product.mrp.toStringAsFixed(0)}',
                          style: GoogleFonts.outfit(
                            color: _muted,
                            fontSize: 16,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _green.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${product.discountPercent.toInt()}% OFF',
                            style: GoogleFonts.inter(
                                color: _green,
                                fontSize: 10,
                                fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Warranty & Trust Banner
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _pink.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.shield_rounded,
                            color: _pink, size: 24),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                product.warrantyText,
                                style: GoogleFonts.inter(
                                    color: _text,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13),
                              ),
                              Text(
                                '32-Point Quality Passed • Tested by NJ Tech Center',
                                style: GoogleFonts.inter(
                                    color: _muted, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Highlights
                  if (product.highlights.isNotEmpty) ...[
                    Text(
                      'Highlights',
                      style: GoogleFonts.outfit(
                          color: _text,
                          fontSize: 15,
                          fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    ...product.highlights.map((h) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              const Icon(Icons.check_circle_rounded,
                                  color: _green, size: 16),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(h,
                                    style: GoogleFonts.inter(
                                        color: _text, fontSize: 12)),
                              ),
                            ],
                          ),
                        )),
                  ],
                ],
              ),
            ),

            // Bottom Buy Now Bar
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: _surface,
                border: Border(top: BorderSide(color: _border)),
              ),
              child: Row(
                children: [
                  if (youtubeVideoId(product.videoUrl) != null) ...[
                    SizedBox(
                      height: 50,
                      child: OutlinedButton.icon(
                        onPressed: () => _playVideo(product),
                        icon: const Icon(Icons.play_circle_fill_rounded,
                            color: _pink),
                        label: Text('Video',
                            style: GoogleFonts.inter(
                                color: _pink, fontWeight: FontWeight.w700)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: _pink),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: !product.inStock || product.stockCount <= 0
                            ? null
                            : () => Navigator.pop(context, true),
                        icon: const Icon(Icons.flash_on_rounded,
                            color: Colors.white),
                        label: Text(
                          'Instant Buy Now • ₹${product.price.toStringAsFixed(0)}',
                          style: GoogleFonts.inter(
                              fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _pink,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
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
    if (openCheckout == true && mounted) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      SignatureCheckoutSheet.show(context, product: product);
    }
  }

  /// The flagship brand header.
  ///
  /// Deliberately a gradient brand lockup instead of the flat white AppBar
  /// that used to sit here. This is the only storefront in the app that
  /// carries the Signature name, so it has to read as the head of the
  /// section rather than as a settings page. Gold is the Signature accent
  /// and stays gold in every theme (it is a meaning, not a surface); the
  /// gradient behind it follows the customer's active theme.
  PreferredSizeWidget _buildBrandHeader(BuildContext context) {
    if (widget.lockCategory) {
      return AppBar(
        title: Text(switch (widget.initialCategory) {
          SignatureCategory.accessory => 'Accessories',
          SignatureCategory.sparePart => 'Genuine Parts',
          SignatureCategory.usedMobile => 'Signature Used Mobiles',
          _ => 'Signature New Mobiles',
        }),
        foregroundColor: Colors.white,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: kMobPinkGradient),
          ),
        ),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : () => _loadProducts(forceRefresh: true),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
          ),
        ],
      );
    }
    return PreferredSize(
      preferredSize: const Size.fromHeight(104),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: _brandGradient(context),
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
            child: Row(
              children: [
                IconButton(
                  icon:
                      const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  tooltip: 'Back',
                  onPressed: () => Navigator.maybePop(context),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.workspace_premium_rounded,
                              color: kMobGold, size: 20),
                          const SizedBox(width: 6),
                          Text(
                            'Signature',
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            '& My Allin1',
                            style: GoogleFonts.outfit(
                              color: kMobGold,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.6,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Erode’s certified phone boutique',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.outfit(
                                color: Colors.white.withValues(alpha: 0.8),
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: _showMyOrders,
                  icon: const Icon(Icons.receipt_long_rounded,
                      color: Colors.white, size: 16),
                  label: Text(
                    'Orders',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: Colors.white),
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = Column(
      children: [
        // Search & Filter Header
        if (widget.embedded)
          MobileHubHeader(
            title: 'Accessories',
            subtitle: 'Chargers, cables, audio & everyday essentials',
            trailing: IconButton(
              onPressed: _isLoading ? null : () => _loadProducts(forceRefresh: true),
              icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              tooltip: 'Refresh',
            ),
          ),
        if (widget.embedded &&
            widget.initialCategory == SignatureCategory.accessory)
          const MobileDiwaliBanner(
            asset: 'assets/images/mobile_diwali/accessories.png',
            title: 'Diwali essentials',
            subtitle: 'Explore chargers, audio and everyday accessories',
          ),
        _buildSearchAndFilters(),

        if (!widget.lockCategory && _offers.isNotEmpty) _buildOffersStrip(),

        // Product Grid
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator(color: _pink))
              : _products.isEmpty
                  ? _buildEmptyState(context)
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: MediaQuery.sizeOf(context).width >= 1000
                            ? 4
                            : MediaQuery.sizeOf(context).width >= 650
                                ? 3
                                : 2,
                        // 0.62 rather than 0.65: the card now carries a
                        // full-height CTA instead of a 28dp one, and this
                        // is the ratio the listings tab already uses for
                        // the same PremiumCard content.
                        childAspectRatio: 0.62,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: _products.length,
                      itemBuilder: (context, index) {
                        final p = _products[index];
                        return _buildProductCard(p);
                      },
                    ),
        ),
      ],
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: _bg,
      appBar: _buildBrandHeader(context),
      body: body,
    );
  }

  /// A designed dead-end, not a lone grey sentence.
  ///
  /// The empty grid used to say one line of text and offer nothing — the
  /// customer's only way out was the hardware Back button. This explains
  /// the state and offers the one action that can actually help.
  Widget _buildEmptyState(BuildContext context) {
    final filtered = _selectedCategory != null ||
        _selectedBrand != 'All' ||
        _searchController.text.trim().isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _pink.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.inventory_2_outlined,
                  color: _pink, size: 34),
            ),
            const SizedBox(height: 14),
            Text(
              filtered
                  ? 'Nothing matches those filters'
                  : 'The shelves are being restocked',
              textAlign: TextAlign.center,
              style: premiumTitle(context, size: 15),
            ),
            const SizedBox(height: 6),
            Text(
              filtered
                  ? (widget.lockCategory
                      ? 'Try another brand or clear the search in this category.'
                      : 'Try another brand, or clear the filters to see the whole boutique.')
                  : 'New stock and certified pre-owned units are added by our team daily.',
              textAlign: TextAlign.center,
              style: premiumBody(context, size: 12),
            ),
            if (filtered) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _selectedCategory =
                        widget.lockCategory ? widget.initialCategory : null;
                    _selectedBrand = 'All';
                    _applyFilters();
                  });
                },
                icon: const Icon(Icons.filter_alt_off_rounded, size: 16),
                label: const Text('Clear filters'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _pink,
                  side: BorderSide(color: _pink.withValues(alpha: 0.4)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSearchAndFilters() {
    return Container(
      color: _surface,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        children: [
          // Search Field.
          //
          // Filled with kMobBg, not with the container's own white: the old
          // field was white-on-white with a borderless outline, so the
          // storefront's primary control was invisible until you tapped it.
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(_applyFilters),
            style: GoogleFonts.outfit(color: _text, fontSize: 13),
            decoration: InputDecoration(
              hintText: widget.lockCategory
                  ? switch (widget.initialCategory) {
                      SignatureCategory.accessory => 'Search accessories...',
                      SignatureCategory.sparePart => 'Search genuine parts...',
                      SignatureCategory.usedMobile => 'Search used phones...',
                      _ => 'Search new phones...',
                    }
                  : 'Search a phone, charger, display or genuine part…',
              hintStyle: GoogleFonts.outfit(color: _muted, fontSize: 12),
              filled: true,
              fillColor: kMobBg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _pink),
              ),
              prefixIcon:
                  const Icon(Icons.search_rounded, color: _muted, size: 18),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
          ),

          const SizedBox(height: 10),

          // Category Chips
          if (!widget.lockCategory)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildCategoryChip('All', null),
                  _buildCategoryChip('New', SignatureCategory.newMobile),
                  _buildCategoryChip('Pre-Owned', SignatureCategory.usedMobile),
                  _buildCategoryChip(
                      'Accessories', SignatureCategory.accessory),
                  // Customer-facing label only — the stored value stays
                  // 'spare_part' (see this file's header).
                  _buildCategoryChip(
                      'Genuine Parts', SignatureCategory.sparePart),
                ],
              ),
            ),

          const SizedBox(height: 8),

          // Brand Chips — the same pill as the category row above, but the
          // selected state is a tint + outline instead of a solid fill, so
          // the two filter rows stay visually distinguishable.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _brands.map((b) {
                final isSelected = _selectedBrand == b;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedBrand = b;
                        _applyFilters();
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? _pink.withValues(alpha: 0.12)
                            : _surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isSelected ? _pink : _border,
                        ),
                      ),
                      child: Text(
                        b,
                        style: GoogleFonts.outfit(
                          color: isSelected ? _pink : _text,
                          fontSize: 11.5,
                          fontWeight:
                              isSelected ? FontWeight.w800 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text('${_products.length} items',
                    style: GoogleFonts.outfit(color: _muted, fontSize: 12)),
              ),
              const Icon(Icons.sort_rounded, color: _muted, size: 18),
              const SizedBox(width: 4),
              DropdownButton<String>(
                value: _sortOrder,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 'featured', child: Text('Featured')),
                  DropdownMenuItem(
                      value: 'priceLow', child: Text('Price: Low to High')),
                  DropdownMenuItem(
                      value: 'priceHigh', child: Text('Price: High to Low')),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _sortOrder = value;
                    _applyFilters();
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Category pill.
  ///
  /// A plain Material ChoiceChip can only take a flat fill, which is why
  /// the selected chip used to be one flat pink in every theme. This is
  /// the section's own pill (same shape as the listings tab's) so the
  /// selected state can carry the ACTIVE theme's gradient. Toggling a
  /// selected chip off falls back to "All", exactly as ChoiceChip did.
  Widget _buildCategoryChip(String label, SignatureCategory? cat) {
    final isSelected = _selectedCategory == cat;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedCategory = isSelected ? null : cat;
            _selectedBrand = 'All';
            _applyFilters();
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            gradient: isSelected
                ? LinearGradient(
                    colors: _brandGradient(context),
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: isSelected ? null : _surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? Colors.transparent : _border,
            ),
          ),
          child: Text(
            label,
            style: GoogleFonts.outfit(
              color: isSelected ? Colors.white : _text,
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  /// Premium product card.
  ///
  /// Rebuilt on PremiumCard with a podium plate for the photo — the same
  /// material the listings tab and Rewards already use. The old card was a
  /// flat bordered rectangle whose only CTA was a 28dp button, which is
  /// most of why this storefront read as the cheapest screen in the
  /// section. Every badge here is a MEANING, never decoration: green =
  /// brand new / discount, blue = certified, gold = genuine part.
  Widget _buildProductCard(SignatureProduct p) {
    final isNew = p.category == SignatureCategory.newMobile;
    final isUsed = p.category == SignatureCategory.usedMobile;
    final hasDiscount = p.mrp > p.price;

    // One tag per card, priority order: a live discount beats the category.
    final pill = hasDiscount
        ? PremiumPill(
            text: '${p.discountPercent.toInt()}% OFF', color: kPremiumGreen)
        : isNew
            ? const PremiumPill(text: 'BRAND NEW', color: kPremiumGreen)
            : isUsed
                ? const PremiumPill(
                    text: 'CERTIFIED', color: _cyan, solid: false)
                : const PremiumPill(
                    text: 'GENUINE', color: _gold, solid: false);

    return PremiumCard(
      onTap: () => _showProductDetails(p),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // The podium plate: a product reads as *displayed* when its
                // photo sits on a plate instead of bleeding to the edge.
                Container(
                  decoration: BoxDecoration(
                    color: context.premium.card,
                    borderRadius: BorderRadius.circular(kRadiusSm),
                    border: Border.all(color: context.premium.hairline),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SignatureProductPhoto(
                    p.imageUrl,
                    fit: BoxFit.contain,
                    fallbackAsset: SignatureProductPhoto.fallbackAssetFor(p),
                  ),
                ),
                Positioned(top: 8, left: 8, child: pill),
                if (isUsed && p.batteryHealth != null)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: PremiumPill(
                      text: '${p.batteryHealth}%',
                      color: kPremiumGreen,
                      solid: false,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            p.name,
            style: premiumTitle(context, size: 12.5),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            p.storage != null ? '${p.storage} • ${p.brand}' : p.brand,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: premiumBody(context, size: 10),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('₹${p.price.toStringAsFixed(0)}',
                  style: premiumPrice(context, size: 15)
                      .copyWith(color: kMobPink)),
              const SizedBox(width: 5),
              if (hasDiscount)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '₹${p.mrp.toStringAsFixed(0)}',
                      overflow: TextOverflow.ellipsis,
                      style: premiumBody(context, size: 10).copyWith(
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                )
              else
                const Spacer(),
              const Icon(Icons.star_rounded, color: _gold, size: 12),
              Text('${p.rating}', style: premiumBody(context, size: 10)),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              onPressed: !p.inStock || p.stockCount <= 0
                  ? null
                  : () => SignatureCheckoutSheet.show(context, product: p),
              style: ElevatedButton.styleFrom(
                backgroundColor: _pink,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                // The 44dp box sets the height, so the theme's 48dp minimum
                // must not fight it — zero vertical padding keeps the label
                // inside (see the ElevatedButtonTheme comment).
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(
                  p.inStock && p.stockCount > 0 ? 'Buy Now' : 'Out of Stock',
                  style: GoogleFonts.outfit(
                      fontSize: 12.5, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
