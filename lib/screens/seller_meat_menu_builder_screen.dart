// ================================================================
// SellerMeatMenuBuilderScreen — the meat seller's app root.
// ================================================================
// NEW (Sep 2026 — Meat ordering flow). Unlike custom_hotels (where
// the menu builder is an ADDITION reached from an already-built
// SellerDashboardScreen), a Meat Shop seller's whole business IS this
// menu — seller_dashboard_screen.dart's root router
// (businessVertical == 'meat') pushReplacements straight here, same
// as it already does for 'grocery'/'electronics'/'mobile'. So this
// screen carries its own PopScope + AppMinimizer (mirrors
// seller_grocery_dashboard_screen.dart's FIX note) and its own
// sign-out action, in addition to the item-CRUD UI mirrored from
// seller_custom_hotel_builder_screen.dart.
//
// Talks ONLY to MeatShopService / the `meat_shops` collection — never
// touches `sellers/{uid}/menu_items` or any other vertical's data.
import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;

import '../services/app_minimizer_service.dart';
import '../services/session_service.dart';
import '../services/auth_service.dart';
import '../services/cloudinary_upload_service.dart';
import '../services/food_seller_service.dart';
import '../services/meat_shop_service.dart';
import '../services/theme_context_extensions.dart';
import '../widgets/meat_image.dart';

const Color _red = Color(0xFFD64545);

const String _kCopyImageHint =
    'On the image: right-click / long-press → "Copy image address"';
const String _kShortLinkHelp =
    'That is a share link, not an image. Open the image, then use "Copy image address" and paste that.';

const List<String> kMeatUnits = ['kg', '500g', '250g', 'piece'];

class SellerMeatMenuBuilderScreen extends StatefulWidget {
  const SellerMeatMenuBuilderScreen({super.key});

  @override
  State<SellerMeatMenuBuilderScreen> createState() =>
      _SellerMeatMenuBuilderScreenState();
}

