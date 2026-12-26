// ================================================================
// GuruOverlayService — Global "Quick Task" floating AI assistant
// ================================================================
// NEW (CTO mandate — "Quick Task Global AI Overlay / Masterstroke UX"):
// Guru used to live only inside GuruChatScreen, a full-screen route that
// disappears the moment the customer navigates away. This service keeps
// a compact chat panel alive as a single root-level OverlayEntry so it
// travels with the customer across every screen (Home, Grocery, Bike
// Booking, etc.) exactly like the CTO described a "Cowork/Quick Task"
// assistant should.
//
// Architecture (reported to Nizam before this was written, per his
// explicit request):
//   - Singleton ChangeNotifier holding the entry + chat state, so state
//     survives even if the overlay widget itself gets rebuilt/replaced.
//   - Inserted via the app's existing root `navigatorKey`
//     (app_navigator.dart) — `navigatorKey.currentState!.overlay!` gives
//     a real OverlayState with zero BuildContext plumbing required from
//     wherever `show()` is called (a FAB living in MaterialApp.builder
//     sits ABOVE the Navigator in the tree, so it has no Overlay
//     ancestor of its own — going through navigatorKey sidesteps that
//     entirely, same trick the update-flow dialogs already use via
//     `Navigator.of(context, rootNavigator: true)`).
//   - `rootOverlay` is implicit here since navigatorKey's own overlay
//     IS the root app overlay (this app has no nested Navigators above
//     it), so the entry always renders above every pushed screen.
//   - Reuses GuruApiService.sendMessage directly (not the full
//     GuruChatScreen widget, which is tightly coupled to voice capture,
//     image attachment, and full-screen layout) for a lightweight
//     text-only compact experience, matching the "compact, floating
//     panel, not full screen" requirement.
//   - Close button always confirms via a dialog before removing the
//     entry, exactly per the CTO's specified copy.
import 'dart:async' show Timer, TimeoutException, unawaited;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../app_navigator.dart';
// NOTE (Aug 27 2026): the thirteen screen imports that used to sit
// here went with _screenForSection(). Navigation targets now live in
// chitti_section_registry.dart, so this service no longer has to import
// every screen Chitti might open — which is also why adding a section
// no longer means touching this file.
// currentAppVariant — GlobalGuruFab gates Chitti's visibility on it.
import '../config/app_variant.dart';
import '../screens/chitti_call_screen.dart';
import '../screens/mobiles/listing_video_player.dart';
import '../widgets/ai_bot_avatar.dart';
import '../widgets/chitti_companion.dart';
import '../widgets/chitti_history_sheet.dart';
import '../widgets/chitti_model_picker_sheet.dart';
import '../widgets/chitti_typewriter_text.dart';
import 'ai_activation_service.dart';
import 'app_error_log_service.dart';
import 'chitti/chitti_action_executor.dart';
import 'chitti/chitti_accessibility_bridge.dart';
import 'chitti/chitti_buddy.dart';
import 'chitti/chitti_chat_intents.dart';
import 'chitti/chitti_conversation_controller.dart';
import 'chitti/chitti_dev_task_service.dart' show ChittiDevEngineTag;
import 'chitti/chitti_local_answer_service.dart';
import 'chitti/chitti_local_intent_engine.dart';
import 'chitti/chitti_orchestrator_service.dart';
import 'chitti/chitti_screen_advisor.dart';
import 'chitti/chitti_screen_loop.dart';
import 'chitti/chitti_screen_tracker.dart';
import 'chitti/chitti_screen_vision_helper.dart';
import 'chitti/chitti_speech_text_service.dart';
import 'chitti/chitti_task_chain.dart';
import 'chitti/chitti_tool_registry.dart';
import 'chitti/chitti_video_service.dart';
import 'chitti/chitti_voice_dispatch_guard.dart';
import 'chitti/chitti_voice_service.dart';
import 'chitti/laptop_remote_bridge.dart';
import 'chitti_audio_cache_service.dart';
import 'chitti_chat_history_service.dart';
import 'chitti_overlay_service.dart';
import 'chitti_work_history_service.dart';
import 'guru_api_service.dart';
import 'guru_suggestion_parser.dart';
import 'localization_service.dart';
import 'permission_service.dart';
// NEW (CTO mandate — Final Overlay Tool Wiring): same conditional
// stub/web import used everywhere else in the codebase so the overlay's
// own check_and_update_app execution reuses the exact one real
// implementation instead of a second copy.
import 'pwa_cache_platform_stub.dart'
    if (dart.library.html) 'pwa_cache_platform_web.dart';
import 'voice_booking_intent_service.dart';
import 'web_version_checker.dart';

class GuruChatTurn {
  const GuruChatTurn({
    required this.role,
    required this.text,
    this.suggestions = const [],
    this.videoId,
  });
  final String role; // 'user' | 'assistant'
  final String text;

  /// A YouTube video referenced by this reply — rendered as a tappable
  /// card that opens the same modal player the Rewards page uses.
  final String? videoId;
  // NEW (CTO mandate — Suggestion Chips): quick-reply options parsed
  // out of an assistant reply's [SUGGESTIONS: ...] tag.
  final List<String> suggestions;
}

class GuruOverlayService extends ChangeNotifier {
  GuruOverlayService._();
  static final GuruOverlayService instance = GuruOverlayService._();
  static const String kActionOnlyModeKey = 'chitti_action_only_mode';

  bool _actionOnlyMode = false;
  bool _actionOnlyModeLoaded = false;

  /// When enabled, Chitti uses the chat surface as a command console:
  /// successful actions stay silent, while ambiguity/approval questions are
  /// still shown so the agent never guesses through a consequential step.
  bool get actionOnlyMode => _actionOnlyMode;

  Future<void> _loadActionOnlyMode() async {
    if (_actionOnlyModeLoaded) return;
    final prefs = await SharedPreferences.getInstance();
    _actionOnlyMode = prefs.getBool(kActionOnlyModeKey) ?? false;
    _actionOnlyModeLoaded = true;
  }

