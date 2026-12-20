// ================================================================
// MobileListingsTab — the New / Used browse grids
// ================================================================
// One widget serves both tabs (condition: 'new' | 'used') because the
// grid, filtering, and enquiry flow are identical; only the image
// source and a few badges differ. Keeping it as one widget means a fix
// to the buy flow can't drift between the two tabs.
//
// IMAGE SOURCE — the cost-critical difference between the two:
//   NEW  → shared catalog image (one Cloudinary asset per MODEL, reused
//          by every seller listing it). A seller uploading nothing
//          still gets a proper photo, at zero storage cost to us.
//   USED → the seller's own photo of the actual unit. A stock image
//          would misrepresent a second-hand phone's condition, so this
//          is the one place a per-listing upload is genuinely required.
//   Neither ever falls back to a scraped third-party URL — no photo
//   means MobilePhotoFallback, which is a local icon and costs nothing.
//
// LOADING — one-shot fetch + pull-to-refresh, not a live listener.
// See the header of mobile_hub_screen.dart for why.
// ================================================================

import 'package:cloud_firestore/cloud_firestore.dart' show DocumentSnapshot;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/mobile_models.dart';
import '../../models/signature_mobile_models.dart' show SignatureCategory;
import '../../services/auth_prompt_service.dart';
import '../../services/auth_service.dart';
import '../../services/mobile_catalog_service.dart';
import '../../services/mobile_listing_service.dart';
import '../../services/service_request_service.dart';
import '../../services/used_phone_valuation.dart' show formatRupees;
import '../../widgets/cached_cloud_image.dart';
import '../../widgets/premium_theme.dart';
import '../service_request_tracking_screen.dart';
import 'listing_video_player.dart';
import 'mobile_hub_screen.dart';
import 'mobile_diwali_banner.dart';
import 'mobile_store_home.dart';
import 'signature_checkout_sheet.dart';
import 'sell_your_phone_sheet.dart';
import 'signature_mobiles_screen.dart';
import '../../widgets/skeleton.dart';

class MobileListingsTab extends StatefulWidget {
  /// 'new' or 'used' — see MobileCondition.
  final String condition;

  /// Lets the tab's storefront landing switch the HUB to another tab
  /// (the "Pre-Owned" category tile jumps to Used Mobiles). Nullable so
  /// existing call sites keep compiling; a null simply disables the jump.
  final ValueChanged<int>? onSelectTab;

  const MobileListingsTab({
    required this.condition,
    super.key,
    this.onSelectTab,
  });

  @override
  State<MobileListingsTab> createState() => _MobileListingsTabState();
}

