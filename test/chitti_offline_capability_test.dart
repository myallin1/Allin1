// ================================================================
// chitti_offline_capability_test.dart
// ================================================================
// "Does Chitti actually work with no API key?"
//
// That question deserves a verifiable answer rather than a claim, and
// the answer has a boundary that matters: SOME tools resolve entirely
// on device, and some genuinely cannot. This test pins both halves, so
// the boundary is documented in code and cannot drift quietly.
//
// The split is not arbitrary. A tool is locally reachable when its
// arguments are either fixed, or come from a closed set the app owns
// (a section key, a service type, a language code). A tool needs the
// model when an argument is FREE TEXT pulled out of a sentence — the
// items in an order, the summary of a bug, a menu item's name. Guessing
// those wrong places a wrong paid order or hides the wrong dish.
import 'package:erode_superapp/config/app_variant.dart';
import 'package:erode_superapp/services/chitti/chitti_local_intent_engine.dart';
import 'package:erode_superapp/services/chitti/chitti_tool_registry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final original = currentAppVariant;
  tearDown(() => currentAppVariant = original);

  /// Tools that must keep working with no API key at all.
  const offlineCapable = <String>{
    // customer
    'navigate_to_section',
    'navigate_back',
    'book_transport',
    'check_wallet_balance',
    'check_rewards_balance',
    'check_order_status',
    'list_recent_orders',
    'check_notifications',
    'check_profile_summary',
    'repeat_last_order',
    'cancel_order',
    'share_referral',
    'set_app_language',
    'check_and_update_app',
    // Screen guidance is answered from the section registry, so it is
    // the MOST offline-capable tool there is — see
    // chitti_screen_guide.dart on why it deliberately never asks a
    // model.
    'explain_this_screen',
    // hero
    'hero_set_online_status',
    'hero_today_earnings',
    'hero_active_job_status',
    'hero_wallet_balance',
    'hero_pending_work',
    // seller
    'seller_pending_orders',
    'seller_today_earnings',
    'seller_set_shop_open',
    'seller_shop_status',
    // admin — all four counting reads + audits answer with no model call.
    'admin_pending_approvals',
    'admin_today_activity',
    'admin_open_bugs',
    'admin_open_enquiries',
    'audit_ui_sections',
    'run_ux_audit',
    'read_recent_sms',
    'summarize_last_call',
    'check_pr_status',
    'open_admin_browser',
    'check_dev_plan',
    'get_app_error_logs',
    'rearrange_admin_layout',
  };

  /// Tools that legitimately need the model. Listed explicitly so that
  /// adding one to the offline set is a deliberate decision with a test
  /// change attached, not an accident.
  const needsModel = <String>{
    'create_service_request', // free-text items and vendor
    'report_app_bug', // needs a written summary
    'add_to_grocery_cart', // free-text item and quantity
    'seller_set_item_availability', // must match a real menu item
    'analyze_screen_with_vision', // needs image bytes and a vision model
    'open_external_app', // free-text phone/message/destination
    'system_perform_action', // parses custom voice commands to system actions
    'search_order',
    'search_customer',
    'generate_kyc_report',
    'propose_write_action',
    'send_sms',
    'send_whatsapp', // external outbound message; always model + confirmation
    'save_shop_memory', // model extracts one explicit, short memory fact
    'share_work_item', // external share flow; requires model + confirmation
    'rename_work_item',
    'archive_work_item',
    'save_work_item',
    'list_work_history',
    'switch_active_project',
    'get_project_status',
    'create_dev_task', // free-text title/description of the requested feature
    'propose_dev_plan', // free-text title/description for the plan issue
    'approve_dev_plan', // free-text optional note to Claude
    'create_dev_task_from_error', // extracts stack trace and calls propose_dev_plan on GitHub
    // Understanding a screen nobody described in advance is the ONE
    // thing that cannot be done on-device: the offline engine works
    // only because its phrases and its tools are both fixed lists.
    'control_screen',
    'google_search', // live web search querying Google Grounding
    'browse_admin_url', // free-text URL, no safe default to route locally
  };

  test('every tool is accounted for on one side of the line', () {
    final all = kChittiTools.map((t) => t.name).toSet();
    expect(
      offlineCapable.union(needsModel),
      all,
      reason: 'A new tool was added without deciding whether it works offline.',
    );
    expect(offlineCapable.intersection(needsModel), isEmpty);
  });

  test('the offline capability set remains substantial and explicit', () {
    // The registry now includes bridge, work-management, outbound messaging,
    // and free-text memory tools that correctly require the model. Keep a
    // meaningful floor for Tier 1 without pretending those tools are offline.
    expect(offlineCapable.length, greaterThanOrEqualTo(30));
  });

  group('each offline-capable tool is reachable from real phrasing', () {
    // If a tool is claimed offline-capable but no phrasing reaches it,
    // the claim is false — that is exactly the kind of silent gap this
    // whole rework existed to remove.
    const phrases = <String, ({String text, String variant})>{
      'navigate_to_section': (text: 'open my orders', variant: 'customer'),
      'navigate_back': (text: 'go back', variant: 'customer'),
      'book_transport': (
        text: 'book an auto to the bus stand',
        variant: 'customer'
      ),
      'check_wallet_balance': (
        text: 'what is my wallet balance',
        variant: 'customer'
      ),
      'check_rewards_balance': (
        text: 'how many coins do I have',
        variant: 'customer'
      ),
      'check_order_status': (text: 'where is my hero', variant: 'customer'),
      'list_recent_orders': (text: 'show my past orders', variant: 'customer'),
      'check_notifications': (
        text: 'any notification for me',
        variant: 'customer'
      ),
      'check_profile_summary': (text: 'show my profile', variant: 'customer'),
      'repeat_last_order': (text: 'order it again', variant: 'customer'),
      'cancel_order': (text: 'cancel my order', variant: 'customer'),
      'share_referral': (text: 'invite a friend', variant: 'customer'),
      'set_app_language': (text: 'speak in tamil', variant: 'customer'),
      'check_and_update_app': (text: 'update the app', variant: 'customer'),
      'explain_this_screen': (
        text: 'what can i do on this screen',
        variant: 'customer'
      ),
      'hero_set_online_status': (text: 'go online', variant: 'hero'),
      'hero_today_earnings': (
        text: 'how much did i earn today',
        variant: 'hero'
      ),
      'hero_active_job_status': (text: 'my current job', variant: 'hero'),
      'hero_wallet_balance': (text: 'my wallet balance', variant: 'hero'),
      'seller_pending_orders': (text: 'pending orders', variant: 'seller'),
      'seller_today_earnings': (text: 'today sales', variant: 'seller'),
      'seller_set_shop_open': (text: 'close the shop', variant: 'seller'),
      'seller_shop_status': (text: 'is my shop open', variant: 'seller'),
      'hero_pending_work': (
        text: 'how many jobs are still open',
        variant: 'hero'
      ),
      'admin_pending_approvals': (
        text: 'how many are waiting for approval',
        variant: 'admin'
      ),
      'admin_today_activity': (text: 'how many orders today', variant: 'admin'),
      'admin_open_bugs': (text: 'any open bug reports', variant: 'admin'),
      'admin_open_enquiries': (
        text: 'any customer enquiries waiting',
        variant: 'admin'
      ),
      'audit_ui_sections': (text: 'audit the database', variant: 'admin'),
      'run_ux_audit': (text: 'show qa audit', variant: 'admin'),
      'read_recent_sms': (text: 'read my recent sms', variant: 'admin'),
      'summarize_last_call': (text: 'summarize last call', variant: 'admin'),
      'check_pr_status': (text: 'check pr status', variant: 'admin'),
      'open_admin_browser': (text: 'open github', variant: 'admin'),
      'check_dev_plan': (text: 'check the plan', variant: 'admin'),
      'get_app_error_logs': (text: 'check error log', variant: 'admin'),
      'rearrange_admin_layout': (text: 'approvals mela kondu va', variant: 'admin'),
    };

    test('no offline-capable tool is left without a phrasing', () {
      expect(phrases.keys.toSet(), offlineCapable);
    });

    for (final entry in phrases.entries) {
      test('${entry.key} resolves with no API call', () {
        currentAppVariant = entry.value.variant;
        final intent = ChittiLocalIntentEngine.resolve(entry.value.text);
        expect(intent?.action, entry.key, reason: entry.value.text);
      });
    }
  });

  group('the model-only half stays model-only', () {
    test('none of them can be triggered locally', () {
      currentAppVariant = 'customer';
      for (final text in <String>[
        'order 2 plate chicken biryani from Sagar Mess',
        'the wallet screen is blank and keeps crashing',
        'add 2 packs of milk to my list',
      ]) {
        final action = ChittiLocalIntentEngine.resolve(text)?.action;
        expect(needsModel.contains(action), isFalse, reason: text);
      }
    });
  });
}