  Future<void> setActionOnlyMode(bool enabled) async {
    _actionOnlyMode = enabled;
    _actionOnlyModeLoaded = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kActionOnlyModeKey, enabled);
    notifyListeners();
  }

  final GuruApiService _api = GuruApiService();
  // NEW (CTO mandate — Text-to-Speech): shared TTS engine for the
  // overlay panel, mirroring guru_chat_screen.dart's own instance.
  final FlutterTts _tts = FlutterTts();
  // TTS calls are fire-and-forget from several action paths. Serialize them
  // here so a fast follow-up cannot stop the previous utterance halfway
  // through, and so barge-in can cancel both the current and queued audio.
  Future<void> _speechTail = Future<void>.value();
  int _speechGeneration = 0;
  // NEW (CTO mandate — Final Overlay Tool Wiring): the same
  // regex-based service/destination parser guru_chat_screen.dart uses,
  // reused here purely for its VoiceService display-name helpers and
  // classifyYesNo() — not for local voice parsing, since the overlay's
  // mic goes straight into the same Groq tool-calling path as typed
  // text (see _GuruOverlayPanelState._onMicResult below).
  final VoiceBookingIntentService _voiceIntent = VoiceBookingIntentService();
  // NEW: the tool-call args Groq extracted but hasn't been executed
  // yet, pending the customer's explicit yes/no — exact same
  // human-in-the-loop gate as guru_chat_screen.dart's
  // _pendingAgentAction, just living on the service instead of a
  // State so it survives across screens like everything else here.
  Map<String, dynamic>? _pendingAgentAction;

  /// A multi-step plan awaiting its ONE approval — see
  /// chitti_task_chain.dart for why the gate moved here from
  /// per-step. Null whenever the ordinary single-tool path is in use,
  /// which is still the common case.
  ChittiTaskChain? _pendingTaskChain;

  /// Guards against stacked close confirmations — see [requestClose].
  bool _closeDialogOpen = false;

  /// True while a request is currently in flight (LLM/tool execution).
  bool get sending => _sending;

  // NEW (Aug 28 2026 — hands-free conversation in the bubble too).
  //
  // The controller sits on the SERVICE rather than the panel widget on
  // purpose: this bubble is global and survives navigation, and a
  // conversation that ended because the customer happened to change
  // screens mid-sentence would be exactly the wrong behaviour.
  //
  // It also has to live here because TTS lives here while the mic lives
  // in the panel — the "Chitti finished speaking, reopen the mic"
  // handoff crosses that boundary, and [onConversationWantsMic] is how.
  final ChittiConversationController conversation =
      ChittiConversationController();

  /// Set by the panel while it is mounted. Null means there is no mic
  /// to reopen, which is a normal state (bubble minimised or closed),
  /// not an error.
  VoidCallback? onConversationWantsMic;

  /// Set by the panel while it is mounted. Fires when an interrupted topic
  /// is retrieved from the queue after speech finishes.
  void Function(String topicText)? onPendingTopicReceived;

  final List<GuruChatTurn> messages = [];

  // Voice commands can arrive before the previous accessibility/model action
  // has finished. Do not drop those commands: process them in order, with a
  // small bound so a noisy microphone cannot create an unbounded backlog.
  static const int _maxQueuedCommands = 8;
  final List<String> _queuedCommands = <String>[];
  bool _drainingCommandQueue = false;

  // ── CONTINUE / NEW / HISTORY (Aug 28 2026 — Nizam: "chitti ku
  // customer app mari admin kum continue & new chat option kudu") ──
  //
  // The overlay is what the ADMIN, HERO and SELLER builds actually
  // use — the full chat screen is customer-only. It never persisted
  // anything, so closing the panel destroyed the conversation
  // outright: an admin who worked through a problem with Chitti and
  // then closed the bubble had no way back to any of it. The full
  // chat screen has had continue-or-new since launch; these three
  // builds simply never got it.
  //
  // Same store as the customer screen, so a conversation looks the
  // same wherever it is opened from and rides the Drive backup once.

  /// Whether the "continue or new?" prompt has already been answered.

  ///
  /// Deliberately separate from `_restoredThisSession`. They used to
  /// be one flag, and startNewChat() resets that one — which "Start
  /// New" on the prompt itself calls. So answering the prompt re-armed
  /// it, and the next panel rebuild asked again, and again.
  bool _resumePromptAnswered = false;

  /// Whether an earlier conversation is waiting to be resumed.
  Future<bool> hasSavedChat() => ChittiChatHistoryService.hasSavedChat();

  /// Writes the current conversation to disk.
  ///
  /// Fire-and-forget by contract: a save failure must never interrupt
  /// a reply that has already been shown.
  void persist() {
    unawaited(
      ChittiChatHistoryService.saveChat(
        messages
            .map(
              (m) => <String, dynamic>{
                'role': m.role,
                'text': m.text,
                'suggestions': m.suggestions,
                if (m.videoId != null) 'videoId': m.videoId,
              },
            )
            .toList(),
      ),
    );
  }

  /// Loads the saved conversation into the panel.
  Future<void> restoreSavedChat() async {
    final saved = await ChittiChatHistoryService.loadSavedChat();
    if (saved.isEmpty) return;
    messages
      ..clear()
      ..addAll(saved.map(_turnFromMap));
    notifyListeners();
  }

  /// Files the current conversation away and clears the panel.
  ///
  /// Archives rather than deletes — see chitti_history_sheet.dart.
  Future<void> startNewChat() async {
    persist();
    await ChittiChatHistoryService.archiveCurrentAndStartNew();
    messages.clear();
    notifyListeners();
  }

  /// Makes an archived conversation the live one.
  void applySession(List<Map<String, dynamic>> turns) {
    if (turns.isEmpty) return;
    messages
      ..clear()
      ..addAll(turns.map(_turnFromMap));
    notifyListeners();
  }

  /// True once the resume prompt has been answered, so it is not
  /// offered twice.
  bool get alreadyRestored => _resumePromptAnswered;

  /// Marks the resume prompt as answered, whichever way it went.
  void markResumeHandled() => _resumePromptAnswered = true;

  static GuruChatTurn _turnFromMap(Map<String, dynamic> m) => GuruChatTurn(
        role: (m['role'] as String?) ?? 'assistant',
        text: (m['text'] as String?) ?? '',
        suggestions: (m['suggestions'] as List?)?.cast<String>() ?? const [],
        videoId: m['videoId'] as String?,
      );
  OverlayEntry? _entry;
  bool _sending = false;
  bool _minimized = false;
  bool _autoSpeak = true;
  Offset _position = const Offset(16, 120);

  bool get isShowing => _entry != null;
  bool get isSending => _sending;
  bool get isMinimized => _minimized;
  bool get autoSpeak => _autoSpeak;
  Offset get position => _position;

  // NEW (per Nizam's request — "AI button single tap ku mic connect
  // pannividu"): one-shot flag consumed by _GuruOverlayPanelState right
  // after it mounts, so a single tap on the FAB both opens the panel
  // AND starts listening immediately — no second tap on the inner mic
  // icon needed. Reset back to false the instant it's consumed.
  bool _autoStartMicOnOpen = false;
  bool consumeAutoStartMic() {
    final value = _autoStartMicOnOpen;
    _autoStartMicOnOpen = false;
    return value;
  }

  void toggleAutoSpeak() {
    _autoSpeak = !_autoSpeak;
    if (!_autoSpeak) unawaited(_tts.stop());
    notifyListeners();
  }

  // NEW (CTO mandate — Deep Language Sync): same label/locale mapping
  // as guru_chat_screen.dart's _languageInfo(), duplicated rather than
  // shared since this service has no BuildContext of its own except
  // via navigatorKey.currentContext, and the mapping is a couple of
  // lines either way.
  ({String label, String ttsLocale}) _languageInfo() {
    final ctx = navigatorKey.currentContext;
    String code = 'en';
    if (ctx != null) {
      try {
        code = ctx.read<LocalizationService>().languageCode;
      } catch (_) {
        // Provider not reachable -- fall back to English.
      }
    }
    switch (code) {
      case 'ta':
      case 'tg':
        return (label: 'Tamil', ttsLocale: 'ta-IN');
      case 'hi':
        return (label: 'Hindi', ttsLocale: 'hi-IN');
      case 'ml':
        return (label: 'Malayalam', ttsLocale: 'ml-IN');
      default:
        return (label: 'English', ttsLocale: 'en-IN');
    }
  }

  Future<void> _speak(String text) {
    final generation = _speechGeneration;
    _speechTail = _speechTail.then((_) async {
      if (generation != _speechGeneration) return;
      await _speakNow(text, generation);
    }).catchError((Object error, StackTrace stack) {
      debugPrint('[GuruOverlayService] queued TTS failed: $error');
    });
    return _speechTail;
  }

  Future<void> _speakNow(String text, int generation) async {
    if (!_autoSpeak || text.trim().isEmpty) return;
    final speechText = ChittiSpeechTextService.prepare(text);
    try {
      final locale = _languageInfo().ttsLocale;
      if (!conversation.isActive) {
        final onlineFetcher = ChittiAudioCacheService.instance.onlineFetcher;
        if (onlineFetcher != null) {
          await ChittiAudioCacheService.instance.speak(
            speechText,
            projectId: currentAppVariant,
            locale: locale,
            fetchOnline: onlineFetcher,
          );
          return;
        }
        final played = await ChittiAudioCacheService.instance.playCached(
          speechText,
          projectId: currentAppVariant,
          locale: locale,
        );
        if (played) return;
      }
      await ChittiVoiceService.apply(_tts, locale);
      await _tts.stop();
      if (generation != _speechGeneration) return;
      // In a hands-free session the mic reopens only once playback has
      // genuinely finished — awaitSpeakCompletion is what makes the
      // future wait for that. Reopening earlier would put the mic over
      // Chitti's own voice, which is the loop the echo guard exists to
      // prevent (see chitti_conversation_controller.dart).
      if (conversation.isActive) {
        conversation.markSpeaking(speechText);
        // FIX (Aug 28 2026 — Nizam: "voice typing la ... hang aguran").
        //
        // awaitSpeakCompletion(true) makes speak() resolve only when
        // playback finishes, which is what the loop needs. But on web
        // flutter_tts does not reliably fire that completion, and when
        // it does not, this future NEVER resolves — the mic is never
        // reopened and the whole conversation freezes with no error.
        // That is the hang, and it only appears on the PWA, which is
        // why it looked intermittent.
        //
        // The timeout is a ceiling, not a guess at speech length:
        // Chitti's replies are capped at two short sentences, so 20s is
        // far beyond any real utterance. Whatever happens, the mic
        // reopens.
        await _tts.awaitSpeakCompletion(true);
        final chunks = _speechChunks(speechText);
        for (final chunk in chunks) {
          if (generation != _speechGeneration) return;
          try {
            await _tts.speak(chunk).timeout(const Duration(seconds: 20));
          } on TimeoutException {
            debugPrint('[GuruOverlayService] TTS completion never fired — '
                'continuing the conversation anyway.');
            await _tts.stop();
            break;
          }
        }
        if (conversation.afterSpeaking() == ChittiConversationStep.listen) {
          if (conversation.hasPendingTopic) {
            final pending = conversation.popPendingTopic();
            if (pending != null && onPendingTopicReceived != null) {
              onPendingTopicReceived!(pending.text);
              return;
            }
          }
          onConversationWantsMic?.call();
        }
        return;
      }
      for (final chunk in _speechChunks(speechText)) {
        if (generation != _speechGeneration) return;
        await _tts.speak(chunk);
      }
    } catch (e) {
      debugPrint('[GuruOverlayService] TTS failed: $e');
    }
  }

  /// Keep long replies interruptible and avoid a single huge Android TTS
  /// utterance being silently truncated. Sentence boundaries are preferred;
  /// the hard cap is a fallback for text without punctuation.
  List<String> _speechChunks(String text) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= 220) return <String>[normalized];
    final chunks = <String>[];
    var remaining = normalized;
    while (remaining.length > 220) {
      var cut = remaining.lastIndexOf(RegExp(r'[.!?。！？]'), 220);
      if (cut < 80) cut = remaining.lastIndexOf(' ', 220);
      if (cut <= 0) cut = 220;
      chunks.add(remaining.substring(0, cut + 1).trim());
      remaining = remaining.substring(cut + 1).trim();
    }
    if (remaining.isNotEmpty) chunks.add(remaining);
    return chunks;
  }

  // REMOVED (Aug 28 2026): _applyChittiMaleVoice() lived here AND in
  // the other Chitti surface, and both copies searched voice names for
  // the substring "male" — which Google's Android/Chrome voices never
  // contain, so both always fell through to pitching the same female
  // voice down. Voice selection and tone now live in
  // ChittiVoiceService, where the device voice tables, the saved
  // override and the tone profiles are one implementation.

  void setPosition(Offset offset) {
    _position = offset;
    notifyListeners();
  }

  void toggleMinimized() {
    _minimized = !_minimized;
    notifyListeners();
  }

  bool _suppressed = false;
  bool get isSuppressed => _suppressed;

  /// Suppresses the floating Chitti bubble & launcher FAB while a dedicated
  /// full-screen Chitti workspace (such as Multi-Chat) is active.
  void setSuppressed({required bool suppressed}) {
    if (_suppressed == suppressed) return;
    _suppressed = suppressed;
    if (suppressed && _entry != null && !_minimized) {
      _minimized = true;
    }
    notifyListeners();
  }

  // NEW (Sep 22 2026 — "Hey Chitti" background wake-word). Opens the
  // overlay, speaks [greeting] ("Sollunga boss, enna pannanum?" /
  // English equivalent), and only THEN starts the mic — deliberately
  // sequential rather than opening with autoStartMic:true and speaking
  // in parallel, so the mic is never live while Chitti's own greeting
  // is playing (the exact echo the conversation controller's
  // isSelfEcho() guard exists to filter, but simplest to just never
  // create in the first place here, since unlike a mid-conversation
  // turn there is no urgency to start listening a beat early).
  Future<void> wakeAndGreet(String greeting) async {
    show();
    await _tts.awaitSpeakCompletion(true);
    await _speak(greeting);
    if (_entry == null) return; // dismissed while the greeting was playing
    if (onConversationWantsMic != null) {
      onConversationWantsMic!.call();
    } else {
      _autoStartMicOnOpen = true;
      notifyListeners();
    }
  }

  /// Inserts the single global overlay entry. Safe to call repeatedly —
  /// a second call while already showing just brings it back from
  /// minimized instead of inserting a duplicate entry.
  void show({bool autoStartMic = false}) {
    try {
      ChittiOverlayService.instance.hide();
    } catch (_) {}
    if (autoStartMic) _autoStartMicOnOpen = true;
    if (_entry != null) {
      if (_minimized) {
        _minimized = false;
        // Re-open from minimised is exactly when something else has
        // usually been shown on top in the meantime.
        bringToFront();
      } else if (autoStartMic) {
        // Already open and expanded — still honor the mic request by
        // notifying so the panel's build picks up consumeAutoStartMic().
        notifyListeners();
      }
      return;
    }
    _entry = OverlayEntry(
      builder: (_) => const _GuruOverlayPanel(),
    );
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) {
      // Navigator not mounted yet (very early cold boot) -- give up
      // quietly rather than throw; the FAB simply won't have opened
      // anything this tap, and the next tap will work once it's ready.
      _entry = null;
      return;
    }
    overlay.insert(_entry!);
    // FIX (Sep 22 2026 reaudit — real gap found for the new "Hey
    // Chitti" wake-word's mic-contention guard, ChittiWakeWordService.
    // _onOverlayVisibilityChanged()): this fresh-open branch never
    // called notifyListeners() at all, only the "already open" branch
    // a few lines up and _forceClose() did. Nothing needed it before —
    // this service manages its own OverlayEntry imperatively rather
    // than through a Consumer/watch() — but any listener added via
    // addListener() to react to isShowing (as the wake-word service
    // now does) would silently never fire for the single most common
    // case, a fresh open.
    notifyListeners();
    // Offer to pick up where they left off (Aug 28 2026 — Nizam:
    // "admin kum continue & new chat option kudu").
    //
    // Fired HERE, from show(), and not from the panel's initState.
    // The panel is rebuilt whenever the overlay entry is lifted, so an
    // initState trigger fires again on every lift — and since the
    // dialog is itself a route, opening it caused a lift, which
    // rebuilt the panel, which opened it again. That was the stack of
    // prompts that could not be dismissed. show() runs exactly once
    // per open, which is what "per panel session" actually means.
    unawaited(_offerToResume());
    // Re-lift on every subsequent route push, so the panel does not end
    // up underneath a screen or dialog opened while it is showing.
    ChittiOverlayLift.onRoutePushed = () {
      if (_entry != null && !_minimized) bringToFront();
    };
    notifyListeners();
  }

  /// Announces a message proactively from Chitti (opens the overlay if closed,
  /// adds the message to the conversation, and speaks it out via TTS).
  void announceAssistantMessage(
    String text, {
    List<String> suggestions = const [],
  }) {
    show();
    messages.add(
      GuruChatTurn(
        role: 'assistant',
        text: text,
        suggestions: suggestions,
      ),
    );
    notifyListeners();
    persist();
    unawaited(_speak(text));
  }

  /// Speaks a reply produced by another Chitti surface without opening a
  /// second overlay or duplicating the message there. Admin Multi-Chat uses
  /// this bridge because it owns its own transcript UI but must share the
  /// same serialized, interruptible TTS channel.
  Future<void> speakAssistantMessage(String text) => _speak(text);

  /// Lifts the panel back above anything inserted after it.
  ///
  /// FIX (Aug 28 2026 — Nizam: the popup "city popup ku mela kaatama
  /// ... kela kaathu"). Overlay entries stack in insertion order, and
  /// this one is inserted once, early. Every dialog and route shown
  /// afterwards goes in ABOVE it, so the panel ends up underneath them
  /// — which looks like it opened behind the app.
  ///
  /// Position was never the problem, so moving the panel would not have
  /// fixed it. Removing and re-inserting puts it back on top, which is
  /// the only thing that does.
  void bringToFront() {
    final entry = _entry;
    if (entry == null) return;
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) return;

    // Re-entrancy guard. remove()+insert() rebuilds the panel, whose
    // initState can open a dialog, which pushes a route, which lands
    // back here. Without this the recursion is unbounded — the
    // "multiple screens opening" and the stack of close prompts.
    if (_lifting) return;
    _lifting = true;
    try {
      entry.remove();
      overlay.insert(entry);
      notifyListeners();
    } finally {
      _lifting = false;
    }
  }

  /// True while a lift is in progress. See [bringToFront].
  bool _lifting = false;

  /// Shows the CTO-mandated confirmation dialog, then removes the entry
  /// only if the customer confirms.
  ///
  /// FIX (Aug 28 2026 — Nizam: "close amuthuna multiple close dialog
  /// open agite iruku"). showDialog() is awaited, but nothing stopped a
  /// SECOND call while the first was still open — and the close button
  /// sits under a person's thumb, so a double tap stacked two dialogs,
  /// a triple tap three. Dismissing one then revealed the next, which
  /// reads as the app refusing to close.
  /// "Continue your chat, or start new?" — the same choice the full
  /// customer chat screen has always offered.
  ///
  /// Only when the panel is genuinely empty: asking mid-conversation
  /// would be an interruption. Answered once per open, whichever way
  /// it goes.
  Future<void> _offerToResume() async {
    if (_resumePromptAnswered || messages.isNotEmpty) return;
    final hasChat = await hasSavedChat();
    final latestWork = await ChittiWorkHistoryService.instance.latest();
    if (!hasChat && latestWork == null) return;
    final ctx = navigatorKey.currentContext;
    if (ctx == null || _entry == null) return;

    // Set BEFORE the await, not after: two lifts can land here in the
    // same frame, and both would pass a check made afterwards.
    _resumePromptAnswered = true;

    final resume = await showDialog<bool>(
      context: ctx,
      // Dismissable, unlike the customer screen's version. The panel
      // can be rebuilt underneath this, and a barrier that cannot be
      // tapped away turns any stray second dialog into a dead end.
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: Text(
          hasChat ? 'Continue where you left off?' : 'Resume your last work?',
          style: GoogleFonts.outfit(
            color: const Color(0xFF4A1236),
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          hasChat
              ? 'You have an earlier chat with Chitti. Continue it, or start '
                  'a new one? The old chat is kept under Past chats.'
              : 'Your last saved work is “${latestWork!.title}”. Continue it '
                  'or start a new task? Saved work is never deleted.',
          style: GoogleFonts.outfit(
            color: const Color(0xFF8A4E72),
            fontSize: 13.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(
              'Start New',
              style: TextStyle(color: Color(0xFF8A4E72)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(
              'Continue',
              style: TextStyle(color: Color(0xFFFF4FA3)),
            ),
          ),
        ],
      ),
    );

    if (resume ?? false) {
      if (hasChat) {
        await restoreSavedChat();
      } else if (latestWork != null) {
        announceAssistantMessage(
          'Last saved work: ${latestWork.title}. '
          'Tell me “continue ${latestWork.title}” to proceed.',
          suggestions: <String>[
            'Continue ${latestWork.title}',
            'Show work history',
          ],
        );
      }
    } else if (resume == false) {
      // "Start new" ARCHIVES, never deletes — the dialog above
      // promises the old chat is kept. A dismissed dialog (null)
      // touches nothing.
      await startNewChat();
    }
  }

  Future<void> requestClose() async {
    if (_closeDialogOpen) return;
    final ctx = navigatorKey.currentContext;
    if (ctx == null) {
      _forceClose();
      return;
    }
    _closeDialogOpen = true;
    try {
      final confirmed = await showDialog<bool>(
        context: ctx,
        builder: (dialogCtx) => AlertDialog(
          backgroundColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'Close Chitti AI?',
            style: GoogleFonts.outfit(
              color: const Color(0xFF4A1236),
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Text(
            'Are you sure you want to close Chitti AI?',
            style: GoogleFonts.outfit(
              color: const Color(0xFF8A4E72),
              fontSize: 13.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Color(0xFF8A4E72)),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text(
                'Close',
                style: TextStyle(color: Color(0xFFFF4FA3)),
              ),
            ),
          ],
        ),
      );
      if (confirmed ?? false) {
        _forceClose();
      }
    } finally {
      // finally, not a plain assignment after the await: a dismissed
      // route or a torn-down context throws out of showDialog, and a
      // flag left true would disable the close button for good.
      _closeDialogOpen = false;
    }
  }

  void _forceClose() {
    // Closing the panel ends the session, so the next open may ask
    // again. Nothing else re-arms it.
    _resumePromptAnswered = false;
    ChittiOverlayLift.onRoutePushed = null;
    _entry?.remove();
    _entry = null;
    notifyListeners();
  }

  Future<String> _resolveApiKey() async {
    final ctx = navigatorKey.currentContext;
    if (ctx != null) {
      try {
        final key = ctx.read<AiActivationService>().apiKey;
        if (key.trim().isNotEmpty) return key.trim();
      } catch (_) {}
    }
    try {
      final backend = await _api.resolveBackendDirect();
      if (backend != null && backend.key.trim().isNotEmpty) {
        return backend.key.trim();
      }
    } catch (_) {}
    return '';
  }

  Future<bool> _tryHandleOrchestratorCommand(String raw) async {
    final lower = raw.toLowerCase().trim();
    final orch = ChittiOrchestratorService.instance;
    if (lower == 'status' ||
        lower == 'agents' ||
        lower == 'agent status' ||
        lower.contains('என்ன நடக்குது')) {
      await orch.init();
      messages.add(GuruChatTurn(role: 'assistant', text: orch.statusSummary()));
      return true;
    }
    final stopMatch = RegExp(r'^stop\s+agent\s+([1-4])$').firstMatch(lower);
    if (stopMatch != null) {
      final slot = int.parse(stopMatch.group(1)!);
      final ok = orch.stopAgent(slot);
      messages.add(
        GuruChatTurn(
          role: 'assistant',
          text: ok
              ? 'Agent $slot stopped.'
              : 'Agent $slot is not currently active.',
        ),
      );
      return true;
    }
    final approveMatch =
        RegExp(r'^approve\s+agent\s+([1-4])$').firstMatch(lower);
    if (approveMatch != null) {
      final slot = int.parse(approveMatch.group(1)!);
      final ok = await orch.approveAgent(slot);
      messages.add(
        GuruChatTurn(
          role: 'assistant',
          text: ok
              ? 'Agent $slot approved.'
              : 'Agent $slot is not waiting for approval.',
        ),
      );
      return true;
    }
    return false;
  }

  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (_sending || _drainingCommandQueue) {
      if (_queuedCommands.length < _maxQueuedCommands) {
        _queuedCommands.add(trimmed);
        debugPrint(
          '[Chitti] queued voice command (${_queuedCommands.length}/'
          '$_maxQueuedCommands): $trimmed',
        );
      } else {
        debugPrint('[Chitti] command queue full; dropping newest command');
      }
      return;
    }

    _drainingCommandQueue = true;
    try {
      await _processMessage(trimmed);
      while (_queuedCommands.isNotEmpty) {
        final next = _queuedCommands.removeAt(0);
        await _processMessage(next);
      }
    } finally {
      _drainingCommandQueue = false;
    }
  }

  Future<void> _processMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _sending) return;
    await _loadActionOnlyMode();

    final orchestrator = ChittiOrchestratorService.instance;
    orchestrator.recordConversationTurn(trimmed);
    final sharedContext = orchestrator.sharedContextFor(trimmed);

    messages.add(GuruChatTurn(role: 'user', text: trimmed));
    _sending = true;
    notifyListeners();

    final orchHandled = await _tryHandleOrchestratorCommand(trimmed);
    if (orchHandled) {
      _sending = false;
      notifyListeners();
      return;
    }

    final apiKey = await _resolveApiKey();

    // NEW (CTO mandate — Final Overlay Tool Wiring): if a tool call is
    // awaiting confirmation, this message IS the yes/no answer — never
    // re-run agent-action extraction on it. Exact same gate as
    // guru_chat_screen.dart's _sendMessage.
    // A multi-step plan waiting on its single approval. Checked BEFORE
    // the single-action gate below because a chain, once approved,
    // consumes this turn entirely — see chitti_task_chain.dart.
    if (_pendingTaskChain != null) {
      final decision = _voiceIntent.classifyYesNo(trimmed);
      final chain = _pendingTaskChain!;
      if (decision == VoiceYesNo.yes) {
        _pendingTaskChain = null;
        chain.approve();
        await _runTaskChain(chain);
        _sending = false;
        notifyListeners();
        return;
      } else if (decision == VoiceYesNo.no) {
        _pendingTaskChain = null;
        chain.abort();
        messages
            .add(GuruChatTurn(role: 'assistant', text: chain.summaryText()));
        _sending = false;
        notifyListeners();
        unawaited(_speak(chain.summaryText()));
        return;
      }
      // Unclear — drop the stale plan rather than running something
      // the admin never actually agreed to, and treat this as a new
      // message.
      _pendingTaskChain = null;
    }

    if (_pendingAgentAction != null) {
      final decision = _voiceIntent.classifyYesNo(trimmed);
      final pending = _pendingAgentAction!;
      if (decision == VoiceYesNo.yes) {
        _pendingAgentAction = null;
        unawaited(
          _logGuruAnalyticsEvent(
            eventType: 'intent_resolved',
            action: pending['action'] as String?,
            args: pending,
            resolved: true,
          ),
        );
        await _executePendingAction(pending);
        _sending = false;
        notifyListeners();
        return;
      } else if (decision == VoiceYesNo.no) {
        _pendingAgentAction = null;
        unawaited(
          _logGuruAnalyticsEvent(
            eventType: 'intent_resolved',
            action: pending['action'] as String?,
            args: pending,
            resolved: false,
          ),
        );
        messages.add(
          const GuruChatTurn(
            role: 'assistant',
            text: 'Okay, cancelled — let me know if you need anything else.',
          ),
        );
        _sending = false;
        notifyListeners();
        return;
      }
      // Unclear -- drop the stale pending action, fall through and
      // treat this as a brand-new message instead.
      _pendingAgentAction = null;
    }

    if (currentAppVariant == 'admin') {
      final bridge = LaptopRemoteBridge.instance;
      if (bridge.hasPendingConfirmation) {
        final decision = _voiceIntent.classifyYesNo(trimmed);
        if (decision != VoiceYesNo.unclear) {
          final approved = decision == VoiceYesNo.yes;
          await bridge.sendConfirmationDecision(approved: approved);
          final reply = approved
              ? 'Laptop action approved and sent.'
              : 'Laptop action denied.';
          messages.add(GuruChatTurn(role: 'assistant', text: reply));
          _sending = false;
          notifyListeners();
          unawaited(_speak(reply));
          return;
        }
      }
      final laptopParsed = LaptopRemoteCommandParser.stripLaptopPrefix(trimmed);
      if (laptopParsed.explicitLaptopTarget) {
        if (!bridge.isReady) {
          const reply =
              'Laptop remote bridge connect ஆகல. Laptop Control -> View -> Keep Active ON + PIN unlock பண்ணுங்க.';
          messages.add(const GuruChatTurn(role: 'assistant', text: reply));
          _sending = false;
          notifyListeners();
          unawaited(_speak(reply));
          return;
        }
        final payload = LaptopRemoteCommandParser.parseVoiceCommand(
          laptopParsed.innerCommand,
        );
        final outcome = await bridge.sendCommandWithFeedback(payload);
        final reply = outcome.toSpokenSummary().trim().isEmpty
            ? 'Laptop command sent.'
            : outcome.toSpokenSummary();
        messages.add(GuruChatTurn(role: 'assistant', text: reply));
        _sending = false;
        notifyListeners();
        unawaited(_speak(reply));
        return;
      }
    }

    // TIER 1 — the on-device intent engine (Aug 28 2026).
    //
    // Check in-app routes & local commands FIRST so phrases like
    // "open wallet" or "open orders" navigate inside the app instead of
    // being hijacked by external Accessibility ScreenLoop ("open ...").
    if (trimmed.isNotEmpty) {
      final local = ChittiLocalIntentEngine.resolve(trimmed);
      if (local != null) {
        debugPrint(
          '[Chitti] local intent "${local.action}" via "${local.matched}" '
          '(${local.confidence.toStringAsFixed(2)}) — no API call.',
        );
        final acted =
            await _dispatchAgentAction(local.args, source: 'local_engine');
        if (acted) {
          _sending = false;
          notifyListeners();
          return;
        }
      }
    }

    // External phone-control path (Accessibility ScreenLoop) for commands
    // that did not match an in-app route (e.g. "open calculator").
    if (await _tryHandleScreenAutomation(trimmed)) {
      _sending = false;
      notifyListeners();
      return;
    }

    // TIER 1.5 — see guru_chat_screen.dart's twin for the reasoning.
    // Only when there is no key: with one, the model answers better.
    unawaited(ChittiVideoService.ensureLoaded());

    // TALK turns work with or without a key — see the twin in
    // guru_chat_screen.dart.
    final talk = ChittiChatIntents.handle(
      trimmed,
      languageCode: _languageInfo().label == 'Tamil' ? 'ta' : 'en',
    );
    if (talk != null) {
      if (_actionOnlyMode) {
        _sending = false;
        notifyListeners();
        return;
      }
      messages.add(
        GuruChatTurn(
          role: 'assistant',
          text: talk.text,
          suggestions: talk.suggestions,
          videoId: talk.videoId,
        ),
      );
      _sending = false;
      notifyListeners();
      unawaited(_speak(talk.text));
      persist();
      return;
    }

    if (apiKey.trim().isEmpty) {
      final local = await ChittiLocalAnswerService.answerWithScreen(
        trimmed,
        languageCode: _languageInfo().label == 'Tamil' ? 'ta' : 'en',
      );
      if (local != null) {
        if (_actionOnlyMode) {
          _sending = false;
          notifyListeners();
          return;
        }
        messages.add(
          GuruChatTurn(
            role: 'assistant',
            text: local.text,
            suggestions: local.suggestions,
          ),
        );
        _sending = false;
        notifyListeners();
        unawaited(_speak(local.text));
        persist();
        return;
      }
    }

    // NEW (CTO mandate — Final Overlay Tool Wiring): same Groq
    // function-calling attempt guru_chat_screen.dart makes before
    // falling back to plain chat, so the overlay can book rides and
    // navigate the app too, not just talk about them.
    final acted = await _tryAgentActionFromText(trimmed, apiKey);
    if (acted) {
      _sending = false;
      notifyListeners();
      return;
    }

    // NEW (Sep 10 2026 — Nizam: "chitti ku current screen la yenna
    // nadakuthunu theriyanum gemini vision model moolama ... Chitti
    // confuse agumbothu"). Reached only here — after the local intent
    // engine AND a model tool-call attempt both failed to resolve
    // anything — which is exactly what "confused" means for this
    // trigger. Admin-only (the ask was specifically about dev/admin
    // work), and a real, billed Gemini vision call, so it only ever
    // fires on this already-rare "nothing else worked" path, never on
    // every message. A null result (no vision key configured, capture
    // failed, or Gemini genuinely couldn't answer from the screenshot)
    // falls through to the existing plain-chat reply unchanged.
    if (currentAppVariant == 'admin') {
      try {
        final visionAnswer =
            await ChittiScreenVisionHelper.describeCurrentScreen(
          question: trimmed,
          isTamil: _languageInfo().label == 'Tamil',
        );
        if (visionAnswer != null && visionAnswer.trim().isNotEmpty) {
          if (_actionOnlyMode) {
            _sending = false;
            notifyListeners();
            return;
          }
          messages.add(
            GuruChatTurn(role: 'assistant', text: visionAnswer),
          );
          unawaited(_speak(visionAnswer));
          persist();
          _sending = false;
          notifyListeners();
          return;
        }
      } catch (e) {
        debugPrint('[GuruOverlayService] screen vision fallback failed: $e');
      }
    }

    final history = messages
        .map((m) => {'role': m.role, 'content': m.text})
        .toList(growable: false);
    final promptHistory = <Map<String, String>>[
      if (sharedContext.isNotEmpty)
        {'role': 'system', 'content': sharedContext},
      ...history,
    ];

    try {
      if (_actionOnlyMode) {
        _sending = false;
        notifyListeners();
        return;
      }
      final rawReply = await _api.sendMessage(
        message: trimmed,
        history: promptHistory,
        // Admin model selection is resolved by GuruApiService from the
        // persisted provider. The customer-only personal key override must
        // not force that key through the default Groq endpoint.
        apiKeyOverride: currentAppVariant == 'admin' ? null : apiKey,
        languageLabel: _languageInfo().label,
      );
      final parsed = GuruSuggestionParser.parse(rawReply);
      final replySuggestions = parsed.suggestions.isNotEmpty
          ? parsed.suggestions
          : ChittiChatIntents.fallback(
              text: parsed.text,
              languageCode: _languageInfo().label == 'Tamil' ? 'ta' : 'en',
            ).suggestions;
      // See the twin in guru_chat_screen.dart: a clip belongs under a
      // model reply too, not only under a local one.
      messages.add(
        GuruChatTurn(
          role: 'assistant',
          text: parsed.text,
          suggestions: replySuggestions,
          videoId: ChittiVideoService.findFor(trimmed)?.videoId,
        ),
      );
      unawaited(_speak(parsed.text));
      persist();
    } catch (e) {
      messages.add(
        const GuruChatTurn(
          role: 'assistant',
          text:
              'Chitti AI is temporarily unavailable. Please try again shortly.',
        ),
      );
    } finally {
      _sending = false;
      notifyListeners();
    }
  }

  bool _isScreenAutomationCommand(String value) {
    final lower = value.toLowerCase().trim();
    return lower.startsWith('auto ') ||
        lower.startsWith('do ') ||
        lower.startsWith('open ') ||
        lower.startsWith('tap ') ||
        lower.startsWith('scroll ') ||
        lower.startsWith('browser ') ||
        lower == 'back' ||
        lower == 'go back' ||
        lower == 'next' ||
        lower == 'go next' ||
        lower == 'forward' ||
        lower == 'go forward' ||
        lower == 'home' ||
        lower == 'go home' ||
        lower == 'continue' ||
        lower == 'resume' ||
        lower == 'proceed' ||
        lower == 'keep going' ||
        lower == 'தொடரு' ||
        lower == 'தொடர்ந்து செய்' ||
        lower == 'continue பண்ணு' ||
        lower == 'continue pannu';
  }

  Future<bool> _tryHandleScreenAutomation(String raw) async {
    if (!_isScreenAutomationCommand(raw)) return false;

    final goal = raw
        .replaceFirst(RegExp(r'^(auto|do)\s+', caseSensitive: false), '')
        .trim();
    if (goal.isEmpty) return false;

    // Keep a small native status mirror alive when the admin leaves this
    // Activity. The Flutter panel remains the detailed source of truth.
    unawaited(
      ChittiAccessibilityBridge.instance.setChittiStatus('Working on: $goal'),
    );

    final orchestrator = ChittiOrchestratorService.instance;
    final lowerGoal = goal.toLowerCase();
    final isContinue = lowerGoal == 'continue' ||
        lowerGoal == 'resume' ||
        lowerGoal == 'proceed' ||
        lowerGoal == 'keep going' ||
        lowerGoal == 'தொடரு' ||
        lowerGoal == 'தொடர்ந்து செய்' ||
        lowerGoal == 'continue பண்ணு' ||
        lowerGoal == 'continue pannu';
    if (isContinue) {
      final active = orchestrator.slots
          .where((task) =>
              task.isActive && task.kind == ChittiSubAgentKind.uiAutomation)
          .toList(growable: false);
      if (active.isNotEmpty) {
        final task = active.first;
        if (task.status == ChittiSubAgentStatus.waitingApproval) {
          final approved = await orchestrator.approveAgent(task.slot);
          messages.add(
            GuruChatTurn(
              role: 'assistant',
              text: approved
                  ? 'Continuing Agent ${task.slot} after approval.'
                  : 'Agent ${task.slot} could not be resumed.',
            ),
          );
        } else {
          messages.add(
            GuruChatTurn(
              role: 'assistant',
              text:
                  'Agent ${task.slot} is already running; no duplicate phone task was started.',
            ),
          );
        }
        persist();
        notifyListeners();
        return true;
      }
      final previousGoal = orchestrator.latestUiAutomationGoal;
      if (previousGoal == null || previousGoal.trim().isEmpty) {
        messages.add(
          const GuruChatTurn(
            role: 'assistant',
            text: 'No paused phone task is available. Give the next command.',
          ),
        );
        persist();
        notifyListeners();
        return true;
      }
      return _tryHandleScreenAutomation('auto $previousGoal');
    }

    var assignedSlot = 0;

    Future<String> processResult(
      ChittiLoopResult result,
      bool Function() isCancelled,
    ) async {
      if (result.ending == ChittiLoopEnding.awaitingConfirmation &&
          result.pendingStep != null &&
          assignedSlot > 0) {
        final pendingStep = result.pendingStep!;
        final pendingScreen = result.pendingScreen;
        unawaited(
          ChittiAccessibilityBridge.instance
              .setChittiStatus('Approval needed: ${result.pendingReason}'),
        );
        orchestrator.markWaitingApproval(
          slot: assignedSlot,
          reason: result.pendingReason.isNotEmpty
              ? result.pendingReason
              : 'Waiting for approval before the next phone action.',
          onApprove: () async {
            if (isCancelled()) return 'Cancelled';
            final approved = await ChittiScreenLoop.performApproved(
              pendingStep,
              approvedScreen: pendingScreen,
            );
            if (!approved) {
              return 'Approved action failed or the screen changed.';
            }
            final resumed = await ChittiScreenLoop.run(
              goal,
              previousSteps: <String>[
                ...result.transcript,
                '${pendingStep.action} ${pendingStep.target}'.trim(),
              ],
              isCancelled: isCancelled,
            );
            return processResult(resumed, isCancelled);
          },
        );
      }

      final summary = result.transcript.isNotEmpty
          ? result.transcript.join('\n')
          : 'Completed ${result.stepsTaken} phone step(s).';
      final message = result.ending == ChittiLoopEnding.awaitingConfirmation
          ? 'Approval is required before the next phone action.'
          : result.ending == ChittiLoopEnding.goalReached
              ? 'Completed: $summary'
              : 'Phone task ${result.ending.name}: $summary';
      if (result.ending != ChittiLoopEnding.awaitingConfirmation) {
        unawaited(ChittiAccessibilityBridge.instance.setChittiStatus(null));
      }
      messages.add(GuruChatTurn(role: 'assistant', text: message));
      persist();
      notifyListeners();
      return message;
    }

    final slot = await orchestrator.dispatch(
      goal: goal,
      kind: ChittiSubAgentKind.uiAutomation,
      needsScreenLock: true,
      onAssigned: (value) => assignedSlot = value,
      runner: (isCancelled, reportProgress) async {
        const prefix = 'Reading the phone screen for';
        final update = '$prefix "$goal"...';
        reportProgress(update);
        unawaited(
          ChittiAccessibilityBridge.instance.setChittiStatus(update),
        );
        final result = await ChittiScreenLoop.run(
          goal,
          isCancelled: isCancelled,
        );
        return processResult(result, isCancelled);
      },
    );

    final queuedText = slot > 0
        ? 'Phone task assigned to Agent $slot. I will execute it through the accessibility screen loop.'
        : 'Phone task queued behind the active device task.';
    messages.add(GuruChatTurn(role: 'assistant', text: queuedText));
    persist();
    notifyListeners();
    return true;
  }

  // NEW (CTO mandate — Final Overlay Tool Wiring): asks Groq whether
  // this text is a clear booking/navigation/update request; if so,
  // stores it as the pending action and posts a confirmation message
  // with Yes/No chips instead of executing immediately. Mirrors
  // guru_chat_screen.dart's _tryAgentActionFromText exactly, adapted to
  // this service's ChangeNotifier-based state instead of setState.
  /// Whether a tool call is waiting on the customer's yes/no. The
  /// hands-free loop must never end while one is outstanding.
  bool get hasPendingAgentAction => _pendingAgentAction != null;

  bool get hasPendingTaskChain => _pendingTaskChain != null;

  /// Offers a multi-step plan for its single up-front approval.
  ///
  /// Returns false when [stepArgs] is not chain-shaped (one step, or
  /// over the cap) so the caller falls back to the ordinary
  /// single-tool path — see ChittiTaskChain.tryBuild.
  bool proposeTaskChain(List<Map<String, dynamic>> stepArgs) {
    final chain = ChittiTaskChain.tryBuild(stepArgs);
    if (chain == null) return false;

    // RULE 1 — an all-read plan has nothing to approve, so it just
    // runs. Only a plan that touches something gated stops for a yes.
    if (!chain.requiresConfirmation(ChittiToolRegistry.requiresConfirmation)) {
      chain.approve();
      unawaited(_runTaskChain(chain));
      return true;
    }

    final preview = chain.previewText(_confirmationTextFor);
    _pendingTaskChain = chain;
    messages.add(
      GuruChatTurn(
        role: 'assistant',
        text: preview,
        suggestions: const ['Yes, do it all', 'No, cancel'],
      ),
    );
    notifyListeners();
    unawaited(_speak(preview));
    return true;
  }

  /// Runs an APPROVED chain to completion, or to its first failure.
  ///
  /// Each step goes through the same _executePendingAction the
  /// single-tool path uses, so a chained call behaves identically to
  /// the same tool called alone — including its own screen pushes and
  /// spoken replies. The only thing this adds is the sequencing and
  /// RULE 2's hard stop.
  Future<void> _runTaskChain(ChittiTaskChain chain) async {
    if (!chain.isApproved) return;
    while (!chain.isFinished) {
      final step = chain.currentStep;
      if (step == null) break;
      final result = await _executePendingAction(step.args);
      chain.completeCurrentStep(success: result);
    }
    final summary = chain.summaryText();
    messages.add(GuruChatTurn(role: 'assistant', text: summary));
    notifyListeners();
    persist();
    unawaited(_speak(summary));
  }

  /// Cuts Chitti off mid-sentence (barge-in), and tells the controller
  /// so the echo guard stops filtering.
  Future<void> stopSpeaking() async {
    _speechGeneration++;
    conversation.markSpokenDone();
    await _tts.stop();
  }

  /// Runs a tool call the on-device engine resolved from speech.
  ///
  /// Separate from sendMessage() on purpose: the utterance never
  /// becomes a chat message and never reaches Groq, because the intent
  /// is already known. Exposed here because the voice capture lives in
  /// the panel widget, which has no access to the private dispatcher.
  Future<void> runVoiceIntent(Map<String, dynamic> args) =>
      _dispatchAgentAction(args, source: 'local_engine_voice');

  /// Posts an assistant turn from outside this class — used by the
  /// voice path to show a transcript the engine was not confident
  /// about, so the customer can correct it instead of having it sent
  /// blind.
  void addAssistantTurn(String text, {List<String> suggestions = const []}) {
    messages.add(
      GuruChatTurn(role: 'assistant', text: text, suggestions: suggestions),
    );
    notifyListeners();
  }

  Future<bool> _tryAgentActionFromText(String input, String apiKey) async {
    if (input.isEmpty) return false;
    Map<String, dynamic>? args;
    try {
      args = await _api.extractAgentAction(
        message: input,
        apiKeyOverride: currentAppVariant == 'admin' ? null : apiKey,
      );
    } catch (e) {
      debugPrint('[GuruOverlayService] extractAgentAction failed: $e');
    }
    if (args == null) return false;
    return _dispatchAgentAction(args, source: 'groq');
  }

  /// Runs one resolved tool call, wherever it came from — the local
  /// engine or Groq. Mirrors guru_chat_screen.dart's dispatcher; see
  /// that file for why this is split out. [source] is logged so the
  /// local engine's hit rate is measurable rather than guessed at.
  Future<bool> _dispatchAgentAction(
    Map<String, dynamic> args, {
    required String source,
  }) async {
    final action = args['action'] as String?;
    // REPLACED (Aug 27 2026 — Nizam: "a to z namma app la yenna
    // sonnalum avan panna therila").
    //
    // THIS LIST WAS THE BUG. It named six actions while the model was
    // being offered nine, so create_service_request, report_app_bug and
    // analyze_screen_with_vision were described to the model, correctly
    // called by it, and then dropped right here — the customer got a
    // paragraph instead of an order. book_transport happened to be in
    // the list, which is exactly why the agent felt like it only
    // understood taxi and transport.
    //
    // The allow-list now comes from ChittiToolRegistry, the same source
    // that builds the tool schemas, so the two can no longer disagree.
    if (!ChittiToolRegistry.isKnownAction(action) ||
        !ChittiToolRegistry.isAllowedFor(action)) {
      return false;
    }

    // NEW (CTO mandate — "Autonomous Interaction Rule"): mirrors
    // guru_chat_screen.dart's identical change exactly — confirmation
    // gates removed for every action except Scenario A (final
    // payment/booking confirmation, which lives entirely on the
    // destination screen's own Confirm button / SOS's KYC gate, both
    // untouched) and Scenario B (genuine ambiguity, handled via
    // suggestion chips in the plain-chat fallback, not this gate).
    //
    // UPDATED (Aug 27 2026): the confirm-or-not decision is now a
    // property of the tool itself (ChittiTool.requiresConfirmation)
    // rather than a list of action names repeated here and in
    // guru_chat_screen.dart. Per Nizam: confirm ONLY for money and for
    // cancellations — create_service_request and cancel_order today.
    // The Scenario-A path below is therefore genuinely reached now,
    // not dead defensive code.
    if (!ChittiToolRegistry.requiresConfirmation(action)) {
      final logArgs = <String, dynamic>{...args, 'source': source};
      unawaited(
        _logGuruAnalyticsEvent(
          eventType: 'intent_resolved',
          action: action,
          args: logArgs,
          resolved: true,
        ),
      );
      await _executePendingAction(args);
      return true;
    }

    _pendingAgentAction = args;
    messages.add(
      GuruChatTurn(
        role: 'assistant',
        text: _confirmationTextFor(args),
        suggestions: const ['Yes, proceed', 'No, cancel'],
      ),
    );
    notifyListeners();
    unawaited(_speak(_confirmationTextFor(args)));
    return true;
  }

  // NEW (CTO mandate — Admin AI Co-Pilot Foundation, Option 1: Analytics
  // Logging): mirrors guru_chat_screen.dart's _logGuruAnalyticsEvent
  // exactly, adapted to this service having no BuildContext of its own
  // (uses the existing no-context _languageInfo() this service already
  // has, same as its languageLabel usage in sendMessage() above). Purely
  // additive — does not alter any existing method's behavior or
  // signature.
  // ONE WRITE PER ACTIVITY (Aug 28 2026 — Nizam's WhatsApp model:
  // "customer ovvoru interaction um 2 place ah record agum ... one time
  // nadantha activity ah ... summa adikadi database disturb
  // pannakudathu").
  //
  // This used to fire TWICE per action: `intent_requested` the moment
  // Chitti decided, then `intent_resolved` when it finished — two
  // documents for one thing that happened. A thousand customers using
  // Chitti twenty times a day is 40,000 writes against a 20,000/day
  // free quota, and it fired even for the purely on-device Tier 1
  // actions, so the cheapest path in the app was the one paying the
  // database bill.
  //
  // An activity is now recorded ONCE, on completion. That is the record
  // admin needs for history and demand analytics, and the same event
  // the customer's own copy is built from.
  Future<void> _logGuruAnalyticsEvent({
    required String eventType,
    String? action,
    Map<String, dynamic>? args,
    bool? resolved,
  }) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      final languageLabel = _languageInfo().label;
      await FirebaseFirestore.instance
          .collection('guru_analytics')
          .add(<String, dynamic>{
        'customerId': uid,
        'source': 'overlay',
        'eventType': eventType,
        'intent': action,
        if (args?['section'] != null) 'section': args!['section'],
        if (args?['service'] != null) 'serviceType': args!['service'],
        if (resolved != null) 'resolved': resolved,
        if (languageLabel.isNotEmpty) 'languageUsed': languageLabel,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('[GuruOverlayService] analytics log failed: $e');
    }
  }

  // Only reached for tools ChittiToolRegistry marks
  // requiresConfirmation — money and cancellations. The wording names
  // exactly what is about to happen, because this is the last checkpoint
  // before a real charge or an irreversible cancel.
  String _confirmationTextFor(Map<String, dynamic> args) {
    switch (args['action'] as String?) {
      case 'create_service_request':
        final items = (args['items'] as String?)?.trim() ?? 'your request';
        final vendor = (args['vendor'] as String?)?.trim();
        final label = ChittiActionExecutor.requestTypeLabel(
          args['request_type'] as String?,
        );
        return vendor != null && vendor.isNotEmpty
            ? 'I\'ll place a $label for "$items" from $vendor and send it to '
                'nearby Heroes — should I proceed?'
            : 'I\'ll place a $label for "$items" and send it to nearby '
                'Heroes — should I proceed?';
      case 'cancel_order':
        return "I'll cancel your current order — this cannot be undone. "
            'Should I go ahead?';
      case 'book_transport':
        final dest = (args['destination'] as String?)?.trim();
        return dest != null && dest.isNotEmpty
            ? 'Shall I set up that booking to $dest again?'
            : 'Shall I set up that booking again?';
      // NEW (Sep 9 2026 — Nizam: "chitti antha popup chat la nana
      // sonnatha type panni itha plan ok va nu enkita approve
      // kekkatum"). Before this, create_dev_task fell through to the
      // generic 'Should I proceed?' — the admin had to trust that
      // Chitti extracted the right title/description from a spoken or
      // typed request before it opened a real GitHub issue that kicks
      // off a real coding run. Now it echoes back exactly what will be
      // submitted, so the admin is confirming the actual plan, not a
      // blind yes/no.
      case 'create_dev_task':
        final title = (args['title'] as String?)?.trim() ?? '(untitled)';
        final desc = (args['description'] as String?)?.trim() ?? '';
        // NEW (Sep 17 2026): engine now defaults to Claude but can be
        // Gemini/Antigravity — say which one out loud so the admin is
        // confirming who actually does the work, not assuming Claude.
        final engineLabel =
            ChittiDevEngineTag.fromName(args['engine'] as String?).label;
        return "Here's the plan I'll send to $engineLabel:\n\n"
            '"$title"\n$desc\n\n'
            'Should I create this dev task?';
      // NEW (Sep 16 2026): propose_dev_plan/approve_dev_plan are the two
      // halves of the plan-first flow and both requiresConfirmation —
      // without a case here they silently fell through to the generic
      // 'Should I proceed?', which loses exactly the "confirm the real
      // content, not a blind yes/no" property create_dev_task was fixed
      // to have above.
      case 'propose_dev_plan':
        final title = (args['title'] as String?)?.trim() ?? '(untitled)';
        final desc = (args['description'] as String?)?.trim() ?? '';
        // NEW (Sep 18 2026): propose_dev_plan now takes the same
        // 'engine' arg create_dev_task does — say which one out loud,
        // same reasoning as create_dev_task above.
        final planEngineLabel =
            ChittiDevEngineTag.fromName(args['engine'] as String?).label;
        return "Here's what I'll ask $planEngineLabel to audit and plan "
            '(no code yet):\n\n"$title"\n$desc\n\n'
            'Should I open this?';
      case 'approve_dev_plan':
        final note = (args['note'] as String?)?.trim();
        // approve_dev_plan resolves the actual engine at execution time
        // via ChittiDevTaskService.readLastPlanEngine() (an async prefs
        // read) — this confirmation-text builder is synchronous, so it
        // deliberately stays engine-neutral here rather than guessing
        // wrong the way a hardcoded "Claude" did before.
        return note != null && note.isNotEmpty
            ? "I'll tell the assigned engine to go ahead and build the "
                'approved plan, with this extra note: "$note" — should I '
                'send it?'
            : "I'll tell the assigned engine to go ahead and build the "
                'approved plan — should I send it?';
      case 'create_dev_task_from_error':
        final errorEngineLabel =
            ChittiDevEngineTag.fromName(args['engine'] as String?).label;
        return 'I found the on-device error log. Shall I ask $errorEngineLabel '
            'to audit this error and propose a fix on GitHub (no code yet)?';
      default:
        return 'Should I proceed?';
    }
  }

  // REWRITTEN (Aug 27 2026): this switch used to be the overlay's own
  // half-copy of guru_chat_screen.dart's handlers, and every tool the
  // chat screen gained had to be remembered here separately — which is
  // exactly how the overlay ended up unable to place orders.
  //
  // Now every shared tool runs through ChittiActionExecutor, and this
  // method only does what is genuinely overlay-specific: render the
  // result into GuruChatTurns and push on navigatorKey. The single
  // exception is check_and_update_app, whose PWA-vs-native branch needs
  // this class's own message plumbing mid-flight.
  /// Returns whether the tool actually succeeded.
  ///
  /// The single-tool callers ignore this (a human reads the reply); a
  /// chain needs it for RULE 2 — see chitti_task_chain.dart.
  Future<bool> _executePendingAction(Map<String, dynamic> args) async {
    final action = args['action'] as String?;

    if (action == 'check_and_update_app') {
      await _actOnUpdateAction();
      return true;
    }

    final context = navigatorKey.currentContext;
    if (context == null) {
      // No mounted Navigator (very early cold boot). Saying nothing is
      // right here — the overlay is not visible yet either.
      debugPrint('[GuruOverlayService] no context for "$action"');
      return false;
    }

    final result = await ChittiActionExecutor.execute(args, context: context);

    if (result.text.isNotEmpty && !_actionOnlyMode) {
      final quip = ChittiBuddy.quipAfterAction(
        languageCode: _languageInfo().label == 'Tamil' ? 'ta' : 'en',
        saying: result.text,
      );
      // Same comfort layer as the full chat screen — a setback still
      // gets acknowledged when the joke gate silences itself.
      final comfort = quip ??
          ChittiBuddy.comfortAfterSetback(
            languageCode: _languageInfo().label == 'Tamil' ? 'ta' : 'en',
            saying: result.text,
          );
      final text = comfort == null ? result.text : '${result.text} $comfort';
      messages.add(
        GuruChatTurn(
          role: 'assistant',
          text: text,
          suggestions: result.suggestions,
          videoId: result.videoId,
        ),
      );
      notifyListeners();
      persist();
      // Same read-vs-speak split as the full chat screen: Thanglish is
      // shown in Latin but must be spoken in Tamil to pronounce.
      unawaited(_speak(result.spokenTextOverride ?? text));
    }

    // A tool that resolved into another tool needing a yes (today:
    // repeat_last_order → create_service_request). Routed through the
    // same confirmation path a directly-called write tool uses, rather
    // than a second bespoke prompt.
    final pending = result.pendingConfirmAction;
    if (pending != null) {
      _pendingAgentAction = pending;
      messages.add(
        GuruChatTurn(
          role: 'assistant',
          text: _confirmationTextFor(pending),
          suggestions: const ['Yes, proceed', 'No, cancel'],
        ),
      );
      notifyListeners();
      unawaited(_speak(_confirmationTextFor(pending)));
      return result.success;
    }

    final open = result.openScreen;
    if (open != null) {
      final navState = navigatorKey.currentState;
      if (navState != null) {
        unawaited(
          navState.push(
            ChittiNav.routeForBuilder<void>(open, result.openScreenLabel),
          ),
        );
        // Same proactive follow-up as the full chat screen — see the
        // note there. This is the surface hero/seller/admin actually
        // use, so it needs the fix at least as much.
        unawaited(_offerScreenGuidanceAfterNavigation());
      }
    }
    return result.success;
  }

  /// Speaks (and leaves as a message in the panel) a proactive next
  /// step for whatever screen Chitti just navigated to.
  ///
  /// See guru_chat_screen.dart's twin for the full reasoning. Silent
  /// on null — most screens have nothing worth remarking on.
  Future<void> _offerScreenGuidanceAfterNavigation() async {
    if (_actionOnlyMode) return;
    await Future<void>.delayed(const Duration(milliseconds: 900));

    final advice = await ChittiScreenAdvisor.adviseOnCurrentScreen();
    if (advice == null) return;
    messages.add(
      GuruChatTurn(
        role: 'assistant',
        text: advice.text,
        suggestions: advice.suggestions,
      ),
    );
    notifyListeners();
    unawaited(_speak(advice.text));
  }

  Future<void> _actOnUpdateAction() async {
    if (!kIsWeb) {
      messages.add(
        const GuruChatTurn(
          role: 'assistant',
          text:
              "You're on the app store build — updates install automatically in the background, nothing to trigger here.",
        ),
      );
      notifyListeners();
      return;
    }

    messages.add(
      const GuruChatTurn(
        role: 'assistant',
        text: 'Checking for an update...',
      ),
    );
    notifyListeners();

    try {
      await WebVersionChecker.instance.checkNow();
    } catch (e) {
      debugPrint('[GuruOverlayService] update check failed: $e');
    }

    if (!WebVersionChecker.instance.isUpdateAvailable) {
      messages.add(
        const GuruChatTurn(
          role: 'assistant',
          text: "You're already on the latest version!",
        ),
      );
      notifyListeners();
      return;
    }

    messages.add(
      const GuruChatTurn(
        role: 'assistant',
        text:
            'Found a new version — updating now, the app will refresh in a moment...',
      ),
    );
    notifyListeners();

    try {
      await PwaCachePlatform().clearAndReload();
    } catch (e) {
      debugPrint('[GuruOverlayService] update apply failed: $e');
      messages.add(
        const GuruChatTurn(
          role: 'assistant',
          text:
              "The update didn't go through — please try again from the side menu.",
        ),
      );
      notifyListeners();
    }
  }

  // REMOVED (Aug 27 2026): _screenForSection(), _sectionLabel() and
  // _voiceServiceFromKey() lived here as a 12-entry copy of the same
  // switches in guru_chat_screen.dart. Both are now single entries in
  // chitti_section_registry.dart / chitti_action_executor.dart, which is
  // what let the section list grow past those 12 without having to be
  // typed out three times.
}