class _MobileListingsTabState extends State<MobileListingsTab>
    with AutomaticKeepAliveClientMixin {
  final MobileListingService _service = MobileListingService();

  List<MobileListing> _all = const [];
  bool _loading = true;
  String? _error;
  String _brandFilter = '';
  String _search = '';
  String _sort = 'relevance';
  double? _budgetMax;
  final Set<String> _compareIds = <String>{};
  final TextEditingController _searchController = TextEditingController();

  // ── PAGINATION (Aug 19 2026, CTO audit) ────────────────────────
  // The cursor for the next page, plus the two flags that stop us from
  // firing overlapping requests. `_loadingMore` is what makes the
  // scroll listener idempotent: it fires on every scroll frame near the
  // bottom, so without this guard one flick would launch a dozen
  // identical queries and pay for every one of them.
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool _hasMore = true;
  bool _loadingMore = false;
  int _loadVersion = 0;
  int _storeRefreshTick = 0;
  bool _enquiring = false;
  final ScrollController _scrollCtrl = ScrollController();

  bool get _isUsed => widget.condition == MobileCondition.used;

  // Keep the fetched list alive across tab switches inside the
  // IndexedStack — otherwise every switch back would re-run the query
  // and re-spend reads for data we already have.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _loadVersion++;
    _scrollCtrl
      ..removeListener(_onScroll)
      ..dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Prefetches the next page while the customer is still ~600px from
  /// the bottom, so the grid keeps flowing and the loader is rarely
  /// seen. All the "don't fire twice" logic lives in _loadMore.
  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 600) {
      _loadMore();
    }
  }

  /// Full reload — also used by pull-to-refresh, which is why it resets
  /// the cursor. Forgetting that reset would make a refresh append page
  /// 2 onto a stale page 1 instead of starting over.
  Future<void> _load() async {
    final version = ++_loadVersion;
    if (mounted) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _cursor = null;
        _hasMore = true;
      });
    }
    try {
      await MobileCatalogService.instance.ensureLoaded();
      // Collection-group reads require an authenticated guest or customer.
      // Main starts guest sign-in asynchronously on a fresh web visit.
      if (FirebaseAuth.instance.currentUser == null) {
        await FirebaseAuth.instance
            .authStateChanges()
            .firstWhere((user) => user != null)
            .timeout(const Duration(seconds: 8));
      }
      final page =
          await _service.fetchListingsPage(condition: widget.condition);
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _all = page.items;
        _cursor = page.lastDoc;
        _hasMore = page.hasMore;
        _loading = false;
        _storeRefreshTick++;
      });
    } catch (e) {
      // DIAGNOSTIC (Aug 19 2026, Nizam: "mobile page la onnume ila").
      // This catch used to collapse EVERY failure into one friendly
      // sentence, which is exactly why an empty Mobile Hub looked
      // identical to "no seller has listed a phone yet" — and the real
      // cause went unseen for days.
      //
      // Collection-group queries require both an applicable recursive
      // Firestore read rule and the matching collection-group index. Keep
      // the raw error visible in logs so permission, index, and network
      // failures remain distinguishable.
      //
      // Logging the raw error costs nothing in release (debugPrint is
      // stripped) and turns the next occurrence into a 10-second fix.
      debugPrint('❌ Mobile Hub load failed (${widget.condition}): $e');
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _loading = false;
        _error = e.toString().contains('failed-precondition') ||
                e.toString().contains('requires an index')
            ? 'Phone listings are still being set up. Please try again shortly.'
            : 'Could not load phones right now. Pull down to retry.';
      });
    }
  }

  /// Appends the next page. Silent on failure by design: the customer
  /// already has results on screen, and throwing a red error banner over
  /// a working grid because page 4 timed out would be worse than simply
  /// letting them retry by scrolling again.
  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _loading || _cursor == null) return;
    final version = _loadVersion;
    setState(() => _loadingMore = true);
    try {
      final page = await _service.fetchListingsPage(
        condition: widget.condition,
        startAfter: _cursor,
      );
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _all = [..._all, ...page.items];
        _cursor = page.lastDoc ?? _cursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      debugPrint('❌ Mobile Hub page load failed: $e');
      if (!mounted || version != _loadVersion) return;
      // _hasMore stays true so a later scroll can retry.
      setState(() => _loadingMore = false);
    }
  }

  List<MobileListing> get _visible {
    final q = _search.trim().toLowerCase();
    final matches = _all.where((l) {
      if (_brandFilter.isNotEmpty && l.brand != _brandFilter) return false;
      if (_budgetMax != null && l.price > _budgetMax!) return false;
      if (q.isEmpty) return true;
      return l.displayName.toLowerCase().contains(q) ||
          l.sellerName.toLowerCase().contains(q);
    }).toList();
    switch (_sort) {
      case 'price_low':
        matches.sort((a, b) => a.price.compareTo(b.price));
      case 'price_high':
        matches.sort((a, b) => b.price.compareTo(a.price));
      case 'newest':
        matches.sort((a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    }
    return matches;
  }

  bool get _isFiltering =>
      _search.trim().isNotEmpty ||
      _brandFilter.isNotEmpty ||
      _budgetMax != null;

  List<MobileListing> get _compareItems => _all
      .where((listing) => _compareIds.contains(listing.id))
      .toList(growable: false);

  void _toggleCompare(MobileListing listing) {
    setState(() {
      if (_compareIds.contains(listing.id)) {
        _compareIds.remove(listing.id);
      } else if (_compareItems.isNotEmpty &&
          _compareItems.first.condition != listing.condition) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Compare ${_compareItems.first.isUsed ? 'used' : 'new'} phones '
              'together. Clear the selection to switch category.',
            ),
          ),
        );
      } else if (_compareIds.length < 3) {
        _compareIds.add(listing.id);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Compare up to 3 phones at a time.')),
        );
      }
    });
  }

  void _showComparison() {
    final items = _compareItems;
    if (items.length < 2) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MobileCompareSheet(items: items),
    );
  }

  /// Brands that actually have stock right now — no point offering a
  /// filter chip that leads to an empty grid.
  List<String> get _availableBrands {
    final set = <String>{};
    for (final l in _all) {
      if (l.brand.isNotEmpty) set.add(l.brand);
    }
    final list = set.toList()..sort();
    return list;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        MobileHubHeader(
          title: _isUsed ? 'Used Mobiles' : 'New Mobiles',
          subtitle: _isUsed
              ? 'Verified second-hand phones from local shops'
              : 'Signature phones & exchange offers',
          trailing: IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
          ),
        ),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildTopHeaderSections() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSearchBar(),
        if (_isUsed)
          const MobileDiwaliBanner(
            asset: 'assets/images/mobile_diwali/used-mobiles.png',
            title: 'Exchange this Diwali',
            subtitle: 'Your phone, condition and budget shape the quote',
          ),
        _buildDiwaliExchangeHeroBanner(),
        if (_isUsed) _buildSignatureBanner(),
        if (_availableBrands.isNotEmpty) _buildBrandChips(),
        if (_isUsed) _buildSellYourPhoneBanner(),
      ],
    );
  }

  Widget _buildDiwaliExchangeHeroBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: () => showSellYourPhoneSheet(context, initialExchange: true),
          borderRadius: BorderRadius.circular(14),
          child: Ink(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: kMobPinkGradient,
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.circular(14),
              boxShadow: kMobBrandShadow,
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.swap_horiz_rounded, color: Colors.white, size: 18),
                SizedBox(width: 8),
                Text(
                  'Exchange your phone',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSignatureBanner() {
    const gradientColors = kMobPinkGradient;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => SignatureMobilesScreen(
                initialCategory: _isUsed
                    ? SignatureCategory.usedMobile
                    : SignatureCategory.newMobile,
                lockCategory: true,
              ),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [kMobTint, kMobTile],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kMobPink.withValues(alpha: 0.45)),
            boxShadow: [
              BoxShadow(
                color: kMobPink.withValues(alpha: 0.15),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: gradientColors,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.stars_rounded,
                    color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Signature Allin1',
                          style: GoogleFonts.outfit(
                            color: kMobText,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: kMobGold.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                                color: kMobGold.withValues(alpha: 0.6)),
                          ),
                          child: Text(
                            'OFFICIAL',
                            style: GoogleFonts.outfit(
                              color: const Color(0xFFB7791F),
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _isUsed
                          ? 'Certified pre-owned phones from Signature Allin1'
                          : 'Brand new sealed phones from Signature Allin1',
                      style: GoogleFonts.outfit(
                        color: kMobMuted,
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios_rounded,
                  color: kMobPink, size: 14),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _search = v),
        style: GoogleFonts.outfit(color: kMobText, fontSize: 14),
        decoration: InputDecoration(
          hintText: 'Search phone or shop…',
          hintStyle: GoogleFonts.outfit(color: kMobMuted, fontSize: 13),
          prefixIcon: const Icon(Icons.search_rounded, color: kMobMuted),
          suffixIcon: PopupMenuButton<String>(
            tooltip: 'Sort phones',
            icon: const Icon(Icons.tune_rounded, color: kMobPink),
            onSelected: (value) => setState(() {
              if (value.startsWith('budget_')) {
                _budgetMax = switch (value) {
                  'budget_10000' => 10000,
                  'budget_20000' => 20000,
                  'budget_30000' => 30000,
                  'budget_50000' => 50000,
                  _ => null,
                };
              } else {
                _sort = value;
              }
            }),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'relevance', child: Text('Recommended')),
              PopupMenuItem(
                  value: 'price_low', child: Text('Price: low to high')),
              PopupMenuItem(
                  value: 'price_high', child: Text('Price: high to low')),
              PopupMenuItem(value: 'newest', child: Text('Newest listings')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'budget_all', child: Text('Any budget')),
              PopupMenuItem(
                  value: 'budget_10000', child: Text('Up to ₹10,000')),
              PopupMenuItem(
                  value: 'budget_20000', child: Text('Up to ₹20,000')),
              PopupMenuItem(
                  value: 'budget_30000', child: Text('Up to ₹30,000')),
              PopupMenuItem(
                  value: 'budget_50000', child: Text('Up to ₹50,000')),
            ],
          ),
          filled: true,
          fillColor: kMobSurface,
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: kMobBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: kMobBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: kMobPink),
          ),
        ),
      ),
    );
  }

  Widget _buildBrandChips() {
    final brands = _availableBrands;
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: brands.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final isAll = i == 0;
          final brand = isAll ? '' : brands[i - 1];
          final active = _brandFilter == brand;
          return GestureDetector(
            onTap: () => setState(() => _brandFilter = brand),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: active ? kMobPink : kMobSurface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: active ? kMobPink : kMobBorder),
              ),
              child: Text(
                isAll ? 'All' : brand,
                style: GoogleFonts.outfit(
                  color: active ? Colors.white : kMobText,
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Used tab only — the "customer can submit their old phone" half of
  /// the flow. Routes through the existing electronics_service pipeline
  /// as an enquiry, so it needs no new backend.
  Widget _buildSellYourPhoneBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: const Icon(Icons.sell_rounded, color: kMobPink),
        title: Text('Sell your old phone',
            style: GoogleFonts.outfit(
                color: kMobText, fontWeight: FontWeight.w700)),
        subtitle: const Text('Choose your model and get an estimated price'),
        trailing: const Icon(Icons.chevron_right_rounded, color: kMobMuted),
        onTap: () => showSellYourPhoneSheet(context),
      ),
    );
  }

  /// The storefront landing (hero offers + category tiles + trust strip
  /// + trending rail). Shown on the New tab only, above the grid, so the
  /// tab opens like a store home instead of a bare list. Pure widget —
  /// see mobile_store_home.dart for why this costs no extra reads.
  Widget _buildStoreHome() {
    return MobileStoreHome(
      trending: _visible,
      search: _search,
      brand: _brandFilter,
      refreshTick: _storeRefreshTick,
      onFilterShop: (shopName) {
        _searchController.text = shopName;
        setState(() {
          _search = shopName;
          _brandFilter = '';
        });
      },
      onOpenListing: _openListing,
      onOpenProduct: (product) =>
          SignatureCheckoutSheet.show(context, product: product),
      onOpenCategory: (category) {
        if (category == SignatureCategory.usedMobile &&
            widget.onSelectTab != null) {
          widget.onSelectTab!(1);
          return;
        }
        if (category == SignatureCategory.accessory &&
            widget.onSelectTab != null) {
          widget.onSelectTab!(2);
          return;
        }
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => SignatureMobilesScreen(
              initialCategory: category,
              lockCategory: true,
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return SkeletonGrid(
        crossAxisCount: MediaQuery.of(context).size.width > 600 ? 3 : 2,
      );
    }

    final items = _visible;

    // RefreshIndicator needs a scrollable child even when empty, hence
    // the ListView wrapper on the empty state.
    if (items.isEmpty) {
      return RefreshIndicator(
        color: kMobPink,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _buildTopHeaderSections(),
            if (!_isUsed) ...[
              _buildStoreHome(),
              const SizedBox(height: 24),
            ],
            Icon(
              _error != null
                  ? Icons.storefront_outlined
                  : Icons.smartphone_rounded,
              color: kMobMuted.withValues(alpha: 0.6),
              size: 44,
            ),
            const SizedBox(height: 12),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 36),
                child: Text(
                  _error != null
                      ? _error!
                      : _hasMore
                          ? _isFiltering
                              ? 'No match in the phones loaded so far. More shop listings are available.'
                              : 'More shop listings are available. Load the next page to browse them.'
                          : _search.isNotEmpty
                              ? 'No shop listings match "$_search".'
                              : (_all.isEmpty
                                  ? (_isUsed
                                      ? 'Local shops haven’t listed used units yet. Check back soon or submit your phone above!'
                                      : 'External shop inventory is syncing. Visit our Official Store above for verified stock!')
                                  : 'No phones match your selected brand filter.'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    color: kMobMuted,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (_hasMore && _error == null)
              Center(
                child: FilledButton.icon(
                  onPressed: _loadingMore ? null : _loadMore,
                  icon: _loadingMore
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.expand_more_rounded),
                  label: Text(_isFiltering
                      ? 'Search more listings'
                      : 'Load more listings'),
                ),
              ),
            if (_isFiltering) ...[
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _search = '';
                      _brandFilter = '';
                      _budgetMax = null;
                    });
                  },
                  child: const Text('Clear filters'),
                ),
              ),
            ],
            Center(
              child: OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded,
                    size: 16, color: kMobPink),
                label: Text(
                  'Refresh Listings',
                  style: GoogleFonts.outfit(
                      color: kMobPink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: kMobPink.withValues(alpha: 0.4)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // The grid and the "loading more" footer are separate slivers rather
    // than a fake extra grid cell — a spinner squeezed into a 0.62
    // aspect-ratio tile would be badly distorted, and it would also
    // break the two-column rhythm on the last row.
    return RefreshIndicator(
      color: kMobPink,
      onRefresh: _load,
      child: CustomScrollView(
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildTopHeaderSections()),
          if (!_isUsed) SliverToBoxAdapter(child: _buildStoreHome()),
          if (_compareItems.isNotEmpty)
            SliverToBoxAdapter(child: _buildCompareBar()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: MediaQuery.of(context).size.width > 600 ? 3 : 2,
                childAspectRatio: 0.62,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _MobileCard(
                  listing: items[i],
                  onTap: () => _openListing(items[i]),
                  onPlayVideo: () => _playVideo(items[i]),
                  compared: _compareIds.contains(items[i].id),
                  onCompare: () => _toggleCompare(items[i]),
                ),
                childCount: items.length,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
              child: Center(
                child: _loadingMore
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: kMobPink,
                          strokeWidth: 2,
                        ),
                      )
                    // Only claim "that's everything" once the server has
                    // actually said so AND the customer isn't filtering
                    // — with a search active, the end of the loaded set
                    // is not the end of the catalog.
                    : (_isFiltering && _hasMore)
                        ? TextButton.icon(
                            onPressed: _loadMore,
                            icon: const Icon(Icons.expand_more_rounded),
                            label: const Text('Search more listings'),
                          )
                        : (!_hasMore &&
                                _search.trim().isEmpty &&
                                _brandFilter.isEmpty &&
                                items.length > 6)
                            ? Text(
                                "That's all the phones for now",
                                style: GoogleFonts.outfit(
                                  color: kMobMuted,
                                  fontSize: 11.5,
                                ),
                              )
                            : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompareBar() {
    final count = _compareItems.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: kMobPinkGradient),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.compare_arrows_rounded,
                color: Colors.white, size: 19),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$count phone${count == 1 ? '' : 's'} selected',
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              onPressed: count < 2 ? null : _showComparison,
              child: Text(
                count < 2 ? 'Select one more' : 'Compare',
                style: const TextStyle(color: Colors.white),
              ),
            ),
            IconButton(
              tooltip: 'Clear comparison',
              onPressed: () => setState(_compareIds.clear),
              icon: const Icon(Icons.close_rounded,
                  color: Colors.white, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  /// Straight to the player, bypassing the detail sheet. Still lazy —
  /// showPremiumVideoModal builds the controller only once the sheet
  /// itself is constructed, i.e. after this tap.
  void _playVideo(MobileListing listing) {
    final id = youtubeVideoId(listing.youtubeUrl);
    if (id == null) return;
    showPremiumVideoModal(
      context,
      videoId: id,
      title: listing.displayName,
      subtitle: listing.sellerName,
    );
  }

  void _openListing(MobileListing listing) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _ListingDetailSheet(
        listing: listing,
        onEnquire: (quote) => _sendBuyEnquiry(listing, quote),
      ),
    );
  }

  /// Buy enquiry. Reuses the live 'electronics_service' pipeline rather
  /// than inventing a requestType, so it inherits the existing hero
  /// dispatch, admin visibility, tracking screen and Firestore rules
  /// with zero backend change. The details map carries the listing
  /// context — `service_requests` create rules put no hasOnly()
  /// restriction on `details`, so new keys are safe to add.
  Future<void> _sendBuyEnquiry(
    MobileListing listing,
    ExchangeQuote? quote,
  ) async {
    // The detail sheet stays open through the phone lookup + create, so
    // a second tap would dispatch a duplicate request to heroes.
    if (_enquiring) return;
    if (!await requireRealAuth(
      context,
      reason: 'Sign in to enquire about this phone',
    )) {
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);

    // Trade-in, when the customer evaluated a phone in the detail sheet.
    // This path has no order total to reduce — the shop quotes the final
    // price — so the value travels as an intent carrying the SAME figures
    // the wizard showed, for a human to confirm.
    final hasTradeIn = quote != null && quote.minValue > 0;
    final tradeInDevice = hasTradeIn ? quote.deviceLabel : null;
    final tradeInMin = hasTradeIn ? quote.minValue : 0;
    final tradeInMax = hasTradeIn ? quote.maxValue : 0;
    final tradeInRequestId = quote?.requestId;
    final tradeInNote = tradeInDevice == null
        ? ''
        : '\nTrade-in: $tradeInDevice — app estimate '
            '${formatRupees(tradeInMin)}–${formatRupees(tradeInMax)}';

    _enquiring = true;
    try {
      final phone = await AuthService().resolveCustomerPhone(user);
      final requestId = await ServiceRequestService().createServiceRequest(
        requestType: 'electronics_service',
        customerId: user.uid,
        customerName: user.displayName ?? 'Customer',
        customerPhone: phone,
        details: <String, dynamic>{
          'category': 'mobile',
          'categoryLabel': 'Mobile',
          'intent': _isUsed ? 'buy_used_mobile' : 'buy_new_mobile',
          'issue':
              'Purchase enquiry: ${listing.displayName} — ₹${listing.price.toInt()}'
                  '${listing.isUsed ? ' (${listing.conditionGrade ?? 'Used'})' : ''}'
                  ' from ${listing.sellerName}'
                  '$tradeInNote',
          'listingId': listing.id,
          'sellerId': listing.sellerId,
          'sellerName': listing.sellerName,
          'brand': listing.brand,
          'model': listing.model,
          if (listing.variant.isNotEmpty) 'variant': listing.variant,
          'price': listing.price,
          'condition': listing.condition,
          if (tradeInDevice != null) ...{
            'exchangeDevice': tradeInDevice,
            'exchangeEstimateMin': tradeInMin,
            'exchangeEstimateMax': tradeInMax,
            if (tradeInRequestId != null) 'exchangeRequestId': tradeInRequestId,
          },
        },
      );

      if (!mounted) return;
      Navigator.pop(context); // close the detail sheet
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ServiceRequestTrackingScreen(
            requestId: requestId,
            requestType: 'electronics_service',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not send enquiry: $e'),
          backgroundColor: kMobRed,
        ),
      );
    } finally {
      _enquiring = false;
    }
  }
}

