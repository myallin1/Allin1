// ================================================================
// Registration Screen - User Type Selection & Registration
// Allin1 Super App v1.0
// ================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_service.dart';
import '../services/session_service.dart';
import '../services/theme_context_extensions.dart';
import 'dashboard_screen.dart';

class RegistrationScreen extends StatefulWidget {
  final UserType selectedUserType;

  const RegistrationScreen({
    required this.selectedUserType,
    super.key,
  });

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
        .add(EnumProperty<UserType>('selectedUserType', selectedUserType));
  }
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _usernameController = TextEditingController();
  final _phoneController = TextEditingController();

  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String? _usernameError;
  String? _generalError;

  late UserType _userType;

  @override
  void initState() {
    super.initState();
    _userType = widget.selectedUserType;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _usernameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  // ================================================================
  // Validate Username in Real-time
  // ================================================================
  Future<void> _validateUsername(String username) async {
    if (username.isEmpty) {
      setState(() => _usernameError = null);
      return;
    }

    final authService = AuthService();
    final formatError = authService.validateUsername(username);

    if (formatError != null) {
      setState(() => _usernameError = formatError);
      return;
    }

    // Check if username is taken
    final isTaken = await authService.isUsernameTaken(username);
    if (isTaken) {
      setState(() => _usernameError = 'Username is already taken');
    } else {
      setState(() => _usernameError = null);
    }
  }

  // ================================================================
  // Handle Registration
  // ================================================================
  Future<void> _handleRegister() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (_usernameError != null) {
      return;
    }

    setState(() {
      _isLoading = true;
      _generalError = null;
    });

    final authService = AuthService();
    final result = await authService.registerWithEmail(
      email: _emailController.text.trim(),
      password: _passwordController.text,
      username: _usernameController.text.trim(),
      userType: _userType,
      phoneNumber: _phoneController.text.trim().isEmpty
          ? null
          : _phoneController.text.trim(),
    );

    if (!mounted) {
      return;
    }

    setState(() => _isLoading = false);

    if (result.success) {
      // Navigate to appropriate dashboard
      _navigateToDashboard();
    } else {
      setState(() => _generalError = result.error);
    }
  }

  // ================================================================
  // Navigate to Dashboard based on User Type
  // ================================================================
  void _navigateToDashboard() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const DashboardScreen()),
    );
  }

  // ================================================================
  // Get User Type Display Name
  // ================================================================
  String get _userTypeDisplayName {
    switch (_userType) {
      case UserType.hero:
        return 'Hero (Driver)';
      case UserType.customer:
        return 'Customer';
      case UserType.admin:
        return 'Admin';
    }
  }

  // ================================================================
  // Get User Type Icon
  // ================================================================
  IconData get _userTypeIcon {
    switch (_userType) {
      case UserType.hero:
        return Icons.directions_car;
      case UserType.customer:
        return Icons.person;
      case UserType.admin:
        return Icons.admin_panel_settings;
    }
  }

  // ================================================================
  // Get User Type Color
  // ================================================================
  Color get _userTypeColor {
    switch (_userType) {
      case UserType.hero:
        return context.colors.accentSecondary;
      case UserType.customer:
        return context.colors.accent;
      case UserType.admin:
        return context.colors.accentTertiary;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: context.colors.appBarForeground),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Register as $_userTypeDisplayName',
          style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: context.colors.appBarForeground),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── User Type Badge ─────────────────────────────────
              Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  color: _userTypeColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: _userTypeColor.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(_userTypeIcon, color: _userTypeColor),
                    const SizedBox(width: 8),
                    Text(
                      _userTypeDisplayName,
                      style: GoogleFonts.outfit(
                        color: _userTypeColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // ── Username Field ─────────────────────────────────
              TextFormField(
                controller: _usernameController,
                style: TextStyle(color: context.colors.text),
                decoration: InputDecoration(
                  labelText: 'Username',
                  labelStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: Icon(Icons.alternate_email, color: context.colors.mutedText),
                  errorText: _usernameError,
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.accent),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Username is required';
                  }
                  return null;
                },
                onChanged: _validateUsername,
              ),

              const SizedBox(height: 16),

              // ── Email Field ─────────────────────────────────────
              TextFormField(
                controller: _emailController,
                style: TextStyle(color: context.colors.text),
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: 'Email',
                  labelStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: Icon(Icons.email, color: context.colors.mutedText),
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.accent),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Email is required';
                  }
                  if (!value.contains('@')) {
                    return 'Enter a valid email';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 16),

              // ── Phone Field ─────────────────────────────────────
              TextFormField(
                controller: _phoneController,
                style: TextStyle(color: context.colors.text),
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: 'Phone Number (Optional)',
                  labelStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: Icon(Icons.phone, color: context.colors.mutedText),
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.accent),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // ── Password Field ───────────────────────────────────
              TextFormField(
                controller: _passwordController,
                style: TextStyle(color: context.colors.text),
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Password',
                  labelStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: Icon(Icons.lock, color: context.colors.mutedText),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility
                          : Icons.visibility_off,
                      color: context.colors.mutedText,
                    ),
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                  ),
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.accent),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Password is required';
                  }
                  if (value.length < 6) {
                    return 'Password must be at least 6 characters';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 16),

              // ── Confirm Password Field ───────────────────────────
              TextFormField(
                controller: _confirmPasswordController,
                style: TextStyle(color: context.colors.text),
                obscureText: _obscureConfirmPassword,
                decoration: InputDecoration(
                  labelText: 'Confirm Password',
                  labelStyle: TextStyle(color: context.colors.mutedText),
                  prefixIcon: Icon(Icons.lock_outline, color: context.colors.mutedText),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureConfirmPassword
                          ? Icons.visibility
                          : Icons.visibility_off,
                      color: context.colors.mutedText,
                    ),
                    onPressed: () {
                      setState(
                        () =>
                            _obscureConfirmPassword = !_obscureConfirmPassword,
                      );
                    },
                  ),
                  filled: true,
                  fillColor: context.colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.colors.accent),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please confirm your password';
                  }
                  if (value != _passwordController.text) {
                    return 'Passwords do not match';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 24),

              // ── Error Message ─────────────────────────────────────
              if (_generalError != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.red, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _generalError!,
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 24),

              // ── Register Button ──────────────────────────────────
              ElevatedButton(
                onPressed: _isLoading ? null : _handleRegister,
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.colors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'Create Account',
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),

              const SizedBox(height: 16),

              // ── Login Link ───────────────────────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Already have an account? ',
                    style: TextStyle(color: context.colors.mutedText),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Text(
                      'Login',
                      style: TextStyle(
                        color: context.colors.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
