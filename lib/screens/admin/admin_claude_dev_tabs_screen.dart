// ================================================================
// admin_claude_dev_tabs_screen.dart — Claude, ChatGPT and the dev-activity
// monitor, side by side (same split pattern as admin_web_tabs_screen
// .dart's GitHub/Browser segments)
// ================================================================
// NEW (Sep 22 2026 — Nizam: "claude ku poganum new va claude create
// pannu 7th optiona but athula claude external browser or normal
// browser look la open agama browser embedded view la open aganum...
// intha development flow activity pakkurathuku claude section 2 ah
// split panni oru pakkam claude oru pakkam development activity
// monitor nu github mariye pirichuruvom").
//
// WHY A SEGMENT AND NOT TWO SEPARATE BOTTOM-NAV ITEMS
// Same reasoning as admin_web_tabs_screen.dart's own header: a 7th AND
// 8th bottom tab would crowd the bar past readability. Two segments
// inside one "Claude" tab keeps the nav honest while still giving both
// views their own one-tap slot, exactly like GitHub/Browser already do.
//
// WHY THE CLAUDE SEGMENT REUSES AdminTabbedBrowserScreen DIRECTLY
// That screen already IS the "embedded view, not an external browser"
// requirement — the Dev tab's "Claude Desktop" tile opens the exact
// same screen. Both entry points share the SAME static tab list, so
// opening Claude from either place shows the SAME persisted state —
// which is also exactly what "app close pannitu reopen pannunalum
// same stage la irukanum" asked for, and that persistence (Hive-
// adjacent SharedPreferences, url+title+active index) already exists
// there unchanged.
//
// A fresh install landing on this tab BEFORE ever tapping the Dev
// tab's tile still needs Claude open by default, not the generic
// GitHub fallback every other AdminTabbedBrowserScreen caller wants —
// see the defaultUrl/defaultTitle params passed below.
//
// KNOWN SIMPLIFICATION: AdminTabbedBrowserScreen manages its own
// WebView pause/resume purely off the app's foreground/background
// state (see its own _syncPower()) — it has no "is my segment
// currently the visible one" signal the way GitHubEmbeddedScreen/
// AdminWebBrowserScreen do via their `visible` param. So while the Dev
// Monitor segment is showing, the hidden Claude WebView keeps running
// rather than pausing. This is a real but minor cost (no crash, no
// data issue) — wiring true segment-visibility awareness into
// AdminTabbedBrowserScreen would mean touching its per-tab controller
// setup, which is a bigger change than this feature needs on day one.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/admin_shell_nav.dart';
import '../../services/admin_webview_power.dart';
import '../../services/admin_webview_session.dart';
import 'admin_tabbed_browser_screen.dart';
import 'admin_web_browser_screen.dart';
import 'chitti_dev_monitor_screen.dart';

class AdminClaudeDevTabsScreen extends StatefulWidget {
  const AdminClaudeDevTabsScreen({super.key, this.visible = true});

  final bool visible;

  /// Which segment is showing — static so re-visiting this bottom tab
  /// remembers the last segment, same contract AdminWebTabsScreen uses
  /// for its own _segment field.
  static int _segment = 0;

  static Future<bool> goBackIfPossible() {
    if (_segment == 0) {
      return AdminTabbedBrowserScreen.goBackIfPossible();
    }
    if (_segment == 1) {
      return AdminWebBrowserScreen.goBackIfPossible(sessionKey: 'chatgpt');
    }
    return Future.value(false);
  }

  @override
  State<AdminClaudeDevTabsScreen> createState() =>
      _AdminClaudeDevTabsScreenState();
}