// ================================================================
// Grid card
// ================================================================
class _MobileCard extends StatelessWidget {
  final MobileListing listing;
  final VoidCallback onTap;
  final VoidCallback? onPlayVideo;
  final bool compared;
  final VoidCallback? onCompare;

  const _MobileCard({
    required this.listing,
    required this.onTap,
    this.onPlayVideo,
    this.compared = false,
    this.onCompare,
  });

  @override
  Widget build(BuildContext context) {
    final discount = listing.discountPercent;
    final hasVideo = youtubeVideoId(listing.youtubeUrl) != null;
    final emiPerMonth = listing.emiPerMonth;

    // PREMIUM SHOWCASE CARD (Aug 18 2026 — Founder's "Apple Store meets
    // CRED" brief). The photo sits on a near-white podium plate rather
    // than bleeding to the card edge, which is what makes a product
    // read as *displayed* instead of merely pasted in. All tokens come
    // from premium_theme.dart so this can't drift from Rewards.
    return PremiumCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // The podium plate.
                  Container(
                    decoration: BoxDecoration(
                      color: context.premium.card,
                      borderRadius: BorderRadius.circular(kRadiusMd),
                      border: Border.all(color: context.premium.hairline),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child:
                        MobileListingImage(listing: listing, cacheWidth: 300),
                  ),
                  if (discount != null)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: PremiumPill(
                        text: '$discount% OFF',
                        color: kPremiumGreen,
                      ),
                    ),
                  if (listing.isUsed && listing.conditionGrade != null)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: PremiumPill(
                        text: listing.conditionGrade!.toUpperCase(),
                        color: kMobBlue,
                        solid: false,
                      ),
                    ),
                  // Tapping the badge itself jumps STRAIGHT to the
                  // player, skipping the detail sheet — for a used
                  // phone the clip is the thing the buyer actually came
                  // to see. Tapping anywhere else still opens details.
                  if (hasVideo)
                    Positioned(
                      bottom: 8,
                      left: 8,
                      child: GestureDetector(
                        onTap: onPlayVideo,
                        child: const VideoGlowBadge(),
                      ),
                    ),
                  if (onCompare != null)
                    Positioned(
                      bottom: 8,
                      right: 8,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.58),
                        borderRadius: BorderRadius.circular(9),
                        child: InkWell(
                          onTap: onCompare,
                          borderRadius: BorderRadius.circular(9),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 5,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  compared
                                      ? Icons.check_circle_rounded
                                      : Icons.add_circle_outline_rounded,
                                  color: compared ? kMobGold : Colors.white,
                                  size: 14,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'Compare',
                                  style: premiumBody(context, size: 9)
                                      .copyWith(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  listing.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: premiumTitle(context, size: 13),
                ),
                const SizedBox(height: 7),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '\u20B9${listing.price.toInt()}',
                      style: premiumPrice(context, size: 16)
                          .copyWith(color: kMobPink),
                    ),
                    const SizedBox(width: 6),
                    if (listing.mrp != null && discount != null)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '\u20B9${listing.mrp!.toInt()}',
                            overflow: TextOverflow.ellipsis,
                            style: premiumBody(context, size: 10.5).copyWith(
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                // EMI line — sits directly under the price so the two
                // numbers are read together. Absent entirely on used
                // phones and on anything cheap enough that no financier
                // would write a plan (see MobileListing.isEmiEligible).
                if (emiPerMonth != null) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      const Icon(
                        Icons.credit_card_rounded,
                        color: kPremiumGreen,
                        size: 11,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'EMI from ₹$emiPerMonth/mo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: premiumBody(context, size: 10).copyWith(
                            color: kPremiumGreen,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.storefront_rounded,
                      color: context.premium.muted,
                      size: 11,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        listing.sellerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: premiumBody(context, size: 10),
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
  }
}

// ================================================================
class _MobileCompareSheet extends StatelessWidget {
  const _MobileCompareSheet({required this.items});

