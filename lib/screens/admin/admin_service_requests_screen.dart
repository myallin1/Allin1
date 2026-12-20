// ================================================================
// admin_service_requests_screen.dart — Broadcast Order System: Admin
// Type-filtered live list of ALL service_requests of one requestType
// (e.g. 'hero_booking' for the "Hero Needs" button, or
// 'electronics_service' for the "Electronics" button on
// super_admin_home_screen.dart). Unlike admin_new_orders_screen.dart
// (which shows only escalated admin_review requests across ALL
// types), this shows every request of ONE type at every status —
// so 10 simultaneous customer requests appear as 10 cards, newest
// first.
//
// Tapping a card opens the SAME graphical step tracking screen the
// customer sees (service_request_tracking_screen.dart — it's fully
// read-only, so safe to reuse for admin). Requests no hero has
// accepted yet (pending / admin_review) also get an "Assign to Hero"
// action reusing AssignHeroSheet from admin_new_orders_screen.dart.
// ================================================================
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/service_request_model.dart';
import '../../services/admin_deletion_service.dart';
import '../../services/firestore_usage_tracking.dart';
import '../../services/theme_context_extensions.dart';
import '../../utils/service_request_labels.dart';
import '../../widgets/admin/admin_diagnostic_report_card.dart';
import '../../widgets/admin/admin_selection_mixin.dart';
import '../../widgets/order_photo_gallery.dart';
import '../service_request_tracking_screen.dart';
import 'admin_new_orders_screen.dart' show AssignHeroSheet, requestSummary;

const Color _green = Color(0xFF00C853);

class AdminServiceRequestsScreen extends StatefulWidget {
  /// The single requestType this list shows ('hero_booking',
  /// 'electronics_service', ...).
  final String requestType;

  /// Screen title, e.g. 'Hero Needs' or 'Electronics Requests'.
  final String title;

  /// Optional seller ID filter — when opened from Mobile Sellers tab, narrows
  /// the merged list client-side to `details['sellerId'] == sellerIdFilter`.
  final String? sellerIdFilter;

  const AdminServiceRequestsScreen({
    required this.requestType,
    required this.title,
    this.sellerIdFilter,
    super.key,
  });

  @override
  State<AdminServiceRequestsScreen> createState() =>
      _AdminServiceRequestsScreenState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('requestType', requestType));
    properties.add(StringProperty('title', title));
    properties.add(StringProperty('sellerIdFilter', sellerIdFilter));
  }
}

