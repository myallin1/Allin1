// ================================================================
// signature_mobile_models.dart — Models for NJ Tech Signature Mobiles
// ================================================================
// Supports:
// 1. New Mobile Sales (Sealed, Brand Warranty)
// 2. Used / Pre-Owned Certified Phones (Grade A+, Battery Health %, 6-Month Warranty)
// 3. Mobile Accessories & Spares (Fast Chargers, Displays, Glass, Cases, Batteries)
// 4. Order tracking & customer feedback review models
// ================================================================

import 'package:cloud_firestore/cloud_firestore.dart';

enum SignatureCategory {
  newMobile,
  usedMobile,
  accessory,
  sparePart,
}

enum SignatureDeliveryMode {
  doorstep,
  storePickup,
}

enum SignatureOrderStatus {
  placed,
  confirmed,
  dispatched,
  delivered,
  cancelled,
}

class SignatureProduct {
  final String id;
  final String name;
  final String brand;
  final SignatureCategory category;
  final double price;
  final double mrp;
  final String condition; // 'Brand New', 'Like New / Mint', 'Good', 'Fair'
  final int? batteryHealth; // e.g. 96 (%)
  final String? storage; // '128GB', '256GB'
  final String? ram; // '8GB', '12GB'
  final String? color;
  final String warrantyText;
  final String imageUrl;
  final List<String> galleryImages;
  final bool inStock;
  final int stockCount;
  final double rating;
  final int reviewCount;
  final List<String> highlights;
  final Map<String, dynamic> extraSpecs;

  /// Optional product video (YouTube or a direct mp4 link) set by admin.
  final String? videoUrl;

  const SignatureProduct({
    required this.id,
    required this.name,
    required this.brand,
    required this.category,
    required this.price,
    required this.mrp,
    this.condition = 'Brand New',
    this.batteryHealth,
    this.storage,
    this.ram,
    this.color,
    this.warrantyText = '1 Year Official Warranty',
    required this.imageUrl,
    this.galleryImages = const [],
    this.inStock = true,
    this.stockCount = 10,
    this.rating = 4.8,
    this.reviewCount = 24,
    this.highlights = const [],
    this.extraSpecs = const {},
    this.videoUrl,
  });

  double get discountPercent =>
      mrp > price ? (((mrp - price) / mrp) * 100).roundToDouble() : 0.0;

  factory SignatureProduct.fromMap(String id, Map<String, dynamic> data) {
    SignatureCategory cat;
    switch ((data['category'] as String?)?.toLowerCase()) {
      case 'used_mobile':
      case 'usedmobile':
      case 'used':
        cat = SignatureCategory.usedMobile;
        break;
      case 'accessory':
      case 'accessories':
        cat = SignatureCategory.accessory;
        break;
      case 'spare_part':
      case 'spare':
      case 'sparepart':
        cat = SignatureCategory.sparePart;
        break;
      case 'new_mobile':
      case 'newmobile':
      case 'new':
      default:
        cat = SignatureCategory.newMobile;
        break;
    }

    final rawGallery = data['galleryImages'];
    List<String> gallery = [];
    if (rawGallery is List) {
      gallery = rawGallery.map((e) => e.toString()).toList();
    }

    final rawHighlights = data['highlights'];
    List<String> highlightsList = [];
    if (rawHighlights is List) {
      highlightsList = rawHighlights.map((e) => e.toString()).toList();
    }

    return SignatureProduct(
      id: id,
      name: (data['name'] as String?) ?? 'Smartphone',
      brand: (data['brand'] as String?) ?? 'Brand',
      category: cat,
      price: (data['price'] as num?)?.toDouble() ?? 0.0,
      mrp: (data['mrp'] as num?)?.toDouble() ?? 0.0,
      condition: (data['condition'] as String?) ?? 'Brand New',
      batteryHealth: (data['batteryHealth'] as num?)?.toInt(),
      storage: data['storage'] as String?,
      ram: data['ram'] as String?,
      color: data['color'] as String?,
      warrantyText: (data['warrantyText'] as String?) ?? '1 Year Warranty',
      imageUrl: (data['imageUrl'] as String?) ?? '',
      galleryImages: gallery,
      inStock: (data['inStock'] as bool?) ?? true,
      stockCount: (data['stockCount'] as num?)?.toInt() ?? 10,
      rating: (data['rating'] as num?)?.toDouble() ?? 4.8,
      reviewCount: (data['reviewCount'] as num?)?.toInt() ?? 10,
      highlights: highlightsList,
      extraSpecs: (data['extraSpecs'] as Map<String, dynamic>?) ?? {},
      videoUrl: _nonEmpty(data['videoUrl']),
    );
  }

