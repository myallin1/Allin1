// ================================================================
// MobileListingService — Allin1 Mobile Hub (Aug 18 2026)
// ================================================================
// Firestore access for phones that sellers are actually selling.
//
// STORAGE SHAPE
//   sellers/{sellerId}/mobile_listings/{listingId}
//
// Chosen to mirror the proven sellers/{id}/menu_items pattern so the
// security rules are a copy of a rule block that's already live and
// battle-tested (read: any authed user, write: owning seller or admin),
// and so a seller's listings are automatically scoped to them with no
// extra ownership field to police.
//
// READ COST — the reason browse uses collectionGroup
//   A customer browsing "all new mobiles in Erode" needs listings
//   across EVERY seller. The naive version is: read all mobile sellers,
//   then one subcollection query per seller — an N+1 that grows with
//   every shop that joins. `collectionGroup('mobile_listings')` answers
//   it in ONE query regardless of seller count.
//
//   Verified safe before choosing it: `mobile_listings` appears nowhere
//   else in the codebase, so the collection-group name is unique and
//   can't accidentally sweep in unrelated documents — the exact risk
//   that made cloudinary_orphan_scanner.dart avoid collectionGroup for
//   the generic name 'items'.
//
// WRITE COST
//   Listings are written only when a seller adds/edits a phone — a
//   handful of writes per shop per week, not per customer view.
// ================================================================

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/mobile_models.dart';
import '../config/city_config.dart';
import './firestore_usage_tracking.dart';
import 'db_usage_tracker.dart';
import 'hive_cache.dart';
import 'city_service.dart';

class MobileListingService {
  MobileListingService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  /// Sub-collection name. Must stay unique app-wide — see the
  /// collectionGroup note in this file's header before renaming or
  /// reusing this string anywhere else.
  static const String kSubcollection = 'mobile_listings';

  /// Sub-collection name for shop promotional banners (`sellers/{id}/shop_offers`).
  static const String kOffersSubcollection = 'shop_offers';

  /// Hard cap per seller. Keeps one shop from flooding the browse grid
  /// (and keeps any single seller's read/write footprint bounded).
  static const int kMaxListingsPerSeller = 60;

  CollectionReference<Map<String, dynamic>> _refFor(String sellerId) =>
      _db.collection('sellers').doc(sellerId).collection(kSubcollection);

  CollectionReference<Map<String, dynamic>> _offersRefFor(String sellerId) =>
      _db.collection('sellers').doc(sellerId).collection(kOffersSubcollection);

  // ── Seller side ────────────────────────────────────────────────

