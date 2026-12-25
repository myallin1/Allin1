// ================================================================
// diagnostic_result_screen.dart — Customer Diagnostic Valuation & Token
// ================================================================
// Displays customer-facing approximate valuation, festive Diwali bonus,
// verified health score, and generates exchange certificate.
// Dispatches full report to Firestore to alert Admin phone instantly.
// ================================================================

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/device_diagnostic_model.dart';
import '../../services/auth_prompt_service.dart';
import '../../services/auth_service.dart';
import '../../services/device_diagnostic_service.dart';
import '../../services/theme_context_extensions.dart';
import '../../services/used_phone_valuation.dart';
import '../../widgets/diwali_decoration.dart';
import '../service_request_tracking_screen.dart';

class DiagnosticResultScreen extends StatefulWidget {
  final DeviceDiagnosticModel report;

  const DiagnosticResultScreen({
    required this.report,
    super.key,
  });

  @override
  State<DiagnosticResultScreen> createState() => _DiagnosticResultScreenState();
}

class _DiagnosticResultScreenState extends State<DiagnosticResultScreen> {
  Color get _kPink => context.colors.accent;
  Color get _kPinkDeep => context.colors.accent;
  Color get _kBg => context.colors.background;
  Color get _kSurface => context.colors.surface;
  Color get _kText => context.colors.text;
  Color get _kMuted => context.colors.mutedText;
  Color get _kGreen => context.colors.accentTertiary;
  Color get _kBlue => context.colors.accentSecondary;