  Map<String, dynamic> toMap() {
    String catStr;
    switch (category) {
      case SignatureCategory.usedMobile:
        catStr = 'used_mobile';
        break;
      case SignatureCategory.accessory:
        catStr = 'accessory';
        break;
      case SignatureCategory.sparePart:
        catStr = 'spare_part';
        break;
      case SignatureCategory.newMobile:
        catStr = 'new_mobile';
        break;
    }

    return {
      'name': name,
      'brand': brand,
      'category': catStr,
      'price': price,
      'mrp': mrp,
      'condition': condition,
      if (batteryHealth != null) 'batteryHealth': batteryHealth,
      if (storage != null) 'storage': storage,
      if (ram != null) 'ram': ram,
      if (color != null) 'color': color,
      'warrantyText': warrantyText,
      'imageUrl': imageUrl,
      'galleryImages': galleryImages,
      'inStock': inStock,
      'stockCount': stockCount,
      'rating': rating,
      'reviewCount': reviewCount,
      'highlights': highlights,
      'extraSpecs': extraSpecs,
      if (videoUrl != null) 'videoUrl': videoUrl,
    };
  }
}

class SignatureOrderItem {
  final String productId;
  final String productName;
  final String brand;
  final double price;
  final int quantity;
  final String? storage;
  final String? color;
  final String imageUrl;

  const SignatureOrderItem({
    required this.productId,
    required this.productName,
    required this.brand,
    required this.price,
    this.quantity = 1,
    this.storage,
    this.color,
    required this.imageUrl,
  });

  double get total => price * quantity;

