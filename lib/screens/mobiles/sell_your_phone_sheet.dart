// ================================================================
// "Sell or exchange your phone" — 4-step evaluation wizard
// ================================================================
// The customer-submitted half of the Used Mobiles flow.
//
// 1. Phone      — brand, model, storage (or "not listed" free text)
// 2. Condition  — grade, damage, accessories
// 3. Photos     — front (required) and back
// 4. Evaluation — the photos are read by a vision model (Gemini via
//                 PhoneConditionVisionService) and the price RANGE is
//                 computed by used_phone_valuation.dart from the
//                 customer's answers merged with what the photo shows.
//                 The AI never produces the number itself.
//
// This is still an ENQUIRY, not a listing: it becomes an
// electronics_service request so a real person inspects the phone and
// confirms the price. No new collection, no new backend.
// ================================================================

import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/mobile_models.dart';
import '../../services/auth_prompt_service.dart';
import '../../services/auth_service.dart';
import '../../services/cloudinary_upload_service.dart';
import '../../services/phone_condition_vision_service.dart';
import '../../services/service_request_service.dart';
import '../../services/used_phone_valuation.dart';
import '../../widgets/menu_photo_pick_crop.dart';
import '../../widgets/diwali_decoration.dart';
import '../service_request_tracking_screen.dart';
import 'device_diagnostics_screen.dart';
import 'mobile_hub_screen.dart';

/// Same ~100 KB budget used for seller menu photos. An enquiry photo
/// only has to show condition, not print quality.
const int _kSellPhotoTargetBytes = 100 * 1024;

const Color _kPinkDeep = kMobPink;
const Color _kBlush = kMobTint;

const Map<String, String> _kGradeHelp = {
  'Like New': 'No scratches at all — looks just out of the box',
  'Excellent': 'Very light marks, invisible from a foot away',
  'Good': 'Visible scratches or scuffs, everything works',
  'Fair': 'Heavy wear or small dents, still fully working',
};

const Map<PhoneIssue, IconData> _kIssueIcon = {
  PhoneIssue.screenDamage: Icons.broken_image_outlined,
  PhoneIssue.batteryWeak: Icons.battery_alert_rounded,
  PhoneIssue.bodyDamage: Icons.phonelink_erase_rounded,
  PhoneIssue.partsFaulty: Icons.camera_alt_outlined,
  PhoneIssue.deadPhone: Icons.power_settings_new_rounded,
};

const List<String> _kStepTitles = [
  'Your phone',
  'Condition',
  'Photos',
  'Your price',
];

const List<String> _kStepSubtitles = [
  'Pick the exact model so we can price it right.',
  'Be honest — the final price is confirmed on inspection.',
  'Clear photos give you a sharper, fairer range.',
  'We checked your photos. Chitti will verify & send your confirmed range.',
];

/// What the wizard hands back when it is feeding an ORDER rather than
/// booking a standalone pickup — see [showSellYourPhoneSheet]'s
/// `returnQuote`. [minValue] is the guaranteed floor and is the amount a
/// checkout may deduct; [maxValue] is the top of the estimate and is only
/// ever shown, never applied — the shop confirms on inspection.
class ExchangeQuote {
  const ExchangeQuote({
    required this.deviceLabel,
    required this.minValue,
    required this.maxValue,
    this.requestId,
  });

  final String deviceLabel;
  final int minValue;
  final int maxValue;

  /// The `electronics_service` enquiry created alongside the quote, so
  /// the shop still receives the customer's trade-in intent.
  final String? requestId;
}

/// Opens the sell/exchange wizard.
///
/// Returns the customer's [ExchangeQuote] ONLY when `returnQuote` is
/// true: the wizard then pops back to its caller instead of opening the
/// tracking screen, which is what lets a checkout apply the value to the
/// order in front of the customer. Every other caller (sell tab, promo
/// banners) keeps the original fire-and-forget behaviour and gets null.
Future<ExchangeQuote?> showSellYourPhoneSheet(
  BuildContext context, {
  bool initialExchange = false,
  bool returnQuote = false,
}) {
  return showModalBottomSheet<ExchangeQuote>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _SellYourPhoneSheet(
      initialExchange: initialExchange,
      returnQuote: returnQuote,
    ),
  );
}

class _SellYourPhoneSheet extends StatefulWidget {
  const _SellYourPhoneSheet({
    this.initialExchange = false,
    this.returnQuote = false,
  });

  final bool initialExchange;
  final bool returnQuote;

  @override
  State<_SellYourPhoneSheet> createState() => _SellYourPhoneSheetState();
}

class _SellYourPhoneSheetState extends State<_SellYourPhoneSheet> {
  final _modelCtrl = TextEditingController();
  final _expectedPriceCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _imeiCtrl = TextEditingController();

