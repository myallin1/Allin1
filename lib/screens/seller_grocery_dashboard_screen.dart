// ================================================================
// SellerGroceryDashboardScreen — Allin1 Departmental Store & Supermarket Hub
// ================================================================
// Complete Digital Storefront & Inventory Management for Departmental Stores
// (e.g. Signature Departmental Store, Supermarkets, Provision Shops):
//
// 1. My Store Inventory:
//    - Real-time Firestore stream of store's active items.
//    - 1-Tap In-Stock / Out-of-Stock toggle.
//    - Quick Price & Unit editing.
// 2. Master Catalog (Universal Catalog - 1000+ items):
//    - 0-Cost client-side search across 1000+ standard departmental & mobile items.
//    - Category filtering & multi-select checkboxes for instant bulk import.
// 3. Custom Products with Image URL:
//    - Paste Google Image / web image URL with live preview or upload.
// 4. Store Open / Closed Status Toggle:
//    - Live presence & order availability switch.
// ================================================================

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/food_models.dart';
import '../services/app_minimizer_service.dart';
import '../services/food_seller_service.dart';
import '../services/universal_catalog_service.dart';
import '../services/seller_inventory_health_service.dart';

const Color _bg = Color(0xFFF7FAF8);
const Color _surface = Color(0xFFFFFFFF);
const Color _card = Color(0xFFFFFFFF);
const Color _teal = Color(0xFF11998E);
const Color _tealLight = Color(0xFF38EF7D);
const Color _green = Color(0xFF00C853);
const Color _red = Color(0xFFFF5252);
const Color _text = Color(0xFF1A1A2E);
const Color _muted = Color(0xFF7777A0);
const Color _border = Color(0x1A11998E);
const Color _pink = Color(0xFFFF4FA3);

class SellerGroceryDashboardScreen extends StatefulWidget {
  const SellerGroceryDashboardScreen({super.key});

  @override
  State<SellerGroceryDashboardScreen> createState() =>
      _SellerGroceryDashboardScreenState();
}

