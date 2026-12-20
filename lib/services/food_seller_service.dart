// ================================================================
// FoodSellerService — Firestore Food/E-commerce Pipeline
// Allin1 Super App — Completely isolated from Bike Taxi RTDB
// Phase 1: Backend & Data Models
// ================================================================

import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../models/food_models.dart';
import '../config/city_config.dart';
import './firestore_usage_tracking.dart';
import 'affiliate_service.dart';
import 'db_usage_tracker.dart';
import 'city_service.dart';

class FoodSellerService {
  factory FoodSellerService() => _instance;
  FoodSellerService._internal();
  static final FoodSellerService _instance = FoodSellerService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // ── Collection References ─────────────────────────────────────
  CollectionReference<Map<String, dynamic>> get _sellersRef =>
      _firestore.collection('sellers');

  DocumentReference<Map<String, dynamic>> _sellerDocRef(String sellerId) =>
      _sellersRef.doc(sellerId);

  CollectionReference<Map<String, dynamic>> _menuItemsRef(String sellerId) =>
      _sellerDocRef(sellerId).collection('menu_items');

  // ================================================================
  // SELLER OPERATIONS
  // ================================================================

  /// Create a new seller profile in Firestore.
  /// The seller's ID should match the Firebase Auth UID for seller users.
  Future<void> createSellerProfile(SellerModel seller) async {
    try {
      await _sellerDocRef(seller.id).set(seller.toJson());
      debugPrint('[FoodSellerService] Seller profile created: ${seller.id}');
      // NEW (Aug 12 2026 — Affiliate QR Generator): covers ALL seller
      // onboarding flows (food/grocery/electronics) since they all call
      // this one method — increments the referring code's signup
      // counter if this seller came in from an affiliate link.
      unawaited(
        AffiliateService.instance.completeConversion(
          uid: seller.id,
          name: seller.name,
          phone: seller.phone,
          email: _auth.currentUser?.email ?? '',
          city: seller.city,
          role: 'seller',
        ),
      );
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to create seller profile: $e');
      rethrow;
    }
  }

  /// Update an existing seller's profile fields.
  Future<void> updateSellerProfile(
    String sellerId,
    Map<String, dynamic> updates,
  ) async {
    try {
      updates['updatedAt'] = FieldValue.serverTimestamp();
      await _sellerDocRef(sellerId).update(updates);
      DbUsageTracker.instance
          .recordWrite(1, 'seller_profile', 'profile_update');
      debugPrint('[FoodSellerService] Seller profile updated: $sellerId');
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to update seller profile: $e');
      rethrow;
    }
  }

  /// Fetch a single seller by ID.
  Future<SellerModel?> getSeller(String sellerId) async {
    try {
      final doc = await _sellerDocRef(sellerId).get();
      if (!doc.exists) return null;
      final data = doc.data()! as Map<String, dynamic>;
      return SellerModel.fromJson(data);
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to get seller: $e');
      return null;
    }
  }

  /// Fetch a stream of all active sellers (reactive).
  Stream<List<SellerModel>> listenToActiveSellers() {
    return Stream.fromFuture(CityService.getCurrentCity()).asyncExpand((city) {
      Query<Map<String, dynamic>> query = _sellersRef
          .where('status', isEqualTo: 'active')
          .where('isOpen', isEqualTo: true)
          // FIX (post-fix audit — silent-data-loss risk): orderBy added
          // alongside the .limit(50) cap below — without it, once there
          // are 50+ matching sellers platform-wide, Firestore's limit()
          // picks an unspecified subset, so a seller who just went active/
          // open could be permanently excluded from this list rather than
          // simply appearing at the end of it. REQUIRES a composite index
          // (status ASC, isOpen ASC, createdAt DESC) on `sellers` — added
          // to firestore.indexes.json; must be deployed
          // (`firebase deploy --only firestore:indexes`) or this throws
          // failed-precondition.
          .orderBy('createdAt', descending: true);
      if (city != kDefaultCity) {
        query = query.where('city', isEqualTo: city);
      }
      return query
          // FIX (zero-cost Firestore audit): was fully uncapped across
          // every active seller platform-wide. Matches the cap
          // category_gateway_service.dart's loadCategoryData() already
          // uses for the same kind of seller-listing query.
          .limit(50)
          .trackedSnapshots()
          .map((snapshot) {
        return snapshot.docs
            .map((doc) {
              final data = doc.data()! as Map<String, dynamic>;
              data['id'] = doc.id;
              return SellerModel.fromJson(data);
            })
            .where((seller) => seller.city.trim().toLowerCase() == city)
            .toList();
      });
    });
  }