  final List<MobileListing> items;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
        decoration: BoxDecoration(
          color: context.premium.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Compare phones', style: premiumTitle(context, size: 20)),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children:
                      items.map((item) => _buildColumn(context, item)).toList(),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Prices and availability are from the selected local listings.',
                style: premiumBody(context, size: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildColumn(BuildContext context, MobileListing item) {
    return SizedBox(
      width: 138,
      child: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 112,
              width: 128,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: MobileListingImage(listing: item, cacheWidth: 260),
              ),
            ),
            const SizedBox(height: 8),
            Text(item.displayName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: premiumTitle(context, size: 12)),
            const SizedBox(height: 6),
            Text('₹${item.price.toInt()}',
                style:
                    premiumPrice(context, size: 15).copyWith(color: kMobPink)),
            const SizedBox(height: 4),
            Text(
              item.isUsed
                  ? 'Used • ${item.conditionGrade ?? 'Grade pending'}'
                  : 'New phone',
              maxLines: 2,
              style: premiumBody(context, size: 10),
            ),
            const SizedBox(height: 4),
            Text(
              item.emiPerMonth == null
                  ? 'No EMI shown'
                  : 'EMI ₹${item.emiPerMonth}/mo',
              style: premiumBody(context, size: 10),
            ),
            const SizedBox(height: 4),
            Text(
              item.warrantyMonths > 0
                  ? '${item.warrantyMonths} month warranty'
                  : 'Warranty not listed',
              style: premiumBody(context, size: 10),
            ),
            const SizedBox(height: 4),
            Text(item.sellerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: premiumBody(context, size: 10)),
          ],
        ),
      ),
    );
  }
}

