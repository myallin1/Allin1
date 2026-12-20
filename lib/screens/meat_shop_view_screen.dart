// ================================================================
// MeatShopViewScreen — customer-facing live menu + cart/checkout for
// one Meat Shop.
// ================================================================
// NEW (Sep 2026 — Meat ordering flow). Mirrors
// custom_hotel_view_screen.dart's proven menu-browse + in-memory cart
// + checkout-sheet pattern exactly, swapped onto MeatShopService/
// MeatShopItem.
//
// ISOLATION: placing an order here writes to its OWN `meat_orders`
// Firestore collection (MeatShopService.placeOrder) — never the
// legacy `orders`/grocery/custom-hotel/custom-food collections. Admin/
// Hero dispatch visibility is achieved by additionally calling the
// EXISTING, UNMODIFIED ServiceRequestService.createServiceRequest with
// requestType 'meat_order' — same shared dispatch utility
// custom_hotel_view_screen.dart already uses for 'custom_hotel_order'.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

// GUEST MODE (Aug 11 2026 precedent): requireRealAuth() guard on submit.
import '../services/auth_prompt_service.dart';
import '../services/auth_service.dart';
import '../services/meat_shop_service.dart';
import '../services/service_request_service.dart';
import '../services/theme_context_extensions.dart';
import '../widgets/location_capture_field.dart';
import '../widgets/meat_image.dart';

class MeatShopViewScreen extends StatefulWidget {
  const MeatShopViewScreen({required this.shopId, required this.shopName, super.key});
  final String shopId;
  final String shopName;

  @override
  State<MeatShopViewScreen> createState() => _MeatShopViewScreenState();
}

class _MeatShopViewScreenState extends State<MeatShopViewScreen> {
  final MeatShopService _service = MeatShopService();
  // itemId -> quantity (of the item's own unit — e.g. "2" means 2 kg
  // if the item's unit is 'kg'). Item details are re-read from the
  // live stream when building the checkout summary, so the cart never
  // holds stale price/name copies if the seller edits an item
  // mid-session.
  final Map<String, int> _cart = {};

  void _addToCart(String itemId) {
    setState(() => _cart[itemId] = (_cart[itemId] ?? 0) + 1);
  }

  void _removeFromCart(String itemId) {
    setState(() {
      final current = _cart[itemId] ?? 0;
      if (current <= 1) {
        _cart.remove(itemId);
      } else {
        _cart[itemId] = current - 1;
      }
    });
  }