  /// Fetch sellers by subCategory (e.g., 'biriyani', 'parotta').
  Future<List<SellerModel>> getSellersBySubCategory(String subCategory) async {
    try {
      final currentCity =
          (await CityService.getCurrentCity()).trim().toLowerCase();
      Query<Map<String, dynamic>> query = _sellersRef
          .where('subCategory', isEqualTo: subCategory)
          .where('status', isEqualTo: 'active');
      if (currentCity != kDefaultCity) {
        query = query.where('city', isEqualTo: currentCity);
      }
      final snapshot = await query.get();
      return snapshot.docs
          .map((doc) {
            final data = doc.data()! as Map<String, dynamic>;
            data['id'] = doc.id;
            return SellerModel.fromJson(data);
          })
          .where((seller) => seller.city.trim().toLowerCase() == currentCity)
          .toList();
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to get sellers by category: $e');
      return [];
    }
  }

  // ================================================================
  // MENU ITEM OPERATIONS
  // ================================================================

  /// Add a new menu item to a seller's menu.
  Future<void> addMenuItem(String sellerId, MenuItemModel item) async {
    try {
      await _menuItemsRef(sellerId).doc(item.id).set(item.toJson());
      debugPrint(
        '[FoodSellerService] Menu item added: ${item.id} for seller: $sellerId',
      );
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to add menu item: $e');
      rethrow;
    }
  }

  /// Update an existing menu item.
  Future<void> updateMenuItem(
    String sellerId,
    String itemId,
    Map<String, dynamic> updates,
  ) async {
    try {
      updates['updatedAt'] = FieldValue.serverTimestamp();
      await _menuItemsRef(sellerId).doc(itemId).update(updates);
      debugPrint('[FoodSellerService] Menu item updated: $itemId');
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to update menu item: $e');
      rethrow;
    }
  }

  /// Delete a menu item from a seller's menu.
  Future<void> deleteMenuItem(String sellerId, String itemId) async {
    try {
      await _menuItemsRef(sellerId).doc(itemId).delete();
      debugPrint('[FoodSellerService] Menu item deleted: $itemId');
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to delete menu item: $e');
      rethrow;
    }
  }

  /// Batch upsert menu items (useful for seller bulk menu uploads).
  Future<void> batchUpsertMenuItems(
    String sellerId,
    List<MenuItemModel> items,
  ) async {
    try {
      final batch = _firestore.batch();
      for (final item in items) {
        batch.set(
          _menuItemsRef(sellerId).doc(item.id),
          item.toJson(),
          SetOptions(merge: true),
        );
      }
      await batch.commit();
      debugPrint(
        '[FoodSellerService] Batch upserted ${items.length} menu items',
      );
    } catch (e) {
      debugPrint('[FoodSellerService] Batch upsert failed: $e');
      rethrow;
    }
  }

