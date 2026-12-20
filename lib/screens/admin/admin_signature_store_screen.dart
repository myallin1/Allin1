// ================================================================
// Admin › Signature Allin1 store
// ================================================================
// One place to run the Mobile Hub store: incoming orders, the product
// catalog (with photo + YouTube video), the store's offer banners and
// checkout promo codes. Everything writes through SignatureMobileService
// so the customer screens and this screen can never disagree on shape.
// ================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/food_models.dart';
import '../../models/mobile_models.dart';
import '../../models/signature_mobile_models.dart';
import '../../services/cloudinary_upload_service.dart';
import '../../services/food_seller_service.dart';
import '../../services/mobile_listing_service.dart';
import '../../services/signature_mobile_service.dart';
import '../../widgets/cached_cloud_image.dart';
import '../../widgets/menu_photo_pick_crop.dart';
import '../../widgets/video_link_field.dart';
import '../seller_mobile_listing_editor.dart';
import 'admin_service_requests_screen.dart';

const Color _bg = Color(0xFF0F0B14);
const Color _surface = Color(0xFF1B1524);
const Color _field = Color(0xFF241C30);
const Color _text = Colors.white;
const Color _muted = Color(0xFF9A8FB0);
const Color _pink = Color(0xFFFF4FA3);
const Color _green = Color(0xFF10B981);
const Color _amber = Color(0xFFF59E0B);
const Color _red = Color(0xFFEF4444);

SignatureMobileService get _svc => SignatureMobileService.instance;

class AdminSignatureStoreScreen extends StatelessWidget {
  const AdminSignatureStoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _surface,
          foregroundColor: _text,
          title: const Text(
            'Signature Allin1 Store',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          bottom: const TabBar(
            isScrollable: true,
            indicatorColor: _pink,
            labelColor: _pink,
            unselectedLabelColor: _muted,
            tabs: [
              Tab(icon: Icon(Icons.receipt_long_rounded), text: 'Orders'),
              Tab(icon: Icon(Icons.phone_iphone_rounded), text: 'Products'),
              Tab(icon: Icon(Icons.campaign_rounded), text: 'Offers'),
              Tab(icon: Icon(Icons.local_offer_rounded), text: 'Promo codes'),
              Tab(icon: Icon(Icons.storefront_rounded), text: 'Mobile Sellers'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _OrdersTab(),
            _ProductsTab(),
            _OffersTab(),
            _PromosTab(),
            _MobileSellersTab(),
          ],
        ),
      ),
    );
  }
}

// ── Shared bits ──────────────────────────────────────────────────

void _toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), backgroundColor: error ? _red : _green),
  );
}

Widget _empty(IconData icon, String text, {Widget? action}) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _muted, size: 48),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted, fontSize: 13),
          ),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    ),
  );
}

InputDecoration _dec(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: _muted),
      hintStyle: TextStyle(color: _muted.withValues(alpha: 0.6)),
      filled: true,
      fillColor: _field,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _pink),
      ),
    );

Widget _tf(TextEditingController c, String label,
    {String? hint, TextInputType? keyboard, int maxLines = 1}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      keyboardType: keyboard,
      maxLines: maxLines,
      style: const TextStyle(color: _text),
      decoration: _dec(label, hint: hint),
    ),
  );
}

double? _num(TextEditingController c) =>
    double.tryParse(c.text.trim().replaceAll(',', ''));

String? _opt(TextEditingController c) {
  final t = c.text.trim();
  return t.isEmpty ? null : t;
}

Future<T?> _editorSheet<T>(BuildContext context, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: child,
    ),
  );
}

/// Picks + compresses a photo and uploads it, returning the URL.
Future<String?> _uploadPhoto(BuildContext context, String folder) async {
  final picked = await pickAndCropMenuPhoto(context, askShape: false);
  if (picked == null) return null;
  try {
    final url = await CloudinaryUploadService().uploadImageBytes(
      picked.bytes,
      fileName: '${folder}_${DateTime.now().millisecondsSinceEpoch}.jpg',
      folder: folder,
      targetBytes: 150 * 1024,
    );
    return url.trim().isEmpty ? null : url;
  } catch (e) {
    if (context.mounted) _toast(context, 'Upload failed: $e', error: true);
    return null;
  }
}

class _PhotoUrlField extends StatefulWidget {
  const _PhotoUrlField({required this.controller, required this.folder});

  final TextEditingController controller;
  final String folder;

  @override
  State<_PhotoUrlField> createState() => _PhotoUrlFieldState();
}

class _PhotoUrlFieldState extends State<_PhotoUrlField> {
  bool _uploading = false;

  @override
  Widget build(BuildContext context) {
    final url = widget.controller.text.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 64,
              height: 64,
              color: _field,
              child: url.isEmpty
                  ? const Icon(Icons.image_outlined, color: _muted)
                  : CachedCloudImage(url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.broken_image_outlined, color: _red)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: widget.controller,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(color: _text, fontSize: 12),
              decoration: _dec('Image URL', hint: 'Paste a link or upload'),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            style: IconButton.styleFrom(backgroundColor: _pink),
            tooltip: 'Upload photo',
            onPressed: _uploading
                ? null
                : () async {
                    setState(() => _uploading = true);
                    final u = await _uploadPhoto(context, widget.folder);
                    if (!mounted) return;
                    setState(() {
                      _uploading = false;
                      if (u != null) widget.controller.text = u;
                    });
                  },
            icon: _uploading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.upload_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

Widget _saveButton(bool saving, VoidCallback onPressed, String label) {
  return SizedBox(
    width: double.infinity,
    height: 50,
    child: ElevatedButton(
      onPressed: saving ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: _pink,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: saving
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white),
            )
          : Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
    ),
  );
}

Future<bool> _confirmDelete(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: _surface,
      title: Text('Delete $what?', style: const TextStyle(color: _text)),
      content:
          const Text('This cannot be undone.', style: TextStyle(color: _muted)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Delete', style: TextStyle(color: _red)),
        ),
      ],
    ),
  );
  return ok ?? false;
}

