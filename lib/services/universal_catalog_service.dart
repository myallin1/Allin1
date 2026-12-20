// ================================================================
// UniversalCatalogService — Allin1 Master Product Catalog
// ================================================================
// 0-Cost Production Architecture (Spark Plan Compliance):
//
// Department stores & supermarkets have thousands of products (1000 - 3000 SKUs).
// Instead of burdening Firestore with thousands of reads every time a shopkeeper
// browses or adds stock, the entire Master Product Catalog metadata ships
// as an offline JSON asset (`assets/data/universal_grocery_catalog.json`).
//
// Features:
// 1. Instant offline search across 1000+ items (English + Tamil search).
// 2. Category & subcategory filtering with zero latency.
// 3. Pre-mapped high-resolution product image URLs (reusable across all stores).
// 4. Batch selection to copy into seller's live Firestore store inventory in 1 tap.
// ================================================================

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

class UniversalProduct {
  final String id;
  final String name;
  final String nameTamil;
  final String category;
  final String subCategory;
  final String defaultUnit;
  final double defaultMrp;
  final String imageUrl;
  final String barcode;

  const UniversalProduct({
    required this.id,
    required this.name,
    required this.nameTamil,
    required this.category,
    required this.subCategory,
    required this.defaultUnit,
    required this.defaultMrp,
    required this.imageUrl,
    required this.barcode,
  });

  factory UniversalProduct.fromJson(Map<String, dynamic> json) {
    return UniversalProduct(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      nameTamil: json['nameTamil'] as String? ?? '',
      category: json['category'] as String? ?? 'General',
      subCategory: json['subCategory'] as String? ?? '',
      defaultUnit: json['defaultUnit'] as String? ?? '1 pc',
      defaultMrp: (json['defaultMrp'] as num?)?.toDouble() ?? 0.0,
      imageUrl: json['imageUrl'] as String? ?? '',
      barcode: json['barcode'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'nameTamil': nameTamil,
      'category': category,
      'subCategory': subCategory,
      'defaultUnit': defaultUnit,
      'defaultMrp': defaultMrp,
      'imageUrl': imageUrl,
      'barcode': barcode,
    };
  }
}

class UniversalCatalogService {
  UniversalCatalogService._();
  static final UniversalCatalogService instance = UniversalCatalogService._();

  static const String _assetPath = 'assets/data/universal_grocery_catalog.json';

  List<UniversalProduct>? _items;
  List<String>? _categories;
  Future<void>? _loading;

  bool get isLoaded => _items != null;

  List<UniversalProduct> get allProducts => _items ?? const [];
  List<String> get categories => _categories ?? const [];

  Future<void> ensureLoaded() {
    if (_items != null) return Future<void>.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final raw = await rootBundle.loadString(_assetPath);
      final data = jsonDecode(raw) as Map<String, dynamic>;

      _categories = ((data['categories'] as List<dynamic>?) ?? const [])
          .map((c) => c.toString())
          .toList();

      _items = ((data['items'] as List<dynamic>?) ?? const [])
          .map((item) => UniversalProduct.fromJson(item as Map<String, dynamic>))
          .toList();
      debugPrint('[UniversalCatalog] Loaded ${_items?.length} items across ${_categories?.length} categories.');
    } catch (e) {
      debugPrint('[UniversalCatalog] Failed to load $_assetPath: $e');
      _items = const [];
      _categories = const [];
    }
  }

  /// Instant search supporting English, Tamil, Category, or Barcode query.
  List<UniversalProduct> search(String query, {String? category}) {
    if (_items == null) return const [];
    final q = query.trim().toLowerCase();

    return _items!.where((p) {
      if (category != null && category != 'All' && p.category != category) {
        return false;
      }
      if (q.isEmpty) return true;

      return p.name.toLowerCase().contains(q) ||
          p.nameTamil.toLowerCase().contains(q) ||
          p.subCategory.toLowerCase().contains(q) ||
          p.barcode.contains(q);
    }).toList();
  }
}