  Future<void> _callShop(String phone) async {
    final digits = phone.replaceAll(RegExp('[^0-9+]'), '');
    if (digits.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No phone number on file for this shop')),
      );
      return;
    }
    final url = Uri.parse('tel:$digits');
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open phone dialer')),
      );
    }
  }

  Future<void> _openCheckout(List<MeatShopItem> allItems) async {
    final cartItems = allItems.where((i) => _cart.containsKey(i.id)).toList();
    if (cartItems.isEmpty) return;
    final placed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _CheckoutSheet(
        shopId: widget.shopId,
        shopName: widget.shopName,
        cartItems: cartItems,
        quantities: Map<String, int>.from(_cart),
        service: _service,
        onQuantityChanged: (itemId, qty) {
          setState(() {
            if (qty <= 0) {
              _cart.remove(itemId);
            } else {
              _cart[itemId] = qty;
            }
          });
        },
      ),
    );
    if ((placed ?? false) && mounted) {
      setState(_cart.clear);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        elevation: 0,
        iconTheme: IconThemeData(color: context.colors.appBarForeground),
        title: Text(
          widget.shopName,
          style: GoogleFonts.outfit(color: context.colors.appBarForeground, fontWeight: FontWeight.w800, fontSize: 17),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _service.shopStream(widget.shopId),
            builder: (context, snap) {
              final phone = (snap.data?.data()?['phoneNumber'] as String?)?.trim() ?? '';
              if (phone.isEmpty) return const SizedBox.shrink();
              return IconButton(
                icon: Icon(Icons.call_rounded, color: context.colors.accent),
                tooltip: 'Call shop',
                onPressed: () => _callShop(phone),
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _service.shopStream(widget.shopId),
        builder: (context, shopSnap) {
          final isOpen = shopSnap.data?.data()?['isOpen'] as bool? ?? false;
          if (shopSnap.hasData && !isOpen) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.storefront_outlined, color: context.colors.mutedText, size: 40),
                    const SizedBox(height: 12),
                    Text('This shop just closed.', style: GoogleFonts.outfit(color: context.colors.text, fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('Please check back later.', style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 12)),
                  ],
                ),
              ),
            );
          }
          final shopData = shopSnap.data?.data() ?? const <String, dynamic>{};
          final logoUrl = (shopData['logoUrl'] as String?)?.trim() ?? '';
          final meatTypes = ((shopData['meatTypes'] as List?) ?? const []).whereType<String>().toList();
          return StreamBuilder<List<MeatShopItem>>(
            stream: _service.visibleItemsStream(widget.shopId),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Could not load the menu. Please try again.\n${snap.error}',
                        textAlign: TextAlign.center, style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 12.5),),
                  ),
                );
              }
              final items = snap.data ?? const <MeatShopItem>[];
              final header = _ShopHeader(shopName: widget.shopName, logoUrl: logoUrl, meatTypes: meatTypes);
              if (items.isEmpty) {
                return Column(
                  children: [
                    header,
                    Expanded(
                      child: Center(
                        child: Text('No items available right now.', style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 13)),
                      ),
                    ),
                  ],
                );
              }
              // An item removed from the live menu (deleted, or toggled
              // invisible) while it's sitting in the cart must drop out
              // of the cart too.
              final visibleIds = items.map((i) => i.id).toSet();
              _cart.removeWhere((id, _) => !visibleIds.contains(id));

              final cartCount = _cart.values.fold<int>(0, (a, b) => a + b);
              final cartTotal = items
                  .where((i) => _cart.containsKey(i.id))
                  .fold<double>(0, (total, i) => total + i.price * (_cart[i.id] ?? 0));

              return Stack(
                children: [
                  ListView.builder(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, cartCount > 0 ? 90 : 16),
                    itemCount: items.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) return header;
                      final item = items[index - 1];
                      final qty = _cart[item.id] ?? 0;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: context.colors.surface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.1),
                                    blurRadius: 12,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: MeatImage(item.photoUrl, width: 80, height: 80),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (item.meatType.isNotEmpty)
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFCB2D3E).withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(item.meatType,
                                          style: GoogleFonts.outfit(color: const Color(0xFFCB2D3E), fontSize: 10.5, fontWeight: FontWeight.w700),),
                                    ),
                                  Text(item.name, style: GoogleFonts.outfit(color: context.colors.text, fontWeight: FontWeight.w800, fontSize: 14)),
                                  const SizedBox(height: 2),
                                  Text('₹${item.price.toStringAsFixed(0)} / ${item.unit}',
                                      style: GoogleFonts.outfit(color: context.colors.accentSecondary, fontWeight: FontWeight.w700, fontSize: 12.5),),
                                  if (item.description.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(item.description, style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 11.5)),
                                  ],
                                ],
                              ),
                            ),
                            if (qty == 0) OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      side: BorderSide(color: context.colors.accent),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    onPressed: () => _addToCart(item.id),
                                    child: Text('Add', style: TextStyle(color: context.colors.accent, fontWeight: FontWeight.w700)),
                                  ) else Row(
                                    children: [
                                      IconButton(
                                        icon: Icon(Icons.remove_circle_outline, color: context.colors.accent, size: 20),
                                        onPressed: () => _removeFromCart(item.id),
                                      ),
                                      Text('$qty', style: GoogleFonts.outfit(color: context.colors.text, fontWeight: FontWeight.w700)),
                                      IconButton(
                                        icon: Icon(Icons.add_circle_outline, color: context.colors.accent, size: 20),
                                        onPressed: () => _addToCart(item.id),
                                      ),
                                    ],
                                  ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (cartCount > 0)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: SafeArea(
                        top: false,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: context.colors.accent,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: () => _openCheckout(items),
                          child: Text(
                            'View Cart ($cartCount) — ₹${cartTotal.toStringAsFixed(0)}',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({
    required this.shopId,
    required this.shopName,
    required this.cartItems,
    required this.quantities,
    required this.service,
    required this.onQuantityChanged,
  });

  final String shopId;
  final String shopName;
  final List<MeatShopItem> cartItems;
  final Map<String, int> quantities;
  final MeatShopService service;
  final void Function(String itemId, int qty) onQuantityChanged;

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  late final Map<String, int> _qty = Map<String, int>.from(widget.quantities);
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _addressCtrl = TextEditingController();
  bool _placing = false;
  // The customer already gave us their name and number at sign-up, so the
  // checkout shows them as a summary and only asks for the address. The
  // fields open up only when something is missing or the customer taps
  // Edit.
  bool _editContact = false;
  double? _deliveryLat;
  double? _deliveryLng;

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    _nameCtrl.text = user?.displayName ?? '';
    _phoneCtrl.text = user?.phoneNumber ?? '';
    if (user != null && !user.isAnonymous) {
      unawaited(_prefillFromProfile(user));
    }
  }

  Future<void> _prefillFromProfile(User user) async {
    try {
      final auth = AuthService();
      final profile = await auth.getUserData(user.uid);
      final phone = await auth.resolveCustomerPhone(user);
      if (!mounted) return;
      final profileName = ((profile?['username'] ?? profile?['name']) as String?)?.trim() ?? '';
      setState(() {
        if (_nameCtrl.text.trim().isEmpty && profileName.isNotEmpty) _nameCtrl.text = profileName;
        if (_phoneCtrl.text.trim().isEmpty && phone.isNotEmpty) _phoneCtrl.text = phone;
      });
    } catch (e) {
      debugPrint('[MeatCheckout] profile prefill failed: $e');
    }
  }

  bool get _hasContact => _nameCtrl.text.trim().isNotEmpty && _phoneCtrl.text.trim().isNotEmpty;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  double get _total => widget.cartItems.fold<double>(0, (total, i) => total + i.price * (_qty[i.id] ?? 0));

  Future<void> _placeOrder() async {
    final address = _addressCtrl.text.trim();
    if (address.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter a delivery address.')));
      return;
    }
    final activeItems = widget.cartItems.where((i) => (_qty[i.id] ?? 0) > 0).toList();
    if (activeItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your cart is empty.')));
      return;
    }
    // GUEST MODE precedent (see custom_hotel_view_screen.dart): guard
    // after address + cart validation, before the currentUser read.
    if (!await requireRealAuth(
      context,
      reason: 'Sign in and this shop will start your order',
    )) {
      return;
    }
    if (!mounted) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      showSignInRequiredSnack(context, message: 'Sign in to place your order');
      return;
    }

    setState(() => _placing = true);
    try {
      final itemsPayload = activeItems
          .map((i) => {
                'itemId': i.id,
                'name': i.name,
                'unit': i.unit,
                'meatType': i.meatType,
                'price': i.price,
                'quantity': _qty[i.id] ?? 0,
              },)
          .toList();
      final customerName = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : (user.displayName ?? 'Customer');
      final customerPhone = _phoneCtrl.text.trim().isNotEmpty
          ? _phoneCtrl.text.trim()
          : await AuthService().resolveCustomerPhone(user);

      // Step 1 — the definitive order/receipt record, in its own
      // isolated collection.
      final orderId = await widget.service.placeOrder(
        sellerId: widget.shopId,
        shopName: widget.shopName,
        items: itemsPayload,
        totalAmount: _total,
        customerId: user.uid,
        customerName: customerName,
        customerPhone: customerPhone,
        deliveryAddress: address,
      );

      // Step 2 — Admin/Hero dispatch visibility: reuse the EXISTING
      // shared dispatch utility as-is, same call shape
      // custom_hotel_view_screen.dart uses for 'custom_hotel_order'.
      final requestId = await ServiceRequestService().createServiceRequest(
        deferBroadcast: true,
        requestType: 'meat_order',
        customerId: user.uid,
        customerName: customerName,
        customerPhone: customerPhone,
        details: {
          'sellerId': widget.shopId,
          'shopName': widget.shopName,
          'meatOrderId': orderId,
          'items': itemsPayload,
          'deliveryAddress': address,
          if (_deliveryLat != null) 'locationLat': _deliveryLat,
          if (_deliveryLng != null) 'locationLng': _deliveryLng,
          'totalAmount': _total,
        },
      );
      await widget.service.linkServiceRequest(orderId: orderId, serviceRequestId: requestId);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order placed! The shop and a delivery hero will be notified.')),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not place order: $e')));
      }
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom, left: 16, right: 16, top: 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Review Order', style: GoogleFonts.outfit(color: context.colors.text, fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 4),
            Text(widget.shopName, style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 12.5)),
            const SizedBox(height: 12),
            ...widget.cartItems.map((item) {
              final qty = _qty[item.id] ?? 0;
              if (qty <= 0) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('${item.name} x$qty ${item.unit}', style: GoogleFonts.outfit(color: context.colors.text, fontSize: 13)),
                    ),
                    Text('₹${(item.price * qty).toStringAsFixed(0)}',
                        style: GoogleFonts.outfit(color: context.colors.text, fontWeight: FontWeight.w700, fontSize: 13),),
                    IconButton(
                      icon: Icon(Icons.remove_circle_outline, color: context.colors.accent, size: 18),
                      onPressed: () => setState(() {
                        final next = qty - 1;
                        _qty[item.id] = next;
                        widget.onQuantityChanged(item.id, next);
                      }),
                    ),
                    IconButton(
                      icon: Icon(Icons.add_circle_outline, color: context.colors.accent, size: 18),
                      onPressed: () => setState(() {
                        final next = qty + 1;
                        _qty[item.id] = next;
                        widget.onQuantityChanged(item.id, next);
                      }),
                    ),
                  ],
                ),
              );
            }),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Total', style: GoogleFonts.outfit(color: context.colors.text, fontWeight: FontWeight.w800, fontSize: 15)),
                Text('₹${_total.toStringAsFixed(0)}', style: GoogleFonts.outfit(color: context.colors.accentSecondary, fontWeight: FontWeight.w800, fontSize: 15)),
              ],
            ),
            const SizedBox(height: 14),
            if (_hasContact && !_editContact)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: context.colors.subtleFill, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    Icon(Icons.person_rounded, color: context.colors.accent, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('${_nameCtrl.text.trim()}  ·  ${_phoneCtrl.text.trim()}',
                          style: GoogleFonts.outfit(color: context.colors.text, fontWeight: FontWeight.w600, fontSize: 13),),
                    ),
                    TextButton(onPressed: () => setState(() => _editContact = true), child: const Text('Edit')),
                  ],
                ),
              )
            else ...[
              TextField(
                controller: _nameCtrl,
                style: TextStyle(color: context.colors.text),
                decoration: InputDecoration(labelText: 'Your Name', labelStyle: TextStyle(color: context.colors.mutedText)),
              ),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                style: TextStyle(color: context.colors.text),
                decoration: InputDecoration(labelText: 'Phone Number', labelStyle: TextStyle(color: context.colors.mutedText)),
              ),
            ],
            const SizedBox(height: 12),
            Text('Delivery location', style: GoogleFonts.outfit(color: context.colors.text, fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 8),
            LocationCaptureField(
              addressController: _addressCtrl,
              pickerTitle: 'Pin your delivery location',
              onLocationPicked: (lat, lng) {
                _deliveryLat = lat;
                _deliveryLng = lng;
              },
            ),
            TextField(
              controller: _addressCtrl,
              maxLines: 2,
              style: TextStyle(color: context.colors.text),
              decoration: InputDecoration(
                labelText: 'Delivery Address (door no, street, landmark)',
                labelStyle: TextStyle(color: context.colors.mutedText),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: context.colors.accent, padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _placing ? null : _placeOrder,
                child: Text(
                  _placing ? 'Placing Order...' : 'Place Order',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

// Shop banner at the top of the menu: the seller's shop photo and the
// meat types they sell, so the customer knows what the shop stocks
// before scrolling.
class _ShopHeader extends StatelessWidget {
  const _ShopHeader({required this.shopName, required this.logoUrl, required this.meatTypes});

  final String shopName;
  final String logoUrl;
  final List<String> meatTypes;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 8, 0, 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.colors.accent, context.colors.accentSecondary],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: MeatImage(logoUrl, width: 72, height: 72, fallbackIcon: Icons.storefront_rounded),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(shopName, style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                const SizedBox(height: 6),
                if (meatTypes.isEmpty)
                  Text('Fresh cuts, delivered',
                      style: GoogleFonts.outfit(color: Colors.white.withValues(alpha: 0.9), fontSize: 12.5),)
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: meatTypes
                        .map((t) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(t,
                                  style: GoogleFonts.outfit(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),),
                            ),)
                        .toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
