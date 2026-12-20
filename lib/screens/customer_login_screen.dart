import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

// Phone cache warm-up on sign-in (Aug 11 2026).
import '../services/auth_service.dart';
import '../services/hive_cache.dart';
import '../services/local_sync_service.dart';
import '../services/session_service.dart';
import '../services/city_service.dart';
import '../config/city_config.dart';
import '../services/theme_context_extensions.dart';

// ================================================================
// CustomerLoginScreen — Sign Up (mobile-number-first) + Sign In
// ================================================================
// NEW (CTO mandate — Login Screen Redesign). Previously: a single
// "Continue with Google" button with NO mobile-number step and NO
// Firestore users/{uid} write anywhere in this file — sign-in just
// jumped straight to /dashboard. Redesigned per the CTO's explicit
// flow:
//   1. A mandatory mobile number field, shown first.
//   2. "Sign in with Google" (NEW USER path) — validates the mobile
//      number, signs in with Google, and writes that number into the
//      brand-new users/{uid} doc as part of account creation. Edge
//      case (CTO-confirmed): if this Google account turns out to
//      already have a users/{uid} doc (someone tapped the New-user
//      button by mistake), this treats it as an existing-user login
//      instead — the typed mobile number is simply discarded, nothing
//      is overwritten, and they go straight to the dashboard.
//   3. "Already have an account?" divider.
//   4. "Sign in here" (EXISTING USER path) — Google sign-in only, no
//      mobile number required or validated (CTO-confirmed) — for a
//      returning customer whose phone number is already on file.
//
// Both buttons share the exact same Google Sign-In mechanics as the
// original file (same GoogleSignIn config, same credential exchange) —
// only what happens with the resulting UserCredential differs.
class CustomerLoginScreen extends StatefulWidget {
  const CustomerLoginScreen({super.key});

  @override
  State<CustomerLoginScreen> createState() => _CustomerLoginScreenState();
}

class _CustomerLoginScreenState extends State<CustomerLoginScreen> {
  static const String _googleWebClientId =
      '357526153693-02b0behmsf3k720jujg3e8j82frj04q7.apps.googleusercontent.com';
  final TextEditingController _mobileController = TextEditingController();
  bool _loadingNewUser = false;
  bool _loadingExistingUser = false;
  String? _mobileError;

  @override
  void dispose() {
    _mobileController.dispose();
    super.dispose();
  }

  bool get _busy => _loadingNewUser || _loadingExistingUser;

  /// India-focused, matches the digit-count check already used
  /// elsewhere in this app (auth_service.dart's own phone validation
  /// convention) — 10 digits, optionally with a country code prefix
  /// the user typed themselves; we only care that at least 10 digits
  /// are present.
  bool _isValidMobile(String value) {
    final digitsOnly = value.replaceAll(RegExp(r'\D'), '');
    return digitsOnly.length >= 10;
  }

  Future<GoogleSignInAccount?> _pickGoogleAccount() async {
    final googleSignIn = GoogleSignIn(
      clientId: kIsWeb ? _googleWebClientId : null,
      serverClientId: kIsWeb ? null : _googleWebClientId,
      scopes: const ['email', 'profile'],
    );
    return googleSignIn.signIn();
  }