class _SellerGroceryDashboardScreenState
    extends State<SellerGroceryDashboardScreen>
    with SingleTickerProviderStateMixin {
  final FoodSellerService _service = FoodSellerService();
  SellerModel? _seller;
  bool _loading = true;

  late TabController _tabController;
  final TextEditingController _catalogSearchCtrl = TextEditingController();
  final TextEditingController _inventorySearchCtrl = TextEditingController();

  String _selectedCatalogCategory = 'All';
  final Set<String> _selectedCatalogIds = {};
  bool _isBulkAdding = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    UniversalCatalogService.instance.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _catalogSearchCtrl.dispose();
    _inventorySearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final seller = await _service.getSeller(uid);
    if (mounted) {
      setState(() {
        _seller = seller;
        _loading = false;
      });
    }
  }

  Future<void> _toggleStoreStatus(bool isOpen) async {
    if (_seller == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('sellers')
          .doc(_seller!.id)
          .update({'isOpen': isOpen, 'updatedAt': FieldValue.serverTimestamp()});
      setState(() {
        _seller = SellerModel(
          id: _seller!.id,
          name: _seller!.name,
          category: _seller!.category,
          subCategory: _seller!.subCategory,
          hotelType: _seller!.hotelType,
          address: _seller!.address,
          latitude: _seller!.latitude,
          longitude: _seller!.longitude,
          phone: _seller!.phone,
          rating: _seller!.rating,
          isOpen: isOpen,
          estimatedPrepTimeMin: _seller!.estimatedPrepTimeMin,
          status: _seller!.status,
          imageUrl: _seller!.imageUrl,
          coverImageUrl: _seller!.coverImageUrl,
          createdAt: _seller!.createdAt,
          updatedAt: DateTime.now(),
          businessVertical: _seller!.businessVertical,
        );
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isOpen ? '🏪 Store is now OPEN for customers!' : '🌙 Store is now CLOSED.'),
          backgroundColor: isOpen ? _green : _red,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      debugPrint('[SellerGrocery] Error updating isOpen: $e');
    }
  }

  void _handleBackPress() {
    if (_tabController.index != 0) {
      setState(() => _tabController.index = 0);
      return;
    }
    if (kIsWeb) {
      if (AppMinimizer.consumeWebHintOnce()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Press your device's Home button to minimize"),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    unawaited(AppMinimizer.moveToBackground());
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackPress();
      },
      child: _loading ? _buildLoading() : _buildContent(),
    );
  }

  Widget _buildLoading() {
    return const Scaffold(
      backgroundColor: _bg,
      body: Center(child: CircularProgressIndicator(color: _teal)),
    );
  }

  Widget _buildContent() {
    final isOpen = _seller?.isOpen ?? false;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _surface,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  _seller?.name ?? 'Departmental Store',
                  style: GoogleFonts.outfit(
                    color: _text,
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: (_seller?.status == 'active' ? _green : Colors.amber)
                        .withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _seller?.status == 'active' ? 'APPROVED' : 'PENDING',
                    style: GoogleFonts.outfit(
                      color: _seller?.status == 'active' ? _green : Colors.amber.shade800,
                      fontWeight: FontWeight.w800,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              'Allin1 Partner Store',
              style: GoogleFonts.outfit(color: _muted, fontSize: 11),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Text(
                isOpen ? 'OPEN' : 'CLOSED',
                style: GoogleFonts.outfit(
                  color: isOpen ? _green : _red,
                  fontWeight: FontWeight.w800,
                  fontSize: 11.5,
                ),
              ),
              Switch(
                value: isOpen,
                activeThumbColor: _green,
                inactiveThumbColor: _red,
                onChanged: _toggleStoreStatus,
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline, color: _teal),
                tooltip: 'Add Custom Product',
                onPressed: _openAddCustomProductDialog,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: _teal,
          unselectedLabelColor: _muted,
          indicatorColor: _teal,
          indicatorWeight: 3,
          labelStyle: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 13.5),
          tabs: const [
            Tab(icon: Icon(Icons.inventory_2_rounded, size: 20), text: 'Store Inventory'),
            Tab(icon: Icon(Icons.auto_awesome_rounded, size: 20), text: 'Master Catalog (1000+)'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildStoreInventoryTab(),
          _buildMasterCatalogTab(),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // TAB 1: STORE INVENTORY
  // ─────────────────────────────────────────────────────────────

  Widget _buildStoreInventoryTab() {
    if (_seller == null) return const SizedBox.shrink();

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('sellers')
          .doc(_seller!.id)
          .collection('grocery_inventory')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: _teal));
        }

        final docs = snapshot.data?.docs ?? [];
        final query = _inventorySearchCtrl.text.trim().toLowerCase();

        final filtered = docs.where((doc) {
          final data = doc.data()! as Map<String, dynamic>;
          final name = (data['name'] as String? ?? '').toLowerCase();
          final tamil = (data['nameTamil'] as String? ?? '').toLowerCase();
          final cat = (data['category'] as String? ?? '').toLowerCase();
          if (query.isEmpty) return true;
          return name.contains(query) || tamil.contains(query) || cat.contains(query);
        }).toList();
        final health = SellerInventoryHealthService.summarize(
          docs.map((doc) => Map<String, dynamic>.from(doc.data()! as Map)),
        );

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: TextField(
                controller: _inventorySearchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search my products...',
                  prefixIcon: const Icon(Icons.search, color: _muted),
                  suffixIcon: _inventorySearchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => setState(() => _inventorySearchCtrl.clear()),
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: _border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: _border),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${filtered.length} products listed in store',
                    style: GoogleFonts.outfit(color: _muted, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: _teal),
                    onPressed: () => setState(() => _tabController.index = 1),
                    icon: const Icon(Icons.add_shopping_cart, size: 16),
                    label: Text(
                      'Import from Master Catalog',
                      style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            if (health.needsAttention)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: _buildInventoryHealthBanner(health),
              ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('📦', style: TextStyle(fontSize: 48)),
                            const SizedBox(height: 12),
                            Text(
                              docs.isEmpty
                                  ? 'No products in store yet'
                                  : 'No products match search',
                              style: GoogleFonts.outfit(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                color: _text,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              docs.isEmpty
                                  ? 'Pick from our Universal Catalog of 1000+ items or add custom products!'
                                  : 'Try a different search keyword.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.outfit(color: _muted, fontSize: 13),
                            ),
                            if (docs.isEmpty) ...[
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: () => setState(() => _tabController.index = 1),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _teal,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                ),
                                icon: const Icon(Icons.auto_awesome, size: 18),
                                label: Text(
                                  'Browse 1000+ Master Catalog',
                                  style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: filtered.length,
                      itemBuilder: (context, i) {
                        final doc = filtered[i];
                        final data = doc.data()! as Map<String, dynamic>;
                        return _buildInventoryCard(doc.id, data);
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildInventoryHealthBanner(SellerInventoryHealthSummary health) {
    final parts = <String>[];
    if (health.lowStock > 0) parts.add('${health.lowStock} low stock');
    if (health.unavailable > 0) {
      parts.add('${health.unavailable} unavailable');
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFC46B)),
      ),
      child: Row(
        children: [
          const Icon(Icons.inventory_2_outlined, color: Color(0xFFE58A00)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Stock attention: ${parts.join(' • ')}',
              style: GoogleFonts.outfit(
                color: const Color(0xFF7A4A00),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInventoryCard(String docId, Map<String, dynamic> data) {
    final name = data['name'] as String? ?? 'Product';
    final nameTamil = data['nameTamil'] as String? ?? '';
    final unit = data['unit'] as String? ?? '1 pc';
    final price = (data['price'] as num?)?.toDouble() ?? 0.0;
    final mrp = (data['mrp'] as num?)?.toDouble() ?? price;
    final inStock = data['inStock'] as bool? ?? true;
    final imageUrl = data['imageUrl'] as String? ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: inStock ? _border : Colors.red.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 60,
              height: 60,
              child: imageUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => Container(color: Colors.grey.shade100),
                      errorWidget: (_, __, ___) => const Icon(Icons.shopping_bag, color: _muted),
                    )
                  : const Icon(Icons.shopping_bag, color: _muted),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    color: _text,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                if (nameTamil.isNotEmpty)
                  Text(
                    nameTamil,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(color: _muted, fontSize: 11.5),
                  ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      '₹${price.toStringAsFixed(0)}',
                      style: GoogleFonts.outfit(
                        color: _teal,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    if (mrp > price) ...[
                      const SizedBox(width: 6),
                      Text(
                        '₹${mrp.toStringAsFixed(0)}',
                        style: GoogleFonts.outfit(
                          color: _muted,
                          fontSize: 12,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        unit,
                        style: GoogleFonts.outfit(color: _muted, fontSize: 10.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    inStock ? 'In Stock' : 'Out',
                    style: GoogleFonts.outfit(
                      color: inStock ? _green : _red,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                  Transform.scale(
                    scale: 0.8,
                    child: Switch(
                      value: inStock,
                      activeThumbColor: _green,
                      inactiveThumbColor: _red,
                      onChanged: (val) async {
                        await FirebaseFirestore.instance
                            .collection('sellers')
                            .doc(_seller!.id)
                            .collection('grocery_inventory')
                            .doc(docId)
                            .update({'inStock': val, 'updatedAt': FieldValue.serverTimestamp()});
                      },
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit, size: 16, color: _muted),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => _openEditPriceDialog(docId, name, price, mrp, unit),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 16, color: _red),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => _deleteInventoryItem(docId, name),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _deleteInventoryItem(String docId, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove Product?', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
        content: Text('Remove "$name" from your store? Customers will no longer see it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await FirebaseFirestore.instance
          .collection('sellers')
          .doc(_seller!.id)
          .collection('grocery_inventory')
          .doc(docId)
          .delete();
    }
  }

  // ─────────────────────────────────────────────────────────────
  // TAB 2: MASTER CATALOG (UNIVERSAL 1000+ CATALOG)
  // ─────────────────────────────────────────────────────────────

  Widget _buildMasterCatalogTab() {
    final catService = UniversalCatalogService.instance;
    final categories = ['All', ...catService.categories];
    final items = catService.search(
      _catalogSearchCtrl.text,
      category: _selectedCatalogCategory,
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TextField(
            controller: _catalogSearchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search 1000+ Universal Products (English / தமிழ்)...',
              prefixIcon: const Icon(Icons.search, color: _teal),
              suffixIcon: _catalogSearchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () => setState(() => _catalogSearchCtrl.clear()),
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: _border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: _border),
              ),
            ),
          ),
        ),
        // Category Chips
        SizedBox(
          height: 42,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: categories.length,
            itemBuilder: (context, i) {
              final cat = categories[i];
              final isSel = _selectedCatalogCategory == cat;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(
                    cat,
                    style: GoogleFonts.outfit(
                      color: isSel ? Colors.white : _text,
                      fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 12,
                    ),
                  ),
                  selected: isSel,
                  selectedColor: _teal,
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: isSel ? _teal : _border),
                  ),
                  onSelected: (val) {
                    if (val) setState(() => _selectedCatalogCategory = cat);
                  },
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        // Bulk selection toolbar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${items.length} items available',
                style: GoogleFonts.outfit(color: _muted, fontSize: 12),
              ),
              Row(
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (_selectedCatalogIds.length == items.length) {
                          _selectedCatalogIds.clear();
                        } else {
                          _selectedCatalogIds.addAll(items.map((e) => e.id));
                        }
                      });
                    },
                    child: Text(
                      _selectedCatalogIds.length == items.length ? 'Deselect All' : 'Select All',
                      style: GoogleFonts.outfit(color: _teal, fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              ListView.builder(
                padding: EdgeInsets.fromLTRB(16, 4, 16, _selectedCatalogIds.isNotEmpty ? 90 : 20),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final item = items[i];
                  final isSelected = _selectedCatalogIds.contains(item.id);
                  return _buildCatalogItemTile(item, isSelected);
                },
              ),
              if (_selectedCatalogIds.isNotEmpty)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [_teal, _tealLight]),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: _teal.withValues(alpha: 0.35),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${_selectedCatalogIds.length} Products Selected',
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              'Ready to import into your store',
                              style: GoogleFonts.outfit(
                                color: Colors.white.withValues(alpha: 0.9),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                        ElevatedButton.icon(
                          onPressed: _isBulkAdding ? null : _bulkAddSelected,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: _teal,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          ),
                          icon: _isBulkAdding
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: _teal),
                                )
                              : const Icon(Icons.download_done_rounded, size: 18),
                          label: Text(
                            _isBulkAdding ? 'Adding...' : 'Import to Store',
                            style: GoogleFonts.outfit(fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCatalogItemTile(UniversalProduct item, bool isSelected) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isSelected ? _teal.withValues(alpha: 0.06) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected ? _teal : _border,
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Checkbox(
            value: isSelected,
            activeColor: _teal,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
            onChanged: (val) {
              setState(() {
                if (val == true) {
                  _selectedCatalogIds.add(item.id);
                } else {
                  _selectedCatalogIds.remove(item.id);
                }
              });
            },
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 52,
              height: 52,
              child: item.imageUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: item.imageUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const Icon(Icons.shopping_bag, color: _muted),
                    )
                  : const Icon(Icons.shopping_bag, color: _muted),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 13.5, color: _text),
                ),
                if (item.nameTamil.isNotEmpty)
                  Text(
                    item.nameTamil,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(color: _muted, fontSize: 11),
                  ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      'MRP: ₹${item.defaultMrp.toStringAsFixed(0)}',
                      style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 12.5, color: _teal),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        item.defaultUnit,
                        style: GoogleFonts.outfit(color: _muted, fontSize: 10),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add_shopping_cart, color: _teal, size: 20),
            tooltip: 'Add this item',
            onPressed: () => _addSingleItemToInventory(item),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // BULK IMPORT LOGIC
  // ─────────────────────────────────────────────────────────────

  Future<void> _addSingleItemToInventory(UniversalProduct item) async {
    if (_seller == null) return;
    try {
      final docRef = FirebaseFirestore.instance
          .collection('sellers')
          .doc(_seller!.id)
          .collection('grocery_inventory')
          .doc(item.id);

      await docRef.set({
        'id': item.id,
        'name': item.name,
        'nameTamil': item.nameTamil,
        'category': item.category,
        'subCategory': item.subCategory,
        'unit': item.defaultUnit,
        'mrp': item.defaultMrp,
        'price': item.defaultMrp,
        'imageUrl': item.imageUrl,
        'barcode': item.barcode,
        'inStock': true,
        'isCustom': false,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✓ "${item.name}" added to your store!'),
          backgroundColor: _green,
          duration: const Duration(seconds: 1),
        ),
      );
    } catch (e) {
      debugPrint('[SellerGrocery] Error adding single item: $e');
    }
  }

  Future<void> _bulkAddSelected() async {
    if (_seller == null || _selectedCatalogIds.isEmpty) return;
    setState(() => _isBulkAdding = true);

    try {
      final batch = FirebaseFirestore.instance.batch();
      final catService = UniversalCatalogService.instance;
      final selectedItems = catService.allProducts
          .where((item) => _selectedCatalogIds.contains(item.id))
          .toList();

      for (final item in selectedItems) {
        final docRef = FirebaseFirestore.instance
            .collection('sellers')
            .doc(_seller!.id)
            .collection('grocery_inventory')
            .doc(item.id);

        batch.set(docRef, {
          'id': item.id,
          'name': item.name,
          'nameTamil': item.nameTamil,
          'category': item.category,
          'subCategory': item.subCategory,
          'unit': item.defaultUnit,
          'mrp': item.defaultMrp,
          'price': item.defaultMrp,
          'imageUrl': item.imageUrl,
          'barcode': item.barcode,
          'inStock': true,
          'isCustom': false,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      await batch.commit();

      if (!mounted) return;
      final count = selectedItems.length;
      setState(() {
        _selectedCatalogIds.clear();
        _isBulkAdding = false;
        _tabController.index = 0; // return to store inventory
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('🎉 Successfully imported $count products to your store!'),
          backgroundColor: _green,
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _isBulkAdding = false);
      debugPrint('[SellerGrocery] Bulk add error: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────
  // CUSTOM PRODUCT DIALOG WITH LIVE IMAGE URL PREVIEW
  // ─────────────────────────────────────────────────────────────

  void _openAddCustomProductDialog() {
    final nameCtrl = TextEditingController();
    final tamilCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final mrpCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: '1 pc');
    final imgUrlCtrl = TextEditingController();
    String selectedCat = 'General';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final previewUrl = imgUrlCtrl.text.trim();

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Add New Custom Product',
                      style: GoogleFonts.outfit(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        color: _text,
                      ),
                    ),
                    Text(
                      'Add local groceries or signature mobile accessories with Image URL',
                      style: GoogleFonts.outfit(color: _muted, fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Product Name (English) *',
                        hintText: 'e.g. Signature Fast Charger 65W',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: tamilCtrl,
                      decoration: InputDecoration(
                        labelText: 'Tamil Name (Optional)',
                        hintText: 'e.g. பாஸ்ட் சார்ஜர்',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Selling Price (₹) *',
                              hintText: 'e.g. 499',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: mrpCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'MRP (₹)',
                              hintText: 'e.g. 799',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: unitCtrl,
                            decoration: InputDecoration(
                              labelText: 'Unit',
                              hintText: '1 pc / 1 kg',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Image URL with Live Preview
                    Text(
                      'Product Image (Paste Google Image URL / Web Link)',
                      style: GoogleFonts.outfit(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: _text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: imgUrlCtrl,
                      onChanged: (_) => setSheetState(() {}),
                      decoration: InputDecoration(
                        hintText: 'https://images.google.com/... or web URL',
                        prefixIcon: const Icon(Icons.link, color: _teal),
                        suffixIcon: previewUrl.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 16),
                                onPressed: () {
                                  imgUrlCtrl.clear();
                                  setSheetState(() {});
                                },
                              )
                            : null,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Live Preview Widget
                    if (previewUrl.isNotEmpty) ...[
                      Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              width: 70,
                              height: 70,
                              child: CachedNetworkImage(
                                imageUrl: previewUrl,
                                fit: BoxFit.cover,
                                placeholder: (_, __) => Container(
                                  color: Colors.grey.shade100,
                                  child: const Center(
                                    child: CircularProgressIndicator(strokeWidth: 2, color: _teal),
                                  ),
                                ),
                                errorWidget: (_, __, ___) => Container(
                                  color: Colors.red.shade50,
                                  child: const Center(
                                    child: Icon(Icons.broken_image, color: _red),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '✓ Image Preview Loaded',
                                  style: GoogleFonts.outfit(
                                    color: _green,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                                Text(
                                  'This photo will be displayed to customers in your storefront.',
                                  style: GoogleFonts.outfit(color: _muted, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.image_search_rounded, color: _muted, size: 28),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Paste any Google or internet image link above to instantly preview and save.',
                                style: GoogleFonts.outfit(color: _muted, fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _teal,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: () async {
                          final name = nameCtrl.text.trim();
                          final price = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
                          final mrp = double.tryParse(mrpCtrl.text.trim()) ?? price;
                          final unit = unitCtrl.text.trim();
                          final url = imgUrlCtrl.text.trim();

                          if (name.isEmpty || price <= 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Please enter valid product name & price')),
                            );
                            return;
                          }

                          final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
                          await FirebaseFirestore.instance
                              .collection('sellers')
                              .doc(_seller!.id)
                              .collection('grocery_inventory')
                              .doc(id)
                              .set({
                            'id': id,
                            'name': name,
                            'nameTamil': tamilCtrl.text.trim(),
                            'category': selectedCat,
                            'subCategory': 'Custom',
                            'unit': unit.isEmpty ? '1 pc' : unit,
                            'mrp': mrp,
                            'price': price,
                            'imageUrl': url,
                            'barcode': '',
                            'inStock': true,
                            'isCustom': true,
                            'updatedAt': FieldValue.serverTimestamp(),
                          });

                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('✓ Custom product "$name" added to store!'),
                              backgroundColor: _green,
                            ),
                          );
                        },
                        child: Text(
                          'Save & Add to Store',
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openEditPriceDialog(String docId, String name, double price, double mrp, String unit) {
    final priceCtrl = TextEditingController(text: price.toStringAsFixed(0));
    final mrpCtrl = TextEditingController(text: mrp.toStringAsFixed(0));
    final unitCtrl = TextEditingController(text: unit);

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Price: $name', style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: priceCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Selling Price (₹)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: mrpCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'MRP (₹)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: unitCtrl,
              decoration: const InputDecoration(labelText: 'Unit (e.g. 1 kg / 500g)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _teal),
            onPressed: () async {
              final newPrice = double.tryParse(priceCtrl.text.trim()) ?? price;
              final newMrp = double.tryParse(mrpCtrl.text.trim()) ?? mrp;
              final newUnit = unitCtrl.text.trim();

              await FirebaseFirestore.instance
                  .collection('sellers')
                  .doc(_seller!.id)
                  .collection('grocery_inventory')
                  .doc(docId)
                  .update({
                'price': newPrice,
                'mrp': newMrp,
                'unit': newUnit.isNotEmpty ? newUnit : unit,
                'updatedAt': FieldValue.serverTimestamp(),
              });
              Navigator.pop(ctx);
            },
            child: const Text('Save Changes', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
