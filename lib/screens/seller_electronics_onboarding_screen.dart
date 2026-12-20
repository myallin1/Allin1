// ================================================================
// SellerElectronicsOnboardingScreen — MINIMAL, intentionally.
//
// Same reasoning as seller_grocery_onboarding_screen.dart: exists so
// the vertical picker has somewhere real to route an Electronics
// seller and businessVertical is written/routed correctly end-to-end.
// Does NOT invent what a real electronics seller's registration should
// collect (product categories? repair services vs retail? warranty
// terms?) — and notably, this app already has a customer-facing
// electronics REPAIR flow (NJ Tech Store -> electronics_service
// requests -> admin assigns to a Hero) built earlier. Whether an
// "Electronics Seller" account should plug into that same
// service_requests pipeline, or be a separate retail-product listing
// concept entirely, is a real product decision for Nizam — not
// something to guess here. For now: basic profile only.
// ================================================================
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/food_models.dart';
import '../services/food_seller_service.dart';
import 'seller_electronics_dashboard_screen.dart';

class SellerElectronicsOnboardingScreen extends StatefulWidget {
  const SellerElectronicsOnboardingScreen({super.key});

  @override
  State<SellerElectronicsOnboardingScreen> createState() =>
      _SellerElectronicsOnboardingScreenState();
}

class _SellerElectronicsOnboardingScreenState
    extends State<SellerElectronicsOnboardingScreen> {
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
        category: 'electronics',
        subCategory: '',
        address: _addressController.text.trim(),
        latitude: 0,
        longitude: 0,
        phone: _phoneController.text.trim(),
        isOpen: false,
        createdAt: now,
        updatedAt: now,
        businessVertical: 'electronics',
      );

      await _service.createSellerProfile(seller);
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => const SellerElectronicsDashboardScreen(),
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
          'Electronics Shop Registration',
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
                  color: _surfaceVariant,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _border),
                ),
                child: Text(
                  'Full electronics seller tools are coming soon. For now '
                  'this saves your basic shop profile so you can be '
                  'reached — Nizam will finalize what electronics sellers '
                  'need next.',
                  style: GoogleFonts.outfit(color: _muted, fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 20),
              _field(
                controller: _nameController,
                label: 'Shop Name',
                hint: 'e.g. NJ Tech Erode',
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
                              fontSize: 16, fontWeight: FontWeight.w600,),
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
          Text(label,
              style: GoogleFonts.outfit(
                  color: _text, fontSize: 14, fontWeight: FontWeight.w600,),),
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
