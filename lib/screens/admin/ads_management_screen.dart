// ================================================================
// Ads Management Screen - Admin Panel
// Manage local business ads with external image URL (ImgBB/freeimage.host)
// ================================================================

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/mobile_models.dart' show isValidYoutubeUrl;
import '../../services/firestore_usage_tracking.dart';
import '../../services/theme_context_extensions.dart';
import '../../widgets/cached_cloud_image.dart';

class AdsManagementScreen extends StatefulWidget {
  const AdsManagementScreen({super.key});

  @override
  State<AdsManagementScreen> createState() => _AdsManagementScreenState();
}

class _AdsManagementScreenState extends State<AdsManagementScreen> {
  static const Color _orange = Color(0xFFFF6B35);
  static const Color _purple = Color(0xFF6C63FF);
  static const Color _green = Color(0xFF00C853);
  static const Color _gold = Color(0xFFFFBB00);
  static const Color _red = Color(0xFFFF5252);

  // Form fields
  final _shopController = TextEditingController();
  final _offerController = TextEditingController();
  final _emojiController = TextEditingController();
  final _phoneController = TextEditingController();
  final _imageUrlController = TextEditingController();
  final _actionUrlController = TextEditingController();
  final _coinsController = TextEditingController();

  // VIDEO AD (Aug 19 2026, Nizam: "video ad potatthum customer app la
  // pakka option ila"). The ad arrived on the customer side but had
  // nowhere to play — because there was no video field at all, only
  // actionUrl, which merely launches an external browser.
  //
  // We store ONLY the YouTube URL string. YouTube does the hosting,
  // transcoding, streaming and CDN, so a video ad costs us literally
  // zero storage and zero bandwidth — the only reason video is viable
  // on the Spark plan at all.
  final _videoUrlController = TextEditingController();
  String _selectedCategory = 'general';
  String _selectedColor = _orange.toARGB32().toRadixString(16);
  bool _isActive = true;

  @override
  void dispose() {
    _shopController.dispose();
    _offerController.dispose();
    _emojiController.dispose();
    _phoneController.dispose();
    _imageUrlController.dispose();
    _actionUrlController.dispose();
    _coinsController.dispose();
    _videoUrlController.dispose();
    super.dispose();
  }

  // ── Firestore Operations ────────────────────────────────────
  Future<void> _saveAd() async {
    if (_shopController.text.trim().isEmpty) {
      _snack('Shop name is required', _red);
      return;
    }

    // Reject a bad video paste HERE rather than shipping an ad with a
    // play button that leads to a dead frame. Empty is fine — video is
    // optional and most ads are still image-only.
    final videoUrl = _videoUrlController.text.trim();
    if (videoUrl.isNotEmpty && !isValidYoutubeUrl(videoUrl)) {
      _snack('That YouTube link is not valid', _red);
      return;
    }

    try {
      final adData = {
        'shop': _shopController.text.trim(),
        'offer': _offerController.text.trim(),
        'emoji': _emojiController.text.trim().isEmpty
            ? '📢'
            : _emojiController.text.trim(),
        'phone': _phoneController.text.trim(),
        'category': _selectedCategory,
        'isActive': _isActive,
        'color': '#$_selectedColor',
        'imageUrl': _imageUrlController.text.trim(),
        'actionUrl': _actionUrlController.text.trim(),
        'videoUrl': videoUrl,
        'coinsReward': int.tryParse(_coinsController.text.trim()) ?? 50,
        'views': 0,
        'clicks': 0,
        'createdAt': FieldValue.serverTimestamp(),
      };

      await FirebaseFirestore.instance.collection('ads').add(adData);

      if (mounted) {
        Navigator.pop(context);
        _snack('Ad created successfully!', _green);
      }
    } catch (e) {
      _snack('Save error: $e', _red);
    }
  }

  Future<void> _updateAd(String adId, Map<String, dynamic> updates) async {
    try {
      await FirebaseFirestore.instance
          .collection('ads')
          .doc(adId)
          .update(updates);
      _snack('Ad updated!', _green);
    } catch (e) {
      _snack('Update error: $e', _red);
    }
  }

