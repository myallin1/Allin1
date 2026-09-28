import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

// GUEST MODE (Aug 11 2026): requireRealAuth() guard on the submit action.
import '../../app_navigator.dart' show chittiRouteObserver;
import '../../config/fare_rates.dart';
import '../../config/ride_catalog.dart';
import '../../models/ride_model.dart';
import '../../services/app_minimizer_service.dart';
import '../../services/auth_prompt_service.dart';
// Phone lookups consolidated here (Aug 11 2026) — single source of truth.
import '../../services/auth_service.dart';
import '../../services/chitti_memory_service.dart';
import '../../services/city_service.dart';
import '../../services/localization_service.dart';
import '../../services/location_service.dart';
import '../../services/map_service.dart';
import '../../services/map_simulation_service.dart';
// INSTANT-SEED (Aug 11 2026): remembers the last confirmed pickup.
import '../../services/pickup_memory_service.dart';
import '../../services/recent_places_service.dart';
import '../../services/theme_service.dart';
import '../../services/usage_tracking_service.dart';
import '../../widgets/allin1_map_widget.dart';
import '../../widgets/cached_cloud_image.dart';
import '../../widgets/cached_tile_provider.dart';
import '../../widgets/cancellation_reason_sheet.dart';
import '../../widgets/server_busy_dialog.dart';
import '../../widgets/vehicle_selection_bottom_sheet.dart';
// INSTANT-SEED: the app's existing drag-a-pin picker, reused for the
// manual pickup path instead of adding tap plumbing to the shared map.
import '../location_picker_screen.dart';
import '../payment_screen.dart';
import 'ride_search_screen.dart';
import 'ride_tracking_screen.dart';

// Approximate Erode road paths aligned to major corridors such as
// Brough Road, EVN Road, and Perundurai Road for ambient traffic.
const List<List<LatLng>> _erodeTrafficLoops = <List<LatLng>>[
  <LatLng>[
    LatLng(11.3468, 77.7210),
    LatLng(11.3463, 77.7203),
    LatLng(11.3458, 77.7196),
    LatLng(11.3452, 77.7188),
    LatLng(11.3447, 77.7181),
    LatLng(11.3441, 77.7173),
    LatLng(11.3435, 77.7166),
    LatLng(11.3429, 77.7158),
    LatLng(11.3424, 77.7151),
    LatLng(11.3419, 77.7144),
  ],
  <LatLng>[
    LatLng(11.3479, 77.7228),
    LatLng(11.3472, 77.7221),
    LatLng(11.3466, 77.7214),
    LatLng(11.3459, 77.7206),
    LatLng(11.3452, 77.7199),
    LatLng(11.3445, 77.7192),
    LatLng(11.3438, 77.7186),
    LatLng(11.3431, 77.7180),
    LatLng(11.3423, 77.7175),
    LatLng(11.3416, 77.7169),
  ],
  <LatLng>[
    LatLng(11.3402, 77.7248),
    LatLng(11.3408, 77.7241),
    LatLng(11.3414, 77.7233),
    LatLng(11.3420, 77.7226),
    LatLng(11.3427, 77.7218),
    LatLng(11.3434, 77.7210),
    LatLng(11.3441, 77.7203),
    LatLng(11.3448, 77.7196),
    LatLng(11.3454, 77.7189),
    LatLng(11.3460, 77.7182),
  ],
  <LatLng>[
    LatLng(11.3398, 77.7283),
    LatLng(11.3384, 77.7308),
    LatLng(11.3369, 77.7336),
    LatLng(11.3355, 77.7363),
    LatLng(11.3341, 77.7392),
    LatLng(11.3327, 77.7420),
    LatLng(11.3311, 77.7450),
    LatLng(11.3295, 77.7482),
    LatLng(11.3280, 77.7515),
  ],
  <LatLng>[
    LatLng(11.3410, 77.7171),
    LatLng(11.3374, 77.7108),
    LatLng(11.3338, 77.7043),
    LatLng(11.3302, 77.6975),
    LatLng(11.3268, 77.6910),
    LatLng(11.3233, 77.6846),
    LatLng(11.3196, 77.6782),
    LatLng(11.3160, 77.6718),
  ],
  <LatLng>[
    LatLng(11.3520, 77.7280),
    LatLng(11.3560, 77.7240),
    LatLng(11.3600, 77.7198),
    LatLng(11.3642, 77.7153),
    LatLng(11.3680, 77.7109),
    LatLng(11.3718, 77.7065),
    LatLng(11.3754, 77.7020),
    LatLng(11.3792, 77.6974),
  ],
  <LatLng>[
    LatLng(11.3290, 77.7190),
    LatLng(11.3248, 77.7248),
    LatLng(11.3206, 77.7307),
    LatLng(11.3164, 77.7368),
    LatLng(11.3122, 77.7429),
    LatLng(11.3081, 77.7490),
    LatLng(11.3040, 77.7552),
    LatLng(11.3000, 77.7614),
  ],
];

// NOTE (Aug 17 2026): a SECOND `_erodeTrafficLoops` declaration used to
// sit here — a merge artifact. Two top-level consts with the same name
// is a hard compile error ('already declared in this scope'), and it
// broke the CUSTOMER, ADMIN and SELLER web builds while HERO happened
// to compile because it never pulled this file in.
//
// The duplicate was the coarser of the two (17 points vs 63) and its
// corridors are already covered by the block above, which the comment
// at its head describes as Brough Road / EVN Road / Perundurai Road.
// Removed the duplicate, kept the detailed original — no traffic loop
// is lost, the simulation just keeps the smoother path data.

const List<List<LatLng>> _outskirtsTrafficLoops = <List<LatLng>>[
  <LatLng>[
    LatLng(11.2900, 77.7000),
    LatLng(11.3000, 77.7300),
    LatLng(11.3200, 77.7500),
    LatLng(11.3500, 77.7600),
    LatLng(11.3800, 77.7400),
    LatLng(11.4000, 77.7100),
    LatLng(11.4000, 77.6800),
    LatLng(11.3800, 77.6500),
    LatLng(11.3400, 77.6400),
    LatLng(11.3100, 77.6600),
    LatLng(11.2900, 77.7000),
  ],
];

const List<Map<String, dynamic>> _defaultSearchLocations =
    <Map<String, dynamic>>[
  <String, dynamic>{
    'name': 'Erode Bus Stand',
    'full': 'Central Bus Stand, Erode, Tamil Nadu',
    'lat': 11.3419,
    'lng': 77.7172,
    'provider': 'favorite',
    'type': 'recent',
  },
  <String, dynamic>{
    'name': 'Erode Railway Station',
    'full': 'Erode Junction, Chennimalai Road, Erode',
    'lat': 11.3428,
    'lng': 77.7282,
    'provider': 'favorite',
    'type': 'recent',
  },
  <String, dynamic>{
    'name': 'B.P. Agraharam',
    'full': 'B.P. Agraharam, Erode, Tamil Nadu',
    'lat': 11.3577,
    'lng': 77.7321,
    'provider': 'favorite',
    'type': 'favorite',
  },
  <String, dynamic>{
    'name': 'Periyar Nagar',
    'full': 'Periyar Nagar, Erode, Tamil Nadu',
    'lat': 11.3347,
    'lng': 77.7207,
    'provider': 'favorite',
    'type': 'favorite',
  },
];

class BikeBookingScreen extends StatefulWidget {
  const BikeBookingScreen({
    super.key,
    this.initialCategory,
    this.initialDropLocation,
  });

  // Voice-to-Order (MyAllin1 Super Hero, Pro tier — see
  // voice_booking_intent_service.dart): when the AI parses a spoken
  // command like "Book an auto to Erode Railway Station", it pushes this
  // screen with the recognized category and a resolved destination
  // (already geocoded via MapService().search(...)) pre-filled, so the
  // customer lands one tap away from confirming instead of typing
  // everything again. Both are optional and purely additive — every
  // existing caller that omits them behaves exactly as before.
  final String? initialCategory;
  final Map<String, dynamic>? initialDropLocation;

  @override
  State<BikeBookingScreen> createState() => _BikeBookingScreenState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('initialCategory', initialCategory));
    properties.add(
      DiagnosticsProperty<Map<String, dynamic>?>(
        'initialDropLocation',
        initialDropLocation,
      ),
    );
  }
}

