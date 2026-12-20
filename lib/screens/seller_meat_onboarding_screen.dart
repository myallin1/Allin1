// ================================================================
// SellerMeatOnboardingScreen — Meat Shop registration.
//
// REORGANIZED (Sep 2026, per Nizam: "namma hero form mari seler reg
// form ila, proper organise pannu") to a 2-step form with the same
// progress-header + step-nav-bar visual pattern as
// hero_register_screen.dart's `_stepProgressHeader()`/`_stepNavBar()`
// — Step 1 collects the shop identity, Step 2 collects contact +
// location, then a review card before submit. This is a PURE UI
// reorganization: the submit path is byte-for-byte the same
// SellerModel(businessVertical: 'meat') ->
// FoodSellerService().createSellerProfile() call the old single-page
// version used — no backend/Firestore change.
//
// Mirrors seller_grocery_onboarding_screen.dart's minimal-profile
// field set (name/phone/address only — no KYC docs, unlike Hero,
// since a shop profile is not a person's identity) but routes
// straight into SellerMeatMenuBuilderScreen afterwards instead of a
// "coming soon" placeholder, since (unlike grocery, which is
// deliberately broadcast-only) a Meat Shop's whole business IS its
// per-item menu, mirroring custom_hotels' proven per-seller-menu
// model.
// ================================================================
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/food_models.dart';
import '../services/food_seller_service.dart';
import 'seller_meat_menu_builder_screen.dart';

const Color _teal = Color(0xFF11998E);
const Color _tealDark = Color(0xFF0C6B63);
const int _kStepCount = 2;
const List<String> _kStepLabels = ['Shop Details', 'Contact & Location'];

class SellerMeatOnboardingScreen extends StatefulWidget {
  const SellerMeatOnboardingScreen({super.key});

  @override
  State<SellerMeatOnboardingScreen> createState() =>
      _SellerMeatOnboardingScreenState();
}