  /// Live list of one seller's own listings, for their dashboard.
  /// Scoped to a single seller's subcollection, so this is cheap.
  Stream<List<MobileListing>> streamSellerListings(String sellerId) {
    return _refFor(sellerId).trackedSnapshots().map((snap) {
      DbUsageTracker.instance.recordRead(
          snap.docs.length, 'seller_mobile_dashboard', 'my_listings');
      final items = snap.docs
          .map((d) => MobileListing.fromJson(d.data(), docId: d.id))
          .toList();
      // Sorted client-side (no orderBy) so no composite index is
      // needed — same convention as streamCustomerRequests.
      items.sort((a, b) {
        final at = a.createdAt;
        final bt = b.createdAt;
        if (at == null && bt == null) return 0;
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
      return items;
    });
  }

  Future<int> countSellerListings(String sellerId) async {
    final result = await _refFor(sellerId).count().get();
    DbUsageTracker.instance.recordRead(1, 'seller_mobile_dashboard', 'count');
    return result.count ?? 0;
  }

  /// Creates a listing. Returns the new doc id.
  ///
  /// Throws [StateError] when the seller is at [kMaxListingsPerSeller]
  /// so the UI can show a clear message instead of silently growing.
  Future<String> addListing(MobileListing listing) async {
    final existing = await countSellerListings(listing.sellerId);
    if (existing >= kMaxListingsPerSeller) {
      throw StateError(
        'You have reached the maximum of $kMaxListingsPerSeller listings. '
        'Please remove one before adding another.',
      );
    }
    final doc = _refFor(listing.sellerId).doc();
    final sellerSnap =
        await _db.collection('sellers').doc(listing.sellerId).get();
    final sellerCity = citySlugFromName(sellerSnap.data()?['city'] as String?);
    await doc.set(<String, dynamic>{
      ...listing.toJson(),
      'city': sellerCity ?? citySlugFromName(listing.city) ?? kDefaultCity,
      'id': doc.id,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return doc.id;
  }

  /// Throws [StateError] when the listing was changed elsewhere since
  /// this editor session loaded it — see the FIX comment below.
  Future<void> updateListing(MobileListing listing) async {
    final docRef = _refFor(listing.sellerId).doc(listing.id);
    final expectedUpdatedAt = listing.updatedAt;

    // FIX (Sep 6 2026 audit — "lost update" race): this used to be a
    // blind full-document `.update()` with no precondition at all. A
    // seller editing the same listing from two sessions (phone +
    // tablet, or a full edit racing setInStock's targeted single-field
    // toggle elsewhere in this file) meant whichever save landed second
    // silently overwrote every field the first save had just committed
    // — price, description, images, all of it — with the stale values
    // this editor session started from.
    //
    // A transaction re-reads updatedAt at commit time: if the server's
    // updatedAt is newer than what this editor loaded, someone else
    // saved in between, and this write is refused rather than clobbering
    // it. seller_mobile_listing_editor.dart already has an `on
    // StateError` handler (for the listing-cap message) that shows the
    // exception's message as a toast, so this integrates with zero UI
    // changes needed there.
    await _db.runTransaction((tx) async {
      final snap = await tx.get(docRef);
      if (!snap.exists) {
        throw StateError(
          'This listing no longer exists — it may have been deleted.',
        );
      }
      if (expectedUpdatedAt != null) {
        final serverUpdatedAt =
            (snap.data()?['updatedAt'] as Timestamp?)?.toDate();
        if (serverUpdatedAt != null &&
            serverUpdatedAt.isAfter(expectedUpdatedAt)) {
          throw StateError(
            'This listing was changed elsewhere since you opened it. '
            'Please go back and reload before saving again.',
          );
        }
      }
      tx.update(docRef, <String, dynamic>{
        ...listing.toJson(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Stock toggle only — a single tiny field write, which is what a
  /// seller does most often ("sold out" / "back in stock").
  Future<void> setInStock(String sellerId, String listingId, bool inStock) {
    return _refFor(sellerId).doc(listingId).update(<String, dynamic>{
      'inStock': inStock,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteListing(String sellerId, String listingId) {
    return _refFor(sellerId).doc(listingId).delete();
  }

  // ── Customer side ──────────────────────────────────────────────

  /// Every seller's listings of one condition ('new' or 'used'), in a
  /// single query.
  ///
  /// Deliberately a one-shot `.get()` rather than `.snapshots()`:
  /// a phone catalog does not need to update live on a customer's
  /// screen, and a standing listener across every seller would re-read
  /// on any shop's edit, for every customer with the tab open. The UI
  /// pairs this with pull-to-refresh.
  ///
  /// Equality filter only (`condition`), no orderBy — no composite
  /// index required. Sorting happens client-side.
  Future<List<MobileListing>> fetchListings({
    required String condition,
    int limit = 120,
  }) async {
    final page = await fetchListingsPage(condition: condition, limit: limit);
    return page.items;
  }

  /// Default page size. Twenty is roughly two screens of the grid on a
  /// phone — enough that the customer never sees the loader on a normal
  /// scroll, small enough that opening the tab costs 20 reads, not 120.
  static const int kPageSize = 20;
  static const Duration kCustomerListingCacheTtl = Duration(minutes: 15);
  static const Duration kClosedSellerCacheTtl = Duration(minutes: 2);

  /// One page of listings plus the cursor needed to ask for the next.
  ///
  /// PAGINATION SHAPE (Aug 19 2026, CTO audit — "Data Scaling").
  /// The audit framed the old single fetch as a performance risk; the
  /// sharper problem was correctness. It capped at 120 documents with
  /// no way to reach document 121, so once Erode's shops list past that
  /// point, real stock would simply have been invisible — silently, with
  /// no empty state and no error.
  ///
  /// Deliberately cursor-based (startAfterDocument), not offset-based:
  /// Firestore bills an offset as if it read every skipped document, so
  /// offset paging gets more expensive the further a customer scrolls.
  /// A cursor costs the same on page 10 as on page 1.
  ///
  /// Still an equality filter with NO orderBy, so this needs no
  /// composite index — Firestore falls back to ordering by document
  /// name, which is stable and therefore a safe cursor. The trade-off:
  /// "newest first" can only be applied WITHIN a page (see the sort
  /// below), not across the whole result set. Accepted on purpose —
  /// true global newest-first would require an orderBy('createdAt')
  /// composite index on a collection group, and the audit's own
  /// zero-breakage principle says not to add index requirements to a
  /// live query without a deploy to match.
  Future<MobileListingsPage> fetchListingsPage({
    required String condition,
    int limit = kPageSize,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    // The first customer page is a catalogue snapshot, not a live order
    // state. Reusing it briefly avoids repeating the same collection-group
    // read when a customer switches tabs and comes back. Pagination never
    // uses the local copy because a cached page has no valid Firestore cursor.
    final currentCity =
        (await CityService.getCurrentCity()).trim().toLowerCase();
    final cacheKey = 'mobile_listings_${currentCity}_$condition';
    if (startAfter == null && limit == kPageSize) {
      final cached = await HiveCache.get<List<dynamic>>(cacheKey);
      if (cached != null) {
        final cachedItems = cached
            .whereType<Map>()
            .map((raw) => MobileListing.fromJson(
                  Map<String, dynamic>.from(raw),
                ))
            .where((listing) => listing.inStock && listing.city == currentCity)
            .toList();
        return MobileListingsPage(
          items: cachedItems,
          lastDoc: null,
          hasMore: false,
        );
      }
    }

    var query = _db
        .collectionGroup(kSubcollection)
        .where('condition', isEqualTo: condition);
    if (currentCity != 'erode') {
      query = query.where('city', isEqualTo: currentCity);
    }
    query = query.limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    final snap = await query.trackedGet(
      screen: 'mobile_hub',
      action: condition == MobileCondition.used ? 'browse_used' : 'browse_new',
    );

    final closedIds = await _fetchClosedMobileSellerIds();

    final items = snap.docs
        .map((d) => MobileListing.fromJson(d.data(), docId: d.id))
        .where((l) =>
            l.inStock &&
            l.city == currentCity &&
            !closedIds.contains(l.sellerId))
        .toList();

    // Newest first within this page. Note this runs AFTER the inStock
    // filter, so a page can legitimately return fewer items than
    // `limit` while more pages still exist — which is exactly why
    // hasMore below is derived from the RAW doc count, not items.length.
    items.sort((a, b) {
      final at = a.createdAt;
      final bt = b.createdAt;
      if (at == null && bt == null) return 0;
      if (at == null) return 1;
      if (bt == null) return -1;
      return bt.compareTo(at);
    });

    if (startAfter == null && limit == kPageSize) {
      await HiveCache.put(
        cacheKey,
        items.map((listing) => listing.toJson()).toList(growable: false),
        ttl: kCustomerListingCacheTtl,
      );
    }

    return MobileListingsPage(
      items: items,
      lastDoc: snap.docs.isEmpty ? null : snap.docs.last,
      // A short page means Firestore had nothing more to give. Using the
      // raw doc count (not the filtered list) prevents a page made
      // entirely of out-of-stock phones from being read as "the end".
      hasMore: snap.docs.length == limit,
    );
  }

  /// Single-equality query (index-free) returning IDs of mobile shops that
  /// are currently marked closed (`isOpen == false`). Fails open to empty set
  /// so a flaky lookup never hides the browse feed.
  Future<Set<String>> _fetchClosedMobileSellerIds() async {
    final currentCity = await CityService.getCurrentCity();
    final cacheKey = 'mobile_closed_seller_ids_$currentCity';
    final cached = await HiveCache.get<List<dynamic>>(cacheKey);
    if (cached != null) {
      return cached.whereType<String>().toSet();
    }
    try {
      Query<Map<String, dynamic>> query = _db
          .collection('sellers')
          .where('businessVertical', isEqualTo: 'mobile');
      // Erode retains the legacy unscoped read because older Erode seller
      // documents may not have a city field. Newer city partitions are
      // queried narrowly to avoid reading other cities' shops.
      if (currentCity != kDefaultCity) {
        query = query.where('city', isEqualTo: currentCity);
      }
      final snap = await query.trackedGet(
        screen: 'mobile_hub',
        action: 'closed_shops_filter',
      );
      final closedIds = snap.docs
          .where((d) => d.data()['isOpen'] == false)
          .map((d) => d.id)
          .toSet();
      await HiveCache.put(
        cacheKey,
        closedIds.toList(growable: false),
        ttl: kClosedSellerCacheTtl,
      );
      return closedIds;
    } catch (_) {
      return <String>{};
    }
  }

  // ── Shop Offers (Seller & Admin CRUD + Customer Mobile Hub) ─────

  /// Live stream of one seller's `shop_offers` subcollection, sorted newest
  /// first. Scoped to a single seller so reads stay small.
  Stream<List<ShopOffer>> streamSellerOffers(String sellerId) {
    return _offersRefFor(sellerId).trackedSnapshots().map((snap) {
      DbUsageTracker.instance.recordRead(
          snap.docs.length, 'seller_mobile_dashboard', 'shop_offers');
      final offers = snap.docs
          .map(
            (d) => ShopOffer.fromJson(
              d.data(),
              docId: d.id,
              fallbackSellerId: d.reference.parent.parent?.id ?? sellerId,
            ),
          )
          .toList()
        ..sort((a, b) {
          final at = a.createdAt;
          final bt = b.createdAt;
          if (at == null && bt == null) return 0;
          if (at == null) return 1;
          if (bt == null) return -1;
          return bt.compareTo(at);
        });
      return offers;
    });
  }

  /// Create or update a mobile shop promotional offer.
  Future<void> saveSellerOffer({
    required String sellerId,
    required String sellerName,
    required String title,
    required String description,
    required String imageUrl,
    required bool isActive,
    String? offerId,
    String? promoCode,
  }) async {
    final trimmedPromo = promoCode?.trim() ?? '';
    final sellerSnap = await _db.collection('sellers').doc(sellerId).get();
    final sellerCity = citySlugFromName(sellerSnap.data()?['city'] as String?);
    final payload = <String, dynamic>{
      'title': title.trim(),
      'description': description.trim(),
      'imageUrl': imageUrl.trim(),
      'promoCode': trimmedPromo.isEmpty ? null : trimmedPromo.toUpperCase(),
      'isActive': isActive,
      'sellerId': sellerId,
      'sellerName': sellerName.trim(),
      'city': sellerCity ?? kDefaultCity,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (offerId == null) {
      payload['createdAt'] = FieldValue.serverTimestamp();
      await _offersRefFor(sellerId).add(payload);
    } else {
      await _offersRefFor(sellerId)
          .doc(offerId)
          .set(payload, SetOptions(merge: true));
    }
  }

  Future<void> setOfferActive(
    String sellerId,
    String offerId, {
    required bool isActive,
  }) async {
    await _offersRefFor(sellerId).doc(offerId).update({
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteSellerOffer(String sellerId, String offerId) async {
    await _offersRefFor(sellerId).doc(offerId).delete();
  }

  /// Fetch active promotional offers posted by open mobile shops in the
  /// customer's selected city. Legacy offers without a city are Erode data.
  /// Intentionally uses `.collectionGroup('shop_offers')` with NO `.where()` or
  /// `.orderBy()` so it requires zero composite indexes on Spark plan; active
  /// status, closed-shop exclusion, and newest-first sort happen client-side.
  Future<List<ShopOffer>> fetchActiveShopOffers({int limit = 30}) async {
    final currentCity =
        (await CityService.getCurrentCity()).trim().toLowerCase();
    final cacheKey = 'mobile_shop_offers_$currentCity';
    if (limit == 30) {
      final cached = await HiveCache.get<List<dynamic>>(cacheKey);
      if (cached != null) {
        return cached
            .whereType<Map>()
            .map(
              (raw) => ShopOffer.fromJson(
                Map<String, dynamic>.from(raw),
                docId: raw['id']?.toString() ?? '',
              ),
            )
            .where((offer) => offer.isActive && offer.city == currentCity)
            .toList(growable: false);
      }
    }
    Query<Map<String, dynamic>> offersQuery =
        _db.collectionGroup(kOffersSubcollection);
    if (currentCity != 'erode') {
      offersQuery = offersQuery.where('city', isEqualTo: currentCity);
    }
    final snap = await offersQuery
        .limit(limit)
        .trackedGet(screen: 'mobile_hub', action: 'shop_offers');
    final closedIds = await _fetchClosedMobileSellerIds();
    final offers = snap.docs
        .map(
          (d) => ShopOffer.fromJson(
            d.data(),
            docId: d.id,
            fallbackSellerId: d.reference.parent.parent?.id ?? '',
          ),
        )
        .where((o) =>
            o.isActive &&
            o.city == currentCity &&
            !closedIds.contains(o.sellerId))
        .toList()
      ..sort((a, b) {
        final at = a.createdAt;
        final bt = b.createdAt;
        if (at == null && bt == null) return 0;
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
    if (limit == 30) {
      await HiveCache.put(
        cacheKey,
        offers
            .map(
              (offer) => <String, dynamic>{
                'id': offer.id,
                'sellerId': offer.sellerId,
                'sellerName': offer.sellerName,
                'title': offer.title,
                'description': offer.description,
                'imageUrl': offer.imageUrl,
                'promoCode': offer.promoCode,
                'isActive': offer.isActive,
                'city': offer.city,
              },
            )
            .toList(growable: false),
        ttl: kCustomerListingCacheTtl,
      );
    }
    return offers;
  }
}

/// Promotional banner posted by a mobile partner shop under
/// `sellers/{sellerId}/shop_offers/{id}` and surfaced in Customer Mobile Hub.
class ShopOffer {
  final String id;
  final String sellerId;
  final String sellerName;
  final String city;
  final String title;
  final String description;
  final String imageUrl;
  final String? promoCode;
  final bool isActive;
  final DateTime? createdAt;

  const ShopOffer({
    required this.id,
    required this.sellerId,
    required this.sellerName,
    this.city = 'erode',
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.isActive,
    this.promoCode,
    this.createdAt,
  });

  factory ShopOffer.fromJson(
    Map<String, dynamic> data, {
    required String docId,
    String fallbackSellerId = '',
  }) {
    final rawCreated = data['createdAt'];
    DateTime? createdAt;
    if (rawCreated is Timestamp) {
      createdAt = rawCreated.toDate();
    } else if (rawCreated is DateTime) {
      createdAt = rawCreated;
    }
    final rawPromo = data['promoCode']?.toString().trim();
    return ShopOffer(
      id: docId,
      sellerId: (data['sellerId']?.toString().trim().isNotEmpty ?? false)
          ? data['sellerId'].toString().trim()
          : fallbackSellerId,
      sellerName: (data['sellerName']?.toString().trim().isNotEmpty ?? false)
          ? data['sellerName'].toString().trim()
          : 'Partner Mobile Shop',
      city: citySlugFromName(data['city']?.toString()) ?? kDefaultCity,
      title: data['title']?.toString() ?? '',
      description: data['description']?.toString() ?? '',
      imageUrl: data['imageUrl']?.toString() ?? '',
      promoCode: (rawPromo != null && rawPromo.isNotEmpty) ? rawPromo : null,
      isActive: data['isActive'] != false,
      createdAt: createdAt,
    );
  }
}

/// A page of browse results plus everything needed to request the next.
class MobileListingsPage {
  final List<MobileListing> items;

  /// Cursor for the next call. Null when the page came back empty.
  final DocumentSnapshot<Map<String, dynamic>>? lastDoc;

  /// False once Firestore returns a short page — the caller should stop
  /// asking rather than firing an endless tail of empty reads.
  final bool hasMore;

  const MobileListingsPage({
    required this.items,
    required this.lastDoc,
    required this.hasMore,
  });
}