class _AdminClaudeDevTabsScreenState extends State<AdminClaudeDevTabsScreen>
    with WidgetsBindingObserver {
  int get _segment => AdminClaudeDevTabsScreen._segment;
  Color get _bg => Theme.of(context).scaffoldBackgroundColor;
  Color get _surface => Theme.of(context).colorScheme.surface;
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _muted => Theme.of(context).colorScheme.onSurfaceVariant;
  Color get _accent => Theme.of(context).colorScheme.secondary;

  // FIX (Sep 22 2026 reaudit — grep-based). ChittiDevMonitorScreen's
  // initState() fires two GitHub API calls immediately (fetch() +
  // fetchLatestTestBuild()) — unconditionally building it below meant
  // every visit to the Claude tab cost those two calls even if the
  // admin only wanted Claude and never tapped "Dev Activity" at all.
  // Same class of "eager IndexedStack mount = unwanted reads" bug this
  // codebase has hunted down before (see _SuperAdminHomeScreenState's
  // own _visitedTabs comment) and exactly the lazy-build discipline
  // AdminWebTabsScreen already applies to its own Browser segment
  // (_browserEverShown) — mirrored here instead of reinvented.
  bool _devMonitorEverShown = false;
  bool _chatGptEverShown = false;

  bool get _webViewVisible =>
      widget.visible && (_segment == 0 || _segment == 1);

  void _syncPower() {
    unawaited(
      AdminWebViewPower.setSourceActive(
        'claude_dev_tabs',
        active: _webViewVisible,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncPower();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(
      AdminWebViewPower.setSourceActive('claude_dev_tabs', active: false),
    );
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    unawaited(
      AdminWebViewPower.setForeground(
        foreground: AdminWebViewSession.isForegroundLifecycle(state),
      ),
    );
  }

  @override
  void didUpdateWidget(AdminClaudeDevTabsScreen old) {
    super.didUpdateWidget(old);
    if (old.visible != widget.visible) _syncPower();
  }

  void _select(int index) {
    if (_segment == index) return;
    setState(() {
      AdminClaudeDevTabsScreen._segment = index;
      if (index == 1) _chatGptEverShown = true;
      if (index == 2) _devMonitorEverShown = true;
    });
    _syncPower();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _segmentBar(),
            Expanded(
              child: Stack(
                children: [
                  Offstage(
                    offstage: _segment != 0,
                    child: const AdminTabbedBrowserScreen(
                      key: ValueKey('claude_embedded_tab'),
                      defaultUrl: 'https://claude.ai/code',
                      defaultTitle: 'Claude Code',
                      embedded: true,
                    ),
                  ),
                  if (_chatGptEverShown)
                    Offstage(
                      offstage: _segment != 1,
                      child: AdminWebBrowserScreen(
                        key: const ValueKey('chatgpt_embedded_tab'),
                        initialUrl: 'https://chatgpt.com/',
                        sessionKey: 'chatgpt',
                        visible: widget.visible && _segment == 1,
                        showAppBar: false,
                      ),
                    ),
                  if (_devMonitorEverShown)
                    Offstage(
                      offstage: _segment != 2,
                      child: const ChittiDevMonitorScreen(
                        key: ValueKey('claude_dev_monitor_tab'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _segmentBar() => Container(
        color: _bg,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Row(
          children: [
            _segmentButton(0, Icons.smart_toy_outlined, 'Claude'),
            const SizedBox(width: 8),
            _segmentButton(1, Icons.chat_bubble_outline, 'ChatGPT'),
            const SizedBox(width: 8),
            _segmentButton(2, Icons.monitor_heart_outlined, 'Dev Activity'),
          ],
        ),
      );

  Widget _segmentButton(int index, IconData icon, String label) {
    final selected = _segment == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => _select(index),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? _accent.withValues(alpha: 0.16) : _surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? _accent : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: selected ? _accent : _muted),
              const SizedBox(width: 7),
              Text(
                label,
                style: GoogleFonts.outfit(
                  color: selected ? _text : _muted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens [url] in the shared Claude/dev-tools embedded browser AND
/// brings the admin to where they can actually see it -- the shell's
/// Claude bottom tab, on its Claude segment (not Dev Activity).
///
/// FIX (Sep 22 2026 reaudit — real wiring collision). Every existing
/// caller of AdminTabbedBrowserScreen.openInNewTab() (admin_ai_dev_
/// studio_screen.dart's "Open Web Console", chitti_dev_monitor_screen
/// .dart's two GitHub-link openers) was written when that screen was
/// ONLY ever reached by pushing a new route — openInNewTab()'s own
/// "already live, just refresh" branch was harmless because the live
/// instance WAS the one on screen. Now that the Claude bottom tab
/// embeds a PERMANENT instance in the shell's IndexedStack (never
/// disposed once visited), `_live` points there forever once that tab
/// has been opened even once — so those same callers, invoked from a
/// DIFFERENT bottom tab (AI Studio) or from the CO-LOCATED but
/// currently-hidden Dev Activity segment, would silently refresh an
/// instance the admin cannot see instead of navigating to it. Mirrors
/// admin_web_tabs_screen.dart's own openInAdminBrowser()/
/// openGitHubIssueInAdminTab() free functions for the identical
/// problem: switch both the outer bottom tab and the inner segment
/// BEFORE handing off to the tab-management call, so the result is
/// always the tab the admin is actually looking at.
Future<void> openInClaudeBrowserTab(
  BuildContext context,
  String url, {
  String? title,
}) async {
  AdminClaudeDevTabsScreen._segment = 0;
  AdminShellNav.openTab(AdminShellNav.claudeTabIndex);
  await AdminTabbedBrowserScreen.openInNewTab(context, url, title: title);
}

/// Brings the admin to the Claude segment showing whatever it already
/// has open, without forcing any particular URL — for entry points
/// (like the Dev tab's "In-App Browser & Dev Tools" tile) that mean
/// "show me the browser", not "open this specific page".
void switchToClaudeBrowserSegment() {
  AdminClaudeDevTabsScreen._segment = 0;
  AdminShellNav.openTab(AdminShellNav.claudeTabIndex);
}