class _SellerMeatMenuBuilderScreenState
    extends State<SellerMeatMenuBuilderScreen> {
  final MeatShopService _service = MeatShopService();
  bool _ensuring = true;
  String _sellerId = '';

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    _sellerId = user?.uid ?? '';
    unawaited(_ensureShop(user));
  }

  // FIX: the shop name shown to customers used to be the Google account
  // display name (e.g. the owner's personal name). It now comes from the
  // name the seller typed at registration (sellers/{uid}.name).
  Future<void> _ensureShop(User? user) async {
    try {
      final phone =
          await AuthService().resolveSellerPhone(_sellerId, user: user);
      final seller = await FoodSellerService().getSeller(_sellerId);
      final registeredName = seller?.name.trim() ?? '';
      await _service.ensureShopDoc(
        sellerId: _sellerId,
        shopName: registeredName.isNotEmpty
            ? registeredName
            : (user?.displayName ?? 'Meat Shop'),
        sellerPhone: phone,
      );
    } finally {
      if (mounted) setState(() => _ensuring = false);
    }
  }

  Future<void> _openShopProfileEditor(Map<String, dynamic> shopData) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _ShopProfileSheet(
          sellerId: _sellerId, service: _service, shopData: shopData),
    );
  }

  // Same "hard-close on back-press" bug class fixed in
  // seller_grocery_dashboard_screen.dart — this screen is a
  // pushReplacement app-root destination with no PopScope of its own
  // otherwise, so a back-press would fall through to Flutter's default
  // (instant SystemNavigator.pop()) instead of minimizing.
  void _handleBackPress() {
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

  Future<void> _openItemEditor({MeatShopItem? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _ItemEditorSheet(
        sellerId: _sellerId,
        service: _service,
        existing: existing,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackPress();
      },
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_ensuring) {
      return Scaffold(
          backgroundColor: context.colors.background,
          body: Center(child: CircularProgressIndicator(color: context.colors.accent)));
    }
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text('Meat Shop Menu',
            style:
                GoogleFonts.outfit(color: context.colors.appBarForeground, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            icon: Icon(Icons.logout_rounded, color: context.colors.mutedText),
            onPressed: () async {
              await SessionService().clearSession();
              if (context.mounted) {
                Navigator.of(context)
                    .pushNamedAndRemoveUntil('/', (route) => false);
              }
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.colors.accent,
        onPressed: _openItemEditor,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('Add Item', style: TextStyle(color: Colors.white)),
      ),
      body: Column(
        children: [
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _service.shopStream(_sellerId),
            builder: (context, snap) {
              final shopData = snap.data?.data() ?? const <String, dynamic>{};
              final isOpen = shopData['isOpen'] as bool? ?? false;
              final logoUrl = (shopData['logoUrl'] as String?)?.trim() ?? '';
              final meatTypes = ((shopData['meatTypes'] as List?) ?? const [])
                  .whereType<String>()
                  .toList();
              return Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: isOpen ? context.colors.accentSecondary : context.colors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          isOpen
                              ? Icons.storefront_rounded
                              : Icons.storefront_outlined,
                          color: isOpen ? context.colors.accentSecondary : context.colors.mutedText,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            isOpen
                                ? 'Your Meat Shop is OPEN — visible to customers'
                                : 'Your Meat Shop is CLOSED',
                            style: GoogleFonts.outfit(
                                color: context.colors.text,
                                fontWeight: FontWeight.w600,
                                fontSize: 13),
                          ),
                        ),
                        Switch(
                          value: isOpen,
                          activeThumbColor: context.colors.accentSecondary,
                          onChanged: (v) => _service.setShopOpen(
                              sellerId: _sellerId, isOpen: v),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _openShopProfileEditor(shopData),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: MeatImage(logoUrl,
                                width: 48,
                                height: 48,
                                fallbackIcon: Icons.add_a_photo_outlined),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Shop photo & meat types',
                                  style: GoogleFonts.outfit(
                                      color: context.colors.text,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  meatTypes.isEmpty
                                      ? 'Tap to tell customers what you sell'
                                      : meatTypes.join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.outfit(
                                      color: context.colors.mutedText, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.edit_rounded,
                              color: context.colors.accent, size: 18),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _service.sellerItemsStream(_sellerId),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting &&
                    !snap.hasData) {
                  return Center(
                      child: CircularProgressIndicator(color: context.colors.accent));
                }
                final docs = snap.data?.docs ?? const [];
                if (docs.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Empty canvas — tap "Add Item" to build your meat menu.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 13),
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final item = MeatShopItem.fromDoc(docs[i]);
                    return _ItemCard(
                      item: item,
                      onTap: () => _openItemEditor(existing: item),
                      onToggleVisible: (v) => _service.setItemVisible(
                          sellerId: _sellerId, itemId: item.id, isVisible: v),
                      onDelete: () => _service.deleteItem(
                          sellerId: _sellerId, itemId: item.id),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard(
      {required this.item,
      required this.onTap,
      required this.onToggleVisible,
      required this.onDelete});
  final MeatShopItem item;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggleVisible;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.border)),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: MeatImage(item.photoUrl, width: 56, height: 56),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name.isEmpty ? '(untitled)' : item.name,
                    style: GoogleFonts.outfit(
                        color: context.colors.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '₹${item.price.toStringAsFixed(0)} / ${item.unit}${item.meatType.isNotEmpty ? '  ·  ${item.meatType}' : ''}',
                    style: GoogleFonts.outfit(color: context.colors.accentSecondary, fontSize: 12),
                  ),
                  if (item.description.isNotEmpty)
                    Text(
                      item.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 11),
                    ),
                ],
              ),
            ),
          ),
          Column(
            children: [
              Switch(
                  value: item.isVisible,
                  activeThumbColor: context.colors.accentSecondary,
                  onChanged: onToggleVisible),
              IconButton(
                icon: const Icon(Icons.delete_outline, color: _red, size: 18),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => AlertDialog(
                    backgroundColor: context.colors.surface,
                    title: Text('Delete item?',
                        style: TextStyle(color: context.colors.text)),
                    content: Text('Remove "${item.name}" permanently?',
                        style: TextStyle(color: context.colors.mutedText)),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel')),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          onDelete();
                        },
                        child:
                            const Text('Delete', style: TextStyle(color: _red)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ItemEditorSheet extends StatefulWidget {
  const _ItemEditorSheet(
      {required this.sellerId, required this.service, this.existing});
  final String sellerId;
  final MeatShopService service;
  final MeatShopItem? existing;

  @override
  State<_ItemEditorSheet> createState() => _ItemEditorSheetState();
}

class _ItemEditorSheetState extends State<_ItemEditorSheet> {
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _price = TextEditingController(
      text: widget.existing?.price.toStringAsFixed(0) ?? '');
  late final TextEditingController _desc =
      TextEditingController(text: widget.existing?.description ?? '');
  // NEW (Sep 2026 — Nizam: "image upload pandramari vendam, google
  // search panni link vachuklamamri panirlam, athan no image cost").
  // A pasted external image link (Google Images etc.) costs nothing —
  // no Cloudinary upload/storage/bandwidth quota spent. Uploading a
  // picked photo still works as a fallback for a seller with no link
  // handy; if BOTH are given, the freshly picked photo wins (it's the
  // more deliberate action).
  late final TextEditingController _photoUrlInput =
      TextEditingController(text: widget.existing?.photoUrl ?? '');
  late String _unit = widget.existing?.unit ?? kMeatUnits.first;
  late String _meatType = kMeatTypes.contains(widget.existing?.meatType)
      ? widget.existing!.meatType
      : kMeatTypes.first;
  bool _visible = true;
  String _photoUrl = '';
  Uint8List? _pickedBytes;
  bool _saving = false;
  bool _uploadingPhoto = false;

  @override
  void initState() {
    super.initState();
    _visible = widget.existing?.isVisible ?? true;
    _photoUrl = widget.existing?.photoUrl ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _desc.dispose();
    _photoUrlInput.dispose();
    super.dispose();
  }

  Uint8List? _compress(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      final size =
          decoded.width < decoded.height ? decoded.width : decoded.height;
      final squared = img.copyCrop(
        decoded,
        x: (decoded.width - size) ~/ 2,
        y: (decoded.height - size) ~/ 2,
        width: size,
        height: size,
      );
      final resized = squared.width > 800
          ? img.copyResize(squared, width: 800, height: 800)
          : squared;
      return Uint8List.fromList(img.encodeJpg(resized, quality: 85));
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickPhoto() async {
    final result = await FilePicker.platform
        .pickFiles(type: FileType.image, withData: true);
    final bytes = result?.files.single.bytes;
    if (bytes == null) return;
    setState(() => _pickedBytes = _compress(bytes) ?? bytes);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = double.tryParse(_price.text.trim()) ?? 0.0;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Item name is required.')));
      return;
    }
    setState(() => _saving = true);
    try {
      var photoUrl = _photoUrl;
      final pastedLink = normalizeImageLink(_photoUrlInput.text);
      if (_pickedBytes == null && isUnresolvableImageLink(pastedLink)) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(_kShortLinkHelp)));
        setState(() => _saving = false);
        return;
      }
      if (_pickedBytes != null) {
        setState(() => _uploadingPhoto = true);
        photoUrl = await CloudinaryUploadService().uploadImageBytes(
          _pickedBytes!,
          fileName:
              'meat_shop_${widget.sellerId}_${DateTime.now().millisecondsSinceEpoch}.jpg',
          folder: 'meat_shops',
          targetBytes: 100 * 1024,
        );
        setState(() => _uploadingPhoto = false);
      } else if (pastedLink.isNotEmpty) {
        // Zero upload cost — used exactly as given, no Cloudinary spend.
        photoUrl = pastedLink;
      }
      await widget.service.saveItem(
        sellerId: widget.sellerId,
        item: MeatShopItem(
          id: widget.existing?.id ?? '',
          name: name,
          unit: _unit,
          price: price,
          description: _desc.text.trim(),
          photoUrl: photoUrl,
          isVisible: _visible,
          meatType: _meatType,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save item: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          left: 16,
          right: 16,
          top: 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existing == null ? 'Add Item' : 'Edit Item',
              style: GoogleFonts.outfit(
                  color: context.colors.text, fontWeight: FontWeight.w700, fontSize: 16),
            ),
            const SizedBox(height: 14),
            AnimatedBuilder(
              animation: _photoUrlInput,
              builder: (context, _) {
                final pastedLink = _photoUrlInput.text.trim();
                Widget preview;
                if (_pickedBytes != null) {
                  preview = Image.memory(_pickedBytes!,
                      width: double.infinity, height: 140, fit: BoxFit.cover);
                } else if (pastedLink.isNotEmpty) {
                  preview = MeatImage(pastedLink,
                      width: double.infinity, height: 140);
                } else if (_photoUrl.isNotEmpty) {
                  preview =
                      MeatImage(_photoUrl, width: double.infinity, height: 140);
                } else {
                  preview = Container(
                    width: double.infinity,
                    height: 140,
                    color: context.colors.surface,
                    child: Center(
                        child: Icon(Icons.add_a_photo_outlined,
                            color: context.colors.mutedText, size: 32)),
                  );
                }
                return ClipRRect(
                    borderRadius: BorderRadius.circular(12), child: preview);
              },
            ),
            const SizedBox(height: 10),
            // Zero-cost path: paste a ready image link (e.g. from Google
            // Images) instead of uploading — see _save()'s priority order.
            TextField(
              controller: _photoUrlInput,
              style: TextStyle(color: context.colors.text, fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Paste an image link (optional, no upload cost)',
                helperText: _kCopyImageHint,
                helperMaxLines: 2,
                labelStyle: TextStyle(color: context.colors.mutedText, fontSize: 12.5),
                prefixIcon: Icon(Icons.link_rounded, color: context.colors.mutedText, size: 18),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _pickPhoto,
                icon: Icon(Icons.upload_rounded, size: 16, color: context.colors.accent),
                label: Text(
                  _pickedBytes != null
                      ? 'Photo selected — tap to change'
                      : 'Or upload a photo instead',
                  style: GoogleFonts.outfit(
                      color: context.colors.accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<String>(
              initialValue: _meatType,
              decoration: InputDecoration(
                  labelText: 'Meat type', labelStyle: TextStyle(color: context.colors.mutedText)),
              items: kMeatTypes
                  .map((t) => DropdownMenuItem(
                      value: t,
                      child: Text(t, style: TextStyle(color: context.colors.text))))
                  .toList(),
              onChanged: (v) => setState(() => _meatType = v ?? _meatType),
            ),
            TextField(
              controller: _name,
              style: TextStyle(color: context.colors.text),
              decoration: InputDecoration(
                  labelText: 'Item Name (e.g. Beef Curry Cut)',
                  labelStyle: TextStyle(color: context.colors.mutedText)),
            ),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _price,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(color: context.colors.text),
                    decoration: InputDecoration(
                        labelText: 'Price (₹)',
                        labelStyle: TextStyle(color: context.colors.mutedText)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _unit,
                    decoration: InputDecoration(
                        labelText: 'Per', labelStyle: TextStyle(color: context.colors.mutedText)),
                    items: kMeatUnits
                        .map((u) => DropdownMenuItem(
                            value: u,
                            child:
                                Text(u, style: TextStyle(color: context.colors.text))))
                        .toList(),
                    onChanged: (v) => setState(() => _unit = v ?? _unit),
                  ),
                ),
              ],
            ),
            TextField(
              controller: _desc,
              maxLines: 2,
              style: TextStyle(color: context.colors.text),
              decoration: InputDecoration(
                  labelText: 'Description',
                  labelStyle: TextStyle(color: context.colors.mutedText)),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('Visible to customers',
                    style: GoogleFonts.outfit(color: context.colors.text, fontSize: 13)),
                const Spacer(),
                Switch(
                    value: _visible,
                    activeThumbColor: context.colors.accentSecondary,
                    onChanged: (v) => setState(() => _visible = v)),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: context.colors.accent,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving
                      ? (_uploadingPhoto ? 'Uploading photo...' : 'Saving...')
                      : 'Save Item',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700),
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

// Shop photo (pasted link — zero upload cost) + which meat types the
// shop sells. Both show on the customer's shop list and shop page.
class _ShopProfileSheet extends StatefulWidget {
  const _ShopProfileSheet(
      {required this.sellerId, required this.service, required this.shopData});
  final String sellerId;
  final MeatShopService service;
  final Map<String, dynamic> shopData;

  @override
  State<_ShopProfileSheet> createState() => _ShopProfileSheetState();
}

class _ShopProfileSheetState extends State<_ShopProfileSheet> {
  late final TextEditingController _logo = TextEditingController(
      text: (widget.shopData['logoUrl'] as String?)?.trim() ?? '');
  late final Set<String> _types =
      ((widget.shopData['meatTypes'] as List?) ?? const [])
          .whereType<String>()
          .toSet();
  bool _saving = false;

  @override
  void dispose() {
    _logo.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (isUnresolvableImageLink(_logo.text)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(_kShortLinkHelp)));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.service.setShopProfile(
        sellerId: widget.sellerId,
        logoUrl: normalizeImageLink(_logo.text),
        meatTypes: kMeatTypes.where(_types.contains).toList(),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          left: 16,
          right: 16,
          top: 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Shop photo & meat types',
              style: GoogleFonts.outfit(
                  color: context.colors.text, fontWeight: FontWeight.w700, fontSize: 16),
            ),
            const SizedBox(height: 14),
            AnimatedBuilder(
              animation: _logo,
              builder: (context, _) => ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: MeatImage(_logo.text,
                    width: double.infinity,
                    height: 140,
                    fallbackIcon: Icons.storefront_rounded),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _logo,
              style: TextStyle(color: context.colors.text, fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Shop photo link (paste from Google Images etc.)',
                helperText: _kCopyImageHint,
                helperMaxLines: 2,
                labelStyle: TextStyle(color: context.colors.mutedText, fontSize: 12.5),
                prefixIcon: Icon(Icons.link_rounded, color: context.colors.mutedText, size: 18),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'What meat do you sell?',
              style: GoogleFonts.outfit(
                  color: context.colors.text, fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kMeatTypes
                  .map(
                    (t) => FilterChip(
                      label: Text(t),
                      selected: _types.contains(t),
                      selectedColor: context.colors.accentSecondary.withValues(alpha: 0.3),
                      checkmarkColor: context.colors.accent,
                      onSelected: (on) =>
                          setState(() => on ? _types.add(t) : _types.remove(t)),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: context.colors.accent,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving ? 'Saving...' : 'Save',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700),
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
