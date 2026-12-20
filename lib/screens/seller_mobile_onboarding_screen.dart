// ================================================================
// SellerMobileOnboardingScreen — mobile shop registration
// ================================================================
// Structurally mirrors seller_electronics_onboarding_screen.dart (same
// form, same validation, same createSellerProfile call) so there's one
// shape of onboarding to maintain — but unlike Grocery/Electronics,
// this vertical is NOT a "basic profile only, coming soon" placeholder.
// A mobile shop gets a real stock catalog on the other side
// (SellerMobileDashboardScreen), because customers browse specific
// phones at specific prices.
// ================================================================
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/food_models.dart';
import '../services/food_seller_service.dart';
import 'seller_mobile_dashboard_screen.dart';

class SellerMobileOnboardingScreen extends StatefulWidget {
  const SellerMobileOnboardingScreen({super.key});

  @override
  State<SellerMobileOnboardingScreen> createState() =>
      _SellerMobileOnboardingScreenState();
}

class _SellerMobileOnboardingScreenState
    extends State<SellerMobileOnboardingScreen> {
  Color get _background => Theme.of(context).scaffoldBackgroundColor;
  Color get _surface => Theme.of(context).colorScheme.surface;
  Color get _surfaceVariant =>
      Theme.of(context).colorScheme.surfaceContainerHighest;
  Color get _accent => Theme.of(context).colorScheme.secondary;
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _muted => Theme.of(context).textTheme.bodyMedium?.color ??
      Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);
  Color get _border => Theme.of(context).dividerColor;

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  bool _isSaving = false;

  final FoodSellerService _service = FoodSellerService();
  final FirebaseAuth _auth = FirebaseAuth.instance;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _onSubmit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) throw Exception('Not authenticated');

      final now = DateTime.now();
      final seller = SellerModel(
        id: uid,
        name: _nameController.text.trim(),
        category: 'mobile',
        subCategory: '',
        address: _addressController.text.trim(),
        latitude: 0,
        longitude: 0,
        phone: _phoneController.text.trim(),
        isOpen: false,
        createdAt: now,
        updatedAt: now,
        businessVertical: 'mobile',
      );

      await _service.createSellerProfile(seller);
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => const SellerMobileDashboardScreen(),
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
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: _text),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Mobile Shop Registration',
          style: GoogleFonts.outfit(color: _text, fontWeight: FontWeight.w600),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _accent.withValues(alpha: 0.3)),
                ),
                child: Text(
                  'After registering you can list new and used phones with '
                  'your own prices. Customers in your selected city will see your '
                  'stock in the Allin1 Mobile Hub.',
                  style: GoogleFonts.outfit(color: _muted, fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 20),
              _field(
                controller: _nameController,
                label: 'Shop Name',
                hint: 'e.g. Sri Mobiles, Erode',
                icon: Icons.storefront_rounded,
                validatorMsg: 'Shop name is required',
              ),
              const SizedBox(height: 14),
              _field(
                controller: _phoneController,
                label: 'Phone Number',
                hint: 'Phone Number',
                icon: Icons.phone,
                keyboardType: TextInputType.phone,
                validatorMsg: 'Phone is required',
              ),
              const SizedBox(height: 14),
              _field(
                controller: _addressController,
                label: 'Shop Address',
                hint: 'Shop Address',
                icon: Icons.location_on,
                maxLines: 2,
                validatorMsg: 'Address is required',
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _onSubmit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Theme.of(context).colorScheme.onSecondary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 0,
                  ),
                  child: _isSaving
                      ? SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Theme.of(context).colorScheme.onSecondary,
                          ),
                        )
                      : Text(
                          'Save & Continue',
                          style: GoogleFonts.outfit(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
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
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.outfit(
              color: _text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            maxLines: maxLines,
            style: GoogleFonts.outfit(color: _text, fontSize: 16),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: GoogleFonts.outfit(color: _muted, fontSize: 14),
              filled: true,
              fillColor: _surfaceVariant,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: _accent, width: 1.5),
              ),
              prefixIcon: Icon(icon, color: _accent),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? validatorMsg : null,
          ),
        ],
      ),
    );
  }
}