  Future<void> _deleteAd(String adId) async {
    try {
      // Delete from Firestore only (external image URL - no storage cleanup needed)
      await FirebaseFirestore.instance.collection('ads').doc(adId).delete();

      _snack('Ad deleted!', _green);
    } catch (e) {
      _snack('Delete error: $e', _red);
    }
  }

  // ── UI Helpers ──────────────────────────────────────────────
  void _snack(String msg, Color color) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showAddEditSheet({DocumentSnapshot? adData}) {
    // Pre-fill if editing
    if (adData != null) {
      final data = adData.data()! as Map<String, dynamic>;
      _shopController.text = data['shop'] as String? ?? '';
      _offerController.text = data['offer'] as String? ?? '';
      _emojiController.text = data['emoji'] as String? ?? '';
      _phoneController.text = data['phone'] as String? ?? '';
      _imageUrlController.text = data['imageUrl'] as String? ?? '';
      _actionUrlController.text = data['actionUrl'] as String? ?? '';
      _videoUrlController.text = data['videoUrl'] as String? ?? '';
      _coinsController.text = (data['coinsReward'] ?? 50).toString();
      _selectedCategory = data['category'] as String? ?? 'general';
      _selectedColor = (data['color'] as String?)?.replaceFirst('#', '') ??
          _orange.toARGB32().toRadixString(16);
      _isActive = data['isActive'] as bool? ?? true;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          left: 16,
          right: 16,
          top: 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Text(
                    adData != null ? '✏️ Edit Ad' : '➕ New Ad',
                    style: GoogleFonts.outfit(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: context.colors.text,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.close, color: context.colors.mutedText),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Image URL Input
              TextFormField(
                controller: _imageUrlController,
                style: TextStyle(color: context.colors.text),
                decoration: InputDecoration(
                  labelText: '🖼️ Image URL',
                  hintText: 'Paste: https://iili.io/xxxxx.jpg',
                  prefixIcon: Icon(Icons.image, color: context.colors.accent),
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.border),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Action URL Input
              TextFormField(
                controller: _actionUrlController,
                style: TextStyle(color: context.colors.text),
                decoration: InputDecoration(
                  labelText: '🔗 Action / Affiliate URL',
                  hintText: 'Paste link: https://bitli.in/xxxxx',
                  labelStyle: TextStyle(color: context.colors.mutedText),
                  hintStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: Icon(Icons.link, color: context.colors.accent),
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.accent),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        BorderSide(color: context.colors.accent, width: 2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // YouTube Video URL Input — optional. When set, the
              // customer's Erode Flash Ads card grows a thumbnail with
              // a play badge that opens an in-app player, so the
              // customer never has to leave Allin1 to watch the ad.
              TextFormField(
                controller: _videoUrlController,
                style: TextStyle(color: context.colors.text),
                decoration: InputDecoration(
                  labelText: '🎬 YouTube Video URL (optional)',
                  hintText: 'https://youtu.be/xxxxxxxxxxx',
                  labelStyle: TextStyle(color: context.colors.mutedText),
                  hintStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: const Icon(Icons.smart_display, color: _red),
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.border),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Coins Reward Input
              TextFormField(
                controller: _coinsController,
                keyboardType: TextInputType.number,
                style: TextStyle(color: context.colors.text),
                decoration: InputDecoration(
                  labelText: '🪙 Coins Reward',
                  hintText: '500',
                  labelStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: const Icon(
                    Icons.monetization_on,
                    color: _gold,
                  ),
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Form Fields
              _buildTextField(
                context: context,
                controller: _shopController,
                label: 'Shop/Brand Name',
                icon: Icons.store,
              ),
              const SizedBox(height: 12),
              _buildTextField(
                context: context,
                controller: _offerController,
                label: 'Offer Text',
                icon: Icons.local_offer,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildTextField(
                      context: context,
                      controller: _emojiController,
                      label: 'Emoji',
                      icon: Icons.emoji_emotions,
                      maxLength: 2,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildTextField(
                      context: context,
                      controller: _phoneController,
                      label: 'Phone',
                      icon: Icons.phone,
                      keyboardType: TextInputType.phone,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Category Dropdown
              Text(
                'Category',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  color: context.colors.mutedText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.colors.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedCategory,
                    isExpanded: true,
                    dropdownColor: context.colors.surface,
                    icon: Icon(Icons.arrow_drop_down, color: context.colors.mutedText),
                    style: TextStyle(color: context.colors.text, fontSize: 14),
                    items: const [
                      DropdownMenuItem(value: 'food', child: Text('🍔 Food')),
                      DropdownMenuItem(
                        value: 'grocery',
                        child: Text('🛒 Grocery'),
                      ),
                      DropdownMenuItem(value: 'tech', child: Text('📱 Tech')),
                      DropdownMenuItem(
                        value: 'general',
                        child: Text('📢 General'),
                      ),
                    ],
                    onChanged: (val) =>
                        setState(() => _selectedCategory = val!),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Color Dropdown
              Text(
                'Card Color',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  color: context.colors.mutedText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.colors.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedColor,
                    isExpanded: true,
                    dropdownColor: context.colors.surface,
                    icon: Icon(Icons.arrow_drop_down, color: context.colors.mutedText),
                    style: TextStyle(color: context.colors.text, fontSize: 14),
                    items: const [
                      DropdownMenuItem(
                        value: 'ffff6b35',
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 8,
                              backgroundColor: _orange,
                            ),
                            SizedBox(width: 8),
                            Text('Orange'),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'ff6c63ff',
                        child: Row(
                          children: [
                            CircleAvatar(radius: 8, backgroundColor: _purple),
                            SizedBox(width: 8),
                            Text('Purple'),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'ff00c853',
                        child: Row(
                          children: [
                            CircleAvatar(radius: 8, backgroundColor: _green),
                            SizedBox(width: 8),
                            Text('Green'),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'ffffbb00',
                        child: Row(
                          children: [
                            CircleAvatar(radius: 8, backgroundColor: _gold),
                            SizedBox(width: 8),
                            Text('Gold'),
                          ],
                        ),
                      ),
                    ],
                    onChanged: (val) => setState(() => _selectedColor = val!),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Active Toggle
              Row(
                children: [
                  Text(
                    'Active',
                    style: TextStyle(color: context.colors.text, fontSize: 14),
                  ),
                  const Spacer(),
                  Switch(
                    value: _isActive,
                    activeThumbColor: _green,
                    onChanged: (val) => setState(() => _isActive = val),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Save Button
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _saveAd,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    adData != null ? 'Update Ad' : 'Create Ad',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required BuildContext context,
    required TextEditingController controller,
    required String label,
    required IconData icon,
    int? maxLength,
    TextInputType? keyboardType,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.outfit(
            fontSize: 12,
            color: context.colors.mutedText,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          maxLength: maxLength,
          keyboardType: keyboardType,
          style: TextStyle(color: context.colors.text, fontSize: 14),
          decoration: InputDecoration(
            prefixIcon: Icon(icon, color: context.colors.mutedText, size: 20),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: context.colors.border),
            ),
            filled: true,
            fillColor: context.colors.surface,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: context.colors.appBarForeground),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          '📢 Ads Management',
          style: GoogleFonts.outfit(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: context.colors.appBarForeground,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_circle, color: _green),
            tooltip: 'New Ad',
            onPressed: _showAddEditSheet,
          ),
        ],
      ),
      body: Column(
        children: [
          // Stats Row
          _buildStatsRow(context),
          const SizedBox(height: 12),
          // Ads List
          Expanded(child: _buildAdsList(context)),
        ],
      ),
    );
  }

  Widget _buildStatsRow(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('ads').trackedSnapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data!.docs;
        final total = docs.length;
        final active = docs.where((d) {
          final data = d.data()! as Map<String, dynamic>;
          return data['isActive'] == true;
        }).length;
        final views = docs.fold<int>(
          0,
          (totalViews, d) =>
              totalViews + ((d.data()! as Map<String, dynamic>)['views'] as int? ?? 0),
        );

        return Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.colors.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _statItem(context, '📊', 'Total', total.toString(), context.colors.accent),
              _statItem(context, '✅', 'Active', active.toString(), _green),
              _statItem(context, '👁️', 'Views', views.toString(), _gold),
            ],
          ),
        );
      },
    );
  }

  Widget _statItem(BuildContext context, String emoji, String label, String value, Color color) {
    return Column(
      children: [
        Text(emoji, style: const TextStyle(fontSize: 20)),
        const SizedBox(height: 4),
        Text(
          value,
          style: GoogleFonts.outfit(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        Text(
          label,
          style: GoogleFonts.outfit(fontSize: 10, color: context.colors.mutedText),
        ),
      ],
    );
  }

  Widget _buildAdsList(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('ads')
          .orderBy('createdAt', descending: true)
          .trackedSnapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('📢', style: TextStyle(fontSize: 48)),
                const SizedBox(height: 16),
                Text(
                  'No ads yet',
                  style: GoogleFonts.outfit(
                    fontSize: 16,
                    color: context.colors.mutedText,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Tap + to create your first ad',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    color: context.colors.mutedText,
                  ),
                ),
              ],
            ),
          );
        }

        final ads = snapshot.data!.docs;

        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: ads.length,
          itemBuilder: (context, index) {
            final ad = ads[index];
            final data = ad.data()! as Map<String, dynamic>;
            final isActive = data['isActive'] == true;
            final color = Color(
              int.parse(
                (data['color'] as String?)?.replaceFirst('#', '0xff') ??
                    '0xff${_orange.toARGB32().toRadixString(16)}',
              ),
            );

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isActive ? color.withValues(alpha: 0.3) : context.colors.border,
                  width: isActive ? 2 : 1,
                ),
              ),
              child: Column(
                children: [
                  // Ad Image
                  if (data['imageUrl'] != null &&
                      (data['imageUrl'] as String).isNotEmpty)
                    ClipRRect(
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(16)),
                      child: CachedCloudImage(
                        data['imageUrl'] as String,
                        height: 150,
                        width: double.infinity,
                        errorBuilder: (_, __, ___) => Container(
                          height: 150,
                          color: context.colors.surface,
                          child: Center(
                            child: Icon(Icons.broken_image, color: context.colors.mutedText),
                          ),
                        ),
                        loadingBuilder: (_, child, progress) => progress == null
                            ? child
                            : Container(
                                height: 150,
                                color: context.colors.surface,
                                child: const Center(
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                      ),
                    ),

                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header
                        Row(
                          children: [
                            Text(
                              '${data['emoji'] ?? '📢'} ${data['shop'] ?? 'Unknown'}',
                              style: GoogleFonts.outfit(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: context.colors.text,
                              ),
                            ),
                            const Spacer(),
                            // Active Toggle
                            Switch(
                              value: isActive,
                    activeThumbColor: context.colors.accent,
                              onChanged: (val) => _updateAd(ad.id, {
                                'isActive': val,
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),

                        // Offer
                        Text(
                          data['offer'] as String? ?? '',
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            color: context.colors.mutedText,
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Category & Stats
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: color.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                data['category'] as String? ?? 'general',
                                style: GoogleFonts.outfit(
                                  fontSize: 10,
                                  color: color,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                Icon(
                                  Icons.visibility,
                                  size: 14,
                                  color: context.colors.mutedText,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${data['views'] ?? 0}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: context.colors.mutedText,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                  Icon(
                                    Icons.touch_app,
                                    size: 14,
                                    color: context.colors.mutedText,
                                  ),
                                const SizedBox(width: 4),
                                Text(
                                  '${data['clicks'] ?? 0}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: context.colors.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // Actions
                        Row(
                          children: [
                            // Edit
                            IconButton(
                              icon: Icon(Icons.edit, color: context.colors.accent),
                              tooltip: 'Edit',
                              onPressed: () => _showAddEditSheet(adData: ad),
                            ),
                            // Delete
                            IconButton(
                              icon: const Icon(Icons.delete, color: _red),
                              tooltip: 'Delete',
                              onPressed: () => _confirmDelete(ad.id),
                            ),
                            const Spacer(),
                            // Phone
                            if (data['phone'] != null &&
                                (data['phone'] as String).isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: _green.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: _green.withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.phone,
                                      size: 12,
                                      color: _green,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      data['phone'] as String,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: _green,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _confirmDelete(String adId) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Text(
          'Delete Ad?',
          style: TextStyle(color: context.colors.text, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'This will delete the ad permanently.',
          style: TextStyle(color: context.colors.mutedText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: context.colors.mutedText)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _deleteAd(adId);
            },
            child: const Text(
              'Delete',
              style: TextStyle(color: _red, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