// ================================================================
// Global "Ask Guru" trigger — a subtle FAB meant to be laid over
// MaterialApp's `child` via its `builder:` callback so it appears on
// every screen with zero per-screen wiring.
// ================================================================
class GlobalGuruFab extends StatelessWidget {
  const GlobalGuruFab({super.key});

  // FIX (Aug 25 2026 — "two Chitti icons on APK"). ChittiCompanion
  // (chitti_overlay_service.dart) is mounted unconditionally from
  // dashboard_screen.dart's initState for the customer app, and it
  // actually shows itself only when ChittiCompanion.isSupported
  // (Android native, never web — see that class's own gate and
  // reasoning). Nobody suppressed THIS fab when the companion was
  // added, so on Android both stacked on screen at once; on web only
  // this one ever rendered, since the companion no-ops there. Mirrors
  // the exact condition that determines whether the companion actually
  // shows, so hero/seller/admin (which never call
  // ChittiOverlayService.show() at all) are completely unaffected —
  // this only hides the FAB where the companion has genuinely taken
  // its place.
  static bool _chittiCompanionOwnsThisScreen() =>
      currentAppVariant == 'customer' && ChittiCompanion.isSupported;

  @override
  Widget build(BuildContext context) {
    if (_chittiCompanionOwnsThisScreen()) return const SizedBox.shrink();

    // REMOVED (Aug 28 2026): this hid the Chitti FAB completely in the
    // Hero and Seller apps whenever no API key was provisioned.
    //
    // Since Tier 1 that is backwards. A Hero's most-used requests —
    // today's earnings, go online/offline, active job, wallet balance —
    // are ALL resolved on device with no key and no network. Hiding the
    // button meant the one group who works out of the app all day, on
    // patchy mobile data, could not reach any of it.
    //
    // _isGatedApp() went with it — it had no other caller.

    return AnimatedBuilder(
      animation: GuruOverlayService.instance,
      builder: (context, _) {
        // Hide the launcher FAB while suppressed (e.g. inside Multi-Chat) or
        // while the panel itself is open/expanded so they don't stack.
        if (GuruOverlayService.instance.isSuppressed ||
            (GuruOverlayService.instance.isShowing &&
                !GuruOverlayService.instance.isMinimized)) {
          return const SizedBox.shrink();
        }
        return Positioned(
          right: 14,
          bottom: 90,
          child: SafeArea(
            child: GestureDetector(
              onTap: () => GuruOverlayService.instance.show(autoStartMic: true),
              child: Container(
                width: 74,
                height: 74,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [
                      Color(0xFF6C8CFF),
                      Color(0xFFB21FFF),
                      Color(0xFFFF4FA3)
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF8FA6FF).withValues(alpha: 0.42),
                      blurRadius: 22,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: const AiBotAvatar(
                  size: 66,
                  fallbackColor: Color(0xFFFF4FA3),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ================================================================
// The compact, draggable floating panel itself.
// ================================================================
class _GuruOverlayPanel extends StatefulWidget {
  const _GuruOverlayPanel();

  @override
  State<_GuruOverlayPanel> createState() => _GuruOverlayPanelState();
}

class _GuruOverlayPanelState extends State<_GuruOverlayPanel> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();
  // NEW (CTO mandate — Final Overlay Tool Wiring, "tap the overlay mic"):
  // its own SpeechToText instance, same finalResult-only + 5s pauseFor
  // patience settings as guru_chat_screen.dart's mic (see task #155),
  // and the same language-locale resolution used there.
  final stt.SpeechToText _speech = stt.SpeechToText();
  final ChittiVoiceDispatchGuard _voiceDispatchGuard =
      ChittiVoiceDispatchGuard();
  bool _speechReady = false;
  bool _isListening = false;
  bool _voiceResultHandled = false;
  // NEW (Aug 25 2026 — segment chaining, mirrors guru_chat_screen.dart's
  // mic exactly; see that file's _startVoiceSegment() for the full
  // root-cause writeup on why a single .listen() call structurally
  // cannot capture one full sentence).
  String _accumulatedVoiceText = '';
  Timer? _voiceSilenceTimer;
  bool _voiceSessionActive = false;
  int _recoverableSpeechErrors = 0;
  // speech_to_text permits only one native recognizer session at a time.
  // A final result can arrive before the previous session has fully released
  // the Android audio client, so segment chaining must be serialized.
  bool _voiceSegmentStarting = false;
  // Other candidate transcriptions for the current segment, and how
  // many segments this session produced — see _finishVoiceInput.
  List<String> _voiceAlternates = const <String>[];
  int _voiceSegmentCount = 0;
  // Reused so a resumed turn keeps the recogniser locale the
  // session started with.
  String? _conversationLocaleId;

  @override
  void initState() {
    super.initState();
    // FIX (per Nizam's request — single-tap-to-listen): if the FAB
    // requested auto-mic, kick off listening right after this panel's
    // first frame (can't call it synchronously in initState — mic
    // permission/speech init needs a real BuildContext + widget tree).
    if (GuruOverlayService.instance.consumeAutoStartMic()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_onMicTapped());
      });
    }
    // The service owns the conversation loop and the TTS; the mic lives
    // here in the panel. This is the handoff back: when Chitti finishes
    // speaking, the service asks for the mic again.
    GuruOverlayService.instance.onConversationWantsMic = () {
      if (mounted) unawaited(_resumeConversationListening());
    };

    GuruOverlayService.instance.onPendingTopicReceived = (topicText) {
      if (!mounted) return;
      final isTamil = context.read<LocalizationService>().languageCode == 'ta';
      final bridgeText = isTamil
          ? "பாஸ், நீங்க பேசும்போது இன்னொன்னு கேட்டீங்களே: '$topicText' — அதை இப்போ பார்க்கிறேன்..."
          : "Boss, you also asked: '$topicText' — checking that now...";
      GuruOverlayService.instance.addAssistantTurn(bridgeText);
      final intent = ChittiLocalIntentEngine.resolveBest(
        <String>[topicText],
        fromVoice: true,
      );
      if (intent != null) {
        _controller.clear();
        unawaited(GuruOverlayService.instance.runVoiceIntent(intent.args));
        _continueConversation(topicText, resolvedAnIntent: true);
      } else {
        unawaited(GuruOverlayService.instance.sendMessage(topicText));
        _continueConversation(topicText, resolvedAnIntent: false);
      }
    };
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    // Must flip off BEFORE stopping the mic — same ordering reason as
    // guru_chat_screen.dart's dispose().
    _voiceSessionActive = false;
    GuruOverlayService.instance
      ..onConversationWantsMic = null
      ..onPendingTopicReceived = null
      ..conversation.stop();
    _voiceSilenceTimer?.cancel();
    if (_isListening) {
      unawaited(_speech.stop());
    }
    super.dispose();
  }

  Future<void> _onMicTapped() async {
    // Manual stop — process whatever was accumulated rather than
    // discarding it. A second tap during a hands-free session means
    // "end the conversation", not "finish this sentence", or the loop
    // would reopen the mic and the tap would look broken.
    if (_isListening) {
      final service = GuruOverlayService.instance;
      if (service.conversation.isActive) {
        service.conversation.stop();
      }
      _finishVoiceInput();
      return;
    }

    if (!_speechReady) {
      if (!kIsWeb) {
        final micGranted =
            await PermissionService().requestMicrophonePermission();
        if (!micGranted) {
          debugPrint('[GuruOverlayService] Microphone permission not granted');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Please grant microphone permission to speak with Chitti.',
                ),
                backgroundColor: Color(0xFF4A1236),
              ),
            );
          }
          return;
        }
      }
      _speechReady = await _speech.initialize(
        // FIX (Aug 25 2026 — segment chaining): only reflect
        // 'notListening'/'done' in the UI once genuinely finished — it
        // now fires between auto-restarted segments constantly.
        onStatus: (status) {
          if ((status == 'notListening' || status == 'done') &&
              !_voiceSessionActive) {
            if (mounted) setState(() => _isListening = false);
          }
        },
        onError: (error) {
          debugPrint('[GuruOverlayService] speech error: $error');
          // NEW (Sep 22 2026 reaudit — Nizam's "yella error ume venum"
          // request: every surface where Chitti mishears, not just the
          // text-chat screen). See guru_chat_screen.dart's identical
          // hook for the full rationale.
          unawaited(
            AppErrorLogService.logError(
              message: 'Speech recognition: ${error.errorMsg}',
              severity: 'WARNING',
              category: 'chitti_communication',
              screen: 'guru_overlay_service',
            ),
          );
          final msg = error.errorMsg.toLowerCase();
          final isRecoverable = msg.contains('no_match') ||
              msg.contains('timeout') ||
              msg.contains('speech_timeout') ||
              msg.contains('network_timeout') ||
              msg.contains('error_audio') ||
              msg.contains('busy');
          if (isRecoverable && _voiceSessionActive && mounted) {
            _recoverableSpeechErrors++;
            if (_recoverableSpeechErrors >= 3 ||
                !GuruOverlayService.instance.conversation.isActive) {
              debugPrint(
                '[GuruOverlayService] stopping mic after repeated empty speech results',
              );
              _finishVoiceInput();
              return;
            }
            debugPrint(
              '[GuruOverlayService] transient speech error "$msg" — auto-recovering listening session',
            );
            Future.delayed(const Duration(milliseconds: 400), () {
              if (_voiceSessionActive && mounted) {
                unawaited(_startVoiceSegment(_conversationLocaleId));
              }
            });
            return;
          }
          _finishVoiceInput();
        },
      );
    }
    if (!_speechReady || !mounted) return;

    // UPDATED (Aug 28 2026): 'ta' and 'tg' used to be treated as the
    // same thing and both forced a Tamil recogniser — but 'tg' is
    // Tanglish, and a Tamil-only model mangles the English half of
    // "Bike book pannu". See ChittiVoiceService.speechLocaleFor() for
    // why this is a split and not a blanket switch to en-IN.
    String? localeId;
    try {
      final code = context.read<LocalizationService>().languageCode;
      final locales = await _speech.locales();
      localeId = ChittiVoiceService.speechLocaleFor(
        code,
        locales.map((l) => l.localeId).toList(growable: false),
      );
    } catch (e) {
      debugPrint('[GuruOverlayService] locale resolve failed: $e');
    }

    // Tapping the mic opens a conversation, not one utterance.
    GuruOverlayService.instance.conversation
      ..mode = await ChittiConversationPrefs.load()
      ..start();
    _conversationLocaleId = localeId;

    setState(() {
      _isListening = true;
      _voiceResultHandled = false;
      _accumulatedVoiceText = '';
      _voiceAlternates = const <String>[];
      _voiceSegmentCount = 0;
    });
    _recoverableSpeechErrors = 0;
    _voiceSessionActive = true;
    unawaited(_startVoiceSegment(localeId));
  }

  /// See guru_chat_screen.dart's _startVoiceSegment() for the full
  /// root-cause writeup — same mechanism, mirrored here.
  Future<void> _startVoiceSegment(String? localeId) async {
    if (!mounted || !_voiceSessionActive || _voiceSegmentStarting) return;
    _voiceSegmentStarting = true;
    try {
      // The previous segment may have delivered finalResult while Android is
      // still tearing down its audio recorder. Explicitly await the release;
      // otherwise the next listen() is intermittently rejected as busy and
      // the user sees a working mic icon with no transcript.
      await _speech.stop();
      if (!mounted || !_voiceSessionActive) return;
      final sessionId = _voiceDispatchGuard.beginSession();
      await _speech.listen(
        onResult: (result) {
          if (!_voiceSessionActive) return;
          final words = result.recognizedWords.trim();
          if (!result.finalResult ||
              !_voiceDispatchGuard.claimFinal(sessionId)) {
            return;
          }

          // Echo guard / barge-in — see the matching block in
          // guru_chat_screen.dart and RULE 1 in
          // chitti_conversation_controller.dart.
          final convo = GuruOverlayService.instance.conversation;
          if (convo.isSpeaking) {
            if (convo.isSelfEcho(words)) {
              _resetVoiceSilenceTimer();
              if (_voiceSessionActive) {
                unawaited(_startVoiceSegment(localeId));
              }
              return;
            }
            if (convo.isStopRequest(words)) {
              unawaited(GuruOverlayService.instance.stopSpeaking());
              _finishVoiceInput();
              return;
            }
            // True barge-in: cut TTS off immediately when the user speaks a
            // new non-echo utterance, so Chitti responds right away instead
            // of talking over them until the 20s TTS timeout.
            unawaited(GuruOverlayService.instance.stopSpeaking());
            convo.queuePendingTopic(words);
            _finishVoiceInput();
            return;
          }
          if (words.isNotEmpty) {
            _accumulatedVoiceText = _accumulatedVoiceText.isEmpty
                ? words
                : '$_accumulatedVoiceText $words';
            _voiceSegmentCount++;
            // The recogniser's other candidates — see the matching
            // comment in guru_chat_screen.dart for why these are worth
            // keeping and why only single-segment utterances use them.
            _voiceAlternates = result.alternates
                .map((a) => a.recognizedWords.trim())
                .where((w) => w.isNotEmpty)
                .toList(growable: false);
          }
          _resetVoiceSilenceTimer();
          if (_voiceSessionActive) {
            unawaited(_startVoiceSegment(localeId));
          }
        },
        listenOptions: stt.SpeechListenOptions(
          localeId: localeId,
          partialResults: false,
          cancelOnError: true,
          listenFor: const Duration(seconds: 12),
          pauseFor: const Duration(seconds: 6),
        ),
      );
    } catch (e) {
      debugPrint('[GuruOverlayService] speech segment start failed: $e');
      if (_voiceSessionActive && mounted) {
        _finishVoiceInput();
      }
    } finally {
      _voiceSegmentStarting = false;
    }
  }

  void _resetVoiceSilenceTimer() {
    _voiceSilenceTimer?.cancel();
    _voiceSilenceTimer = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted || !_voiceSessionActive) return;
      _finishVoiceInput();
    });
  }

  void _finishVoiceInput() {
    if (_voiceResultHandled) return;
    _voiceResultHandled = true;
    _voiceSessionActive = false;
    _voiceSegmentStarting = false;
    _voiceSilenceTimer?.cancel();
    unawaited(_speech.stop());
    if (mounted) setState(() => _isListening = false);

    final text = _accumulatedVoiceText.trim();
    final alternates =
        _voiceSegmentCount == 1 ? _voiceAlternates : const <String>[];
    _accumulatedVoiceText = '';
    _voiceAlternates = const <String>[];

    final service = GuruOverlayService.instance;
    final convo = service.conversation;

    // A stop word ends the session before anything else is considered.
    if (convo.isActive && convo.isStopRequest(text)) {
      convo.stop();
      unawaited(service.stopSpeaking());
      service.addAssistantTurn('Okay boss, stopping.');
      return;
    }

    // In a hands-free session even an EMPTY turn matters — two silent
    // turns is one of the ways auto-stop mode ends.
    if (text.length < 2) {
      if (convo.isActive) _continueConversation(text, resolvedAnIntent: false);
      return;
    }

    // UPDATED (Aug 28 2026): the transcript used to go straight to
    // sendMessage(). Now every candidate transcription is tested
    // against the on-device intent engine first — a confident match
    // runs immediately, and anything else lands in the input box for
    // the customer to read and fix rather than being sent blind.
    final intent = ChittiLocalIntentEngine.resolveBest(
      <String>[text, ...alternates.where((a) => a != text)],
      fromVoice: true,
    );
    if (intent != null) {
      _controller.clear();
      unawaited(service.runVoiceIntent(intent.args));
      _continueConversation(text, resolvedAnIntent: true);
      return;
    }

    // Nothing matched. Hands-free, the customer is not looking at the
    // screen, so parking the text for them to fix is useless — send it
    // to the model instead. Outside a session, the editable path holds.
    if (convo.isActive) {
      unawaited(service.sendMessage(text));
      _continueConversation(text, resolvedAnIntent: false);
      return;
    }

    if (currentAppVariant == 'admin') {
      // Admin voice commands are submitted immediately. The shared
      // tool-confirmation gate still pauses risky actions (dev tasks,
      // service requests, cancellations, GitHub work) before execution.
      unawaited(service.sendMessage(text));
      return;
    }

    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    service.addAssistantTurn(
      'I heard: "$text" — send it, or fix it first.',
      suggestions: const <String>['Send it', 'Try again'],
    );
  }

  /// Reopens the mic for the next turn.
  Future<void> _resumeConversationListening() async {
    if (!mounted || !GuruOverlayService.instance.conversation.isActive) return;
    setState(() {
      _isListening = true;
      _voiceResultHandled = false;
      _accumulatedVoiceText = '';
      _voiceAlternates = const <String>[];
      _voiceSegmentCount = 0;
    });
    _recoverableSpeechErrors = 0;
    _voiceSessionActive = true;
    await _startVoiceSegment(_conversationLocaleId);
  }

  /// Asks the controller what happens after a turn and does it. See the
  /// twin in guru_chat_screen.dart for why the "speak" step is a no-op
  /// here: _speak() owns the handoff back to listening.
  void _continueConversation(
    String utterance, {
    required bool resolvedAnIntent,
  }) {
    final service = GuruOverlayService.instance;
    final convo = service.conversation;
    if (!convo.isActive) return;

    final step = convo.onUserSaid(
      utterance,
      resolvedAnIntent: resolvedAnIntent,
      awaitingReply: service.hasPendingAgentAction,
    );

    switch (step) {
      case ChittiConversationStep.stop:
        convo.stop();
        _voiceSessionActive = false;
        _voiceSilenceTimer?.cancel();
        unawaited(_speech.stop());
        if (mounted && _isListening) setState(() => _isListening = false);
      case ChittiConversationStep.listen:
        unawaited(_resumeConversationListening());
      case ChittiConversationStep.speak:
        if (!convo.isSpeaking && !service.sending) {
          unawaited(_resumeConversationListening());
        }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      // Same guard as the full chat screen — see the note there.
      if (_scroll.position.userScrollDirection != ScrollDirection.idle) {
        return;
      }
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  int _sizeStage = 1; // 0 = compact, 1 = standard, 2 = expanded

  // NEW (Sep 5 2026 — Nizam: "chat box bottom corner la pidichu iluttha
  // venungra size ku adjust pandrathayum optionala vaikanum"). The
  // 3-stage cycle button stays the primary, one-tap way to resize — this
  // is deliberately ADDITIONAL, not a replacement: null means "use
  // whatever the stage button picked", so a customer who never touches
  // the corner handle sees no change at all in how sizing behaves. Set
  // only by an actual corner drag, and cleared the moment the stage
  // button is tapped again, so the two controls never fight over which
  // one is "right" after the other was used.
  double? _customWidth;
  double? _customHeight;

  double get _panelWidth =>
      _customWidth ??
      switch (_sizeStage) {
        0 => 300.0,
        2 => 360.0,
        _ => 330.0,
      };

  double get _panelHeight =>
      _customHeight ??
      switch (_sizeStage) {
        0 => 350.0,
        2 => 560.0,
        _ => 440.0,
      };

  /// Bounds for a manual drag. The floor keeps the header's own row of
  /// six icon buttons from overlapping itself; the ceiling is applied
  /// against the actual screen size at drag time (see _onResizeDrag), not
  /// a fixed number, so the panel can never be dragged off a small phone
  /// screen.
  static const double _minPanelWidth = 280;
  static const double _minPanelHeight = 320;

  /// True only for the duration of an active corner drag. Suppresses the
  /// panel's normal resize animation so a drag frame lands exactly under
  /// the finger — an eased transition fighting a continuous gesture is
  /// what makes a drag-to-resize handle feel laggy.
  bool _resizingByDrag = false;

  void _onResizeDrag(Offset delta, Size screenSize) {
    setState(() {
      _customWidth =
          (_panelWidth + delta.dx).clamp(_minPanelWidth, screenSize.width - 24);
      _customHeight = (_panelHeight + delta.dy)
          .clamp(_minPanelHeight, screenSize.height - 120);
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = GuruOverlayService.instance;
    final size = MediaQuery.of(context).size;

    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        if (service.isMinimized) {
          return Positioned(
            right: 14,
            bottom: 90,
            child: SafeArea(
              child: GestureDetector(
                onTap: service.toggleMinimized,
                child: const AiBotAvatar(
                  size: 66,
                  fallbackColor: Color(0xFFFF4FA3),
                ),
              ),
            ),
          );
        }

        final maxLeft = (size.width - _panelWidth).clamp(0.0, double.infinity);
        final maxTop = (size.height - _panelHeight).clamp(0.0, double.infinity);
        final left = service.position.dx.clamp(0.0, maxLeft);
        final top = service.position.dy.clamp(0.0, maxTop);

        // NEW (Sep 1 2026 — Nizam: "pop open la irukumbothu customer
        // baground screen tap pannunalum chitti automatic ah minimize
        // aidanum"). An OverlayEntry has no barrier of its own, so a tap
        // anywhere outside the panel previously fell through to whatever
        // screen was underneath — leaving the panel stuck open on top of
        // the thing the admin was trying to use. This full-screen
        // transparent layer sits BEHIND the panel (first child of the
        // Stack) and minimises on tap. HitTestBehavior.translucent keeps
        // it invisible; `Stack` ordering keeps the panel itself fully
        // interactive above it.
        return Positioned.fill(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: service.toggleMinimized,
                ),
              ),
              Positioned(
                left: left,
                top: top,
                child: GestureDetector(
                  onPanUpdate: (details) {
                    service.setPosition(service.position + details.delta);
                  },
                  child: Material(
                    color: Colors.transparent,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AnimatedContainer(
                          // A drag frame must land exactly where the finger is,
                          // with no easing lag behind it — only the 3-stage
                          // button's own jump needs (and gets) an animated
                          // transition, via _resizingByDrag below.
                          duration: _resizingByDrag
                              ? Duration.zero
                              : const Duration(milliseconds: 250),
                          curve: Curves.easeOutCubic,
                          width: _panelWidth,
                          height: _panelHeight,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: const Color(0x33FF4FA3)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.14),
                                blurRadius: 30,
                                offset: const Offset(0, 14),
                              ),
                              BoxShadow(
                                color: const Color(0xFFFF4FA3)
                                    .withValues(alpha: 0.18),
                                blurRadius: 34,
                                spreadRadius: -10,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              _buildHeader(service),
                              Expanded(child: _buildMessages(service)),
                              _buildInput(service),
                            ],
                          ),
                        ),
                        Positioned(
                          right: -6,
                          bottom: -6,
                          child: _ResizeHandle(
                            onDragStart: () =>
                                setState(() => _resizingByDrag = true),
                            onDragUpdate: (delta) => _onResizeDrag(
                              delta,
                              MediaQuery.sizeOf(context),
                            ),
                            onDragEnd: () =>
                                setState(() => _resizingByDrag = false),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(GuruOverlayService service) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF2A1060), Color(0xFF64135E), Color(0xFF8B124C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.4),
                  blurRadius: 6,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: const AiBotAvatar(size: 22),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Chitti',
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  letterSpacing: 0.2,
                  height: 1.05,
                ),
              ),
              Text(
                'your Allin1 buddy',
                style: GoogleFonts.outfit(
                  color: Colors.white.withValues(alpha: 0.8),
                  fontWeight: FontWeight.w500,
                  fontSize: 8.5,
                  height: 1.15,
                ),
              ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // NEW (Sep 5 2026). Exactly one of these two ever shows, so
                  // this never makes an already six-icon-wide header any more
                  // crowded than it already was for a given app:
                  //   - admin gets the model picker, matching the existing rule
                  //     in chitti_model_provider.dart that only the admin build
                  //     may choose a different backend at all.
                  //   - customer/hero get the call button — the in-app voice
                  //     call replacing a cellular call to support, which never
                  //     had a "which AI model" concept to begin with.
                  if (currentAppVariant == 'admin')
                    ChittiModelChip(onChanged: () => setState(() {}))
                  else if (currentAppVariant == 'customer' ||
                      currentAppVariant == 'hero')
                    _HeaderActionButton(
                      icon: Icons.call_rounded,
                      tooltip: 'Call Chitti',
                      onPressed: () => unawaited(openChittiCallScreen(context)),
                    ),
                  _HeaderActionButton(
                    icon: _sizeStage == 0
                        ? Icons.unfold_more_rounded
                        : _sizeStage == 1
                            ? Icons.open_in_full_rounded
                            : Icons.close_fullscreen_rounded,
                    tooltip: 'Resize (Compact / Standard / Expanded)',
                    onPressed: () {
                      setState(() {
                        _sizeStage = (_sizeStage + 1) % 3;
                        _customWidth = null;
                        _customHeight = null;
                      });
                    },
                  ),
                  _HeaderActionButton(
                    icon: service.autoSpeak
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                    tooltip: service.autoSpeak
                        ? 'Mute Chitti AI'
                        : 'Unmute Chitti AI',
                    onPressed: service.toggleAutoSpeak,
                  ),
                  _HeaderActionButton(
                    icon: Icons.history_rounded,
                    tooltip: 'Past chats',
                    onPressed: () {
                      unawaited(() async {
                        final picked = await showChittiHistorySheet(context);
                        if (picked != null && picked.isNotEmpty) {
                          service.applySession(picked);
                        }
                      }());
                    },
                  ),
                  _HeaderActionButton(
                    icon: Icons.add_comment_outlined,
                    tooltip: 'New chat',
                    onPressed: () => unawaited(service.startNewChat()),
                  ),
                  /*
                  IconButton(
                    icon: Icon(
                      _sizeStage == 0
                          ? Icons.unfold_more_rounded
                          : _sizeStage == 1
                              ? Icons.open_in_full_rounded
                              : Icons.close_fullscreen_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                    tooltip: 'Resize (Compact / Standard / Expanded)',
                    onPressed: () {
                      setState(() {
                        _sizeStage = (_sizeStage + 1) % 3;
                        // A fresh preset should win outright — otherwise tapping
                        // this after a manual drag would visibly do nothing,
                        // which is a worse experience than either control alone.
                        _customWidth = null;
                        _customHeight = null;
                      });
                    },
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 26, minHeight: 26),
                  ),
                  IconButton(
                    icon: Icon(
                      service.autoSpeak
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                    tooltip: service.autoSpeak
                        ? 'Mute Chitti AI'
                        : 'Unmute Chitti AI',
                    onPressed: service.toggleAutoSpeak,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 26, minHeight: 26),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.history_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                    tooltip: 'Past chats',
                    onPressed: () async {
                      final picked = await showChittiHistorySheet(context);
                      if (picked != null && picked.isNotEmpty) {
                        service.applySession(picked);
                      }
                    },
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 26, minHeight: 26),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.add_comment_outlined,
                      color: Colors.white,
                      size: 16,
                    ),
                    tooltip: 'New chat',
                    onPressed: () => service.startNewChat(),
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 26, minHeight: 26),
                  ),*/
                  // FIX (Sep 1 2026 — Nizam: "atha minimize and close panna vali
                  // ila"). These two existed but were 16px glyphs in a 26x26 box
                  // — well under the ~44px minimum a finger can reliably hit, and
                  // sitting right at the panel's edge. Same actions, just given
                  // a real touch target and a visible circular background so
                  // they read as buttons rather than decoration.
                  _HeaderActionButton(
                    icon: Icons.remove_rounded,
                    tooltip: 'Minimize',
                    onPressed: service.toggleMinimized,
                  ),
                  const SizedBox(width: 2),
                  _HeaderActionButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onPressed: () => service.requestClose(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessages(GuruOverlayService service) {
    if (service.messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Ask me anything',
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Book a ride, order food, track an order —\nI stay with you as you move around the app.',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: 11.5,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      );
    }
    _scrollToBottom();
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.all(12),
      itemCount: service.messages.length + (service.isSending ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= service.messages.length) {
          // Claude-style animated typing bubble, replacing a bare
          // spinner. UI only -- service.isSending already drove the
          // slot count above; this just changes what fills it.
          return const _GuruOverlayTypingBubble();
        }
        final m = service.messages[i];
        final isUser = m.role == 'user';
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Column(
            crossAxisAlignment:
                isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              GestureDetector(
                // Claude-mobile-style long-press-to-copy. UI-only: no
                // message data or send/receive logic is touched here.
                onLongPress: () async {
                  await Clipboard.setData(ClipboardData(text: m.text));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Copied'),
                        duration: Duration(milliseconds: 900),
                      ),
                    );
                  }
                },
                child: Container(
                  // REDESIGNED (Aug 31 2026 — Claude-app proportions,
                  // brand pink kept). Same reasoning as the full chat
                  // screen's bubble: the Aug 29 shrink went too far for
                  // comfortable reading, especially in Tamil. Roomier
                  // padding and a softer radius, with maxWidth still
                  // capping the bubble so nothing can overflow the
                  // popup's own narrow frame.
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  constraints: const BoxConstraints(maxWidth: 240),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isUser
                        ? const Color(0xFFFF4FA3)
                        : const Color(0xFFFFF1F8),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  // FIX (Aug 29 2026 - Nizam: "popup chat font pink la
                  // namma brand pink maathiru"). Both bubbles hardcoded
                  // white text. The user's own bubble is solid brand
                  // pink (0xFFFF4FA3) so white reads fine there - but
                  // Chitti's reply bubble is near-white (0xFFFFF1F8),
                  // and white text on a near-white background was
                  // effectively invisible. Chitti's replies now use the
                  // same dark brand text color the rest of this panel
                  // already uses.
                  child: isUser
                      ? Text(
                          m.text,
                          style: GoogleFonts.outfit(
                            // Kept at w600 unlike the reply side: this
                            // is white on solid brand pink, where the
                            // heavier weight genuinely helps contrast
                            // rather than shouting.
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        )
                      // Typewriter reveal (Aug 29 2026 — Nizam:
                      // "ovvoru work ah type aguramari set pannuna
                      // customer ku oru nalla interest irukum"). Only
                      // the newest reply, while nothing else is
                      // loading, counts as "freshly arrived" — the
                      // ValueKey below is what stops this from
                      // replaying on every later rebuild once it has
                      // already finished. See chitti_typewriter_text
                      // .dart.
                      : ChittiTypewriterText(
                          key: ValueKey('overlay_msg_$i'),
                          m.text,
                          animate: i == service.messages.length - 1 &&
                              !service.isSending,
                          style: GoogleFonts.outfit(
                            color: const Color(0xFF4A1236),
                            fontWeight: FontWeight.w500,
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        ),
                ),
              ),
              // NEW (CTO mandate — Suggestion Chips): tapping one sends
              // that exact text back to Guru as the next message.
              // Same video card as the full chat screen — a thumbnail
              // that opens the shared modal player. Nizam asked for it
              // in the popup too.
              if (m.videoId != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: GestureDetector(
                    onTap: () {
                      final ctx = navigatorKey.currentContext;
                      if (ctx == null) return;
                      unawaited(
                        showPremiumVideoModal(
                          ctx,
                          videoId: m.videoId!,
                          title: 'Chitti suggests',
                        ),
                      );
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            VideoThumbnail(videoId: m.videoId!),
                            Container(
                              color: Colors.black.withValues(alpha: 0.25),
                            ),
                            const Center(
                              child: CircleAvatar(
                                radius: 18,
                                backgroundColor: Color(0xFFFF0000),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (m.suggestions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: m.suggestions
                        .map(
                          (s) => ActionChip(
                            label: Text(
                              s,
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                color: const Color(0xFF4A1236),
                              ),
                            ),
                            backgroundColor: const Color(0xFFFFF1F8),
                            side: const BorderSide(color: Color(0x33FF4FA3)),
                            onPressed: () => unawaited(service.sendMessage(s)),
                          ),
                        )
                        .toList(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInput(GuruOverlayService service) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  style: GoogleFonts.outfit(
                    color: const Color(0xFF2B0F1F),
                    fontSize: 12.5,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Ask Chitti AI...',
                    hintStyle: GoogleFonts.outfit(
                      color: Colors.white38,
                      fontSize: 12.5,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFFFF1F8),
                    enabledBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(24)),
                      borderSide: BorderSide(color: Color(0x66FF4FA3)),
                    ),
                    focusedBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(24)),
                      borderSide:
                          BorderSide(color: Color(0xFFFF4FA3), width: 1.5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _send(service),
                ),
              ),
              const SizedBox(width: 6),
              // NEW (CTO mandate — Final Overlay Tool Wiring): "tap the
              // overlay mic" — same finalResult-only speech flow as the
              // full chat screen, feeding straight into
              // GuruOverlayService.sendMessage() (which now runs the same
              // agent-action + confirmation gate typed text does).
              GestureDetector(
                onTap: _onMicTapped,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _isListening
                        ? const Color(0xFFFF4FA3)
                        : const Color(0xFF8B124C),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _send(service),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFFFF4FA3), Color(0xFF8B124C)],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.send, color: Colors.white, size: 16),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Same quiet line as the full chat screen. Under the input,
          // not on every bubble: repeated per reply it becomes
          // wallpaper, and it would crowd the message it warns about.
          Text(
            'Chitti can make mistakes — double-check anything important.',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              color: const Color(0xFF8A4E72),
              fontSize: 9.5,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  void _send(GuruOverlayService service) {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    _controller.clear();
    unawaited(service.sendMessage(text));
  }
}

/// The bottom-right drag handle that resizes the panel freehand.
///
/// A small diagonal-lines glyph in its own translucent circle, offset
/// half outside the panel's own rounded corner (see its Positioned in
/// the caller) so it reads as a handle attached to the edge rather than
/// content clipped by the panel's own border radius.
class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => onDragStart(),
      onPanUpdate: (details) => onDragUpdate(details.delta),
      onPanEnd: (_) => onDragEnd(),
      onPanCancel: onDragEnd,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeUpLeftDownRight,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: const Color(0xFFFF4FA3),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: const Icon(
            Icons.open_in_full_rounded,
            color: Colors.white,
            size: 14,
          ),
        ),
      ),
    );
  }
}

/// A three-dot "Chitti is typing" bubble for the popup chat, styled
/// like Chitti's own reply bubble rather than a bare platform spinner.
/// UI only -- see the note where this is used.
class _GuruOverlayTypingBubble extends StatefulWidget {
  const _GuruOverlayTypingBubble();

  @override
  State<_GuruOverlayTypingBubble> createState() =>
      _GuruOverlayTypingBubbleState();
}

class _GuruOverlayTypingBubbleState extends State<_GuruOverlayTypingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF1F8),
          borderRadius: BorderRadius.circular(14),
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (index) {
                final phase = (_controller.value + index * 0.22) % 1;
                final scale = 0.7 + (phase < 0.5 ? phase : 1 - phase) * 0.8;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Transform.scale(
                    scale: scale,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFF4FA3),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ),
    );
  }
}

// NEW (Sep 1 2026 — Nizam: "atha minimize and close panna vali ila").
// The panel header's minimize/close controls were 16px icons in 26x26
// hit boxes pinned to the panel edge — technically present, practically
// un-tappable. This gives them a 40x40 target (close to the 48dp
// Material minimum, as large as this compact header allows) plus a
// translucent circular background so they look pressable.
class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.18),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: Colors.white, size: 20),
          ),
        ),
      ),
    );
  }
}
