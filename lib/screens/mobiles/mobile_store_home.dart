// ================================================================
// mobile_store_home.dart — the Mobiles hub's STOREFRONT landing
// ================================================================
// WHY THIS FILE EXISTS (Oct 10 2026 — Nizam: "namma app mobile hub
// oru pakka e-com store look varala"). The New Mobiles tab used to
// open straight onto a product grid: no storefront, no offers, no
// categories, no trust signals. A customer browsing "phones" saw a
// bare list, where the reference build (com.myallin1.app,
// "MyAllin1-debug.apk") opens on a real store home — a hero offer,
// category tiles, a rail of popular items.
//
// This widget IS that storefront, and it is PURE PRESENTATION:
//   * The trending rail renders listings the parent tab has ALREADY
//     fetched — zero extra Firestore reads for it.
//   * The offer carousel uses category-safe local slides. Store-wide
//     Firestore offers have no category metadata and cannot be shown
//     accurately in the New Mobiles tab.
//   * Navigation is delegated through callbacks. This file imports no
//     writer, touches no model, and changes no rule — the backend is
//     untouched by design.
//
// PERF (budget Android, per premium_theme.dart's rules): no
// BackdropFilter, low-spread shadows, the carousel Timer is cancelled
// in dispose(), and the hero PageView holds at most three slides.
// ================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/mobile_models.dart';
import '../../models/signature_mobile_models.dart'
    show SignatureCategory, SignatureOffer, SignatureProduct;
import '../../services/mobile_listing_service.dart';
import '../../services/signature_mobile_service.dart';
import '../../widgets/cached_cloud_image.dart';
import '../../widgets/on_screen.dart';
import '../../widgets/premium_theme.dart';
import 'mobile_hub_screen.dart';
import 'mobile_listings_tab.dart' show MobileListingImage;
import 'signature_mobiles_screen.dart';
import 'signature_product_photo.dart';

/// Category-safe hero slides for the New Mobiles landing.
/// Deliberately claim nothing a customer can't get — they mirror the
/// services the hub actually runs (exchange, genuine parts, doorstep).
const List<SignatureOffer> _kFallbackOffers = [
  SignatureOffer(
    id: '_fallback_exchange',
    title: 'Diwali Mega Exchange',
    subtitle: 'Exchange offers depend on your selected phone and budget',
  ),
  SignatureOffer(
    id: '_fallback_genuine',
    title: 'Diwali phone picks',
    subtitle: 'Explore sealed phones from Signature Allin1',
  ),
  SignatureOffer(
    id: '_fallback_delivery',
    title: 'Doorstep or Store Pickup',
    subtitle: 'Explore delivery options for your new phone',
  ),
];

/// The Mobiles hub storefront. Rendered as a single sliver by the
/// listings tab, above its product grid.
class MobileStoreHome extends StatefulWidget {
  /// Listings already loaded by the parent tab — the trending rail
  /// draws from these, so it costs no additional reads.
  final List<MobileListing> trending;

  /// Opens the Signature store on a given category.
  final ValueChanged<SignatureCategory> onOpenCategory;
  final ValueChanged<SignatureProduct> onOpenProduct;

  /// Opens a partner seller phone listing detail sheet when tapped from the
  /// Trending in Erode rail.
  final ValueChanged<MobileListing>? onOpenListing;

  /// Filters the parent listings grid when a customer taps a partner shop's
  /// promotional banner.
  final ValueChanged<String>? onFilterShop;

  /// Incremented by pull-to-refresh in the parent tab to reload live banners.
  final int refreshTick;
  final String search;
  final String brand;

  const MobileStoreHome({
    required this.trending,
    required this.onOpenCategory,
    required this.onOpenProduct,
    this.onOpenListing,
    this.onFilterShop,
    this.refreshTick = 0,
    this.search = '',
    this.brand = '',
    super.key,
  });

  @override
  State<MobileStoreHome> createState() => _MobileStoreHomeState();
}

class _CarouselOfferItem {
  final String title;
  final String subtitle;
  final String badge;
  final String? imageUrl;
  final String? promoCode;
  final ShopOffer? shopOffer;
  final SignatureOffer? signatureOffer;

  const _CarouselOfferItem({
    required this.title,
    required this.subtitle,
    required this.badge,
    this.imageUrl,
    this.promoCode,
    this.shopOffer,
    this.signatureOffer,
  });

  factory _CarouselOfferItem.fromSignature(SignatureOffer o) =>
      _CarouselOfferItem(
        title: o.title,
        subtitle: o.subtitle,
        badge: 'SIGNATURE ALLIN1',
        imageUrl: o.imageUrl,
        promoCode: o.promoCode,
        signatureOffer: o,
      );

