import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/city_config.dart';
import '../config/food_categories.dart';
import '../models/food_models.dart';
import '../services/food_seller_service.dart';
import '../services/location_service.dart';
import '../services/theme_context_extensions.dart';
import 'seller_pending_screen.dart';

const Color _gold = Color(0xFFC79200);

class SellerOnboardingScreen extends StatefulWidget {
  const SellerOnboardingScreen({super.key});

  @override
  State<SellerOnboardingScreen> createState() => _SellerOnboardingScreenState();
}

class _SellerOnboardingScreenState extends State<SellerOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();

  String _selectedHotelType = 'both';
  String _selectedSubCategory = 'biriyani';
  bool _isSaving = false;

  // Multi-city (per Nizam's plan): city + real lat/lng are GPS-detected
  // via "Use my current location", not typed. Mandatory -- _onSubmit()
  // blocks until this is set. This also fixes a real pre-existing bug:
  // latitude/longitude were previously hardcoded to 0.0 at submit time
  // (never geolocated at all), which would have put every seller's pin
  // in the Gulf of Guinea on any map view keyed off these fields.
  String? _detectedCity;
  double? _detectedLat;
  double? _detectedLng;
  bool _detectingLocation = false;

  Future<void> _detectLocation() async {
    setState(() => _detectingLocation = true);
    try {
      final position = await LocationService().getCurrentLocation();
      if (position == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text(
                    'Could not get your location. Please enable GPS and try again.'),
                backgroundColor: Colors.redAccent),
          );
        }
        return;
      }
      final cityName = await LocationService().getCityFromCoordinates(
        LatLng(position.latitude, position.longitude),
      );
      final matched = citySlugFromName(cityName);
      if (mounted) {
        setState(() {
          _detectedLat = position.latitude;
          _detectedLng = position.longitude;
          _detectedCity = matched;
        });
        _scheduleDraftSave();
      }
    } finally {
      if (mounted) setState(() => _detectingLocation = false);
    }
  }

  Future<void> _pickCityManually() async {
    if (!mounted) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            const Text('Select your operating city'),
            ...kSupportedCities.map(
              (city) => ListTile(
                title: Text(city.label),
                onTap: () => Navigator.pop(sheetContext, city.slug),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    final (lat, lng) = cityCenterCoordinates(chosen);
    setState(() {
      _detectedCity = chosen;
      _detectedLat = lat;
      _detectedLng = lng;
    });
    _scheduleDraftSave();
  }

  final FoodSellerService _service = FoodSellerService();
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // DRAFT AUTOSAVE (Aug 19 2026 — same hardening as hero_register_screen
  // .dart's _saveDraft()/_restoreDraft(), applied here per Nizam's
  // explicit request: "namma hero onbording la iruka onboarding flow va
  // namma seller login kum implement pannanum"). A Google Sign-In
  // redirect/reload on web (see AuthService.loginWithGoogle's Aug 19
  // 2026 fix) used to be able to destroy an in-progress registration
  // with no trace — the seller retyped everything or gave up, and
  // admin never received anything. Debounced SharedPreferences autosave
  // means a reload restores exactly what was typed instead of an empty
  // form.
  static const String _kDraftKey = 'seller_onboarding_draft_v1';
  Timer? _draftDebounce;

  void _scheduleDraftSave() {
    _draftDebounce?.cancel();
    _draftDebounce = Timer(const Duration(milliseconds: 600), _saveDraft);
  }

  Future<void> _saveDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kDraftKey,
        jsonEncode(<String, dynamic>{
          'name': _nameController.text,
          'phone': _phoneController.text,
          'address': _addressController.text,
          'hotelType': _selectedHotelType,
          'subCategory': _selectedSubCategory,
          'city': _detectedCity,
          'lat': _detectedLat,
          'lng': _detectedLng,
        }),
      );
    } catch (e) {
      debugPrint('[SellerOnboarding] draft save failed (non-fatal): $e');
    }
  }

  Future<void> _restoreDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kDraftKey);
      if (raw == null || raw.isEmpty || !mounted) return;
      final d = jsonDecode(raw) as Map<String, dynamic>;
      _nameController.text = (d['name'] as String?) ?? '';
      _phoneController.text = (d['phone'] as String?) ?? '';
      _addressController.text = (d['address'] as String?) ?? '';
      if (!mounted) return;
      setState(() {
        _selectedHotelType = (d['hotelType'] as String?) ?? _selectedHotelType;
        _selectedSubCategory =
            (d['subCategory'] as String?) ?? _selectedSubCategory;
        _detectedCity = citySlugFromName(d['city'] as String?);
        _detectedLat = (d['lat'] as num?)?.toDouble();
        _detectedLng = (d['lng'] as num?)?.toDouble();
      });
    } catch (e) {
      debugPrint('[SellerOnboarding] draft restore failed (non-fatal): $e');
    }
  }

  Future<void> _clearDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kDraftKey);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    unawaited(_restoreDraft());
    for (final c in <TextEditingController>[
      _nameController,
      _phoneController,
      _addressController,
    ]) {
      c.addListener(_scheduleDraftSave);
    }
  }

  static const _hotelTypes = [
    ('both', 'Veg & Non-Veg', 'I serve everything', Icons.restaurant_menu),
    ('veg', 'Pure Veg', 'Only vegetarian', Icons.eco),
    ('non-veg', 'Non-Veg', 'Specialty non-veg', Icons.restaurant),
  ];

  // Single source of truth: lib/config/food_categories.dart. Keeping
  // this list in sync with the customer-facing sidebar (see
  // custom_food_order_screen.dart) is what makes "seller picks
  // Biriyani at registration -> shows under the Biriyani sidebar
  // icon" actually work end to end.
  static const _subCategories = kFoodSubCategories;

  @override
  void dispose() {
    _draftDebounce?.cancel();
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _onSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    if (_detectedCity == null || _detectedLat == null || _detectedLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Please tap "Use my current location" first.'),
            backgroundColor: Colors.redAccent),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) throw Exception('Not authenticated');

      final now = DateTime.now();
      final seller = SellerModel(
        id: uid,
        name: _nameController.text.trim(),
        subCategory: _selectedSubCategory,
        hotelType: _selectedHotelType,
        address: _addressController.text.trim(),
        latitude: _detectedLat!,
        longitude: _detectedLng!,
        city: _detectedCity!,
        phone: _phoneController.text.trim(),
        isOpen: false,
        // FIX (per Nizam/CTO's explicit request — seller approval gate):
        // sellers used to go live to customers the instant they finished
        // onboarding ('active' immediately). With a franchise model
        // expanding across 5 cities, an unverified/fake seller going
        // live instantly is a brand risk. Sellers now default to
        // 'pending' — category_gateway_service.dart's loadCategoryData()
        // already filters `.where('status', isEqualTo: 'active')` for
        // the customer-facing browse screen, so a pending seller is
        // automatically invisible to customers with no other code
        // changes needed. Admin flips this to 'active' via the new
        // admin_seller_approval_screen.dart once verified.
        status: 'pending',
        createdAt: now,
        updatedAt: now,
      );

      await _service.createSellerProfile(seller);
      unawaited(_clearDraft());

      if (!mounted) return;

      // FIX (seller approval gate): a brand-new seller now lands on a
      // live "under review" status screen (SellerPendingScreen) instead
      // of straight into menu-authoring. It auto-navigates to the menu
      // screen the moment admin flips status to 'active' — see
      // seller_pending_screen.dart and admin_seller_approval_screen.dart.
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => SellerPendingScreen(
            sellerId: uid,
            sellerName: _nameController.text.trim(),
            categoryName:
                _selectedSubCategory == 'home_made' ? 'Home Kitchen' : 'Menu',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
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
          'Hotel Registration',
          style: GoogleFonts.outfit(
            color: context.colors.appBarForeground,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context),
              const SizedBox(height: 28),
              _buildHotelNameField(context),
              const SizedBox(height: 20),
              _buildHotelTypeSelector(context),
              const SizedBox(height: 20),
              _buildCategorySelector(context),
              const SizedBox(height: 20),
              _buildContactFields(context),
              const SizedBox(height: 32),
              _buildSubmitButton(context),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [context.colors.accent, context.colors.accentSecondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Welcome to Allin1 Partner!',
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Set up your hotel in 2 minutes. After registration, '
            'you can quickly enable your menu items from our predefined catalog.',
            style: GoogleFonts.outfit(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHotelNameField(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hotel / Restaurant Name',
            style: GoogleFonts.outfit(
              color: context.colors.text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _nameController,
            style: GoogleFonts.outfit(color: context.colors.text, fontSize: 16),
            decoration: InputDecoration(
              hintText: 'e.g. Hyderabadi Biriyani House',
              hintStyle: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 14),
              filled: true,
              fillColor: context.colors.subtleFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: context.colors.accent, width: 1.5),
              ),
              prefixIcon: Icon(Icons.store, color: context.colors.accent),
            ),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Hotel name is required'
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildHotelTypeSelector(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hotel Type',
            style: GoogleFonts.outfit(
              color: context.colors.text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          ..._hotelTypes.map(
            (type) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _TypeTile(
                label: type.$1,
                title: type.$2,
                subtitle: type.$3,
                icon: type.$4,
                isSelected: _selectedHotelType == type.$1,
                onTap: () {
                  setState(() => _selectedHotelType = type.$1);
                  _scheduleDraftSave();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategorySelector(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Food Category',
            style: GoogleFonts.outfit(
              color: context.colors.text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'What type of food do you specialize in?',
            style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _subCategories.map(
              (cat) {
                final isSelected = _selectedSubCategory == cat.key;
                return GestureDetector(
                onTap: () {
                    setState(() => _selectedSubCategory = cat.key);
                    _scheduleDraftSave();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected ? context.colors.accent : context.colors.subtleFill,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected ? context.colors.accentSecondary : context.colors.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(cat.emoji, style: const TextStyle(fontSize: 16)),
                        const SizedBox(width: 8),
                        Text(
                          cat.label,
                          style: GoogleFonts.outfit(
                            color: isSelected ? Colors.white : context.colors.mutedText,
                            fontSize: 13,
                            fontWeight:
                                isSelected ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildContactFields(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Contact & Address',
            style: GoogleFonts.outfit(
              color: context.colors.text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phoneController,
            style: GoogleFonts.outfit(color: context.colors.text, fontSize: 16),
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              hintText: 'Phone Number',
              hintStyle: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 14),
              filled: true,
              fillColor: context.colors.subtleFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: context.colors.accent, width: 1.5),
              ),
              prefixIcon: Icon(Icons.phone, color: context.colors.accent),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Phone is required' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _addressController,
            style: GoogleFonts.outfit(color: context.colors.text, fontSize: 16),
            maxLines: 2,
            decoration: InputDecoration(
              hintText: 'Hotel Address',
              hintStyle: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 14),
              filled: true,
              fillColor: context.colors.subtleFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: context.colors.accent, width: 1.5),
              ),
              prefixIcon: Padding(
                padding: EdgeInsets.only(bottom: 30),
                child: Icon(Icons.location_on, color: context.colors.accent),
              ),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Address is required' : null,
          ),
          const SizedBox(height: 12),
          // Multi-city: mandatory GPS-detected city + real lat/lng --
          // replaces the previous hardcoded 0.0/0.0 that never actually
          // captured a location.
          InkWell(
            onTap: _detectingLocation ? null : _detectLocation,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: _detectedCity != null
                    ? context.colors.accent.withValues(alpha: 0.12)
                    : context.colors.subtleFill,
                borderRadius: BorderRadius.circular(12),
                border:
                    Border.all(color: _detectedCity != null ? context.colors.accent : context.colors.border),
              ),
              child: Row(
                children: [
                  if (_detectingLocation)
                    SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: context.colors.accent))
                  else
                    Icon(
                        _detectedCity != null
                            ? Icons.check_circle_rounded
                            : Icons.my_location_rounded,
                        color: context.colors.accent,
                        size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _detectedCity != null
                          ? 'Location set: ${cityLabelFor(_detectedCity!)}'
                          : 'Use my current location (required)',
                      style: GoogleFonts.outfit(
                          color: context.colors.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_detectedCity == null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _pickCityManually,
                child: const Text('Choose city manually'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: _isSaving ? null : _onSubmit,
        style: ElevatedButton.styleFrom(
          backgroundColor: context.colors.accent,
          foregroundColor: Colors.white,
          disabledBackgroundColor: context.colors.accent.withValues(alpha: 0.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 0,
        ),
        child: _isSaving
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : Text(
                'Save & Continue → Set Up Menu',
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
      ),
    );
  }
}

class _TypeTile extends StatelessWidget {
  final String label;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _TypeTile({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected ? context.colors.accent.withValues(alpha: 0.15) : context.colors.subtleFill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? context.colors.accent : context.colors.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected ? context.colors.accent : context.colors.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon,
                  color: isSelected ? Colors.white : context.colors.mutedText, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.outfit(
                      color: isSelected ? context.colors.accentSecondary : context.colors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.outfit(color: context.colors.mutedText, fontSize: 12),
                  ),
                ],
              ),
            ),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? context.colors.accent : Colors.transparent,
                border: Border.all(
                  color: isSelected ? context.colors.accent : context.colors.mutedText,
                  width: 2,
                ),
              ),
              child: isSelected
                  ? const Icon(Icons.check, color: Colors.white, size: 14)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('label', label));
    properties.add(StringProperty('title', title));
    properties.add(StringProperty('subtitle', subtitle));
    properties.add(DiagnosticsProperty<IconData>('icon', icon));
    properties.add(DiagnosticsProperty<bool>('isSelected', isSelected));
    properties.add(ObjectFlagProperty<VoidCallback>.has('onTap', onTap));
  }
}