// Image resolver — the shared-vs-own-photo decision in one place
// ================================================================
/// Resolves which image a listing should show, in this order:
///   1. the seller's own uploaded photo (always wins when present —
///      required for used phones, optional for new)
///   2. the shared catalog photo for that model (new phones; costs
///      nothing extra no matter how many sellers list the same model)
///   3. a local icon fallback (free)
class MobileListingImage extends StatefulWidget {
  final MobileListing listing;
  final int? cacheWidth;

  const MobileListingImage({
    required this.listing,
    super.key,
    this.cacheWidth,
  });

  @override
  State<MobileListingImage> createState() => _MobileListingImageState();
}

class _MobileListingImageState extends State<MobileListingImage> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final own = widget.listing.imageUrl;
    if (own != null && own.isNotEmpty) {
      return CachedCloudImage(
        own,
        cacheWidth: widget.cacheWidth,
        errorWidget: MobilePhotoFallback(brand: widget.listing.brand),
      );
    }

    final sharedImages =
        MobileCatalogService.instance.sharedImagesFor(widget.listing.modelKey);
    if (sharedImages.isNotEmpty) {
      return Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pageController,
            onPageChanged: (idx) => setState(() => _currentIndex = idx),
            itemCount: sharedImages.length,
            itemBuilder: (context, i) {
              return CachedCloudImage(
                sharedImages[i],
                fit: BoxFit.contain,
                cacheWidth: widget.cacheWidth,
                errorWidget: MobilePhotoFallback(brand: widget.listing.brand),
              );
            },
          ),
          if (sharedImages.length > 1)
            Positioned(
              bottom: 8,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  sharedImages.length,
                  (index) => Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    width: _currentIndex == index ? 6 : 4,
                    height: _currentIndex == index ? 6 : 4,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _currentIndex == index
                          ? kMobPink // kMobPink or similar
                          : Colors.grey.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return MobilePhotoFallback(brand: widget.listing.brand);
  }
}