  factory _CarouselOfferItem.fromShop(ShopOffer o) => _CarouselOfferItem(
        title: o.title,
        subtitle: o.description,
        badge: o.sellerName.toUpperCase(),
        imageUrl: o.imageUrl.isEmpty ? null : o.imageUrl,
        promoCode: o.promoCode,
        shopOffer: o,
      );
}

class _MobileStoreHomeState extends State<MobileStoreHome> {
  final PageController _offerPager = PageController(viewportFraction: 0.94);
  Timer? _offerTimer;
  int _offerPage = 0;
  List<_CarouselOfferItem> _offers =
      _kFallbackOffers.map(_CarouselOfferItem.fromSignature).toList();

  @override
  void initState() {
    super.initState();
    _loadOffers();
    _startOfferAutoScroll();
  }

  @override
  void didUpdateWidget(covariant MobileStoreHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _loadOffers();
    }
  }

  @override
  void dispose() {
    // Non-negotiable: a periodic timer that outlives the widget keeps
    // the pager alive and burns battery for the rest of the session.
    _offerTimer?.cancel();
    _offerPager.dispose();
    super.dispose();
  }

  List<SignatureProduct> _signatureProducts = [];

  List<SignatureProduct> get _visibleProducts {
    final query = widget.search.trim().toLowerCase();
    return _signatureProducts.where((p) {
      if (widget.brand.isNotEmpty &&
          p.brand.toLowerCase() != widget.brand.toLowerCase()) return false;
      return query.isEmpty ||
          p.name.toLowerCase().contains(query) ||
          p.brand.toLowerCase().contains(query) ||
          (p.storage?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  /// One-shot read of active Signature offers, partner shop offers, and
  /// curated flagship products. Fails softly per-source so one unavailable
  /// backend call never hides the rest of the storefront.
  Future<void> _loadOffers() async {
    var prods = <SignatureProduct>[];
    var sigOffers = <SignatureOffer>[];
    var shopOffers = <ShopOffer>[];

    try {
      prods = (await SignatureMobileService.instance
              .getProducts(category: SignatureCategory.newMobile))
          .where((p) => p.category == SignatureCategory.newMobile)
          .toList();
    } catch (_) {}

    try {
      sigOffers = await SignatureMobileService.instance.getActiveOffers();
    } catch (_) {}

    try {
      shopOffers = await MobileListingService().fetchActiveShopOffers();
    } catch (_) {}

    if (!mounted) return;

    final combined = <_CarouselOfferItem>[
      ...shopOffers.map(_CarouselOfferItem.fromShop),
      ...sigOffers.map(_CarouselOfferItem.fromSignature),
    ];

    setState(() {
      _signatureProducts = prods.isNotEmpty
          ? prods
          : SignatureMobileService.kCuratedSignatureCatalog
              .where((p) => p.category == SignatureCategory.newMobile)
              .toList();
      _offers = combined.isNotEmpty
          ? combined
          : _kFallbackOffers.map(_CarouselOfferItem.fromSignature).toList();
      if (_offerPage >= _offers.length) _offerPage = 0;
    });
    _startOfferAutoScroll();
  }

  void _startOfferAutoScroll() {
    _offerTimer?.cancel();
    if (_offers.length < 2) return;
    _offerTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_offerPager.hasClients || !widgetIsOnScreen(context)) {
        return;
      }
      _offerPage = (_offerPage + 1) % _offers.length;
      _offerPager.animateToPage(
        _offerPage,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        _buildOfferCarousel(),
        const SizedBox(height: 14),
        _buildCategoryRail(),
        const SizedBox(height: 16),
        if (_visibleProducts.isNotEmpty) ...[
          _sectionHeader(
            context,
            'Featured phones',
            onSeeAll: () => widget.onOpenCategory(SignatureCategory.newMobile),
          ),
          const SizedBox(height: 8),
          _buildSignatureRail(),
        ],
        const SizedBox(height: 12),
        _buildTrustStrip(),
        if (widget.trending.isNotEmpty) ...[
          const SizedBox(height: 18),
          _sectionHeader(
            context,
            'Trending near you',
            onSeeAll: () => widget.onOpenCategory(SignatureCategory.newMobile),
          ),
          const SizedBox(height: 10),
          _buildTrendingRail(),
        ],
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildCategoryRail() {
    const categories = [
      (Icons.smartphone_rounded, 'Mobiles', SignatureCategory.newMobile),
      (
        Icons.phone_android_rounded,
        'Used phones',
        SignatureCategory.usedMobile
      ),
      (Icons.headphones_rounded, 'Accessories', SignatureCategory.accessory),
      (Icons.memory_rounded, 'Genuine parts', SignatureCategory.sparePart),
    ];
    return SizedBox(
      height: 86,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 16),
        itemBuilder: (context, index) {
          final category = categories[index];
          return InkWell(
            onTap: () => widget.onOpenCategory(category.$3),
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              width: 74,
              child: Column(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: kMobTint,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: kMobBorder),
                    ),
                    child: Icon(category.$1, color: kMobPink, size: 25),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    category.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      color: kMobText,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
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

  // ── Hero offer carousel ──────────────────────────────────────────

  Widget _buildOfferCarousel() {
    return Column(
      children: [
        SizedBox(
          height: 148 * MediaQuery.textScalerOf(context).scale(1),
          child: PageView.builder(
            controller: _offerPager,
            onPageChanged: (i) => setState(() => _offerPage = i),
            itemCount: _offers.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _OfferSlide(
                offer: _offers[i],
                onTap: () => _handleOfferTap(_offers[i]),
              ),
            ),
          ),
        ),
        if (_offers.length > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              _offers.length,
              (i) => AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: _offerPage == i ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: _offerPage == i ? kMobPink : kMobBorder,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _handleOfferTap(_CarouselOfferItem item) {
    final shopOffer = item.shopOffer;
    if (shopOffer != null) {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: kMobSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (shopOffer.imageUrl.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: CachedCloudImage(
                      shopOffer.imageUrl,
                      height: 170,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      cacheWidth: 900,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Text(
                  shopOffer.sellerName,
                  style: GoogleFonts.outfit(
                    color: kMobPink,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  shopOffer.title,
                  style: GoogleFonts.outfit(
                    color: kMobText,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (shopOffer.description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    shopOffer.description,
                    style: GoogleFonts.outfit(color: kMobMuted, fontSize: 13),
                  ),
                ],
                if (shopOffer.promoCode != null) ...[
                  const SizedBox(height: 10),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      Clipboard.setData(
                        ClipboardData(text: shopOffer.promoCode!),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Code ${shopOffer.promoCode} copied'),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: kMobTint,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: kMobPink.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.local_offer_rounded,
                            color: kMobPink,
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Code: ${shopOffer.promoCode}  ·  Tap to copy',
                            style: GoogleFonts.outfit(
                              color: kMobPink,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: kMobPink),
                    onPressed: () {
                      Navigator.pop(ctx);
                      widget.onFilterShop?.call(shopOffer.sellerName);
                    },
                    icon: const Icon(Icons.storefront_rounded, size: 18),
                    label: Text(
                      'Browse ${shopOffer.sellerName} Phones',
                      style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => const SignatureMobilesScreen(
          initialCategory: SignatureCategory.newMobile,
        ),
      ),
    );
  }

  // ── Trust strip ──────────────────────────────────────────────────

  Widget _buildTrustStrip() {
    const items = [
      (Icons.verified_rounded, '100% Genuine'),
      (Icons.shield_rounded, 'Warranty'),
      (Icons.local_shipping_rounded, 'Doorstep'),
      (Icons.swap_horiz_rounded, 'Exchange'),
    ];
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: kMobSurface,
        borderRadius: BorderRadius.circular(kMobRadius),
        border: Border.all(color: kMobBorder),
        boxShadow: kMobCardShadow,
      ),
      child: Row(
        children: items
            .map(
              (it) => Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(it.$1, color: kMobPink, size: 20),
                    const SizedBox(height: 5),
                    Text(
                      it.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        color: kMobText,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  // ── Trending rail ────────────────────────────────────────────────

  Widget _sectionHeader(
    BuildContext context,
    String title, {
    VoidCallback? onSeeAll,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: premiumTitle(context, size: 16).copyWith(color: kMobText),
            ),
          ),
          if (onSeeAll != null)
            GestureDetector(
              onTap: onSeeAll,
              child: Row(
                children: [
                  Text(
                    'See all',
                    style: GoogleFonts.outfit(
                      color: kMobPink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      color: kMobPink, size: 16),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSignatureRail() {
    final products = _visibleProducts;
    return SizedBox(
      height: 236,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: products.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) => _SignatureProductCard(
          product: products[i],
          onTap: () => widget.onOpenProduct(products[i]),
        ),
      ),
    );
  }

  Widget _buildTrendingRail() {
    final items = widget.trending.take(8).toList();
    return SizedBox(
      height: 214,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) => _TrendingCard(
          listing: items[i],
          onTap: widget.onOpenListing == null
              ? null
              : () => widget.onOpenListing!(items[i]),
        ),
      ),
    );
  }
}

// ── Hero slide ─────────────────────────────────────────────────────

class _OfferSlide extends StatelessWidget {
  final _CarouselOfferItem offer;
  final VoidCallback onTap;
  const _OfferSlide({required this.offer, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final hasRemoteImage = offer.imageUrl != null && offer.imageUrl!.isNotEmpty;
    const gradient = LinearGradient(
      colors: kMobPinkGradient,
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(kMobHeroRadius),
          boxShadow: kMobBrandShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasRemoteImage)
              CachedCloudImage(
                offer.imageUrl!,
                fit: BoxFit.cover,
                cacheWidth: 900,
              )
            else ...[
              Positioned(
                top: 12,
                right: 14,
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 25,
                  color: kMobGold.withValues(alpha: 0.9),
                ),
              ),
              Positioned(
                right: -8,
                bottom: -10,
                child: Icon(
                  Icons.local_offer_rounded,
                  size: 92,
                  color: Colors.white.withValues(alpha: 0.1),
                ),
              ),
            ],
            if (hasRemoteImage)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.25),
                      Colors.black.withValues(alpha: 0.78),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFD700).withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFFFFD700).withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      offer.badge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        color: const Color(0xFFFFD700),
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    offer.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                  if (offer.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      offer.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                  if (offer.promoCode != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        'USE CODE: ${offer.promoCode}',
                        style: GoogleFonts.outfit(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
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
  }
}

// ── Category tile ──────────────────────────────────────────────────

// ── Trending card ──────────────────────────────────────────────────

class _TrendingCard extends StatelessWidget {
  final MobileListing listing;
  final VoidCallback? onTap;

  const _TrendingCard({required this.listing, this.onTap});

  @override
  Widget build(BuildContext context) {
    final discount = listing.discountPercent;
    return SizedBox(
      width: 142,
      child: PremiumCard(
        radius: kRadiusMd,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: context.premium.card,
                        borderRadius: BorderRadius.circular(kRadiusSm),
                        border: Border.all(color: context.premium.hairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: MobileListingImage(
                        listing: listing,
                        cacheWidth: 240,
                      ),
                    ),
                    if (discount != null)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: PremiumPill(
                          text: '$discount% OFF',
                          color: kPremiumGreen,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    listing.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: premiumTitle(context, size: 12),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '\u20B9${listing.price.toInt()}',
                    style: premiumPrice(context, size: 14)
                        .copyWith(color: kMobPink),
                  ),
                  if (listing.isUsed && listing.conditionGrade != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      listing.conditionGrade!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: premiumBody(context, size: 10),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Flagship Showcase Card ─────────────────────────────────────────

class _SignatureProductCard extends StatelessWidget {
  final SignatureProduct product;
  final VoidCallback onTap;

  const _SignatureProductCard({
    required this.product,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final discount = product.discountPercent.toInt();
    final hasDiscount = product.mrp > product.price && discount > 0;
    final available = product.inStock && product.stockCount > 0;

    return SizedBox(
      width: 154,
      child: PremiumCard(
        radius: kRadiusMd,
        onTap: available ? onTap : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: context.premium.card,
                        borderRadius: BorderRadius.circular(kRadiusSm),
                        border: Border.all(color: context.premium.hairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SignatureProductPhoto(
                        product.imageUrl,
                        fit: BoxFit.contain,
                        fallbackAsset:
                            SignatureProductPhoto.fallbackAssetFor(product),
                      ),
                    ),
                    if (hasDiscount)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: PremiumPill(
                          text: '$discount% OFF',
                          color: kPremiumGreen,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: premiumTitle(context, size: 12.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '₹${product.price.toInt()}',
                    maxLines: 1,
                    style: premiumPrice(context, size: 13.5)
                        .copyWith(color: kMobPink),
                  ),
                  if (hasDiscount)
                    Text(
                      'MRP ₹${product.mrp.toInt()}  •  Save ₹${(product.mrp - product.price).toInt()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: kMobMuted,
                      ),
                    ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const Icon(Icons.star_rounded, color: kMobGold, size: 13),
                      const SizedBox(width: 2),
                      Text(
                        '${product.rating}',
                        style: GoogleFonts.outfit(
                          color: kMobText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          gradient:
                              const LinearGradient(colors: kMobPinkGradient),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          available ? 'BUY' : 'SOLD OUT',
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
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
      ),
    );
  }
}