// ── Orders ───────────────────────────────────────────────────────

class _OrdersTab extends StatelessWidget {
  const _OrdersTab();

  Color _statusColor(SignatureOrderStatus s) => switch (s) {
        SignatureOrderStatus.placed => _amber,
        SignatureOrderStatus.confirmed => _pink,
        SignatureOrderStatus.dispatched => const Color(0xFF3B82F6),
        SignatureOrderStatus.delivered => _green,
        SignatureOrderStatus.cancelled => _red,
      };

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<SignatureOrder>>(
      stream: _svc.watchRecentOrders(),
      builder: (context, snap) {
        if (snap.hasError) {
          return _empty(
              Icons.error_outline, 'Could not load orders:\n${snap.error}');
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator(color: _pink));
        }
        final orders = snap.data!;
        if (orders.isEmpty) {
          return _empty(Icons.receipt_long_rounded, 'No store orders yet.');
        }
        return ListView.separated(
          padding: const EdgeInsets.all(14),
          itemCount: orders.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, i) {
            final o = orders[i];
            final c = _statusColor(o.status);
            final d = o.createdAt;
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _editOrder(context, o),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            o.items
                                .map(
                                    (it) => '${it.quantity}× ${it.productName}')
                                .join(', '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: _text, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(o.status.name.toUpperCase(),
                              style: TextStyle(
                                  color: c,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${o.customerName} · ${o.customerPhone}',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                    Text(
                      '₹${o.totalAmount.toStringAsFixed(0)} · ${o.paymentMethod.toUpperCase()} '
                      '(${o.paymentStatus})'
                      '${o.promoCode != null ? ' · ${o.promoCode} −₹${o.discount.toStringAsFixed(0)}' : ''}',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                    Text(
                      '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} · '
                      '${o.deliveryMode == SignatureDeliveryMode.storePickup ? 'Store pickup' : o.deliveryAddress}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 11),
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

  Future<void> _editOrder(BuildContext context, SignatureOrder o) async {
    await _editorSheet<void>(
      context,
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Order ${o.orderId}',
                  style: const TextStyle(
                      color: _text, fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              const Text('Set status',
                  style: TextStyle(color: _muted, fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in SignatureOrderStatus.values)
                    ChoiceChip(
                      label: Text(s.name),
                      selected: o.status == s,
                      selectedColor: _statusColor(s).withValues(alpha: 0.3),
                      onSelected: (_) async {
                        await _svc.updateOrderStatus(o.orderId, s);
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (o.paymentStatus != 'paid')
                _saveButton(false, () async {
                  await _svc.updateOrderStatus(o.orderId, o.status,
                      paymentStatus: 'paid');
                  if (context.mounted) Navigator.pop(context);
                }, 'Mark payment received'),
              const SizedBox(height: 14),
              Center(
                child: TextButton.icon(
                  onPressed: () async {
                    if (await _confirmDelete(context, 'order ${o.orderId}')) {
                      await _svc.deleteOrder(o.orderId);
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                  icon: const Icon(Icons.delete_outline, color: _red),
                  label: const Text('Delete Test Order',
                      style: TextStyle(color: _red)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Products ─────────────────────────────────────────────────────

class _ProductsTab extends StatefulWidget {
  const _ProductsTab();

  @override
  State<_ProductsTab> createState() => _ProductsTabState();
}

class _ProductsTabState extends State<_ProductsTab> {
  SignatureCategory? _filter;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _pink,
        onPressed: () => _ProductEditor.open(context, null),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('Product', style: TextStyle(color: Colors.white)),
      ),
      body: StreamBuilder<List<SignatureProduct>>(
        stream: _svc.watchAllProducts(),
        builder: (context, snap) {
          if (snap.hasError) {
            return _empty(
                Icons.error_outline, 'Could not load:\n${snap.error}');
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator(color: _pink));
          }
          final allProducts = snap.data!;
          final products = _filter == null
              ? allProducts
              : allProducts.where((p) => p.category == _filter).toList();

          if (allProducts.isEmpty) {
            return _empty(
              Icons.inventory_2_outlined,
              'No products saved yet. Customers currently see the built-in '
              'starter catalog. Import it to edit prices, stock and videos.',
              action: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: _pink),
                onPressed: () async {
                  final n = await _svc.importStarterCatalog();
                  if (context.mounted) _toast(context, 'Imported $n products');
                },
                icon: const Icon(Icons.download_rounded, color: Colors.white),
                label: const Text('Import starter catalog',
                    style: TextStyle(color: Colors.white)),
              ),
            );
          }
          return Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  children: [
                    _buildChip('All', null),
                    _buildChip('New Mobiles', SignatureCategory.newMobile),
                    _buildChip('Used Mobiles', SignatureCategory.usedMobile),
                    _buildChip('Accessories', SignatureCategory.accessory),
                    // Label only — the stored value stays 'spare_part'.
                    _buildChip('Genuine Parts', SignatureCategory.sparePart),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 90),
                  itemCount: products.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final p = products[i];
                    return ListTile(
                      tileColor: _surface,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      onTap: () => _ProductEditor.open(context, p),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: p.imageUrl.isEmpty
                              ? const ColoredBox(color: _field)
                              : CachedCloudImage(p.imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const ColoredBox(color: _field)),
                        ),
                      ),
                      title: Text(p.name,
                          style: const TextStyle(
                              color: _text, fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        '₹${p.price.toStringAsFixed(0)} · ${p.category.name} · '
                        '${p.inStock ? 'stock ${p.stockCount}' : 'OUT OF STOCK'}'
                        '${p.videoUrl != null ? ' · 🎬' : ''}',
                        style: TextStyle(
                            color: p.inStock ? _muted : _red, fontSize: 12),
                      ),
                      trailing: const Icon(Icons.edit_rounded, color: _muted),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildChip(String label, SignatureCategory? cat) {
    final sel = _filter == cat;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label, style: TextStyle(color: sel ? Colors.white : _text)),
        selected: sel,
        selectedColor: _pink,
        backgroundColor: _surface,
        onSelected: (v) {
          if (v) setState(() => _filter = cat);
        },
      ),
    );
  }
}

class _ProductEditor extends StatefulWidget {
  const _ProductEditor({this.product});

  final SignatureProduct? product;

  static Future<void> open(BuildContext context, SignatureProduct? p) =>
      _editorSheet<void>(context, _ProductEditor(product: p));

  @override
  State<_ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<_ProductEditor> {
  late final SignatureProduct? p = widget.product;
  late final _name = TextEditingController(text: p?.name);
  late final _brand = TextEditingController(text: p?.brand);
  late final _price = TextEditingController(text: p?.price.toStringAsFixed(0));
  late final _mrp = TextEditingController(text: p?.mrp.toStringAsFixed(0));
  late final _condition =
      TextEditingController(text: p?.condition ?? 'Brand New');
  late final _storage = TextEditingController(text: p?.storage);
  late final _ram = TextEditingController(text: p?.ram);
  late final _color = TextEditingController(text: p?.color);
  late final _warranty =
      TextEditingController(text: p?.warrantyText ?? '1 Year Warranty');
  late final _image = TextEditingController(text: p?.imageUrl);
  late final _video = TextEditingController(text: p?.videoUrl);
  late final _stock =
      TextEditingController(text: (p?.stockCount ?? 10).toString());
  late final _highlights =
      TextEditingController(text: p?.highlights.join('\n'));
  late SignatureCategory _category = p?.category ?? SignatureCategory.newMobile;
  late bool _inStock = p?.inStock ?? true;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _name,
      _brand,
      _price,
      _mrp,
      _condition,
      _storage,
      _ram,
      _color,
      _warranty,
      _image,
      _video,
      _stock,
      _highlights,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static const Map<SignatureCategory, String> _catKey = {
    SignatureCategory.newMobile: 'new_mobile',
    SignatureCategory.usedMobile: 'used_mobile',
    SignatureCategory.accessory: 'accessory',
    SignatureCategory.sparePart: 'spare_part',
  };

  Future<void> _save() async {
    final price = _num(_price);
    if (_name.text.trim().isEmpty || price == null || price <= 0) {
      _toast(context, 'Name and a valid price are required', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await _svc.saveProduct(p?.id, {
        'name': _name.text.trim(),
        'brand': _brand.text.trim().isEmpty ? 'NJ Tech' : _brand.text.trim(),
        'category': _catKey[_category],
        'price': price,
        'mrp': _num(_mrp) ?? price,
        'condition': _condition.text.trim(),
        'storage': _opt(_storage),
        'ram': _opt(_ram),
        'color': _opt(_color),
        'warrantyText': _warranty.text.trim(),
        'imageUrl': _image.text.trim(),
        'videoUrl': _opt(_video),
        'stockCount': int.tryParse(_stock.text.trim()) ?? 0,
        'inStock': _inStock,
        'highlights': _highlights.text
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _toast(context, 'Save failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.9,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(p == null ? 'New product' : 'Edit product',
                    style: const TextStyle(
                        color: _text,
                        fontSize: 18,
                        fontWeight: FontWeight.w800)),
              ),
              if (p != null)
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: _red),
                  onPressed: () async {
                    if (await _confirmDelete(context, 'this product')) {
                      await _svc.deleteProduct(p!.id);
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final c in SignatureCategory.values)
                ChoiceChip(
                  label: Text(_catKey[c]!.replaceAll('_', ' ')),
                  selected: _category == c,
                  selectedColor: _pink.withValues(alpha: 0.35),
                  onSelected: (_) => setState(() => _category = c),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _tf(_name, 'Product name *'),
          _tf(_brand, 'Brand'),
          Row(
            children: [
              Expanded(
                  child:
                      _tf(_price, 'Price ₹ *', keyboard: TextInputType.number)),
              const SizedBox(width: 10),
              Expanded(
                  child: _tf(_mrp, 'MRP ₹', keyboard: TextInputType.number)),
            ],
          ),
          _tf(_condition, 'Condition', hint: 'Brand New / Like New / Good'),
          Row(
            children: [
              Expanded(child: _tf(_storage, 'Storage', hint: '128GB')),
              const SizedBox(width: 10),
              Expanded(child: _tf(_ram, 'RAM', hint: '8GB')),
            ],
          ),
          _tf(_color, 'Colour'),
          _tf(_warranty, 'Warranty'),
          _PhotoUrlField(controller: _image, folder: 'signature_products'),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: VideoLinkField(
              controller: _video,
              onChanged: () => setState(() {}),
              label: 'Product video (YouTube link)',
              helper: 'Customers get a "Video" button on the product page.',
              fillColor: _field,
            ),
          ),
          Row(
            children: [
              Expanded(
                  child: _tf(_stock, 'Stock count',
                      keyboard: TextInputType.number)),
              const SizedBox(width: 10),
              Expanded(
                child: SwitchListTile(
                  value: _inStock,
                  activeThumbColor: _pink,
                  onChanged: (v) => setState(() => _inStock = v),
                  title: const Text('In stock',
                      style: TextStyle(color: _text, fontSize: 13)),
                ),
              ),
            ],
          ),
          _tf(_highlights, 'Highlights (one per line)', maxLines: 4),
          const SizedBox(height: 8),
          _saveButton(_saving, _save, 'Save product'),
        ],
      ),
    );
  }
}

// ── Offers ───────────────────────────────────────────────────────

class _OffersTab extends StatelessWidget {
  const _OffersTab();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _pink,
        onPressed: () => _editorSheet<void>(context, const _OfferEditor()),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('Offer', style: TextStyle(color: Colors.white)),
      ),
      body: StreamBuilder<List<SignatureOffer>>(
        stream: _svc.watchAllOffers(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return snap.hasError
                ? _empty(Icons.error_outline, '${snap.error}')
                : const Center(child: CircularProgressIndicator(color: _pink));
          }
          final offers = snap.data!;
          if (offers.isEmpty) {
            return _empty(Icons.campaign_rounded,
                'No offers yet. Active offers show as a banner strip at the top of the store.');
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
            itemCount: offers.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final o = offers[i];
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () =>
                    _editorSheet<void>(context, _OfferEditor(offer: o)),
                child: Opacity(
                  opacity: o.active ? 1 : 0.5,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [_pink, Color(0xFFE92879)]),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.title,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800)),
                        if (o.subtitle.isNotEmpty)
                          Text(o.subtitle,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 12)),
                        const SizedBox(height: 4),
                        Text(
                          '${o.active ? 'ACTIVE' : 'HIDDEN'}'
                          '${o.promoCode != null ? ' · CODE ${o.promoCode}' : ''}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _OfferEditor extends StatefulWidget {
  const _OfferEditor({this.offer});

  final SignatureOffer? offer;

  @override
  State<_OfferEditor> createState() => _OfferEditorState();
}

class _OfferEditorState extends State<_OfferEditor> {
  late final SignatureOffer? o = widget.offer;
  late final _title = TextEditingController(text: o?.title);
  late final _subtitle = TextEditingController(text: o?.subtitle);
  late final _image = TextEditingController(text: o?.imageUrl);
  late final _code = TextEditingController(text: o?.promoCode);
  late final _order =
      TextEditingController(text: (o?.sortOrder ?? 0).toString());
  late bool _active = o?.active ?? true;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_title, _subtitle, _image, _code, _order]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      _toast(context, 'Title is required', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await _svc.saveOffer(
        o?.id,
        SignatureOffer(
          id: o?.id ?? '',
          title: _title.text.trim(),
          subtitle: _subtitle.text.trim(),
          imageUrl: _opt(_image),
          promoCode: _opt(_code)?.toUpperCase(),
          active: _active,
          sortOrder: int.tryParse(_order.text.trim()) ?? 0,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _toast(context, 'Save failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(o == null ? 'New offer' : 'Edit offer',
                      style: const TextStyle(
                          color: _text,
                          fontSize: 18,
                          fontWeight: FontWeight.w800)),
                ),
                if (o != null)
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, color: _red),
                    onPressed: () async {
                      if (await _confirmDelete(context, 'this offer')) {
                        await _svc.deleteOffer(o!.id);
                        if (context.mounted) Navigator.pop(context);
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _tf(_title, 'Title *', hint: 'Flat ₹2,000 off on iPhones'),
            _tf(_subtitle, 'Subtitle', hint: 'This weekend only'),
            _PhotoUrlField(controller: _image, folder: 'signature_offers'),
            _tf(_code, 'Promo code to show (optional)', hint: 'IPHONE2000'),
            _tf(_order, 'Position (lower shows first)',
                keyboard: TextInputType.number),
            SwitchListTile(
              value: _active,
              activeThumbColor: _pink,
              onChanged: (v) => setState(() => _active = v),
              title:
                  const Text('Show in store', style: TextStyle(color: _text)),
            ),
            const SizedBox(height: 8),
            _saveButton(_saving, _save, 'Save offer'),
          ],
        ),
      ),
    );
  }
}

// ── Promo codes ──────────────────────────────────────────────────

class _PromosTab extends StatelessWidget {
  const _PromosTab();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _pink,
        onPressed: () => _editorSheet<void>(context, const _PromoEditor()),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('Promo code', style: TextStyle(color: Colors.white)),
      ),
      body: StreamBuilder<List<SignaturePromoCode>>(
        stream: _svc.watchAllPromos(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return snap.hasError
                ? _empty(Icons.error_outline, '${snap.error}')
                : const Center(child: CircularProgressIndicator(color: _pink));
          }
          final promos = snap.data!;
          if (promos.isEmpty) {
            return _empty(Icons.local_offer_rounded,
                'No promo codes yet. Customers type these at checkout.');
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
            itemCount: promos.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final p = promos[i];
              final expired =
                  p.expiresAt != null && DateTime.now().isAfter(p.expiresAt!);
              final live = p.active && !expired;
              return ListTile(
                tileColor: _surface,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                onTap: () =>
                    _editorSheet<void>(context, _PromoEditor(promo: p)),
                leading: Icon(Icons.confirmation_number_rounded,
                    color: live ? _green : _muted),
                title: Text(p.code,
                    style: const TextStyle(
                        color: _text,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1)),
                subtitle: Text(
                  '${p.isPercent ? '${p.value.toStringAsFixed(0)}% off' : '₹${p.value.toStringAsFixed(0)} off'}'
                  '${p.minOrder > 0 ? ' · min ₹${p.minOrder.toStringAsFixed(0)}' : ''}'
                  '${p.maxDiscount != null ? ' · max ₹${p.maxDiscount!.toStringAsFixed(0)}' : ''}'
                  ' · ${expired ? 'EXPIRED' : (p.active ? 'ACTIVE' : 'OFF')}',
                  style: TextStyle(color: live ? _muted : _red, fontSize: 12),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _PromoEditor extends StatefulWidget {
  const _PromoEditor({this.promo});

  final SignaturePromoCode? promo;

  @override
  State<_PromoEditor> createState() => _PromoEditorState();
}

class _PromoEditorState extends State<_PromoEditor> {
  late final SignaturePromoCode? p = widget.promo;
  late final _code = TextEditingController(text: p?.code);
  late final _value = TextEditingController(text: p?.value.toStringAsFixed(0));
  late final _min =
      TextEditingController(text: (p?.minOrder ?? 0).toStringAsFixed(0));
  late final _max =
      TextEditingController(text: p?.maxDiscount?.toStringAsFixed(0));
  late final _desc = TextEditingController(text: p?.description);
  late final Set<String> _eligibleIds = {...?p?.eligibleProductIds};
  late final Future<List<SignatureProduct>> _products = _svc.getProducts();
  late final _minProductPrice =
      TextEditingController(text: p?.minProductPrice?.toStringAsFixed(0));
  late final _maxProductPrice =
      TextEditingController(text: p?.maxProductPrice?.toStringAsFixed(0));
  late bool _percent = p?.isPercent ?? true;
  late bool _active = p?.active ?? true;
  late DateTime? _expires = p?.expiresAt;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _code,
      _value,
      _min,
      _max,
      _desc,
      _minProductPrice,
      _maxProductPrice,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final code = _code.text.trim().toUpperCase();
    final value = _num(_value);
    if (!RegExp(r'^[A-Z0-9_-]{3,20}$').hasMatch(code)) {
      _toast(context, 'Code: 3–20 letters/numbers, no spaces', error: true);
      return;
    }
    if (value == null || value <= 0 || (_percent && value > 90)) {
      _toast(context, 'Enter a valid discount (percent up to 90)', error: true);
      return;
    }
    final minPrice =
        _opt(_minProductPrice) == null ? null : _num(_minProductPrice);
    final maxPrice =
        _opt(_maxProductPrice) == null ? null : _num(_maxProductPrice);
    if ((_opt(_minProductPrice) != null && minPrice == null) ||
        (_opt(_maxProductPrice) != null && maxPrice == null) ||
        (minPrice != null && minPrice < 0) ||
        (maxPrice != null && maxPrice < 0) ||
        (minPrice != null && maxPrice != null && maxPrice < minPrice)) {
      _toast(context, 'Enter a valid product price range', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      // Renaming a code means a new document; drop the old one.
      if (p != null && p!.code != code) await _svc.deletePromo(p!.code);
      await _svc.savePromo(SignaturePromoCode(
        code: code,
        isPercent: _percent,
        value: value,
        minOrder: _num(_min) ?? 0,
        maxDiscount: _percent ? _num(_max) : null,
        active: _active,
        expiresAt: _expires,
        description: _desc.text.trim(),
        eligibleProductIds: _eligibleIds.toList(),
        minProductPrice: minPrice,
        maxProductPrice: maxPrice,
      ));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _toast(context, 'Save failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(p == null ? 'New promo code' : 'Edit promo code',
                      style: const TextStyle(
                          color: _text,
                          fontSize: 18,
                          fontWeight: FontWeight.w800)),
                ),
                if (p != null)
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, color: _red),
                    onPressed: () async {
                      if (await _confirmDelete(context, p!.code)) {
                        await _svc.deletePromo(p!.code);
                        if (context.mounted) Navigator.pop(context);
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _tf(_code, 'Code *', hint: 'DIWALI10'),
            Row(
              children: [
                ChoiceChip(
                  label: const Text('% off'),
                  selected: _percent,
                  selectedColor: _pink.withValues(alpha: 0.35),
                  onSelected: (_) => setState(() => _percent = true),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('₹ flat off'),
                  selected: !_percent,
                  selectedColor: _pink.withValues(alpha: 0.35),
                  onSelected: (_) => setState(() => _percent = false),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _tf(_value, _percent ? 'Percent *' : 'Amount ₹ *',
                keyboard: TextInputType.number),
            Row(
              children: [
                Expanded(
                    child: _tf(_min, 'Min order ₹',
                        keyboard: TextInputType.number)),
                if (_percent) ...[
                  const SizedBox(width: 10),
                  Expanded(
                      child: _tf(_max, 'Max discount ₹',
                          keyboard: TextInputType.number)),
                ],
              ],
            ),
            _tf(_desc, 'Note (admin only)'),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Eligible products (none selected = all)',
                  style: TextStyle(color: _text)),
            ),
            FutureBuilder<List<SignatureProduct>>(
              future: _products,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text(
                      'Products unavailable. Try reopening this editor.',
                      style: TextStyle(color: _amber));
                }
                if (!snapshot.hasData) {
                  return const LinearProgressIndicator(color: _pink);
                }
                final products = snapshot.data!;
                return Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: products
                        .map((product) => FilterChip(
                              label: Text(product.name,
                                  overflow: TextOverflow.ellipsis),
                              selected: _eligibleIds.contains(product.id),
                              onSelected: (selected) => setState(() {
                                if (selected) {
                                  _eligibleIds.add(product.id);
                                } else {
                                  _eligibleIds.remove(product.id);
                                }
                              }),
                            ))
                        .toList(),
                  ),
                );
              },
            ),
            Row(children: [
              Expanded(
                  child: _tf(_minProductPrice, 'Min phone price ₹',
                      keyboard: TextInputType.number)),
              const SizedBox(width: 10),
              Expanded(
                  child: _tf(_maxProductPrice, 'Max phone price ₹',
                      keyboard: TextInputType.number)),
            ]),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                _expires == null
                    ? 'No expiry'
                    : 'Expires ${_expires!.day}/${_expires!.month}/${_expires!.year}',
                style: const TextStyle(color: _text),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_expires != null)
                    IconButton(
                      icon: const Icon(Icons.clear, color: _muted),
                      onPressed: () => setState(() => _expires = null),
                    ),
                  IconButton(
                    icon: const Icon(Icons.event_rounded, color: _pink),
                    onPressed: () async {
                      final now = DateTime.now();
                      final d = await showDatePicker(
                        context: context,
                        initialDate:
                            _expires ?? now.add(const Duration(days: 7)),
                        firstDate: now,
                        lastDate: now.add(const Duration(days: 365)),
                      );
                      if (d != null) {
                        setState(() => _expires =
                            DateTime(d.year, d.month, d.day, 23, 59, 59));
                      }
                    },
                  ),
                ],
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _active,
              activeThumbColor: _pink,
              onChanged: (v) => setState(() => _active = v),
              title: const Text('Active', style: TextStyle(color: _text)),
            ),
            const SizedBox(height: 8),
            _saveButton(_saving, _save, 'Save promo code'),
          ],
        ),
      ),
    );
  }
}

// ================================================================
// MOBILE SELLERS TAB (Store Code & PIN Provisioning & Live Stock)
// ================================================================

class _MobileSellersTab extends StatefulWidget {
  const _MobileSellersTab();

  @override
  State<_MobileSellersTab> createState() => _MobileSellersTabState();
}

class _MobileSellersTabState extends State<_MobileSellersTab> {
  final FoodSellerService _sellerSvc = FoodSellerService();

  void _showAddSellerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    String selectedRole = 'shop'; // 'shop', 'technician', or 'both'
    bool saving = false;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: _surface,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.storefront_rounded, color: _pink),
                SizedBox(width: 8),
                Text(
                  'Add Mobile Seller',
                  style: TextStyle(
                    color: _text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Creates a dedicated store portal. A random Store ID and PIN will be generated for the seller to log in directly.',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  _tf(nameCtrl, 'Shop Name / கடை பெயர்',
                      hint: 'e.g. Sri Murugan Mobiles'),
                  _tf(phoneCtrl, 'Contact Phone Number',
                      hint: 'e.g. 9842100000', keyboard: TextInputType.phone),
                  _tf(addressCtrl, 'Shop / Service Address',
                      hint: 'e.g. Brough Road, Erode', maxLines: 2),
                  const SizedBox(height: 12),
                  const Text(
                    'Category / Role:',
                    style: TextStyle(
                      color: _text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _roleSelectChip(
                        label: 'Shop (Sales)',
                        role: 'shop',
                        selected: selectedRole == 'shop',
                        onTap: () =>
                            setDialogState(() => selectedRole = 'shop'),
                      ),
                      const SizedBox(width: 8),
                      _roleSelectChip(
                        label: 'Technician',
                        role: 'technician',
                        selected: selectedRole == 'technician',
                        onTap: () =>
                            setDialogState(() => selectedRole = 'technician'),
                      ),
                      const SizedBox(width: 8),
                      _roleSelectChip(
                        label: 'Both',
                        role: 'both',
                        selected: selectedRole == 'both',
                        onTap: () =>
                            setDialogState(() => selectedRole = 'both'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: _muted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _pink,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: saving
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        final phone = phoneCtrl.text.trim();
                        final address = addressCtrl.text.trim();
                        if (name.isEmpty || phone.isEmpty) {
                          _toast(context, 'Please enter shop name and phone',
                              error: true);
                          return;
                        }

                        setDialogState(() => saving = true);
                        try {
                          final creds =
                              await _sellerSvc.createMobileSellerWithCode(
                            name: name,
                            phone: phone,
                            address: address.isEmpty ? 'Erode' : address,
                            serviceRole: selectedRole,
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          _showCreatedCredentialsDialog(
                            name,
                            creds['storeCode']!,
                            creds['pin']!,
                          );
                        } catch (e) {
                          setDialogState(() => saving = false);
                          if (ctx.mounted) {
                            _toast(
                              context,
                              'Failed to create seller: $e',
                              error: true,
                            );
                          }
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'Generate Store ID & PIN',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _roleSelectChip({
    required String label,
    required String role,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? _pink.withValues(alpha: 0.15) : _field,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? _pink : _pink.withValues(alpha: 0.2),
              width: selected ? 1.5 : 1.0,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? _pink : _muted,
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  void _showCreatedCredentialsDialog(
      String shopName, String storeCode, String pin) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: _green, size: 28),
            SizedBox(width: 8),
            Text(
              'Seller Activated!',
              style: TextStyle(
                color: _text,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Share these credentials with "$shopName". They can open the Allin1 Seller App and log in immediately!',
              style: const TextStyle(color: _muted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _field,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _pink.withValues(alpha: 0.3)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                          storeCode.startsWith('TECH')
                              ? 'Technician ID:'
                              : 'Store ID:',
                          style: TextStyle(color: _muted, fontSize: 13)),
                      Text(storeCode,
                          style: const TextStyle(
                              color: _pink,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5)),
                    ],
                  ),
                  const Divider(color: Color(0x33FFFFFF), height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('4-Digit PIN:',
                          style: TextStyle(color: _muted, fontSize: 13)),
                      Text(pin,
                          style: const TextStyle(
                              color: _green,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 2)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _pink,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy Credentials / நகலெடு',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              onPressed: () {
                final idLabel =
                    storeCode.startsWith('TECH') ? 'Technician ID' : 'Store ID';
                final message =
                    'Allin1 Mobile Seller Login Credentials:\nShop: $shopName\n$idLabel: $storeCode\nPIN: $pin\nApp: Open Allin1 Seller App -> Store / Technician ID & PIN';
                Clipboard.setData(ClipboardData(text: message));
                _toast(context, 'Credentials copied to clipboard!');
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done', style: TextStyle(color: _text)),
          ),
        ],
      ),
    );
  }

  void _openSellerStock(SellerModel seller) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SellerStockSheet(seller: seller),
    );
  }

  void _openSellerOffers(SellerModel seller) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SellerOffersSheet(seller: seller),
    );
  }

  void _openSellerEnquiries(SellerModel seller) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AdminServiceRequestsScreen(
          requestType: 'electronics_service',
          title: '${seller.name} Enquiries',
          sellerIdFilter: seller.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _pink,
        foregroundColor: Colors.white,
        onPressed: _showAddSellerDialog,
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('Add Mobile Seller',
            style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: StreamBuilder<List<SellerModel>>(
        stream: _sellerSvc.streamMobileSellers(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: _pink));
          }
          final sellers = snap.data ?? [];
          if (sellers.isEmpty) {
            return _empty(
              Icons.storefront_rounded,
              'No mobile sellers registered yet.\nTap "Add Mobile Seller" to generate credentials for partner shops.',
              action: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _pink,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _showAddSellerDialog,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Register First Seller'),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
            itemCount: sellers.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final s = sellers[i];
              return _MobileSellerCard(
                seller: s,
                onViewStock: () => _openSellerStock(s),
                onViewOffers: () => _openSellerOffers(s),
                onViewEnquiries: () => _openSellerEnquiries(s),
                onToggleOpen: (val) async {
                  await _sellerSvc.toggleSellerOpen(s.id, isOpen: val);
                  if (context.mounted) {
                    _toast(
                        context, '${s.name} is now ${val ? "OPEN" : "CLOSED"}');
                  }
                },
                onDelete: () async {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: _surface,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      title: const Text('Delete Seller?',
                          style: TextStyle(color: _text)),
                      content: Text(
                          'Are you sure you want to delete ${s.name}? Their stock will no longer be visible.',
                          style: const TextStyle(color: _muted)),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel',
                                style: TextStyle(color: _muted))),
                        ElevatedButton(
                          style:
                              ElevatedButton.styleFrom(backgroundColor: _red),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Delete',
                              style: TextStyle(color: Colors.white)),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    await _sellerSvc.deleteMobileSeller(s.id);
                    if (context.mounted) _toast(context, 'Seller removed');
                  }
                },
              );
            },
          );
        },
      ),
    );
  }
}