// ================================================================
// Detail sheet
// ================================================================
class _ListingDetailSheet extends StatefulWidget {
  final MobileListing listing;

  /// Called with the customer's evaluated trade-in (null when they never
  /// ran the wizard) so the enquiry can carry the exchange intent.
  final void Function(ExchangeQuote?) onEnquire;

  const _ListingDetailSheet({required this.listing, required this.onEnquire});

  @override
  State<_ListingDetailSheet> createState() => _ListingDetailSheetState();
}

class _ListingDetailSheetState extends State<_ListingDetailSheet> {
  ExchangeQuote? _exchangeQuote;

  MobileListing get listing => widget.listing;

  Future<void> _shareListing() async {
    final offer = listing.discountPercent == null
        ? ''
        : ' (${listing.discountPercent}% off)';
    final condition = listing.isUsed
        ? 'Used • ${listing.conditionGrade ?? 'condition to be confirmed'}'
        : 'Brand new';
    await SharePlus.instance.share(
      ShareParams(
        text: '${listing.displayName} — ₹${listing.price.toInt()}$offer\n'
            '$condition from ${listing.sellerName}.\n'
            'Find it in the Allin1 Mobile Hub.',
        subject: 'Allin1 Mobile Hub: ${listing.displayName}',
      ),
    );
  }

