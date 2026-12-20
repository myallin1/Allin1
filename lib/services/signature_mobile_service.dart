// ================================================================
// signature_mobile_service.dart — NJ Tech Signature Mobiles E-Commerce Engine
// ================================================================
// Powers catalog browsing, inventory search, instant order placement,
// delivery tracking, and post-delivery customer feedback.
// ================================================================

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/signature_mobile_models.dart';
import '../config/city_config.dart';
import 'city_service.dart';
import 'hive_cache.dart';
import 'service_request_service.dart';
import 'firestore_usage_tracking.dart';

class SignatureOrderDispatchException implements Exception {
  const SignatureOrderDispatchException(this.order);
  final SignatureOrder order;

  @override
  String toString() =>
      'Order ${order.orderId} was saved, but delivery dispatch needs attention.';
}

class SignatureMobileService {
  SignatureMobileService._({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _useCatalogCache = firestore == null;

  @visibleForTesting
  SignatureMobileService.forTesting(FirebaseFirestore firestore)
      : _firestore = firestore,
        _useCatalogCache = false;

  static final SignatureMobileService instance = SignatureMobileService._();

  final FirebaseFirestore _firestore;
  final bool _useCatalogCache;

  static const String productCollection = 'signature_mobile_products';
  static const String orderCollection = 'signature_orders';
  static const String offerCollection = 'signature_offers';
  static const Map<SignatureCategory, List<String>> _categoryAliases = {
    SignatureCategory.accessory: ['accessory', 'accessories'],
    SignatureCategory.sparePart: ['spare_part', 'spare', 'sparepart'],
  };
  static const String promoCollection = 'signature_promo_codes';

  CollectionReference<Map<String, dynamic>> get _productsRef =>
      _firestore.collection(productCollection);

  CollectionReference<Map<String, dynamic>> get _ordersRef =>
      _firestore.collection(orderCollection);

  CollectionReference<Map<String, dynamic>> get _offersRef =>
      _firestore.collection(offerCollection);

  CollectionReference<Map<String, dynamic>> get _promosRef =>
      _firestore.collection(promoCollection);

  String reserveOrderId() => 'SIG_${_ordersRef.doc().id}';

  /// Curated default catalog for instant offline/zero-wait browsing
  static final List<SignatureProduct> kCuratedSignatureCatalog = [
    // ── NEW MOBILES ───────────────────────────────────────────────
    const SignatureProduct(
      id: 'sig_new_ip15_128',
      name: 'Apple iPhone 15',
      brand: 'Apple',
      category: SignatureCategory.newMobile,
      price: 64999,
      mrp: 69900,
      condition: 'Brand New (Sealed)',
      storage: '128GB',
      ram: '6GB',
      color: 'Black / Blue / Pink',
      warrantyText: '1 Year Apple Official Warranty',
      imageUrl: 'https://fdn2.gsmarena.com/vv/pics/apple/apple-iphone-15-1.jpg',
      galleryImages: [
        'https://fdn.gsmarena.com/imgroot/news/23/09/apple-iphone-15-pro-max-review/-1200w5/gsmarena_002.jpg',
        'https://fdn.gsmarena.com/imgroot/news/23/09/apple-iphone-15-pro-max-review/-1200w5/gsmarena_003.jpg'
      ],
      highlights: [
        'Dynamic Island',
        '48MP Main Camera',
        'USB-C Charging',
        'A16 Bionic'
      ],
      rating: 4.9,
      reviewCount: 42,
    ),
    const SignatureProduct(
      id: 'sig_new_s24_256',
      name: 'Samsung Galaxy S24 5G',
      brand: 'Samsung',
      category: SignatureCategory.newMobile,
      price: 74999,
      mrp: 79999,
      condition: 'Brand New (Sealed)',
      storage: '256GB',
      ram: '8GB',
      color: 'Onyx Black / Cobalt Violet',
      warrantyText: '1 Year Samsung India Warranty',
      imageUrl:
          'https://fdn2.gsmarena.com/vv/pics/samsung/samsung-galaxy-s24-5g-sm-s921-1.jpg',
      galleryImages: [
        'https://fdn.gsmarena.com/imgroot/news/24/01/samsung-galaxy-s24-official/-476x476w5/gsmarena_002.jpg'
      ],
      highlights: [
        'Galaxy AI Features',
        '120Hz Dynamic AMOLED',
        '50MP Triple Camera'
      ],
      rating: 4.8,
      reviewCount: 28,
    ),
    const SignatureProduct(
      id: 'sig_new_op12r_256',
      name: 'OnePlus 12R 5G',
      brand: 'OnePlus',
      category: SignatureCategory.newMobile,
      price: 39999,
      mrp: 42999,
      condition: 'Brand New (Sealed)',
      storage: '256GB',
      ram: '16GB',
      color: 'Cool Blue / Iron Gray',
      warrantyText: '1 Year OnePlus Official Warranty',
      imageUrl: 'https://fdn2.gsmarena.com/vv/pics/oneplus/oneplus-12r-1.jpg',
      highlights: [
        'Snapdragon 8 Gen 2',
        '100W SUPERVOOC Charge',
        '5500mAh Battery'
      ],
      rating: 4.8,
      reviewCount: 35,
    ),
    const SignatureProduct(
      id: 'sig_new_redmi_note13pro',
      name: 'Redmi Note 13 Pro+ 5G',
      brand: 'Xiaomi',
      category: SignatureCategory.newMobile,
      price: 29999,
      mrp: 33999,
      condition: 'Brand New (Sealed)',
      storage: '256GB',
      ram: '8GB',
      color: 'Fusion Purple / Fusion Black',
      warrantyText: '1 Year Xiaomi India Warranty',
      imageUrl:
          'https://fdn2.gsmarena.com/vv/pics/xiaomi/xiaomi-redmi-note-13-pro-plus-1.jpg',
      highlights: [
        '200MP OIS Camera',
        '120W HyperCharge',
        'IP68 Water Resistance'
      ],
      rating: 4.7,
      reviewCount: 19,
    ),

    // ── USED / CERTIFIED PRE-OWNED MOBILES ─────────────────────────
    const SignatureProduct(
      id: 'sig_used_ip13_128_mint',
      name: 'iPhone 13 (Certified Pre-Owned)',
      brand: 'Apple',
      category: SignatureCategory.usedMobile,
      price: 34999,
      mrp: 59900,
      condition: 'Grade A+ (Like New)',
      batteryHealth: 91,
      storage: '128GB',
      ram: '4GB',
      color: 'Midnight Blue / Starlight',
      warrantyText: '6 Months NJ Tech Comprehensive Warranty',
      imageUrl: 'https://fdn2.gsmarena.com/vv/pics/apple/apple-iphone-13-1.jpg',
      highlights: [
        '32-Point Quality Inspected',
        'Original Battery & Display',
        'Allin1 Verified'
      ],
      rating: 4.9,
      reviewCount: 42,
    ),
    const SignatureProduct(
      id: 'sig_used_ip14pro_128',
      name: 'iPhone 14 Pro (Certified Pre-Owned)',
      brand: 'Apple',
      category: SignatureCategory.usedMobile,
      price: 64999,
      mrp: 119900,
      condition: 'Super Mint (Flawless)',
      batteryHealth: 88,
      storage: '128GB',
      ram: '6GB',
      color: 'Deep Purple',
      warrantyText: '6 Months NJ Tech Comprehensive Warranty',
      imageUrl:
          'https://res.cloudinary.com/qx5zvm4w/image/upload/v1724000000/mobiles/iphone14pro_used.jpg',
      highlights: [
        '120Hz ProMotion',
        'Dynamic Island',
        'Original Display & Face ID'
      ],
      rating: 5,
      reviewCount: 31,
    ),
    const SignatureProduct(
      id: 'sig_used_s23ultra_256',
      name: 'Samsung Galaxy S23 Ultra 5G (Certified)',
      brand: 'Samsung',
      category: SignatureCategory.usedMobile,
      price: 58999,
      mrp: 124999,
      condition: 'Grade A+ (Like New)',
      batteryHealth: 94,
      storage: '256GB',
      ram: '12GB',
      color: 'Phantom Black',
      warrantyText: '6 Months NJ Tech Comprehensive Warranty',
      imageUrl:
          'https://res.cloudinary.com/qx5zvm4w/image/upload/v1724000000/mobiles/s23ultra_used.jpg',
      highlights: [
        '200MP 100X Space Zoom',
        'S-Pen Included',
        'Tested & Verified'
      ],
      rating: 4.9,
      reviewCount: 22,
    ),
    const SignatureProduct(
      id: 'sig_used_op11_128',
      name: 'OnePlus 11 5G (Certified)',
      brand: 'OnePlus',
      category: SignatureCategory.usedMobile,
      price: 28999,
      mrp: 56999,
      condition: 'Grade A (Excellent)',
      batteryHealth: 92,
      storage: '128GB',
      ram: '8GB',
      color: 'Titan Black',
      warrantyText: '6 Months NJ Tech Warranty',
      imageUrl:
          'https://res.cloudinary.com/qx5zvm4w/image/upload/v1724000000/mobiles/oneplus11_used.jpg',
      highlights: [
        'Hasselblad Camera',
        '100W Charging',
        'Original Charger Included'
      ],
      rating: 4.7,
      reviewCount: 18,
    ),

    // ── ACCESSORIES & SPARES ───────────────────────────────────────
    const SignatureProduct(
      id: 'sig_acc_apple_20w_adapter',
      name: 'Apple 20W USB-C Power Adapter (Original)',
      brand: 'Apple',
      category: SignatureCategory.accessory,
      price: 1699,
      mrp: 1900,
      warrantyText: '6 Months Replacement Warranty',
      imageUrl:
          'https://res.cloudinary.com/qx5zvm4w/image/upload/v1724000000/mobiles/apple_20w_charger.jpg',
      highlights: [
        'Fast Charging 0-50% in 30 mins',
        'Original Apple Certified'
      ],
      rating: 4.9,
      reviewCount: 88,
    ),
    const SignatureProduct(
      id: 'sig_acc_typec_65w_cable',
      name: 'NJ Tech 65W Braided Fast Charge Cable (Type-C to Type-C)',
      brand: 'NJ Tech Signature',
      category: SignatureCategory.accessory,
      price: 349,
      mrp: 699,
      warrantyText: '1 Year Full Replacement Warranty',
      imageUrl:
          'https://res.cloudinary.com/qx5zvm4w/image/upload/v1724000000/mobiles/typec_braided_cable.jpg',
      highlights: [
        'Heavy Duty Nylon Braided',
        'PD 65W Fast Charging',
        'Gold Plated Connectors'
      ],
      rating: 4.9,
      reviewCount: 140,
    ),
    const SignatureProduct(
      id: 'sig_spare_ip13_oled_screen',
      name: 'iPhone 13 OEM OLED Display Replacement Panel',
      brand: 'Apple',
      category: SignatureCategory.sparePart,
      price: 5499,
      mrp: 9999,
      condition: 'OEM Tested Grade AAA',
      warrantyText: '3 Months Touch & Display Warranty',
      imageUrl:
          'https://res.cloudinary.com/qx5zvm4w/image/upload/v1724000000/mobiles/iphone13_screen_spare.jpg',
      highlights: [
        'TrueTone Support',
        'Original Color Saturation',
        'Free Installation at NJ Tech'
      ],
      rating: 4.8,
      reviewCount: 45,
    ),
    const SignatureProduct(
      id: 'sig_acc_9d_tempered_glass',
      name: 'Edge-to-Edge 9D Privacy Tempered Glass (All Models)',
      brand: 'NJ Tech Signature',
      category: SignatureCategory.accessory,
      price: 199,
      mrp: 499,
      warrantyText: 'Scratch & Shatter Proof',
      imageUrl:
          'https://res.cloudinary.com/qx5zvm4w/image/upload/v1724000000/mobiles/privacy_tempered_glass.jpg',
      highlights: [
        'Anti-Spy Privacy Filter',
        '9H Surface Hardness',
        'Oleophobic Coating'
      ],
      rating: 4.9,
      reviewCount: 210,
    ),
  ];

  /// Retrieves signature products with filtering
  Future<List<SignatureProduct>> getProducts({
    SignatureCategory? category,
    String? brand,
    String? query,
    bool forceRefresh = false,
  }) async {
    final cacheKey = 'mobile_catalog_${category?.name ?? 'all'}';
    try {
      final aliases = category == null ? null : _categoryAliases[category];
      if (_useCatalogCache && !forceRefresh && brand == null && query == null) {
        final cached = await HiveCache.get<List<dynamic>>(cacheKey);
        if (cached != null) {
          return cached
              .whereType<Map<dynamic, dynamic>>()
              .map((raw) => SignatureProduct.fromMap(
                    raw['id']?.toString() ?? '',
                    Map<String, dynamic>.from(
                        raw['data'] as Map<dynamic, dynamic>),
                  ))
              .toList();
        }
      }
      Query<Map<String, dynamic>> productsQuery = _productsRef;
      if (aliases != null) {
        productsQuery = productsQuery.where('category', whereIn: aliases);
      }
      final snap = await productsQuery.limit(50).trackedGet(
            screen: 'signature_catalog',
            action: 'products',
          );
      List<SignatureProduct> products = [];

      if (snap.docs.isNotEmpty) {
        products = snap.docs
            .map((doc) => SignatureProduct.fromMap(doc.id, doc.data()))
            .toList();
      } else if (aliases != null) {
        // Preserve the starter catalog only when the remote collection is
        // genuinely empty; an empty category in a populated catalog stays
        // empty instead of showing unrelated demo stock.
        final anyProduct = await _productsRef.limit(1).trackedGet(
              screen: 'signature_catalog',
              action: 'catalog_exists',
            );
        products =
            anyProduct.docs.isEmpty ? List.from(kCuratedSignatureCatalog) : [];
      } else {
        // Return rich initial catalog if remote collection is empty
        products = List.from(kCuratedSignatureCatalog);
      }

      if (category != null) {
        products = products.where((p) => p.category == category).toList();
      }
      if (brand != null && brand.isNotEmpty && brand != 'All') {
        products = products
            .where((p) => p.brand.toLowerCase() == brand.toLowerCase())
            .toList();
      }
      if (query != null && query.trim().isNotEmpty) {
        final q = query.trim().toLowerCase();
        products = products
            .where((p) =>
                p.name.toLowerCase().contains(q) ||
                p.brand.toLowerCase().contains(q) ||
                (p.storage?.toLowerCase().contains(q) ?? false))
            .toList();
      }

      // Cache only the unfiltered catalogue result. Search and brand filters
      // stay in memory so one shared snapshot can serve all local filters.
      if (_useCatalogCache && brand == null && query == null) {
        await HiveCache.put(
          cacheKey,
          products.map((p) => {'id': p.id, 'data': p.toMap()}).toList(),
          ttl: const Duration(minutes: 30),
        );
      }

      return products;
    } catch (e) {
      debugPrint('[SignatureMobileService] getProducts error: $e');
      var products = List<SignatureProduct>.from(kCuratedSignatureCatalog);
      if (category != null) {
        products = products.where((p) => p.category == category).toList();
      }
      if (brand != null && brand.isNotEmpty && brand != 'All') {
        products = products
            .where((p) => p.brand.toLowerCase() == brand.toLowerCase())
            .toList();
      }
      if (query != null && query.trim().isNotEmpty) {
        final q = query.trim().toLowerCase();
        products = products
            .where((p) =>
                p.name.toLowerCase().contains(q) ||
                p.brand.toLowerCase().contains(q) ||
                (p.storage?.toLowerCase().contains(q) ?? false))
            .toList();
      }
      if (_useCatalogCache && brand == null && query == null) {
        await HiveCache.put(
          cacheKey,
          products.map((p) => {'id': p.id, 'data': p.toMap()}).toList(),
          ttl: const Duration(minutes: 30),
        );
      }
      return products;
    }
  }

  /// Places a Signature Mobile / Accessories Order
  Future<SignatureOrder> placeOrder({
    required String customerId,
    required String customerName,
    required String customerPhone,
    required List<SignatureOrderItem> items,
    required double deliveryFee,
    required SignatureDeliveryMode deliveryMode,
    String? deliveryAddress,
    required String paymentMethod,
    String paymentStatus = 'pending',
    String? promoCode,
    double discount = 0.0,
    double exchangeCredit = 0.0,
    String? exchangeDevice,
    int? exchangeEstimateMax,
    String? exchangeRequestId,
    String? exchangeVerificationStatus,
    String? clientOrderId,
    bool checkExistingOrder = false,
    String? city,
  }) async {
    if (items.isEmpty || items.any((item) => item.quantity <= 0)) {
      throw StateError('Choose at least one product with a valid quantity.');
    }
    final now = DateTime.now();
    final orderCity =
        citySlugFromName(city) ?? await CityService.getCurrentCity();
    final orderId = clientOrderId ?? reserveOrderId();
    final orderRef = _ordersRef.doc(orderId);
    if (clientOrderId != null && checkExistingOrder) {
      try {
        final existing = await orderRef.trackedGet(
          screen: 'signature_checkout',
          action: 'existing_order',
        );
        if (existing.exists) {
          final order = SignatureOrder.fromFirestore(existing);
          if (order.customerId != customerId) {
            throw StateError('This order belongs to another customer.');
          }
          return order;
        }
      } on FirebaseException catch (e) {
        // Rules cannot authorize reading a missing owner-only order doc.
        // The subsequent create still has to pass the normal write rules.
        if (e.code != 'permission-denied') rethrow;
      }
    }
    // Re-read inventory before accepting the checkout. This checks the
    // seller's latest values but cannot reserve stock under customer rules.
    final selectedProducts = <SignatureProduct>[];
    for (final item in items) {
      final snap = await _productsRef.doc(item.productId).trackedGet(
            screen: 'signature_checkout',
            action: 'inventory_recheck',
          );
      SignatureProduct? product;
      if (snap.exists) {
        product = SignatureProduct.fromMap(snap.id, snap.data()!);
      } else {
        for (final curated in kCuratedSignatureCatalog) {
          if (curated.id == item.productId) product = curated;
        }
      }
      if (product == null ||
          !product.inStock ||
          product.stockCount < item.quantity) {
        throw StateError(
            '${item.productName} is no longer available in that quantity.');
      }
      if (product.price != item.price) {
        throw StateError(
            '${item.productName} price changed. Reopen checkout to review it.');
      }
      selectedProducts.add(product);
    }
    final subtotal = items.fold<double>(0, (sum, it) => sum + it.total);
    var safeDiscount = 0.0;
    if (promoCode != null && promoCode.trim().isNotEmpty) {
      final promo = await lookupPromo(promoCode);
      if (promo == null ||
          selectedProducts.any((product) =>
              promo.rejectReason(subtotal, product: product) != null)) {
        throw StateError('Promo code is no longer valid. Review your total.');
      }
      safeDiscount = promo.discountFor(subtotal);
      if ((safeDiscount - discount).abs() > 0.01) {
        throw StateError('Promo amount changed. Review your total.');
      }
    }
    final effectiveDelivery =
        deliveryMode == SignatureDeliveryMode.doorstep ? deliveryFee : 0.0;
    // Clamped the same way as the promo: a trade-in can reduce the whole
    // bill — delivery included — but never make it negative. The client
    // caps it with the identical formula, so the total the customer saw is
    // the total the shop collects.
    final safeExchange = exchangeCredit
        .clamp(0.0, subtotal - safeDiscount + effectiveDelivery)
        .toDouble();
    final totalAmount =
        subtotal - safeDiscount - safeExchange + effectiveDelivery;

    final serviceRequestId = deliveryMode == SignatureDeliveryMode.doorstep
        ? ServiceRequestService().reserveRequestId()
        : null;
    final order = SignatureOrder(
      orderId: orderId,
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      items: items,
      subtotal: subtotal,
      deliveryFee: deliveryFee,
      totalAmount: totalAmount,
      deliveryMode: deliveryMode,
      deliveryAddress: deliveryAddress ?? '',
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus,
      serviceRequestId: serviceRequestId,
      createdAt: now,
      updatedAt: now,
      promoCode: safeDiscount > 0 ? promoCode : null,
      discount: safeDiscount,
      exchangeDevice: exchangeDevice,
      exchangeCredit: safeExchange,
      exchangeEstimateMax: exchangeEstimateMax,
      exchangeRequestId: exchangeRequestId,
      exchangeVerificationStatus: exchangeVerificationStatus,
      city: orderCity,
    );

    if (deliveryMode == SignatureDeliveryMode.doorstep) {
      var committed = false;
      try {
        final itemsSummary =
            items.map((i) => '${i.quantity}x ${i.productName}').join(', ');
        await ServiceRequestService().createServiceRequest(
          preGeneratedRequestId: serviceRequestId,
          persistWithRequest: (requestRef, requestData) async {
            final batch = _firestore.batch();
            batch.set(orderRef, order.toMap());
            batch.set(requestRef, requestData);
            await batch.commit();
            committed = true;
          },
          requestType: 'signature_mobile_delivery',
          customerId: customerId,
          customerName: customerName,
          customerPhone: customerPhone,
          details: {
            'orderId': orderId,
            'itemsSummary': itemsSummary,
            'totalAmount': totalAmount,
            'deliveryAddress': deliveryAddress ?? 'Customer Address',
            'shopAddress':
                'NJ Tech Mobile Service Center, ${cityLabelFor(orderCity)}',
            'city': orderCity,
            'deliveryMode': deliveryMode.name,
            'paymentMethod': paymentMethod,
            'paymentStatus': paymentStatus,
            if (promoCode != null) 'promoCode': promoCode,
            if (safeDiscount > 0) 'discount': safeDiscount,
            // Carried onto the delivery request so the hero (and the
            // shop) knows a trade-in is part of this order before
            // collecting payment.
            if (exchangeDevice != null) 'exchangeDevice': exchangeDevice,
            if (safeExchange > 0) 'exchangeCredit': safeExchange,
            if (exchangeEstimateMax != null)
              'exchangeEstimateMax': exchangeEstimateMax,
            if (exchangeRequestId != null)
              'exchangeRequestId': exchangeRequestId,
            if (exchangeVerificationStatus != null)
              'exchangeVerificationStatus': exchangeVerificationStatus,
          },
        );
      } catch (e) {
        debugPrint('[SignatureMobileService] createServiceRequest error: $e');
        if (committed) throw SignatureOrderDispatchException(order);
        rethrow;
      }
    } else {
      await orderRef.set(order.toMap());
    }
    return order;
  }

  /// Submits post-delivery customer feedback and 5-star rating
  Future<void> submitFeedback({
    required String orderId,
    required int rating,
    String? feedback,
    List<String> tags = const [],
  }) async {
    await _ordersRef.doc(orderId).update({
      'rating': rating,
      if (feedback != null) 'feedback': feedback,
      'feedbackTags': tags,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Stream of customer's Signature Mobile orders
  Stream<List<SignatureOrder>> streamOrdersForCustomer(String customerId) {
    return _ordersRef
        .where('customerId', isEqualTo: customerId)
        .orderBy('createdAt', descending: true)
        .trackedSnapshots(screen: 'signature_orders', action: 'customer_orders')
        .map(
          (snap) => snap.docs.map(SignatureOrder.fromFirestore).toList(),
        );
  }

  /// Stream single order for tracking
  Stream<SignatureOrder?> streamOrder(String orderId) {
    return _ordersRef
        .doc(orderId)
        .trackedSnapshots(
          screen: 'signature_order_tracking',
          action: 'order',
        )
        .map((doc) {
      if (!doc.exists) return null;
      return SignatureOrder.fromFirestore(doc);
    });
  }

  // ── Offers & promo codes (customer) ───────────────────────────────

  /// Active store banners. Equality-only query — no composite index.
  Future<List<SignatureOffer>> getActiveOffers() async {
    try {
      if (_useCatalogCache) {
        final cached =
            await HiveCache.get<List<dynamic>>('mobile_active_offers');
        if (cached != null) {
          return cached
              .whereType<Map<dynamic, dynamic>>()
              .map((raw) => SignatureOffer.fromMap(
                    raw['id']?.toString() ?? '',
                    Map<String, dynamic>.from(
                        raw['data'] as Map<dynamic, dynamic>),
                  ))
              .toList();
        }
      }
      final snap = await _offersRef
          .where('active', isEqualTo: true)
          .trackedGet(screen: 'signature_offers', action: 'active_offers');
      final offers = snap.docs
          .map((d) => SignatureOffer.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      if (_useCatalogCache) {
        await HiveCache.put(
          'mobile_active_offers',
          offers.map((o) => {'id': o.id, 'data': o.toMap()}).toList(),
          ttl: const Duration(minutes: 30),
        );
      }
      return offers;
    } catch (e) {
      debugPrint('[SignatureMobileService] getActiveOffers error: $e');
      return const [];
    }
  }

  /// Looks up one code by id. Returns null if it does not exist.
  Future<SignaturePromoCode?> lookupPromo(String code) async {
    final c = code.trim().toUpperCase();
    if (c.isEmpty) return null;
    final doc = await _promosRef.doc(c).trackedGet(
          screen: 'signature_checkout',
          action: 'promo_lookup',
        );
    if (!doc.exists) return null;
    return SignaturePromoCode.fromMap(doc.id, doc.data() ?? const {});
  }

  // ── Admin ─────────────────────────────────────────────────────────

  Stream<List<SignatureProduct>> watchAllProducts() => _productsRef
      .trackedSnapshots(screen: 'signature_admin', action: 'products')
      .map((s) =>
          s.docs.map((d) => SignatureProduct.fromMap(d.id, d.data())).toList()
            ..sort((a, b) => a.name.compareTo(b.name)));

  Future<void> saveProduct(String? id, Map<String, dynamic> data) async {
    final payload = {...data, 'updatedAt': FieldValue.serverTimestamp()};
    if (id == null) {
      await _productsRef
          .add({...payload, 'createdAt': FieldValue.serverTimestamp()});
    } else {
      await _productsRef.doc(id).set(payload, SetOptions(merge: true));
    }
  }

  Future<void> deleteProduct(String id) => _productsRef.doc(id).delete();

  /// Copies the built-in starter catalog into Firestore so admin can edit
  /// it. Needed because the store falls back to the starter catalog only
  /// while the collection is EMPTY — the first admin-added product would
  /// otherwise make every starter item vanish at once.
  Future<int> importStarterCatalog() async {
    final batch = _firestore.batch();
    for (final p in kCuratedSignatureCatalog) {
      batch.set(
          _productsRef.doc(p.id),
          {
            ...p.toMap(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true));
    }
    await batch.commit();
    return kCuratedSignatureCatalog.length;
  }

  Stream<List<SignatureOffer>> watchAllOffers() => _offersRef
      .trackedSnapshots(screen: 'signature_admin', action: 'offers')
      .map(
        (s) =>
            s.docs.map((d) => SignatureOffer.fromMap(d.id, d.data())).toList()
              ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
      );

  Future<void> saveOffer(String? id, SignatureOffer offer) async {
    final data = {...offer.toMap(), 'updatedAt': FieldValue.serverTimestamp()};
    if (id == null) {
      await _offersRef.add(data);
    } else {
      await _offersRef.doc(id).set(data);
    }
  }

  Future<void> deleteOffer(String id) => _offersRef.doc(id).delete();

  Stream<List<SignaturePromoCode>> watchAllPromos() => _promosRef
      .trackedSnapshots(screen: 'signature_admin', action: 'promos')
      .map(
        (s) => s.docs
            .map((d) => SignaturePromoCode.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => a.code.compareTo(b.code)),
      );

  Future<void> savePromo(SignaturePromoCode promo) =>
      _promosRef.doc(promo.code.toUpperCase()).set({
        ...promo.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> deletePromo(String code) => _promosRef.doc(code).delete();

  /// Admin: all orders, newest first (bounded — Spark plan read budget).
  Stream<List<SignatureOrder>> watchRecentOrders({int limit = 50}) => _ordersRef
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .trackedSnapshots(screen: 'signature_admin', action: 'recent_orders')
      .map((s) => s.docs.map(SignatureOrder.fromFirestore).toList());

  Future<void> updateOrderStatus(String orderId, SignatureOrderStatus status,
      {String? paymentStatus}) {
    return _ordersRef.doc(orderId).update({
      'status': status.name,
      if (paymentStatus != null) 'paymentStatus': paymentStatus,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteOrder(String orderId) => _ordersRef.doc(orderId).delete();
}
