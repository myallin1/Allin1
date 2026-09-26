// ================================================================
// MeatShopService — real-time data layer for the Meat Shop vertical.
// ================================================================
// NEW (Sep 2026 — Meat ordering flow). Mirrors CustomHotelService's
// proven "isolated per-seller live menu" pattern exactly: its own
// top-level collection, its own items subcollection, its own orders
// collection — zero writes to `sellers`, `custom_hotels`, or any other
// vertical's collection, so nothing else in the app can be affected by
// a bug in this file.
//
// SCHEMA (Firestore):
//   meat_shops/{sellerId}                     (doc, one per meat seller)
//     - ownerId: string (== sellerId)
//     - shopName: string
//     - phoneNumber: string
//     - isOpen: bool
//     - createdAt / updatedAt: Timestamp
//   meat_shops/{sellerId}/items/{itemId}      (subcollection)
//     - name: string           (e.g. "Chicken Curry Cut")
//     - unit: string           (e.g. "kg", "500g", "piece")
//     - price: number          (₹ per unit)
//     - description: string
//     - photoUrl: string (Cloudinary)
//     - isVisible: bool
//     - createdAt / updatedAt: Timestamp
//   meat_orders/{orderId}                     (definitive order record)
//
// Dispatch to hero/admin is via the EXISTING, unmodified
// ServiceRequestService.createServiceRequest(requestType: 'meat_order')
// — called by the caller (meat_shop_view_screen.dart), same two-call
// shape custom_hotel_view_screen.dart uses for 'custom_hotel_order'.
import 'package:cloud_firestore/cloud_firestore.dart';

import './firestore_usage_tracking.dart';

class MeatShopItem {
  const MeatShopItem({
    required this.id,
    required this.name,
    required this.unit,
    required this.price,
    required this.description,
    required this.photoUrl,
    required this.isVisible,
  });

  final String id;
  final String name;
  final String unit;
  final double price;
  final String description;
  final String photoUrl;
  final bool isVisible;