class _BikeBookingScreenState extends State<BikeBookingScreen>
    with WidgetsBindingObserver, RouteAware {
  static const List<String> _restorableCustomerRideStatuses = <String>[
    'searching',
    'assigned',
    'accepted',
    'arriving',
    'started',
    'in_progress',
  ];
  static const Duration _pendingRideRestoreWindow = Duration(seconds: 90);
  static const Duration _activeRideRestoreWindow = Duration(hours: 24);
  // ── Style Tokens ──────────────────────────────────────────────
  static const Color _bg = Color(0xFFFFFBFE);
  static const Color _card = Color(0xFFFFFFFF);
  static const Color _accentOrange = Color(0xFFFF4FA3);
  static const Color _successGreen = Color(0xFFB21FFF);
  static const Color _border = Color(0x33FF4FA3);
  static const Color _textPrimary = Color(0xFF4A1236);
  static const Color _textSecondary = Color(0xFF8A4E72);

  // ── Controllers ───────────────────────────────────────────────
  final MapController _mapController = MapController();
  final MapController _searchMapController = MapController();
  final TextEditingController _pickupController = TextEditingController();
  final TextEditingController _dropController = TextEditingController();
  bool _mainMapReady = false;
  bool _searchMapReady = false;
  LatLng? _pendingMainMapCenter;
  double? _pendingMainMapZoom;
  LatLng? _pendingSearchMapCenter;
  double? _pendingSearchMapZoom;

  // ── Location State ────────────────────────────────────────────
  LatLng? _myPositionLatLng;
  final ValueNotifier<List<MapMarker>> _nearbyCaptainMarkersNotifier =
      ValueNotifier<List<MapMarker>>([]);
  final ValueNotifier<List<MapMarker>> _dummyHeroMarkersNotifier =
      ValueNotifier<List<MapMarker>>([]);
  List<Map<String, dynamic>> _onlineHeroSnapshots = [];
  StreamSubscription<DatabaseEvent>? _nearbyCaptainsSub;
  final LocationService _locationService = LocationService();
  final MapService _mapService = MapService();
  List<LatLng> _routePoints = [];
  double? _routeDistanceKm;
  int? _routeEtaMinutes;
  int _routeRequestId = 0;
  final Map<int, List<LatLng>> _dummyRouteCache = <int, List<LatLng>>{};
  final Set<int> _dummyRouteRequests = <int>{};

  // ── Search State ──────────────────────────────────────────────
  Map<String, dynamic>? _pickupLocation;
  Map<String, dynamic>? _dropLocation;
  bool _isSearchOverlayOpen = false;
  bool _isFocusingDrop = true;
  bool _isSearching = false;
  bool _isResolvingPinAddress = false;
  List<Map<String, dynamic>> _searchSuggestions = [];
  List<Map<String, dynamic>> _recentPlaces = <Map<String, dynamic>>[];
  String _activeSearchQuery = '';
  Timer? _debounceTimer;
  Timer? _searchMapIdleTimer;
  LatLng? _searchMapCenter;
  Map<String, dynamic>? _pinDropLocation;
  int _searchRequestId = 0;
  int _reverseLookupId = 0;
  bool _isRestoringActiveRide = false;
  RideModel? _pendingActiveRide;
  String? _pendingActiveRideDocId;
  String? _pendingActiveRideStatus;
  String? _pendingActiveRidePaymentStatus;
  double? _pendingActiveRideAmount;
  // Guards _continueActiveRide() against a fast double-tap firing the
  // method twice concurrently (each independently pushing its own
  // PaymentScreen/RideSearchScreen/RideTrackingScreen route) before the
  // first call's rideRef.get() has even returned.
  bool _isContinuingRide = false;

  // ── Fare State ────────────────────────────────────────────────
  Map<String, dynamic>? _fares;
  double? _estimatedFare;
  String _selectedCategory = 'bike';
  bool _isInitializingLocation = true;
  bool _locationPermissionRequired = false;
  String _startupStatus = 'Loading map and checking GPS...';

  // ── Lifecycle ─────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // NEW (Aug 25 2026 — Super Chitti Phase 1, Step 1: Passive Screen
    // Awareness). Chitti reads this via ChittiMemoryService's system
    // prompt injection so a vague command like "book it for me" while
    // sitting here resolves to a ride, not food or groceries.
    ChittiMemoryService.instance
        .setCurrentScreen('Bike Taxi booking (Taxi Dashboard)');
    _mapService.initialize();
    // (didChangeDependencies below subscribes to chittiRouteObserver for
    // the didPopNext() re-registration — see its doc comment.)
    // Fare numbers are hardcoded (lib/config/fare_rates.dart) per
    // Nizam's MVP decision — no Firestore read needed here anymore.
    // _fares is populated directly from that single source of truth
    // instead of _loadFareConfig()'s old CategoryGatewayService
    // .loadRideFares() Firestore/cache round-trip, which would have
    // spent a DB read on a value nothing actually uses for fare math
    // anymore (RideModel.calculateFare() ignores its `fares` param).
    _fares = RideModel.defaultFares;
    MapSimulationService.instance.addListener(_onSimulationChanged);
    _listenToNearbyCaptains();
    // INSTANT-SEED (Aug 11 2026): was _initLocationTracking(), which
    // could keep the customer on a spinner for ~82s before the map
    // became usable. Seeding never blocks; GPS refines in the
    // background. See the block comment above _seedPickupInstantly().
    unawaited(_seedPickupInstantly());
    unawaited(_restoreActiveRideIfNeeded());
    unawaited(_loadRecentPlaces());

    // Voice-to-Order pre-fill (see BikeBookingScreen's doc comment above).
    // Applied directly in initState, before the first frame — these are
    // plain field/text-controller writes, not map-dependent, so no need
    // to wait for _mainMapReady/_searchMapReady.
    final initialCategory = widget.initialCategory;
    if (initialCategory != null &&
        RideModel.defaultFares.containsKey(initialCategory)) {
      _selectedCategory = initialCategory;
    }
    final initialDrop = widget.initialDropLocation;
    if (initialDrop != null &&
        initialDrop['lat'] is num &&
        initialDrop['lng'] is num) {
      _dropLocation = initialDrop;
      _dropController.text = initialDrop['name'] as String? ??
          initialDrop['full'] as String? ??
          '';
    }
    Timer(const Duration(seconds: 1), () {
      if (!mounted) return;
      _ensureDummyTrafficInitialized();
      unawaited(_hydrateDummyTrafficRoutes());
      _refreshHeroMarkers();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic>) {
      chittiRouteObserver.subscribe(this, route);
    }
  }

  // FIX (Aug 25 2026 — "Screen Forgetting Sickness"): re-registers the
  // label when the user navigates BACK to this screen after pushing
  // something on top of it (e.g. RideTrackingScreen) — see
  // chitti_screen_tag.dart's header for the full explanation.
  @override
  void didPopNext() {
    ChittiMemoryService.instance
        .setCurrentScreen('Bike Taxi booking (Taxi Dashboard)');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      debugPrint('[BikeBookingScreen] App resumed - refreshing map surface');
      if (!mounted) {
        return;
      }
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        _moveMainMap(_myPositionLatLng ?? kErodeCenter, 15.5);
        if (_searchMapCenter != null) {
          _moveSearchMap(_searchMapCenter!, 16);
        }
      });
      unawaited(_restoreActiveRideIfNeeded());
    }
  }

  // FIX (back-button depth audit, per Nizam's request): this used to
  // silently do NOTHING when canPop() was false — and canPop() IS false
  // right after a ride completes, because payment_screen.dart and
  // ride_tracking_screen.dart both intentionally reset the whole stack
  // with pushAndRemoveUntil(BikeBookingScreen, (route) => false) once a
  // ride is done (so back can't return into a finished ride — that part
  // is correct). But that leaves THIS screen as the sole root route, so
  // canPop() is false, the old `if (navigator.canPop())` guard silently
  // skipped everything, and the very next back-press here — one of the
  // most common moments in the whole app, right after finishing a ride —
  // did nothing at all.
  //
  // UPDATED (Aug 18 2026 — Turbo App navigation audit, cross-verified
  // with Gemini): the fix above pre-dated the later "System Back Button
  // Overhaul" CTO mandate, which replaced every dashboard root's
  // confirm-exit-then-SystemNavigator.pop() (a real Activity finish —
  // the app actually closing) with AppMinimizer's minimize-to-background
  // behaviour. This screen and ride_tracking_screen.dart's identical
  // _returnToRootSafely() were the two places that mandate never
  // reached, so the single most-used flow in the whole app (taxi
  // booking, right after finishing a ride) was still hard-closing
  // instead of minimizing. Now matches the other 4 app roots exactly.
  Future<void> _returnToRootSafely() async {
    if (!mounted) {
      return;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    if (kIsWeb) {
      // A browser tab cannot minimize itself to the OS home screen — no
      // such API exists. Show the "use your device's Home button" hint
      // once per session, then silently swallow further back-presses.
      if (AppMinimizer.consumeWebHintOnce()) {
        if (!mounted) return;
        final t = context.read<LocalizationService>().t;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(t('press_home_to_minimize')),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    unawaited(AppMinimizer.moveToBackground());
  }

  /// T2: Normalize bottom-sheet vehicle key → hero profile category key.
  /// This is the single source of truth for the pipeline:
  ///   Customer books 'cab' → rides/{id}.category = 'car'
  ///   Hero registered as 'car' → stream filter matches 'car'
  String _normalizeCategoryKey(String vehicleType) =>
      rideHeroCategory(vehicleType);

  DateTime? _rideTimestamp(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value is Timestamp) {
        return value.toDate();
      }
    }
    return null;
  }

  bool _isRestorableCustomerRide(
    Map<String, dynamic> data,
    String customerUid,
  ) {
    final customerId = (data['customerId'] as String?)?.trim();
    if (customerId != customerUid) {
      return false;
    }
    final status = (data['status'] as String? ?? '').trim();
    if (!_restorableCustomerRideStatuses.contains(status)) {
      return false;
    }
    final activityAt = _rideTimestamp(
      data,
      const <String>['acceptedAt', 'assignedAt', 'startedAt', 'createdAt'],
    );
    if (activityAt == null) {
      return false;
    }
    final cutoff = (status == 'searching')
        ? DateTime.now().subtract(_pendingRideRestoreWindow)
        : DateTime.now().subtract(_activeRideRestoreWindow);
    return activityAt.isAfter(cutoff);
  }

  bool _isExpiredSearchingRide(Map<String, dynamic> data) {
    final status = (data['status'] as String? ?? '').trim();
    final createdAt = data['createdAt'];
    return status == 'searching' &&
        createdAt is Timestamp &&
        DateTime.now().difference(createdAt.toDate()).inSeconds > 90;
  }

  RideModel _rideFromDocument(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    return RideModel(
      id: doc.id,
      rideId: doc.id,
      customerId: data['customerId'] as String? ?? data['userId'] as String?,
      heroId: data['heroId'] as String?,
      pickupAddress:
          data['pickupAddress'] as String? ?? data['pickupLocation'] as String?,
      dropAddress:
          data['dropAddress'] as String? ?? data['dropLocation'] as String?,
      pickupLatitude: (data['pickupLatitude'] as num?)?.toDouble(),
      pickupLongitude: (data['pickupLongitude'] as num?)?.toDouble(),
      dropLatitude: (data['dropLatitude'] as num?)?.toDouble(),
      dropLongitude: (data['dropLongitude'] as num?)?.toDouble(),
      fare: (data['fare'] as num?)?.toDouble(),
      estimatedFare: (data['estimatedFare'] as num?)?.toDouble() ??
          (data['fare'] as num?)?.toDouble(),
      distanceKm: (data['distanceKm'] as num?)?.toDouble() ??
          (data['distance_km'] as num?)?.toDouble(),
      etaMinutes: (data['etaMinutes'] as num?)?.toInt(),
      status: data['status'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      acceptedAt: (data['acceptedAt'] as Timestamp?)?.toDate(),
      completedAt: (data['completedAt'] as Timestamp?)?.toDate(),
      heroName: data['heroName'] as String? ?? data['captainName'] as String?,
      heroPhone:
          data['heroPhone'] as String? ?? data['captainPhone'] as String?,
      heroVehicleNumber: data['heroVehicleNumber'] as String? ??
          data['captainBike'] as String?,
      heroRating: (data['heroRating'] as num?)?.toDouble() ??
          (data['captainRating'] as num?)?.toDouble(),
      heroLat: (data['heroLat'] as num?)?.toDouble() ??
          (data['captainLat'] as num?)?.toDouble(),
      heroLng: (data['heroLng'] as num?)?.toDouble() ??
          (data['captainLng'] as num?)?.toDouble(),
    );
  }

  Future<void> _restoreActiveRideIfNeeded({bool force = false}) async {
    if ((_isRestoringActiveRide && !force) || !mounted) {
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return;
    }

    _isRestoringActiveRide = true;
    try {
      final query = FirebaseFirestore.instance
          .collection('rides')
          .where('customerId', isEqualTo: user.uid)
          .where('status', whereIn: _restorableCustomerRideStatuses);

      QuerySnapshot<Map<String, dynamic>> snap;
      try {
        // ── Cache-first read: Populate UI instantly from local disk ──
        snap = await query.get(const GetOptions(source: Source.cache));
        if (snap.docs.isEmpty) {
          snap = await query.get(const GetOptions(source: Source.server));
        }
      } catch (_) {
        // Fallback to server if cache is unavailable or fails
        snap = await query.get(const GetOptions(source: Source.server));
      }

      if (!mounted) {
        return;
      }

      final expiredSearchDocs = snap.docs.where((doc) {
        final data = doc.data();
        return (data['customerId'] as String?)?.trim() == user.uid &&
            _isExpiredSearchingRide(data);
      }).toList();

      for (final doc in expiredSearchDocs) {
        unawaited(
          doc.reference.update({
            'status': 'cancelled',
            'cancelledBy': 'system',
            'cancelledAt': FieldValue.serverTimestamp(),
          }),
        );
      }
      if (!mounted) {
        return;
      }

      final docs = snap.docs.where((doc) {
        return _isRestorableCustomerRide(doc.data(), user.uid);
      }).toList()
        ..sort((a, b) {
          final aTime = _rideTimestamp(
                a.data(),
                const <String>[
                  'acceptedAt',
                  'assignedAt',
                  'startedAt',
                  'createdAt',
                ],
              ) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final bTime = _rideTimestamp(
                b.data(),
                const <String>[
                  'acceptedAt',
                  'assignedAt',
                  'startedAt',
                  'createdAt',
                ],
              ) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          return bTime.compareTo(aTime);
        });

      if (docs.isEmpty) {
        if (mounted &&
            (_pendingActiveRide != null || _pendingActiveRideDocId != null)) {
          setState(() {
            _pendingActiveRide = null;
            _pendingActiveRideDocId = null;
            _pendingActiveRideStatus = null;
            _pendingActiveRidePaymentStatus = null;
            _pendingActiveRideAmount = null;
          });
        }
        return;
      }

      final doc = docs.first;
      final docData = doc.data();
      final ride = _rideFromDocument(doc);
      final status = (docData['status'] as String? ?? 'searching').trim();
      final paymentStatus = (docData['paymentStatus'] as String?)?.trim();
      final amount = (docData['finalFare'] as num?)?.toDouble() ??
          (docData['actualFare'] as num?)?.toDouble() ??
          (docData['amountPaid'] as num?)?.toDouble() ??
          (docData['lockedFare'] as num?)?.toDouble() ??
          (docData['estimatedFare'] as num?)?.toDouble() ??
          (docData['fare'] as num?)?.toDouble();
      if (!mounted) {
        return;
      }
      setState(() {
        _pendingActiveRide = ride;
        _pendingActiveRideDocId = doc.id;
        _pendingActiveRideStatus = status;
        _pendingActiveRidePaymentStatus = paymentStatus;
        _pendingActiveRideAmount = amount;
      });
    } catch (e) {
      debugPrint('[BikeBookingScreen] Active ride restore failed: $e');
    } finally {
      _isRestoringActiveRide = false;
    }
  }

  Future<void> _continueActiveRide() async {
    if (_isContinuingRide) {
      return;
    }
    final ride = _pendingActiveRide;
    final rideDocId = _pendingActiveRideDocId;
    var status = (_pendingActiveRideStatus ?? '').trim();
    var paymentStatus = (_pendingActiveRidePaymentStatus ?? '').trim();
    var amount = _pendingActiveRideAmount;
    if (ride == null || rideDocId == null || !mounted) {
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return;
    }

    setState(() => _isContinuingRide = true);
    try {
      try {
        final rideSnap = await FirebaseFirestore.instance
            .collection('rides')
            .doc(rideDocId)
            .get();
        if (!mounted) {
          return;
        }
        final data = rideSnap.data();
        if (!rideSnap.exists ||
            data == null ||
            (data['customerId'] as String?)?.trim() != user.uid) {
          setState(() {
            _pendingActiveRide = null;
            _pendingActiveRideDocId = null;
            _pendingActiveRideStatus = null;
            _pendingActiveRidePaymentStatus = null;
            _pendingActiveRideAmount = null;
          });
          return;
        }
        status = (data['status'] as String? ?? '').trim();
        paymentStatus = (data['paymentStatus'] as String? ?? '').trim();
        final createdAt = data['createdAt'];
        if (status == 'searching' &&
            createdAt is Timestamp &&
            DateTime.now().difference(createdAt.toDate()).inSeconds > 90) {
          await rideSnap.reference.update({
            'status': 'cancelled',
            'cancelledBy': 'system',
            'cancelledAt': FieldValue.serverTimestamp(),
          });
          if (!mounted) {
            return;
          }
          setState(() {
            _pendingActiveRide = null;
            _pendingActiveRideDocId = null;
            _pendingActiveRideStatus = null;
            _pendingActiveRidePaymentStatus = null;
            _pendingActiveRideAmount = null;
          });
          return;
        }
        amount = (data['finalFare'] as num?)?.toDouble() ??
            (data['actualFare'] as num?)?.toDouble() ??
            (data['amountPaid'] as num?)?.toDouble() ??
            (data['lockedFare'] as num?)?.toDouble() ??
            (data['estimatedFare'] as num?)?.toDouble() ??
            (data['fare'] as num?)?.toDouble() ??
            amount;
        if (status == 'completed' ||
            status == 'rated' ||
            status.startsWith('cancelled')) {
          setState(() {
            _pendingActiveRide = null;
            _pendingActiveRideDocId = null;
            _pendingActiveRideStatus = null;
            _pendingActiveRidePaymentStatus = null;
            _pendingActiveRideAmount = null;
          });
          return;
        }
      } catch (e) {
        debugPrint('[BikeBookingScreen] Active ride refresh failed: $e');
      }

      if (_shouldResumePaymentFlow(status, paymentStatus)) {
        // Resolve the fare with full visibility into which source actually
        // provided it — the old chain silently fell through to 0.0 when
        // amount/estimatedFare/fare were all null, which UPI apps reject
        // as an invalid amount (matches the "UPI opens but payment can't
        // complete" report). Scoped to this resume-after-restart path only
        // — the normal post-ride-completion path in ride_tracking_screen.dart
        // is untouched.
        double resolvedAmount;
        String amountSource;
        if (amount != null) {
          resolvedAmount = amount;
          amountSource = 'amount (pending-ride cache)';
        } else if (ride.estimatedFare != null) {
          resolvedAmount = ride.estimatedFare!.toDouble();
          amountSource = 'ride.estimatedFare';
        } else if (ride.fare != null) {
          resolvedAmount = ride.fare!.toDouble();
          amountSource = 'ride.fare';
        } else {
          resolvedAmount = 0.0;
          amountSource = '0.0 fallback (amount/estimatedFare/fare all null)';
        }
        debugPrint(
          '[BikeBookingScreen] Resume-payment fare resolved via $amountSource '
          '= $resolvedAmount (rideDocId=$rideDocId)',
        );

        if (resolvedAmount <= 0) {
          debugPrint(
            '[BikeBookingScreen] ⚠️ Resume-payment amount is <= 0 — blocking '
            'navigation to PaymentScreen to avoid sending an invalid UPI '
            'request (rideDocId=$rideDocId).',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Unable to determine ride fare — please contact support',
                ),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }

        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PaymentScreen(
              amount: resolvedAmount,
              note: 'Bike Taxi Ride',
              rideDocId: rideDocId,
            ),
          ),
        );
        if (mounted) {
          await _restoreActiveRideIfNeeded(force: true);
        }
        return;
      }

      if (status == 'searching') {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => RideSearchScreen(
              ride: ride,
              existingRideDocId: rideDocId,
            ),
          ),
        );
        return;
      }

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RideTrackingScreen(
            ride: ride,
            rideDocId: rideDocId,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isContinuingRide = false);
      }
    }
  }

  // FIX (Cancellation Reason Analytics, Aug 11 2026): cancel no longer
  // fires immediately from the button tap — the reason sheet IS the
  // confirmation now. Backing out of the sheet without picking a
  // reason means no cancellation happens at all.
  Future<void> _cancelPendingActiveRide() async {
    final rideDocId = _pendingActiveRideDocId;
    if (rideDocId == null) {
      return;
    }
    final reason = await showCancellationReasonSheet(context);
    if (reason == null || !mounted) return;
    // ── Optimistic UI: dismiss ride banner immediately before network write ──
    // The update propagates via the ride stream; on failure the user is notified.
    if (mounted) {
      setState(() {
        _pendingActiveRide = null;
        _pendingActiveRideDocId = null;
        _pendingActiveRideStatus = null;
        _pendingActiveRidePaymentStatus = null;
        _pendingActiveRideAmount = null;
      });
    }
    try {
      await FirebaseFirestore.instance
          .collection('rides')
          .doc(rideDocId)
          .update({
        'status': 'cancelled',
        'cancelledBy': 'customer',
        'cancelledAt': FieldValue.serverTimestamp(),
        'cancellationReason': reason,
      });
      if (mounted) _showError('Ride cancelled successfully');
    } catch (e) {
      debugPrint('[BikeBookingScreen] Failed to cancel active ride: $e');
      if (mounted) {
        _showError('Unable to cancel ride right now');
        // Re-hydrate banner since cancel failed
        unawaited(_restoreActiveRideIfNeeded(force: true));
      }
    }
  }

  String _activeRideLabel(String status) {
    switch (status) {
      case 'searching':
        return 'Finding your Hero';
      case 'assigned':
        return 'Hero assigned';
      case 'accepted':
      case 'arriving':
        return 'Hero is arriving';
      case 'started':
      case 'in_progress':
        return 'Ride in progress';
      case 'completed':
        return 'Bill generated';
      case 'paid':
        return 'Payment confirmed';
      default:
        return 'Ongoing ride';
    }
  }

  bool _shouldResumePaymentFlow(String status, String paymentStatus) {
    return paymentStatus == 'pending_collection' ||
        paymentStatus == 'awaiting_confirmation' ||
        paymentStatus == 'completed';
  }

  String _continueActionLabel(String status, String paymentStatus) {
    return _shouldResumePaymentFlow(status, paymentStatus)
        ? 'Continue Payment'
        : 'Continue Ride';
  }

  bool _canCancelPendingRide(String status, String paymentStatus) {
    return !_shouldResumePaymentFlow(status, paymentStatus);
  }

  void _moveMainMap(LatLng center, double zoom) {
    _pendingMainMapCenter = center;
    _pendingMainMapZoom = zoom;
    if (!_mainMapReady) {
      debugPrint('[BikeBookingScreen] Main map move queued until ready');
      return;
    }
    try {
      _mapController.move(center, zoom);
      _pendingMainMapCenter = null;
      _pendingMainMapZoom = null;
    } catch (e) {
      debugPrint('[BikeBookingScreen] Main map move failed: $e');
    }
  }

  void _moveSearchMap(LatLng center, double zoom) {
    _pendingSearchMapCenter = center;
    _pendingSearchMapZoom = zoom;
    if (!_searchMapReady) {
      debugPrint('[BikeBookingScreen] Search map move queued until ready');
      return;
    }
    try {
      _searchMapController.move(center, zoom);
      _pendingSearchMapCenter = null;
      _pendingSearchMapZoom = null;
    } catch (e) {
      debugPrint('[BikeBookingScreen] Search map move failed: $e');
    }
  }

  void _flushMainMapMove() {
    _mainMapReady = true;
    final center = _pendingMainMapCenter ?? _mapCenter ?? kErodeCenter;
    final zoom = _pendingMainMapZoom ?? 15.5;
    _moveMainMap(center, zoom);
  }

  void _flushSearchMapMove() {
    _searchMapReady = true;
    final center = _pendingSearchMapCenter ?? _searchMapCenter;
    final zoom = _pendingSearchMapZoom ?? 16;
    if (center != null) {
      _moveSearchMap(center, zoom);
    }
  }

  void _onSimulationChanged() {
    if (!mounted) return;
    _dummyHeroMarkersNotifier.value =
        MapSimulationService.instance.simulatedMarkers;
  }

  @override
  void dispose() {
    if (_slowGpsSnackOpen) _slowGpsSnack?.close();
    // Only clear if nothing else already overwrote it (e.g. a screen
    // pushed on top of this one, which tags itself on its own
    // initState) — best-effort, matches ChittiScreenTag's own note.
    chittiRouteObserver.unsubscribe(this);
    if (ChittiMemoryService.instance.currentScreen ==
        'Bike Taxi booking (Taxi Dashboard)') {
      ChittiMemoryService.instance.setCurrentScreen(null);
    }
    MapSimulationService.instance.removeListener(_onSimulationChanged);
    WidgetsBinding.instance.removeObserver(this);
    _nearbyCaptainsSub?.cancel();
    _nearbyCaptainsAuthWaitSub?.cancel();
    _debounceTimer?.cancel();
    _searchMapIdleTimer?.cancel();
    _pickupController.dispose();
    _dropController.dispose();
    _mapController.dispose();
    _searchMapController.dispose();
    super.dispose();
  }

  // ── Fare Config ───────────────────────────────────────────────
  // Formerly _loadFareConfig() fetched CategoryGatewayService
  // .loadRideFares() (Firestore-backed, settings/ride_fares) on every
  // screen load. Removed: fares are hardcoded in
  // lib/config/fare_rates.dart per Nizam's MVP decision, so _fares is
  // now just set synchronously from RideModel.defaultFares in
  // initState() — no network/cache round-trip, no wasted Firestore
  // read.

  /// Resolves the pre-ride fare estimate for the currently-selected
  /// vehicle type at [distanceKm].
  ///
  /// Bike uses FareRates (hardcoded day/night rates) resolved against
  /// the CURRENT time — booking-time rate is correct for a display
  /// estimate; the hero's final bill independently re-resolves the
  /// rate at completion time in hero_ride_screen.dart, since a ride can
  /// cross the day/night boundary. Every other vehicle type is
  /// unchanged — still RideModel.calculateFare() against the
  /// Firestore-backed _fares map.
  double _estimateFareFor(double distanceKm) {
    if (_selectedVehicleTypeKey == 'bike') {
      final perKm = FareRates.resolveBikePerKm(DateTime.now());
      return FareRates.calculateBikeFare(
        distanceKm: distanceKm,
        perKm: perKm,
      );
    }
    return RideModel.calculateFare(
      distanceKm,
      _selectedVehicleTypeKey,
      fares: _fares,
    );
  }

  // ── Nearby Captains ───────────────────────────────────────────
  StreamSubscription<User?>? _nearbyCaptainsAuthWaitSub;

  // REGRESSION FIX (per Nizam's console screenshot: uncaught
  // [firebase_database/permission-denied] on /online_heroes, "EXCEPTION
  // CAUGHT BY FLUTTER FRAMEWORK"): this used to attach the RTDB listener
  // unconditionally from initState(), with no auth check and no onError.
  // Our own instant-launch work renders this screen before waiting on any
  // auth stream, so on a fresh web load this listener frequently attached
  // BEFORE Firebase Auth finished restoring the signed-in session --
  // database.rules.json requires `auth != null` to read online_heroes, so
  // the very first onValue event with no user yet threw
  // permission-denied straight into the Flutter framework (a bare
  // `.listen()` has no onError, so nothing in this file ever caught it).
  //
  // Fixed two ways, deliberately not by loosening the RTDB rule (that
  // would expose every hero's live GPS position to unauthenticated
  // clients): if there's no signed-in user yet, wait for the first
  // authStateChanges() event and only attach once a real user exists;
  // and regardless, the listener itself now has an onError handler so a
  // future transient permission hiccup degrades silently instead of
  // crashing.
  void _listenToNearbyCaptains() {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      _nearbyCaptainsAuthWaitSub =
          FirebaseAuth.instance.authStateChanges().listen((user) {
        _nearbyCaptainsAuthWaitSub?.cancel();
        _nearbyCaptainsAuthWaitSub = null;
        if (mounted && user != null) {
          _attachNearbyCaptainsListener();
        }
      });
      return;
    }
    _attachNearbyCaptainsListener();
  }

  void _attachNearbyCaptainsListener() {
    _nearbyCaptainsSub =
        FirebaseDatabase.instance.ref('online_heroes').onValue.listen(
      (event) {
        final raw = event.snapshot.value as Map<dynamic, dynamic>?;
        final heroes = <Map<String, dynamic>>[];
        if (raw != null) {
          raw.forEach((key, value) {
            if (value is Map) {
              heroes.add(
                <String, dynamic>{
                  'id': '$key',
                  'lat': (value['lat'] as num?)?.toDouble() ??
                      (value['latitude'] as num?)?.toDouble(),
                  'lng': (value['lng'] as num?)?.toDouble() ??
                      (value['longitude'] as num?)?.toDouble(),
                  'vehicleType': (value['vehicleType'] as String?)?.trim(),
                  'name': (value['captainName'] as String?)?.trim() ??
                      (value['name'] as String?)?.trim() ??
                      'Hero',
                  'isAvailable': value['isAvailable'] as bool?,
                },
              );
            }
          });
        }
        _onlineHeroSnapshots = heroes;
        _refreshHeroMarkers();
      },
      onError: (Object error, StackTrace stack) {
        debugPrint(
          '[BikeBookingScreen] online_heroes listener error (non-fatal): $error',
        );
      },
    );
  }

  // ================================================================
  // INSTANT-SEED LOCATION (Aug 11 2026) — read this before editing
  // ================================================================
  // THE BUG THIS REPLACES: booking could not open until GPS answered.
  // The old path was getCurrentLocation() [15s high accuracy -> 25s
  // medium web retry] -> 2s pause -> getCurrentLocation() AGAIN [15s ->
  // 25s]. Roughly 82 seconds before the customer was even OFFERED the
  // manual pin — and on a Windows laptop with no GPS chip, that was the
  // normal path, not the worst case. Customers on desktop browsers and
  // iPhone PWAs simply could not book.
  //
  // THE NEW CONTRACT: the map NEVER waits for GPS.
  //   1. Seed instantly from what we already know:
  //        last confirmed pickup (Hive) -> device last-known -> Erode.
  //      The customer sees a usable map and can book immediately.
  //   2. Refine GPS in the BACKGROUND, capped at 8s, unawaited.
  //      If it lands and the customer hasn't already chosen a point,
  //      snap to it. If it never lands, nothing happens — nothing was
  //      waiting on it, so there is no error state to show.
  //   3. Manual pin is always reachable, and now actually works
  //      (see _openManualPickupPicker).
  //
  // The result is that time-to-hero-ping no longer depends on GPS on
  // ANY platform: iPhone PWA, Android PWA, native app and desktop
  // browser all behave identically.
  //
  // INVARIANT: never reintroduce an `await` on a location call in the
  // startup path. Background refinement only.
  // ================================================================

  /// True once the customer has chosen a pickup themselves — via search,
  /// or the manual map picker. Background GPS must NEVER overwrite a
  /// deliberate choice with a "corrected" one; that is how a customer
  /// ends up dispatched from the wrong street after carefully pinning
  /// the right one.
  bool _pickupChosenByCustomer = false;

  /// Seeds the map immediately from local knowledge, then kicks GPS off
  /// in the background. Returns as soon as the seed is on screen.
  Future<void> _seedPickupInstantly() async {
    // 1. Anything already in memory wins — the dashboard warms
    //    LocationService on app open, so this is often already here.
    final cachedPos = _locationService.currentPosition;
    if (cachedPos != null) {
      _applySeed(
        LatLng(cachedPos.latitude, cachedPos.longitude),
        status: 'Live location ready',
      );
      unawaited(_refineLocationInBackground());
      return;
    }

    // 2. Where they were picked up last time. Zero network, zero
    //    permission, works on every platform including a browser that
    //    has permanently denied location.
    final remembered = await PickupMemoryService.instance.load();
    if (remembered != null && mounted) {
      _applySeed(
        remembered.latLng,
        status: 'Starting from your last pickup — drag the map to change it',
      );
      unawaited(_refineLocationInBackground());
      return;
    }

    // 3. The OS's last-known fix. Cheap and instant when present.
    final lastKnown = await _locationService.getLastKnownLocation();
    if (lastKnown != null && mounted) {
      _applySeed(
        LatLng(lastKnown.latitude, lastKnown.longitude),
        status: 'Locating you…',
      );
      unawaited(_refineLocationInBackground());
      return;
    }

    // 4. City centre. A first-time customer on a desktop browser lands
    //    here — and critically still gets a working, bookable map
    //    rather than a spinner.
    _applySeed(
      kErodeCenter,
      status: 'Set your pickup on the map, or wait for GPS',
    );
    unawaited(_refineLocationInBackground());
  }

  void _applySeed(LatLng point, {required String status}) {
    if (!mounted) return;
    setState(() {
      // The overlay is never a gate again — the map underneath is
      // usable from the first frame.
      _isInitializingLocation = false;
      _locationPermissionRequired = false;
      _startupStatus = status;
    });
    _updateUserLocation(point, animateMap: true);
  }

  /// True once the "GPS is slow, drag the map" hint has been shown this
  /// screen visit. Shown at most once — a customer who already knows to
  /// drag the map does not need to be told again every few seconds.
  bool _shownSlowGpsHint = false;
  // The hint lives on the app-wide ScaffoldMessenger, so it outlives this
  // screen unless dispose() closes it — otherwise it kept showing on the
  // dashboard with a "Set now" button wired to this disposed State.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _slowGpsSnack;
  bool _slowGpsSnackOpen = false;

  /// One short GPS attempt, unawaited, whose failure is a non-event for
  /// BOOKING (the map is already seeded and usable) but IS worth a
  /// gentle, non-blocking nudge — the customer's seed may only be the
  /// city centre or an old remembered point, and dragging the map
  /// themselves is faster than waiting on GPS that has already proven
  /// slow on this device.
  Future<void> _refineLocationInBackground() async {
    final pos = await _locationService.getFastLocation();
    if (pos == null || !mounted) {
      debugPrint(
        '[bike_booking] background GPS refine did not land '
        '(${_locationService.lastLocationError ?? "no fix"}) — '
        'seeded pickup stands, booking is unaffected.',
      );
      _maybeShowSlowGpsHint();
      return;
    }
    if (_pickupChosenByCustomer) {
      // They already picked a point. Their choice wins, always.
      debugPrint('[bike_booking] GPS landed but customer already chose a '
          'pickup — not overriding.');
      return;
    }
    _updateUserLocation(LatLng(pos.latitude, pos.longitude), animateMap: true);
    if (mounted) {
      setState(() => _startupStatus = 'Live location ready');
    }
  }

  /// Non-blocking floating snackbar — never a dialog, never something
  /// that sits in front of the map. Skipped entirely once the customer
  /// has already made a deliberate pickup choice, since the hint would
  /// then be stale advice about a problem they've already solved.
  ///
  /// FIX (Aug 11 2026): the plain wording "drag the map to set your
  /// pickup" would have repeated the exact bug this whole feature was
  /// built to fix — the MAIN map on this screen has no drag-to-pin
  /// behaviour at all (Allin1MapWidget exposes no onCenterChanged here).
  /// The real drag-a-pin map only exists INSIDE the search overlay
  /// (_openSearch, the FlutterMap with onPositionChanged around line
  /// 3315) — reachable by tapping the pickup field. A passive hint
  /// pointing at the wrong surface would leave the customer dragging a
  /// map that ignores them, same failure, different gesture. So this is
  /// actionable: the button opens that real overlay directly instead of
  /// describing a gesture that only works after another tap.
  void _maybeShowSlowGpsHint() {
    if (!mounted || _shownSlowGpsHint || _pickupChosenByCustomer) return;
    _shownSlowGpsHint = true;
    _slowGpsSnackOpen = true;
    _slowGpsSnack = ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('GPS signal slow. Set your pickup manually?'),
        backgroundColor: _accentOrange,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        // Flutter defaults persist=true when an action is set, which
        // silently ignores `duration` and pins the hint on screen.
        persist: false,
        action: SnackBarAction(
          label: 'Set now',
          textColor: Colors.white,
          onPressed: () {
            if (mounted) _openManualPickupPicker();
          },
        ),
      ),
    );
    _slowGpsSnack!.closed.whenComplete(() => _slowGpsSnackOpen = false);
  }

  /// The manual pin path, and the fix for a promise the UI could not
  /// keep: the old overlay said "Tap anywhere on the map to set your
  /// pickup", but Allin1MapWidget exposes no map-tap callback at all
  /// (only onMarkerTap / onCenterChanged), so tapping the map did
  /// nothing whatsoever. Rather than add tap plumbing to the shared map
  /// widget — which every other screen also uses — this reuses
  /// LocationPickerScreen, the app's existing, proven drag-a-centre-pin
  /// picker with reverse geocoding, already used by
  /// custom_food_order_screen and hero_booking_screen.
  Future<void> _openManualPickupPicker() async {
    final picked = await Navigator.push<PickedLocation>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(
          initialCenter: _myPositionLatLng,
          title: 'Set your pickup',
        ),
      ),
    );
    if (picked == null || !mounted) return;

    final point = LatLng(picked.lat, picked.lng);
    _pickupChosenByCustomer = true;
    setState(() {
      _pickupLocation = {
        'name': picked.name,
        'full': picked.name,
        'lat': picked.lat,
        'lng': picked.lng,
      };
      _pickupController.text = picked.name;
      _isInitializingLocation = false;
      _locationPermissionRequired = false;
      _startupStatus = 'Pickup set';
    });
    _myPositionLatLng = point;
    _moveMainMap(point, 16);
    _refreshHeroMarkers();
    if (_dropLocation != null) unawaited(_loadRoadRoute());

    // Remembered so the NEXT booking seeds instantly — this is what
    // makes booking two onward zero-wait on every platform.
    unawaited(PickupMemoryService.instance.remember(point, name: picked.name));
  }

  // ── Location Tracking ─────────────────────────────────────────
  // Kept for the explicit "Retry GPS" action only. It is NO LONGER on
  // the startup path — _seedPickupInstantly() is.
  Future<void> _initLocationTracking() async {
    // Fast path: the dashboard already warms up LocationService (permission
    // + a first GPS fix) the moment the app opens (see
    // dashboard_screen.dart's _prefetchLocationInBackground). If that
    // already produced a cached position by the time the customer taps
    // Taxi, use it immediately -- skip the "Checking GPS permission..."
    // loading state entirely and just refresh silently in the background
    // for accuracy, instead of making the customer wait through the whole
    // permission+fetch flow again.
    final cachedPos = _locationService.currentPosition;
    if (cachedPos != null) {
      if (mounted) {
        setState(() {
          _isInitializingLocation = false;
          _locationPermissionRequired = false;
          _startupStatus = 'Live location ready';
        });
      }
      _updateUserLocation(
        LatLng(cachedPos.latitude, cachedPos.longitude),
        animateMap: true,
      );
      // Silent background refresh for a more precise fix; UI already shows
      // the cached location so this doesn't block anything.
      unawaited(
        _locationService.getCurrentLocation().then((pos) {
          if (pos != null && mounted) {
            _updateUserLocation(LatLng(pos.latitude, pos.longitude));
          }
        }),
      );
      return;
    }

    if (mounted) {
      setState(() {
        _isInitializingLocation = true;
        _locationPermissionRequired = false;
        _startupStatus = 'Checking GPS permission...';
      });
    }
    try {
      final hasPermission = await _locationService.checkAndRequestPermission();
      if (!hasPermission) {
        if (mounted) {
          setState(() {
            _isInitializingLocation = false;
            _locationPermissionRequired = true;
            _startupStatus =
                'Enable location services to detect your live pickup.';
          });
        }
        return;
      }

      if (mounted) {
        setState(() {
          _startupStatus = 'Getting precise live location...';
        });
      }

      var pos = await _locationService.getCurrentLocation();

      // FIX (Aug 11 2026 — Nizam's laptop-browser report): a null `pos`
      // here used to be treated as "still loading" forever -- no log, no
      // retry, no way for the customer to know GPS actually failed.
      // LocationService itself now logs the real exception (see that
      // file), but this screen also had zero retry of its own. Laptops
      // relying on WiFi-based positioning (no GPS hardware) are commonly
      // slower than the first getCurrentLocation() attempt allows -- so
      // give it one more explicit try here (LocationService's own
      // internal reduced-accuracy web retry already ran once inside that
      // call; this is a second, screen-level attempt after a short pause,
      // covering the case where the browser's position cache/negotiation
      // just needed a beat longer) before surfacing a real retry action
      // to the customer instead of leaving them stuck on a spinner.
      if (pos == null && kIsWeb) {
        debugPrint(
          '[bike_booking] getCurrentLocation() returned null on first try '
          '(lastLocationError: ${_locationService.lastLocationError}). '
          'Retrying once after a short delay (web/laptop fallback)...',
        );
        if (mounted) {
          setState(() {
            _startupStatus = 'Still locating you... retrying GPS fix.';
          });
        }
        await Future.delayed(const Duration(seconds: 2));
        pos = await _locationService.getCurrentLocation();
        if (pos == null) {
          debugPrint(
            '[bike_booking] retry also returned null '
            '(lastLocationError: ${_locationService.lastLocationError}).',
          );
        }
      }

      if (pos == null) {
        if (mounted) {
          setState(() {
            _isInitializingLocation = false;
            _locationPermissionRequired = true;
            _startupStatus = _locationService.lastLocationError != null
                ? 'Could not get a precise location automatically '
                    '(${_locationService.lastLocationError}). Tap the map to '
                    'set your pickup manually, or tap Retry.'
                : 'Could not get a precise location automatically. Tap the '
                    'map to set your pickup manually, or tap Retry.';
          });
        }
      } else {
        _updateUserLocation(
          LatLng(pos.latitude, pos.longitude),
          animateMap: true,
        );
        if (mounted) {
          setState(() {
            _isInitializingLocation = false;
            _locationPermissionRequired = false;
            _startupStatus = 'Live location ready';
          });
        }
      }
    } catch (e) {
      debugPrint('Location error: $e');
      if (mounted) {
        setState(() {
          _isInitializingLocation = false;
          _locationPermissionRequired = true;
          _startupStatus = 'Unable to access live location. Please enable GPS, '
              'or tap the map to set your pickup manually.';
        });
      }
    }
  }

  void _updateUserLocation(LatLng position, {bool animateMap = false}) {
    if (!mounted) return;
    _myPositionLatLng = position;
    if (_pickupController.text.trim().isEmpty ||
        _pickupController.text == 'Current Location') {
      setState(() {
        _pickupLocation = {
          'name': 'Current Location',
          'lat': position.latitude,
          'lng': position.longitude,
        };
        _pickupController.text = 'Current Location';
      });
    }
    _ensureDummyTrafficInitialized();
    _refreshHeroMarkers();
    if (_pickupLocation != null && _dropLocation != null) {
      unawaited(_loadRoadRoute());
    }
    if (animateMap) _moveMainMap(position, 15.5);
  }

  String get _selectedVehicleTypeKey => _selectedCategory;

  String? _assetForVehicleType(String vehicleType) => rideAssetFor(vehicleType);

  IconData _fallbackIconForVehicleType(String vehicleType) =>
      rideFallbackIcon(vehicleType);

  double _baseLaneOffsetForVehicleType(String vehicleType) {
    return 0;
  }

  double _assetBearingOffset(String vehicleType) {
    switch (vehicleType) {
      case 'auto':
      case 'cab':
      case 'parcel':
      case 'bike':
      default:
        return 0;
    }
  }

  double _progressBiasForVehicleType(String vehicleType) {
    switch (vehicleType) {
      case 'auto':
        return 0.18;
      case 'cab':
        return 0.42;
      case 'parcel':
        return 0.62;
      case 'bike':
      default:
        return 0;
    }
  }

  void _ensureDummyTrafficInitialized() {}

  Future<void> _hydrateDummyTrafficRoutes() async {
    // Deprecated: using pre-recorded multi-point loops now
  }

  void _refreshHeroMarkers() {
    if (!mounted) {
      return;
    }

    final liveNearbyMarkers = _onlineHeroSnapshots.where((hero) {
      final lat = hero['lat'] as double?;
      final lng = hero['lng'] as double?;
      if (lat == null || lng == null || _myPositionLatLng == null) {
        return false;
      }
      final isAvailable = hero['isAvailable'] as bool?;
      if (isAvailable == false) {
        return false;
      }
      final distanceMeters = Geolocator.distanceBetween(
        _myPositionLatLng!.latitude,
        _myPositionLatLng!.longitude,
        lat,
        lng,
      );
      return distanceMeters <= 3000;
    }).map(
      (hero) {
        final vehicleType =
            (hero['vehicleType'] as String?)?.toLowerCase().trim() ?? 'bike';
        return MapMarker(
          point: LatLng(
            hero['lat'] as double,
            hero['lng'] as double,
          ),
          color: _accentOrange,
          assetPath: _assetForVehicleType(vehicleType),
          icon: _fallbackIconForVehicleType(vehicleType),
          label: hero['name'] as String?,
          size: 46,
        );
      },
    ).toList();

    _nearbyCaptainMarkersNotifier.value = liveNearbyMarkers;
    // _dummyHeroMarkersNotifier managed by MapSimulationService
  }

  Future<void> _loadRoadRoute() async {
    if (_pickupLocation == null || _dropLocation == null) {
      if (mounted && _routePoints.isNotEmpty) {
        setState(() {
          _routePoints = [];
          _routeDistanceKm = null;
          _routeEtaMinutes = null;
        });
      }
      return;
    }

    final requestId = ++_routeRequestId;
    final start = LatLng(
      (_pickupLocation!['lat'] as num).toDouble(),
      (_pickupLocation!['lng'] as num).toDouble(),
    );
    final end = LatLng(
      (_dropLocation!['lat'] as num).toDouble(),
      (_dropLocation!['lng'] as num).toDouble(),
    );

    try {
      await _mapService.initialize();
      final route = await _mapService.getRoute(start, end);
      if (!mounted || requestId != _routeRequestId) {
        return;
      }
      final routePoints = route?.points ?? const <LatLng>[];
      debugPrint('Booking route points: ${routePoints.length}');
      setState(() {
        _routePoints = routePoints.length > 2 ? routePoints : [];
        if (route != null) {
          _routeDistanceKm = route.distanceMeters / 1000.0;
          _routeEtaMinutes = (route.durationSeconds / 60.0).round();
          _estimatedFare = _estimateFareFor(_routeDistanceKm!);
        } else {
          _routeDistanceKm = null;
          _routeEtaMinutes = null;
          _estimatedFare = null;
        }
      });
    } catch (e) {
      debugPrint('Route load error: $e');
      if (!mounted || requestId != _routeRequestId) {
        return;
      }
      setState(() {
        _routePoints = [];
        _routeDistanceKm = null;
        _routeEtaMinutes = null;
      });
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ── Search ────────────────────────────────────────────────────
  void _openSearch({required bool focusDrop}) {
    setState(() {
      _isSearchOverlayOpen = true;
      _isFocusingDrop = focusDrop;
      _searchSuggestions = [];
      _activeSearchQuery = '';
      _searchMapReady = false;
    });
    _primeSearchMap();
  }

  void _closeSearch() {
    _debounceTimer?.cancel();
    _searchMapIdleTimer?.cancel();
    setState(() {
      _isSearchOverlayOpen = false;
      _isSearching = false;
      _isResolvingPinAddress = false;
      _searchSuggestions = [];
      _activeSearchQuery = '';
      _searchMapReady = false;
    });
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    final normalizedQuery = query.trim();
    _activeSearchQuery = normalizedQuery;
    if (normalizedQuery.length < 3) {
      if (mounted) {
        setState(() {
          _isSearching = false;
          _searchSuggestions = [];
          _activeSearchQuery = normalizedQuery;
        });
      }
      return;
    }
    final requestId = ++_searchRequestId;
    setState(() {
      _isSearching = true;
      _activeSearchQuery = normalizedQuery;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final suggestions = await _mapService.search(normalizedQuery);

        if (mounted && requestId == _searchRequestId) {
          setState(() {
            _searchSuggestions = suggestions;
            _isSearching = false;
          });
        }
        // FIX: demand-monitoring, per Nizam's request — log what
        // customers actually search for so admin can see where in
        // Erode demand clusters vs. where hero coverage is (compared
        // against heroes' preferredWorkLocation field on hero_register_
        // screen.dart). Fire-and-forget: never blocks or fails the
        // search itself, and only fires once suggestions come back
        // (not on every keystroke — the 500ms debounce already
        // coalesces that).
        _logLocationSearch(normalizedQuery, suggestions.length);
      } catch (_) {
        if (mounted && requestId == _searchRequestId) {
          setState(() {
            _searchSuggestions = [];
            _isSearching = false;
          });
        }
      }
    });
  }

  void _logLocationSearch(String query, int resultCount) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    FirebaseFirestore.instance
        .collection('location_search_logs')
        .add({
          'query': query,
          'resultCount': resultCount,
          'userId': uid,
          'createdAt': FieldValue.serverTimestamp(),
        })
        .then<void>((_) {})
        .catchError((Object e) {
          debugPrint('[BikeBooking] location_search_logs write failed: $e');
        });
  }

  Future<void> _loadRecentPlaces() async {
    final places = await RecentPlacesService().getRecentPlaces();
    if (!mounted) return;
    setState(() {
      _recentPlaces = places;
    });
  }

  Future<void> _recordRecentPlace(Map<String, dynamic> location) async {
    await RecentPlacesService().recordPlace(location);
    await _loadRecentPlaces();
  }

  Future<void> _selectLocation(Map<String, dynamic> location) async {
    final selectedPoint = LatLng(
      (location['lat'] as num).toDouble(),
      (location['lng'] as num).toDouble(),
    );

    // Guard against a silent zero-distance booking. The drop picker
    // seeds its pin on the pickup coordinate (see _resolveSearchSeedPoint),
    // so confirming without actually moving to a different spot used to
    // overwrite a correct selection with a same-spot "destination" and
    // _triggerBooking() would then bail out with dist <= 0 and no
    // feedback at all -- reading to the customer as "my location changed
    // to something wrong and booking won't start". Now we say so instead
    // of going silent, and leave the previous selection untouched.
    final otherLocation = _isFocusingDrop ? _pickupLocation : _dropLocation;
    if (otherLocation != null) {
      final otherPoint = LatLng(
        (otherLocation['lat'] as num).toDouble(),
        (otherLocation['lng'] as num).toDouble(),
      );
      final sameSpotKm = _haversineKm(
        selectedPoint.latitude,
        selectedPoint.longitude,
        otherPoint.latitude,
        otherPoint.longitude,
      );
      if (sameSpotKm < 0.02) {
        _showError(
          _isFocusingDrop
              ? 'Destination looks the same as pickup. Please choose a different drop location.'
              : 'Pickup looks the same as destination. Please choose a different pickup location.',
        );
        return;
      }
    }

    setState(() {
      if (_isFocusingDrop) {
        _dropLocation = location;
        _dropController.text = location['name'] as String? ?? '';
      } else {
        _pickupLocation = location;
        _pickupController.text = location['name'] as String? ?? '';
        // INSTANT-SEED: a pickup picked from search is a deliberate
        // choice. Latch it so a late background GPS fix cannot quietly
        // drag the customer back to wherever the phone thinks they are.
        _pickupChosenByCustomer = true;
      }
      _searchMapCenter = selectedPoint;
      _pinDropLocation = location;
    });
    unawaited(_recordRecentPlace(location));
    if (!_isFocusingDrop) {
      // Remember it as the seed for the next booking — this is what
      // makes booking two onward instant on every platform.
      unawaited(
        PickupMemoryService.instance.remember(
          selectedPoint,
          name: location['name'] as String? ?? 'Pinned location',
        ),
      );
    }
    _moveMainMap(selectedPoint, 15.5);

    if (_isFocusingDrop) {
      _closeSearch();
      if (_pickupLocation != null && _dropLocation != null) {
        await _loadRoadRoute();
        if (mounted) {
          _triggerBooking();
        }
      }
      return;
    } else {
      if (_pickupLocation != null && _dropLocation != null) {
        unawaited(_loadRoadRoute());
      }
    }
    setState(() {
      _isFocusingDrop = true;
      _searchSuggestions = [];
      _activeSearchQuery = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isSearchOverlayOpen) {
        _moveSearchMap(selectedPoint, 16);
        _scheduleReverseGeocode(selectedPoint);
      }
    });
  }

  LatLng _resolveSearchSeedPoint() {
    final activeLocation = _isFocusingDrop ? _dropLocation : _pickupLocation;
    if (activeLocation != null) {
      return LatLng(
        (activeLocation['lat'] as num).toDouble(),
        (activeLocation['lng'] as num).toDouble(),
      );
    }
    if (_isFocusingDrop && _pickupLocation != null) {
      return LatLng(
        (_pickupLocation!['lat'] as num).toDouble(),
        (_pickupLocation!['lng'] as num).toDouble(),
      );
    }
    return _myPositionLatLng ?? _mapCenter ?? kErodeCenter;
  }

  void _primeSearchMap() {
    final localization = context.read<LocalizationService>();
    final seedPoint = _resolveSearchSeedPoint();
    final focusedText =
        (_isFocusingDrop ? _dropController.text : _pickupController.text)
            .trim();

    setState(() {
      _searchMapCenter = seedPoint;
      _pinDropLocation = {
        'name': focusedText.isEmpty
            ? localization.t('finding_street_label')
            : focusedText,
        'full': focusedText.isEmpty
            ? localization.t('move_map_to_select_label')
            : focusedText,
        'lat': seedPoint.latitude,
        'lng': seedPoint.longitude,
      };
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isSearchOverlayOpen) {
        return;
      }
      _moveSearchMap(seedPoint, 16);
      _scheduleReverseGeocode(seedPoint);
    });
  }

  void _scheduleReverseGeocode(LatLng center) {
    _searchMapIdleTimer?.cancel();
    _searchMapIdleTimer = Timer(const Duration(milliseconds: 450), () {
      unawaited(_reverseGeocodeSearchCenter(center));
    });
  }

  Future<void> _reverseGeocodeSearchCenter([LatLng? center]) async {
    final lookupPoint = center ?? _searchMapCenter;
    if (lookupPoint == null) {
      return;
    }

    final requestId = ++_reverseLookupId;
    if (mounted) {
      setState(() {
        _isResolvingPinAddress = true;
      });
    }

    final result = await _mapService.reverseGeocode(lookupPoint);
    if (!mounted || requestId != _reverseLookupId) {
      return;
    }

    setState(() {
      _searchMapCenter = lookupPoint;
      _pinDropLocation = result ??
          <String, dynamic>{
            'name': 'Selected location',
            'full':
                '${lookupPoint.latitude.toStringAsFixed(5)}, ${lookupPoint.longitude.toStringAsFixed(5)}',
            'lat': lookupPoint.latitude,
            'lng': lookupPoint.longitude,
          };
      _isResolvingPinAddress = false;
    });
  }

  void _confirmPinnedLocation() {
    final center = _searchMapCenter;
    if (center == null) {
      return;
    }

    final location = _pinDropLocation ??
        <String, dynamic>{
          'name': 'Selected location',
          'full':
              '${center.latitude.toStringAsFixed(5)}, ${center.longitude.toStringAsFixed(5)}',
          'lat': center.latitude,
          'lng': center.longitude,
        };
    _selectLocation(location);
  }

  // ── Distance & ETA ────────────────────────────────────────────
  double get _distance {
    if (_routeDistanceKm != null && _routeDistanceKm! > 0) {
      return _routeDistanceKm!;
    }
    if (_pickupLocation == null || _dropLocation == null) {
      return 0;
    }
    return _haversineKm(
      (_pickupLocation!['lat'] as num).toDouble(),
      (_pickupLocation!['lng'] as num).toDouble(),
      (_dropLocation!['lat'] as num).toDouble(),
      (_dropLocation!['lng'] as num).toDouble(),
    );
  }

  int get _eta {
    if (_routeEtaMinutes != null && _routeEtaMinutes! > 0) {
      return _routeEtaMinutes!;
    }
    final d = _distance;
    if (d <= 0) {
      return 3;
    }
    return (d * 2.5 + 4).round().clamp(3, 45);
  }

  double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * pi / 180;
    final dLon = (lon2 - lon1) * pi / 180;
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180) *
            cos(lat2 * pi / 180) *
            sin(dLon / 2) *
            sin(dLon / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  // ── Booking ───────────────────────────────────────────────────
  // FIX (Sep 6 2026 audit — "no re-entrancy guard on Book button, real
  // double-booking path"): _isSearching only becomes true deep inside
  // _createRide, AFTER the vehicle-selection sheet (and, for parcels,
  // the recipient-details sheet) have already been shown and confirmed.
  // Nothing blocked a second _triggerBooking() call in that entire
  // window — a fast double-tap before the first sheet frame renders, or
  // an impatient tap on a laggy device, could open the sheet twice (or
  // race two independent _confirmBookingWithOptionalParcelDetails calls),
  // each eventually writing its own rides/{id} doc: a genuine double
  // booking with two live fare estimates. This flag closes that entire
  // window, from the very first tap through to the booking flow fully
  // settling (confirmed & created, or backed out of every sheet) —
  // whichever happens.
  bool _bookingFlowActive = false;

  void _triggerBooking() {
    if (_bookingFlowActive) return;
    final dist = _distance;
    if (dist <= 0) {
      _showError(
        'Unable to calculate the trip distance. Please pick the pickup and destination again.',
      );
      return;
    }
    _bookingFlowActive = true;
    var confirmed = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => VehicleSelectionBottomSheet(
        distanceKm: dist,
        fares: _fares,
        initialVehicleType: _selectedVehicleTypeKey,
        onConfirm: (vehicleType, fare) {
          if (confirmed) return; // guards a double-tap on Confirm itself
          confirmed = true;
          Navigator.of(ctx).pop();
          unawaited(
            _confirmBookingWithOptionalParcelDetails(vehicleType, fare, dist)
                .whenComplete(() => _bookingFlowActive = false),
          );
        },
      ),
    ).then((_) {
      // Sheet closed without ever confirming (backed out / tapped
      // outside) — the .whenComplete() above never runs in that case,
      // so this is the only place left to release the flag.
      if (!confirmed) _bookingFlowActive = false;
    });
  }

  /// Parcel bookings additionally collect who's receiving the parcel
  /// before creating the ride, so the hero has a contact at drop-off.
  /// Every other category proceeds straight to _createRide(), unchanged.
  Future<void> _confirmBookingWithOptionalParcelDetails(
    String vehicleType,
    double fare,
    double dist,
  ) async {
    if (vehicleType != 'parcel') {
      await _createRide(vehicleType, fare, dist);
      return;
    }
    final details = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _ParcelRecipientSheet(),
    );
    if (!mounted) {
      return;
    }
    if (details == null) {
      // Customer backed out of the recipient-details step — do not
      // create the ride. Matches the existing cancel-the-sheet behavior
      // for every other category (tapping outside VehicleSelectionBottomSheet
      // also aborts booking without creating a ride).
      return;
    }
    await _createRide(
      vehicleType,
      fare,
      dist,
      recipientName: details['name'],
      recipientPhone: details['phone'],
    );
  }

  Future<void> _createRide(
    String vehicleType,
    double fare,
    double dist, {
    String? recipientName,
    String? recipientPhone,
  }) async {
    debugPrint('🔥 [RIDE CREATION] Entered _createRide() method!');

    // GUEST MODE (Aug 11 2026): first line of the handler — a guest may
    // pick pickup/drop, see the fare, and compare vehicle types, but the
    // ride doc itself is written straight to rides/{id} a few lines
    // below, and firestore.rules' isRealUser() now rejects that from an
    // anonymous uid. Without this guard the customer would be
    // optimistically navigated to "Finding a Hero" and only then hit a
    // permission-denied — which is exactly the "Server Busy" symptom
    // fixed back in the rides-rules audit. Sheet first, ride after.
    if (!await requireRealAuth(
      context,
      reason: 'Sign in and your ride is one tap away',
    )) {
      return;
    }
    if (!mounted) return;

    var user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      // FIX (Aug 13 2026 audit — "customer app login pannamaye book
      // aachu" / lost-booking-state report): this branch is a genuine
      // edge case, not the normal path — requireRealAuth() above already
      // returned true, meaning the stack-preserving auth_gate_sheet.dart
      // sheet completed successfully. The only way to land here is a
      // rare race where FirebaseAuth.authStateChanges() hasn't
      // propagated the new user to `currentUser` in the same frame the
      // sheet popped.
      //
      // The OLD fix for this race was to declare defeat and
      // pushReplacement straight to a full LoginScreen. That was doubly
      // wrong: (a) LoginScreen.dart never pops a result back to its
      // caller — it internally does its OWN pushReplacement(Named) to
      // the dashboard on success (see login_screen.dart:155/284/291), so
      // awaiting a result from it here would simply hang forever, and
      // (b) even if it did return, pushReplacement had already destroyed
      // THIS route, taking _pickupLocation/_dropLocation/the whole
      // booking with it — exactly the "signed in but had to re-pick
      // everything" symptom reported.
      //
      // Correct fix: there is no need for a SECOND login UI at all — the
      // sheet already succeeded. Just give authStateChanges() longer to
      // catch up (this is a listener propagation delay, not a real
      // failure). If it still hasn't arrived after a generous timeout,
      // ask the customer to tap Book again rather than silently sending
      // them into a second, stack-destroying login flow.
      user = await FirebaseAuth.instance
          .authStateChanges()
          .firstWhere((u) => u != null)
          .timeout(const Duration(seconds: 6), onTimeout: () => null);

      if (user == null) {
        if (!mounted) return;
        showSignInRequiredSnack(
          context,
          message: 'Signed in — tap Book once more to confirm your ride',
        );
        return;
      }
    }
    if (_pickupLocation == null || _dropLocation == null) {
      _showError('Please select pickup and destination');
      return;
    }
    try {
      final rideRef = FirebaseFirestore.instance.collection('rides').doc();
      final normalizedDist = double.parse(dist.toStringAsFixed(2));
      // Multi-city (Plan 3): tags this ride with the customer's current
      // city so ride_search_screen.dart's hero-ping queue can filter to
      // same-city heroes only. Defaults to kDefaultCity ('erode') until
      // a real city-picker UI exists for customers.
      final rideCity = await CityService.getCurrentCity();
      // CONSOLIDATED (Aug 11 2026): this was a full users/{uid} Firestore
      // read plus an inline, hand-rolled copy of the
      // phoneNumber -> phone -> Auth-field fallback chain — a fourth
      // implementation of one rule, sitting directly on the ride-creation
      // path. AuthService.resolveCustomerPhone() is now the single source
      // of truth and serves this from the Hive cache: zero reads, zero
      // network latency before the ride doc is written and heroes are
      // pinged.
      final customerPhone = await AuthService().resolveCustomerPhone(user);
      // Use the full address ('full') rather than the short label ('name')
      // when saving to Firestore — the picker UI shows both (name as the
      // title, full as the subtitle), but only the short label was being
      // persisted, so every downstream screen (tracking, hero pings, admin)
      // only ever saw the truncated label instead of the actual address the
      // customer confirmed. Falls back to 'name' if 'full' is ever missing.
      final pickupAddress =
          ((_pickupLocation!['full'] as String?)?.trim().isNotEmpty ?? false)
              ? (_pickupLocation!['full'] as String).trim()
              : (_pickupLocation!['name'] as String? ?? '').trim();
      final dropAddress =
          ((_dropLocation!['full'] as String?)?.trim().isNotEmpty ?? false)
              ? (_dropLocation!['full'] as String).trim()
              : (_dropLocation!['name'] as String? ?? '').trim();

      // ── Optimistic UI: Prepare the model and state before network call ──
      final rideModel = RideModel(
        id: rideRef.id,
        rideId: rideRef.id,
        customerId: user.uid,
        pickupAddress: pickupAddress,
        dropAddress: dropAddress,
        pickupLatitude: (_pickupLocation!['lat'] as num).toDouble(),
        pickupLongitude: (_pickupLocation!['lng'] as num).toDouble(),
        dropLatitude: (_dropLocation!['lat'] as num).toDouble(),
        dropLongitude: (_dropLocation!['lng'] as num).toDouble(),
        fare: fare,
        estimatedFare: fare,
        distanceKm: normalizedDist,
        etaMinutes: _eta,
        vehicleType: vehicleType,
        status: 'searching',
        createdAt: DateTime.now(),
      );

      // DEMAND TRACKING (Aug 11 2026 — Nizam's request): record which
      // places and vehicle types customers actually want, so the Admin
      // app can show real demand. Fire-and-forget single-doc atomic
      // increments (see UsageTrackingService) — deliberately NOT awaited
      // so tracking can never delay or block a real booking, and every
      // failure is swallowed inside the service itself.
      unawaited(UsageTrackingService.instance.trackVehicleBooked(vehicleType));
      unawaited(
        UsageTrackingService.instance.trackPlaceSearched(pickupAddress),
      );
      unawaited(UsageTrackingService.instance.trackPlaceSearched(dropAddress));
      unawaited(UsageTrackingService.instance.trackServiceUsed('taxi'));

      // ── Optimistic Update: Transition UI immediately ──
      setState(() {
        _isSearching = true;
      });

      // ── Background Write: Start Firebase task without awaiting blocking ──
      debugPrint('🔥 [RIDE CREATION] About to create Firestore document...');
      // FIX (Sep 6 2026 audit — "stuck on Finding a Hero forever" if
      // this background write fails): the write below is deliberately
      // not awaited so the customer sees RideSearchScreen instantly
      // (the "Optimistic UI" this section is named for) — that part is
      // intentional and unchanged. What was missing is what happens if
      // the write then genuinely fails: previously this only showed
      // showServerBusyDialog OVER a RideSearchScreen that is watching a
      // rides/{id} document that was never actually created — a hero
      // could never appear to accept it, RideSearchScreen's own
      // _finalizeRideToFirestore would throw on `.update()` against a
      // nonexistent doc the moment one somehow tried anyway, and the
      // customer would just sit on "Finding a Hero" with no way out
      // except manually backing out. This flag lets the failure handler
      // pop RideSearchScreen back to this booking screen — the same
      // screen the busy dialog appears on — so the error message and
      // the screen the customer is looking at actually agree with each
      // other.
      var navigatedToRideSearch = false;
      rideRef.set({
        'rideId': rideRef.id,
        'userId': user.uid,
        'customerId': user.uid,
        'customerPhone': customerPhone,
        'pickupAddress': pickupAddress,
        'dropAddress': dropAddress,
        'pickupLatitude': _pickupLocation!['lat'],
        'pickupLongitude': _pickupLocation!['lng'],
        'dropLatitude': _dropLocation!['lat'],
        'dropLongitude': _dropLocation!['lng'],
        'fare': fare,
        'estimatedFare': fare,
        'distanceKm': normalizedDist,
        'distance_km': normalizedDist,
        'etaMinutes': _eta,
        'vehicleType': vehicleType,
        'category': _normalizeCategoryKey(vehicleType),
        'vehicle_category': _normalizeCategoryKey(vehicleType),
        'status': 'searching',
        'paymentStatus': 'pending',
        'city': rideCity,
        'createdAt': FieldValue.serverTimestamp(),
        'heroId': null,
        'captainId': null,
        'heroName': null,
        'heroPhone': null,
        'heroVehicleNumber': null,
        'heroModel': null,
        'heroRating': null,
        'heroEta': null,
        // ── Bike fare-rates fields (bike only) ──────────────────
        // baseFare/baseDistance are the FareRates constants at the
        // moment of booking — these don't change over the trip.
        // routeDistanceKm is the road-route distance already computed
        // for this estimate (falls back to haversine only if routing
        // failed — see the _distance getter). hero_ride_screen.dart's
        // _completeTrip() reads all three: baseFare/baseDistance
        // directly, and routeDistanceKm as the distance floor so GPS
        // undercounting during the ride can't produce a bill lower
        // than what this same estimate was based on. Per-km rate is
        // deliberately NOT written here — it's resolved at completion
        // time, not booking time, since a ride can cross the
        // day/night boundary.
        if (vehicleType == 'bike') 'baseFare': FareRates.bikeBaseFare,
        if (vehicleType == 'bike') 'baseDistance': FareRates.bikeBaseDistanceKm,
        if (vehicleType == 'bike') 'routeDistanceKm': normalizedDist,
        // ── Non-bike fare fields (auto/cab/parcel/mini_truck/lorry/
        // emergency_manpower) — CONFIRMED BUG FIX ────────────────
        // Previously these fields were never written for non-bike
        // categories at all, so hero_ride_screen.dart's else-branch
        // always fell back to its hardcoded defaults (baseFare 25.0,
        // farePerKm 6.0 — bike's rate, not this category's real rate)
        // and had no distance floor, so GPS-undercounted trips could
        // settle at a flat ₹25 regardless of vehicle type or true
        // distance. Fixed by writing each category's REAL rate here
        // (same lookup table used for the customer's own estimate:
        // RideModel.defaultFares) plus routeDistanceKm, giving every
        // non-bike category the same distance-floor protection bike
        // already has.
        if (vehicleType != 'bike')
          'baseFare': (RideModel.defaultFares[vehicleType] ??
              RideModel.defaultFares['bike']!)['baseFare'],
        if (vehicleType != 'bike')
          'farePerKm': (RideModel.defaultFares[vehicleType] ??
              RideModel.defaultFares['bike']!)['perKm'],
        if (vehicleType != 'bike') 'routeDistanceKm': normalizedDist,
        // ── Parcel recipient details (parcel only) ───────────────
        // Collected via _ParcelRecipientSheet before this write.
        // Surfaced to the hero on hero_ride_screen.dart.
        if (vehicleType == 'parcel' && recipientName != null)
          'recipientName': recipientName,
        if (vehicleType == 'parcel' && recipientPhone != null)
          'recipientPhone': recipientPhone,
      }).then((_) {
        debugPrint(
          '🔥 [RIDE CREATION] Firestore document created successfully! Doc ID: ${rideRef.id}',
        );
      }).catchError((e) {
        debugPrint('[BikeBookingScreen] Background ride creation failed: $e');
        if (mounted) {
          if (navigatedToRideSearch && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
          showServerBusyDialog(context);
        }
      });

      if (!mounted) return;

      // ── Instant Navigation: User sees the search screen immediately ──
      navigatedToRideSearch = true;
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => RideSearchScreen(
              ride: rideModel,
              existingRideDocId: rideRef.id,
            ),
          ),
        ),
      );
    } catch (e) {
      debugPrint('🔥 [RIDE CREATION ERROR] Crashed with: $e');
      if (mounted) {
        showServerBusyDialog(context);
      }
    }
  }

  List<MapMarker> get _mapMarkers {
    final markers = <MapMarker>[];
    if (_myPositionLatLng != null) {
      markers.add(
        MapMarker(
          point: _myPositionLatLng!,
          icon: Icons.navigation_rounded,
          color: Colors.lightBlueAccent,
          label: 'You',
          size: 42,
        ),
      );
    }
    if (_pickupLocation != null) {
      markers.add(
        MapMarker(
          point: LatLng(
            (_pickupLocation!['lat'] as num).toDouble(),
            (_pickupLocation!['lng'] as num).toDouble(),
          ),
          icon: Icons.my_location_rounded,
          color: _accentOrange,
          label: 'Pickup',
          size: 40,
        ),
      );
    }
    if (_dropLocation != null) {
      markers.add(
        MapMarker(
          point: LatLng(
            (_dropLocation!['lat'] as num).toDouble(),
            (_dropLocation!['lng'] as num).toDouble(),
          ),
          color: _successGreen,
          label: 'Drop',
          size: 44,
        ),
      );
    }
    markers.addAll(_nearbyCaptainMarkersNotifier.value);
    markers.addAll(_dummyHeroMarkersNotifier.value);
    return markers;
  }

  List<MapRoute> get _mapRoutes {
    if (_routePoints.isEmpty) return const [];
    return [
      MapRoute(
        points: _routePoints,
        color: _accentOrange.withValues(alpha: 0.85),
        strokeWidth: 5,
      ),
    ];
  }

  LatLng? get _mapCenter {
    if (_myPositionLatLng != null) {
      return _myPositionLatLng;
    }
    if (_pickupLocation != null) {
      return LatLng(
        (_pickupLocation!['lat'] as num).toDouble(),
        (_pickupLocation!['lng'] as num).toDouble(),
      );
    }
    if (_dropLocation != null) {
      return LatLng(
        (_dropLocation!['lat'] as num).toDouble(),
        (_dropLocation!['lng'] as num).toDouble(),
      );
    }
    return kErodeCenter;
  }

  Widget _buildLocationRequiredState() {
    return Container(
      color: Colors.white,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.location_off_rounded,
            color: Colors.redAccent,
            size: 48,
          ),
          const SizedBox(height: 12),
          Text(
            'Enable location services to detect your live pickup.',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              color: _textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'We are not using a fallback coordinate here. Turn on GPS and try again.',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              color: _textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () async {
              await _locationService.openLocationSettings();
            },
            icon: const Icon(Icons.my_location_rounded),
            label: const Text('Enable Location'),
          ),
        ],
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final mapCenter = _mapCenter;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          return;
        }
        _returnToRootSafely();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          children: [
            // LAYER 1: Background Map
            Positioned.fill(
              child: mapCenter == null
                  ? _buildLocationRequiredState()
                  : ListenableBuilder(
                      listenable: Listenable.merge([
                        _nearbyCaptainMarkersNotifier,
                        _dummyHeroMarkersNotifier,
                      ]),
                      builder: (context, _) => Allin1MapWidget(
                        mapController: _mapController,
                        onMapReady: _flushMainMapMove,
                        center: mapCenter,
                        zoom: 16,
                        markers: _mapMarkers,
                        routes: _mapRoutes,
                      ),
                    ),
            ),

            // LAYER 2: Floating UI Controls
            SafeArea(
              child: Stack(
                children: [
                  // Top controls: Navigation, Title & Live Status, My Location
                  Positioned(
                    left: 16,
                    top: 16,
                    right: 16,
                    child: Row(
                      children: [
                        _glassCircleButton(
                          icon: Icons.arrow_back_ios_new_rounded,
                          onTap: _returnToRootSafely,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _glassPanel(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: _successGreen,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Erode Taxi',
                                    style: GoogleFonts.outfit(
                                      color: _textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  _myPositionLatLng == null
                                      ? 'Locating…'
                                      : 'Live',
                                  style: GoogleFonts.outfit(
                                    color: _textSecondary,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        _glassCircleButton(
                          icon: Icons.notifications_none_rounded,
                          onTap: () {
                            _showError('No new notifications');
                          },
                        ),
                      ],
                    ),
                  ),

                  // GPS Fallback manual pin
                  Positioned(
                    right: 16,
                    bottom: 275, // Above the my location button
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.1),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: FloatingActionButton.extended(
                        heroTag: 'manual_pin',
                        onPressed: _openManualPickupPicker,
                        backgroundColor: Colors.white,
                        elevation: 0,
                        icon: const Icon(
                          Icons.location_on_rounded,
                          color: _accentOrange,
                          size: 20,
                        ),
                        label: Text(
                          'Set Pin manually',
                          style: GoogleFonts.outfit(
                            color: _accentOrange,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // My Location Button (Floating)
                  Positioned(
                    right: 16,
                    bottom: 220, // Above the compact bottom search card
                    child: _glassCircleButton(
                      icon: Icons.my_location_rounded,
                      onTap: () {
                        if (_myPositionLatLng != null) {
                          _moveMainMap(_myPositionLatLng!, 16);
                        }
                      },
                    ),
                  ),

                  // Bottom Search/Details Card
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 16, 14, 10),
                      child: _buildBottomSearchCard(),
                    ),
                  ),
                ],
              ),
            ),

            // LAYER 3: Search Overlay (Highest Z-index)
            if (_isSearchOverlayOpen) _buildSearchOverlay(),
            _buildStartupOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildStartupOverlay() {
    final showOverlay = _isInitializingLocation || _locationPermissionRequired;
    if (!showOverlay) {
      return const SizedBox.shrink();
    }

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !_locationPermissionRequired,
        child: Container(
          color: Colors.white.withValues(alpha: 0.76),
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Container(
              width: 320,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: _border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x18FF4FA3),
                    blurRadius: 26,
                    offset: Offset(0, 14),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF4FA3), Color(0xFFFF92C8)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: const Icon(
                      Icons.map_rounded,
                      color: Colors.white,
                      size: 34,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _locationPermissionRequired
                        ? 'Enable GPS for live pickup'
                        : 'Loading Map / Checking GPS...',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      color: _textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _startupStatus,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      color: _textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_locationPermissionRequired)
                    // FIX (Aug 11 2026 — laptop/desktop GPS fallback):
                    // previously this was a single "Enable GPS" button
                    // that reopened OS location settings -- useless when
                    // the real problem is a slow/failed browser fix
                    // rather than a denied permission (the laptop case),
                    // and it left the customer with NO way to proceed at
                    // all since this overlay blocks all touches on the
                    // map underneath. Now offers both: Retry (re-runs the
                    // same GPS attempt, for transient failures) and Set
                    // Manually (dismisses the overlay so the customer can
                    // tap their pickup point directly on the map -- the
                    // guaranteed fallback for a laptop that just can't get
                    // a fast/precise fix at all).
                    Column(
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              unawaited(_initLocationTracking());
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _accentOrange,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            icon: const Icon(Icons.gps_fixed_rounded),
                            label: const Text('Retry GPS'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            // FIX (Aug 11 2026): this used to just dismiss
                            // the overlay and tell the customer to "tap
                            // anywhere on the map" — an instruction the
                            // app could not honour, because
                            // Allin1MapWidget has no map-tap callback.
                            // The customer was left on a map that
                            // ignored every tap. Now opens the real
                            // picker.
                            onPressed: () {
                              setState(() {
                                _isInitializingLocation = false;
                                _locationPermissionRequired = false;
                              });
                              unawaited(_openManualPickupPicker());
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _accentOrange,
                              side: const BorderSide(color: _accentOrange),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            icon: const Icon(Icons.touch_app_rounded),
                            label: const Text('Set Pickup Manually'),
                          ),
                        ),
                      ],
                    )
                  else
                    const LinearProgressIndicator(
                      minHeight: 6,
                      color: _accentOrange,
                      backgroundColor: Color(0x1AFF4FA3),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Reusable glass widgets ────────────────────────────────────
  Widget _glassCircleButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Material(
          color: const Color(0xFFFDEAF5),
          child: InkWell(
            onTap: onTap,
            child: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: _border),
                boxShadow: [
                  BoxShadow(
                    color: _accentOrange.withValues(alpha: 0.16),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Icon(icon, color: _accentOrange, size: 22),
            ),
          ),
        ),
      ),
    );
  }

  Widget _glassPanel({
    required Widget child,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
    BorderRadius borderRadius = const BorderRadius.all(Radius.circular(24)),
  }) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: _card.withValues(alpha: 0.96),
            borderRadius: borderRadius,
            border: Border.all(color: _border),
            boxShadow: [
              BoxShadow(
                color: _accentOrange.withValues(alpha: 0.12),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }

  // ── Bottom floating card ──────────────────────────────────────
  Widget _buildBottomSearchCard() {
    final localization = context.watch<LocalizationService>();
    return _glassPanel(
      padding: const EdgeInsets.all(10),
      borderRadius: BorderRadius.circular(20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.28,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_pendingActiveRide != null &&
                  _pendingActiveRideDocId != null) ...[
                _buildOngoingRideBanner(),
                const SizedBox(height: 10),
              ],
              _buildServiceCategorySelector(),
              const SizedBox(height: 8),
              _buildUnifiedSearchBar(),
              if (_pickupLocation == null || _dropLocation == null)
                const SizedBox(height: 2),
              if (_pickupLocation != null && _dropLocation != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _metricTile(
                        title: '${_distance.toStringAsFixed(1)} km',
                        subtitle: localization.t('distance_label'),
                        icon: Icons.route_rounded,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricTile(
                        title: '$_eta mins',
                        subtitle: localization.t('eta_label'),
                        icon: Icons.access_time_rounded,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricTile(
                        title: _estimatedFare != null
                            ? '₹${_estimatedFare!.toStringAsFixed(0)}'
                            : '—',
                        subtitle: 'Est. Fare',
                        icon: Icons.currency_rupee_rounded,
                        highlight: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _triggerBooking,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _accentOrange,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      localization.t('choose_vehicle_label'),
                      style: GoogleFonts.outfit(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServiceCategorySelector() {
    return _buildPremiumVehicleScroller();
  }

  Widget _buildPremiumVehicleScroller() {
    final localization = context.watch<LocalizationService>();
    final chips = <Widget>[];
    for (var i = 0; i < kRideCatalog.length; i++) {
      if (i > 0) {
        chips.add(const SizedBox(width: 12));
      }
      final entry = kRideCatalog[i];
      chips.add(
        _premiumCategoryChip(
          categoryKey: entry.key,
          assetPath: entry.assetPath,
          fallbackIcon: entry.fallbackIcon,
          label: localization.t(entry.l10nKey),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: chips,
      ),
    );
  }

  Widget _premiumCategoryChip({
    required String categoryKey,
    required String assetPath,
    required IconData fallbackIcon,
    required String label,
  }) {
    final isSelected = _selectedCategory == categoryKey;

    return Material(
      key: Key('bike_booking_category_chip_$categoryKey'),
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _selectCategory(categoryKey),
        borderRadius: BorderRadius.circular(24),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: 76,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFFFFA4CF).withValues(alpha: 0.45)
                  : _border,
            ),
          ),
          child: Transform.scale(
            scale: 0.9,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 34,
                  height: 34,
                  child: Builder(
                    builder: (context) {
                      // Same taxi pink slot mapping as the Home dashboard
                      // and the confirm-ride sheet (vehicle_selection_
                      // bottom_sheet.dart) — bike=1, auto=2, cab=3,
                      // parcel=4, mini_truck/lorry=5. emergency_manpower
                      // has no pink asset yet.
                      const pinkSlots = {
                        'bike': 1,
                        'auto': 2,
                        'cab': 3,
                        'parcel': 4,
                        'mini_truck': 5,
                        'lorry': 5,
                      };
                      // Photo Realistic theme — covers 'emergency_manpower'
                      // too, which has no pink asset yet, since a photo
                      // needs no bespoke asset production.
                      const photoUrls = {
                        'bike':
                            'https://images.unsplash.com/photo-1558981806-ec527fa84c39?w=200&q=80',
                        'auto':
                            'https://images.unsplash.com/photo-1601362840469-51e4d8d58785?w=200&q=80',
                        'cab':
                            'https://images.unsplash.com/photo-1533473359331-0135ef1b58bf?w=200&q=80',
                        'parcel':
                            'https://images.unsplash.com/photo-1595246140625-573b715d11dc?w=200&q=80',
                        'mini_truck':
                            'https://images.unsplash.com/photo-1601584115197-04ecc0da31d7?w=200&q=80',
                        'lorry':
                            'https://images.unsplash.com/photo-1601584115197-04ecc0da31d7?w=200&q=80',
                        'emergency_manpower':
                            'https://images.unsplash.com/photo-1600880292203-757bb62b4baf?w=200&q=80',
                      };
                      final iconTheme =
                          context.watch<ThemeService>().iconThemeKey;
                      final photoUrl = photoUrls[categoryKey];
                      if (iconTheme == 'photo_realistic' && photoUrl != null) {
                        // CHANGED (Nizam: "photo theme ah innum vera level la
                        // set pannlam") — same shadow+ring elevated-tile
                        // treatment used app-wide now.
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white, width: 1.5),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.18),
                                blurRadius: 5,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8.5),
                            child: CachedCloudImage(
                              photoUrl,
                              cacheWidth: 136,
                              errorWidget: Image.asset(
                                assetPath,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => Icon(
                                  fallbackIcon,
                                  color: _accentOrange,
                                  size: 30,
                                ),
                              ),
                            ),
                          ),
                        );
                      }
                      final pinkSlot = pinkSlots[categoryKey];
                      final isPink =
                          pinkSlot != null && iconTheme == 'pink_white_3d';
                      if (isPink) {
                        return Image.asset(
                          'assets/images/pink_icons/taxi_${pinkSlot}_a.webp',
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Image.asset(
                            assetPath,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Icon(
                              fallbackIcon,
                              color: _accentOrange,
                              size: 30,
                            ),
                          ),
                        );
                      }
                      return Image.asset(
                        assetPath,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Icon(
                          fallbackIcon,
                          color: _accentOrange,
                          size: 30,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFFFF4FA3)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: const Color(0xFFFF4FA3)
                                  .withValues(alpha: 0.28),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    label,
                    style: GoogleFonts.outfit(
                      color: isSelected ? Colors.white : _textPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUnifiedSearchBar() {
    final localization = context.watch<LocalizationService>();
    final destinationLabel =
        _dropLocation == null || _dropController.text.trim().isEmpty
            ? localization.t('where_to_go_hint')
            : _dropController.text.trim();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openSearch(focusDrop: _pickupLocation != null),
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: _card.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F8),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.search_rounded,
                  color: _accentOrange,
                  size: 19,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  destinationLabel,
                  style: GoogleFonts.outfit(
                    color:
                        _dropLocation == null ? _textSecondary : _textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickDestinationsList() {
    final quickPlaces = <({String title, String subtitle})>[
      (
        title: 'Erode Railway Station',
        subtitle: 'Erode Junction, Chennimalai Rd...'
      ),
      (title: 'Periyar Nagar', subtitle: '8PMF+4QG, Periyar Nagar, Erode...'),
      (title: 'Erode Bus Stand', subtitle: 'Central Bus Terminus, Erode...'),
    ];

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: quickPlaces.length,
      separatorBuilder: (_, __) => const Divider(
        color: _border,
        height: 1,
      ),
      itemBuilder: (context, index) {
        final place = quickPlaces[index];
        return ListTile(
          dense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F8),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.place_outlined,
              color: index == 0 ? _accentOrange : _successGreen,
              size: 20,
            ),
          ),
          title: Text(
            place.title,
            style: GoogleFonts.outfit(
              color: _textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            place.subtitle,
            style: GoogleFonts.outfit(
              color: _textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Icon(
            Icons.favorite_border_rounded,
            color: _accentOrange.withValues(alpha: 0.75),
            size: 22,
          ),
          onTap: () => _openSearch(focusDrop: true),
        );
      },
    );
  }

  void _selectCategory(String categoryKey) {
    if (!mounted || _selectedCategory == categoryKey) {
      return;
    }

    setState(() {
      _selectedCategory = categoryKey;
      if (_routeDistanceKm != null && _routeDistanceKm! > 0) {
        _estimatedFare = _estimateFareFor(_routeDistanceKm!);
      }
    });
    _refreshHeroMarkers();
  }

  Widget _metricTile({
    required String title,
    required String subtitle,
    required IconData icon,
    bool highlight = false,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        gradient: highlight
            ? const LinearGradient(
                colors: [Color(0xFFFF4FA3), Color(0xFFB21FFF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: highlight ? null : _card.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: highlight ? Colors.transparent : _border,
        ),
        boxShadow: highlight
            ? [
                BoxShadow(
                  color: const Color(0xFFFF4FA3).withValues(alpha: 0.32),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            color: highlight ? Colors.white : _accentOrange,
            size: 16,
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: GoogleFonts.outfit(
              color: highlight ? Colors.white : _textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            subtitle,
            style: GoogleFonts.outfit(
              color: highlight
                  ? Colors.white.withValues(alpha: 0.82)
                  : _textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // ── Search overlay ────────────────────────────────────────────
  Widget _buildSearchOverlay() {
    final localization = context.watch<LocalizationService>();
    final pinDetails = _pinDropLocation;
    return Positioned.fill(
      child: ColoredBox(
        color: _bg.withValues(alpha: 0.96),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: Row(
                  children: [
                    _glassCircleButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: _closeSearch,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _isFocusingDrop
                            ? localization.t('choose_destination_title')
                            : localization.t('update_pickup_title'),
                        style: GoogleFonts.outfit(
                          color: _textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _glassPanel(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    children: [
                      _searchField(
                        hint: localization.t('pickup_location_label'),
                        controller: _pickupController,
                        isDrop: false,
                      ),
                      const Padding(
                        padding: EdgeInsets.only(left: 34),
                        child: Divider(color: _border, height: 14),
                      ),
                      _searchField(
                        hint: localization.t('drop_destination_label'),
                        controller: _dropController,
                        isDrop: true,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: Stack(
                      children: [
                        FlutterMap(
                          mapController: _searchMapController,
                          options: MapOptions(
                            initialCenter: _searchMapCenter ?? kErodeCenter,
                            initialZoom: 16,
                            minZoom: 12,
                            maxZoom: 18,
                            onMapReady: _flushSearchMapMove,
                            onPositionChanged: (camera, hasGesture) {
                              _searchMapCenter = camera.center;
                              if (hasGesture) {
                                _scheduleReverseGeocode(camera.center);
                              }
                            },
                          ),
                          children: [
                            TileLayer(
                              urlTemplate:
                                  'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
                              subdomains: const ['a', 'b', 'c', 'd'],
                              userAgentPackageName: 'com.allin1.superapp',
                              // Offline-first tiles (Aug 28 2026) — see
                              // cached_tile_provider.dart. Without this the
                              // default provider is memory-only, so this map
                              // re-downloaded every tile on every cold start
                              // and was blank with no network.
                              tileProvider: CachedTileProvider(),
                            ),
                          ],
                        ),
                        IgnorePointer(
                          child: Center(
                            child: Transform.translate(
                              offset: const Offset(0, -18),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFF4FA3),
                                      borderRadius: BorderRadius.circular(22),
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFFFF4FA3)
                                              .withValues(alpha: 0.4),
                                          blurRadius: 24,
                                          spreadRadius: 2,
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.location_on_rounded,
                                      color: Colors.white,
                                      size: 26,
                                    ),
                                  ),
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFF4FA3)
                                          .withValues(alpha: 0.22),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 14,
                          left: 14,
                          right: 14,
                          child: _glassPanel(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            borderRadius: BorderRadius.circular(20),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.pan_tool_alt_rounded,
                                  color: Color(0xFFFF4FA3),
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    localization.t('drag_map_hint'),
                                    style: GoogleFonts.outfit(
                                      color: _textPrimary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_shouldShowSuggestionPanel)
                          Positioned(
                            left: 14,
                            right: 14,
                            top: 86,
                            child: _glassPanel(
                              padding: const EdgeInsets.all(10),
                              borderRadius: BorderRadius.circular(22),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxHeight: 260),
                                child: _buildSearchSuggestionPanel(),
                              ),
                            ),
                          ),
                        Positioned(
                          left: 14,
                          right: 14,
                          bottom: 16,
                          child: _glassPanel(
                            padding: const EdgeInsets.all(18),
                            borderRadius: BorderRadius.circular(24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFF4FA3)
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: const Icon(
                                        Icons.place_rounded,
                                        color: Color(0xFFFF4FA3),
                                        size: 18,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _isFocusingDrop
                                                ? localization.t(
                                                    'drop_pin_destination_title',
                                                  )
                                                : localization.t(
                                                    'drop_pin_pickup_title',
                                                  ),
                                            style: GoogleFonts.outfit(
                                              color: _textPrimary,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _isResolvingPinAddress
                                                ? localization.t(
                                                    'finding_street_label',
                                                  )
                                                : (pinDetails?['name']
                                                        as String? ??
                                                    localization.t(
                                                      'move_map_to_select_label',
                                                    )),
                                            style: GoogleFonts.outfit(
                                              color: _textSecondary,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  pinDetails?['full'] as String? ??
                                      'Pan the map and drop the pin where you want to be picked up.',
                                  style: GoogleFonts.outfit(
                                    color: _textPrimary.withValues(alpha: 0.92),
                                    fontSize: 13,
                                    height: 1.4,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 16),
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: _confirmPinnedLocation,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFFF4FA3),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      elevation: 0,
                                    ),
                                    icon:
                                        const Icon(Icons.check_circle_rounded),
                                    label: Text(
                                      _isFocusingDrop
                                          ? localization.t(
                                              'use_as_destination_label',
                                            )
                                          : localization.t(
                                              'use_as_pickup_label',
                                            ),
                                      style: GoogleFonts.outfit(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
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

  bool get _shouldShowSuggestionPanel {
    return _isSearching ||
        _activeSearchQuery.isEmpty ||
        _searchSuggestions.isNotEmpty ||
        _activeSearchQuery.length >= 3;
  }

  List<Map<String, dynamic>> get _visibleSearchSuggestions {
    if (_activeSearchQuery.isNotEmpty) {
      return _searchSuggestions;
    }
    if (_recentPlaces.isEmpty) {
      return _defaultSearchLocations;
    }
    // Customer's own recent picks first, then the static Erode
    // landmarks -- deduped by name so a landmark the customer already
    // picked recently doesn't show twice.
    final seenNames = <String>{};
    final merged = <Map<String, dynamic>>[];
    for (final place in _recentPlaces) {
      if (seenNames.add(place['name'] as String? ?? '')) {
        merged.add(place);
      }
    }
    for (final place in _defaultSearchLocations) {
      if (seenNames.add(place['name'] as String? ?? '')) {
        merged.add(place);
      }
    }
    return merged;
  }

  Widget _buildSearchSuggestionPanel() {
    if (_isSearching) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: CircularProgressIndicator(
            color: _accentOrange,
            strokeWidth: 2,
          ),
        ),
      );
    }

    final suggestions = _visibleSearchSuggestions;
    if (suggestions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: _accentOrange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.search_off_rounded,
                color: _accentOrange,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No places found',
                style: GoogleFonts.outfit(
                  color: _textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_activeSearchQuery.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Text(
              'Recent & popular in Erode',
              style: GoogleFonts.outfit(
                color: _textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        if (_activeSearchQuery.isEmpty)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 4,
            ),
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: _accentOrange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.map_rounded,
                color: _accentOrange,
              ),
            ),
            title: Text(
              'Point on Map',
              style: GoogleFonts.outfit(
                color: _textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              'Drop a pin for your exact destination',
              style: GoogleFonts.outfit(
                color: _textSecondary,
                fontSize: 11,
              ),
            ),
            onTap: () {
              setState(() {
                _activeSearchQuery = ' ';
                _searchSuggestions = [];
              });
              _primeSearchMap();
            },
          ),
        SizedBox(
          height: min(210, suggestions.length * 66.0),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: suggestions.length,
            separatorBuilder: (_, __) => const Divider(
              color: _border,
              height: 1,
            ),
            itemBuilder: (context, index) {
              final loc = suggestions[index];
              final isRecent = loc['source'] == 'recent';
              final isFavorite = loc['provider'] == 'favorite';
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _accentOrange.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    isRecent
                        ? Icons.history_rounded
                        : isFavorite
                            ? Icons.favorite_border_rounded
                            : Icons.location_on_rounded,
                    color: _accentOrange,
                  ),
                ),
                title: Text(
                  loc['name'] as String? ?? '',
                  style: GoogleFonts.outfit(
                    color: _textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  loc['full'] as String? ?? '',
                  style: GoogleFonts.outfit(
                    color: _textSecondary,
                    fontSize: 12,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => _selectLocation(loc),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOngoingRideBanner() {
    final ride = _pendingActiveRide;
    final status = (_pendingActiveRideStatus ?? '').trim();
    final paymentStatus = (_pendingActiveRidePaymentStatus ?? '').trim();
    final isPaymentPending = _shouldResumePaymentFlow(status, paymentStatus);
    if (ride == null) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFFFF4FA3), Color(0xFFFF92C8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x33FF4FA3),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isPaymentPending
                      ? Icons.receipt_long_rounded
                      : Icons.local_taxi_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      isPaymentPending ? 'Pending Payment' : 'Ongoing Ride',
                      style: GoogleFonts.outfit(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      _activeRideLabel(status),
                      style: GoogleFonts.outfit(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (isPaymentPending && _pendingActiveRideAmount != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '₹${_pendingActiveRideAmount!.toStringAsFixed(0)}',
                    style: GoogleFonts.outfit(
                      color: _accentOrange,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            ride.dropAddress?.trim().isNotEmpty ?? false
                ? ride.dropAddress!.trim()
                : 'Your active ride is waiting for you.',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              if (_canCancelPendingRide(status, paymentStatus)) ...<Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: _cancelPendingActiveRide,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFE53935),
                      side: const BorderSide(color: Colors.white),
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: ElevatedButton(
                  onPressed: _isContinuingRide ? null : _continueActiveRide,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: _accentOrange,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isContinuingRide
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(_accentOrange),
                          ),
                        )
                      : Text(
                          _continueActionLabel(status, paymentStatus),
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _searchField({
    required String hint,
    required TextEditingController controller,
    required bool isDrop,
  }) {
    final iconColor = isDrop ? _successGreen : _accentOrange;
    return Row(
      children: [
        Icon(
          isDrop ? Icons.location_on_rounded : Icons.my_location_rounded,
          color: iconColor,
          size: 15,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: controller,
            autofocus: isDrop == _isFocusingDrop,
            onTap: () {
              setState(() {
                _isFocusingDrop = isDrop;
              });
              _primeSearchMap();
            },
            onChanged: _onSearchChanged,
            // FIX (per Nizam's request — "location typing box font size
            // perusa iruku... cute aakkanum"): trimmed down from 14 to
            // 13, and gave the hint text its own explicit (smaller)
            // size instead of inheriting the same size as typed text.
            style: GoogleFonts.outfit(
              color: _textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle:
                  GoogleFonts.outfit(color: _textSecondary, fontSize: 12.5),
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              isDense: true,
            ),
          ),
        ),
        if (controller.text.isNotEmpty)
          IconButton(
            icon: const Icon(
              Icons.close_rounded,
              color: _textSecondary,
              size: 16,
            ),
            onPressed: () {
              setState(() {
                controller.clear();
                _isSearching = false;
                _searchSuggestions = [];
                _activeSearchQuery = '';
                if (isDrop) {
                  _dropLocation = null;
                } else {
                  _pickupLocation = null;
                }
              });
              _primeSearchMap();
            },
          ),
      ],
    );
  }
}

/// Small, self-contained bottom sheet that collects the parcel
/// recipient's name and phone number before a parcel ride is created.
/// Display-only in the sense that it has no Firestore/ride knowledge —
/// it just returns a Map<String, String> (or null if cancelled) to
/// whoever opened it via showModalBottomSheet.
class _ParcelRecipientSheet extends StatefulWidget {
  const _ParcelRecipientSheet();

  @override
  State<_ParcelRecipientSheet> createState() => _ParcelRecipientSheetState();
}

class _ParcelRecipientSheetState extends State<_ParcelRecipientSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    Navigator.of(context).pop(<String, String>{
      'name': _nameController.text.trim(),
      'phone': _phoneController.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              'Recipient Details',
              style: GoogleFonts.outfit(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Who should the hero hand this parcel to?',
              style: GoogleFonts.outfit(
                fontSize: 13,
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Recipient Name',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              validator: (value) {
                if ((value ?? '').trim().isEmpty) {
                  return 'Enter recipient name';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              decoration: InputDecoration(
                labelText: 'Recipient Phone',
                counterText: '',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              validator: (value) {
                final input = (value ?? '').trim();
                if (input.length != 10 ||
                    !RegExp(r'^[0-9]{10}$').hasMatch(input)) {
                  return 'Enter a valid 10-digit number';
                }
                return null;
              },
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _submit,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('Confirm & Book'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
