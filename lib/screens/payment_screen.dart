import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/payment_config.dart';
import '../services/firestore_usage_tracking.dart';
import '../services/localization_service.dart';
import '../widgets/animated_meter_fare.dart';
import '../widgets/rating_feedback_sheet.dart';
import 'bike_taxi/bike_booking_screen.dart';

class PaymentScreen extends StatefulWidget {
  final double? amount;
  final String? note;
  final String? rideId;
  final String? rideDocId;
  final String? heroId;

  const PaymentScreen({
    super.key,
    this.amount,
    this.note,
    this.rideId,
    this.rideDocId,
    this.heroId,
  });

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('amount', amount))
      ..add(StringProperty('note', note))
      ..add(StringProperty('rideId', rideId))
      ..add(StringProperty('rideDocId', rideDocId))
      ..add(StringProperty('heroId', heroId));
  }
}

class _PaymentScreenState extends State<PaymentScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Color get _card => Theme.of(context).colorScheme.surface;
  Color get _card2 => Theme.of(context).colorScheme.surfaceContainerHighest;
  static const Color _green = Color(0xFF00A86B);
  static const Color _gold = Color(0xFFFF2F92);
  static const Color _orange = Color(0xFFFF4FA3);
  static const Color _red = Color(0xFFFF5252);
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _muted => Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.62);
  Color get _border => Theme.of(context).dividerColor;

  double _fare = 0;
  double _walletBal = 0;
  bool _payingWallet = false;
  bool _paid = false;
  bool _awaitingHeroConfirmation = false;

  // ── PAYMENT-DISPUTE RECOVERY (customer side) ──────────────────
  // Set when the hero reports "payment not received" for this ride
  // (hero_ride_screen.dart writes paymentStatus:'dispute' +
  // paymentDispute:true). Shows a banner with Allin1's UPI collection
  // number and a manual "I've Paid — Check Now" recheck. Cleared either
  // by the live listener (hero confirms while screen is open) or by a
  // successful manual recheck. No polling — reads happen only on
  // explicit user tap.
  bool _paymentDisputed = false;
  bool _recheckingPayment = false;

  /// Allin1's UPI collection number shown to the customer for manual
  /// payment when a dispute is raised. Admin-mediated recovery flow.
  static const String _upiCollectionNumber = '9597879191';

  /// paymentStatus values that mean the ride is fully paid/settled.
  /// Mirrors the sets already used in _checkPaymentStatus() and
  /// _bindRideStatus() — used by the dispute recheck below.
  static const Set<String> _settledStatuses = {
    'paid',
    'paid_by_wallet',
    'paid_offline_p2p',
    'completed',
    'settled',
    'confirmed',
  };
  String _summaryPaymentMethod = 'Payment';
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _rideSubscription;

  late final AnimationController _successCtrl;
  late final Animation<double> _successAnim;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fare = widget.amount ?? 45.0;
    _successCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _successAnim = CurvedAnimation(
      parent: _successCtrl,
      curve: Curves.elasticOut,
    );
    _bindRideStatus();
    _loadWalletBalance();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rideSubscription?.cancel();
    _successCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingHeroConfirmation) {
      _checkPaymentStatus();
    }
  }

  Future<void> _checkPaymentStatus() async {
    final rideDocId = _rideDocId;
    if (rideDocId == null) return;
    final snap = await FirebaseFirestore.instance.collection('rides').doc(rideDocId).get();
    final data = snap.data();
    if (data == null) return;
    final paymentStatus = (data['paymentStatus'] as String? ?? '').trim();
    if (['paid', 'paid_by_wallet', 'paid_offline_p2p', 'completed', 'settled', 'confirmed'].contains(paymentStatus)) {
      if (!_paid) {
        setState(() {
          _paid = true;
          _awaitingHeroConfirmation = false;
        });
        _successCtrl.forward();
        _snack('Payment confirmed! Thank you.', _green);
      }
    }
  }

  String? get _rideDocId {
    final value = widget.rideId ?? widget.rideDocId;
    if (value == null || value.trim().isEmpty) {
      return null;
    }
    return value.trim();
  }

  void _bindRideStatus() {
    final rideDocId = _rideDocId;
    if (rideDocId == null) {
      return;
    }

    _rideSubscription?.cancel();
    _rideSubscription = FirebaseFirestore.instance
        .collection('rides')
        .doc(rideDocId)
        .trackedSnapshots()
        .listen((snap) {
          if (!mounted || !snap.exists) {
            return;
          }
          final data = snap.data();
          if (data == null) {
            return;
          }

          // Confirmed-bug fix: 'finalFare' (fareBeforeTip + tipAmount,
          // written by hero_ride_screen.dart's _completeTrip()) is the
          // tip-INCLUSIVE total and must be preferred here. 'actualFare'
          // is deliberately tip-EXCLUDED (just fareBeforeTip) — reading
          // it first was silently overwriting the correct tip-inclusive
          // amount this screen started with, dropping the tip from what
          // the customer sees/pays entirely.
          final liveFare =
              (data['finalFare'] as num?)?.toDouble() ??
              (data['actualFare'] as num?)?.toDouble() ??
              (data['amountPaid'] as num?)?.toDouble() ??
              (data['estimatedFare'] as num?)?.toDouble() ??
              (data['fare'] as num?)?.toDouble();
          final paymentStatus = (data['paymentStatus'] as String? ?? '').trim();
          final paymentMethod =
              (data['paymentMethod'] as String? ?? 'Payment').trim();
          final shouldUnlock = <String>{
            'paid',
            'paid_by_wallet',
            'paid_offline_p2p',
            'completed',
            'settled',
            'confirmed',
          }.contains(paymentStatus);

          if (liveFare != null && liveFare > 0 && liveFare != _fare) {
            setState(() {
              _fare = liveFare;
            });
          }

          // Dispute raised by the hero ("payment not received") — surface
          // the recovery banner. paymentDispute is the explicit flag the
          // hero-side flow writes; paymentStatus=='dispute' is checked too
          // so either signal alone is enough.
          final isDisputed = paymentStatus == 'dispute' ||
              (data['paymentDispute'] as bool? ?? false);
          if (isDisputed && !_paid && !_paymentDisputed) {
            setState(() {
              _paymentDisputed = true;
              _awaitingHeroConfirmation = false;
            });
          }

          if (shouldUnlock && !_paid) {
            setState(() {
              _summaryPaymentMethod = paymentMethod.replaceAll('_', ' ');
              _paid = true;
              _awaitingHeroConfirmation = false;
              // Live auto-clear: hero confirmed while the customer still
              // has this screen open — dismiss the dispute banner.
              _paymentDisputed = false;
            });
            _successCtrl
              ..reset()
              ..forward();
          }
        }, onError: (Object e) {
          debugPrint('[PaymentScreen] Ride status listener error: $e');
        },);
  }

  Future<void> _loadWalletBalance() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) {
        return;
      }

      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      if (!mounted || !doc.exists) {
        return;
      }

      setState(() {
        _walletBal = (doc.data()?['walletBalance'] as num?)?.toDouble() ?? 0.0;
      });
    } catch (e) {
      debugPrint('Wallet load failed: $e');
    }
  }

  Future<void> _payWithWallet() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final rideDocId = _rideDocId;
    if (uid == null) {
      return;
    }
    if (_walletBal < _fare) {
      _snack('Insufficient wallet balance!', _red);
      return;
    }

    setState(() => _payingWallet = true);
    try {
      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(uid);

      await db.runTransaction((txn) async {
        final userSnap = await txn.get(userRef);
        final userBalance =
            (userSnap.data()?['walletBalance'] as num?)?.toDouble() ?? 0.0;
        if (userBalance < _fare) {
          throw Exception('Insufficient balance');
        }

        String? heroId;
        if (rideDocId != null) {
          final rideSnap = await txn.get(db.collection('rides').doc(rideDocId));
          heroId = rideSnap.data()?['heroId'] as String?;
        }

        txn.update(userRef, {'walletBalance': userBalance - _fare});

        if (rideDocId != null) {
          txn.update(db.collection('rides').doc(rideDocId), {
            'status': 'paid',
            'paymentStatus': 'paid_by_wallet',
            'paidAt': FieldValue.serverTimestamp(),
            'paymentMethod': 'wallet',
            'amountPaid': _fare,
            'paymentReceivedBy': uid,
          });
        }

        if (heroId != null && heroId.isNotEmpty) {
          final heroRef = db.collection('heroes').doc(heroId);
          final heroSnap = await txn.get(heroRef);
          final heroBalance =
              (heroSnap.data()?['walletBalance'] as num?)?.toDouble() ?? 0.0;
          final totalEarnings =
              (heroSnap.data()?['totalEarnings'] as num?)?.toDouble() ?? 0.0;
          final totalRides =
              (heroSnap.data()?['totalRides'] as num?)?.toInt() ?? 0;

          txn.set(
            heroRef,
            {
              'walletBalance': heroBalance + _fare,
              'totalEarnings': totalEarnings + _fare,
              'totalRides': totalRides + 1,
              'lastRideCompletedAt': FieldValue.serverTimestamp(),
              'status': 'online',
              'isAvailable': true,
              'activeRideId': null,
            },
            SetOptions(merge: true),
          );

          txn.set(db.collection('wallet_transactions').doc(), {
            'heroId': heroId,
            'type': 'credit',
            'amount': _fare,
            'rideId': rideDocId,
            'description': 'Wallet payment received for ride',
            'timestamp': FieldValue.serverTimestamp(),
          });
        }

        txn.set(db.collection('wallet_transactions').doc(), {
          'userId': uid,
          'type': 'debit',
          'amount': _fare,
          'rideId': rideDocId ?? '',
          'balanceBefore': userBalance,
          'balanceAfter': userBalance - _fare,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });

      if (!mounted) {
        return;
      }

      setState(() {
        _payingWallet = false;
        _awaitingHeroConfirmation = false;
      });
      _snack(
        'Payment successful! ₹${_fare.toStringAsFixed(0)} paid via Wallet',
        _green,
      );
      await _loadWalletBalance();
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _payingWallet = false);
      _snack('Payment failed: $e', _red);
    }
  }

  Future<void> _launchUpi() async {
    // FIX (Aug 10 2026 — "customer PWA la pay panna pona bare number
    // mattum kaatuthu, romba suththal"): a bare `upi://pay` scheme
    // cannot be opened by a browser at all — see payment_config.dart's
    // buildUpiIntentUri() header comment for the full explanation. On
    // web (kIsWeb), use the Android `intent://` form instead, which
    // Chrome-on-Android resolves into the native "Pay with GPay/
    // PhonePe/Paytm/..." app chooser with the amount pre-filled — the
    // actual "tap Pay, pick your UPI app, enter PIN" experience that
    // was planned. Native app builds keep using the plain `upi://`
    // scheme as before (already correct there, url_launcher on
    // Android/iOS native handles it natively without needing the
    // intent:// wrapper).
    final uri = kIsWeb
        ? PaymentConfig.buildUpiIntentUri(
            amount: _fare,
            referenceId: _rideDocId,
          )
        : PaymentConfig.buildUpiUri(
            amount: _fare,
            referenceId: _rideDocId,
          );

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) {
        return;
      }
      if (launched) {
        setState(() => _awaitingHeroConfirmation = true);
        _snack(
          'UPI app opened. Pay the amount and return to the app.',
          _gold,
        );
      } else {
        // FIX: on iOS Safari / desktop web, intent:// isn't supported
        // at all and this branch is expected to be hit — the manual
        // copy-number UI below (_buildUpiSection's fallback card) is
        // the deliberate safety net for exactly this case, so the
        // message now points the customer at it instead of just
        // saying "no UPI app" with no next step.
        _snack(
          kIsWeb
              ? 'Could not open a UPI app automatically. Use "Or pay manually" below.'
              : 'No UPI app opened. Please install or enable a UPI app.',
          _orange,
        );
      }
    } catch (e) {
      debugPrint('UPI launch failed: $e');
      if (!mounted) {
        return;
      }
      _snack(
        kIsWeb
            ? 'Could not open a UPI app automatically. Use "Or pay manually" below.'
            : 'Unable to open UPI app right now.',
        _red,
      );
    }
  }

  Future<void> _onRatingSubmitted(int rating) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) {
      return;
    }
    // Keep the dashboard (first route) so back-press from BikeBookingScreen
    // returns to the dashboard's own tabs/exit-confirm instead of making
    // BikeBookingScreen the new stack root (which was causing back to hit
    // an unexpected "Leave the app?" prompt right after payment/rating).
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const BikeBookingScreen()),
      (route) => route.isFirst,
    );
  }

  void _snack(String message, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white)),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ── PAYMENT-DISPUTE RECOVERY: actions ─────────────────────────

  Future<void> _copyUpiNumber() async {
    await Clipboard.setData(const ClipboardData(text: _upiCollectionNumber));
    if (!mounted) return;
    _snack('UPI number copied: $_upiCollectionNumber', _green);
  }

  /// One explicit Firestore read per tap — deliberately NOT a poller.
  /// Checks whether the hero has marked the payment settled since the
  /// dispute was raised.
  Future<void> _recheckDisputedPayment() async {
    final rideDocId = _rideDocId;
    if (rideDocId == null || _recheckingPayment) return;
    setState(() => _recheckingPayment = true);
    try {
      final snap = await FirebaseFirestore.instance
          .collection('rides')
          .doc(rideDocId)
          .get();
      final data = snap.data();
      final paymentStatus = (data?['paymentStatus'] as String? ?? '').trim();
      if (!mounted) return;
      if (_settledStatuses.contains(paymentStatus)) {
        final paymentMethod =
            (data?['paymentMethod'] as String? ?? 'Payment').trim();
        setState(() {
          _summaryPaymentMethod = paymentMethod.replaceAll('_', ' ');
          _paid = true;
          _paymentDisputed = false;
          _awaitingHeroConfirmation = false;
          _recheckingPayment = false;
        });
        _successCtrl
          ..reset()
          ..forward();
        _snack('Payment confirmed! Thank you.', _green);
      } else {
        setState(() => _recheckingPayment = false);
        _snack(
          'Payment still not confirmed — please complete the UPI payment '
          'and try again.',
          _red,
        );
      }
    } catch (e) {
      debugPrint('[PaymentScreen] Dispute recheck failed: $e');
      if (!mounted) return;
      setState(() => _recheckingPayment = false);
      _snack('Could not check payment status. Please try again.', _red);
    }
  }

  // ── PAYMENT-DISPUTE RECOVERY: banner UI ───────────────────────

  Widget _buildDisputeBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3F3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _red.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline_rounded, color: _red, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Your last ride payment was not confirmed by the Hero.',
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Please pay via UPI to the Allin1 collection number below, '
            'then tap "I\'ve Paid — Check Now".',
            style: GoogleFonts.outfit(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: _muted,
            ),
          ),
          const SizedBox(height: 12),
          // Tap-to-copy UPI number
          InkWell(
            onTap: _copyUpiNumber,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _upiCollectionNumber,
                    style: GoogleFonts.outfit(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _text,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Icon(Icons.copy_rounded, color: _gold, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _recheckingPayment ? null : _recheckDisputedPayment,
              style: ElevatedButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _recheckingPayment
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      "I've Paid — Check Now",
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: _gold,
        surfaceTintColor: _gold,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            size: 16,
            color: Colors.white,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Paytm Soundbox Bill',
          style: GoogleFonts.outfit(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: _border),
        ),
      ),
      body:
          _paid
              ? _buildSuccessView()
              : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _buildPaytmBillHero(),
                    const SizedBox(height: 16),
                    _buildFareCard(),
                    const SizedBox(height: 16),
                    if (_paymentDisputed) ...[
                      _buildDisputeBanner(),
                      const SizedBox(height: 16),
                    ],
                    if (_walletBal >= _fare) ...[
                      _buildWalletCard(),
                      const SizedBox(height: 12),
                    ],
                    _buildUpiSection(),
                    if (_awaitingHeroConfirmation) ...[
                      const SizedBox(height: 16),
                      _buildAwaitingHeroCard(),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      'Erode la all in one vanthachu inimel yentha kavalayum vendam 😊',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        color: _muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 28),
                  ],
                ),
              ),
    );
  }

  Widget _buildFareCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14FF4FA3),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          const Text('🏍️', style: TextStyle(fontSize: 28)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.note ?? 'Bike Taxi Ride',
                  style: GoogleFonts.outfit(
                    fontSize: 14,
                    color: _text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Allin1 Super App · Erode',
                  style: GoogleFonts.outfit(fontSize: 10, color: _muted),
                ),
              ],
            ),
          ),
          AnimatedMeterFare(
            value: _fare,
            fractionDigits: 2,
            style: GoogleFonts.outfit(
              fontSize: 22,
              color: _gold,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaytmBillHero() {
    final localization = context.read<LocalizationService>();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFF5FA), Color(0xFFFFFFFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18FF4FA3),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 68,
                height: 68,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _border),
                ),
                child: const Text('📱', style: TextStyle(fontSize: 40)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      localization.t('pay_via_soundbox'),
                      style: GoogleFonts.outfit(
                        color: _text,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      localization.t('scan_soundbox_qr'),
                      style: GoogleFonts.outfit(
                        color: _muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Generated Bill',
                  style: GoogleFonts.outfit(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '₹${_fare.toStringAsFixed(2)}',
                  style: GoogleFonts.outfit(
                    color: _orange,
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  localization.t('scan_and_wait_hero'),
                  style: GoogleFonts.outfit(
                    color: _text,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAwaitingHeroCard() {
    final localization = context.read<LocalizationService>();
    return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF4FA),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: _border),
      boxShadow: const [
        BoxShadow(
          color: Color(0x12FF4FA3),
          blurRadius: 20,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border),
          ),
          child: const Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: _gold,
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                localization.t('awaiting_hero_payment'),
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  color: _text,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                localization.t('scan_and_wait_hero'),
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  color: _muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  }

  Widget _buildWalletCard() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _walletBal >= _fare ? const Color(0xFFEFFFF6) : _card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: _walletBal >= _fare ? _green.withValues(alpha: 0.4) : _border,
      ),
    ),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color:
                _walletBal >= _fare ? _green.withValues(alpha: 0.12) : _card2,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: Text(
              _walletBal >= _fare ? '💚' : '💳',
              style: const TextStyle(fontSize: 22),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
               Text(
                'Allin1 Wallet',
                style: TextStyle(
                  fontSize: 13,
                  color: _text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'Balance: ₹${_walletBal.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 11,
                  color: _walletBal >= _fare ? _green : _muted,
                ),
              ),
            ],
          ),
        ),
        if (_walletBal >= _fare)
          GestureDetector(
            onTap: _payingWallet ? null : _payWithWallet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: _green,
                borderRadius: BorderRadius.circular(12),
              ),
              child:
                  _payingWallet
                      ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                      : Text(
                        'Send via Wallet',
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
            ),
          )
        else
          Text(
            'Low balance',
            style: GoogleFonts.outfit(fontSize: 10, color: _red),
          ),
      ],
    ),
  );

  Widget _buildUpiSection() {
    final localization = context.read<LocalizationService>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          localization.t('pay_via_soundbox'),
          style: GoogleFonts.outfit(
            fontSize: 14,
            color: _text,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          localization.t('open_upi_scan_soundbox'),
          style: GoogleFonts.outfit(
            fontSize: 12,
            color: _muted,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _launchUpi,
          child: Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFFF2F8), Color(0xFFFFD5E9)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _border),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x12FF4FA3),
                  blurRadius: 18,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.qr_code_scanner_rounded,
                    color: _gold,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localization.t('pay_via_soundbox'),
                        style: GoogleFonts.outfit(
                          fontSize: 15,
                          color: _text,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Exact bill amount: ₹${_fare.toStringAsFixed(2)}',
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          color: _muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                 Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 16,
                  color: _muted,
                ),
              ],
            ),
          ),
        ),
        // FIX (UPI-payment audit, per Nizam's request): the tile above
        // only tries a `upi://` deep link via url_launcher, which is an
        // Android-app-only URI scheme. On the deployed PWA (a browser),
        // launching a non-http(s) custom scheme like this reliably fails
        // — url_launcher_web has no handler for it — so on web this tile
        // always ended in "No UPI app opened", with no other way to
        // actually pay. This manual fallback (same UI already built for
        // the dispute-recovery banner below) is now always shown too:
        // customer can pay the exact number directly in ANY UPI app,
        // then tap "I've Paid" to re-check Firestore once, without
        // depending on the deep link working at all.
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF9F0),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Or pay manually in any UPI app to:',
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  color: _muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: _copyUpiNumber,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10,),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _upiCollectionNumber,
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: _text,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Icon(Icons.copy_rounded, color: _gold, size: 18),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  onPressed: _recheckingPayment
                      ? null
                      : () {
                          setState(() => _awaitingHeroConfirmation = true);
                          _recheckDisputedPayment();
                        },
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: _gold),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),),
                  ),
                  child: _recheckingPayment
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: _gold,),
                        )
                      : Text(
                          "I've Paid — Check Now",
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            color: _gold,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSuccessView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ScaleTransition(
            scale: _successAnim,
            child: Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                color: const Color(0xFFFCE7F3),
                shape: BoxShape.circle,
                border: Border.all(color: _border),
              ),
              child: const Icon(
                Icons.favorite_rounded,
                color: _gold,
                size: 42,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Thanks for riding with Allin1 Stay with us 🙂💥',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 24,
              color: _text,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '$_summaryPaymentMethod confirmed · ₹${_fare.toStringAsFixed(2)}',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 14,
              color: _muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 26),
          Text(
            'Rate your ride',
            style: GoogleFonts.outfit(
              fontSize: 16,
              color: _gold,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          if (_rideDocId != null)
            RatingFeedbackSheet(
              completionCollection: 'rides',
              docId: _rideDocId!,
              rateeCollection: widget.heroId != null ? 'heroes' : null,
              rateeId: widget.heroId,
              onSubmitted: _onRatingSubmitted,
            ),
        ],
      ),
    ),
  );
}