  factory MeatShopItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return MeatShopItem(
      id: doc.id,
      name: (data['name'] as String?)?.trim() ?? '',
      unit: (data['unit'] as String?)?.trim() ?? 'kg',
      price: (data['price'] as num?)?.toDouble() ?? 0.0,
      description: (data['description'] as String?)?.trim() ?? '',
      photoUrl: (data['photoUrl'] as String?)?.trim() ?? '',
      isVisible: data['isVisible'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'unit': unit,
        'price': price,
        'description': description,
        'photoUrl': photoUrl,
        'isVisible': isVisible,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}

class MeatShopService {
  MeatShopService({FirebaseFirestore? firestore}) : _firestore = firestore ?? FirebaseFirestore.instance;
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _shopsRef =>
      _firestore.collection('meat_shops').withConverter<Map<String, dynamic>>(
            fromFirestore: (snap, _) => snap.data() ?? const {},
            toFirestore: (data, _) => data,
          );

  DocumentReference<Map<String, dynamic>> _shopDoc(String sellerId) => _shopsRef.doc(sellerId);
  CollectionReference<Map<String, dynamic>> _itemsRef(String sellerId) => _shopDoc(sellerId).collection('items');

  // ---- Seller-side (write) ------------------------------------------

  /// Idempotent — safe to call every time the seller opens the builder.
  /// Starts closed (isOpen: false) — an empty canvas shop should never
  /// appear open to customers until the seller has added items and
  /// explicitly opened it (same rule as CustomHotelService.ensureHotelDoc).
  Future<void> ensureShopDoc({
    required String sellerId,
    required String shopName,
    String sellerPhone = '',
  }) async {
    final doc = await _shopDoc(sellerId).get();
    if (doc.exists) {
      final existingPhone = (doc.data()?['phoneNumber'] as String?)?.trim() ?? '';
      if (existingPhone.isEmpty && sellerPhone.trim().isNotEmpty) {
        await _shopDoc(sellerId).set(
          {'phoneNumber': sellerPhone.trim(), 'updatedAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true),
        );
      }
      return;
    }
    await _shopDoc(sellerId).set({
      'ownerId': sellerId,
      'shopName': shopName,
      'phoneNumber': sellerPhone.trim(),
      'logoUrl': '',
      'isOpen': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> setShopOpen({required String sellerId, required bool isOpen}) {
    return _shopDoc(sellerId).set(
      {'isOpen': isOpen, 'updatedAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
  }

  Future<void> saveItem({required String sellerId, required MeatShopItem item}) {
    final isNew = item.id.isEmpty;
    final ref = isNew ? _itemsRef(sellerId).doc() : _itemsRef(sellerId).doc(item.id);
    if (isNew) {
      return ref.set({...item.toJson(), 'createdAt': FieldValue.serverTimestamp()});
    }
    return ref.set(item.toJson(), SetOptions(merge: true));
  }

  Future<void> setItemVisible({required String sellerId, required String itemId, required bool isVisible}) {
    return _itemsRef(sellerId).doc(itemId).set(
      {'isVisible': isVisible, 'updatedAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
  }

  Future<void> deleteItem({required String sellerId, required String itemId}) {
    return _itemsRef(sellerId).doc(itemId).delete();
  }

  /// Seller's own management view — ALL items regardless of visibility.
  Stream<QuerySnapshot<Map<String, dynamic>>> sellerItemsStream(String sellerId) {
    return _itemsRef(sellerId).orderBy('createdAt', descending: true).trackedSnapshots();
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> shopStream(String sellerId) {
    return _shopDoc(sellerId).trackedSnapshots();
  }

  // ---- Customer-side (read-only) -------------------------------------

  /// Every meat shop with isOpen == true, live.
  Stream<QuerySnapshot<Map<String, dynamic>>> openShopsStream() {
    return _shopsRef.where('isOpen', isEqualTo: true).trackedSnapshots();
  }

  /// Every item with isVisible == true for one shop, live.
  Stream<QuerySnapshot<Map<String, dynamic>>> visibleItemsStream(String sellerId) {
    return _itemsRef(sellerId).where('isVisible', isEqualTo: true).orderBy('createdAt', descending: true).trackedSnapshots();
  }

  // ---- Ordering & Checkout --------------------------------------------
  // Writes the definitive order/receipt record to its OWN isolated
  // `meat_orders` collection — never the legacy `orders`/grocery/custom
  // food collections. Dispatch (hero broadcast + admin visibility) is
  // handled by the caller additionally calling the EXISTING, unmodified
  // ServiceRequestService.createServiceRequest with requestType
  // 'meat_order' — same shared dispatch utility custom_hotel_view_screen
  // uses for 'custom_hotel_order'.
  CollectionReference<Map<String, dynamic>> get _ordersRef =>
      _firestore.collection('meat_orders');

  /// Writes the order record. Returns the new meat_orders doc ID. The
  /// caller is responsible for ALSO calling
  /// ServiceRequestService().createServiceRequest(...) with requestType
  /// 'meat_order' right after this, so the order reaches the
  /// seller/admin/hero dispatch pipeline.
  Future<String> placeOrder({
    required String sellerId,
    required String shopName,
    required List<Map<String, dynamic>> items,
    required double totalAmount,
    required String customerId,
    required String customerName,
    required String customerPhone,
    required String deliveryAddress,
  }) async {
    final ref = _ordersRef.doc();
    await ref.set({
      'sellerId': sellerId,
      'shopName': shopName,
      'items': items,
      'totalAmount': totalAmount,
      'customerId': customerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'deliveryAddress': deliveryAddress,
      'status': 'pending',
      'serviceRequestId': null, // filled in by linkServiceRequest() below
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> linkServiceRequest({required String orderId, required String serviceRequestId}) {
    return _ordersRef.doc(orderId).set(
      {'serviceRequestId': serviceRequestId, 'updatedAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
  }
}