  Future<UserCredential?> _signInWithGoogleAccount(
      GoogleSignInAccount account) async {
    final googleAuth = await account.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );
    return FirebaseAuth.instance.signInWithCredential(credential);
  }

  Future<void> _afterSignIn(String uid) async {
    // Force refresh to fetch latest claims — unchanged from the
    // original file's behavior.
    await FirebaseAuth.instance.currentUser?.getIdToken(true);

    // ── Local-First: kick off background delta-sync after login ──
    final city = await CityService.getCurrentCity();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await SessionService().saveSession(
        userType: UserType.customer,
        uid: user.uid,
        email: user.email ?? '',
        displayName: user.displayName,
      );
    }
    unawaited(LocalSyncService.instance.syncAll(userId: uid, city: city));

    if (mounted) {
      await Navigator.pushNamedAndRemoveUntil(
          context, '/dashboard', (route) => false);
    }
  }

  // ── NEW USER path: mandatory mobile number, writes it into the
  // brand-new users/{uid} doc on account creation. ──
  Future<void> _signUpWithGoogle() async {
    final mobile = _mobileController.text.trim();
    if (!_isValidMobile(mobile)) {
      setState(() => _mobileError = 'Please enter a valid mobile number.');
      return;
    }
    setState(() {
      _mobileError = null;
      _loadingNewUser = true;
    });
    try {
      final account = await _pickGoogleAccount();
      if (account == null) {
        if (mounted) setState(() => _loadingNewUser = false);
        return;
      }
      final userCredential = await _signInWithGoogleAccount(account);
      final user = userCredential?.user;
      if (user == null) {
        if (mounted) setState(() => _loadingNewUser = false);
        return;
      }

      final userDocRef =
          FirebaseFirestore.instance.collection('users').doc(user.uid);
      final existingDoc = await userDocRef.get();

      if (!existingDoc.exists) {
        // Genuinely new account — this is where the typed mobile
        // number gets wired in, matching the established field-naming
        // convention this app already uses elsewhere (both
        // 'phoneNumber' and 'phone' are kept in sync — see
        // auth_service.dart's _saveUserData/completeProfileSetup,
        // which write both for the same reason: some existing
        // admin/hero screens still read only 'phone').
        await userDocRef.set({
          'uid': user.uid,
          'email': user.email,
          'name': user.displayName ?? '',
          'photoUrl': user.photoURL ?? '',
          'phoneNumber': mobile,
          'phone': mobile,
          'isSetupComplete': true,
          'city': citySlugFromName(await CityService.getCurrentCity()) ??
              kDefaultCity,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      // Phone cache (Aug 11 2026): warm it from the number we already
      // have, so this customer's first booking costs zero Firestore reads
      // and waits on nothing before the hero ping goes out. The
      // existing-user path below intentionally does not cache here (no
      // number in hand) — resolveCustomerPhone() does one cold read then
      // caches for good.
      if (!existingDoc.exists) {
        await AuthService().cacheCustomerPhone(user.uid, mobile);
        await HiveCache.cacheUserProfile({
          'uid': user.uid,
          'name': user.displayName ?? '',
          'email': user.email ?? '',
          'phone': mobile,
        });
      } else {
        final data = existingDoc.data() ?? {};
        final cachedPhone = (data['phoneNumber'] as String?) ??
            (data['phone'] as String?) ??
            '';
        await AuthService().cacheCustomerPhone(user.uid, cachedPhone);
        await HiveCache.cacheUserProfile({
          'uid': user.uid,
          'name': (data['name'] as String?) ?? user.displayName ?? '',
          'email': (data['email'] as String?) ?? user.email ?? '',
          'phone': cachedPhone,
        });
      }

      // FIX (CTO-confirmed edge case): existingDoc.exists == true means
      // this Google account already has an account — the typed mobile
      // number is intentionally discarded here (never overwrites an
      // existing profile), and this simply becomes a normal login.

      await _afterSignIn(user.uid);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sign up failed: $e'),
            backgroundColor: Colors.red[700],
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingNewUser = false);
    }
  }

  // ── EXISTING USER path: no mobile number required at all. ──
  Future<void> _signInExistingUser() async {
    setState(() => _loadingExistingUser = true);
    try {
      final account = await _pickGoogleAccount();
      if (account == null) {
        if (mounted) setState(() => _loadingExistingUser = false);
        return;
      }
      final userCredential = await _signInWithGoogleAccount(account);
      final user = userCredential?.user;
      if (user == null) {
        if (mounted) setState(() => _loadingExistingUser = false);
        return;
      }
      await _afterSignIn(user.uid);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sign in failed: $e'),
            backgroundColor: Colors.red[700],
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingExistingUser = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        elevation: 0,
        leading: IconButton(
          icon:
              Icon(Icons.arrow_back_ios_new_rounded,
                  color: context.colors.text),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            children: [
              const SizedBox(height: 24),
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      context.colors.accent,
                      context.colors.accentSecondary,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Center(
                  child: Text(
                    'NJ',
                    style: TextStyle(
                        color: context.colors.text,
                        fontSize: 28,
                        fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Create Your Account',
                style: TextStyle(
                    color: context.colors.text,
                    fontSize: 24,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Sign in to order food, groceries\nand book bike rides near you',
                style: TextStyle(
                    color: context.colors.mutedText,
                    fontSize: 13.5,
                    height: 1.5,),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),

              // ── Mandatory mobile number field (new-user path) ──
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Mobile Number',
                  style: TextStyle(
                      color: context.colors.mutedText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _mobileController,
                keyboardType: TextInputType.phone,
                style: TextStyle(color: context.colors.text, fontSize: 15),
                onChanged: (_) {
                  if (_mobileError != null) setState(() => _mobileError = null);
                },
                decoration: InputDecoration(
                  hintText: 'Enter your mobile number',
                  hintStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: Icon(Icons.phone_iphone_rounded,
                      color: context.colors.mutedText),
                  filled: true,
                  fillColor: context.colors.surface,
                  errorText: _mobileError,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.colors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.colors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        BorderSide(color: context.colors.accent, width: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // ── New-user Google Sign-In ──
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _busy ? null : _signUpWithGoogle,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    disabledBackgroundColor:
                        Colors.white.withValues(alpha: 0.4),
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: _loadingNewUser
                      ? SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.5, color: context.colors.accent),
                        )
                      : const _GoogleButtonLabel(label: 'Sign in with Google'),
                ),
              ),
              const SizedBox(height: 24),

              // ── "Already have an account?" divider ──
              Row(
                children: [
                  Expanded(child: Divider(color: context.colors.border)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('Already have an account?',
                        style:
                            TextStyle(
                                color: context.colors.mutedText,
                                fontSize: 12.5,),),
                  ),
                  Expanded(child: Divider(color: context.colors.border)),
                ],
              ),
              const SizedBox(height: 16),

              // ── Existing-user Google Sign-In — no mobile field required ──
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _busy ? null : _signInExistingUser,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.colors.text,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    side: BorderSide(color: context.colors.border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  child: _loadingExistingUser
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.5, color: context.colors.accent),
                        )
                      : const _GoogleButtonLabel(
                          label: 'Sign in here', dark: false),
                ),
              ),

              const SizedBox(height: 28),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'By continuing, you agree to our\nTerms of Service & Privacy Policy',
                  style: TextStyle(
                      color: context.colors.mutedText,
                      fontSize: 11,
                      height: 1.5,),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoogleButtonLabel extends StatelessWidget {
  const _GoogleButtonLabel({required this.label, this.dark = true});
  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(4)),
          child: const Center(
            child: Text('G',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF4285F4))),
          ),
        ),
        const SizedBox(width: 14),
        Text(
          label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: dark ? Colors.black87 : context.colors.text,
          ),
        ),
      ],
    );
  }
}