  final _phoneCtrl = TextEditingController();
  String _selectedFulfillment =
      'store_walkin'; // 'store_walkin' or 'hero_doorstep'
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _phoneCtrl.text = widget.report.customerPhone;
    if (_phoneCtrl.text.isEmpty) _fetchPhone();
  }

  Future<void> _fetchPhone() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final p = await AuthService().resolveCustomerPhone(user);
      if (mounted && p.isNotEmpty && _phoneCtrl.text.isEmpty) {
        _phoneCtrl.text = p;
      }
    }
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitReport() async {
    if (_submitting) return;

    if (_phoneCtrl.text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Please enter a valid 10-digit phone number')),
      );
      return;
    }

    if (!await requireRealAuth(context,
        reason: 'Sign in to claim your exchange value')) {
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !mounted) return;

    setState(() => _submitting = true);

    try {
      final updatedReport = DeviceDiagnosticModel(
        id: widget.report.id,
        customerId: user.uid,
        customerName: user.displayName ?? 'Customer',
        customerPhone: _phoneCtrl.text.trim(),
        phoneModel: widget.report.phoneModel,
        brand: widget.report.brand,
        storageGb: widget.report.storageGb,
        androidVersion: widget.report.androidVersion,
        wifiPassed: widget.report.wifiPassed,
        bluetoothPassed: widget.report.bluetoothPassed,
        gpsPassed: widget.report.gpsPassed,
        touchScreenPassed: widget.report.touchScreenPassed,
        displayPixelsPassed: widget.report.displayPixelsPassed,
        chargingPortPassed: widget.report.chargingPortPassed,
        batteryLevel: widget.report.batteryLevel,
        batteryHealthGood: widget.report.batteryHealthGood,
        earReceiverPassed: widget.report.earReceiverPassed,
        loudspeakerPassed: widget.report.loudspeakerPassed,
        microphonePassed: widget.report.microphonePassed,
        frontCameraPassed: widget.report.frontCameraPassed,
        rearCameraPassed: widget.report.rearCameraPassed,
        physicalAnswers: widget.report.physicalAnswers,
        approximateMinPrice: widget.report.approximateMinPrice,
        approximateMaxPrice: widget.report.approximateMaxPrice,
        diwaliBonus: widget.report.diwaliBonus,
        passPercentage: widget.report.passPercentage,
        conditionGrade: widget.report.conditionGrade,
        certificateToken: widget.report.certificateToken,
        createdAt: DateTime.now(),
      );

      final requestId =
          await DeviceDiagnosticService.instance.submitDiagnosticReport(
        report: updatedReport,
      );

      if (!mounted) return;

      // Show confirmation dialog with Certificate details
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Row(
            children: [
              Icon(Icons.verified_rounded, color: _kGreen, size: 28),
              const SizedBox(width: 8),
              Text('Exchange Locked!',
                  style: GoogleFonts.outfit(fontWeight: FontWeight.bold)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your diagnostic certificate has been submitted to NJ Tech Admin:',
                style: GoogleFonts.outfit(fontSize: 14, color: _kMuted),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _kBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: context.colors.border),
                ),
                child: Column(
                  children: [
                    Text('Certificate ID',
                        style:
                            GoogleFonts.outfit(fontSize: 12, color: _kMuted)),
                    const SizedBox(height: 4),
                    Text(
                      widget.report.certificateToken,
                      style: GoogleFonts.outfit(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: _kPinkDeep,
                          letterSpacing: 2),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Valid for 48 hours at NJ Tech Erode',
                      style: GoogleFonts.outfit(
                          fontSize: 11,
                          color: _kGreen,
                          fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Our store team will contact you shortly to verify device exchange or spot payout!',
                style: GoogleFonts.outfit(fontSize: 13, color: _kText),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _kPinkDeep,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('View Request Tracking',
                  style: TextStyle(color: Colors.white)),
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ServiceRequestTrackingScreen(
                      requestId: requestId,
                      requestType: 'electronics_service',
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to submit: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final minTot =
        widget.report.approximateMinPrice + widget.report.diwaliBonus;
    final maxTot =
        widget.report.approximateMaxPrice + widget.report.diwaliBonus;

    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kSurface,
        elevation: 0.5,
        title: Text(
          'Diagnostic Report',
          style: GoogleFonts.outfit(
              color: _kText, fontWeight: FontWeight.bold, fontSize: 18),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Main Valuation Card ────────────────────────────────
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [context.colors.text, context.colors.text],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: _kGreen.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _kGreen.withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.verified_rounded,
                                color: _kGreen, size: 14),
                            const SizedBox(width: 4),
                            Text(
                              '${widget.report.passPercentage}% Verified',
                              style: GoogleFonts.outfit(
                                  color: _kGreen,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (widget.report.diwaliBonus > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            diwaliIsActive
                                ? 'Diwali Bonus Included'
                                : 'Earlier bonus included',
                            style: GoogleFonts.outfit(
                                color: Colors.amber,
                                fontWeight: FontWeight.bold,
                                fontSize: 11),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Approximate Exchange Value',
                    style:
                        GoogleFonts.outfit(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '₹${formatRupees(minTot)} – ₹${formatRupees(maxTot)}',
                        style: GoogleFonts.outfit(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Base Market Value:',
                            style: GoogleFonts.outfit(
                                color: Colors.white70, fontSize: 12)),
                        Text(
                          '₹${formatRupees(widget.report.approximateMinPrice)} – ₹${formatRupees(widget.report.approximateMaxPrice)}',
                          style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (widget.report.diwaliBonus > 0)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                              diwaliIsActive
                                  ? 'Diwali Exchange Bonus:'
                                  : 'Earlier bonus:',
                              style: GoogleFonts.outfit(
                                  color: Colors.amber, fontSize: 12)),
                          Text(
                            '+₹${formatRupees(widget.report.diwaliBonus)} Extra',
                            style: GoogleFonts.outfit(
                                color: Colors.amber,
                                fontWeight: FontWeight.bold,
                                fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // ── Diagnostic Certificate Token Card ─────────────────
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _kSurface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: context.colors.border),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _kPink.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.qr_code_2_rounded,
                        color: _kPinkDeep, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Verified Certificate ID',
                            style: GoogleFonts.outfit(
                                fontSize: 11, color: _kMuted)),
                        Text(
                          widget.report.certificateToken,
                          style: GoogleFonts.outfit(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: _kText),
                        ),
                        Text(
                          'Hardware Condition: ${widget.report.conditionGrade}',
                          style: GoogleFonts.outfit(
                              fontSize: 12,
                              color: _kGreen,
                              fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ── Fulfillment Options ───────────────────────────────
            Text('Choose Exchange Method',
                style: GoogleFonts.outfit(
                    fontSize: 16, fontWeight: FontWeight.bold, color: _kText)),
            const SizedBox(height: 10),

            _buildFulfillmentTile(
              id: 'store_walkin',
              title: 'NJ Tech Store Walk-in (Erode)',
              desc:
                  'Visit our store directly. Instant spot counter payout or exchange with your dream phone in 5 minutes!',
              icon: Icons.storefront_rounded,
              badge: 'Instant Handover',
            ),
            const SizedBox(height: 10),
            _buildFulfillmentTile(
              id: 'hero_doorstep',
              title: 'Hero Doorstep Delivery',
              desc:
                  'An Allin1 Super Hero brings your new phone to your doorstep and collects this verified phone.',
              icon: Icons.two_wheeler_rounded,
              badge: 'Home Comfort',
            ),

            const SizedBox(height: 20),

            // ── Contact Phone Number ──────────────────────────────
            Text('Contact Phone Number',
                style: GoogleFonts.outfit(
                    fontSize: 15, fontWeight: FontWeight.bold, color: _kText)),
            const SizedBox(height: 8),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              decoration: InputDecoration(
                hintText: 'Enter 10-digit mobile number',
                prefixIcon:
                    Icon(Icons.phone_iphone_rounded, color: _kPinkDeep),
                counterText: '',
                filled: true,
                fillColor: _kSurface,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: context.colors.border)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: context.colors.border)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: _kPinkDeep, width: 2)),
              ),
            ),

            const SizedBox(height: 24),

            // ── Submit Button ─────────────────────────────────────
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kBlue,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18)),
                ),
                onPressed: _submitting ? null : _submitReport,
                child: _submitting
                    ? const CircularProgressIndicator(color: Colors.white)
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.send_rounded,
                              color: Colors.white, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Lock In My Exchange Value',
                            style: GoogleFonts.outfit(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildFulfillmentTile({
    required String id,
    required String title,
    required String desc,
    required IconData icon,
    required String badge,
  }) {
    final isSelected = _selectedFulfillment == id;
    return InkWell(
      onTap: () => setState(() => _selectedFulfillment = id),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _kSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? _kBlue : context.colors.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isSelected ? _kBlue.withValues(alpha: 0.1) : null,
                gradient: isSelected
                    ? null
                    : LinearGradient(
                        colors: [context.colors.surface, context.colors.subtleFill],
                      ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: isSelected ? _kBlue : _kMuted, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(title,
                            style: GoogleFonts.outfit(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: _kText)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _kGreen.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(badge,
                            style: GoogleFonts.outfit(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: _kGreen)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(desc,
                      style: GoogleFonts.outfit(fontSize: 12, color: _kMuted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
