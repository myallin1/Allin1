// ================================================================
// chitti_action_executor.dart — ONE implementation of what each
// Chitti tool actually does.
// ================================================================
// WHY (Aug 27 2026 — Nizam: "a to z namma app la yenna sonnalum avan
// panna therila").
//
// Chitti has two front ends: the full-screen GuruChatScreen and the
// floating GuruOverlayService bubble. Each had its own copy of every
// handler, and they had already drifted — the overlay could book a
// ride but not place an order, because create_service_request existed
// only in the chat screen. Adding twenty more tools to that structure
// would have meant writing each one twice and hoping.
//
// So the WORK lives here, once, and the two surfaces keep only what
// genuinely differs: how they show a message (a _GuruMessage in a
// setState vs a GuruChatTurn plus notifyListeners) and which
// Navigator they push on. The executor returns a description of what
// should happen rather than doing the UI itself — that is what lets
// one implementation serve two very different hosts without either of
// them leaking into it.
//
// WHAT STAYS OUT: analyze_screen_with_vision. It needs the attached
// image bytes, which only the chat screen can produce (the overlay has
// no attachment UI), and it hands off to a different provider
// entirely. The registry already refuses to offer that tool when no
// image is attached, so the overlay is never even tempted.
//
// CONFIRMATION is not decided here. The caller asks
// ChittiToolRegistry.requiresConfirmation() first and runs its own
// Yes/No flow; by the time execute() is called, the answer is yes.
import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_navigator.dart' show navigatorKey;
import '../../config/app_variant.dart';
import '../../screens/admin/admin_ride_tracking_detail_screen.dart';
import '../../screens/admin/admin_web_tabs_screen.dart';
import '../../screens/bike_taxi/bike_booking_screen.dart';
import '../../screens/service_request_tracking_screen.dart';
import '../../screens/sos_screen.dart';
import '../../services/antigravity_bridge_service.dart';
import '../admin_ai_audit_tools.dart';
import '../admin_kyc_vision_service.dart';
import '../admin_kyc_write_service.dart';
import '../admin_shell_nav.dart';
import '../app_error_log_service.dart';
import '../auth_prompt_service.dart';
import '../auth_service.dart';
import '../chitti_memory_service.dart';
import '../chitti_neural_memory_service.dart';
import '../chitti_order_memory_service.dart';
import '../chitti_status_lookup_service.dart';
import '../chitti_work_history_service.dart';
import '../dynamic_app_layout_service.dart';
import '../gemini_api_service.dart';
import '../grocery_ai_notes_service.dart';
import '../guru_admin_api_service.dart';
import '../localization_service.dart';
import '../prefs_cache.dart';
import '../route_breadcrumb_observer.dart';
import '../service_request_service.dart';
import '../voice_booking_intent_service.dart';
import 'chitti_accessibility_bridge.dart';
import 'chitti_contact_resolver.dart';
import 'chitti_dev_monitor_service.dart';
import 'chitti_dev_task_service.dart';
import 'chitti_hero_voice.dart';
import 'chitti_host_bridge.dart';
import 'chitti_knowledge_graph_service.dart';
import 'chitti_persistent_memory_service.dart';
import 'chitti_role_lookup_service.dart';
import 'chitti_screen_guide.dart';
import 'chitti_screen_loop.dart';
import 'chitti_section_registry.dart';
import 'chitti_summarizer.dart';
import 'chitti_tool_registry.dart';
import 'hero_memory_service.dart';

/// What the host should do as a result of running one tool.
///
/// Everything is optional so a handler can say "just talk", "just
/// navigate", or both — and [pendingConfirmAction] lets a tool resolve
/// into a DIFFERENT tool that still needs a human yes (repeat_last_order
/// turning into a create_service_request is the case that motivated it).
@immutable
class ChittiActionResult {
  const ChittiActionResult({
    this.text = '',
    this.success = true,
    this.suggestions = const <String>[],
    this.openScreen,
    this.openScreenLabel,
    this.pendingConfirmAction,
    this.videoId,
    this.spokenTextOverride,
  });

  /// Message to show the user. Empty means say nothing.
  final String text;

  /// Whether the tool actually did what it was asked.
  ///
  /// NEW (Aug 31 2026 — ChittiTaskChain). A single tool call never
  /// needed this: it reports what happened in [text] and a human reads
  /// it. A CHAIN does need it, because RULE 2 (stop on first failure)
  /// has to be able to tell "approved the hero" from "couldn't approve
  /// the hero" WITHOUT reading English prose — the alternative is
  /// pattern-matching this class's own reply strings from the caller,
  /// which is exactly the brittle "regex written against another
  /// function's output" coupling that has already caused real bugs in
  /// this codebase.
  ///
  /// Defaults true so every existing handler and call site is
  /// unchanged; only the paths that genuinely failed set it false.
  final bool success;

  /// What to SPEAK, when that differs from what is shown.
  ///
  /// Only Thanglish needs this today: the reader sees Latin
  /// but a ta-IN engine can only pronounce the Tamil source.
  /// Null means speak [text] as written.
  final String? spokenTextOverride;

  /// Quick-reply chips to show alongside [text].
  final List<String> suggestions;

  /// A screen for the host to push on its own Navigator.
  final WidgetBuilder? openScreen;

  /// What that screen is called.
  ///
  /// Carried alongside the builder because a WidgetBuilder cannot be
  /// asked what it returns without running it, and the host needs the
  /// name to put in RouteSettings — without it, Chitti opens a screen
  /// and then cannot tell you which screen you are on.
  final String? openScreenLabel;

  /// An action that must now be confirmed before it runs.
  final Map<String, dynamic>? pendingConfirmAction;

  /// A YouTube video to show under the reply — see ChittiLocalAnswer.
  final String? videoId;
}

class ChittiActionExecutor {
  ChittiActionExecutor._();

  static final VoiceBookingIntentService _voiceIntent =
      VoiceBookingIntentService();