class _AdminServiceRequestsScreenState extends State<AdminServiceRequestsScreen>
    with WidgetsBindingObserver, AdminSelectionMixin {
  // FIX (Sep 8 2026 — database wastage audit, "offline db"): this used
  // to be ONE live listener over every status, completed included. A
  // completed request never changes again, yet it stayed on a
  // permanently-open real-time listener and got silently re-fetched on
  // every screen resume — the definition of the 0-cost pattern this
  // audit already applied to nj_tech_store_screen.dart and
  // hero_history_screen.dart, just missing here. Split in two:
  //   _activeRequests — the live listener, now scoped to ONLY
  //     non-final statuses, so it stops growing forever as a
  //     requestType accumulates history.
  //   _completedRequests — a one-time, cache-first fetch (instant,
  //     free, matches the read the device already paid for) with a
  //     throttled server re-sync, same shape as hero_history_screen
  //     .dart's _refreshFromServer().
  // The two are merged back into one sorted list at render time —
  // every existing feature (selection, bulk delete, phone filter, the
  // "N Total" badge) keeps working against that merged list unchanged.
  static const List<String> _kActiveStatuses = [
    'pending',
    'admin_review',
    'hero_assigned',
    'in_progress',
    'nearing_completion',
  ];
  static const Duration _completedSyncThrottle = Duration(seconds: 30);

  List<ServiceRequestModel> _activeRequests = [];
  List<ServiceRequestModel> _completedRequests = [];
  DateTime? _lastCompletedSyncAt;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listen();
    unawaited(_loadCompleted());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  // Same lifecycle-aware listener pattern as admin_new_orders_screen:
  // stop the stream when backgrounded, resume on foreground.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        _sub?.cancel();
        break;
      case AppLifecycleState.resumed:
        _listen();
        // Throttled internally — safe to call on every resume, matches
        // hero_history_screen.dart's own resume behaviour.
        unawaited(_loadCompleted());
        break;
    }
  }

  List<ServiceRequestModel> _mapAndSort(
    QuerySnapshot<Map<String, dynamic>> snap,
  ) {
    return snap.docs
        .map((d) => ServiceRequestModel.fromFirestore(d.data(), d.id))
        .toList()
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
  }

  void _listen() {
    _sub?.cancel();
    _sub = FirebaseFirestore.instance
        .collection('service_requests')
        .where('requestType', isEqualTo: widget.requestType)
        // FIX (Sep 8 2026): scoped to active statuses only — see class-
        // level comment. No orderBy on this query on purpose: a
        // whereIn + orderBy-on-a-different-field combination needs a
        // composite index, which the Spark plan turns into a hard
        // query failure if it's ever missing rather than a slow query.
        // Sorting client-side in _mapAndSort() avoids that risk
        // entirely for a 100-row page.
        .where('status', whereIn: _kActiveStatuses)
        .limit(100)
        .trackedSnapshots()
        .listen(
      (snapshot) {
        if (mounted) setState(() => _activeRequests = _mapAndSort(snapshot));
      },
      onError: (Object e) {
        debugPrint('[AdminServiceRequests] listener error: $e');
      },
    );
  }

  Query<Map<String, dynamic>> _completedQuery() => FirebaseFirestore.instance
      .collection('service_requests')
      .where('requestType', isEqualTo: widget.requestType)
      .where('status', isEqualTo: 'completed')
      .limit(100);

  Future<void> _loadCompleted() async {
    try {
      final cacheSnap =
          await _completedQuery().get(const GetOptions(source: Source.cache));
      if (mounted) {
        setState(() => _completedRequests = _mapAndSort(cacheSnap));
      }
    } catch (_) {
      // No cache yet (first-ever open on this device) — fine, the
      // server sync below covers it.
    }
    unawaited(_refreshCompletedFromServer());
  }

  Future<void> _refreshCompletedFromServer() async {
    final now = DateTime.now();
    if (_lastCompletedSyncAt != null &&
        now.difference(_lastCompletedSyncAt!) < _completedSyncThrottle) {
      return;
    }
    _lastCompletedSyncAt = now;
    try {
      final serverSnap =
          await _completedQuery().get(const GetOptions(source: Source.server));
      if (mounted) {
        setState(() => _completedRequests = _mapAndSort(serverSnap));
      }
    } catch (e) {
      debugPrint('[AdminServiceRequests] completed sync failed: $e');
    }
  }

  Future<void> _call(String phone) async {
    if (phone.isEmpty) return;
    final uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  Future<void> _setCeirStatus(
    String requestId,
    String status,
  ) async {
    try {
      await FirebaseFirestore.instance
          .collection('service_requests')
          .doc(requestId)
          .update({
        'details.imeiVerificationStatus': status,
        'details.imeiVerifiedAt': FieldValue.serverTimestamp(),
        'details.imeiVerifiedBy': 'admin',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('CEIR/KYM status updated: $status')),
        );
      }
    } catch (e) {
      debugPrint('[AdminServiceRequests] CEIR status update failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update CEIR/KYM status. Try again.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _confirmCeirStatus(String requestId, String status) async {
    if (status != 'rejected') {
      await _setCeirStatus(requestId, status);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reject exchange?'),
        content: const Text(
          'This IMEI will be marked as rejected and exchange credit must not be applied.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _setCeirStatus(requestId, status);
  }

  void _openTracking(String requestId) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ServiceRequestTrackingScreen(
          requestId: requestId,
          requestType: widget.requestType,
        ),
      ),
    );
  }

  void _showAssignSheet(String requestId, String customerName) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          AssignHeroSheet(requestId: requestId, customerName: customerName),
    );
  }

  // ── Test Data Cleanup (Aug 11 2026) ──────────────────────────────
  Future<void> _deleteOne(ServiceRequestModel request) async {
    final confirmed =
        await confirmSingleDelete(context, subject: 'Test Request');
    if (!confirmed || !mounted) return;
    await AdminDeletionService.instance.deleteServiceRequest(
      DeletableRequest(
        id: request.requestId,
        assignedHeroId: request.assignedHeroId,
      ),
    );
    // FIX (Sep 8 2026 — offline-DB split): the old comment here ("no
    // local removal needed, the live listener's own snapshot event
    // updates _requests automatically") stopped being true for half
    // this screen's rows the moment _completedRequests became a
    // one-time cached fetch instead of part of the live listener —
    // nothing will ever emit a snapshot event for it again. Removing
    // from both lists is safe/idempotent: whichever list actually held
    // this id loses it, the other removeWhere is just a no-op.
    if (mounted) {
      setState(() {
        _activeRequests.removeWhere((r) => r.requestId == request.requestId);
        _completedRequests.removeWhere((r) => r.requestId == request.requestId);
      });
    }
  }

  Future<void> _deleteSelected(List<ServiceRequestModel> visible) async {
    final targets =
        visible.where((r) => selectedIds.contains(r.requestId)).toList();
    if (targets.isEmpty) return;
    final confirmed = await confirmBulkDelete(
      context,
      count: targets.length,
      subjectPlural: 'Test Requests',
    );
    if (!confirmed || !mounted) return;
    await AdminDeletionService.instance.bulkDeleteServiceRequests(
      targets
          .map(
            (r) => DeletableRequest(
              id: r.requestId,
              assignedHeroId: r.assignedHeroId,
            ),
          )
          .toList(),
    );
    // FIX (Sep 8 2026 — offline-DB split): same reasoning as
    // _deleteOne() above — a bulk selection can span both the live
    // list and the cached-completed list.
    final deletedIds = targets.map((r) => r.requestId).toSet();
    if (mounted) {
      setState(() {
        _activeRequests.removeWhere((r) => deletedIds.contains(r.requestId));
        _completedRequests.removeWhere((r) => deletedIds.contains(r.requestId));
      });
    }
    clearSelection();
  }

  @override
  Widget build(BuildContext context) {
    // FIX (Sep 8 2026 — offline-DB split): _requests is gone — merge
    // the live (active) and cached (completed) lists back into one,
    // sorted the same way both already are individually. Every
    // existing consumer below (the "N Total" badge, the selection
    // toolbar, the empty-state check, bulk delete) reads this merged
    // list and is otherwise completely unchanged.
    final sellerFilter = widget.sellerIdFilter;
    final allRequests = <ServiceRequestModel>[
      ..._activeRequests,
      ..._completedRequests
    ];
    final requests = (sellerFilter == null
            ? allRequests
            : allRequests
                .where(
                  (r) => r.rawDetails['sellerId']?.toString() == sellerFilter,
                )
                .toList())
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
    // Test Data Cleanup (Aug 11 2026): client-side filter on the
    // already-loaded, already-paid-for page — never a second query.
    final visible =
        requests.where((r) => matchesPhoneFilter(r.customerPhone)).toList();

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        title: Text(
          widget.title,
          style: GoogleFonts.outfit(color: context.colors.appBarForeground, fontWeight: FontWeight.w800),
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: context.colors.accent.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.colors.accent.withValues(alpha: 0.4)),
            ),
            child: Text(
              '${requests.length} Total',
              style: TextStyle(
                color: context.colors.accent,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: buildSelectionToolbar(
              context: context,
              visibleIds: visible.map((r) => r.requestId).toList(),
              onFilterChanged: () {},
            ),
          ),
        ),
      ),
      body: visible.isEmpty
          ? Center(
              child: Text(
                requests.isEmpty
                    ? 'No requests yet'
                    : 'No matches for that number',
                style: TextStyle(color: context.colors.mutedText),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: visible.length,
              itemBuilder: (context, i) => _buildCard(context, visible[i]),
            ),
      bottomNavigationBar: buildDeleteBar(
        subjectPlural: 'Test Requests',
        onDelete: () => _deleteSelected(visible),
      ),
    );
  }

  Widget _buildCard(BuildContext context, ServiceRequestModel request) {
    final customerName =
        request.customerName.isNotEmpty ? request.customerName : 'Customer';
    final customerPhone = request.customerPhone;
    final firestoreStatus =
        request.status.isNotEmpty ? request.status : 'pending';
    final assignedHeroName = request.assignedHeroName;
    // Legacy fallback respected here too: rawDetails preserves every
    // field an older document wrote (listText/items-as-String/
    // taskDescription/etc.) even though the model doesn't declare a
    // named property for each one — requestSummary() already knows how
    // to fall back to those for pre-Quick-Order documents.
    final details = request.rawDetails;
    final summary = requestSummary(widget.requestType, details);

    // TASK 2 (Aug 8 2026) — Database Cost Control / lazy loading.
    // This used to be a StreamBuilder opening a LIVE RTDB listener on
    // active_service_requests/{requestId} for every single rendered
    // card — N cards on screen meant N permanently-open RTDB
    // connections just to catch the 'in_progress'/'nearing_completion'
    // transient states that only exist in RTDB, not Firestore. Per
    // Nizam's explicit spec ("just show the basic list/notification,
    // only fetch full live data when admin taps in to monitor"), the
    // list now shows only the cheap Firestore-derived status (already
    // covered by the one shared, capped `.limit(100)` listener in
    // _listen() above) and does NOT open any per-card RTDB connection.
    // Tapping a card still opens ServiceRequestTrackingScreen via
    // _openTracking(), which is where the real live
    // in_progress/nearing_completion RTDB merge already correctly
    // happens, now scoped to exactly the one request the admin is
    // actually monitoring.
    final status = firestoreStatus;
    final statusColor = serviceRequestStatusColor(status);
    final statusLabel = serviceRequestStatusLabel(widget.requestType, status);
    // No hero has this yet — offer the manual-assign path.
    final needsAssignment = status == 'pending' || status == 'admin_review';

    return _buildCardContent(
      context: context,
      request: request,
      requestId: request.requestId,
      customerName: customerName,
      customerPhone: customerPhone,
      assignedHeroName: assignedHeroName,
      summary: summary,
      details: details,
      statusColor: statusColor,
      statusLabel: statusLabel,
      needsAssignment: needsAssignment,
    );
  }

  Widget _buildCardContent({
    required BuildContext context,
    required ServiceRequestModel request,
    required String requestId,
    required String customerName,
    required String customerPhone,
    required String? assignedHeroName,
    required String summary,
    required Map<String, dynamic> details,
    required Color statusColor,
    required String statusLabel,
    required bool needsAssignment,
  }) {
    return Card(
      color: context.colors.surface,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: context.colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        // Test Data Cleanup (Aug 11 2026): in select mode, tapping the
        // card toggles its checkbox instead of opening tracking — a
        // customer-support-shaped screen suddenly turning into a bulk
        // deletion tool the moment select mode is on is exactly the
        // "don't clutter existing UI" risk Nizam flagged; toggling
        // selection on tap (matching the checkbox itself) keeps the
        // normal tap behaviour fully intact the rest of the time.
        onTap: selectMode
            ? () => toggleItemSelected(requestId)
            : () => _openTracking(requestId),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selectMode)
                Row(
                  children: [
                    buildSelectionCheckbox(requestId),
                    Text(
                      'Select this request',
                      style: TextStyle(color: context.colors.mutedText, fontSize: 11.5),
                    ),
                  ],
                ),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => _call(customerPhone),
                    icon: const Icon(
                      Icons.call_rounded,
                      color: _green,
                      size: 20,
                    ),
                  ),
                  // Test Data Cleanup (Aug 11 2026): individual delete,
                  // always available regardless of select mode — a
                  // single stray test record shouldn't require entering
                  // select mode just to remove it.
                  IconButton(
                    onPressed: () => unawaited(_deleteOne(request)),
                    tooltip: 'Delete this request',
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFFF5252),
                      size: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                customerName,
                style: TextStyle(
                  color: context.colors.text,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              if (customerPhone.isNotEmpty)
                Text(
                  customerPhone,
                  style: TextStyle(color: context.colors.mutedText, fontSize: 11),
                ),
              if (assignedHeroName != null && assignedHeroName.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  'Hero: $assignedHeroName',
                  style: TextStyle(color: context.colors.mutedText, fontSize: 11),
                ),
              ],
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.colors.mutedText, fontSize: 12),
                ),
              ],
              if (details['intent'] == 'exchange_used_mobile' &&
                  (details['imei'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: context.colors.subtleFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.colors.accent.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.verified_user_outlined,
                              color: context.colors.accent, size: 19),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'IMEI: ${details['imei']}\nCEIR/KYM: ${(details['imeiVerificationStatus'] as String?) ?? 'pending_ceir'}',
                              style:
                                  TextStyle(color: context.colors.text, fontSize: 12),
                            ),
                          ),
                          TextButton(
                            onPressed: () => launchUrl(
                              Uri.parse('https://sancharsaathi.gov.in/'),
                              mode: LaunchMode.externalApplication,
                            ),
                            child: const Text('Open CEIR/KYM'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _confirmCeirStatus(
                              requestId,
                              'verified',
                            ),
                            icon: const Icon(Icons.check_circle_outline,
                                size: 16),
                            label: const Text('Mark verified'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _green,
                              side: const BorderSide(color: _green),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _confirmCeirStatus(
                              requestId,
                              'needs_review',
                            ),
                            icon: const Icon(Icons.help_outline, size: 16),
                            label: const Text('Needs review'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.amber,
                              side: const BorderSide(color: Colors.amber),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _confirmCeirStatus(
                              requestId,
                              'rejected',
                            ),
                            icon: const Icon(Icons.block_outlined, size: 16),
                            label: const Text('Reject'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.redAccent,
                              side: const BorderSide(color: Colors.redAccent),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              // NEW (per Nizam's DMart-cart-screenshot workflow): same
              // photo evidence shown to the hero, so admin can review it
              // without opening the tracking screen.
              if (widget.requestType == 'grocery_order' &&
                  orderPhotoUrlsFromDetails(details).isNotEmpty) ...[
                const SizedBox(height: 8),
                OrderPhotoGallery(
                    imageUrls: orderPhotoUrlsFromDetails(details)),
              ],
              if (details['intent'] == 'smart_exchange_diagnostic') ...[
                const SizedBox(height: 8),
                AdminDiagnosticReportCard(
                  details: details,
                  customerName: customerName,
                  customerPhone: customerPhone,
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  if (needsAssignment)
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: context.colors.accent),
                        onPressed: () =>
                            _showAssignSheet(requestId, customerName),
                        child: const Text(
                          'Assign to Hero',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _openTracking(requestId),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: context.colors.accent,
                          side: BorderSide(color: context.colors.accent),
                        ),
                        icon: const Icon(Icons.timeline_rounded, size: 16),
                        label: const Text('View Progress'),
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