// ── Mobile Seller Card ───────────────────────────────────────────

class _MobileSellerCard extends StatelessWidget {
  final SellerModel seller;
  final VoidCallback onViewStock;
  final VoidCallback onViewOffers;
  final VoidCallback onViewEnquiries;
  final ValueChanged<bool> onToggleOpen;
  final VoidCallback onDelete;

  const _MobileSellerCard({
    required this.seller,
    required this.onViewStock,
    required this.onViewOffers,
    required this.onViewEnquiries,
    required this.onToggleOpen,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final code = seller.storeCode ?? 'N/A';
    final pin = seller.pin ?? 'N/A';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x1AFFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _pink.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.phone_android_rounded,
                    color: _pink, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      seller.name,
                      style: const TextStyle(
                          color: _text,
                          fontSize: 16,
                          fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      seller.phone.isNotEmpty ? seller.phone : 'No phone',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Switch(
                value: seller.isOpen,
                activeThumbColor: _green,
                activeTrackColor: _green.withValues(alpha: 0.3),
                inactiveThumbColor: _muted,
                inactiveTrackColor: _field,
                onChanged: onToggleOpen,
              ),
            ],
          ),
          if (seller.address.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.location_on_outlined, size: 14, color: _muted),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    seller.address,
                    style: const TextStyle(color: _muted, fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          // Credentials badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _field,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Text(code.startsWith('TECH') ? 'Tech ID: ' : 'Store ID: ',
                    style: const TextStyle(color: _muted, fontSize: 11)),
                Text(code,
                    style: const TextStyle(
                        color: _pink,
                        fontSize: 13,
                        fontWeight: FontWeight.w800)),
                const SizedBox(width: 16),
                const Text('PIN: ',
                    style: TextStyle(color: _muted, fontSize: 11)),
                Text(pin,
                    style: const TextStyle(
                        color: _green,
                        fontSize: 13,
                        fontWeight: FontWeight.w800)),
                const Spacer(),
                GestureDetector(
                  onTap: () {
                    final idPrefix =
                        code.startsWith('TECH') ? 'Tech ID' : 'Store ID';
                    Clipboard.setData(
                        ClipboardData(text: '$idPrefix: $code\nPIN: $pin'));
                    _toast(context, '$idPrefix & PIN copied!');
                  },
                  child: const Row(
                    children: [
                      Icon(Icons.copy_rounded, size: 14, color: _pink),
                      SizedBox(width: 4),
                      Text('Copy',
                          style: TextStyle(
                              color: _pink,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Actions — keep card free of per-row live streams (AGENTS §10);
          // detail sheets stream stock/offers only after admin taps in.
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: onViewStock,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(
                        Icons.inventory_2_rounded,
                        size: 16,
                        color: _text,
                      ),
                      label: const Text(
                        'Stock',
                        style: TextStyle(
                          color: _text,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onViewOffers,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(
                        Icons.local_offer_rounded,
                        size: 16,
                        color: _pink,
                      ),
                      label: const Text(
                        'Offers',
                        style: TextStyle(
                          color: _pink,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onViewEnquiries,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(
                        Icons.receipt_long_rounded,
                        size: 16,
                        color: _green,
                      ),
                      label: const Text(
                        'Enquiries',
                        style: TextStyle(
                          color: _green,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: _red,
                  size: 20,
                ),
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Seller Stock Sheet ───────────────────────────────────────────

class _SellerStockSheet extends StatefulWidget {
  final SellerModel seller;
  const _SellerStockSheet({required this.seller});

  @override
  State<_SellerStockSheet> createState() => _SellerStockSheetState();
}

class _SellerStockSheetState extends State<_SellerStockSheet> {
  final MobileListingService _listingSvc = MobileListingService();

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${widget.seller.name} Stock',
                        style: const TextStyle(
                            color: _text,
                            fontSize: 18,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    const Text('Manage listings for this seller',
                        style: TextStyle(color: _muted, fontSize: 12)),
                  ],
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _pink,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Phone',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => SellerMobileListingEditor(
                        sellerId: widget.seller.id,
                        sellerName: widget.seller.name,
                        sellerPhone: widget.seller.phone,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<List<MobileListing>>(
              stream: _listingSvc.streamSellerListings(widget.seller.id),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(
                      child: CircularProgressIndicator(color: _pink));
                }
                final list = snap.data ?? [];
                if (list.isEmpty) {
                  return _empty(
                    Icons.phone_iphone_rounded,
                    'No phones listed by this seller yet.\nTap "Add Phone" to post stock for this shop.',
                  );
                }

                return ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final item = list[i];
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _field,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: item.condition == 'new'
                                  ? _green.withValues(alpha: 0.15)
                                  : _amber.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              Icons.phone_android_rounded,
                              color: item.condition == 'new' ? _green : _amber,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${item.brand} ${item.model}',
                                    style: const TextStyle(
                                        color: _text,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14)),
                                const SizedBox(height: 2),
                                Text(
                                  '₹${item.price.toInt()} · ${item.condition.toUpperCase()} · ${item.variant}',
                                  style: const TextStyle(
                                      color: _pink,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          // In stock switch
                          Switch(
                            value: item.inStock,
                            activeThumbColor: _green,
                            inactiveThumbColor: _muted,
                            onChanged: (val) async {
                              await _listingSvc.setInStock(
                                  widget.seller.id, item.id, val);
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit_rounded,
                                color: _muted, size: 18),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => SellerMobileListingEditor(
                                    sellerId: widget.seller.id,
                                    sellerName: widget.seller.name,
                                    sellerPhone: widget.seller.phone,
                                    existing: item,
                                  ),
                                ),
                              );
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded,
                                color: _red, size: 18),
                            onPressed: () async {
                              await _listingSvc.deleteListing(
                                  widget.seller.id, item.id);
                              if (context.mounted) {
                                _toast(context, 'Listing deleted');
                              }
                            },
                          ),
                        ],
                      ),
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

// ── Seller Offers Sheet (Admin control/monitoring) ────────────────

class _SellerOffersSheet extends StatefulWidget {
  final SellerModel seller;
  const _SellerOffersSheet({required this.seller});

  @override
  State<_SellerOffersSheet> createState() => _SellerOffersSheetState();
}

class _SellerOffersSheetState extends State<_SellerOffersSheet> {
  final MobileListingService _listingSvc = MobileListingService();

  Future<void> _openOfferDialog([ShopOffer? existing]) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final promoCtrl = TextEditingController(text: existing?.promoCode ?? '');
    final urlCtrl = TextEditingController(text: existing?.imageUrl ?? '');
    var active = existing?.isActive ?? true;
    var uploading = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: _surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            existing == null
                ? 'New Offer for ${widget.seller.name}'
                : 'Edit ${widget.seller.name} Offer',
            style: const TextStyle(
              color: _text,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  style: const TextStyle(color: _text),
                  decoration: const InputDecoration(
                    labelText: 'Offer Title *',
                    labelStyle: TextStyle(color: _muted),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  style: const TextStyle(color: _text),
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Description (optional)',
                    labelStyle: TextStyle(color: _muted),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: promoCtrl,
                  style: const TextStyle(color: _text),
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Offer Code (optional)',
                    labelStyle: TextStyle(color: _muted),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  style: const TextStyle(color: _text),
                  decoration: InputDecoration(
                    labelText: 'Image URL',
                    hintText: 'https://...',
                    labelStyle: const TextStyle(color: _muted),
                    suffixIcon: uploading
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                color: _pink,
                                strokeWidth: 2,
                              ),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Upload banner image',
                            icon: const Icon(
                              Icons.add_photo_alternate_rounded,
                              color: _pink,
                            ),
                            onPressed: () async {
                              final picked = await pickAndCropMenuPhoto(
                                ctx,
                                askShape: false,
                              );
                              if (picked == null) return;
                              setS(() => uploading = true);
                              try {
                                final uploaded = await CloudinaryUploadService()
                                    .uploadImageBytes(
                                  picked.bytes,
                                  fileName:
                                      'offer_${widget.seller.id}_${DateTime.now().millisecondsSinceEpoch}',
                                  folder: 'seller_offers',
                                );
                                setS(() {
                                  urlCtrl.text = uploaded;
                                  uploading = false;
                                });
                              } catch (e) {
                                setS(() => uploading = false);
                                if (ctx.mounted) {
                                  _toast(ctx, 'Upload failed: $e');
                                }
                              }
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Active (visible in Mobile Hub)',
                    style: TextStyle(color: _text, fontSize: 13),
                  ),
                  value: active,
                  activeThumbColor: _green,
                  onChanged: (v) => setS(() => active = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: _muted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _pink,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved ?? false) {
      await _listingSvc.saveSellerOffer(
        sellerId: widget.seller.id,
        sellerName: widget.seller.name,
        offerId: existing?.id,
        title: titleCtrl.text.trim(),
        description: descCtrl.text.trim(),
        imageUrl: urlCtrl.text.trim(),
        promoCode: promoCtrl.text.trim(),
        isActive: active,
      );
      if (mounted) _toast(context, 'Offer saved');
    }

    titleCtrl.dispose();
    descCtrl.dispose();
    promoCtrl.dispose();
    urlCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.seller.name} Offers',
                      style: const TextStyle(
                        color: _text,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Monitor, pause, edit or add offers for this shop',
                      style: TextStyle(color: _muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _pink,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text(
                  'Add Offer',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                onPressed: () => _openOfferDialog(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<List<ShopOffer>>(
              stream: _listingSvc.streamSellerOffers(widget.seller.id),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: _pink),
                  );
                }
                final offers = snap.data ?? [];
                if (offers.isEmpty) {
                  return _empty(
                    Icons.local_offer_rounded,
                    'No offers posted by this shop yet.',
                  );
                }
                return ListView.separated(
                  itemCount: offers.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final offer = offers[i];
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _field,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          if (offer.imageUrl.isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: CachedCloudImage(
                                offer.imageUrl,
                                width: 52,
                                height: 52,
                                fit: BoxFit.cover,
                                cacheWidth: 200,
                              ),
                            )
                          else
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: _pink.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.local_offer_rounded,
                                color: _pink,
                              ),
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  offer.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _text,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                if (offer.description.isNotEmpty)
                                  Text(
                                    offer.description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: _muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                if (offer.promoCode != null)
                                  Text(
                                    'Code: ${offer.promoCode}',
                                    style: const TextStyle(
                                      color: _pink,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Switch(
                            value: offer.isActive,
                            activeThumbColor: _green,
                            onChanged: (v) => _listingSvc.setOfferActive(
                              widget.seller.id,
                              offer.id,
                              isActive: v,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.edit_rounded,
                              color: _muted,
                              size: 18,
                            ),
                            onPressed: () => _openOfferDialog(offer),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: _red,
                              size: 18,
                            ),
                            onPressed: () async {
                              await _listingSvc.deleteSellerOffer(
                                widget.seller.id,
                                offer.id,
                              );
                              if (context.mounted) {
                                _toast(context, 'Offer deleted');
                              }
                            },
                          ),
                        ],
                      ),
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