  int _step = 0;
  bool _sending = false;

  late bool _exchange = widget.returnQuote || widget.initialExchange;
  String? _brand;
  UsedPhoneModel? _model;
  int? _storage;
  // "My model isn't listed" — free-text model and a manual quote.
  bool _manualModel = false;

  String _grade = 'Good';
  final Set<PhoneIssue> _issues = {};
  final Set<PhoneAccessory> _accessories = {};

  Uint8List? _frontPhoto;
  Uint8List? _backPhoto;

  // Evaluation state. The report is tied to the photos it read, so a
  // photo change invalidates it.
  bool _assessing = false;
  bool _assessed = false;
  PhoneVisionReport? _report;

  @override
  void initState() {
    super.initState();
    _prefillPhone();
  }

  Future<void> _prefillPhone() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final phone = await AuthService().resolveCustomerPhone(user);
      if (mounted && phone.isNotEmpty && _contactCtrl.text.isEmpty) {
        _contactCtrl.text = phone;
      }
    } catch (_) {
      // Convenience only — never blocks the enquiry.
    }
  }

  @override
  void dispose() {
    _modelCtrl.dispose();
    _expectedPriceCtrl.dispose();
    _notesCtrl.dispose();
    _contactCtrl.dispose();
    _imeiCtrl.dispose();
    super.dispose();
  }

  // ── Derived values ─────────────────────────────────────────────

  String get _modelLabel => _manualModel
      ? _modelCtrl.text.trim()
      : (_model == null ? '' : '${_model!.name} ${_storage ?? ''}GB');

  /// The grade used for pricing: the customer's answer, lowered to what
  /// the photo shows if the photo looks worse. Never raised by the AI.
  String get _effectiveGrade {
    final ai = _report?.suggestedGrade;
    if (ai == null) return _grade;
    final order = kUsedConditionGrades;
    return order.indexOf(ai) > order.indexOf(_grade) ? ai : _grade;
  }

  Set<PhoneIssue> get _effectiveIssues => {..._issues, ...?_report?.issues};

  PhoneValuation? _valuationFor(String grade) {
    if (_manualModel || _brand == null || _model == null || _storage == null) {
      return null;
    }
    return estimateUsedPhone(
      brand: _brand!,
      model: _model!,
      storageGb: _storage!,
      grade: grade,
      issues: _effectiveIssues,
      accessories: _accessories,
    );
  }

  PhoneValuation? get _valuation => _valuationFor(_effectiveGrade);

  bool _validImei(String value) {
    if (!RegExp(r'^\d{15}$').hasMatch(value)) return false;
    var sum = 0;
    for (var i = 0; i < 14; i++) {
      var digit = int.parse(value[i]);
      if (i.isOdd) {
        digit *= 2;
        if (digit > 9) digit -= 9;
      }
      sum += digit;
    }
    return (10 - (sum % 10)) % 10 == int.parse(value[14]);
  }

  bool get _stepValid {
    switch (_step) {
      case 0:
        return _manualModel
            ? _modelCtrl.text.trim().length >= 3
            : _model != null && _storage != null;
      case 2:
        return widget.returnQuote || _frontPhoto != null;
      default:
        return true;
    }
  }

  // ── Actions ────────────────────────────────────────────────────

  Future<void> _pickPhoto({required bool front}) async {
    // askShape: false — a phone photo always renders in a rectangular
    // card, so the Circle/Square chooser (for food dishes) is skipped.
    final picked = await pickAndCropMenuPhoto(context, askShape: false);
    if (picked != null && mounted) {
      setState(() {
        if (front) {
          _frontPhoto = picked.bytes;
        } else {
          _backPhoto = picked.bytes;
        }
        _assessed = false;
        _report = null;
      });
    }
  }

  void _next() {
    if (!_stepValid) {
      _toast(switch (_step) {
        0 => 'Please select your phone model and storage',
        2 => 'Please add a front photo of your phone',
        _ => 'Please complete this step',
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _step = widget.returnQuote && _step == 1 ? 3 : _step + 1);
    if (_step == 3 && !_assessed && !widget.returnQuote) _assess();
  }

  Future<void> _assess() async {
    final photos = [
      if (_frontPhoto != null) _frontPhoto!,
      if (_backPhoto != null) _backPhoto!,
    ];
    setState(() => _assessing = true);
    final report = await PhoneConditionVisionService.instance.assess(
      photos: photos,
      declaredModel: _modelLabel,
    );
    if (!mounted) return;
    setState(() {
      _report = report;
      _assessing = false;
      _assessed = true;
    });
  }

  Future<String?> _upload(Uint8List bytes, String uid, String tag) async {
    try {
      final url = await CloudinaryUploadService().uploadImageBytes(
        bytes,
        fileName: '${uid}_${tag}_${DateTime.now().millisecondsSinceEpoch}.jpg',
        folder: 'sell_phone_enquiries',
        targetBytes: _kSellPhotoTargetBytes,
      );
      // An upload that "succeeds" with an empty URL is the same failure
      // as a thrown exception, and just as invisible.
      return url.trim().isEmpty ? null : url;
    } catch (e) {
      debugPrint('Sell-phone photo upload failed: $e');
      return null;
    }
  }

  Future<void> _submit() async {
    if (_sending) return;
    if (widget.returnQuote) {
      final imei = _imeiCtrl.text.replaceAll(RegExp(r'\s+'), '');
      if (!_validImei(imei)) {
        _toast('Please enter a valid 15-digit IMEI for CEIR verification');
        return;
      }
      if (_contactCtrl.text.trim().length < 10) {
        _toast('Please enter a valid contact number');
        return;
      }
      if (!await requireRealAuth(
        context,
        reason: 'Sign in to request exchange verification',
      )) {
        return;
      }
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || !mounted) return;
      setState(() => _sending = true);
      String? requestId;
      try {
        final quote = _valuation;
        requestId = await ServiceRequestService().createServiceRequest(
          requestType: 'electronics_service',
          customerId: user.uid,
          customerName: user.displayName ?? 'Customer',
          customerPhone: _contactCtrl.text.trim(),
          details: <String, dynamic>{
            'category': 'mobile',
            'categoryLabel': 'Mobile',
            'intent': 'exchange_used_mobile',
            'quoteOnly': true,
            'phoneModel': _modelLabel,
            if (_brand != null && !_manualModel) 'brand': _brand,
            if (_storage != null && !_manualModel) 'storageGb': _storage,
            'conditionGrade': _grade,
            'imei': imei,
            'imeiVerificationStatus': 'pending_ceir',
            if (quote?.exchangeMin != null) 'estimateMin': quote!.exchangeMin,
            if (quote?.exchangeMax != null) 'estimateMax': quote!.exchangeMax,
          },
        );
      } catch (e) {
        debugPrint('Exchange verification request failed: $e');
        if (mounted) {
          setState(() => _sending = false);
          _toast('Could not send exchange verification request. Try again.');
        }
        return;
      }
      if (!mounted) return;
      final quote = _valuation;
      Navigator.of(context).pop(ExchangeQuote(
        deviceLabel: _modelLabel,
        minValue: quote?.exchangeMin ?? 0,
        maxValue: quote?.exchangeMax ?? 0,
        requestId: requestId,
      ));
      return;
    }
    if (_contactCtrl.text.trim().length < 10) {
      _toast('Please enter a valid contact number');
      return;
    }
    final imei = _imeiCtrl.text.replaceAll(RegExp(r'\s+'), '');
    if (_exchange && !_validImei(imei)) {
      _toast('Please enter a valid 15-digit IMEI for CEIR verification');
      return;
    }
    if (!await requireRealAuth(
      context,
      reason: 'Sign in to sell your phone',
    )) {
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !mounted) return;

    setState(() => _sending = true);
    try {
      // Uploads are best-effort: a Cloudinary failure must not lose the
      // customer's enquiry. But the failure is RECORDED and shown, so the
      // shop can tell "no photo sent" from "photo sent and lost".
      final frontUrl = await _upload(_frontPhoto!, user.uid, 'front');
      final backUrl = _backPhoto == null
          ? null
          : await _upload(_backPhoto!, user.uid, 'back');
      final photoFailed =
          frontUrl == null || (_backPhoto != null && backUrl == null);

      final v = _valuation;
      final quoteMin = _exchange ? v?.exchangeMin : v?.minPrice;
      final quoteMax = _exchange ? v?.exchangeMax : v?.maxPrice;
      final kindLabel = _exchange ? 'Exchange' : 'Sell';
      final r = _report;
      final issues = _effectiveIssues;

      final requestId = await ServiceRequestService().createServiceRequest(
        requestType: 'electronics_service',
        customerId: user.uid,
        customerName: user.displayName ?? 'Customer',
        customerPhone: _contactCtrl.text.trim(),
        details: <String, dynamic>{
          'category': 'mobile',
          'categoryLabel': 'Mobile',
          'intent': _exchange ? 'exchange_used_mobile' : 'sell_used_mobile',
          'phoneModel': _modelLabel,
          if (_brand != null && !_manualModel) 'brand': _brand,
          if (_storage != null && !_manualModel) 'storageGb': _storage,
          'conditionGrade': _grade,
          if (_effectiveGrade != _grade) 'assessedGrade': _effectiveGrade,
          if (issues.isNotEmpty) 'issues': issues.map((i) => i.label).toList(),
          if (_accessories.isNotEmpty)
            'accessories': _accessories.map((a) => a.label).toList(),
          if (quoteMin != null) 'estimateMin': quoteMin,
          if (quoteMax != null) 'estimateMax': quoteMax,
          if (_exchange) ...{
            'imei': imei,
            'imeiVerificationStatus': 'pending_ceir',
          },
          if (r != null) ...{
            'aiChecked': true,
            'aiModel': r.modelLabel,
            'aiScreen': r.screen,
            'aiBody': r.body,
            'aiModelMatch': r.matchesModel,
            if (r.notes.isNotEmpty) 'aiNotes': r.notes,
          },
          if (_expectedPriceCtrl.text.trim().isNotEmpty)
            'expectedPrice': _expectedPriceCtrl.text.trim(),
          if (frontUrl != null) 'phonePhotoUrl': frontUrl,
          if (backUrl != null) 'phoneBackPhotoUrl': backUrl,
          if (photoFailed) 'photoUploadFailed': true,
          'issue': '$kindLabel old phone: $_modelLabel ($_effectiveGrade)'
              '${quoteMin == null ? '' : ' — app estimate ${formatRupees(quoteMin)}–${formatRupees(quoteMax!)}'}'
              '${issues.isEmpty ? '' : '\nIssues: ${issues.map((i) => i.label).join(', ')}'}'
              '${_accessories.isEmpty ? '' : '\nHas: ${_accessories.map((a) => a.label).join(', ')}'}'
              '${r == null ? '' : '\nAI photo check: screen ${r.screen}, body ${r.body}, model match ${r.matchesModel}'}'
              '${_expectedPriceCtrl.text.trim().isEmpty ? '' : '\nCustomer expects ₹${_expectedPriceCtrl.text.trim()}'}'
              '${_notesCtrl.text.trim().isEmpty ? '' : '\n${_notesCtrl.text.trim()}'}'
              // Surfaced in the free-text line too — admin/hero screens
              // render `issue` today, so this reaches a human directly.
              '${photoFailed ? '\n⚠️ A photo upload failed — please request it from the customer.' : ''}',
        },
      );

      if (!mounted) return;
      // Captured BEFORE pop: the sheet's own context is dead afterwards,
      // and pushing with it threw instead of opening the tracker.
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      if (photoFailed) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Request sent — but a photo could not be uploaded. '
              'Our team will ask you for it.',
            ),
            backgroundColor: kMobRed,
            duration: Duration(seconds: 6),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      navigator.pop();
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => ServiceRequestTrackingScreen(
            requestId: requestId,
            requestType: 'electronics_service',
          ),
        ),
      );
    } catch (e) {
      if (mounted) _toast('Could not send: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: kMobRed),
    );
  }

  // ── Layout ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.92,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.04, 0),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: ListView(
                  key: ValueKey<int>(_step),
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                  children: switch (_step) {
                    0 => _phoneStep(),
                    1 => _conditionStep(),
                    2 => _photoStep(),
                    _ => _evaluationStep(),
                  },
                ),
              ),
            ),
            _buildBottomBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final visibleStep = widget.returnQuote && _step == 3 ? 2 : _step;
    final stepCount = widget.returnQuote ? 3 : 4;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_kBlush, Colors.white],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: kMobBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  _exchange ? 'Exchange your phone' : 'Sell your phone',
                  style: GoogleFonts.outfit(
                    color: kMobText,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, color: kMobMuted),
                onPressed: () => Navigator.pop(context),
                tooltip: 'Close',
              ),
            ],
          ),
          Text(
            'Step ${visibleStep + 1} of $stepCount · ${_kStepTitles[_step]}',
            style: GoogleFonts.outfit(
              color: kMobPink,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: List.generate(stepCount, (i) {
              return Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 5,
                  margin: EdgeInsets.only(right: i < stepCount - 1 ? 6 : 0),
                  decoration: BoxDecoration(
                    gradient: i <= visibleStep
                        ? const LinearGradient(
                            colors: [kMobPink, _kPinkDeep],
                          )
                        : null,
                    color: i <= visibleStep ? null : kMobBorder,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 10),
          Text(
            _kStepSubtitles[_step],
            style: GoogleFonts.outfit(color: kMobMuted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final last = _step == 3;
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        12 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Row(
        children: [
          if (_step > 0) ...[
            SizedBox(
              width: 52,
              height: 52,
              child: OutlinedButton(
                onPressed: _sending
                    ? null
                    : () => setState(() => _step =
                        widget.returnQuote && _step == 3 ? 1 : _step - 1),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kMobText,
                  side: const BorderSide(color: kMobBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Icon(Icons.arrow_back_rounded),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: SizedBox(
              height: 52,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: _stepValid || last
                        ? const [kMobPink, _kPinkDeep]
                        : [kMobBorder, kMobBorder],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: ElevatedButton(
                  onPressed: _sending || (last && _assessing)
                      ? null
                      : (last ? _submit : _next),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    disabledBackgroundColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _sending
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.2,
                          ),
                        )
                      : Text(
                          last
                              ? (widget.returnQuote
                                  ? 'Apply this exchange value'
                                  : (_exchange
                                      ? 'Book exchange & pickup'
                                      : 'Book free pickup'))
                              : (_step == 2 ? 'Check my price' : 'Continue'),
                          style: GoogleFonts.outfit(
                            color:
                                _stepValid || last ? Colors.white : kMobMuted,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Step 1: phone ──────────────────────────────────────────────

  List<Widget> _phoneStep() {
    final brands = kUsedPhoneCatalog.keys.toList();
    return [
      _buildIntentToggle(),
      Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF2A1060), Color(0xFF6B114D)],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFFFD700).withValues(alpha: 0.5),
          ),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.phonelink_setup_rounded,
              color: Color(0xFFFFD700),
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Instant Hardware Diagnostic',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Test sensors, screen & mic for exact automated valuation',
                    style: GoogleFonts.outfit(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFFFFD700),
                foregroundColor: const Color(0xFF2A1060),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => DeviceDiagnosticsScreen(
                      initialBrand: _brand,
                      initialModel: _model?.name,
                      initialStorageGb: _storage,
                    ),
                  ),
                );
              },
              child: Text(
                'TEST',
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
      _label('Brand'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final b in brands)
            _chip(
              b,
              !_manualModel && _brand == b,
              () => setState(() {
                _manualModel = false;
                if (_brand != b) {
                  _brand = b;
                  _model = null;
                  _storage = null;
                }
              }),
            ),
        ],
      ),
      const SizedBox(height: 18),
      if (!_manualModel) ...[
        _label('Model'),
        _selectorTile(
          icon: Icons.smartphone_rounded,
          text: _model?.name ??
              (_brand == null ? 'Pick a brand first' : 'Select your model'),
          filled: _model != null,
          onTap: _brand == null ? null : _openModelSheet,
        ),
        if (_model != null) ...[
          const SizedBox(height: 18),
          _label('Storage'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final gb in _model!.storages)
                _chip('$gb GB', _storage == gb,
                    () => setState(() => _storage = gb)),
            ],
          ),
        ],
      ] else ...[
        _label('Model name'),
        _input(_modelCtrl, 'e.g. Vivo Y20 64GB'),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            foregroundColor: kMobPink,
          ),
          onPressed: () => setState(() => _manualModel = !_manualModel),
          icon: Icon(
            _manualModel ? Icons.list_rounded : Icons.edit_rounded,
            size: 16,
          ),
          label: Text(
            _manualModel
                ? 'Pick from the list instead'
                : "My model isn't listed",
            style:
                GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ),
      if ((_model != null && _storage != null) ||
          (_manualModel && _modelCtrl.text.trim().isNotEmpty))
        _buildPreValuationCard(),
    ];
  }

  Widget _buildPreValuationCard({bool compact = false}) {
    final v = _valuation;
    if (v == null) {
      if (_manualModel && _modelCtrl.text.trim().isNotEmpty) {
        return Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _kBlush,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kMobPink.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.info_outline_rounded, color: kMobPink, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Custom model: Our team will inspect and provide the maximum market quote!',
                  style: GoogleFonts.outfit(
                    color: kMobText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final minVal = _exchange ? v.exchangeMin : v.minPrice;
    final maxVal = _exchange ? v.exchangeMax : v.maxPrice;
    final bonusMin = v.exchangeMin - v.minPrice;
    final bonusMax = v.exchangeMax - v.maxPrice;

    return Container(
      margin: EdgeInsets.only(top: compact ? 0 : 14, bottom: compact ? 14 : 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2A1060), Color(0xFF6B114D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFFFD700).withValues(alpha: 0.6),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6B114D).withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Color(0xFFFFD700),
                  size: 16,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _exchange
                      ? (diwaliIsActive
                          ? 'DIWALI EXCHANGE PRE-VALUATION'
                          : 'EXCHANGE PRE-VALUATION')
                      : '⚡ INSTANT PRE-VALUATION QUOTE',
                  style: GoogleFonts.outfit(
                    color: const Color(0xFFFFD700),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _effectiveGrade,
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${formatRupees(minVal)} – ${formatRupees(maxVal)}',
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _exchange ? 'exchange value' : 'cash payout',
                style: GoogleFonts.outfit(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          if (_exchange) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Colors.amber.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.celebration_rounded,
                    color: Color(0xFFFFD700),
                    size: 14,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Includes +${formatRupees(bonusMin)} to ${formatRupees(bonusMax)} exchange uplift',
                    style: GoogleFonts.outfit(
                      color: const Color(0xFFFFD700),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () => setState(() => _exchange = true),
              child: Text(
                '💡 Switch to Exchange to get up to ${formatRupees(v.exchangeMax)} (+bonus)!',
                style: GoogleFonts.outfit(
                  color: const Color(0xFFFFD700),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Live pre-valuation. Final price confirmed upon physical inspection.',
            style: GoogleFonts.outfit(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIntentToggle() {
    // Quote mode exists only to price a trade-in against an order the
    // customer is standing in, so the Sell/Exchange choice is not offered
    // — otherwise they could switch to "Sell" (no exchange bonus) and the
    // enquiry would say "sell" while the order credited "exchange".
    if (widget.returnQuote) return const SizedBox.shrink();
    Widget option(bool exchange, IconData icon, String title, String sub) {
      final active = _exchange == exchange;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _exchange = exchange),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: active
                  ? const LinearGradient(colors: [kMobPink, _kPinkDeep])
                  : null,
              color: active ? null : _kBlush,
              borderRadius: BorderRadius.circular(16),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: kMobPink.withValues(alpha: 0.28),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                Icon(icon, color: active ? Colors.white : kMobPink, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.outfit(
                          color: active ? Colors.white : kMobText,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        sub,
                        style: GoogleFonts.outfit(
                          color: active
                              ? Colors.white.withValues(alpha: 0.85)
                              : kMobMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        children: [
          option(false, Icons.payments_rounded, 'Sell', 'Instant cash'),
          const SizedBox(width: 10),
          option(true, Icons.swap_horiz_rounded, 'Exchange',
              'Extra value on a new phone'),
        ],
      ),
    );
  }

  Future<void> _openModelSheet() async {
    final models = kUsedPhoneCatalog[_brand] ?? const <UsedPhoneModel>[];
    final picked = await showModalBottomSheet<UsedPhoneModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ModelSearchSheet(brand: _brand!, models: models),
    );
    if (picked != null && mounted) {
      setState(() {
        _model = picked;
        _storage = picked.storages.first;
      });
    }
  }

  // ── Step 2: condition ──────────────────────────────────────────

  List<Widget> _conditionStep() {
    return [
      _buildPreValuationCard(compact: true),
      _label('Overall condition'),
      for (final g in kUsedConditionGrades) _gradeCard(g),
      const SizedBox(height: 14),
      _label('Any problems? Tick all that apply'),
      for (final issue in PhoneIssue.values) _issueTile(issue),
      const SizedBox(height: 14),
      _label('What do you still have?'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in PhoneAccessory.values)
            _chip(
              a.label,
              _accessories.contains(a),
              () => setState(() => _accessories.contains(a)
                  ? _accessories.remove(a)
                  : _accessories.add(a)),
            ),
        ],
      ),
    ];
  }

  Widget _gradeCard(String g) {
    final active = _grade == g;
    return GestureDetector(
      onTap: () => setState(() => _grade = g),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: active ? _kBlush : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? kMobPink : kMobBorder,
            width: active ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    g,
                    style: GoogleFonts.outfit(
                      color: kMobText,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _kGradeHelp[g] ?? '',
                    style: GoogleFonts.outfit(color: kMobMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? kMobPink : Colors.transparent,
                border: Border.all(
                  color: active ? kMobPink : kMobBorder,
                  width: 2,
                ),
              ),
              child: active
                  ? const Icon(Icons.check_rounded,
                      color: Colors.white, size: 16)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _issueTile(PhoneIssue issue) {
    final on = _issues.contains(issue);
    return GestureDetector(
      onTap: () =>
          setState(() => on ? _issues.remove(issue) : _issues.add(issue)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: on ? kMobRed.withValues(alpha: 0.06) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: on ? kMobRed.withValues(alpha: 0.5) : kMobBorder,
          ),
        ),
        child: Row(
          children: [
            Icon(
              _kIssueIcon[issue],
              color: on ? kMobRed : kMobMuted,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                issue.label,
                style: GoogleFonts.outfit(
                  color: kMobText,
                  fontSize: 13,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            Icon(
              on
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              color: on ? kMobRed : kMobBorder,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  // ── Step 3: photos ─────────────────────────────────────────────

  List<Widget> _photoStep() {
    return [
      Row(
        children: [
          Expanded(
            child: _photoTile(
              bytes: _frontPhoto,
              title: widget.returnQuote ? 'Front (optional)' : 'Front *',
              hint: 'Screen switched on',
              onTap: () => _pickPhoto(front: true),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _photoTile(
              bytes: _backPhoto,
              title: 'Back',
              hint: 'Body and camera',
              onTap: () => _pickPhoto(front: false),
            ),
          ),
        ],
      ),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _kBlush,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tips for the best price',
              style: GoogleFonts.outfit(
                color: kMobText,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            for (final tip in const [
              'Use daylight — no flash glare on the screen',
              'Turn the screen ON so cracks and spots show',
              'Fill the frame with the phone',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        color: kMobPink, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tip,
                        style:
                            GoogleFonts.outfit(color: kMobMuted, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _photoTile({
    required Uint8List? bytes,
    required String title,
    required String hint,
    required VoidCallback onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(title),
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: AspectRatio(
            aspectRatio: 0.78,
            child: Container(
              decoration: BoxDecoration(
                color: _kBlush,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: bytes != null
                      ? kMobPink
                      : kMobPink.withValues(alpha: 0.35),
                  width: bytes != null ? 1.8 : 1.2,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: bytes == null
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: kMobPink.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.add_a_photo_rounded,
                              color: kMobPink, size: 26),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          hint,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.outfit(
                              color: kMobMuted, fontSize: 11.5),
                        ),
                      ],
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(bytes, fit: BoxFit.cover),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Change',
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }

  // ── Step 4: evaluation ─────────────────────────────────────────

  List<Widget> _evaluationStep() {
    return [
      _estimateHero(),
      const SizedBox(height: 14),
      if (_assessed) _findingsCard(),
      if (_assessed && !_manualModel && _valuation != null) ...[
        const SizedBox(height: 14),
        _gradeTable(),
      ],
      const SizedBox(height: 18),
      if (_exchange) ...[
        _label('IMEI number *'),
        _input(_imeiCtrl, '15-digit IMEI', keyboard: TextInputType.number),
        const SizedBox(height: 6),
        Text(
          'Required for manual CEIR/KYM theft check before exchange approval.',
          style: GoogleFonts.outfit(color: kMobMuted, fontSize: 11),
        ),
        const SizedBox(height: 14),
      ],
      _label('Contact number *'),
      _input(_contactCtrl, '9XXXXXXXXX', keyboard: TextInputType.phone),
      if (!widget.returnQuote) ...[
        const SizedBox(height: 14),
        _label('Your expected price (optional)'),
        _input(_expectedPriceCtrl, '₹', keyboard: TextInputType.number),
        const SizedBox(height: 14),
        _label('Anything else?'),
        _input(_notesCtrl, 'Warranty left, repairs done…', maxLines: 3),
      ],
    ];
  }

  Widget _estimateHero() {
    final v = _valuation;
    final String headline;
    final String note;
    if (_assessing) {
      headline = 'Checking your photos…';
      note = 'Our AI is looking at the screen and body. A few seconds.';
    } else if (_manualModel || v == null) {
      headline = 'Our team will quote';
      note = 'We will check your model and call you with the best price.';
    } else {
      final lo = _exchange ? v.exchangeMin : v.minPrice;
      final hi = _exchange ? v.exchangeMax : v.maxPrice;
      headline = '${formatRupees(lo)} – ${formatRupees(hi)}';
      note = _exchange
          ? 'Exchange bonus included. Final value confirmed at pickup.'
          : 'Estimated range. Final price confirmed at free pickup.';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [kMobPink, _kPinkDeep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: kMobPink.withValues(alpha: 0.3),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _modelLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _exchange ? 'EXCHANGE' : 'SELL',
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_assessing)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: LinearProgressIndicator(
                color: Colors.white,
                backgroundColor: Colors.white24,
                minHeight: 4,
              ),
            ),
          Text(
            headline,
            style: GoogleFonts.outfit(
              color: Colors.white,
              fontSize: _assessing ? 18 : 28,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            note,
            style: GoogleFonts.outfit(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.smart_toy_outlined,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Chitti verify panni final range anuppum. Verified valuation will be sent to your notifications.',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _findingsCard() {
    final r = _report;
    String nice(String s) => s.replaceAll('_', ' ');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kMobBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                r == null ? Icons.info_outline_rounded : Icons.auto_awesome,
                color: kMobPink,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r == null
                      ? 'Estimated from your answers'
                      : 'Photo checked by ${r.modelLabel} AI',
                  style: GoogleFonts.outfit(
                    color: kMobText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (r == null)
            Text(
              'The photo check is not available right now, so this range '
              'uses the details you gave. Your photos are still sent to our team.',
              style: GoogleFonts.outfit(color: kMobMuted, fontSize: 12),
            )
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _finding('Screen', nice(r.screen), bad: r.screen == 'cracked'),
                _finding('Body', nice(r.body),
                    bad: r.body == 'dents' || r.body == 'back_glass_broken'),
                _finding('Grade', _effectiveGrade,
                    bad: _effectiveGrade != _grade),
              ],
            ),
            if (_effectiveGrade != _grade) ...[
              const SizedBox(height: 8),
              Text(
                'The photo looks closer to "$_effectiveGrade" than '
                '"$_grade", so the range uses that.',
                style: GoogleFonts.outfit(color: kMobMuted, fontSize: 11.5),
              ),
            ],
            if (r.matchesModel == 'no') ...[
              const SizedBox(height: 8),
              Text(
                'The photo may not match $_modelLabel — our team will verify.',
                style: GoogleFonts.outfit(
                  color: kMobRed,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (r.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                r.notes,
                style: GoogleFonts.outfit(color: kMobText, fontSize: 12),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _finding(String k, String v, {required bool bad}) {
    final c = bad ? kMobRed : kMobGreen;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$k: $v',
        style: GoogleFonts.outfit(
          color: c,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// "How condition changes your price" — the same phone at every grade,
  /// so the customer sees exactly what each condition is worth.
  Widget _gradeTable() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kBlush,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How condition changes your price',
            style: GoogleFonts.outfit(
              color: kMobText,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          for (final g in kUsedConditionGrades)
            Builder(builder: (_) {
              final v = _valuationFor(g);
              if (v == null) return const SizedBox.shrink();
              final lo = _exchange ? v.exchangeMin : v.minPrice;
              final hi = _exchange ? v.exchangeMax : v.maxPrice;
              final current = g == _effectiveGrade;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: current ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: current ? Border.all(color: kMobPink) : null,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        current ? '$g  · yours' : g,
                        style: GoogleFonts.outfit(
                          color: current ? kMobPink : kMobText,
                          fontSize: 12.5,
                          fontWeight:
                              current ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${formatRupees(lo)} – ${formatRupees(hi)}',
                      style: GoogleFonts.outfit(
                        color: kMobText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              );
            }),
          if (_effectiveIssues.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Includes deductions for: '
                '${_effectiveIssues.map((i) => i.label.split(' /').first).join(', ')}',
                style: GoogleFonts.outfit(color: kMobMuted, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }

  // ── Small building blocks ──────────────────────────────────────

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: GoogleFonts.outfit(
            color: kMobText,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  Widget _chip(String text, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: active ? kMobPink : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: active ? kMobPink : kMobBorder),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: kMobPink.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Text(
          text,
          style: GoogleFonts.outfit(
            color: active ? Colors.white : kMobText,
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _selectorTile({
    required IconData icon,
    required String text,
    required bool filled,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: filled ? _kBlush : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: filled ? kMobPink : kMobBorder),
        ),
        child: Row(
          children: [
            Icon(icon, color: filled ? kMobPink : kMobMuted, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: GoogleFonts.outfit(
                  color: filled ? kMobText : kMobMuted,
                  fontSize: 14.5,
                  fontWeight: filled ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
            Icon(Icons.expand_more_rounded,
                color: filled ? kMobPink : kMobMuted),
          ],
        ),
      ),
    );
  }

  Widget _input(
    TextEditingController ctrl,
    String hint, {
    int maxLines = 1,
    TextInputType? keyboard,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: kMobBorder),
    );
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      keyboardType: keyboard,
      onChanged: (_) => setState(() {}),
      style: GoogleFonts.outfit(color: kMobText, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.outfit(color: kMobMuted, fontSize: 13),
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: kMobPink, width: 1.6),
        ),
      ),
    );
  }
}

class _ModelSearchSheet extends StatefulWidget {
  const _ModelSearchSheet({required this.brand, required this.models});

  final String brand;
  final List<UsedPhoneModel> models;

  @override
  State<_ModelSearchSheet> createState() => _ModelSearchSheetState();
}

class _ModelSearchSheetState extends State<_ModelSearchSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final list = q.isEmpty
        ? widget.models
        : widget.models.where((m) => m.name.toLowerCase().contains(q)).toList();
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: kMobBorder),
    );
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.72,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: kMobBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${widget.brand} models',
                  style: GoogleFonts.outfit(
                    color: kMobText,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: GoogleFonts.outfit(color: kMobText, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search models',
                  prefixIcon:
                      const Icon(Icons.search_rounded, color: kMobMuted),
                  filled: true,
                  fillColor: _kBlush,
                  border: border,
                  enabledBorder: border,
                  focusedBorder: border.copyWith(
                    borderSide: const BorderSide(color: kMobPink),
                  ),
                ),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        "Not listed? Close this and tap \"My model isn't listed\".",
                        textAlign: TextAlign.center,
                        style: GoogleFonts.outfit(
                          color: kMobMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final m = list[i];
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => Navigator.pop(context, m),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: kMobBorder),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: _kBlush,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.smartphone_rounded,
                                      color: kMobPink, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        m.name,
                                        style: GoogleFonts.outfit(
                                          color: kMobText,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        'Launched ${m.launchYear} · '
                                        '${m.storages.map((g) => '${g}GB').join(' / ')}',
                                        style: GoogleFonts.outfit(
                                          color: kMobMuted,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded,
                                    color: kMobMuted),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
