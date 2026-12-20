// ================================================================
// CaptainRideScreen v1.0 — Live Navigation & Trip Management
// Used by captains AFTER accepting a ride
// ================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/fare_rates.dart';
import '../../config/city_config.dart';
import '../../models/ride_model.dart';
import '../../services/firestore_usage_tracking.dart';
import '../../services/city_service.dart';
import '../../services/hero_ride_notification_service.dart';
import '../../services/hero_usage_accumulator_service.dart';
import '../../services/hero_wallet_service.dart';
import '../../services/map_service.dart';
import '../../utils/otp_utils.dart';
import '../../widgets/allin1_map_widget.dart';
import '../../widgets/hero_payment_qr_popup.dart';

class CaptainRideScreen extends StatefulWidget {
  final RideModel ride;
  final String rideDocId;
  const CaptainRideScreen({
    required this.ride,
    required this.rideDocId,
    super.key,
  });
  @override
  State<CaptainRideScreen> createState() => _CaptainRideScreenState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<RideModel>('ride', ride))
      ..add(StringProperty('rideDocId', rideDocId));
  }
}

class _CaptainRideScreenState extends State<CaptainRideScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  // ── Theme ────────────────────────────────────────────────────
  static const Color _bg = Color(0xFFFFF6FA);
  static const Color _surface = Color(0xFFFFFFFF);
  static const Color _card = Color(0xFFFFEAF3);
  static const Color _green = Color(0xFF00C853);
  static const Color _gold = Color(0xFFFFBB00);
  static const Color _red = Color(0xFFFF5252);
  static const Color _purple = Color(0xFF6C63FF);
  static const Color _text = Color(0xFF201A22);
  static const Color _muted = Color(0xFF8C7A88);
  static const Color _border = Color(0xFFF0DCE8);
  static const Color _amber = Color(0xFFFFA000); // "Arrived" state button
  static const Color _darkRed =
      Color(0xFFC62828); // "End Ride" state button — distinct from _red

  String _rideCity = kDefaultCity;

  LatLng get _cityFallbackCenter {
    final center = cityCenterCoordinates(_rideCity);
    return LatLng(center.$1, center.$2);
  }
  // (#FF5252), which stays reserved for error SnackBars only.

  bool get _isCargoRide {
    final type = (widget.ride.vehicleType ?? '').trim().toLowerCase();
    return type == 'lorry' || type == 'mini_truck';
  }

  bool get _isParcelRide {
    final type = (widget.ride.vehicleType ?? '').trim().toLowerCase();
    return type == 'parcel';
  }

  // ── State ────────────────────────────────────────────────────
  String _rideStatus = '';
  bool _isLoading = true;
  Position? _currentPosition;
  StreamSubscription<Position>? _locationSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _rideDocSubscription;
  StreamSubscription<DatabaseEvent>? _activeRideStatusSub;
  final MapController _mapController = MapController();
  final MapService _mapService = MapService();
  bool _rideMapReady = false;
  LatLng? _pendingRideMapCenter;
  double? _pendingRideMapZoom;

  // Captain location for map
  double? _captainLat;
  double? _captainLng;
  double? _captainBearingDegrees;
  AnimationController? _captainMarkerMoveCtrl;
  List<LatLng> _routePoints = [];
  int _routeRequestId = 0;
  double _finalFare = 0;
  double _netEarnings = 0;
  double _commissionAmount = 0;
  String _paymentStatus = 'pending';
  String _pickupAddress = '---';
  String _dropAddress = '---';
  double? _dropLatitude;
  double? _dropLongitude;
  String _customerPhone = 'Contact available';
  // Parcel-only: who the hero should hand the parcel to at drop-off.
  // Empty strings mean the field wasn't collected (e.g. an older ride
  // doc created before this field existed) — the UI hides the row.
  String _recipientName = '';
  String _recipientPhone = '';
  double _estimatedFare = 0;
  double _rideFareAmount = 0;
  double _tipAmount = 0;
  final TextEditingController _otpController = TextEditingController();
  String _rideOtpCode = '';
  bool _verifyingOtp = false;
  bool _liveLocationCleanedUp = false;
  // Set in initState() if widget.rideDocId arrives empty (hero_home_screen.dart
  // no longer silently substitutes the RTDB push key here — see its
  // _acceptRide() comment). build() shows a dedicated error state instead
  // of proceeding with a Firestore/OTP setup that would silently be wrong.
  bool _missingRideDocId = false;

  // Actual tracked distance during trip
  double _actualDistanceKm = 0;
  Position? _prevTrackingPosition;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRideCity());
    WidgetsBinding.instance.addObserver(this);

    if (widget.rideDocId.trim().isEmpty) {
      debugPrint(
        '[HeroRideScreen] ❌ rideDocId is empty — the accepted-ride ping '
        'was missing its Firestore doc link. Skipping ride setup; '
        'build() will show an error state instead of a wrong OTP.',
      );
      _missingRideDocId = true;
      return;
    }

    // ✅ Generate Local OTP on Init
    _rideOtpCode = generateLocalOtp(widget.rideDocId);

    _rideStatus = widget.ride.status ?? 'accepted';
    _pickupAddress = widget.ride.pickupAddress ?? '---';
    _dropAddress = widget.ride.dropAddress ?? '---';
    // FIX (audit: customer/hero number wiring): this was reading
    // `widget.ride.heroPhone` as a placeholder for the CUSTOMER's phone —
    // that's the hero's own number (the Ride model has no customerPhone
    // field at all), so the hero briefly saw their own number labeled as
    // the customer's until the Firestore listener below overwrote it a
    // moment later. Use a neutral placeholder instead; the real
    // customerPhone always arrives via the _fetchRideStatus() listener
    // right after this runs.
    _customerPhone = 'Contact available';
    _estimatedFare = widget.ride.estimatedFare?.toDouble() ??
        widget.ride.fare?.toDouble() ??
        0;
    _rideFareAmount = _estimatedFare;
    _mapService.initialize();
    _startLocationUpdates();
    _fetchRideStatus();
    _listenActiveRideStatus();
    unawaited(_loadRoadRoute());
  }

  Future<void> _loadRideCity() async {
    final city = await CityService.getCurrentCity();
    if (!mounted) return;
    setState(() => _rideCity = citySlugFromName(city) ?? kDefaultCity);
  }

  // NEW (belt-and-suspenders alongside the optimistic setState() in
  // _arriveTrip()/_startTrip()): self-heals _rideStatus from RTDB's
  // active_rides/{rideDocId} node directly, same source of truth
  // ride_tracking_screen.dart (the customer's screen) already reads.
  // Covers the case the optimistic local set alone can't — hero force-
  // closes/reopens this screen mid-ride, or two devices somehow end up
  // on the same ride — where a fresh widget instance would otherwise
  // start back at widget.ride.status ('accepted') until Firestore
  // eventually says otherwise (which, per the Phase 4a migration, is
  // never, for 'arrived'/'in_progress').
  void _listenActiveRideStatus() {
    if (widget.rideDocId.isEmpty) return;
    _activeRideStatusSub = FirebaseDatabase.instance
        .ref('active_rides/${widget.rideDocId}')
        .onValue
        .listen(
      (event) {
        if (!mounted) return;
        final raw = event.snapshot.value;
        final rtdbStatus = raw is Map ? raw['status'] as String? : null;
        if (rtdbStatus == null || rtdbStatus == _rideStatus) return;
        setState(() => _rideStatus = rtdbStatus);
      },
      onError: (Object e) {
        debugPrint('[HeroRideScreen] active_rides listener error: $e');
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      debugPrint('[HeroRideScreen] App resumed - refreshing ride map');
      if (!mounted) {
        return;
      }
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        try {
          final mapCenter = _currentPosition != null
              ? LatLng(
                  _currentPosition!.latitude,
                  _currentPosition!.longitude,
                )
              : _captainLat != null && _captainLng != null
                  ? LatLng(_captainLat!, _captainLng!)
                  : widget.ride.pickupLatitude != null &&
                          widget.ride.pickupLongitude != null
                      ? LatLng(
                          widget.ride.pickupLatitude!,
                          widget.ride.pickupLongitude!,
                        )
                      : _cityFallbackCenter;
          _moveRideMap(mapCenter, 15);
        } catch (e) {
          debugPrint('[HeroRideScreen] Map refresh failed on resume: $e');
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _locationSubscription?.cancel();
    _rideDocSubscription?.cancel();
    _activeRideStatusSub?.cancel();
    _disposeCaptainMarkerAnimation();
    _otpController.dispose();

    // ✅ FIX: Cancel notification if screen closes abruptly
    if (widget.rideDocId.isNotEmpty && _rideStatus != 'paid') {
      unawaited(
        HeroRideNotificationService.cancelRideNotification(widget.rideDocId),
      );
    }

    super.dispose();
  }

  Future<void> _cleanupLiveLocationNode() async {
    if (_liveLocationCleanedUp || widget.rideDocId.isEmpty) {
      return;
    }
    _liveLocationCleanedUp = true;
    try {
      await FirebaseDatabase.instance
          .ref('live_locations/${widget.rideDocId}')
          .remove();
      debugPrint(
        '[HeroRideScreen] Removed RTDB live location for ${widget.rideDocId}',
      );
    } catch (e) {
      debugPrint('[HeroRideScreen] Live location cleanup failed: $e');
    }
  }

  void _moveRideMap(LatLng center, double zoom) {
    _pendingRideMapCenter = center;
    _pendingRideMapZoom = zoom;
    if (!_rideMapReady) {
      debugPrint('[HeroRideScreen] Ride map move queued until ready');
      return;
    }
    try {
      _mapController.move(center, zoom);
      _pendingRideMapCenter = null;
      _pendingRideMapZoom = null;
    } catch (e) {
      debugPrint('[HeroRideScreen] Ride map move failed: $e');
    }
  }

  void _handleRideMapReady() {
    _rideMapReady = true;
    final center = _pendingRideMapCenter;
    if (center != null) {
      _moveRideMap(center, _pendingRideMapZoom ?? 15);
    }
  }

  double _resolvePositionBearing(Position position) {
    final previous = _currentPosition;
    if (previous != null) {
      final movedMeters = Geolocator.distanceBetween(
        previous.latitude,
        previous.longitude,
        position.latitude,
        position.longitude,
      );
      if (movedMeters > 2) {
        return _bearingBetween(
          LatLng(previous.latitude, previous.longitude),
          LatLng(position.latitude, position.longitude),
        );
      }
    }

    final heading = position.heading;
    if (!heading.isNaN && heading >= 0) {
      return heading;
    }
    return _captainBearingDegrees ?? 0;
  }

  double _bearingBetween(LatLng start, LatLng end) {
    final lat1 = start.latitude * math.pi / 180;
    final lat2 = end.latitude * math.pi / 180;
    final dLng = (end.longitude - start.longitude) * math.pi / 180;
    final y = math.sin(dLng) * math.cos(lat2);
    final x = (math.cos(lat1) * math.sin(lat2)) -
        (math.sin(lat1) * math.cos(lat2) * math.cos(dLng));
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  String _assetForVehicleType(String? vehicleType) {
    final normalized = vehicleType?.trim().toLowerCase() ?? '';
    if (normalized.contains('auto')) {
      return 'assets/images/top_auto.png';
    }
    if (normalized.contains('car') ||
        normalized.contains('cab') ||
        normalized.contains('mini')) {
      return 'assets/images/top_cab.png';
    }
    return 'assets/images/top_bike.png';
  }

  void _disposeCaptainMarkerAnimation() {
    final controller = _captainMarkerMoveCtrl;
    _captainMarkerMoveCtrl = null;
    controller?.stop();
    controller?.dispose();
  }

  void _animateCaptainMarkerTo(Position position, double bearingDegrees) {
    if (!mounted) {
      return;
    }
    final target = LatLng(position.latitude, position.longitude);
    final start = _captainLat != null && _captainLng != null
        ? LatLng(_captainLat!, _captainLng!)
        : null;

    _disposeCaptainMarkerAnimation();
    if (start == null) {
      setState(() {
        _captainLat = target.latitude;
        _captainLng = target.longitude;
        _captainBearingDegrees = bearingDegrees;
      });
      return;
    }

    final movedMeters = Geolocator.distanceBetween(
      start.latitude,
      start.longitude,
      target.latitude,
      target.longitude,
    );
    if (movedMeters < 0.5) {
      setState(() {
        _captainLat = target.latitude;
        _captainLng = target.longitude;
        _captainBearingDegrees = bearingDegrees;
      });
      return;
    }

    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    final curved = CurvedAnimation(
      parent: controller,
      curve: Curves.easeInOutCubic,
    );
    _captainMarkerMoveCtrl = controller;
    controller.addListener(() {
      if (!mounted || _captainMarkerMoveCtrl != controller) {
        return;
      }
      final t = curved.value;
      setState(() {
        _captainLat = start.latitude + ((target.latitude - start.latitude) * t);
        _captainLng =
            start.longitude + ((target.longitude - start.longitude) * t);
        _captainBearingDegrees = bearingDegrees;
      });
    });
    controller.addStatusListener((status) {
      if (status != AnimationStatus.completed ||
          !mounted ||
          _captainMarkerMoveCtrl != controller) {
        return;
      }
      setState(() {
        _captainLat = target.latitude;
        _captainLng = target.longitude;
        _captainBearingDegrees = bearingDegrees;
      });
      _captainMarkerMoveCtrl = null;
      controller.dispose();
    });
    controller.forward();
  }

  // ── Location Updates ─────────────────────────────────────────
  Future<void> _startLocationUpdates() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        final result = await Geolocator.requestPermission();
        if (result == LocationPermission.denied ||
            result == LocationPermission.deniedForever) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Location permission is required for navigation'),
                backgroundColor: _red,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          return;
        }
      }

      _locationSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 15,
        ),
      ).listen((position) {
        if (mounted) {
          final bearingDegrees = _resolvePositionBearing(position);
          setState(() {
            if (_rideStatus == 'started' || _rideStatus == 'in_progress') {
              if (_prevTrackingPosition != null) {
                final d = Geolocator.distanceBetween(
                  _prevTrackingPosition!.latitude,
                  _prevTrackingPosition!.longitude,
                  position.latitude,
                  position.longitude,
                );
                _actualDistanceKm += d / 1000.0; // convert meters to km
              }
              _prevTrackingPosition = position;
            }

            _currentPosition = position;
          });
          // Write live location to RTDB
          if (widget.rideDocId.isNotEmpty) {
            unawaited(
              FirebaseDatabase.instance
                  .ref()
                  .child('live_locations/${widget.rideDocId}')
                  .set({
                'lat': position.latitude,
                'lng': position.longitude,
                'heading': bearingDegrees,
                'updatedAt': ServerValue.timestamp,
              }),
            );
          }
          _animateCaptainMarkerTo(position, bearingDegrees);
          if (_routePoints.isEmpty) {
            unawaited(_loadRoadRoute());
          }
        }
      });
    } catch (e) {
      debugPrint('Location error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Location service error: ${e.toString()}'),
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _loadRoadRoute() async {
    final start = _captainLat != null && _captainLng != null
        ? LatLng(_captainLat!, _captainLng!)
        : _currentPosition != null
            ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
            : null;
    final target = _rideStatus == 'in_progress'
        ? (_dropLatitude != null && _dropLongitude != null
            ? LatLng(_dropLatitude!, _dropLongitude!)
            : null)
        : (widget.ride.pickupLatitude != null &&
                widget.ride.pickupLongitude != null
            ? LatLng(widget.ride.pickupLatitude!, widget.ride.pickupLongitude!)
            : null);
    if (start == null || target == null) {
      if (mounted && _routePoints.isNotEmpty) {
        setState(() => _routePoints = []);
      }
      return;
    }

    try {
      final requestId = ++_routeRequestId;
      await _mapService.initialize();
      final route = await _mapService.getRoute(start, target);
      if (!mounted || requestId != _routeRequestId) {
        return;
      }
      setState(() {
        _routePoints = route?.points ?? [];
      });
    } catch (e) {
      debugPrint('Hero route load error: $e');
      if (mounted) {
        setState(() => _routePoints = []);
      }
    }
  }

  // Fetch latest ride status from Firestore
  void _fetchRideStatus() {
    _rideDocSubscription?.cancel();
    _rideDocSubscription = FirebaseFirestore.instance
        .collection('rides')
        .doc(widget.rideDocId)
        .trackedSnapshots()
        .listen((snap) {
      if (snap.exists && mounted) {
        final data = snap.data()!;
        final nextStatus = data['status'] as String? ?? 'accepted';
        if (nextStatus == 'completed' || nextStatus.startsWith('cancelled')) {
          unawaited(_cleanupLiveLocationNode());
        }
        final previousStatus = _rideStatus;
        setState(() {
          _rideStatus = nextStatus;
          _pickupAddress = data['pickupAddress'] as String? ??
              data['pickupLocation'] as String? ??
              _pickupAddress;
          _dropAddress = data['dropAddress'] as String? ??
              data['dropLocation'] as String? ??
              _dropAddress;
          _customerPhone = data['customerPhone'] as String? ??
              data['customerContact'] as String? ??
              _customerPhone;
          _recipientName = data['recipientName'] as String? ?? _recipientName;
          _recipientPhone =
              data['recipientPhone'] as String? ?? _recipientPhone;
          _estimatedFare = (data['estimatedFare'] as num?)?.toDouble() ??
              (data['fare'] as num?)?.toDouble() ??
              _estimatedFare;
          _rideFareAmount = (data['actualFare'] as num?)?.toDouble() ??
              (data['lockedFare'] as num?)?.toDouble() ??
              (data['estimatedFare'] as num?)?.toDouble() ??
              (data['fare'] as num?)?.toDouble() ??
              _rideFareAmount;
          _tipAmount = (data['tipAmount'] as num?)?.toDouble() ?? _tipAmount;

          // ✅ Always use local deterministic OTP
          _rideOtpCode = generateLocalOtp(widget.rideDocId);

          _finalFare = (data['finalFare'] as num?)?.toDouble() ??
              (data['estimatedFare'] as num?)?.toDouble() ??
              (data['fare'] as num?)?.toDouble() ??
              _estimatedFare;
          _netEarnings =
              (data['netEarnings'] as num?)?.toDouble() ?? _netEarnings;
          _commissionAmount =
              (data['commission'] as num?)?.toDouble() ?? _commissionAmount;
          _paymentStatus = data['paymentStatus'] as String? ?? _paymentStatus;
          _isLoading = false;
        });
        if (previousStatus != nextStatus) {
          unawaited(_loadRoadRoute());
        }
        // FIX (Real-Time Cancellation Sync, Aug 11 2026): the status
        // check above already detected 'cancelled' and cleaned up the
        // RTDB live-location node, but nothing told the hero — they
        // could keep driving to a pickup/drop that no longer exists and
        // tap Arrived/Start/Complete against a cancelled doc. Only fire
        // once, on the transition into cancelled (not on every snapshot
        // while already cancelled).
        if (previousStatus != nextStatus &&
            nextStatus.startsWith('cancelled') &&
            !_cancellationHandled) {
          _cancellationHandled = true;
          unawaited(_handleCancelledByCustomer());
        }
      }
    });
  }

  bool _cancellationHandled = false;

  /// Customer cancelled while this hero was actively working the ride.
  /// Restores the hero to the dispatch pool (mirrors the isAvailable
  /// fix in hero_home_screen.dart's _completeRide()) and cleanly exits
  /// back to the Home screen after a blocking dialog.
  Future<void> _handleCancelledByCustomer() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      try {
        await FirebaseFirestore.instance
            .collection('heroes')
            .doc(uid)
            .set({'isAvailable': true}, SetOptions(merge: true));
        await FirebaseDatabase.instance
            .ref('online_heroes/$uid')
            .update({'isAvailable': true});
      } catch (e) {
        debugPrint(
            '[CaptainRideScreen] isAvailable restore on cancel failed: $e');
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Booking Cancelled'),
        content: const Text('Booking was cancelled by the customer.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  // ── Trip Actions ─────────────────────────────────────────────
  // FIX (Phase 4a, WhatsApp/Uber-model active-ride migration): 'arrived'
  // used to be a Firestore .update() on every single tap -- billed as a
  // write PLUS a read on every customer/admin screen with a live
  // .snapshots() listener open on this doc at that moment. Now writes
  // straight to RTDB's active_rides/{rideDocId} node instead (same node
  // _startTrip() below writes to, same one _completeTrip() deletes on
  // final completion). Firestore's rides doc is untouched until the
  // trip actually completes.
  Future<void> _arriveTrip() async {
    try {
      await FirebaseDatabase.instance
          .ref('active_rides/${widget.rideDocId}')
          .update({
        'status': 'arrived',
        'arrivedAt': ServerValue.timestamp,
        'updatedAt': ServerValue.timestamp,
      });
      if (mounted) {
        setState(() => _rideStatus = 'arrived');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Arrived at pickup!'),
            backgroundColor: _green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _startTrip() async {
    final enteredOtp = _otpController.text.trim();
    if (_rideOtpCode.isNotEmpty && enteredOtp != _rideOtpCode) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('❌ Incorrect OTP, please ask the customer to confirm'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    setState(() => _verifyingOtp = true);
    try {
      // FIX (Phase 4a): same migration as _arriveTrip() above --
      // 'in_progress' is a rapid, mid-ride transition, not a billing
      // record, so it belongs in RTDB, not Firestore. rideOtpVerifiedAt
      // moves with it since it's just a timestamp on the same transient
      // transition, not something admin billing reports read.
      await FirebaseDatabase.instance
          .ref('active_rides/${widget.rideDocId}')
          .update({
        'status': 'in_progress',
        'startedAt': ServerValue.timestamp,
        'rideOtpVerifiedAt': ServerValue.timestamp,
        'updatedAt': ServerValue.timestamp,
      });
      if (mounted) {
        // FIX (root cause of "OTP verified, Start Trip tapped, hero
        // screen just sits on the same page"): _arriveTrip() right
        // above this method optimistically sets _rideStatus locally
        // right after its RTDB write — this method never did the same
        // for the 'in_progress' transition, and (per the Phase 4a
        // migration) neither Firestore nor any RTDB listener on this
        // screen ever feeds 'in_progress' back in any other way. Local
        // _rideStatus was silently stuck at 'arrived' forever after a
        // successful Start Trip, so the UI never advanced past the OTP
        // step to the drop-off/navigate controls, even though the RTDB
        // write itself (now that active_rides has a rule — see the
        // earlier database.rules.json fix) succeeded correctly.
        setState(() {
          _verifyingOtp = false;
          _rideStatus = 'in_progress';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Trip started! Navigate to destination'),
            backgroundColor: _green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _verifyingOtp = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _completeTrip() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final rideRef =
          FirebaseFirestore.instance.collection('rides').doc(widget.rideDocId);
      // Get locked ride fare settings
      final rideSnap = await rideRef.get();
      final rideData = rideSnap.data();
      // Idempotency guard: skip wallet credit if already settled
      if (rideData?['paymentStatus'] == 'settled') {
        debugPrint('[HeroRideScreen] Payment already settled — skipping');
        return;
      }

      final tipAmount = (rideData?['tipAmount'] as num?)?.toDouble() ?? 0.0;
      final vehicleType = (widget.ride.vehicleType ?? '').trim().toLowerCase();
      final bool isBike = vehicleType == 'bike';

      final double fareBeforeTip;
      final double billedDistanceKm;
      final double? bikePerKmUsed;

      if (isBike) {
        // ── Bike: FareRates (day/night) + distance-floor fix ────────
        // Rate is resolved at COMPLETION time, not booking time, per
        // the design decision that a ride crossing the day/night
        // boundary bills at whatever rate is in effect when it ends.
        //
        // Distance is the greater of the hero's GPS-tracked
        // _actualDistanceKm and the road-route distance captured at
        // booking time (bike_booking_screen.dart writes
        // routeDistanceKm). This was the confirmed root cause of a
        // real fare-mismatch report: sparse GPS sampling / a
        // 15m distanceFilter / app backgrounding can undercount actual
        // distance travelled well below the true route length, which
        // previously produced an artificially low final bill on a trip
        // that was genuinely longer. Flooring at the route distance
        // makes that undercounting unable to produce a bill lower than
        // what the customer's own pre-ride estimate was based on.
        final routeDistanceKm =
            (rideData?['routeDistanceKm'] as num?)?.toDouble() ?? 0.0;
        billedDistanceKm = math.max(_actualDistanceKm, routeDistanceKm);
        bikePerKmUsed = FareRates.resolveBikePerKm(DateTime.now());
        fareBeforeTip = FareRates.calculateBikeFare(
          distanceKm: billedDistanceKm,
          perKm: bikePerKmUsed,
        );
        // TEMP DEBUG — remove once Bug 1 (₹25 flat-fare regression) is
        // confirmed fixed on a live retest. Prints every input the bike
        // fare formula uses so a real device console can confirm actual
        // runtime values instead of static code-reading.
        debugPrint(
          '[FARE DEBUG][bike] actualDistanceKm=$_actualDistanceKm '
          'routeDistanceKm=$routeDistanceKm billedDistanceKm=$billedDistanceKm '
          'perKmUsed=$bikePerKmUsed baseFare=${FareRates.bikeBaseFare} '
          'baseDistanceKm=${FareRates.bikeBaseDistanceKm} '
          'fareBeforeTip=$fareBeforeTip tipAmount=$tipAmount',
        );
      } else {
        // ── Every other category: auto / cab / parcel / mini_truck /
        // lorry / emergency_manpower ──────────────────────────────
        // CONFIRMED BUG FIX: baseFare/farePerKm are now written for
        // every non-bike category at booking time (bike_booking_screen
        // .dart's _createRide()), using each category's real rate from
        // RideModel.defaultFares — previously these fields were never
        // written for non-bike rides at all, so this always silently
        // fell back to hardcoded defaults (25.0 / 6.0 — bike's rate, not
        // this category's real rate) that also disagreed with the
        // booking-time baseDistance (2.0 in the old table vs 1.0 here).
        // The ?? fallbacks stay in place only for pre-existing legacy
        // ride docs created before the booking-time snapshot fix
        // shipped — but they now read from the SAME central FareRates
        // table used everywhere else (lib/config/fare_rates.dart)
        // instead of a second, separately hardcoded set of numbers, so
        // a legacy ride's fallback fare terms can never again disagree
        // with what booking-time would have quoted for this category.
        final baseFare = (rideData?['baseFare'] as num?)?.toDouble() ??
            FareRates.baseFareFor(vehicleType);
        final farePerKm = (rideData?['farePerKm'] as num?)?.toDouble() ??
            FareRates.resolvePerKm(vehicleType, DateTime.now());
        final double legacyBaseDistance =
            (rideData?['baseDistance'] as num?)?.toDouble() ??
                FareRates.baseDistanceKmFor(vehicleType);
        // Same Option C distance-floor fix as the bike branch above,
        // now extended to every other category: bill on whichever is
        // larger, the hero's GPS-tracked distance or the road-route
        // distance captured at booking time. Previously this branch had
        // no floor at all, so GPS undercounting (sparse sampling, app
        // backgrounding, a quick test ride) could collapse the bill to
        // flat baseFare with zero distance charge regardless of the
        // trip's real length.
        final routeDistanceKm =
            (rideData?['routeDistanceKm'] as num?)?.toDouble() ?? 0.0;
        billedDistanceKm = math.max(_actualDistanceKm, routeDistanceKm);
        bikePerKmUsed = null;
        final double extraKm = billedDistanceKm > legacyBaseDistance
            ? (billedDistanceKm - legacyBaseDistance)
            : 0.0;
        fareBeforeTip = billedDistanceKm <= legacyBaseDistance
            ? baseFare
            : (baseFare + (extraKm * farePerKm)).roundToDouble();
        // TEMP DEBUG — remove once Bug 1 is confirmed fixed on a live
        // retest. Prints every input the non-bike fare formula uses,
        // including the raw rideData.baseFare/farePerKm/routeDistanceKm
        // values, so Nizam's next console capture can confirm the fix
        // (fields now populated, not null) with real numbers.
        debugPrint(
          '[FARE DEBUG][else:$vehicleType] actualDistanceKm=$_actualDistanceKm '
          'rideData.baseFare=${rideData?['baseFare']} '
          'rideData.farePerKm=${rideData?['farePerKm']} '
          'rideData.routeDistanceKm=${rideData?['routeDistanceKm']} '
          'resolvedBaseFare=$baseFare resolvedFarePerKm=$farePerKm '
          'routeDistanceKm=$routeDistanceKm '
          'legacyBaseDistance=$legacyBaseDistance extraKm=$extraKm '
          'billedDistanceKm=$billedDistanceKm fareBeforeTip=$fareBeforeTip '
          'tipAmount=$tipAmount',
        );
      }

      final double finalFare = fareBeforeTip + tipAmount;

      final fare = finalFare;
      // Definitive fare for this completed trip

      // Hero is still credited the FULL fare here — the usage fee is a
      // separate wallet debit (HeroWalletService.flushUsageCost(),
      // triggered later in _markPaymentReceived once payment is
      // actually collected), never a cut taken out of this earnings
      // credit. `adminCommission`/`commission` below are purely an
      // admin-reporting estimate of that upcoming debit (same
      // 3.3%/₹2-floor formula, referenced rather than duplicated so it
      // can never drift from the real charge) — writing them here does
      // not itself move any money.
      final double netEarnings = fare;
      final double estimatedCommission = fare <= 0
          ? 0.0
          : (fare * HeroWalletService.usageFeeRate >
                  HeroWalletService.usageFeeMinimum
              ? fare * HeroWalletService.usageFeeRate
              : HeroWalletService.usageFeeMinimum);
      final double commission = estimatedCommission;
      final double adminCommission = estimatedCommission;

      // FIX (Phase 4a): arrivedAt/startedAt now live only in RTDB's
      // active_rides/{rideDocId} node (see _arriveTrip()/_startTrip()
      // above) while the ride is in progress, and that node gets
      // deleted right below once this trip is done -- so this is the
      // last moment either timestamp is readable. Pull them into the
      // FINAL Firestore write here so the permanent billing/history
      // record for this ride still has a complete timeline, exactly as
      // it did before this migration.
      final activeRideRef =
          FirebaseDatabase.instance.ref('active_rides/${widget.rideDocId}');
      Timestamp? arrivedAt;
      Timestamp? startedAt;
      try {
        final activeRideSnap = await activeRideRef.get();
        final activeRideData = activeRideSnap.value;
        if (activeRideData is Map) {
          final arrivedMs = activeRideData['arrivedAt'] as int?;
          final startedMs = activeRideData['startedAt'] as int?;
          if (arrivedMs != null) {
            arrivedAt = Timestamp.fromMillisecondsSinceEpoch(arrivedMs);
          }
          if (startedMs != null) {
            startedAt = Timestamp.fromMillisecondsSinceEpoch(startedMs);
          }
        }
      } catch (e) {
        debugPrint(
            '[HeroRideScreen] active_rides read-before-complete failed (non-fatal): $e');
      }

      // Update ride status with real-time distance and final bill
      await rideRef.update({
        'status': 'completed',
        'completedAt': FieldValue.serverTimestamp(),
        'completedBy': user?.uid ?? '',
        if (arrivedAt != null) 'arrivedAt': arrivedAt,
        if (startedAt != null) 'startedAt': startedAt,
        'commission': commission,
        'netEarnings': netEarnings,
        'heroEarning': netEarnings,
        'adminCommission': adminCommission,
        'isZeroCommission': false,
        'actualFare': fareBeforeTip,
        'finalFare': finalFare,
        'tipAmount': tipAmount,
        // Unchanged meaning: the raw GPS-tracked distance, exactly as
        // before — never overwritten with the billed/floored value.
        'actualDistanceKm': _actualDistanceKm,
        // Audit trail for the bike distance-floor logic above: what
        // distance the bill actually used, and (bike only) which
        // day/night rate was applied. Both null-safe for non-bike rides.
        'billedDistanceKm': billedDistanceKm,
        if (bikePerKmUsed != null) 'bikePerKmApplied': bikePerKmUsed,
        'paymentStatus': 'pending_collection',
      });
      unawaited(activeRideRef.remove());
      await _cleanupLiveLocationNode();

      // ✅ FIX: Kill the ride notification when ride completes
      if (widget.rideDocId.isNotEmpty) {
        try {
          await HeroRideNotificationService.cancelRideNotification(
              widget.rideDocId);
          debugPrint(
              '[HeroRideScreen] Ride notification cancelled on trip complete');
        } catch (e) {
          debugPrint('[HeroRideScreen] Notification cancel error: $e');
        }
      }

      // ── Wallet credit intentionally removed from _completeTrip() ──
      // All wallet updates happen ONLY in _markPaymentReceived()
      // to prevent double-credit.
      // ✅ This keeps a single source of truth.

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Ride ended. Collect ₹${fare.toStringAsFixed(0)} from the customer.',
            ),
            backgroundColor: _green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _reportPaymentIssue() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        return;
      }

      final rideRef =
          FirebaseFirestore.instance.collection('rides').doc(widget.rideDocId);
      final heroRef =
          FirebaseFirestore.instance.collection('heroes').doc(user.uid);
      await rideRef.set(
        {
          'status': 'dispute',
          'paymentStatus': 'dispute',
          'paymentDispute': true,
          'disputeReason': 'payment_not_received',
          'disputeRaisedBy': user.uid,
          'disputeRaisedAt': FieldValue.serverTimestamp(),
          'adminAlertRequired': true,
          'archivedAt': FieldValue.serverTimestamp(),
          'archivedForHero': true,
        },
        SetOptions(merge: true),
      );
      // FIX (Step 1 leftover, found while doing Phase 4a in this same
      // file): 'status': 'online' here was a Firestore presence write
      // that survived the earlier WhatsApp-model presence migration —
      // Firestore no longer tracks hero online/offline at all (RTDB's
      // online_heroes/{uid} is the only source of truth now). Removed;
      // isAvailable/activeRideId stay since those aren't presence flags.
      await heroRef.set(
        {
          'isAvailable': true,
          'activeRideId': null,
          'lastUpdated': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await FirebaseDatabase.instance
          .ref('live_locations/${widget.rideDocId}')
          .remove();
      // FIX (Phase 4a): dispute is a terminal outcome too (goes to
      // Firestore above for admin review), so the transient RTDB status
      // node has nothing left to track.
      await FirebaseDatabase.instance
          .ref('active_rides/${widget.rideDocId}')
          .remove();
      await FirebaseDatabase.instance
          .ref('online_heroes/${user.uid}')
          .update({'isAvailable': true});

      // ✅ FIX: Kill the ride notification when payment is marked received
      if (widget.rideDocId.isNotEmpty) {
        try {
          await HeroRideNotificationService.cancelRideNotification(
              widget.rideDocId);
          debugPrint(
              '[HeroRideScreen] Ride notification cancelled on payment received');
        } catch (e) {
          debugPrint('[HeroRideScreen] Notification cancel error: $e');
        }
      }

      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Payment issue reported. Admin has been alerted.'),
          backgroundColor: _gold,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to report issue: $e'),
          backgroundColor: _red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ── Navigation ───────────────────────────────────────────────
  // FIX (Nizam's "Self vs MyAllin1" payment-collection split): this
  // used to be a single "BILL RECEIVED" button that always assumed the
  // hero personally collected cash. Now the hero picks which of the two
  // real-world outcomes happened before this method runs:
  //   'self'     — hero collected cash/GPay/etc into their OWN hand or
  //                account. Unchanged from the old behavior: fare is
  //                credited to heroes/{uid}.walletBalance as the hero's
  //                own earnings, AND the usage-charge (infra cost
  //                recovery) is flushed from hero_wallets — the hero
  //                really did receive money, so both ledgers move.
  //   'myallin1' — customer paid straight to the company's own UPI
  //                (PaymentConfig.companyUpiId), so the hero never
  //                touched the money at all. heroes/{uid}.walletBalance
  //                and hero_wallets are BOTH left untouched (crediting
  //                "earnings" for cash the hero never received would be
  //                wrong, and charging an infra fee out of a wallet
  //                that received nothing would be unfair) — instead a
  //                record goes to `company_payments_received` for the
  //                Admin app to verify/reconcile (see
  //                lib/screens/admin/payments_received_screen.dart).
  // Deliberately "Fast mode" per Nizam's explicit instruction: no proof/
  // reference-number field, hero visually confirms the customer's
  // screen and taps. This is a trust-based control, same trust level as
  // the pre-existing cash flow already had.
  // NEW (Aug 12 2026 — Nizam's "Self" QR-collection flow: "self option
  // um action nadakanum and same time popup open aagi... customer pay
  // pannuratha hero oathutu qr pop corner la iruka close mark press
  // pannitu hero payment recieve nu kudupparu"): tapping "PAID AS CASH
  // (SELF)" now shows the hero's saved payment QR big enough for the
  // customer to scan FIRST — _markPaymentReceived('self') (the actual
  // wallet-credit + ride-settle write) only fires once the hero taps
  // the popup's own close (X), i.e. after they've visually confirmed
  // the customer actually paid. HeroPaymentQrPopup.show() awaits until
  // that close tap, so this sequencing falls out naturally from await.
  Future<void> _showSelfQrThenMarkPaid() async {
    await HeroPaymentQrPopup.show(context);
    if (!mounted) return;
    await _markPaymentReceived('self');
  }

  Future<void> _markPaymentReceived(String method) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        return;
      }

      final rideRef =
          FirebaseFirestore.instance.collection('rides').doc(widget.rideDocId);
      final rideSnap = await rideRef.get();
      final rideData = rideSnap.data() ?? <String, dynamic>{};
      // Idempotency guard: skip if already settled or paid via wallet
      // ('paid_by_wallet' already credited the hero in the customer's
      // wallet transaction — crediting again here would double-pay).
      if (rideData['paymentStatus'] == 'settled' ||
          rideData['paymentStatus'] == 'paid' ||
          rideData['paymentStatus'] == 'paid_by_wallet') {
        debugPrint(
            '[HeroRideScreen] Payment already processed — skipping markPaymentReceived');
        return;
      }

      final double rideFare = ((rideData['actualFare'] ??
              rideData['lockedFare'] ??
              rideData['estimatedFare'] ??
              rideData['fare'] ??
              _rideFareAmount) as num)
          .toDouble();
      final double tipAmount =
          ((rideData['tipAmount'] ?? _tipAmount) as num).toDouble();
      final double fare = rideFare + tipAmount;
      // Hero is still credited the FULL fare here — the usage fee is a
      // separate wallet debit (HeroWalletService.flushUsageCost(),
      // triggered further down for the 'self' path), never a cut taken
      // out of this earnings credit. `commission` below is purely an
      // admin/hero-facing ledger estimate of that debit (same
      // 3.3%/₹2-floor formula as flushUsageCost() itself, referenced
      // rather than duplicated so it can never drift from the real
      // charge).
      final double commission = fare <= 0
          ? 0.0
          : (fare * HeroWalletService.usageFeeRate >
                  HeroWalletService.usageFeeMinimum
              ? fare * HeroWalletService.usageFeeRate
              : HeroWalletService.usageFeeMinimum);
      final double netEarnings = fare;

      await rideRef.update({
        'status': 'paid',
        'paymentStatus': 'settled',
        'paymentCollectionMethod': method, // 'self' | 'myallin1'
        'actualFare': rideFare,
        'tipAmount': tipAmount,
        'finalFare': fare,
        'paidAt': FieldValue.serverTimestamp(),
        'paymentReceivedBy': user.uid,
        'archivedAt': FieldValue.serverTimestamp(),
        'archivedForHero': true,
      });

      bool walletEligible = true;

      if (method == 'myallin1') {
        // Money already sits in the company UPI account — do NOT touch
        // heroes/{uid}.walletBalance or hero_wallets at all. Just leave
        // an admin-verifiable record.
        await FirebaseFirestore.instance
            .collection('company_payments_received')
            .add({
          'rideId': widget.rideDocId,
          'heroId': user.uid,
          'heroName': widget.ride.heroName ?? '',
          'customerId': rideData['customerId'] ?? widget.ride.customerId,
          'fare': rideFare,
          'tip': tipAmount,
          'amount': fare,
          'paymentMethod': 'myallin1_upi',
          'collectedAt': FieldValue.serverTimestamp(),
          'verified': false,
        });
      } else {
        // 'self' — hero physically collected the money. Unchanged from
        // the original single-button behavior.
        final heroRef =
            FirebaseFirestore.instance.collection('heroes').doc(user.uid);
        final heroSnap = await heroRef.get();
        final currentBalance =
            (heroSnap.data()?['walletBalance'] as num?)?.toDouble() ?? 0.0;
        final totalEarnings =
            (heroSnap.data()?['totalEarnings'] as num?)?.toDouble() ?? 0.0;
        final totalRides =
            (heroSnap.data()?['totalRides'] as num?)?.toInt() ?? 0;

        // FIX (RTDB Phase 3 Step 1 cleanup leftover, found during Phase
        // 4a work): this write used to also set 'status': 'online' on
        // the heroes doc. Presence is no longer sourced from Firestore
        // at all — online_heroes/{uid} in RTDB is the sole source of
        // truth — so that field was stale/dead and stays removed here.
        await heroRef.set(
          {
            'isAvailable': true,
            'activeRideId': null,
            'walletBalance': currentBalance + netEarnings,
            'totalEarnings': totalEarnings + netEarnings,
            'totalRides': totalRides + 1,
            'lastRideCompletedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
        await FirebaseFirestore.instance.collection('wallet_transactions').add({
          'heroId': user.uid,
          'type': 'credit',
          'amount': netEarnings,
          'commission': commission,
          'grossAmount': fare,
          'balanceBefore': currentBalance,
          'balanceAfter': currentBalance + netEarnings,
          'rideId': widget.rideDocId,
          'description': 'Payment collected for completed ride',
          'timestamp': FieldValue.serverTimestamp(),
        });
      }

      // APP INFRA COST RECOVERY (per Nizam's explicit instruction --
      // REPLACES the flat % commission model entirely): no cut of the
      // hero's fare is taken here at all. Instead, a minimal
      // usage-proportional fee (minutes spent Online + this ride) is
      // flushed from the in-memory accumulator to the hero's PREPAID
      // wallet in ONE batched write -- see HeroUsageAccumulatorService
      // / HeroWalletService.flushUsageCost() for the full rationale.
      //
      // FIX (Aug 11 2026 — Nizam's "Phase 1" revenue-leak audit fix):
      // this used to run ONLY on the 'self' path, on the reasoning that
      // a hero who never touched the customer's money (myallin1 path)
      // shouldn't be charged out of a wallet that received nothing this
      // ride. That reasoning conflated two SEPARATE wallets: the hero's
      // own earnings (heroes/{uid}.walletBalance, 'self'-only, correctly
      // untouched on myallin1 — the hero genuinely never held that cash)
      // and the PREPAID infra-fee wallet (hero_wallets/{uid}.balance),
      // which pays for OUR server/database load of dispatching and
      // completing this ride — load that is IDENTICAL regardless of
      // which payment method the customer used. Skipping the flush on
      // myallin1 meant every company-UPI ride silently cost the platform
      // real infra spend with zero fee recovery — a straightforward
      // revenue leak, now closed by running this for both paths.
      try {
        // FIX (Dynamic Micro-Billing, Aug 11 2026): this method
        // (_markPaymentReceived) is a SEPARATE method from
        // _completeTrip() above — billedDistanceKm was a local
        // variable scoped to that other method, not visible here,
        // which is what the "Undefined name 'billedDistanceKm'"
        // compiler error was pointing at. Recomputed locally instead,
        // from the same rideData already fetched at the top of this
        // method (actualDistanceKm/routeDistanceKm are both written to
        // the rides doc by _completeTrip() before payment collection
        // ever runs) with a fallback to this screen's own live-tracked
        // _actualDistanceKm state field if the doc field is missing.
        final billedDistanceKm = math.max(
          (rideData['actualDistanceKm'] as num?)?.toDouble() ??
              _actualDistanceKm,
          (rideData['routeDistanceKm'] as num?)?.toDouble() ?? 0.0,
        );
        // FIX (Sep 22 2026 — usage-fee model change): orderAmount is
        // what flushUsageCost() now bills 3.3% (min ₹2) of — `fare`
        // above already includes the tip, same total the customer
        // actually paid.
        HeroUsageAccumulatorService().recordRideHandled(
          distanceKm: billedDistanceKm,
          orderAmount: fare,
        );
        // Ride is over — stop the billable meter (still tracked for the
        // hero's own "online time" stat, no longer read by billing).
        HeroUsageAccumulatorService().stopBillableWork();
        HeroUsageAccumulatorService().consumeBillableMinutes();
        HeroUsageAccumulatorService().consumeRideDistances();
        HeroUsageAccumulatorService().consumeRidesHandled();
        final orderAmounts =
            HeroUsageAccumulatorService().consumeOrderAmounts();
        await HeroWalletService().flushUsageCost(
          heroId: user.uid,
          heroName: widget.ride.heroName,
          orderAmounts: orderAmounts,
        );
        final walletSnap = await FirebaseFirestore.instance
            .collection('hero_wallets')
            .doc(user.uid)
            .get();
        walletEligible =
            (walletSnap.data()?['isEligibleForRequests'] as bool?) ?? true;
      } catch (e) {
        debugPrint(
            '[HeroRideScreen] Wallet usage-fee flush failed (non-fatal): $e');
      }

      // FIX (Phase 4a defensive cleanup): _completeTrip() already deletes
      // active_rides/{rideDocId} in the normal flow, but this method can
      // be reached via a separate payment-collection path. Removing here
      // too is idempotent (no-op if already gone) and guarantees no
      // stale transient-status node survives once payment is settled.
      unawaited(
        FirebaseDatabase.instance
            .ref('active_rides/${widget.rideDocId}')
            .remove(),
      );
      await FirebaseDatabase.instance
          .ref('live_locations/${widget.rideDocId}')
          .remove();
      await FirebaseDatabase.instance
          .ref('online_heroes/${user.uid}')
          .update({'isAvailable': walletEligible});
      if (!mounted) {
        return;
      }
      if (!walletEligible) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Wallet balance low — recharge to keep receiving trip requests.',
            ),
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Payment received. You are back online now.'),
          backgroundColor: _green,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Payment update failed: $e'),
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _navigateToPickup() async {
    final lat = widget.ride.pickupLatitude;
    final lng = widget.ride.pickupLongitude;
    if (lat == null || lng == null) {
      return;
    }

    final url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving',
    );
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _navigateToDestination() async {
    final lat = _dropLatitude;
    final lng = _dropLongitude;
    if (lat == null || lng == null) {
      return;
    }

    final url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving',
    );
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  // ── Call Customer ────────────────────────────────────────────
  Future<void> _callCustomer() async {
    final phone = _customerPhone.trim();
    if (phone.isEmpty || phone == 'Contact available') {
      return;
    }

    final url = Uri.parse('tel:$phone');
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    }
  }

  // ── UI Builders ──────────────────────────────────────────────
  Widget _buildActionButtons() {
    if (_rideStatus == 'paid') {
      return const SizedBox.shrink();
    }

    if (_rideStatus == 'completed') {
      final rideFare = _rideFareAmount > 0
          ? _rideFareAmount
          : (_estimatedFare > 0 ? _estimatedFare : _finalFare);
      final totalFare = rideFare + _tipAmount;
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Collect Payment',
              style: TextStyle(
                color: _text,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Show the final amount and confirm once payment is in your hand.',
              style: TextStyle(
                color: _muted,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _gold.withValues(alpha: 0.35)),
              ),
              child: Column(
                children: [
                  const Text(
                    'Total Fare',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Rs ${totalFare.toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: _gold,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (_tipAmount > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Ride Rs ${rideFare.toStringAsFixed(0)} + Tip Rs ${_tipAmount.toStringAsFixed(0)}',
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFF4FA3), Color(0xFFFF9CCC)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: _green.withValues(alpha: 0.18),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Text(
                'Ini Erode ku Allin1 vanthachu',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.2,
                ),
              ),
            ),
            const SizedBox(height: 14),
            // FIX (Nizam's "Self vs MyAllin1" split): a single "BILL
            // RECEIVED" button couldn't tell whether the hero personally
            // collected the money or the customer paid the company's own
            // UPI directly — both need different wallet/admin handling
            // (see _markPaymentReceived's header comment). Hero picks
            // which actually happened; no proof/reference number asked
            // for, per Nizam's explicit "Fast mode, trust the click".
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _showSelfQrThenMarkPaid,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'PAID AS CASH\n(SELF)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _markPaymentReceived('myallin1'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _purple,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'PAID TO\nMYALLIN1 (UPI)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _reportPaymentIssue,
                icon: const Icon(Icons.report_problem_outlined),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _red,
                  side: BorderSide(color: _red.withValues(alpha: 0.65)),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                label: const Text(
                  'REPORT ISSUE / PAYMENT NOT RECEIVED',
                  style: TextStyle(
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

    final isAccepted = _rideStatus == 'accepted' || _rideStatus == 'arriving';
    final isArrived = _rideStatus == 'arrived';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Navigate Button
          // FIX (Aug 12 2026 — Nizam: wallet page's pink/purple gradient
          // "nallarku so athayue... ride track and navigate pandra page
          // kum vachcha hero app premium look vanthrum"): matches
          // hero_wallet_screen.dart's balance-card gradient (same two
          // colors, same topLeft→bottomRight direction) — the main CTA
          // on this screen now carries the same premium identity instead
          // of a flat _purple fill. ElevatedButton itself can't paint a
          // gradient, so the gradient lives on a wrapping Container and
          // the button underneath goes transparent.
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [_purple, Color(0xFFFF4FA3)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: ElevatedButton.icon(
              onPressed: (isAccepted || isArrived)
                  ? _navigateToPickup
                  : _navigateToDestination,
              icon: const Icon(Icons.navigation, size: 20),
              label: Text(
                (isAccepted || isArrived)
                    ? 'Navigate to Pickup'
                    : 'Navigate to Destination',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          if (isArrived) ...[
            TextField(
              controller: _otpController,
              keyboardType: TextInputType.number,
              maxLength: 4,
              style: const TextStyle(color: _text, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                counterText: '',
                hintText: 'Enter customer OTP',
                hintStyle: const TextStyle(color: _muted),
                filled: true,
                fillColor: _card,
                prefixIcon: const Icon(Icons.pin_outlined, color: _gold),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Start/Complete Trip Button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _verifyingOtp
                  ? null
                  : isAccepted
                      ? _arriveTrip
                      : (isArrived ? _startTrip : _completeTrip),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isAccepted ? _amber : (isArrived ? _green : _darkRed),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              // FIX (UI polish, Aug 11 2026 — Hero button text overflow
              // bug): this button's label changes length across ride
              // states ('ARRIVED' vs 'VERIFY OTP & START', 19 chars at
              // fontSize 18 bold) with no overflow guard, so the longest
              // state could wrap or crowd against the button edges on
              // narrow phones. FittedBox scales the label to fit —
              // shorter states like 'ARRIVED' still render at their
              // natural size since FittedBox only shrinks.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  isAccepted
                      ? (_isCargoRide ? 'PARCEL PICKED' : 'ARRIVED')
                      : (isArrived
                          ? (_verifyingOtp
                              ? 'VERIFYING OTP...'
                              : 'VERIFY OTP & START')
                          : (_isCargoRide ? 'DELIVERED' : 'END RIDE')),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRideDetails() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // FIX (Aug 12 2026 — Nizam: "current location nu kaaturathukku
          // mela navigate to pickup nu oru dummy iruku atha remove
          // pannu"): _buildStatusBadge() was a purely decorative pill
          // (no onTap) that just repeated whatever the real "Navigate to
          // Pickup"/"Navigate to Destination" button below already says
          // and does — confusing since it LOOKS tappable sitting right
          // next to the (actually interactive) call button. Removed;
          // the call button now sits alone, right-aligned.
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                onPressed: _callCustomer,
                icon: const Icon(Icons.phone, color: _green),
                style: IconButton.styleFrom(
                  backgroundColor: _green.withValues(alpha: 0.1),
                  padding: const EdgeInsets.all(8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Customer Info
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: _purple.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.person, color: _purple, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _pickupAddress == '---' ? 'Customer' : _pickupAddress,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      _customerPhone,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Route Info
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Pickup',
                        style: TextStyle(color: _muted, fontSize: 10),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _pickupAddress,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward, color: _muted, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Drop',
                        style: TextStyle(color: _muted, fontSize: 10),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _dropAddress,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_isParcelRide && _recipientName.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            // Recipient Info (parcel only) — who to hand the parcel to
            // at drop-off. Hidden entirely if the field wasn't collected
            // (e.g. an older ride doc from before this feature shipped).
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.inventory_2_outlined,
                    color: _purple,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Deliver To',
                          style: TextStyle(color: _muted, fontSize: 10),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _recipientName,
                          style: const TextStyle(
                            color: _text,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (_recipientPhone.trim().isNotEmpty)
                          Text(
                            _recipientPhone,
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),

          // Fare Display
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Estimated Fare',
                style: TextStyle(color: _muted, fontSize: 12),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: _gold.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _gold.withValues(alpha: 0.5)),
                ),
                child: Text(
                  '₹${_estimatedFare.toStringAsFixed(0)}',
                  style: const TextStyle(
                    color: _gold,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_missingRideDocId) {
      return Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _surface,
          title: const Text('Ride Error', style: TextStyle(color: _text)),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, color: _red, size: 56),
                const SizedBox(height: 16),
                const Text(
                  'Ride reference missing — contact support',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: _text, fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 8),
                const Text(
                  "This ride couldn't be linked to its booking record, "
                  'so a trip OTP cannot be generated safely.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted, fontSize: 13),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(backgroundColor: _purple),
                  child: const Text('Go Back',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Map center based on status
    final mapCenter = _currentPosition != null
        ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
        : LatLng(
            widget.ride.pickupLatitude ?? 11.3410,
            widget.ride.pickupLongitude ?? 77.7171,
          );
    // Build markers
    final markers = <MapMarker>[
      // Captain marker (current location)
      if (_captainLat != null && _captainLng != null)
        MapMarker(
          point: LatLng(_captainLat!, _captainLng!),
          assetPath: _assetForVehicleType(widget.ride.vehicleType),
          bearingDegrees: _captainBearingDegrees,
          size: 45,
        ),
      // Pickup marker
      if (widget.ride.pickupLatitude != null &&
          widget.ride.pickupLongitude != null)
        MapMarker(
          point:
              LatLng(widget.ride.pickupLatitude!, widget.ride.pickupLongitude!),
          icon: Icons.person_pin_circle,
          color: _gold,
        ),
      // Drop marker
      if (_dropLatitude != null && _dropLongitude != null)
        MapMarker(
          point: LatLng(_dropLatitude!, _dropLongitude!),
          icon: Icons.location_on,
          color: _green,
        ),
    ];
    final routes = <MapRoute>[];
    if (_routePoints.isNotEmpty) {
      routes.add(
        MapRoute(
          points: _routePoints,
          color: _green,
        ),
      );
    }

    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        children: [
          // Map
          Allin1MapWidget(
            center: mapCenter,
            zoom: 15,
            markers: markers,
            routes: routes,
            mapController: _mapController,
            onMapReady: _handleRideMapReady,
          ),

          // Top Bar
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Back button
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: _surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _border),
                    ),
                    child: IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back, color: _text),
                    ),
                  ),
                  // Ride ID badge — same wallet-card gradient as the
                  // Navigate button above (Aug 12 2026 premium-look pass).
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [_purple, Color(0xFFFF4FA3)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Ride: ${widget.rideDocId.substring(0, 8)}...',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom Sheet with Ride Details & Actions
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildRideDetails(),
                _buildActionButtons(),
              ],
            ),
          ),

          // Loading indicator
          if (_isLoading)
            const Positioned.fill(
              child: Center(
                child: CircularProgressIndicator(color: _purple),
              ),
            ),
        ],
      ),
    );
  }
}
