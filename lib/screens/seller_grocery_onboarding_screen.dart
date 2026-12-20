// ================================================================
// SellerGroceryOnboardingScreen — MINIMAL, intentionally.
//
// This exists so the Hotel/Grocery/Electronics vertical picker has
// somewhere real to send a Grocery seller, and so businessVertical
// actually gets written and routed correctly end-to-end. It does NOT
// attempt to guess what a real grocery seller's registration should
// collect (stock categories? weight-based pricing? delivery radius?)
// — those are product decisions that need Nizam's input, not something
// to invent here. Collects only name/phone/address, same as any
// seller needs at minimum, then drops the seller into
// SellerGroceryDashboardScreen's "coming soon" placeholder.
// ================================================================
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/food_models.dart';
import '../services/food_seller_service.dart';
import 'seller_grocery_dashboard_screen.dart';

const Color _teal = Color(0xFF11998E);

class SellerGroceryOnboardingScreen extends StatefulWidget {
  const SellerGroceryOnboardingScreen({super.key});

  @override
  State<SellerGroceryOnboardingScreen> createState() =>
      _SellerGroceryOnboardingScreenState();
}

class _SellerGroceryOnboardingScreenState
    extends State<SellerGroceryOnboardingScreen> {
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
        category: 'grocery',
        subCategory: '',
        address: _addressController.text.trim(),
        latitude: 0,
        longitude: 0,
        phone: _phoneController.text.trim(),
        isOpen: false,
        createdAt: now,
        updatedAt: now,
        businessVertical: 'grocery',
      );

      await _service.createSellerProfile(seller);
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => const SellerGroceryDashboardScreen(),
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
    final theme = Theme.of(context);
    final text = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    final card = theme.colorScheme.surface;
    final card2 = theme.colorScheme.surfaceContainerHighest;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: card,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: text),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Grocery Store Registration',
           style: GoogleFonts.outfit(color: text, fontWeight: FontWeight.w600),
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
                   color: card2,
                  borderRadius: BorderRadius.circular(12),
                   border: Border.all(color: theme.dividerColor),
                ),
                child: Text(
                  'Full grocery seller tools (inventory, stock, pricing) '
                  'are coming soon. For now this saves your basic store '
                  'profile so you can be reached — Nizam will finalize '
                  'what grocery sellers need next.',
                   style: GoogleFonts.outfit(color: muted, fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 20),
               _field(
                 context: context,
                controller: _nameController,
                label: 'Store Name',
                hint: 'e.g. Allin1 Fresh Mart',
                icon: Icons.storefront_rounded,
                validatorMsg: 'Store name is required',
              ),
              const SizedBox(height: 14),
               _field(
                 context: context,
                controller: _phoneController,
                label: 'Phone Number',
                hint: 'Phone Number',
                icon: Icons.phone,
                keyboardType: TextInputType.phone,
                validatorMsg: 'Phone is required',
              ),
              const SizedBox(height: 14),
               _field(
                 context: context,
                controller: _addressController,
                label: 'Store Address',
                hint: 'Store Address',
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
                    backgroundColor: _teal,
                    foregroundColor: Colors.white,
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
    required BuildContext context,
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required String validatorMsg,
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    final theme = Theme.of(context);
    final text = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    final card = theme.colorScheme.surface;
    final card2 = theme.colorScheme.surfaceContainerHighest;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: GoogleFonts.outfit(
                  color: text, fontSize: 14, fontWeight: FontWeight.w600,),),
          const SizedBox(height: 10),
          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            maxLines: maxLines,
             style: GoogleFonts.outfit(color: text, fontSize: 16),
            decoration: InputDecoration(
              hintText: hint,
               hintStyle: GoogleFonts.outfit(color: muted, fontSize: 14),
              filled: true,
               fillColor: card2,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                 borderSide: BorderSide(color: _teal, width: 1.5),
              ),
              prefixIcon: Icon(icon, color: _teal),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? validatorMsg : null,
          ),
        ],
      ),
    );
  }
}