class _SellerMeatOnboardingScreenState
    extends State<SellerMeatOnboardingScreen> {
  final _step0FormKey = GlobalKey<FormState>();
  final _step1FormKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _pageController = PageController();
  int _currentStep = 0;
  bool _isSaving = false;

  final FoodSellerService _service = FoodSellerService();
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Color get _bg => Theme.of(context).scaffoldBackgroundColor;
  Color get _card => Theme.of(context).cardColor;
  Color get _card2 => Theme.of(context).colorScheme.surfaceContainerHighest;
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _muted => Theme.of(context).colorScheme.onSurfaceVariant;
  Color get _border => Theme.of(context).colorScheme.outlineVariant;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _goToStep(int step) {
    if (step < 0 || step >= _kStepCount) return;
    setState(() => _currentStep = step);
    _pageController.jumpToPage(step);
  }

  void _goNextStep() {
    final key = _currentStep == 0 ? _step0FormKey : _step1FormKey;
    if (!(key.currentState?.validate() ?? true)) return;
    if (_currentStep == _kStepCount - 1) {
      _onSubmit();
      return;
    }
    _goToStep(_currentStep + 1);
  }

  Future<void> _onSubmit() async {
    if (!(_step1FormKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) throw Exception('Not authenticated');

      final now = DateTime.now();
      final seller = SellerModel(
        id: uid,
        name: _nameController.text.trim(),
        category: 'meat',
        subCategory: '',
        address: _addressController.text.trim(),
        latitude: 0,
        longitude: 0,
        phone: _phoneController.text.trim(),
        isOpen: false,
        createdAt: now,
        updatedAt: now,
        businessVertical: 'meat',
      );

      await _service.createSellerProfile(seller);
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => const SellerMeatMenuBuilderScreen(),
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
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _card,
        elevation: 0,
        leading: IconButton(
            icon: Icon(Icons.arrow_back, color: _text),
          onPressed: () =>
              _currentStep == 0 ? Navigator.pop(context) : _goToStep(_currentStep - 1),
        ),
        title: Text(
          'Meat Shop Registration',
          style: GoogleFonts.outfit(color: _text, fontWeight: FontWeight.w600),
        ),
      ),
      body: Column(
        children: [
          _stepProgressHeader(),
          Expanded(
            child: PageView(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _stepShopDetails(),
                _stepContactAndReview(),
              ],
            ),
          ),
          _stepNavBar(),
        ],
      ),
    );
  }

  // ── Step progress header (mirrors hero_register_screen.dart's
  // _stepProgressHeader — same segmented-bar + "Step X of Y" pattern) ──
  Widget _stepProgressHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: List.generate(_kStepCount, (i) {
              final isDone = i < _currentStep;
              final isActive = i == _currentStep;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i == _kStepCount - 1 ? 0 : 6),
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDone || isActive ? _teal : _muted.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          Text(
            'Step ${_currentStep + 1} of $_kStepCount — ${_kStepLabels[_currentStep]}',
            style: GoogleFonts.outfit(color: _muted, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _stepNavBar() {
    final isLastStep = _currentStep == _kStepCount - 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: SizedBox(
        width: double.infinity,
        height: 54,
        child: ElevatedButton(
          onPressed: _isSaving ? null : _goNextStep,
          style: ElevatedButton.styleFrom(
            backgroundColor: _teal,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 0,
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                )
              : Text(
                  isLastStep ? 'Submit & Continue' : 'Next',
                  style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w600),
                ),
        ),
      ),
    );
  }

  Widget _sectionCard({required String emoji, required String title, required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Text(title, style: GoogleFonts.outfit(color: _text, fontSize: 15, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  // ── Step 1: Shop Details ────────────────────────────────────────
  Widget _stepShopDetails() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _step0FormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionCard(
              emoji: '🥩',
              title: 'Shop Identity',
              child: Column(
                children: [
                  _field(
                    controller: _nameController,
                    label: 'Shop Name',
                    hint: 'e.g. Erode Fresh Meat Mart',
                    icon: Icons.storefront_rounded,
                    validatorMsg: 'Shop name is required',
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _card2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded, color: _tealDark, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'After registering, build your live meat menu (cuts, '
                      'weight/price, photos) — customers will browse it and '
                      'order directly from your shop.',
                      style: GoogleFonts.outfit(color: _muted, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Step 2: Contact & Location + review summary ─────────────────
  Widget _stepContactAndReview() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _step1FormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionCard(
              emoji: '📞',
              title: 'Contact & Location',
              child: Column(
                children: [
                  _field(
                    controller: _phoneController,
                    label: 'Phone Number',
                    hint: 'Phone Number',
                    icon: Icons.phone_rounded,
                    keyboardType: TextInputType.phone,
                    validatorMsg: 'Phone is required',
                  ),
                  const SizedBox(height: 14),
                  _field(
                    controller: _addressController,
                    label: 'Shop Address',
                    hint: 'Shop Address',
                    icon: Icons.location_on_rounded,
                    maxLines: 2,
                    validatorMsg: 'Address is required',
                  ),
                ],
              ),
            ),
            _sectionCard(
              emoji: '📋',
              title: 'Review',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _reviewRow('Shop Name', _nameController.text),
                  _reviewRow('Category', 'Meat Shop'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reviewRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: GoogleFonts.outfit(color: _muted, fontSize: 12.5)),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: GoogleFonts.outfit(color: _text, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required String validatorMsg,
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.outfit(color: _text, fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          maxLines: maxLines,
          style: GoogleFonts.outfit(color: _text, fontSize: 15),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.outfit(color: _muted, fontSize: 13),
            filled: true,
            fillColor: _card2,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _teal, width: 1.5),
            ),
            prefixIcon: Icon(icon, color: _teal, size: 20),
          ),
          validator: (v) => (v == null || v.trim().isEmpty) ? validatorMsg : null,
        ),
      ],
    );
  }
}