  /// Runs [args]['action'] and returns what the host should render.
  ///
  /// [context] is needed for the handful of actions that legitimately
  /// require one (sign-in prompts, the language provider). The overlay
  /// passes `navigatorKey.currentContext`, which is a real, mounted
  /// context — it has a Navigator above it by definition, since that is
  /// where the key is attached.
  ///
  /// Never throws: a tool that fails returns a sentence saying so.
  /// Chitti apologising is a bad outcome; Chitti throwing into a chat
  /// bubble and going silent is a worse one.
  static Future<ChittiActionResult> execute(
    Map<String, dynamic> args, {
    required BuildContext context,
    // NEW (Sep 21 2026 — "image pottu issue potta antha issue udane
    // trigger aganum"): only create_dev_task/propose_dev_plan actually
    // use this today (see below) — every other action ignores it, same
    // as before this param existed.
    Uint8List? imageBytes,
  }) async {
    final rawAction = args['action'];
    final action = rawAction is String ? rawAction : null;
    // Belt and braces. Both callers already gate on the registry, but
    // this is the last point before a real Firestore write, and the
    // cost of the check is nothing.
    if (!ChittiToolRegistry.isAllowedFor(action)) {
      debugPrint(
        '[ChittiActionExecutor] refused "$action" in $currentAppVariant',
      );
      return const ChittiActionResult(
        success: false,
        text: 'That action is not available in this app.',
      );
    }

    try {
      // Read the language only after authorization, inside the failure guard.
      final languageCode = context.read<LocalizationService>().languageCode;
      switch (action) {
        case 'system_perform_action':
          return await _executeSystemAction(args, context: context);
        case 'navigate_to_section':
          return _navigate(args);
        case 'navigate_back':
          return await _navigateBack();
        case 'save_shop_memory':
          return await _saveShopMemory(args);
        case 'save_work_item':
          return await _saveWorkItem(args);
        case 'list_work_history':
          return await _listWorkHistory();
        case 'rename_work_item':
          return await _renameWorkItem(args);
        case 'archive_work_item':
          return await _archiveWorkItem(args);
        case 'share_work_item':
          return _shareWorkItem(args);
        case 'book_transport':
          return await _bookTransport(args);
        case 'add_to_grocery_cart':
          return _addToGroceryList(args);
        case 'create_service_request':
          return await _createServiceRequest(args, context);
        case 'repeat_last_order':
          return _repeatLastOrder();
        case 'cancel_order':
          return await _cancelOrder(args);
        case 'report_app_bug':
          return await _reportBug(args);
        case 'set_app_language':
          return await _setLanguage(args, context);
        case 'share_referral':
          return _shareReferral();
        case 'open_external_app':
          return await _openExternalApp(args);
        case 'send_whatsapp':
          return await _sendWhatsApp(args);

        // ── reads ──────────────────────────────────────────────────
        //
        // Every read carries follow-up chips. A read otherwise ends the
        // turn dead: Chitti reads out a balance and the user has to
        // type to do anything with it. The chips are the obvious next
        // thing you would want after hearing that particular answer —
        // which is also what makes them safe to tap without reading.
        case 'check_wallet_balance':
          return ChittiActionResult(
            text: await ChittiStatusLookupService.walletBalanceSummary(),
            suggestions: const <String>[
              'Open my wallet',
              'Show my rewards',
              'My orders',
            ],
          );
        case 'explain_this_screen':
          // Local, not the model: the explanation is constant, must be
          // right with no API key, and a model asked about a screen it
          // has never heard of invents a plausible one.
          final guide = ChittiScreenGuide.forSection(
            ChittiScreenGuide.currentSectionKey(
              ChittiMemoryService.instance.currentScreen,
              currentAppVariant,
            ),
            languageCode,
          );
          return ChittiActionResult(
            text: guide.shown,
            spokenTextOverride: guide.spoken,
            suggestions: const <String>[
              'What needs my attention?',
              'Open something else',
            ],
          );
        case 'check_order_status':
          final status =
              await ChittiStatusLookupService.activeOrderStatusSummary();
          return ChittiActionResult(
            // Chitti puts in a word for the Hero (Aug 28 2026 — Nizam:
            // "customer kita hero ungalukkaga romba ulaikkuraru... mulu
            // manasoda amount kudunga"). Appended, not substituted: the
            // customer asked where their order is, and burying that
            // answer under a message about somebody else would be
            // answering a question they did not ask.
            text: _withHeroWord(status, languageCode),
            suggestions: const <String>[
              'Track it on the map',
              'Cancel my order',
              'Order something else',
            ],
          );
        case 'check_rewards_balance':
          return ChittiActionResult(
            text: await ChittiStatusLookupService.rewardsBalanceSummary(),
            suggestions: const <String>[
              'Open Rewards',
              'How do I earn more?',
              'Show offers',
            ],
          );
        case 'list_recent_orders':
          return ChittiActionResult(
            text: await ChittiStatusLookupService.recentOrdersSummary(),
            suggestions: const <String>[
              'Order the same again',
              'Open My Orders',
              'Book a ride',
            ],
          );
        case 'check_notifications':
          return ChittiActionResult(
            text: await ChittiStatusLookupService.unreadNotificationsSummary(),
            suggestions: const <String>[
              'Open Notifications',
              'Check my orders',
            ],
          );
        case 'check_profile_summary':
          return ChittiActionResult(
            text: await ChittiStatusLookupService.profileSummary(),
            suggestions: const <String>[
              'Open my profile',
              'Complete SOS KYC',
              'Change language',
            ],
          );

        // ── hero ───────────────────────────────────────────────────
        case 'hero_set_online_status':
          return await _heroSetOnline(args);
        case 'hero_today_earnings':
          final earnings =
              await ChittiRoleLookupService.heroTodayEarningsSummary();
          // NEW (Sep 1 2026 — Hero Memory offline fallback): a real,
          // personalized comparison against yesterday when the local
          // memory has enough data (see HeroMemoryService.offlineInsight
          // header for why this works with zero connectivity) — falls
          // back to nothing extra for a brand-new hero rather than a
          // generic quip that doesn't fit an earnings question.
          final insight = HeroMemoryService.offlineInsight();
          return ChittiActionResult(
            text: insight == null ? earnings : '$earnings\n\n$insight',
            suggestions: const <String>[
              'Open Earnings',
              'My wallet balance',
              'Go online',
            ],
          );
        case 'hero_active_job_status':
          final job = await ChittiRoleLookupService.heroActiveJobSummary();
          // "Boss, naan unga dude iruken." Prefer a line grounded in
          // this hero's actual recent numbers/mood when memory has
          // enough to say something specific; the generic pep list is
          // the floor for a brand-new hero, not the default for everyone.
          final personalized = HeroMemoryService.offlineInsight();
          final pep = personalized ??
              ChittiHeroVoice.heroPep(languageCode, seed: DateTime.now().day);
          return ChittiActionResult(
            text: '$job\n\n$pep',
            suggestions: const <String>[
              'Show incomplete tasks',
              'Today earnings',
            ],
          );
        case 'hero_wallet_balance':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.heroWalletSummary(),
            suggestions: const <String>[
              'Open Hero Wallet',
              'Today earnings',
            ],
          );

        // ── seller ─────────────────────────────────────────────────
        case 'hero_pending_work':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.heroPendingWorkSummary(),
            suggestions: const <String>[
              'My active job',
              "Today's earnings",
              'Go online',
            ],
          );
        case 'seller_shop_status':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.sellerShopStatusSummary(),
            suggestions: const <String>[
              'Open the shop',
              'Close the shop',
              'Pending orders',
            ],
          );
        case 'admin_pending_approvals':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.adminPendingApprovalsSummary(),
            suggestions: const <String>[
              'Hero approvals',
              'Seller approvals',
              "Today's orders",
            ],
          );
        case 'admin_today_activity':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.adminTodayActivitySummary(),
            suggestions: const <String>[
              'New orders',
              'Pending approvals',
              'Open enquiries',
            ],
          );
        case 'admin_open_bugs':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.adminOpenBugsSummary(),
            suggestions: const <String>[
              'Open bug reports',
              "Today's orders",
            ],
          );
        case 'admin_open_enquiries':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.adminOpenEnquiriesSummary(),
            suggestions: const <String>[
              'Open enquiries',
              'Pending approvals',
            ],
          );
        case 'search_order':
          return await _searchOrder(args);
        case 'search_customer':
          return await _searchCustomer(args);
        case 'audit_ui_sections':
          final report = await AdminAiAuditTools.auditUiSections();
          return ChittiActionResult(
            text: report,
            suggestions: const <String>[
              'Generate KYC report',
              'Check bug reports',
              'Database usage',
            ],
          );
        case 'run_ux_audit':
          final report = await AdminAiAuditTools.runUxAudit();
          return ChittiActionResult(
            text: report,
            suggestions: const <String>[
              'Open bug reports',
              'Audit UI sections',
            ],
          );
        case 'generate_kyc_report':
          return await _generateKycReport(args);
        case 'propose_write_action':
          return await _executeAdminWriteAction(args);
        case 'send_sms':
          return await _sendSms(args);
        case 'read_recent_sms':
          return await _readRecentSms(isTamil: languageCode == 'ta');
        case 'summarize_last_call':
          return await _summarizeLastCall(isTamil: languageCode == 'ta');
        case 'create_dev_task':
          return await _createDevTask(args, imageBytes: imageBytes);
        case 'propose_dev_plan':
          return await _proposeDevPlan(
            args,
            isTamil: languageCode == 'ta',
            imageBytes: imageBytes,
          );
        case 'check_dev_plan':
          return await _checkDevPlan(args, isTamil: languageCode == 'ta');
        case 'approve_dev_plan':
          return await _approveDevPlan(args, isTamil: languageCode == 'ta');
        case 'check_pr_status':
          return await _checkPrStatus(args, isTamil: languageCode == 'ta');
        case 'switch_active_project':
          return await _switchActiveProject(
            args,
            isTamil: languageCode == 'ta',
          );
        case 'get_project_status':
          return await _getProjectStatus(args, isTamil: languageCode == 'ta');
        case 'get_app_error_logs':
          return await _getAppErrorLogs(args, isTamil: languageCode == 'ta');
        case 'create_dev_task_from_error':
          return await _createDevTaskFromError(
            args,
            isTamil: languageCode == 'ta',
          );
        case 'rearrange_admin_layout':
          return await _rearrangeAdminLayout(
            args,
            isTamil: languageCode == 'ta',
          );
        case 'open_admin_browser':
          return await _openAdminBrowser(args, isTamil: languageCode == 'ta');
        case 'browse_admin_url':
          return await _browseAdminUrl(args, isTamil: languageCode == 'ta');
        case 'control_screen':
          return await _controlScreen(args, isTamil: languageCode == 'ta');
        case 'screen_step_approved':
          return await _resumeScreenLoop(args, isTamil: languageCode == 'ta');
        case 'google_search':
          return await _googleSearch(args, isTamil: languageCode == 'ta');
        case 'seller_pending_orders':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.sellerPendingOrdersSummary(),
            suggestions: const <String>[
              'Open dashboard',
              'Close the shop',
              'Today sales',
            ],
          );
        case 'seller_today_earnings':
          return ChittiActionResult(
            text: await ChittiRoleLookupService.sellerTodayEarningsSummary(),
            suggestions: const <String>[
              'Open Earnings',
              'Pending orders',
            ],
          );
        case 'seller_set_shop_open':
          return await _sellerSetShopOpen(args);
        case 'seller_set_item_availability':
          return _sellerSetItemAvailability(args);

        default:
          // check_and_update_app and analyze_screen_with_vision are
          // handled by the hosts themselves — the update flow needs the
          // host's own PWA/native branch, and vision needs image bytes.
          return const ChittiActionResult(
            success: false,
            text: 'This action needs to be handled by the app screen.',
          );
      }
    } catch (e, stack) {
      debugPrint('[ChittiActionExecutor] "$action" failed: $e\n$stack');
      return const ChittiActionResult(
        success: false,
        text: "That didn't go through just now. Please try again in a moment.",
      );
    }
  }

  static Future<ChittiActionResult> _saveShopMemory(
    Map<String, dynamic> args,
  ) async {
    final dimension = (args['dimension'] as String?)?.trim() ?? '';
    final insight = (args['insight'] as String?)?.trim() ?? '';
    if (dimension.isEmpty || insight.isEmpty || insight.length > 240) {
      return const ChittiActionResult(
        success: false,
        text: 'I need one short fact and its category to remember it.',
      );
    }
    await ChittiNeuralMemoryService.instance.record(
      dimension: dimension,
      insight: insight,
      tenantId: _memoryTenantId(),
    );
    // Keep the existing shop-insight store, and also connect the same
    // explicit fact to the bounded general memory + graph neighbourhood.
    // None of these stores accept secrets or raw transcripts.
    await ChittiPersistentMemoryService.instance.remember(
      category: dimension,
      value: insight,
      source: 'chitti_save_shop_memory',
    );
    await ChittiKnowledgeGraphService.instance.rememberEpisode(
      label: insight,
      description: '$dimension: $insight',
      type: 'memory',
    );
    return const ChittiActionResult(
      text: 'I saved that preference for this account.',
    );
  }

  static String _memoryTenantId() {
    try {
      return FirebaseAuth.instance.currentUser?.uid ?? 'anonymous';
    } catch (_) {
      return 'anonymous';
    }
  }

  static Future<ChittiActionResult> _saveWorkItem(
    Map<String, dynamic> args,
  ) async {
    final title = (args['title'] as String?)?.trim() ?? '';
    if (title.isEmpty || title.length > 160) {
      return const ChittiActionResult(
        success: false,
        text: 'Work title should be short so I can find it later.',
      );
    }
    final existing = await ChittiWorkHistoryService.instance.list(
      includeArchived: true,
    );
    final sameTitle = existing.where(
      (item) => item.title.toLowerCase() == title.toLowerCase(),
    );
    final id = sameTitle.isEmpty
        ? 'work_${DateTime.now().microsecondsSinceEpoch}'
        : sameTitle.first.id;
    var resumeRoute = (args['resumeRoute'] as String?)?.trim() ?? '';
    var resumeArgs = <String, dynamic>{};
    final rawResumeArgs = args['resumeArgs'];
    if (rawResumeArgs is Map) {
      resumeArgs = Map<String, dynamic>.from(rawResumeArgs);
    }
    if (!isRouteSafeToRestore(resumeRoute)) {
      resumeRoute = '';
      resumeArgs = <String, dynamic>{};
    }
    if (resumeRoute.isEmpty) {
      try {
        final breadcrumb = await PrefsCache.loadBreadcrumb();
        if (breadcrumb != null && isRouteSafeToRestore(breadcrumb.route)) {
          resumeRoute = breadcrumb.route;
          resumeArgs = breadcrumb.args ?? <String, dynamic>{};
        }
      } catch (_) {
        // Work saving must still succeed if breadcrumb storage is unavailable.
      }
    }
    await ChittiWorkHistoryService.instance.save(
      ChittiWorkItem(
        id: id,
        title: title,
        updatedAt: DateTime.now(),
        filePath: (args['filePath'] as String?)?.trim() ?? '',
        summary: (args['summary'] as String?)?.trim() ?? '',
        stage: (args['stage'] as String?)?.trim() ?? 'draft',
        appVariant: currentAppVariant,
        resumeRoute: resumeRoute,
        resumeArgs: resumeArgs,
      ),
    );
    return ChittiActionResult(
      text: 'Saved “$title”. I can resume this work after a restart.',
      suggestions: const <String>['Show work history', 'Continue this work'],
    );
  }

  static Future<ChittiActionResult> _listWorkHistory() async {
    final items = await ChittiWorkHistoryService.instance.list();
    if (items.isEmpty) {
      return const ChittiActionResult(text: 'No saved work items yet.');
    }
    final lines = items.take(8).map((item) {
      final stage = item.stage.isEmpty ? 'draft' : item.stage;
      return '• ${item.title} — $stage';
    }).join('\n');
    return ChittiActionResult(
      text: 'Saved work history:\n$lines',
      suggestions: <String>[items.first.title, 'Continue ${items.first.title}'],
    );
  }

  static Future<ChittiActionResult> _renameWorkItem(
    Map<String, dynamic> args,
  ) async {
    final current = (args['current_title'] as String?)?.trim() ?? '';
    final next = (args['new_title'] as String?)?.trim() ?? '';
    if (current.isEmpty || next.isEmpty || next.length > 160) {
      return const ChittiActionResult(
        success: false,
        text: 'Tell me the current work name and the new short name.',
      );
    }
    final items = await ChittiWorkHistoryService.instance.list(
      includeArchived: true,
    );
    final match = items.where(
      (item) => item.title.toLowerCase() == current.toLowerCase(),
    );
    if (match.isEmpty) {
      return ChittiActionResult(
        success: false,
        text: 'I could not find “$current”.',
      );
    }
    await ChittiWorkHistoryService.instance.rename(match.first.id, next);
    return ChittiActionResult(text: 'Renamed “$current” to “$next”.');
  }

  static Future<ChittiActionResult> _archiveWorkItem(
    Map<String, dynamic> args,
  ) async {
    final title = (args['title'] as String?)?.trim() ?? '';
    if (title.isEmpty) {
      return const ChittiActionResult(
        success: false,
        text: 'Tell me which saved work should be archived.',
      );
    }
    final items = await ChittiWorkHistoryService.instance.list(
      includeArchived: true,
    );
    final match = items.where(
      (item) => item.title.toLowerCase() == title.toLowerCase(),
    );
    if (match.isEmpty) {
      return ChittiActionResult(
        success: false,
        text: 'I could not find “$title”.',
      );
    }
    await ChittiWorkHistoryService.instance.archive(match.first.id);
    return ChittiActionResult(
      text: 'Archived “$title”. It is still saved and can be restored later.',
    );
  }

  static ChittiActionResult _shareWorkItem(Map<String, dynamic> args) {
    final title = (args['title'] as String?)?.trim() ?? 'saved work';
    final section = chittiSectionByKey('work_history', currentAppVariant);
    return ChittiActionResult(
      text: 'I opened the share flow for “$title”. Review it and choose '
          'WhatsApp or another app before sending.',
      openScreen: section?.builder,
      openScreenLabel: section?.label,
    );
  }

  // ── handlers ──────────────────────────────────────────────────────

  // FIX (Sep 7 2026 audit): this used to be shadowed by a duplicate
  // `case 'system_perform_action':` further down (Dart always runs the
  // FIRST matching case, so the second one — _executeSystemPerformAction
  // — was truly dead code, never executed despite looking like the more
  // careful implementation). Merged the two: kept this one's
  // Accessibility-permission gate (the dead one had none, so it would
  // have called into the bridge without ever checking permission was
  // granted), and pulled in the dead one's two real improvements —
  // empty-targetText validation before click/launch_app, and correctly
  // reporting `success: false` on failure.
  //
  // That second part matters beyond just "nicer text": ChittiActionResult
  // .success defaults to true, and this method never overrode it on a
  // failure branch — so a failed click/type/scroll here would have read
  // as a SUCCESS to anything checking .success, which is exactly the
  // signal ChittiTaskChain's "stop on first failure" rule depends on.
  static Future<ChittiActionResult> _executeSystemAction(
    Map<String, dynamic> args, {
    required BuildContext context,
  }) async {
    final bridge = ChittiAccessibilityBridge.instance;
    final isGranted = await bridge.isPermissionGranted();
    if (!isGranted) {
      await bridge.openSettings();
      return const ChittiActionResult(
        success: false,
        text:
            'Accessibility permission is required for system control. Opening settings...',
        spokenTextOverride:
            'Accessibility permission is required. Please enable it in settings.',
      );
    }

    final actionType =
        (args['actionType'] as String?)?.toLowerCase().trim() ?? '';
    final targetText = (args['targetText'] as String?)?.trim() ?? '';
    final inputValue =
        ((args['inputValue'] ?? args['text']) as String?)?.trim() ?? '';
    final scrollDirection =
        (args['scrollDirection'] as String?)?.toLowerCase().trim() ?? 'down';

    switch (actionType) {
      case 'click':
        if (targetText.isEmpty) {
          return const ChittiActionResult(
            success: false,
            text: 'What element should I click?',
          );
        }
        final ok = await bridge.clickElement(targetText);
        final feedback =
            ok ? 'Clicked $targetText' : 'Could not find $targetText to click';
        return ChittiActionResult(
          success: ok,
          text: feedback,
          spokenTextOverride: feedback,
        );
      case 'type':
        final ok = await bridge.inputText(targetText, inputValue);
        final feedback = ok
            ? 'Typed $inputValue in $targetText'
            : 'Could not find input field $targetText';
        return ChittiActionResult(
          success: ok,
          text: feedback,
          spokenTextOverride: feedback,
        );
      case 'scroll':
        final ok = await bridge.scroll(scrollDirection);
        final feedback = ok ? 'Scrolled $scrollDirection' : 'Could not scroll';
        return ChittiActionResult(
          success: ok,
          text: feedback,
          spokenTextOverride: feedback,
        );
      case 'go_back':
        // Prefer the Flutter app's own route stack. This returns to the last
        // customer screen in both Tamil and English voice flows, instead of
        // asking the native accessibility bridge to guess which app state to
        // leave. Native back remains the fallback for system-owned screens.
        final navigator = Navigator.of(context, rootNavigator: true);
        final bool ok;
        if (navigator.canPop()) {
          navigator.pop();
          ok = true;
        } else {
          ok = await bridge.goBack();
        }
        final feedback = ok ? 'Went back' : 'Could not go back';
        return ChittiActionResult(
          success: ok,
          text: feedback,
          spokenTextOverride: feedback,
        );
      case 'go_home':
        final ok = await bridge.goHome();
        final feedback = ok ? 'Went home' : 'Could not go home';
        return ChittiActionResult(
          success: ok,
          text: feedback,
          spokenTextOverride: feedback,
        );
      case 'read_screen':
        final screenText = await bridge.readScreen();
        return ChittiActionResult(
          text: 'Screen contents:\n$screenText',
          spokenTextOverride: 'I have read the screen contents for you.',
        );
      case 'launch_app':
        if (targetText.isEmpty) {
          return const ChittiActionResult(
            success: false,
            text: 'Which app should I open?',
          );
        }
        final ok = await bridge.launchApp(targetText);
        final feedback =
            ok ? 'Opened $targetText' : 'Could not open $targetText';
        return ChittiActionResult(
          success: ok,
          text: feedback,
          spokenTextOverride: feedback,
        );
      default:
        final feedback = 'Unknown action type: $actionType';
        return ChittiActionResult(
          success: false,
          text: feedback,
          spokenTextOverride: feedback,
        );
    }
  }

  static ChittiActionResult _navigate(Map<String, dynamic> args) {
    final section = chittiSectionByKey(
      args['section'] as String?,
      currentAppVariant,
    );
    if (section == null) {
      // A hallucinated or wrong-variant key. Saying so beats pushing
      // something arbitrary and leaving the user on a screen they did
      // not ask for.
      return const ChittiActionResult(
        text: "I couldn't find that section. Tell me what you want to do and "
            "I'll take you to the right place.",
        suggestions: <String>['Order food', 'Book a ride', 'My orders'],
      );
    }
    if (currentAppVariant == 'admin' &&
        !(navigatorKey.currentState?.canPop() ?? false)) {
      final tabIndex = switch (section.key) {
        'admin_home' => AdminShellNav.overviewTabIndex,
        'admin_service_requests' => AdminShellNav.servicesTabIndex,
        'admin_ai_settings' => AdminShellNav.chittiAiTabIndex,
        'chitti_dev_monitor' => AdminShellNav.devTabIndex,
        'admin_ai_dev_studio' => AdminShellNav.aiStudioTabIndex,
        'admin_web_tabs' => AdminShellNav.webTabIndex,
        'admin_claude_dev_tabs' => AdminShellNav.claudeTabIndex,
        'admin_call_testing_hub' => AdminShellNav.callsTabIndex,
        _ => null,
      };
      if (tabIndex != null) {
        AdminShellNav.openTab(tabIndex);
        return ChittiActionResult(
          text: 'Switched to ${section.label}.',
          suggestions: const ['Show me something else', 'Go back'],
        );
      }
    }
    return ChittiActionResult(
      text: 'Sure! Opening ${section.label} for you now.',
      suggestions: const ['Show me something else', 'Go back to chat'],
      openScreen: section.builder,
      openScreenLabel: section.label,
    );
  }

  static Future<ChittiActionResult> _navigateBack() async {
    final navigator = navigatorKey.currentState;
    if (navigator?.canPop() ?? false) {
      navigator!.pop();
      return const ChittiActionResult(
        text: 'Going back to the previous screen.',
      );
    }
    if (currentAppVariant == 'admin' && AdminShellNav.goBackTab()) {
      return const ChittiActionResult(
        text: 'Going back to the previous tab.',
      );
    }
    final didGoBack = await ChittiAccessibilityBridge.instance.goBack();
    return ChittiActionResult(
      success: didGoBack,
      text: didGoBack
          ? 'Going back to the previous screen.'
          : 'There is no previous screen to go back to.',
    );
  }

  static Future<ChittiActionResult> _bookTransport(
    Map<String, dynamic> args,
  ) async {
    final service = _voiceServiceFromKey(args['service'] as String?);
    if (service == null) {
      return const ChittiActionResult(
        text: 'Which service — bike, auto, or cab?',
        suggestions: <String>['Bike', 'Auto', 'Cab'],
      );
    }

    final destinationRaw = (args['destination'] as String?)?.trim();
    final intent = VoiceBookingIntent(
      service: service,
      destinationQuery: (destinationRaw != null && destinationRaw.isNotEmpty)
          ? destinationRaw
          : null,
    );

    // SOS has its own KYC gate on its own screen — never pre-fill or
    // pre-empt it, just open it.
    if (service == VoiceService.sos) {
      return ChittiActionResult(
        text: "I've opened SOS for you — please confirm there so we can get "
            'you help right away.',
        openScreen: (_) => const SosScreen(),
        openScreenLabel: 'Safety / SOS',
      );
    }

    // Only ever PRE-FILLS. The customer still taps Confirm on the
    // booking screen — Chitti has never dispatched a ride by itself and
    // this does not change that.
    if (intent.destinationQuery == null) {
      return ChittiActionResult(
        text: "I've got it! Setting up your ${intent.displayName} booking now "
            '— review the details and press Confirm to book your Hero.',
        suggestions: const [
          'Change destination',
          'Cancel this booking',
          'Ask something else',
        ],
        openScreen: (_) =>
            BikeBookingScreen(initialCategory: intent.categoryKey),
        openScreenLabel: intent.displayName,
      );
    }

    final resolved = await _voiceIntent.resolve(intent);
    return ChittiActionResult(
      text: "I've got it! Setting up your ${intent.displayName} booking now — "
          'review the details and press Confirm to book your Hero.',
      suggestions: const [
        'Change destination',
        'Cancel this booking',
        'Ask something else',
      ],
      openScreen: (_) => BikeBookingScreen(
        initialCategory: intent.categoryKey,
        initialDropLocation: resolved.destination,
      ),
      openScreenLabel: intent.displayName,
    );
  }

  static ChittiActionResult _addToGroceryList(Map<String, dynamic> args) {
    final item = (args['item'] as String?)?.trim() ?? '';
    if (item.isEmpty) {
      return const ChittiActionResult(
        text: 'What should I add to your list?',
        suggestions: <String>['Milk', 'Rice', 'Vegetables'],
      );
    }
    final quantity = (args['quantity'] as String?)?.trim();
    GroceryAiNotesService.instance.addItem(item, quantity: quantity);
    final label =
        (quantity != null && quantity.isNotEmpty) ? '$quantity $item' : item;
    return ChittiActionResult(
      text: 'Added "$label" to your grocery list — open Grocery Order to '
          'review and submit.',
      suggestions: const ['Open Grocery Order', 'Add another item'],
    );
  }

  static Future<ChittiActionResult> _createServiceRequest(
    Map<String, dynamic> args,
    BuildContext context,
  ) async {
    // Runs the SAME ServiceRequestService.createServiceRequest() path
    // the booking forms use, so hero broadcast, admin alerting and the
    // usage-fee flush behave identically whether the order came from a
    // form or from Chitti.
    if (!await requireRealAuth(
      context,
      reason: 'Sign in and I will place this order for you right away',
    )) {
      return const ChittiActionResult(
        text: 'No problem — sign in whenever you are ready and I will place '
            'it for you.',
        suggestions: <String>['Sign in now', 'Show me the menu first'],
      );
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const ChittiActionResult(
        text: 'Please sign in first — I need an account to place the order '
            'under.',
        suggestions: <String>['Sign in now', 'Ask something else'],
      );
    }

    final requestType = (args['request_type'] as String?)?.trim();
    final items = (args['items'] as String?)?.trim() ?? '';
    if (requestType == null || requestType.isEmpty || items.isEmpty) {
      return const ChittiActionResult(
        text:
            "I didn't catch what to order. Tell me the item and I'll place it.",
        suggestions: <String>['Order food', 'Order groceries', 'Book a Hero'],
      );
    }

    final phone = await AuthService().resolveCustomerPhone(user);
    final details = <String, dynamic>{
      'items': items,
      'placedByAi': true,
      if ((args['vendor'] as String?)?.trim().isNotEmpty ?? false)
        'hotelName': (args['vendor'] as String).trim(),
      if ((args['address'] as String?)?.trim().isNotEmpty ?? false)
        'dropAddress': (args['address'] as String).trim(),
      if ((args['note'] as String?)?.trim().isNotEmpty ?? false)
        'note': (args['note'] as String).trim(),
    };

    await ServiceRequestService().createServiceRequest(
      requestType: requestType,
      customerId: user.uid,
      customerName: user.displayName?.trim().isNotEmpty ?? false
          ? user.displayName!.trim()
          : 'Customer',
      customerPhone: phone,
      details: details,
    );

    return ChittiActionResult(
      text: 'Done — your ${requestTypeLabel(requestType)} is placed and sent '
          'to nearby Heroes. You can track it under Booking Status.',
      suggestions: const ['Track my order', 'Order something else'],
    );
  }

  /// "Same as last time."
  ///
  /// Resolves into a create_service_request that STILL needs a yes —
  /// repeating an order spends real money, and "same as last time" is
  /// exactly the phrase people use when they are not looking closely.
  /// Naming the order back to them before charging for it is the point.
  static ChittiActionResult _repeatLastOrder() {
    final last = ChittiOrderMemoryService.mostRecentEntry();
    if (last == null) {
      return const ChittiActionResult(
        text: "I don't have a previous order saved yet. Tell me what you want "
            "and I'll place it.",
        suggestions: <String>['Order food', 'Order groceries', 'Book a ride'],
      );
    }
    final service = (last['service'] as String?)?.trim() ?? '';
    final summary = (last['summary'] as String?)?.trim() ?? '';
    if (summary.isEmpty) {
      return const ChittiActionResult(
        text: "I couldn't read your last order clearly. Tell me what you want "
            'and I will place it.',
        suggestions: <String>['Order food', 'Order groceries', 'My orders'],
      );
    }

    // Transport is not a service_request — send those back through the
    // booking screen instead of inventing an order document.
    final voiceService = _voiceServiceFromKey(service.toLowerCase());
    if (voiceService != null) {
      return ChittiActionResult(
        pendingConfirmAction: <String, dynamic>{
          'action': 'book_transport',
          'service': service.toLowerCase(),
          if (summary.isNotEmpty) 'destination': summary,
        },
      );
    }

    return ChittiActionResult(
      pendingConfirmAction: <String, dynamic>{
        'action': 'create_service_request',
        'request_type': _requestTypeForService(service),
        'items': summary,
      },
    );
  }

  static Future<ChittiActionResult> _cancelOrder(
    Map<String, dynamic> args,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      return const ChittiActionResult(
        text: "You don't seem to be signed in, so I can't cancel anything.",
        suggestions: <String>['Sign in now'],
      );
    }

    // Only ever cancels a request that is still WAITING for a hero.
    // Once a hero has accepted, they are already on their way and this
    // is no longer Chitti's call to make — see
    // ServiceRequestService.cancelServiceRequest's own accept-race
    // notes. Silently cancelling an accepted job would strand a hero
    // mid-trip, which is exactly the kind of damage a chat command
    // should not be able to do.
    final snap = await FirebaseFirestore.instance
        .collection('service_requests')
        .where('customerId', isEqualTo: uid)
        .limit(20)
        .get();

    final cancellable = snap.docs
        .where((d) => (d.data()['status'] as String?) == 'pending')
        .toList()
      ..sort((a, b) {
        final at = (a.data()['createdAt'] as Timestamp?)?.toDate();
        final bt = (b.data()['createdAt'] as Timestamp?)?.toDate();
        if (at == null || bt == null) return 0;
        return bt.compareTo(at);
      });

    if (cancellable.isEmpty) {
      return const ChittiActionResult(
        text: 'I could not find an order that can still be cancelled. If a '
            'Hero has already accepted, please call them from the tracking '
            'screen.',
        suggestions: <String>['Track my order', 'My orders'],
      );
    }

    final target = cancellable.first;
    await ServiceRequestService().cancelServiceRequest(
      target.id,
      reason: (args['reason'] as String?)?.trim(),
    );
    return const ChittiActionResult(
      text: 'Cancelled — that order will not be sent to any Hero.',
      suggestions: <String>['Order something else', 'My orders'],
    );
  }

  static Future<ChittiActionResult> _reportBug(
    Map<String, dynamic> args,
  ) async {
    final summary = (args['summary'] as String?)?.trim() ?? '';
    final details = (args['details'] as String?)?.trim() ?? '';
    if (summary.isEmpty && details.isEmpty) return const ChittiActionResult();

    final user = FirebaseAuth.instance.currentUser;
    // app_bug_reports is isRealUser()-gated: a report under an anonymous
    // uid gives admin nobody to follow up with, and the rules would
    // reject the write anyway.
    if (user == null || user.isAnonymous) {
      return const ChittiActionResult(
        text: 'Noted. Sign in whenever you like and I will pass this to the '
            'team.',
        suggestions: <String>['Sign in now', 'Ask something else'],
      );
    }

    var appVersion = 'unknown';
    try {
      final info = await PackageInfo.fromPlatform();
      appVersion = '${info.version}+${info.buildNumber}';
    } catch (_) {
      // Version is a nice-to-have; never block a report on it.
    }

    await FirebaseFirestore.instance.collection('app_bug_reports').add({
      'summary': summary.isEmpty ? details : summary,
      'details': details,
      'screen': (args['screen'] as String?)?.trim() ?? '',
      'severity': (args['severity'] as String?)?.trim() ?? 'medium',
      'source': 'ai_agent',
      'app': currentAppVariant,
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'appVersion': appVersion,
      'reportedBy': user.uid,
      'reporterName': user.displayName ?? '',
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });

    return const ChittiActionResult(
      text: "Reported — I've sent this to the team with your app details "
          'attached. Thanks for flagging it.',
      suggestions: <String>['Report something else', 'Ask something else'],
    );
  }

  static Future<ChittiActionResult> _setLanguage(
    Map<String, dynamic> args,
    BuildContext context,
  ) async {
    final code = (args['language'] as String?)?.trim() ?? '';
    if (code.isEmpty) return const ChittiActionResult();
    try {
      await context.read<LocalizationService>().setLanguage(code);
    } catch (e) {
      debugPrint('[ChittiActionExecutor] setLanguage failed: $e');
      return const ChittiActionResult(
        success: false,
        text: "I couldn't switch the language — you can change it from "
            'Settings.',
        suggestions: <String>['Open Settings'],
      );
    }
    return ChittiActionResult(text: _languageConfirmation(code));
  }

  static ChittiActionResult _shareReferral() {
    // Opens the existing Invite Friends screen rather than building a
    // share sheet here: that screen already generates and caches the
    // referral code on users/{uid}.referralCode. A second code path
    // could hand out a code that does not match the one the screen
    // shows, and a mismatched referral code is money.
    final section = chittiSectionByKey('invite_friends', currentAppVariant);
    return ChittiActionResult(
      text: 'Here you go — your invite link and code are on this screen, ready '
          'to share.',
      openScreen: section?.builder,
      openScreenLabel: section?.label,
    );
  }

  /// Hands a task off to another app — opens it ready, never touches it.
  ///
  /// This is the Play-Store-safe stand-in for "control the whole phone"
  /// (Nizam, Aug 29 2026): url_launcher intents only, the same technique
  /// already shipping in car_wash_screen.dart / biriyani_menu_screen.dart
  /// / sos_screen.dart. No Accessibility Service, no reading another
  /// app's screen, no tapping anything on Chitti's behalf — the user
  /// still presses Send/Call themselves.
  static Future<ChittiActionResult> _openExternalApp(
    Map<String, dynamic> args,
  ) async {
    final target = (args['target'] as String?)?.trim();
    switch (target) {
      case 'whatsapp':
        final phone =
            (args['phone'] as String?)?.replaceAll(RegExp(r'[^\d+]'), '');
        if (phone == null || phone.isEmpty) {
          return const ChittiActionResult(
            text: 'What number should I open WhatsApp to?',
          );
        }
        final message = (args['message'] as String?)?.trim() ?? '';
        final uri = Uri.parse(
          'https://wa.me/${phone.replaceAll('+', '')}'
          '${message.isNotEmpty ? '?text=${Uri.encodeComponent(message)}' : ''}',
        );
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return const ChittiActionResult(
            success: false,
            text: 'Could not open WhatsApp.',
          );
        }
        return const ChittiActionResult(
          text: 'Opened WhatsApp with your message ready — just hit send.',
        );

      case 'maps':
        final destination = (args['destination'] as String?)?.trim();
        if (destination == null || destination.isEmpty) {
          return const ChittiActionResult(
            text: 'Where do you want directions to?',
          );
        }
        final uri = Uri.parse(
          'https://www.google.com/maps/dir/?api=1'
          '&destination=${Uri.encodeComponent(destination)}',
        );
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return const ChittiActionResult(
            success: false,
            text: 'Could not open Maps.',
          );
        }
        return ChittiActionResult(
          text: 'Opened Maps with directions to $destination.',
        );

      case 'call':
        var phone =
            (args['phone'] as String?)?.replaceAll(RegExp(r'[^\d+]'), '') ?? '';
        final contactName = (args['contactName'] as String?)?.trim();
        if (phone.isEmpty && contactName != null && contactName.isNotEmpty) {
          final granted =
              await FlutterContacts.requestPermission(readonly: true);
          if (!granted) {
            return const ChittiActionResult(
              success: false,
              text: 'Allow Contacts access so I can find that person.',
            );
          }
          final contacts =
              await FlutterContacts.getContacts(withProperties: true);
          final matches = ChittiContactResolver.rank(contacts, contactName);
          if (matches.isEmpty) {
            return ChittiActionResult(
              success: false,
              text: 'I could not find a contact matching "$contactName".',
            );
          }
          if (matches.length > 1) {
            final names = matches.take(3).map((c) => c.displayName).join(', ');
            return ChittiActionResult(
              success: false,
              text:
                  'I found more than one match: $names. Which one should I call?',
            );
          }
          phone = matches.first.phones.first.number
              .replaceAll(RegExp(r'[^\d+]'), '');
        }
        final uri =
            phone.isNotEmpty ? Uri.parse('tel:$phone') : Uri.parse('tel:');
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return const ChittiActionResult(
            success: false,
            text: 'Could not open the dialer.',
          );
        }
        return ChittiActionResult(
          text: phone.isNotEmpty
              ? 'Opened the dialer for $phone — just tap call.'
              : 'Opened the phone dialer.',
        );

      default:
        return const ChittiActionResult(
          text: 'Should I open WhatsApp, Maps, or the dialer?',
          suggestions: <String>['WhatsApp', 'Maps', 'Call'],
        );
    }
  }

  static Future<ChittiActionResult> _sendWhatsApp(
    Map<String, dynamic> args,
  ) async {
    final phone =
        (args['phone'] as String?)?.replaceAll(RegExp(r'[^\d+]'), '') ?? '';
    final message = (args['message'] as String?)?.trim() ?? '';
    if (phone.isEmpty || message.isEmpty) {
      return const ChittiActionResult(
        success: false,
        text: 'I need both the recipient number and the message.',
      );
    }
    final bridge = ChittiAccessibilityBridge.instance;
    if (!await bridge.isPermissionGranted()) {
      await bridge.openSettings();
      return const ChittiActionResult(
        success: false,
        text:
            'Enable Accessibility permission before I send the WhatsApp message.',
      );
    }
    final uri = Uri.parse(
      'https://wa.me/${phone.replaceAll('+', '')}?text=${Uri.encodeComponent(message)}',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      return const ChittiActionResult(
        success: false,
        text: 'Could not open WhatsApp.',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    if (!await bridge.isWhatsAppActive()) {
      return const ChittiActionResult(
        success: false,
        text:
            'WhatsApp did not become the active app, so I did not send the message.',
      );
    }
    final sent = await bridge.clickElement('Send') ||
        await bridge.clickElement('SEND') ||
        await bridge.clickElement('Send message');
    return ChittiActionResult(
      success: sent,
      text: sent
          ? 'WhatsApp message sent successfully.'
          : 'The WhatsApp chat opened, but the Send button was not confirmed.',
    );
  }

  static Future<ChittiActionResult> _heroSetOnline(
    Map<String, dynamic> args,
  ) async {
    final online = args['online'] as bool?;
    if (online == null) {
      return const ChittiActionResult(
        text: 'Do you want to go online or offline?',
        suggestions: <String>['Go online', 'Go offline'],
      );
    }
    final handler = ChittiHostBridge.heroOnlineHandler;
    if (handler == null) {
      // The home screen owns the real flow (location fix, radar entry,
      // ping listeners). Without it mounted there is nothing safe to
      // call — so send them there and say so plainly rather than
      // writing a flag that would make them look online to dispatch
      // while receiving nothing.
      final section = chittiSectionByKey('hero_earnings', currentAppVariant);
      return ChittiActionResult(
        text: 'Open your Hero home screen and I can flip that for you there — '
            'going online needs your location active.',
        openScreen: section?.builder,
        openScreenLabel: section?.label,
      );
    }
    return ChittiActionResult(text: await handler(online));
  }

  static Future<ChittiActionResult> _sellerSetShopOpen(
    Map<String, dynamic> args,
  ) async {
    final open = args['open'] as bool?;
    if (open == null) {
      return const ChittiActionResult(
        text: 'Should I open the shop or close it?',
        suggestions: <String>['Open the shop', 'Close the shop'],
      );
    }
    final handler = ChittiHostBridge.sellerShopOpenHandler;
    if (handler == null) {
      final section = chittiSectionByKey('seller_dashboard', currentAppVariant);
      return ChittiActionResult(
        text: 'Open your dashboard and I can switch that for you there.',
        openScreen: section?.builder,
        openScreenLabel: section?.label,
      );
    }
    return ChittiActionResult(text: await handler(open));
  }

  static ChittiActionResult _sellerSetItemAvailability(
    Map<String, dynamic> args,
  ) {
    // Deliberately NOT implemented as a write yet.
    //
    // Marking an item sold out means finding the right document in the
    // seller's menu from a free-text name the model produced. Fuzzy
    // name matching against a live menu is exactly where a confident
    // wrong match does real damage — the wrong dish silently disappears
    // from a busy kitchen's menu and nobody notices until orders stop.
    // Until there is a proper item lookup to match against, the honest
    // behaviour is to take them to the menu, not to guess.
    final item = (args['item'] as String?)?.trim() ?? 'that item';
    final available = args['available'] as bool? ?? false;
    final section = chittiSectionByKey('seller_dashboard', currentAppVariant);
    return ChittiActionResult(
      text: available
          ? 'Opening your menu — switch "$item" back on there and it will show '
              'to customers again.'
          : 'Opening your menu — mark "$item" sold out there so I do not '
              'change the wrong dish.',
      suggestions: const <String>['Show pending orders', 'Close the shop'],
      openScreen: section?.builder,
      openScreenLabel: section?.label,
    );
  }

  // ── helpers ───────────────────────────────────────────────────────

  /// Shared by both hosts' confirmation text, so the preview a customer
  /// approves and the reply they get afterwards use the same words.
  static String requestTypeLabel(String? type) => switch (type) {
        'custom_food_order' => 'food order',
        'grocery_order' => 'grocery order',
        'hero_booking' => 'hero booking',
        _ => 'order',
      };

  static String _requestTypeForService(String service) {
    final s = service.toLowerCase();
    if (s.contains('food') || s.contains('hotel')) return 'custom_food_order';
    if (s.contains('grocer') || s.contains('dmart')) return 'grocery_order';
    if (s.contains('hero') || s.contains('errand')) return 'hero_booking';
    return 'custom_order';
  }

  static String _languageConfirmation(String code) => switch (code) {
        'ta' => 'சரிங்க பாஸ், இனிமே தமிழ்ல பேசுவோம்.',
        'hi' => 'ठीक है, अब मैं हिंदी में बात करूँगा।',
        'ml' => 'ശരി, ഇനി മലയാളത്തിൽ സംസാരിക്കാം.',
        _ => "Done — I'll speak in English from now on.",
      };

  static VoiceService? _voiceServiceFromKey(String? key) => switch (key) {
        'bike' => VoiceService.bike,
        'auto' => VoiceService.auto,
        'cab' => VoiceService.cab,
        'parcel' => VoiceService.parcel,
        'mini_truck' => VoiceService.miniTruck,
        'lorry' => VoiceService.lorry,
        'sos' => VoiceService.sos,
        _ => null,
      };

  /// Appends Chitti's word for the Hero, but only once the work is
  /// actually done.
  ///
  /// Said while the customer is still waiting it reads as the app
  /// making excuses for a delay; said before booking it is a sales
  /// pitch. Only after completion is there a real person to be
  /// grateful to — which is why the moment is derived from the status
  /// text rather than assumed.
  static String _withHeroWord(String statusText, String languageCode) {
    final moment = _momentFrom(statusText);
    if (!ChittiHeroVoice.isGoodMomentToAdvocate(moment)) return statusText;
    final word = ChittiHeroVoice.advocateForHero(
      languageCode,
      moment: moment,
      seed: DateTime.now().day,
    );
    return word == null ? statusText : '$statusText\n\n$word';
  }

  static HeroMoment _momentFrom(String statusText) {
    final t = statusText.toLowerCase();
    if (t.contains('delivered') ||
        t.contains('completed') ||
        t.contains('finished')) {
      return HeroMoment.completed;
    }
    if (t.contains('on the way') ||
        t.contains('on his way') ||
        t.contains('arriving') ||
        t.contains('picked up')) {
      return HeroMoment.onTheWay;
    }
    return HeroMoment.idle;
  }

  static Future<ChittiActionResult> _searchOrder(
    Map<String, dynamic> args,
  ) async {
    final query = (args['query'] as String? ?? '').trim();
    if (query.isEmpty) {
      return const ChittiActionResult(
        text: 'Please provide an order or ride ID to search.',
      );
    }

    try {
      final reqDoc = await FirebaseFirestore.instance
          .collection('service_requests')
          .doc(query)
          .get();
      if (reqDoc.exists) {
        final data = reqDoc.data() ?? {};
        final type = data['requestType'] as String? ??
            data['request_type'] as String? ??
            'hero_booking';
        return ChittiActionResult(
          text: 'Found order $query ($type). Opening details page...',
          openScreen: (ctx) =>
              ServiceRequestTrackingScreen(requestId: query, requestType: type),
          openScreenLabel: 'ServiceRequestTrackingScreen',
        );
      }

      final rideDoc =
          await FirebaseFirestore.instance.collection('rides').doc(query).get();
      if (rideDoc.exists) {
        return ChittiActionResult(
          text: 'Found ride $query. Opening details page...',
          openScreen: (ctx) => AdminRideTrackingDetailScreen(rideId: query),
          openScreenLabel: 'AdminRideTrackingDetailScreen',
        );
      }

      final reqSearch = await FirebaseFirestore.instance
          .collection('service_requests')
          .where('customerId', isEqualTo: query)
          .limit(1)
          .get();
      if (reqSearch.docs.isNotEmpty) {
        final id = reqSearch.docs.first.id;
        final data = reqSearch.docs.first.data() as Map<String, dynamic>? ?? {};
        final type = data['requestType'] as String? ??
            data['request_type'] as String? ??
            'hero_booking';
        return ChittiActionResult(
          text: 'Found order $id for customer $query. Opening details...',
          openScreen: (ctx) =>
              ServiceRequestTrackingScreen(requestId: id, requestType: type),
          openScreenLabel: 'ServiceRequestTrackingScreen',
        );
      }

      final rideSearch = await FirebaseFirestore.instance
          .collection('rides')
          .where('customerId', isEqualTo: query)
          .limit(1)
          .get();
      if (rideSearch.docs.isNotEmpty) {
        final id = rideSearch.docs.first.id;
        return ChittiActionResult(
          text: 'Found ride $id for customer $query. Opening details...',
          openScreen: (ctx) => AdminRideTrackingDetailScreen(rideId: id),
          openScreenLabel: 'AdminRideTrackingDetailScreen',
        );
      }

      return ChittiActionResult(
        text:
            "Sorry boss, I couldn't find any order or ride matching '$query'.",
      );
    } catch (e) {
      return ChittiActionResult(
        text: 'Error during search: $e',
      );
    }
  }

  static Future<ChittiActionResult> _searchCustomer(
    Map<String, dynamic> args,
  ) async {
    final query = (args['query'] as String? ?? '').trim();
    if (query.isEmpty) {
      return const ChittiActionResult(
        text: 'Please provide a customer name or phone to search.',
      );
    }

    try {
      QuerySnapshot userSnap;
      if (RegExp(r'^\d+$').hasMatch(query)) {
        userSnap = await FirebaseFirestore.instance
            .collection('users')
            .where('phone', isEqualTo: query)
            .limit(1)
            .get();
      } else {
        userSnap = await FirebaseFirestore.instance
            .collection('users')
            .where('name', isEqualTo: query)
            .limit(1)
            .get();
      }

      if (userSnap.docs.isEmpty) {
        final heroSnap = await FirebaseFirestore.instance
            .collection('heroes')
            .where('name', isEqualTo: query)
            .limit(1)
            .get();

        if (heroSnap.docs.isNotEmpty) {
          final h = heroSnap.docs.first.data() as Map<String, dynamic>? ?? {};
          final phone = h['phone'] ?? 'N/A';
          final city = h['city'] ?? 'Erode';
          final approval = h['approvalStatus'] ?? 'pending';
          return ChittiActionResult(
            text:
                "Found Hero Captain: ${h['name']}\nPhone: $phone\nCity: $city\nStatus: $approval",
            suggestions: const ['Hero approvals', 'Approved heroes'],
          );
        }

        return ChittiActionResult(
          text: "I couldn't find any user or captain matching '$query'.",
        );
      }

      final u = userSnap.docs.first.data() as Map<String, dynamic>? ?? {};
      final name = u['name'] ?? 'N/A';
      final phone = u['phone'] ?? 'N/A';
      final city = u['city'] ?? 'Erode';
      final wallet = u['walletBalance'] ?? 0.0;
      final role = u['role'] ?? 'customer';

      return ChittiActionResult(
        text:
            'Found profile details:\nName: $name\nPhone: $phone\nCity: $city\nRole: $role\nWallet Balance: ₹$wallet',
        suggestions: const ["Today's orders", 'New orders'],
      );
    } catch (e) {
      return ChittiActionResult(
        text: 'Error searching user: $e',
      );
    }
  }

  static Future<ChittiActionResult> _generateKycReport(
    Map<String, dynamic> args,
  ) async {
    final type = args['type'] as String?;
    final targetUid = args['targetUid'] as String?;
    final result = switch (type) {
      'seller' =>
        await AdminAiAuditTools.generateSellerKycReport(targetUid: targetUid),
      'sos' =>
        await AdminAiAuditTools.generateSosKycReport(targetUid: targetUid),
      _ => await AdminAiAuditTools.generateHeroKycReport(targetUid: targetUid),
    };
    if (result == null) {
      return ChittiActionResult(
        text: 'No pending ${type ?? 'hero'} KYC submissions found.',
        suggestions: const <String>[
          'Hero approvals',
          'Seller approvals',
          'SOS KYC',
        ],
      );
    }

    var reportText = result.reportText;
    final visionInputs = result.visionInputs;
    if (visionInputs != null) {
      try {
        final apiKey = await GuruAdminApiService().resolveApiKey();
        final vision = await AdminKycVisionService.crossCheck(
          apiKey: apiKey,
          aadhaarNumber: visionInputs.aadhaarNumber,
          aadhaarDocUrl: visionInputs.aadhaarDocUrl,
          panNumber: visionInputs.panNumber,
          panDocUrl: visionInputs.panDocUrl,
          licenseNumber: visionInputs.licenseNumber,
          licenseDocUrl: visionInputs.licenseDocUrl,
          selfieUrl: visionInputs.selfieUrl,
        );
        reportText = '$reportText\n\n--- Vision Cross-Check ---\n'
            '${vision.notes.join('\n')}\n\n${vision.strictRecommendation}';
      } catch (e) {
        debugPrint('[ChittiActionExecutor] vision cross-check failed: $e');
      }
    }

    return ChittiActionResult(
      text: reportText,
      suggestions: [
        'Approve ${result.name}',
        'Reject ${result.name}',
        'Skip',
      ],
    );
  }

  static Future<ChittiActionResult> _executeAdminWriteAction(
    Map<String, dynamic> args,
  ) async {
    final actionType = (args['actionType'] as String?) ?? '';
    final isApprove = actionType.startsWith('approve');
    final uid = (args['targetUid'] as String?)?.trim();
    final targetType = (args['targetType'] as String?)?.trim() ??
        (actionType.contains('seller')
            ? 'seller'
            : actionType.contains('sos')
                ? 'sos'
                : 'hero');
    final targetLabel = (args['targetLabel'] as String?)?.trim() ?? 'User';
    final reason = (args['reason'] as String?)?.trim() ??
        'Decision via Chitti AI Co-Pilot after review.';

    if (uid == null || uid.isEmpty) {
      return ChittiActionResult(
        text: 'Cannot complete $actionType without a target UID. '
            'Please generate a KYC report first so I can identify the specific registration.',
        suggestions: const [
          'Generate KYC report',
          'Hero approvals',
          'Seller approvals',
        ],
      );
    }

    AdminKycWriteResult? writeResult;
    switch (targetType) {
      case 'hero':
        writeResult = isApprove
            ? await AdminKycWriteService.approveHero(uid)
            : await AdminKycWriteService.rejectHero(uid, reason);
        break;
      case 'seller':
        writeResult = isApprove
            ? await AdminKycWriteService.approveSeller(uid)
            : await AdminKycWriteService.rejectSeller(uid, reason);
        break;
      case 'sos':
        writeResult = isApprove
            ? await AdminKycWriteService.approveSosKyc(uid)
            : await AdminKycWriteService.rejectSosKyc(uid, reason);
        break;
      default:
        writeResult = null;
    }

    try {
      final adminUid = FirebaseAuth.instance.currentUser?.uid;
      await FirebaseFirestore.instance
          .collection('admin_ai_actions')
          .add(<String, dynamic>{
        'actionType': actionType,
        'targetLabel': targetLabel,
        'targetUid': uid,
        'approved': isApprove,
        'approvedBy': adminUid,
        'executedBy': 'chitti_ai_unified',
        'downstreamWriteExecuted': writeResult?.success ?? false,
        if (writeResult?.error != null) 'writeError': writeResult?.error,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('[ChittiActionExecutor] audit log error: $e');
    }

    if (writeResult?.success ?? false) {
      return ChittiActionResult(
        text:
            '✅ Done — the $targetType document ($targetLabel, uid: $uid) has been ${isApprove ? 'approved' : 'rejected'}.',
        suggestions: const [
          'Pending approvals',
          'Generate KYC report',
          'Admin Dashboard',
        ],
      );
    } else {
      return ChittiActionResult(
        text:
            '❌ Failed to apply $actionType: ${writeResult?.error ?? 'unknown error'}.',
        suggestions: const ['Hero approvals', 'Seller approvals'],
      );
    }
  }

  static Future<ChittiActionResult> _switchActiveProject(
    Map<String, dynamic> args, {
    bool isTamil = true,
  }) async {
    final projectId =
        (args['projectId'] as String?)?.trim().toLowerCase() ?? '';
    if (projectId.isEmpty) {
      return ChittiActionResult(
        success: false,
        text: isTamil
            ? 'எந்த ப்ராஜெக்ட்டுக்கு மாற வேண்டும் என்று சொல்லுங்கள் பாஸ் (allin1, mbook, cctv, vendor_assistant).'
            : 'Please specify the project ID to switch to.',
      );
    }
    if (!AntigravityBridgeService.registeredProjects.containsKey(projectId)) {
      return ChittiActionResult(
        success: false,
        text: 'Unknown project "$projectId". Choose a registered project.',
      );
    }
    AntigravityBridgeService.instance.setActiveProject(projectId);
    final activeId = AntigravityBridgeService.instance.activeProjectId;
    final path = AntigravityBridgeService.instance.activeProjectPath;

    return ChittiActionResult(
      text: isTamil
          ? 'ஆக்டிவ் ப்ராஜெக்ட் "$activeId"-க்கு மாற்றப்பட்டது பாஸ்! ($path)'
          : 'Active project switched to "$activeId" at $path.',
      suggestions: const <String>[
        'Project status',
        'Create dev task',
        'Antigravity bridge',
      ],
    );
  }

  static Future<ChittiActionResult> _getProjectStatus(
    Map<String, dynamic> args, {
    bool isTamil = true,
  }) async {
    final requestedId = (args['projectId'] as String?)?.trim().toLowerCase();
    final targetId = (requestedId != null && requestedId.isNotEmpty)
        ? requestedId
        : AntigravityBridgeService.instance.activeProjectId;
    final targetPath = AntigravityBridgeService.registeredProjects[targetId];
    if (targetPath == null) {
      return ChittiActionResult(
        success: false,
        text: 'Unknown project "$targetId". Choose a registered project.',
      );
    }

    return ChittiActionResult(
      text: isTamil
          ? 'ப்ராஜெக்ட்: $targetId\nலோகேஷன்: $targetPath\nநிலை: மொபைலில் இருந்து டாஸ்க் queue-க்கு அனுப்பலாம். IDE worker இணைந்துள்ளதா என்பது இன்னும் உறுதி செய்யப்படவில்லை.'
          : 'Project: $targetId\nPath: $targetPath\nStatus: Mobile tasks can be queued. IDE worker connection has not been verified.',
      suggestions: const <String>[
        'Switch project',
        'Create dev task',
        'Antigravity bridge',
      ],
    );
  }

  static Future<ChittiActionResult> _sendSms(Map<String, dynamic> args) async {
    final phoneNumber = (args['phoneNumber'] as String?)?.trim() ?? '';
    final message = (args['message'] as String?)?.trim() ?? '';
    if (phoneNumber.isEmpty || message.isEmpty) {
      return const ChittiActionResult(
        text: 'Phone number and message content are required to send an SMS.',
      );
    }
    final success =
        await ChittiAccessibilityBridge.instance.sendSms(phoneNumber, message);
    if (success) {
      return ChittiActionResult(
        text: 'SMS successfully sent to $phoneNumber: "$message"',
        suggestions: const <String>[
          'Read recent SMS',
          "Today's orders",
        ],
      );
    } else {
      return ChittiActionResult(
        success: false,
        text:
            'Could not send SMS to $phoneNumber. Please check SMS permission or network connectivity.',
      );
    }
  }

  static Future<ChittiActionResult> _readRecentSms({
    bool isTamil = true,
  }) async {
    final list = await ChittiAccessibilityBridge.instance.getRecentSms();
    if (list.isEmpty) {
      return ChittiActionResult(
        text: isTamil
            ? 'சமீபத்திய SMS செய்திகள் எதுவும் வரவில்லை பாஸ்.'
            : 'No recent SMS messages found on this device.',
        suggestions: const <String>[
          'Send SMS',
          "Today's orders",
        ],
      );
    }
    final buffer = StringBuffer();
    buffer.writeln(
      isTamil
          ? 'உங்களுக்கு வந்த சமீபத்திய செய்திகளின் சுருக்கம் இதோ:'
          : 'Here is the summary of recent SMS messages:',
    );
    for (int i = 0; i < list.length && i < 5; i++) {
      final item = list[i];
      final sender = (item['sender'] as String?) ?? 'Unknown';
      final body = (item['body'] as String?) ?? '';
      final summary = ChittiSummarizer.heuristicSummary(
        sender: sender,
        message: body,
        isTamil: isTamil,
      );
      buffer.writeln('${i + 1}. $summary');
    }
    return ChittiActionResult(
      text: buffer.toString().trim(),
      suggestions: const <String>[
        'Send SMS',
        'Open enquiries',
        "Today's orders",
      ],
    );
  }

  static Future<ChittiActionResult> _summarizeLastCall({
    bool isTamil = true,
  }) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('chitti_appointments')
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();

      if (snap.docs.isEmpty) {
        return ChittiActionResult(
          text: isTamil
              ? 'சிட்டி பதிவு செய்த சமீபத்திய கால்கள் எதுவும் இல்லை பாஸ்.'
              : 'No screened call logs found.',
          suggestions: const <String>[
            'Read recent SMS',
            "Today's activity",
          ],
        );
      }

      final doc = snap.docs.first.data();
      final phone = (doc['phone'] as String?) ?? 'Unknown caller';
      final rawSummary = (doc['summary'] as String?) ?? '';
      final audioUrl = doc['audioUrl'] as String?;
      final localAudioPath = doc['localAudioPath'] as String?;

      final cleanSummary = ChittiSummarizer.heuristicSummary(
        sender: phone,
        message: rawSummary,
        isTamil: isTamil,
      );

      final buffer = StringBuffer();
      buffer.writeln(
        isTamil
            ? '📞 கடைசியாக வந்த அழைப்பின் சுருக்கம்:'
            : '📞 Last Screened Call Summary:',
      );
      buffer.writeln(cleanSummary);
      if (localAudioPath != null && localAudioPath.isNotEmpty) {
        final shortPath = localAudioPath.split('Allin1_Calls/').last;
        buffer.writeln(
          isTamil
              ? '\n📁 குரல் பதிவு சேமிப்பு: Allin1_Calls/$shortPath'
              : '\n📁 Saved Locally: Allin1_Calls/$shortPath',
        );
      }
      if (audioUrl != null && audioUrl.isNotEmpty) {
        buffer.writeln(
          isTamil ? '🎧 கிளவுட் லிங்க்: $audioUrl' : '🎧 Cloud Link: $audioUrl',
        );
      }

      return ChittiActionResult(
        text: buffer.toString().trim(),
        suggestions: const <String>[
          'Read recent SMS',
          'Open enquiries',
          "Today's orders",
        ],
      );
    } catch (e) {
      debugPrint('[ChittiActionExecutor] summarize_last_call error: $e');
      return ChittiActionResult(
        text: isTamil
            ? 'அழைப்பு விவரங்களை எடுக்க முடியவில்லை பாஸ்.'
            : 'Could not fetch recent call records right now.',
      );
    }
  }

  /// Places a GitHub issue tagging @claude so the already-installed
  /// Claude Code GitHub App picks up the work — see
  /// chitti_dev_task_service.dart for the token/repo storage and the
  /// actual API call. By the time this runs, requiresConfirmation has
  /// already gotten a human "yes" (this tool is confirm-gated in the
  /// registry), so a hallucinated call still cannot open an issue
  /// without Nizam explicitly approving what it says first.
  /// Runs the generic screen loop toward [args]['goal'].
  ///
  /// An awaitingConfirmation stop is returned as a pendingConfirmAction
  /// rather than a dead end, so the host's EXISTING yes/no flow handles
  /// it — the same path a write tool uses. That matters: the admin says
  /// yes once, the flagged step runs, and the loop CONTINUES toward the
  /// original goal instead of abandoning a half-finished job.
  static Future<ChittiActionResult> _controlScreen(
    Map<String, dynamic> args, {
    bool isTamil = false,
  }) async {
    final goal = (args['goal'] as String?)?.trim() ?? '';
    if (goal.isEmpty) {
      return ChittiActionResult(
        success: false,
        text: isTamil
            ? 'என்ன பண்ணனும்னு சொல்லுங்க பாஸ்.'
            : 'Tell me what you want done and I will work through it.',
      );
    }
    return _screenLoopResultToAction(
      await ChittiScreenLoop.run(goal),
      goal: goal,
      isTamil: isTamil,
    );
  }

  /// Performs a step the admin just approved, then picks the job back
  /// up where it stopped.
  static Future<ChittiActionResult> _resumeScreenLoop(
    Map<String, dynamic> args, {
    bool isTamil = false,
  }) async {
    final goal = (args['goal'] as String?)?.trim() ?? '';
    final step = ChittiScreenStep(
      action: (args['step_action'] as String?)?.trim() ?? '',
      target: (args['step_target'] as String?)?.trim() ?? '',
      text: (args['step_text'] as String?)?.trim() ?? '',
    );
    final approvedScreen = (args['approved_screen'] as String?) ?? '';
    final previousSteps =
        (args['previous_steps'] as List?)?.whereType<String>().toList() ??
            const <String>[];
    final ok = await ChittiScreenLoop.performApproved(
      step,
      approvedScreen: approvedScreen,
    );
    if (!ok) {
      return ChittiActionResult(
        success: false,
        text: isTamil
            ? 'அந்த step வேலை செய்யல பாஸ்.'
            : "That step didn't go through.",
      );
    }
    if (goal.isEmpty) {
      return ChittiActionResult(
        text: isTamil ? 'முடிச்சிட்டேன் பாஸ்.' : 'Done.',
      );
    }
    return _screenLoopResultToAction(
      await ChittiScreenLoop.run(
        goal,
        previousSteps: <String>[
          ...previousSteps,
          '${step.action} ${step.target}'.trim(),
        ],
      ),
      goal: goal,
      isTamil: isTamil,
    );
  }

  static ChittiActionResult _screenLoopResultToAction(
    ChittiLoopResult result, {
    required String goal,
    required bool isTamil,
  }) {
    if (result.ending == ChittiLoopEnding.awaitingConfirmation &&
        result.pendingStep != null) {
      final step = result.pendingStep!;
      return ChittiActionResult(
        text: result.summaryFor(isTamil: isTamil),
        pendingConfirmAction: <String, dynamic>{
          'action': 'screen_step_approved',
          'goal': goal,
          'step_action': step.action,
          'step_target': step.target,
          'step_text': step.text,
          'approved_screen': result.pendingScreen,
          'previous_steps': result.transcript,
        },
      );
    }
    return ChittiActionResult(
      success: result.ending == ChittiLoopEnding.goalReached,
      text: result.summaryFor(isTamil: isTamil),
    );
  }

  static Future<ChittiActionResult> _createDevTask(
    Map<String, dynamic> args, {
    Uint8List? imageBytes,
  }) async {
    final title = (args['title'] as String?)?.trim() ?? '';
    final description = (args['description'] as String?)?.trim() ?? '';
    if (title.isEmpty || description.isEmpty) {
      return const ChittiActionResult(
        text: 'I need both a short title and a description of what you '
            'want built to create the task.',
      );
    }

    final engine = ChittiDevEngineTag.fromName(
      (args['engine'] as String?) ?? 'antigravity',
    );
    final requestedProject =
        (args['projectId'] as String?)?.trim().toLowerCase();
    final activeProject = requestedProject == null || requestedProject.isEmpty
        ? AntigravityBridgeService.instance.activeProjectId
        : requestedProject;
    if (!AntigravityBridgeService.registeredProjects
        .containsKey(activeProject)) {
      return ChittiActionResult(
        success: false,
        text: 'Unknown project "$activeProject". Choose a registered project.',
      );
    }
    if (engine == ChittiDevEngine.codex && activeProject != 'allin1') {
      return const ChittiActionResult(
        success: false,
        text: 'Codex GitHub issue runner is connected to Allin1 only. '
            'Choose Allin1 or use the project bridge for this task.',
      );
    }
    if (engine == ChittiDevEngine.antigravity || activeProject != 'allin1') {
      try {
        String? imageUrl;
        if (imageBytes != null) {
          imageUrl = await AntigravityBridgeService.instance.uploadScreenshot(
            imageBytes,
          );
          if (imageUrl == null) {
            return const ChittiActionResult(
              success: false,
              text: 'Screenshot upload failed. Task was not queued.',
            );
          }
        }
        final task = await AntigravityBridgeService.instance.submitTask(
          prompt: '$title\n\n$description',
          projectId: activeProject,
          imageUrl: imageUrl,
          priority: 'high',
          clientContext: {
            'source': 'chitti_voice_ai',
            'requestedEngine': engine.name,
          },
        );
        return ChittiActionResult(
          text: 'Task ${task.id} queued for $activeProject. Antigravity will '
              'prepare a plan first. Review and approve it in the bridge screen '
              'before code changes begin.',
          suggestions: const ['Antigravity bridge', 'Project status'],
        );
      } catch (error) {
        return ChittiActionResult(
          success: false,
          text: 'Could not queue the development task: $error',
        );
      }
    }

    final result = await ChittiDevTaskService.createPlanIssue(
      title: title,
      description: description,
      engine: engine,
      imageBytes: imageBytes,
    );

    if (result.success) {
      return ChittiActionResult(
        text: 'Created plan request "${result.issueTitle}" on GitHub. '
            'Review ${engine.label} response in Dev Monitor before approving '
            'code changes.'
            '${result.issueUrl != null ? '\n${result.issueUrl}' : ''}',
        suggestions: const <String>[
          "Today's activity",
          'Open bug reports',
        ],
      );
    }
    return ChittiActionResult(
      success: false,
      text: 'Could not create the GitHub task: ${result.error}',
    );
  }

  static Future<ChittiActionResult> _proposeDevPlan(
    Map<String, dynamic> args, {
    required bool isTamil,
    Uint8List? imageBytes,
  }) async {
    final title = (args['title'] as String?)?.trim() ?? '';
    final description = (args['description'] as String?)?.trim() ?? '';
    if (title.isEmpty || description.isEmpty) {
      return ChittiActionResult(
        text: isTamil
            ? 'என்ன செய்யணும்னு ஒரு title உம் விளக்கமும் சொல்லுங்க பாஸ்.'
            : 'I need both a short title and a description to ask Claude '
                'for a plan.',
      );
    }

    final engine = ChittiDevEngineTag.fromName(args['engine'] as String?);
    final result = await ChittiDevTaskService.createPlanIssue(
      title: title,
      description: description,
      engine: engine,
      imageBytes: imageBytes,
    );

    if (result.success) {
      return ChittiActionResult(
        text: isTamil
            ? 'சரி பாஸ் — "${result.issueTitle}" issue create பண்ணிட்டேன். '
                '${engine.label} அதை audit பண்ணி ஒரு plan போடுவான், அது '
                'வந்ததும் உங்ககிட்ட சொல்றேன். நீங்க plan ஓகே ஆனா, "plan ah '
                'proceed pannu" னு சொன்னா ${engine.label} கட்ட ஆரம்பிக்கும்.'
                '${result.issueUrl != null ? '\n${result.issueUrl}' : ''}'
            : 'Done — created "${result.issueTitle}" and asked '
                '${engine.label} to audit it and post a plan (no code '
                'yet). I will let you know once the plan is in — once you '
                'approve it, tell me "proceed with the plan" and '
                '${engine.label} will build it.'
                '${result.issueUrl != null ? '\n${result.issueUrl}' : ''}',
        suggestions: const <String>['Check the plan', "Today's activity"],
      );
    }
    return ChittiActionResult(
      success: false,
      text: isTamil
          ? 'Plan issue create பண்ண முடியல: ${result.error}'
          : 'Could not create the plan issue: ${result.error}',
    );
  }

  static Future<ChittiActionResult> _checkDevPlan(
    Map<String, dynamic> args, {
    required bool isTamil,
  }) async {
    final issueNumber = (args['issueNumber'] as num?)?.toInt();
    final report = await ChittiDevTaskService.fetchLatestPlanReport(
      issueNumber: issueNumber,
    );

    if (!report.found) {
      return ChittiActionResult(
        text: report.error ??
            (isTamil
                ? 'இன்னும் plan வரல பாஸ்.'
                : 'No plan yet — check again shortly.'),
      );
    }

    // NEW (Sep 18 2026 — Gemini-engine audit): this used to hardcode
    // "Claude" the same way propose_dev_plan's confirmation text once
    // did. readEngineForIssue(issueNumber) is the same per-issue source
    // postApprovalComment now trusts for the actual "@gemini proceed"
    // mention, so this can never disagree with what approving THIS
    // specific plan will actually do.
    final engineLabel =
        (await ChittiDevTaskService.readEngineForIssue(issueNumber)).label;
    return ChittiActionResult(
      text: isTamil
          ? '$engineLabel போட்ட plan இது:\n\n${report.body}'
          : "Here's what $engineLabel posted:\n\n${report.body}",
      suggestions: <String>[
        'Proceed with the plan',
        'Ask $engineLabel to revise the plan',
      ],
    );
  }

  static Future<ChittiActionResult> _approveDevPlan(
    Map<String, dynamic> args, {
    required bool isTamil,
  }) async {
    final issueNumber = (args['issueNumber'] as num?)?.toInt();
    final note = (args['note'] as String?)?.trim();
    // NEW (Sep 17 2026, broadened Sep 18 2026): postApprovalComment is
    // engine-aware (it posts "@gemini proceed" / "@agy proceed" under a
    // plan that engine drafted, not always "@claude proceed") — read
    // the SAME per-issue-number value here, via readEngineForIssue, so
    // this response text can never name a different engine than the one
    // postApprovalComment actually @-mentions for this exact issue,
    // even when a different, more recent plan issue used another
    // engine.
    final engineLabel =
        (await ChittiDevTaskService.readEngineForIssue(issueNumber)).label;
    final result = await ChittiDevTaskService.postApprovalComment(
      issueNumber: issueNumber,
      extraNote: note,
    );

    if (result.success) {
      return ChittiActionResult(
        text: isTamil
            ? 'சரி பாஸ் — $engineLabel கிட்ட சொல்லிட்டேன், இப்போ implement '
                'பண்ணி PR போடுவான். ரெடி ஆனதும் சொல்றேன்.'
            : "Told $engineLabel to go ahead — it'll implement the plan and "
                'open a PR. I will let you know once it is ready.',
        suggestions: const <String>['Check PR status', "Today's activity"],
      );
    }
    return ChittiActionResult(
      success: false,
      text: isTamil
          ? '$engineLabel கிட்ட சொல்ல முடியல: ${result.error}'
          : "Couldn't tell $engineLabel to proceed: ${result.error}",
    );
  }

  static Future<ChittiActionResult> _getAppErrorLogs(
    Map<String, dynamic> args, {
    required bool isTamil,
  }) async {
    final now = DateTime.now();
    final todayStr =
        "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
    final dateStr = (args['date'] as String?)?.trim() ?? todayStr;

    final summary = await AppErrorLogService.getDailySummary(dateStr);

    if (summary.total == 0) {
      return ChittiActionResult(
        text: isTamil
            ? '$dateStr-ல எந்த எரரும் பதிவாகல பாஸ், ஆப் நல்லபடியா ஓடுது!'
            : 'Zero errors logged for $dateStr, boss. Everything has been running smoothly!',
        suggestions: const <String>[
          "Today's activity",
          'Open bug reports',
          'Check PR status',
        ],
      );
    }

    final buffer = StringBuffer();
    if (isTamil) {
      buffer.writeln(
        '$dateStr-ல மொத்தம் ${summary.total} எரர்(கள்) வந்திருக்கு:',
      );
      if (summary.criticalCount > 0) {
        buffer.writeln('• Critical: ${summary.criticalCount}');
      }
      if (summary.errorCount > 0) {
        buffer.writeln('• Error: ${summary.errorCount}');
      }
      if (summary.warningCount > 0) {
        buffer.writeln('• Warning: ${summary.warningCount}');
      }
      buffer.writeln('\nபாதிக்கப்பட்ட திரைகள்:');
      summary.screenCounts.forEach((screen, errCount) {
        buffer.writeln('• $screen ($errCount முறை)');
      });
      if (summary.topErrors.isNotEmpty) {
        buffer.writeln('\nகடைசி எரர்:');
        buffer.writeln('"${summary.topErrors.first.errorMessage}"');
      }
      buffer.writeln('\n"Fix this error" னு சொன்னா GitHub-ல fix plan போடவா?');
    } else {
      buffer.writeln('Found ${summary.total} error(s) logged for $dateStr:');
      if (summary.criticalCount > 0) {
        buffer.writeln('• Critical: ${summary.criticalCount}');
      }
      if (summary.errorCount > 0) {
        buffer.writeln('• Error: ${summary.errorCount}');
      }
      if (summary.warningCount > 0) {
        buffer.writeln('• Warning: ${summary.warningCount}');
      }
      buffer.writeln('\nAffected screens:');
      summary.screenCounts.forEach((screen, errCount) {
        buffer.writeln('• $screen ($errCount times)');
      });
      if (summary.topErrors.isNotEmpty) {
        buffer.writeln('\nMost recent:');
        buffer.writeln('"${summary.topErrors.first.errorMessage}"');
      }
      buffer.writeln('\nTell me "fix this error" to create a plan on GitHub.');
    }

    return ChittiActionResult(
      text: buffer.toString().trim(),
      suggestions: const <String>[
        'Fix this error',
        'Open error log',
        'Check open bugs',
      ],
    );
  }

  static Future<ChittiActionResult> _createDevTaskFromError(
    Map<String, dynamic> args, {
    required bool isTamil,
  }) async {
    final errorId = (args['errorId'] as String?)?.trim();
    AppErrorLogEntry? entry;

    if (errorId != null && errorId.isNotEmpty) {
      entry = await AppErrorLogService.getLogById(errorId);
    }

    if (entry == null) {
      final recent = await AppErrorLogService.getRecentLogs(limit: 1);
      if (recent.isNotEmpty) {
        entry = recent.first;
      }
    }

    if (entry == null) {
      return ChittiActionResult(
        success: false,
        text: isTamil
            ? 'சரிசெய்ய எந்த எரர் லாகும் கிடைக்கல பாஸ்.'
            : 'No error log found to fix.',
      );
    }

    final engine = ChittiDevEngineTag.fromName(args['engine'] as String?);
    final title = 'Fix: ${entry.errorMessage} on ${entry.screen}';
    final description =
        'Automated bug report from Allin1 In-App Error Monitor:\n\n'
        '- **Screen**: `${entry.screen}`\n'
        '- **Severity**: `${entry.severity}`\n'
        '- **App Version**: `${entry.appVersion}`\n'
        '- **Occurred at**: `${entry.timestamp}` (Repeated: ${entry.repeatCount}x)\n\n'
        '### Error Message\n```\n${entry.errorMessage}\n```\n\n'
        '### Stack Trace\n```\n${entry.stackTrace}\n```';

    final result = await ChittiDevTaskService.createPlanIssue(
      title: title,
      description: description,
      engine: engine,
    );

    if (result.success) {
      return ChittiActionResult(
        text: isTamil
            ? 'சரி பாஸ் — "${entry.errorMessage}" எரரை சரிசெய்ய ${engine.label}-கிட்ட '
                '#${result.issueNumber} plan issue போட்டுட்டேன். ${engine.label} audit பண்ணி '
                'plan கொடுத்ததும் சொல்றேன்.'
                '${result.issueUrl != null ? '\n${result.issueUrl}' : ''}'
            : 'Done — created plan issue #${result.issueNumber} for ${engine.label} '
                'to audit and propose a fix for "${entry.errorMessage}". '
                'I will notify you once the plan is ready.'
                '${result.issueUrl != null ? '\n${result.issueUrl}' : ''}',
        suggestions: const <String>['Check the plan', "Today's activity"],
      );
    }

    return ChittiActionResult(
      success: false,
      text: isTamil
          ? 'GitHub-ல எரர் plan issue போட முடியல: ${result.error}'
          : 'Could not create the error plan issue: ${result.error}',
    );
  }

  /// The "verify" half of create_dev_task — reads live PR state via
  /// ChittiDevMonitorService.fetchPullRequests() rather than the admin
  /// having to open the Dev Monitor screen to see the same thing.
  static Future<ChittiActionResult> _checkPrStatus(
    Map<String, dynamic> args, {
    bool isTamil = true,
  }) async {
    final prNumber = (args['prNumber'] as num?)?.toInt();
    final result =
        await ChittiDevMonitorService.fetchPullRequests(prNumber: prNumber);

    if (result.error != null) {
      return ChittiActionResult(success: false, text: result.error!);
    }
    if (result.pullRequests.isEmpty) {
      return ChittiActionResult(
        text: isTamil
            ? 'இப்போதைக்கு எந்த pull request உம் இல்லை.'
            : 'There are no pull requests to report right now.',
      );
    }

    final pr = result.pullRequests.first;
    final String statusLine;
    if (pr.merged) {
      statusLine = isTamil
          ? 'மெர்ஜ் ஆகிடுச்சு — லைவ்ல இருக்கும்.'
          : 'Merged — this change is live.';
    } else if (!pr.isOpen) {
      statusLine =
          isTamil ? 'மூடப்பட்டுச்சு (மெர்ஜ் ஆகல).' : 'Closed without merging.';
    } else if (pr.isDraft) {
      statusLine = isTamil
          ? 'இன்னும் ட்ராஃப்ட் — ரெடி ஆகல.'
          : 'Still a draft — not ready yet.';
    } else {
      statusLine = switch (pr.mergeableState) {
        'clean' =>
          isTamil ? 'ரெடி — மெர்ஜ் பண்ணலாம்.' : 'Ready to merge, no conflicts.',
        'dirty' => isTamil
            ? 'கான்ஃப்ளிக்ட் இருக்கு, சரி பண்ணனும்.'
            : 'Has merge conflicts that need resolving.',
        'blocked' => isTamil
            ? 'சில செக்குகள் அல்லது ரிவியூ இன்னும் பாஸ் ஆகல.'
            : 'Blocked — required checks or reviews have not passed yet.',
        'unstable' => isTamil
            ? 'மெர்ஜ் பண்ணலாம், ஆனா சில செக்குகள் ஃபெயில் ஆகிருச்சு.'
            : 'Mergeable, but some non-required checks are failing.',
        _ => isTamil
            ? 'GitHub இன்னும் செக் பண்ணிட்டு இருக்கு, கொஞ்சம் நேரம் கழிச்சு கேளுங்க.'
            : 'GitHub is still computing this — ask again shortly.',
      };
    }

    return ChittiActionResult(
      text: 'PR #${pr.number} "${pr.title}" — $statusLine\n${pr.url}',
      suggestions: const <String>["Today's activity", 'Create a new task'],
    );
  }

  /// Drives the admin app's own embedded GitHub WebView on command and
  /// reports whether it actually loaded.
  ///
  /// NEW (Sep 10 2026 — Nizam: "chitti ku full access power irukka
  /// namma command ketutu chitti atha open pannuvana? success agitha
  /// ilayanu namma app la chittti paathute irukanum"). Host-restricted
  /// to the same github.com family GitHubEmbeddedScreen's own
  /// navigation delegate already allows — that delegate only gates
  /// link clicks WITHIN a loaded page, not this initial programmatic
  /// load, so an unvalidated url here would let Chitti point the
  /// WebView (unrestricted JS, GitHub's own cookies) at any site.
  static Future<ChittiActionResult> _openAdminBrowser(
    Map<String, dynamic> args, {
    bool isTamil = true,
  }) async {
    final raw = (args['url'] as String?)?.trim();
    final url = (raw == null || raw.isEmpty)
        ? 'https://github.com/myallin1/Allin1/pulls'
        : raw;

    const allowedRoots = [
      'github.com',
      'githubusercontent.com',
      'githubassets.com',
      'githubcopilot.com',
    ];
    final host = Uri.tryParse(url)?.host ?? '';
    final hostOk =
        allowedRoots.any((root) => host == root || host.endsWith('.$root'));
    if (!hostOk) {
      return ChittiActionResult(
        success: false,
        text: isTamil
            ? 'இது github.com URL இல்லை — திறக்க முடியாது.'
            : "That isn't a github.com URL — I can only open GitHub links here.",
      );
    }

    final loaded = await openGitHubIssueInAdminTab(url);
    return ChittiActionResult(
      success: loaded,
      text: loaded
          ? (isTamil ? 'திறந்துடுச்சு.' : 'Opened it.')
          : (isTamil
              ? 'திறக்க முயற்சி பண்ணேன், ஆனா பக்கம் சரியா லோட் ஆகல.'
              : "I tried, but the page didn't load correctly."),
    );
  }

  /// Same contract as [_openAdminBrowser], for the general-purpose
  /// browser tab instead of the GitHub-only one — see
  /// browse_admin_url's own registry comment for why this is a
  /// separate tool rather than an "any site" flag on the other one.
  static Future<ChittiActionResult> _browseAdminUrl(
    Map<String, dynamic> args, {
    bool isTamil = true,
  }) async {
    final raw = (args['url'] as String?)?.trim();
    if (raw == null || raw.isEmpty) {
      return ChittiActionResult(
        text: isTamil
            ? 'எந்த website open பண்ணனும்?'
            : 'Which website should I open?',
      );
    }
    final scheme = Uri.tryParse(raw)?.scheme ?? '';
    if (scheme != 'http' && scheme != 'https') {
      return ChittiActionResult(
        success: false,
        text: isTamil
            ? 'இது ஒரு valid website link இல்ல.'
            : "That doesn't look like a valid website link.",
      );
    }

    final loaded = await openInAdminBrowser(raw);
    return ChittiActionResult(
      success: loaded,
      text: loaded
          ? (isTamil ? 'திறந்துடுச்சு.' : 'Opened it.')
          : (isTamil
              ? 'திறக்க முயற்சி பண்ணேன், ஆனா பக்கம் சரியா லோட் ஆகல.'
              : "I tried, but the page didn't load correctly."),
    );
  }

  /// Live Google Search Grounded query via Gemini API with fallback
  static Future<ChittiActionResult> _googleSearch(
    Map<String, dynamic> args, {
    bool isTamil = true,
  }) async {
    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return ChittiActionResult(
        text: isTamil
            ? 'என்ன தேட வேண்டும் என்று சொல்லுங்கள் பாஸ்.'
            : 'Please specify what you would like to search on Google.',
      );
    }

    try {
      final geminiKey = await GeminiApiService().resolveApiKey();
      if (geminiKey.isNotEmpty) {
        final answer = await GeminiApiService().searchWithGoogleGrounding(
          query: query,
          apiKey: geminiKey,
        );
        if (answer != null && answer.trim().isNotEmpty) {
          return ChittiActionResult(
            text: answer.trim(),
            suggestions: const <String>[
              "Today's news",
              'Erode weather',
              "Today's orders",
            ],
          );
        }
      }

      // Public fast fallback if Gemini key is not set
      final url = Uri.parse(
        'https://api.duckduckgo.com/?q=${Uri.encodeComponent(query)}&format=json&no_html=1',
      );
      final res = await http.get(url).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final abstract = (data['AbstractText'] as String?)?.trim() ?? '';
        if (abstract.isNotEmpty) {
          return ChittiActionResult(
            text: abstract,
            suggestions: const <String>["Today's news", 'Erode weather'],
          );
        }
      }
    } catch (e) {
      debugPrint('[ChittiActionExecutor] _googleSearch error: $e');
    }

    return ChittiActionResult(
      text: isTamil
          ? 'கூகுள் தேடலில் இதற்கான நேரடித் தகவல் கிடைக்கவில்லை பாஸ்.'
          : 'Could not fetch live search results for "$query".',
    );
  }

  /// Programmatically rearranges or resets Admin App home screen tiles.
  static Future<ChittiActionResult> _rearrangeAdminLayout(
    Map<String, dynamic> args, {
    bool isTamil = true,
  }) async {
    final actionType =
        (args['action_type'] as String?)?.toLowerCase() ?? 'reorder';
    final rawSection =
        (args['section_key'] as String?)?.trim() ?? 'super_admin_home.services';
    final sectionKey =
        rawSection.isEmpty ? 'super_admin_home.services' : rawSection;

    final rawPriority = args['priority_tiles'];
    final priorityTiles = <String>[];
    if (rawPriority is List) {
      for (final p in rawPriority) {
        if (p is String && p.trim().isNotEmpty) {
          priorityTiles.add(p.trim().toLowerCase());
        }
      }
    } else if (rawPriority is String && rawPriority.trim().isNotEmpty) {
      priorityTiles.add(rawPriority.trim().toLowerCase());
    }

    if (actionType == 'reset') {
      if (sectionKey == 'all') {
        await DynamicAppLayoutService.instance.resetAllSections();
      } else {
        await DynamicAppLayoutService.instance.resetSectionOrder(sectionKey);
      }
      return ChittiActionResult(
        text: isTamil
            ? 'பாஸ்! அட்மின் ஹோம் லேஅவுட் இயல்பு நிலைக்கு (Default) மாற்றப்பட்டுவிட்டது.'
            : 'Admin Home layout has been reset to default arrangement, boss.',
        suggestions: const <String>[
          'Admin Home',
          'Pending approvals',
          "Today's activity",
        ],
      );
    }

    // Default known tiles for admin home sections
    const defaultServices = [
      'hero_approvals',
      'seller_approvals',
      'live_rides',
      'service_requests',
      'call_requests',
      'radar',
      'finance',
    ];
    const defaultDev = [
      'chitti_monitor',
      'app_error_log',
      'tabbed_browser',
      'campaigns',
      'dev_tasks',
    ];

    final defaultIds =
        sectionKey.contains('dev') ? defaultDev : defaultServices;

    // Fuzzy map keyword to tile ID
    final resolvedTileIds = <String>[];
    for (final p in priorityTiles) {
      for (final id in [...defaultServices, ...defaultDev]) {
        if (id.contains(p) ||
            p.contains(id) ||
            (p == 'approvals' && id.contains('approval')) ||
            (p == 'error' && id.contains('error')) ||
            (p == 'errors' && id.contains('error')) ||
            (p == 'browser' && id.contains('browser')) ||
            (p == 'campaign' && id.contains('campaign'))) {
          if (!resolvedTileIds.contains(id)) {
            resolvedTileIds.add(id);
          }
        }
      }
    }

    final targetIds =
        resolvedTileIds.isNotEmpty ? resolvedTileIds : priorityTiles;
    await DynamicAppLayoutService.instance.moveTilesToFront(
      sectionKey: sectionKey,
      tileIds: targetIds,
      defaultIds: defaultIds,
    );

    final readableList = targetIds.join(', ');
    return ChittiActionResult(
      text: isTamil
          ? 'பாஸ்! நீங்கள் கேட்டபடி அட்மின் ஹோம் லேஅவுட் மாற்றி அமைக்கப்பட்டது ($readableList முன்னுரிமைப்படுத்தப்பட்டது).'
          : 'Admin Home layout updated successfully with prioritized tiles: $readableList.',
      suggestions: const <String>[
        'Admin Home',
        'Reset layout',
        'Check error log',
      ],
    );
  }
}
