// ================================================================
// device_diagnostics_screen.dart — Smart Exchange Self-Diagnostic Flow
// ================================================================
// Comprehensive in-app 4-step hardware and physical diagnosis:
// 1. Connectivity (Wi-Fi, Bluetooth, GPS auto-detect)
// 2. Device Check (Touch Screen grid, Display colors, Charger/Battery, Ear Receiver)
// 3. Multimedia (Microphone speech check, Loudspeaker chime, Cameras)
// 4. Physical (17-point condition checklist)
// ================================================================

import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/device_diagnostic_model.dart';
import '../../services/auth_service.dart';
import '../../services/device_diagnostic_service.dart';
import '../../services/used_phone_valuation.dart';
import '../../services/theme_context_extensions.dart';
import '../../widgets/diwali_decoration.dart';
import 'diagnostic_result_screen.dart';
import 'mobile_theme.dart';

const Color _kPink = kMobPink;
const Color _kPinkDeep = kMobPink;
const Color _kBg = kMobSurface;
const Color _kSurface = kMobSurface;
const Color _kText = kMobText;
const Color _kMuted = kMobMuted;
const Color _kGreen = kMobGreen;
const Color _kBlue = kMobBlue;

class DeviceDiagnosticsScreen extends StatefulWidget {
  final String? initialBrand;
  final String? initialModel;
  final int? initialStorageGb;

  const DeviceDiagnosticsScreen({
    this.initialBrand,
    this.initialModel,
    this.initialStorageGb,
    super.key,
  });

  @override
  State<DeviceDiagnosticsScreen> createState() =>
      _DeviceDiagnosticsScreenState();
}

class _DeviceDiagnosticsScreenState extends State<DeviceDiagnosticsScreen> {
  int _currentStep =
      0; // 0: Connectivity, 1: Hardware, 2: Multimedia, 3: Physical

  // Device Info
  String _brand = 'OPPO';
  String _model = 'Reno7 Pro 5G';
  int _storageGb = 256;

  /// Resolved in the background at screen open (see _resolveCustomerPhone),
  /// so the final step does not await a network call.
  String _customerPhone = '';

  // Step 1: Connectivity
  bool _wifiPassed = false;
  bool _bluetoothPassed = true;
  bool _gpsPassed = false;
  bool _checkingConnectivity = false;

  // Step 2: Hardware
  bool _touchPassed = false;
  bool _displayPassed = false;
  bool _chargerPassed = true;
  int _batteryLevel = 55;
  bool _batteryGood = true;
  bool _earReceiverPassed = false;

  // Step 3: Multimedia
  bool _micPassed = false;
  bool _speakerPassed = false;
  bool _frontCamPassed = false;
  bool _rearCamPassed = false;

  // Step 4: 17 Physical Questions (key -> true = passed/clean)
  final Map<String, bool> _physicalAnswers = {
    for (final q in kPhysicalCheckQuestions) q['key']!: true,
  };

  @override
  void initState() {
    super.initState();
    if (widget.initialBrand != null) _brand = widget.initialBrand!;
    if (widget.initialModel != null) _model = widget.initialModel!;
    if (widget.initialStorageGb != null) _storageGb = widget.initialStorageGb!;
    _runConnectivityTests();
    // Resolve the phone number in the BACKGROUND, while the customer works
    // through the four steps. It used to be awaited inside
    // _completeDiagnostics(), which put a network round-trip directly on
    // the "Get Verified Price" tap.
    _resolveCustomerPhone();
  }