  /// Same quote-mode wizard the Signature checkout uses, so a customer
  /// who evaluates their old phone here gets the same number and the
  /// shop still receives the trade-in intent on the enquiry.
  Future<void> _pickExchangePhone() async {
    final quote = await showSellYourPhoneSheet(
      context,
      initialExchange: true,
      returnQuote: true,
    );
    if (quote == null || !mounted) return;
    if (quote.minValue <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'We could not price that model automatically — '
            'the shop will quote it after inspection.',
          ),
        ),
      );
      return;
    }
    setState(() => _exchangeQuote = quote);
  }

  Widget _buildExchangeTile() {
    final q = _exchangeQuote;
    final applied = q != null && q.minValue > 0;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _pickExchangePhone,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: applied
              ? kMobGreen.withValues(alpha: 0.12)
              : kMobGold.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: applied
                ? kMobGreen.withValues(alpha: 0.5)
                : kMobGold.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          children: [
            Icon(
              applied ? Icons.check_circle_rounded : Icons.swap_horiz_rounded,
              color: applied ? kMobGreen : kMobGold,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    applied
                        ? 'Exchange added — up to ${formatRupees(q.maxValue)}'
                        : 'Exchange your old phone',
                    style: GoogleFonts.outfit(
                      color: kMobText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    applied
                        ? '${q.deviceLabel} • the shop confirms the final value'
                        : 'Get an instant value and tell the shop you are trading in',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      color: kMobMuted,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            if (applied)
              GestureDetector(
                onTap: () => setState(() => _exchangeQuote = null),
                child:
                    const Icon(Icons.close_rounded, color: kMobMuted, size: 16),
              )
            else
              const Icon(Icons.chevron_right_rounded, color: kMobMuted),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final discount = listing.discountPercent;
    final videoId = youtubeVideoId(listing.youtubeUrl);
    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: kMobBg,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: EdgeInsets.zero,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: kMobBorder,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 220,
                      child: MobileListingImage(
                        listing: listing,
                        cacheWidth: 700,
                      ),
                    ),
                    // Video sits directly under the photo: for a used
                    // phone it is the strongest proof of condition a
                    // buyer can get, so it should not be buried below
                    // the spec rows. Player is lazy — see
                    // ListingVideoPlayer: nothing heavier than a
                    // thumbnail loads until the customer taps play.
                    if (videoId != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                        child: ListingVideoPlayer(videoId: videoId),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  listing.displayName,
                                  style: GoogleFonts.outfit(
                                    color: kMobText,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Share phone',
                                visualDensity: VisualDensity.compact,
                                onPressed: _shareListing,
                                icon: const Icon(Icons.share_rounded,
                                    color: kMobPink),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '₹${listing.price.toInt()}',
                                style: GoogleFonts.outfit(
                                  color: kMobPink,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (listing.mrp != null && discount != null) ...[
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    '₹${listing.mrp!.toInt()}',
                                    style: GoogleFonts.outfit(
                                      color: kMobMuted,
                                      fontSize: 13,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    '$discount% off',
                                    style: GoogleFonts.outfit(
                                      color: kMobGreen,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 16),
                          _row(
                            Icons.storefront_rounded,
                            'Shop',
                            listing.sellerName,
                          ),
                          if (listing.variant.isNotEmpty)
                            _row(
                              Icons.memory_rounded,
                              'Variant',
                              listing.variant,
                            ),
                          if (listing.color.isNotEmpty)
                            _row(
                              Icons.palette_outlined,
                              'Colour',
                              listing.color,
                            ),
                          _row(
                            listing.isUsed
                                ? Icons.verified_outlined
                                : Icons.new_releases_outlined,
                            'Condition',
                            listing.isUsed
                                ? (listing.conditionGrade ?? 'Used')
                                : 'Brand New (Sealed)',
                          ),
                          if (listing.warrantyMonths > 0)
                            _row(
                              Icons.shield_outlined,
                              'Warranty',
                              '${listing.warrantyMonths} months',
                            ),
                          if (listing.notes != null &&
                              listing.notes!.trim().isNotEmpty)
                            _row(
                              Icons.notes_rounded,
                              'Details',
                              listing.notes!.trim(),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildExchangeTile(),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: kMobPinkGradient,
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: kMobBrandShadow,
                          ),
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () => widget.onEnquire(_exchangeQuote),
                            icon: const Icon(
                              Icons.shopping_bag_outlined,
                              color: Colors.white,
                              size: 20,
                            ),
                            label: Text(
                              'Enquire / Book this phone',
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: kMobPink, size: 17),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.outfit(color: kMobMuted, fontSize: 10.5),
                ),
                Text(
                  value,
                  style: GoogleFonts.outfit(
                    color: kMobText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