  /// Reactive stream of all menu items for a seller.
  Stream<List<MenuItemModel>> listenToMenuItems(String sellerId) {
    return _menuItemsRef(sellerId).trackedSnapshots().map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = doc.data()! as Map<String, dynamic>;
        data['id'] = doc.id;
        return MenuItemModel.fromJson(data);
      }).toList();
    });
  }

  // FIX (database-wastage audit, Sep 2026): seller_dashboard_screen.dart
  // used to call getAvailableMenuItems() below just to show a count
  // badge (`items.length`) — downloading every field of every available
  // menu item (name, price, image URL, description, ...) on every
  // dashboard open, then discarding all of it except the length. A
  // seller with 40 dishes paid for 40 document reads to display the
  // number "40". Firestore's count() aggregation query returns the
  // same number for exactly ONE billed read regardless of how many
  // documents match — this is what the count-only call site should use
  // instead. getAvailableMenuItems() itself is left untouched: it's
  // still the correct call for seller_menu_setup_screen.dart, which
  // genuinely needs the full item data, not just a count.
  Future<int> getAvailableMenuItemCount(String sellerId) async {
    try {
      final agg = await _menuItemsRef(sellerId)
          .where('isAvailable', isEqualTo: true)
          .count()
          .get();
      return agg.count ?? 0;
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to get menu item count: $e');
      return 0;
    }
  }

  /// Fetch available menu items only (isAvailable == true).
  Future<List<MenuItemModel>> getAvailableMenuItems(String sellerId) async {
    try {
      final snapshot = await _menuItemsRef(sellerId)
          .where('isAvailable', isEqualTo: true)
          .get();
      return snapshot.docs.map((doc) {
        final data = doc.data()! as Map<String, dynamic>;
        data['id'] = doc.id;
        return MenuItemModel.fromJson(data);
      }).toList();
    } catch (e) {
      debugPrint('[FoodSellerService] Failed to get menu items: $e');
      return [];
    }
  }

  // ================================================================
  // CATEGORY DISCOVERY
  // ================================================================

  /// Get all unique subCategories from active sellers.
  Future<List<String>> getAvailableSubCategories() async {
    try {
      final currentCity =
          (await CityService.getCurrentCity()).trim().toLowerCase();
      Query<Map<String, dynamic>> query =
          _sellersRef.where('status', isEqualTo: 'active');
      if (currentCity != kDefaultCity) {
        query = query.where('city', isEqualTo: currentCity);
      }
      final snapshot = await query.get();
      final categories = <String>{};
      for (final doc in snapshot.docs) {
        final data = doc.data()! as Map<String, dynamic>;
        final sellerCity =
            citySlugFromName(data['city'] as String?) ?? kDefaultCity;
        if (sellerCity != currentCity) continue;
        final subCat = data['subCategory'] as String?;
        if (subCat != null && subCat.isNotEmpty) {
          categories.add(subCat);
        }
      }
      return categories.toList()..sort();
    } catch (e) {
      debugPrint(
        '[FoodSellerService] Failed to get available categories: $e',
      );
      return [];
    }
  }

  // ================================================================
  // MOBILE SELLER STORE CODE & AUTH METHODS
  // ================================================================

  /// Query a seller by their store code and PIN.
  Future<SellerModel?> getSellerByStoreCode(
      String storeCode, String pin) async {
    try {
      final snap = await _sellersRef
          .where('storeCode', isEqualTo: storeCode.trim().toUpperCase())
          .where('pin', isEqualTo: pin.trim())
          .limit(1)
          .get();
      if (snap.docs.isEmpty) return null;
      final doc = snap.docs.first;
      final data = doc.data()! as Map<String, dynamic>;
      data['id'] = doc.id;
      return SellerModel.fromJson(data);
    } catch (e) {
      debugPrint('[FoodSellerService] getSellerByStoreCode error: $e');
      return null;
    }
  }

  /// Streams all sellers in the 'mobile' business vertical.
  Stream<List<SellerModel>> streamMobileSellers() {
    return Stream.fromFuture(CityService.getCurrentCity()).asyncExpand((city) {
      Query<Map<String, dynamic>> query =
          _sellersRef.where('businessVertical', isEqualTo: 'mobile');
      if (city != kDefaultCity) {
        query = query.where('city', isEqualTo: city);
      }
      return query
          .trackedSnapshots(
        screen: 'seller_directory',
        action: 'mobile_sellers',
      )
          .map((snap) {
        final list = <SellerModel>[];
        for (final doc in snap.docs) {
          try {
            final data = doc.data()! as Map<String, dynamic>;
            data['id'] = doc.id;
            list.add(SellerModel.fromJson(data));
          } catch (e) {
            debugPrint(
                '[FoodSellerService] Error parsing mobile seller ${doc.id}: $e');
          }
        }
        return list
            .where((seller) =>
                (citySlugFromName(seller.city) ?? kDefaultCity) == city)
            .toList(growable: false);
      });
    });
  }

  /// Provisions a new mobile seller or technician with auto-generated Store/Technician ID & PIN.
  /// Pre-creates a Firebase Auth account via a temporary FirebaseApp if possible,
  /// or falls back to Firestore-first registration.
  Future<Map<String, String>> createMobileSellerWithCode({
    required String name,
    required String phone,
    required String address,
    String serviceRole = 'shop',
    String? city,
  }) async {
    final sellerCity =
        citySlugFromName(city) ?? await CityService.getCurrentCity();
    final (cityLatitude, cityLongitude) = cityCenterCoordinates(sellerCity);
    final rand = Random();
    final codeNum = 1000 + rand.nextInt(9000);
    final pinNum = 1000 + rand.nextInt(9000);
    final prefix = serviceRole == 'technician' ? 'TECH' : 'MOB';
    final storeCode = '$prefix-$codeNum';
    final pin = '$pinNum';
    final email = '${storeCode.toLowerCase()}@seller.allin1.in';
    final password = '$storeCode#$pin';

    String targetUid =
        '${prefix.toLowerCase()}_${DateTime.now().millisecondsSinceEpoch}';

    // Attempt to provision in Firebase Auth via temporary FirebaseApp
    // so the admin's own current session is never disturbed.
    try {
      final tempAppName =
          'TempSellerAuth_${DateTime.now().millisecondsSinceEpoch}';
      final tempApp = await Firebase.initializeApp(
        name: tempAppName,
        options: Firebase.app().options,
      );
      final tempAuth = FirebaseAuth.instanceFor(app: tempApp);
      final cred = await tempAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      if (cred.user != null) {
        targetUid = cred.user!.uid;
      }
      await tempApp.delete();
      debugPrint(
          '[FoodSellerService] Provisioned Auth user for $storeCode: $targetUid');
    } catch (e) {
      debugPrint(
          '[FoodSellerService] Temp FirebaseApp auth provision note: $e');
    }

    final seller = SellerModel(
      id: targetUid,
      name: name.trim(),
      phone: phone.trim(),
      address: address.trim(),
      subCategory: 'Mobiles',
      category: 'mobile',
      businessVertical: 'mobile',
      partnerType: 'external',
      status: 'active',
      isOpen: true,
      latitude: cityLatitude,
      longitude: cityLongitude,
      city: sellerCity,
      storeCode: storeCode,
      pin: pin,
      serviceRole: serviceRole,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final data = seller.toJson();
    data['authEmail'] = email;
    data['authPassword'] = password;
    data['createdAt'] = FieldValue.serverTimestamp();
    data['updatedAt'] = FieldValue.serverTimestamp();

    await _sellerDocRef(targetUid).set(data);
    debugPrint(
        '[FoodSellerService] Mobile seller created in Firestore: $targetUid ($storeCode)');

    return {
      'sellerId': targetUid,
      'storeCode': storeCode,
      'pin': pin,
      'email': email,
      'password': password,
    };
  }

  /// Toggle open status for a mobile seller.
  Future<void> toggleSellerOpen(String sellerId, {required bool isOpen}) async {
    await _sellerDocRef(sellerId).update({
      'isOpen': isOpen,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Delete a subcollection under [sellerId] in chunks so batches stay well
  /// below Firestore's 500-operation WriteBatch limit.
  Future<void> _deleteSellerSubcollection(
    String sellerId,
    String subcollection,
  ) async {
    final col = _sellerDocRef(sellerId).collection(subcollection);
    while (true) {
      final snap = await col.limit(400).get();
      if (snap.docs.isEmpty) break;
      final batch = _firestore.batch();
      for (final d in snap.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
      if (snap.docs.length < 400) break;
    }
  }

  /// Move all docs in [subcollection] from [fromSellerId] to [toSellerId],
  /// rewriting embedded `sellerId` so collectionGroup queries resolve to the
  /// real Auth UID.
  Future<void> _migrateSellerSubcollection({
    required String fromSellerId,
    required String toSellerId,
    required String subcollection,
  }) async {
    final oldCol = _sellerDocRef(fromSellerId).collection(subcollection);
    final newCol = _sellerDocRef(toSellerId).collection(subcollection);
    final snap = await oldCol.get();
    if (snap.docs.isEmpty) return;

    const chunkSize = 200; // 2 ops (set + delete) per doc = 400 ops/batch.
    for (var i = 0; i < snap.docs.length; i += chunkSize) {
      final slice = snap.docs.skip(i).take(chunkSize);
      final writeBatch = _firestore.batch();
      for (final doc in slice) {
        final payload = Map<String, dynamic>.from(
          doc.data(),
        );
        payload['sellerId'] = toSellerId;
        payload['updatedAt'] = FieldValue.serverTimestamp();
        writeBatch.set(newCol.doc(doc.id), payload);
      }
      await writeBatch.commit();

      // Delete old copies separately so a rule denial on legacy docs cannot
      // roll back the newly created seller-owned docs.
      try {
        final delBatch = _firestore.batch();
        for (final doc in slice) {
          delBatch.delete(doc.reference);
        }
        await delBatch.commit();
      } catch (e) {
        debugPrint(
          '[FoodSellerService] Legacy $subcollection cleanup skipped: $e',
        );
      }
    }
  }

  /// Ensures a Store-Code mobile seller document provisioned with a `mob_*`
  /// placeholder ID is migrated to the signed-in Firebase Auth [uid], along
  /// with its `mobile_listings` and `shop_offers` subcollections.
  Future<void> migratePlaceholderSellerIfNeeded({
    required String uid,
    required String storeCode,
    required String email,
  }) async {
    final normalizedCode = storeCode.trim().toUpperCase();
    final matches = await _sellersRef
        .where('storeCode', isEqualTo: normalizedCode)
        .limit(5)
        .get();
    if (matches.docs.isEmpty) return;

    final targetRef = _sellerDocRef(uid);
    final targetSnap = await targetRef.get();

    for (final doc in matches.docs) {
      if (doc.id == uid) continue;
      final raw = doc.data();
      if (raw['businessVertical'] != 'mobile') continue;

      if (!targetSnap.exists) {
        final migrated = Map<String, dynamic>.from(raw);
        migrated['id'] = uid;
        migrated['authEmail'] = email;
        migrated['walletBalance'] = migrated['walletBalance'] ?? 0;
        migrated['pendingPayouts'] = migrated['pendingPayouts'] ?? 0;
        migrated['totalSettled'] = migrated['totalSettled'] ?? 0;
        migrated['updatedAt'] = FieldValue.serverTimestamp();
        await targetRef.set(migrated);
      }

      await _migrateSellerSubcollection(
        fromSellerId: doc.id,
        toSellerId: uid,
        subcollection: 'mobile_listings',
      );
      await _migrateSellerSubcollection(
        fromSellerId: doc.id,
        toSellerId: uid,
        subcollection: 'shop_offers',
      );

      try {
        await _sellerDocRef(doc.id).delete();
      } catch (e) {
        debugPrint(
          '[FoodSellerService] Placeholder seller doc delete skipped: $e',
        );
      }
    }
  }

  /// Delete a mobile seller profile and its mobile catalog/offer subcollections
  /// so orphaned items no longer appear in Mobile Hub collection-group queries.
  Future<void> deleteMobileSeller(String sellerId) async {
    await _deleteSellerSubcollection(sellerId, 'mobile_listings');
    await _deleteSellerSubcollection(sellerId, 'shop_offers');
    await _sellerDocRef(sellerId).delete();
  }
}