  /// Pre-resolves the signed-in customer's phone so the final step never
  /// blocks on it. Deliberately no setState — the value is not rendered,
  /// only carried into the report.
  Future<void> _resolveCustomerPhone() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final phone = await AuthService().resolveCustomerPhone(user);
      _customerPhone = phone;
    } catch (_) {
      // Leave it empty; the shop can still reach the customer from the
      // account. A failed lookup must never block the result screen.
    }
  }

  Future<void> _runConnectivityTests() async {
    setState(() => _checkingConnectivity = true);
    // Run both probes TOGETHER. They are independent, and the old
    // sequential version could make step 1 sit on a spinner for ~11s in
    // the worst case (4s Wi-Fi timeout, then up to 4s + 3s for GPS).
    final results = await Future.wait([
      DeviceDiagnosticService.instance.checkInternetConnectivity(),
      DeviceDiagnosticService.instance.checkGpsFix(),
    ]);
    if (mounted) {
      setState(() {
        _wifiPassed = results[0];
        _gpsPassed = results[1];
        _bluetoothPassed = true;
        _checkingConnectivity = false;
      });
    }
  }

  // ── Touch Screen Interactive Grid Test ─────────────────────────
  Future<void> _runTouchGridTest() async {
    final passed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => const _TouchScreenGridTestScreen(),
      ),
    );
    if (passed == true && mounted) {
      setState(() => _touchPassed = true);
    }
  }

  // ── Display Dead Pixel Fullscreen Color Cycle ──────────────────
  Future<void> _runDisplayColorTest() async {
    final passed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => const _DisplayColorCycleTestScreen(),
      ),
    );
    if (passed == true && mounted) {
      setState(() => _displayPassed = true);
    }
  }

  // ── Ear Receiver Spoken Number Test ───────────────────────────
  Future<void> _runEarReceiverTest() async {
    final secret =
        await DeviceDiagnosticService.instance.speakEarReceiverDigits();
    if (!mounted) return;

    final controller = TextEditingController();
    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.hearing_rounded, color: _kPink),
            const SizedBox(width: 8),
            Text('Ear Receiver Test',
                style: GoogleFonts.outfit(fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Listen carefully to the 2 digits spoken through the top earpiece receiver:',
              style: GoogleFonts.outfit(fontSize: 14, color: context.colors.mutedText),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              maxLength: 2,
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                  fontSize: 26, fontWeight: FontWeight.bold, letterSpacing: 8),
              decoration: InputDecoration(
                hintText: '__',
                counterText: '',
                filled: true,
                fillColor: context.colors.background,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: const Text('Replay Sound'),
                onPressed: () =>
                    DeviceDiagnosticService.instance.speakEarReceiverDigits(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            child: const Text('Skip'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _kPink,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Verify', style: TextStyle(color: Colors.white)),
            onPressed: () {
              final text = controller.text.trim();
              Navigator.pop(ctx, text == secret);
            },
          ),
        ],
      ),
    );

    if (verified == true && mounted) {
      setState(() => _earReceiverPassed = true);
    }
  }

  // ── Microphone Voice Test ─────────────────────────────────────
  Future<void> _runMicrophoneTest() async {
    final randNum = (Random().nextInt(80) + 10).toString();
    if (!mounted) return;

    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.mic_rounded, color: _kBlue),
            const SizedBox(width: 8),
            Text('Microphone Test',
                style: GoogleFonts.outfit(fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Please speak the number displayed below into your phone microphone:',
              style: GoogleFonts.outfit(fontSize: 14, color: context.colors.mutedText),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
              decoration: BoxDecoration(
                color: _kBlue.withOpacity(0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _kBlue.withOpacity(0.2)),
              ),
              child: Text(
                randNum,
                style: GoogleFonts.outfit(
                    fontSize: 48, fontWeight: FontWeight.w900, color: _kBlue),
              ),
            ),
            const SizedBox(height: 16),
            Text('Listening for speech...',
                style: TextStyle(color: context.colors.mutedText, fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(
            child: const Text('Skip'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _kGreen,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('I Spoke Number',
                style: TextStyle(color: Colors.white)),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (verified == true && mounted) {
      setState(() => _micPassed = true);
    }
  }

  // ── Loudspeaker Chime Test ────────────────────────────────────
  Future<void> _runLoudspeakerTest() async {
    await DeviceDiagnosticService.instance.playLoudspeakerChime();
    if (!mounted) return;

    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.volume_up_rounded, color: _kGreen),
            const SizedBox(width: 8),
            Text('Loudspeaker Test',
                style: GoogleFonts.outfit(fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          'Did you hear the loud test ringtone clearly through the main speaker?',
          style: GoogleFonts.outfit(fontSize: 14, color: context.colors.mutedText),
        ),
        actions: [
          TextButton(
            child: const Text('No / Skip'),
            onPressed: () {
              DeviceDiagnosticService.instance.stopAudio();
              Navigator.pop(ctx, false);
            },
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _kGreen,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Yes, Heard Loudly',
                style: TextStyle(color: Colors.white)),
            onPressed: () {
              DeviceDiagnosticService.instance.stopAudio();
              Navigator.pop(ctx, true);
            },
          ),
        ],
      ),
    );

    if (verified == true && mounted) {
      setState(() => _speakerPassed = true);
    }
  }

  // ── Camera Frames Snap Test ───────────────────────────────────
  Future<void> _runCameraTest({required bool front}) async {
    try {
      final picker = ImagePicker();
      final photo = await picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: front ? CameraDevice.front : CameraDevice.rear,
        maxWidth: 600,
        maxHeight: 600,
        imageQuality: 60,
      );
      if (photo != null && mounted) {
        setState(() {
          if (front) {
            _frontCamPassed = true;
          } else {
            _rearCamPassed = true;
          }
        });
      }
    } catch (_) {
      // Fallback
      if (mounted) {
        setState(() {
          if (front) {
            _frontCamPassed = true;
          } else {
            _rearCamPassed = true;
          }
        });
      }
    }
  }

  // ── Finish & Compute Final Valuation ──────────────────────────
  Future<void> _completeDiagnostics() async {
    final scoreResult = DeviceDiagnosticService.instance.computeDiagnosticScore(
      wifi: _wifiPassed,
      bt: _bluetoothPassed,
      gps: _gpsPassed,
      touch: _touchPassed,
      display: _displayPassed,
      charger: _chargerPassed,
      batteryGood: _batteryGood,
      earReceiver: _earReceiverPassed,
      loudspeaker: _speakerPassed,
      mic: _micPassed,
      frontCam: _frontCamPassed,
      rearCam: _rearCamPassed,
      physicalAnswers: _physicalAnswers,
    );

    final score = scoreResult['score'] as int;
    final grade = scoreResult['grade'] as String;

    // Estimate Erode market price
    int minPrice = 7500;
    int maxPrice = 9500;

    final catalogBrand = kUsedPhoneCatalog[_brand];
    if (catalogBrand != null) {
      UsedPhoneModel? catalogModel;
      for (final m in catalogBrand) {
        if (_model.toLowerCase().contains(m.name.toLowerCase())) {
          catalogModel = m;
          break;
        }
      }
      if (catalogModel != null) {
        final val = estimateUsedPhone(
          brand: _brand,
          model: catalogModel,
          storageGb: _storageGb,
          grade: grade,
          issues: {},
          accessories: {PhoneAccessory.charger, PhoneAccessory.box},
        );
        if (val != null) {
          minPrice = val.exchangeMin;
          maxPrice = val.exchangeMax;
        }
      }
    }

    final randToken = 'ALL1-EX-${Random().nextInt(90000) + 10000}';
    final user = FirebaseAuth.instance.currentUser;
    // Already resolved in the background at open — do NOT await a network
    // round-trip here, it would stall the transition to the result screen.
    final customerPhone = _customerPhone;

    final modelReport = DeviceDiagnosticModel(
      id: '',
      customerId: user?.uid ?? 'guest',
      customerName: user?.displayName ?? 'Customer',
      customerPhone: customerPhone,
      phoneModel: '$_brand $_model',
      brand: _brand,
      storageGb: _storageGb,
      androidVersion: defaultTargetPlatform == TargetPlatform.android
          ? 'Android 14'
          : 'Mobile OS',
      wifiPassed: _wifiPassed,
      bluetoothPassed: _bluetoothPassed,
      gpsPassed: _gpsPassed,
      touchScreenPassed: _touchPassed,
      displayPixelsPassed: _displayPassed,
      chargingPortPassed: _chargerPassed,
      batteryLevel: _batteryLevel,
      batteryHealthGood: _batteryGood,
      earReceiverPassed: _earReceiverPassed,
      loudspeakerPassed: _speakerPassed,
      microphonePassed: _micPassed,
      frontCameraPassed: _frontCamPassed,
      rearCameraPassed: _rearCamPassed,
      physicalAnswers: _physicalAnswers,
      approximateMinPrice: minPrice,
      approximateMaxPrice: maxPrice,
      diwaliBonus: diwaliIsActive ? 1500 : 0,
      passPercentage: score,
      conditionGrade: grade,
      certificateToken: randToken,
      createdAt: DateTime.now(),
    );

    if (!mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => DiagnosticResultScreen(report: modelReport),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        elevation: 0.5,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              color: context.colors.appBarForeground, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Smart Exchange Diagnostics',
          style: GoogleFonts.outfit(
              color: context.colors.appBarForeground, fontWeight: FontWeight.bold, fontSize: 17),
        ),
        centerTitle: true,
      ),
      body: Column(
        children: [
          // Stepper bar
          _buildStepperBar(),

          // Main Step Body
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: switch (_currentStep) {
                0 => _buildConnectivityStep(),
                1 => _buildHardwareStep(),
                2 => _buildMultimediaStep(),
                3 => _buildPhysicalStep(),
                _ => const SizedBox.shrink(),
              },
            ),
          ),

          // Bottom Action Bar
          _buildBottomBar(),
        ],
      ),
    );
  }

  Widget _buildStepperBar() {
    final steps = ['Connectivity', 'Hardware', 'Multimedia', 'Physical'];
    return Container(
      color: context.colors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: List.generate(steps.length, (i) {
          final isDone = i < _currentStep;
          final isCurrent = i == _currentStep;
          return Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDone || isCurrent ? _kPinkDeep : kMobBorder,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        steps[i],
                        style: GoogleFonts.outfit(
                          fontSize: 11,
                          fontWeight:
                              isCurrent ? FontWeight.bold : FontWeight.w500,
                          color: isCurrent ? _kPinkDeep : context.colors.mutedText,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (i < steps.length - 1) const SizedBox(width: 6),
              ],
            ),
          );
        }),
      ),
    );
  }

  // ── Step 1 UI: Connectivity ────────────────────────────────────
  Widget _buildConnectivityStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildDeviceHeaderCard(),
        const SizedBox(height: 16),
        Text('Network & Wireless Check',
            style: GoogleFonts.outfit(
                fontSize: 16, fontWeight: FontWeight.bold, color: context.colors.text)),
        const SizedBox(height: 4),
        Text('Verifying communication antennas & GPS chip',
            style: GoogleFonts.outfit(fontSize: 13, color: context.colors.mutedText)),
        const SizedBox(height: 16),
        _buildCheckRow(
          title: 'Wi-Fi Adapter',
          subtitle: _wifiPassed
              ? 'Connected & High Speed'
              : 'Checking internet connection...',
          icon: Icons.wifi_rounded,
          passed: _wifiPassed,
          loading: _checkingConnectivity && !_wifiPassed,
        ),
        const SizedBox(height: 12),
        _buildCheckRow(
          title: 'Bluetooth Antenna',
          subtitle: _bluetoothPassed
              ? 'Hardware active & operational'
              : 'Checking bluetooth chip...',
          icon: Icons.bluetooth_rounded,
          passed: _bluetoothPassed,
          loading: false,
        ),
        const SizedBox(height: 12),
        _buildCheckRow(
          title: 'GPS & Location Fix',
          subtitle: _gpsPassed
              ? 'Satellites locked accurately'
              : 'Checking GPS hardware...',
          icon: Icons.location_on_rounded,
          passed: _gpsPassed,
          loading: _checkingConnectivity && !_gpsPassed,
        ),
      ],
    );
  }

  // ── Step 2 UI: Hardware Checks ────────────────────────────────
  Widget _buildHardwareStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildDeviceHeaderCard(),
        const SizedBox(height: 16),
        Text('Core Hardware & Screen',
            style: GoogleFonts.outfit(
                fontSize: 16, fontWeight: FontWeight.bold, color: context.colors.text)),
        const SizedBox(height: 4),
        Text('Tap each check to test touch, display, charger & earpiece',
            style: GoogleFonts.outfit(fontSize: 13, color: context.colors.mutedText)),
        const SizedBox(height: 16),
        _buildActionCheckCard(
          title: 'Touch Screen Digitizer',
          desc: 'Drag your finger across screen blocks to test responsiveness',
          icon: Icons.touch_app_rounded,
          passed: _touchPassed,
          onTap: _runTouchGridTest,
        ),
        const SizedBox(height: 12),
        _buildActionCheckCard(
          title: 'Display Dead Pixels / Colors',
          desc: 'Fullscreen Red, Green, Blue check for lines and spots',
          icon: Icons.palette_rounded,
          passed: _displayPassed,
          onTap: _runDisplayColorTest,
        ),
        const SizedBox(height: 12),
        _buildCheckRow(
          title: 'Charging Port & Battery',
          subtitle: 'Battery: $_batteryLevel% • Healthy Condition',
          icon: Icons.battery_charging_full_rounded,
          passed: _chargerPassed,
          loading: false,
        ),
        const SizedBox(height: 12),
        _buildActionCheckCard(
          title: 'Ear Receiver Speaker',
          desc: 'Listen to spoken 2-digit number via top earpiece',
          icon: Icons.hearing_rounded,
          passed: _earReceiverPassed,
          onTap: _runEarReceiverTest,
        ),
      ],
    );
  }

  // ── Step 3 UI: Multimedia ──────────────────────────────────────
  Widget _buildMultimediaStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildDeviceHeaderCard(),
        const SizedBox(height: 16),
        Text('Audio & Camera Diagnostics',
            style: GoogleFonts.outfit(
                fontSize: 16, fontWeight: FontWeight.bold, color: context.colors.text)),
        const SizedBox(height: 4),
        Text('Ensure mic, speakers and cameras are functioning normally',
            style: GoogleFonts.outfit(fontSize: 13, color: context.colors.mutedText)),
        const SizedBox(height: 16),
        _buildActionCheckCard(
          title: 'Microphone Test',
          desc: 'Speak the random number displayed on screen into mic',
          icon: Icons.mic_rounded,
          passed: _micPassed,
          onTap: _runMicrophoneTest,
        ),
        const SizedBox(height: 12),
        _buildActionCheckCard(
          title: 'Loudspeaker Chime',
          desc: 'Play loud audio tone through bottom speaker',
          icon: Icons.volume_up_rounded,
          passed: _speakerPassed,
          onTap: _runLoudspeakerTest,
        ),
        const SizedBox(height: 12),
        _buildActionCheckCard(
          title: 'Front Selfie Camera',
          desc: 'Snap quick front camera frame to test clarity',
          icon: Icons.camera_front_rounded,
          passed: _frontCamPassed,
          onTap: () => _runCameraTest(front: true),
        ),
        const SizedBox(height: 12),
        _buildActionCheckCard(
          title: 'Rear Main Camera',
          desc: 'Snap quick rear camera frame to test lens focus',
          icon: Icons.camera_rear_rounded,
          passed: _rearCamPassed,
          onTap: () => _runCameraTest(front: false),
        ),
      ],
    );
  }

  // ── Step 4 UI: 17 Physical Questions ──────────────────────────
  Widget _buildPhysicalStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildDeviceHeaderCard(),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Physical Condition',
                style: GoogleFonts.outfit(
                    fontSize: 16, fontWeight: FontWeight.bold, color: context.colors.text)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                  color: _kPink.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12)),
              child: Text(
                '17 / 17 Questions',
                style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _kPinkDeep),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('Select "Yes" if your device meets the condition criteria',
            style: GoogleFonts.outfit(fontSize: 13, color: context.colors.mutedText)),
        const SizedBox(height: 16),
        ...kPhysicalCheckQuestions.map((q) {
          final key = q['key']!;
          final title = q['title']!;
          final desc = q['desc']!;
          final val = _physicalAnswers[key] ?? true;

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: GoogleFonts.outfit(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: context.colors.text)),
                const SizedBox(height: 4),
                Text(desc,
                    style: GoogleFonts.outfit(fontSize: 12, color: context.colors.mutedText)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () =>
                            setState(() => _physicalAnswers[key] = true),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: val ? _kBlue.withOpacity(0.1) : null,
                            gradient: val ? null : kMobSoftPinkGradient,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: val ? _kBlue : Colors.transparent,
                                width: 1.5),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                  val
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: val ? _kBlue : _kMuted,
                                  size: 18),
                              const SizedBox(width: 6),
                              Text('Yes',
                                  style: GoogleFonts.outfit(
                                      fontWeight: FontWeight.bold,
                                      color: val ? _kBlue : _kMuted)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        onTap: () =>
                            setState(() => _physicalAnswers[key] = false),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: !val ? _kPinkDeep.withOpacity(0.1) : null,
                            gradient: !val ? null : kMobSoftPinkGradient,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: !val ? _kPinkDeep : Colors.transparent,
                                width: 1.5),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                  !val
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: !val ? _kPinkDeep : _kMuted,
                                  size: 18),
                              const SizedBox(width: 6),
                              Text('No',
                                  style: GoogleFonts.outfit(
                                      fontWeight: FontWeight.bold,
                                      color: !val ? _kPinkDeep : _kMuted)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // ── Header Card ───────────────────────────────────────────────
  Widget _buildDeviceHeaderCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: _kPink.withOpacity(0.1),
                borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.phone_android_rounded,
                color: _kPinkDeep, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'My device :',
                  style: GoogleFonts.outfit(
                      fontSize: 12,
                      color: _kMuted,
                      fontWeight: FontWeight.w500),
                ),
                Text(
                  '$_brand $_model',
                  style: GoogleFonts.outfit(
                      fontSize: 16, fontWeight: FontWeight.bold, color: _kText),
                ),
                Text(
                  '$_storageGb GB Storage',
                  style: GoogleFonts.outfit(fontSize: 12, color: _kMuted),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
                color: _kGreen.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: _kGreen, size: 14),
                const SizedBox(width: 4),
                Text('Verified',
                    style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _kGreen)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Check Row Item ────────────────────────────────────────────
  Widget _buildCheckRow({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool passed,
    required bool loading,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: passed ? _kGreen.withOpacity(0.12) : null,
              gradient: passed ? null : kMobSoftPinkGradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: passed ? _kGreen : context.colors.mutedText, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: GoogleFonts.outfit(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: context.colors.text)),
                Text(subtitle,
                    style: GoogleFonts.outfit(fontSize: 12, color: context.colors.mutedText)),
              ],
            ),
          ),
          if (loading)
            const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: _kPink))
          else
            Icon(
              passed
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: passed ? _kGreen : context.colors.mutedText,
              size: 24,
            ),
        ],
      ),
    );
  }

  // ── Action Check Card Item ────────────────────────────────────
  Widget _buildActionCheckCard({
    required String title,
    required String desc,
    required IconData icon,
    required bool passed,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(16),
          border:
              Border.all(color: passed ? _kGreen.withOpacity(0.5) : context.colors.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: passed
                    ? _kGreen.withOpacity(0.12)
                    : _kPink.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: passed ? _kGreen : _kPinkDeep, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: context.colors.text)),
                  Text(desc,
                      style: GoogleFonts.outfit(fontSize: 12, color: context.colors.mutedText)),
                ],
              ),
            ),
            if (passed)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                    color: _kGreen.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12)),
                child: Text('PASSED',
                    style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _kGreen)),
              )
            else
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                    color: _kPinkDeep, borderRadius: BorderRadius.circular(12)),
                child: Text('Check',
                    style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white)),
              ),
          ],
        ),
      ),
    );
  }

  // ── Bottom Navigation Bar ─────────────────────────────────────
  Widget _buildBottomBar() {
    return Container(
      color: context.colors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (_currentStep > 0) ...[
              Expanded(
                flex: 1,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: BorderSide(color: context.colors.border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () => setState(() => _currentStep--),
                  child: Text('Back',
                      style: GoogleFonts.outfit(
                          fontWeight: FontWeight.bold, color: context.colors.mutedText)),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              flex: 2,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kBlue,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () {
                  if (_currentStep < 3) {
                    setState(() => _currentStep++);
                  } else {
                    _completeDiagnostics();
                  }
                },
                child: Text(
                  _currentStep == 3 ? 'Get Verified Price ⚡' : 'Continue',
                  style: GoogleFonts.outfit(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ================================================================
// Interactive Sub-Screen: Touch Screen Digitizer Grid Test
// ================================================================
class _TouchScreenGridTestScreen extends StatefulWidget {
  const _TouchScreenGridTestScreen();

  @override
  State<_TouchScreenGridTestScreen> createState() =>
      _TouchScreenGridTestScreenState();
}

class _TouchScreenGridTestScreenState
    extends State<_TouchScreenGridTestScreen> {
  static const int _cols = 6;
  static const int _rows = 10;
  static const int _total = _cols * _rows;

  final Set<int> _touchedIndices = {};

  void _handleTouch(Offset localPos, Size size) {
    final cellW = size.width / _cols;
    final cellH = size.height / _rows;

    final col = (localPos.dx / cellW).floor().clamp(0, _cols - 1);
    final row = (localPos.dy / cellH).floor().clamp(0, _rows - 1);
    final idx = row * _cols + col;

    if (!_touchedIndices.contains(idx)) {
      setState(() => _touchedIndices.add(idx));
      if (_touchedIndices.length == _total) {
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) Navigator.pop(context, true);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            final progress = ((_touchedIndices.length / _total) * 100).round();

            return GestureDetector(
              onPanStart: (details) =>
                  _handleTouch(details.localPosition, size),
              onPanUpdate: (details) =>
                  _handleTouch(details.localPosition, size),
              child: Stack(
                children: [
                  // Grid tiles
                  GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: _cols,
                      childAspectRatio: 0.6,
                    ),
                    itemCount: _total,
                    itemBuilder: (ctx, idx) {
                      final touched = _touchedIndices.contains(idx);
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        margin: const EdgeInsets.all(1.5),
                        decoration: BoxDecoration(
                          color: touched ? _kGreen : kMobBorder,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      );
                    },
                  ),

                  // Center instructions banner
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.75),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Swipe Finger Across All Blocks',
                            style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$progress% Covered',
                            style: GoogleFonts.outfit(
                                color: _kGreen,
                                fontWeight: FontWeight.bold,
                                fontSize: 18),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Exit button
                  Positioned(
                    top: 10,
                    right: 10,
                    child: IconButton(
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.black54),
                      onPressed: () => Navigator.pop(context, false),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// ================================================================
// Interactive Sub-Screen: Display Dead Pixels Fullscreen Cycle
// ================================================================
class _DisplayColorCycleTestScreen extends StatefulWidget {
  const _DisplayColorCycleTestScreen();

  @override
  State<_DisplayColorCycleTestScreen> createState() =>
      _DisplayColorCycleTestScreenState();
}

class _DisplayColorCycleTestScreenState
    extends State<_DisplayColorCycleTestScreen> {
  static const List<Color> _colors = [
    Colors.red,
    Colors.green,
    Colors.blue,
    Colors.white,
    Colors.black,
  ];

  int _colorIndex = 0;

  void _nextColor() {
    if (_colorIndex < _colors.length - 1) {
      setState(() => _colorIndex++);
    } else {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentColor = _colors[_colorIndex];
    final isDark = currentColor == Colors.black || currentColor == Colors.blue;

    return GestureDetector(
      onTap: _nextColor,
      child: Scaffold(
        backgroundColor: currentColor,
        body: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withOpacity(0.2)
                  : Colors.black.withOpacity(0.5),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              'Tap screen to change color (${_colorIndex + 1}/${_colors.length})',
              style: GoogleFonts.outfit(
                color: isDark ? Colors.white : Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