  factory SignatureOrderItem.fromMap(Map<String, dynamic> map) {
    return SignatureOrderItem(
      productId: (map['productId'] as String?) ?? '',
      productName: (map['productName'] as String?) ?? 'Product',
      brand: (map['brand'] as String?) ?? '',
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      storage: map['storage'] as String?,
      color: map['color'] as String?,
      imageUrl: (map['imageUrl'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'productId': productId,
      'productName': productName,
      'brand': brand,
      'price': price,
      'quantity': quantity,
      if (storage != null) 'storage': storage,
      if (color != null) 'color': color,
      'imageUrl': imageUrl,
    };
  }
}

class SignatureOrder {
  final String orderId;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final String city;
  final List<SignatureOrderItem> items;
  final double subtotal;
  final double deliveryFee;
  final double totalAmount;
  final SignatureDeliveryMode deliveryMode;
  final String deliveryAddress;
  final String paymentMethod; // 'upi', 'cod', 'store_pay'
  final String paymentStatus; // 'paid', 'pending'
  final SignatureOrderStatus status;
  final String? serviceRequestId;
  final int? rating;
  final String? feedback;
  final List<String> feedbackTags;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Promo applied at checkout, and the rupees it took off. Recorded so
  /// the shop can check it before collecting payment.
  final String? promoCode;
  final double discount;

  /// Trade-in applied at checkout: the device the customer is handing
  /// over, the credit actually deducted, and the top of the app's
  /// estimate. Recorded because the credit is only an ESTIMATE — the shop
  /// re-checks the phone on inspection, and `exchangeEstimateMax` is what
  /// tells it how much more (if any) the customer was led to expect.
  final String? exchangeDevice;
  final double exchangeCredit;
  final int? exchangeEstimateMax;
  final String? exchangeRequestId;
  final String? exchangeVerificationStatus;

  const SignatureOrder({
    required this.orderId,
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    this.city = 'erode',
    required this.items,
    required this.subtotal,
    this.deliveryFee = 0.0,
    required this.totalAmount,
    this.deliveryMode = SignatureDeliveryMode.doorstep,
    this.deliveryAddress = '',
    this.paymentMethod = 'upi',
    this.paymentStatus = 'pending',
    this.status = SignatureOrderStatus.placed,
    this.serviceRequestId,
    this.rating,
    this.feedback,
    this.feedbackTags = const [],
    required this.createdAt,
    required this.updatedAt,
    this.promoCode,
    this.discount = 0.0,
    this.exchangeDevice,
    this.exchangeCredit = 0.0,
    this.exchangeEstimateMax,
    this.exchangeRequestId,
    this.exchangeVerificationStatus,
  });

  factory SignatureOrder.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return SignatureOrder.fromMap(doc.id, data);
  }

  factory SignatureOrder.fromMap(String orderId, Map<String, dynamic> data) {
    final rawItems = data['items'];
    List<SignatureOrderItem> itemList = [];
    if (rawItems is List) {
      itemList = rawItems
          .map((i) =>
              SignatureOrderItem.fromMap(Map<String, dynamic>.from(i as Map)))
          .toList();
    }

    SignatureDeliveryMode delMode = (data['deliveryMode'] == 'store_pickup' ||
            data['deliveryMode'] == 'pickup')
        ? SignatureDeliveryMode.storePickup
        : SignatureDeliveryMode.doorstep;

    SignatureOrderStatus orderStatus;
    switch ((data['status'] as String?)?.toLowerCase()) {
      case 'confirmed':
        orderStatus = SignatureOrderStatus.confirmed;
        break;
      case 'dispatched':
      case 'out_for_delivery':
        orderStatus = SignatureOrderStatus.dispatched;
        break;
      case 'delivered':
      case 'completed':
        orderStatus = SignatureOrderStatus.delivered;
        break;
      case 'cancelled':
        orderStatus = SignatureOrderStatus.cancelled;
        break;
      case 'placed':
      default:
        orderStatus = SignatureOrderStatus.placed;
        break;
    }

    final rawCreatedAt = data['createdAt'];
    DateTime createdAt = DateTime.now();
    if (rawCreatedAt is Timestamp) {
      createdAt = rawCreatedAt.toDate();
    } else if (rawCreatedAt is String) {
      createdAt = DateTime.tryParse(rawCreatedAt) ?? DateTime.now();
    }

    final rawUpdatedAt = data['updatedAt'];
    DateTime updatedAt = DateTime.now();
    if (rawUpdatedAt is Timestamp) {
      updatedAt = rawUpdatedAt.toDate();
    } else if (rawUpdatedAt is String) {
      updatedAt = DateTime.tryParse(rawUpdatedAt) ?? DateTime.now();
    }

    final rawTags = data['feedbackTags'];
    List<String> tagsList = [];
    if (rawTags is List) {
      tagsList = rawTags.map((e) => e.toString()).toList();
    }

    return SignatureOrder(
      orderId: orderId,
      customerId: (data['customerId'] as String?) ?? '',
      customerName: (data['customerName'] as String?) ?? 'Customer',
      customerPhone: (data['customerPhone'] as String?) ?? '',
      city: (data['city'] as String?)?.trim().toLowerCase() ?? 'erode',
      items: itemList,
      subtotal: (data['subtotal'] as num?)?.toDouble() ?? 0.0,
      deliveryFee: (data['deliveryFee'] as num?)?.toDouble() ?? 0.0,
      totalAmount: (data['totalAmount'] as num?)?.toDouble() ?? 0.0,
      deliveryMode: delMode,
      deliveryAddress: (data['deliveryAddress'] as String?) ?? '',
      paymentMethod: (data['paymentMethod'] as String?) ?? 'upi',
      paymentStatus: (data['paymentStatus'] as String?) ?? 'pending',
      status: orderStatus,
      serviceRequestId: data['serviceRequestId'] as String?,
      rating: (data['rating'] as num?)?.toInt(),
      feedback: data['feedback'] as String?,
      feedbackTags: tagsList,
      createdAt: createdAt,
      updatedAt: updatedAt,
      promoCode: _nonEmpty(data['promoCode']),
      discount: (data['discount'] as num?)?.toDouble() ?? 0.0,
      exchangeDevice: _nonEmpty(data['exchangeDevice']),
      exchangeCredit: (data['exchangeCredit'] as num?)?.toDouble() ?? 0.0,
      exchangeEstimateMax: (data['exchangeEstimateMax'] as num?)?.toInt(),
      exchangeRequestId: _nonEmpty(data['exchangeRequestId']),
      exchangeVerificationStatus: _nonEmpty(data['exchangeVerificationStatus']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'customerId': customerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'city': city,
      'items': items.map((i) => i.toMap()).toList(),
      'subtotal': subtotal,
      'deliveryFee': deliveryFee,
      'totalAmount': totalAmount,
      'deliveryMode': deliveryMode == SignatureDeliveryMode.storePickup
          ? 'store_pickup'
          : 'doorstep',
      'deliveryAddress': deliveryAddress,
      'paymentMethod': paymentMethod,
      'paymentStatus': paymentStatus,
      'status': status.name,
      if (serviceRequestId != null) 'serviceRequestId': serviceRequestId,
      if (rating != null) 'rating': rating,
      if (feedback != null) 'feedback': feedback,
      'feedbackTags': feedbackTags,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      if (promoCode != null) 'promoCode': promoCode,
      if (discount > 0) 'discount': discount,
      if (exchangeDevice != null) 'exchangeDevice': exchangeDevice,
      if (exchangeCredit > 0) 'exchangeCredit': exchangeCredit,
      if (exchangeEstimateMax != null)
        'exchangeEstimateMax': exchangeEstimateMax,
      if (exchangeRequestId != null) 'exchangeRequestId': exchangeRequestId,
      if (exchangeVerificationStatus != null)
        'exchangeVerificationStatus': exchangeVerificationStatus,
    };
  }
}

String? _nonEmpty(Object? v) {
  final t = v?.toString().trim() ?? '';
  return t.isEmpty ? null : t;
}

/// A promo banner on the Signature store, managed by admin.
class SignatureOffer {
  const SignatureOffer({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.imageUrl,
    this.promoCode,
    this.active = true,
    this.sortOrder = 0,
  });

  final String id;
  final String title;
  final String subtitle;
  final String? imageUrl;

  /// Shown on the banner so the customer knows what to type at checkout.
  final String? promoCode;
  final bool active;
  final int sortOrder;

  factory SignatureOffer.fromMap(String id, Map<String, dynamic> d) =>
      SignatureOffer(
        id: id,
        title: (d['title'] as String?)?.trim() ?? '',
        subtitle: (d['subtitle'] as String?)?.trim() ?? '',
        imageUrl: _nonEmpty(d['imageUrl']),
        promoCode: _nonEmpty(d['promoCode'])?.toUpperCase(),
        active: (d['active'] as bool?) ?? true,
        sortOrder: (d['sortOrder'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        'title': title,
        'subtitle': subtitle,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (promoCode != null) 'promoCode': promoCode,
        'active': active,
        'sortOrder': sortOrder,
      };
}

/// A checkout promo code. The document id IS the code (upper-case), so a
/// customer can only fetch a code they already know — the collection is
/// never listable from the customer app.
class SignaturePromoCode {
  const SignaturePromoCode({
    required this.code,
    required this.isPercent,
    required this.value,
    this.minOrder = 0,
    this.maxDiscount,
    this.active = true,
    this.expiresAt,
    this.description = '',
    this.eligibleProductIds = const [],
    this.minProductPrice,
    this.maxProductPrice,
  });

  final String code;

  /// true: [value] is a percentage; false: flat rupees.
  final bool isPercent;
  final double value;
  final double minOrder;

  /// Cap for percentage codes.
  final double? maxDiscount;
  final bool active;
  final DateTime? expiresAt;
  final String description;

  /// Empty means all products. Price band uses the selected product's price.
  final List<String> eligibleProductIds;
  final double? minProductPrice;
  final double? maxProductPrice;

  factory SignaturePromoCode.fromMap(String code, Map<String, dynamic> d) {
    final exp = d['expiresAt'];
    return SignaturePromoCode(
      code: code.toUpperCase(),
      isPercent: (d['type'] as String?) != 'flat',
      value: (d['value'] as num?)?.toDouble() ?? 0,
      minOrder: (d['minOrder'] as num?)?.toDouble() ?? 0,
      maxDiscount: (d['maxDiscount'] as num?)?.toDouble(),
      active: (d['active'] as bool?) ?? true,
      expiresAt: exp is Timestamp ? exp.toDate() : null,
      description: (d['description'] as String?)?.trim() ?? '',
      eligibleProductIds:
          (d['eligibleProductIds'] as List?)?.whereType<String>().toList() ??
              const [],
      minProductPrice: (d['minProductPrice'] as num?)?.toDouble(),
      maxProductPrice: (d['maxProductPrice'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toMap() => {
        'type': isPercent ? 'percent' : 'flat',
        'value': value,
        'minOrder': minOrder,
        if (maxDiscount != null) 'maxDiscount': maxDiscount,
        'active': active,
        if (expiresAt != null) 'expiresAt': Timestamp.fromDate(expiresAt!),
        'description': description,
        if (eligibleProductIds.isNotEmpty)
          'eligibleProductIds': eligibleProductIds,
        if (minProductPrice != null) 'minProductPrice': minProductPrice,
        if (maxProductPrice != null) 'maxProductPrice': maxProductPrice,
      };

  /// Why this code cannot be used on [subtotal] right now, or null if it can.
  String? rejectReason(double subtotal,
      {DateTime? now, SignatureProduct? product}) {
    if (!active) return 'This code is no longer active';
    if (expiresAt != null && (now ?? DateTime.now()).isAfter(expiresAt!)) {
      return 'This code has expired';
    }
    if (subtotal < minOrder) {
      return 'Add items worth ₹${minOrder.toStringAsFixed(0)} to use this code';
    }
    if (eligibleProductIds.isNotEmpty ||
        minProductPrice != null ||
        maxProductPrice != null) {
      if (product == null) return 'Select an eligible product for this code';
      if (eligibleProductIds.isNotEmpty &&
          !eligibleProductIds.contains(product.id)) {
        return 'This code is not available for this product';
      }
      if (minProductPrice != null && product.price < minProductPrice!) {
        return 'This code needs a higher-priced product';
      }
      if (maxProductPrice != null && product.price > maxProductPrice!) {
        return 'This code is for a different price range';
      }
    }
    if (value <= 0) return 'This code has no discount';
    return null;
  }

  /// Rupees off [subtotal]; never more than the subtotal itself.
  double discountFor(double subtotal) {
    var d = isPercent ? subtotal * value / 100 : value;
    if (isPercent && maxDiscount != null && d > maxDiscount!) d = maxDiscount!;
    if (d > subtotal) d = subtotal;
    return d.roundToDouble();
  }
}
