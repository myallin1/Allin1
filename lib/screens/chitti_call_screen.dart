// ================================================================
// chitti_call_screen.dart — a full-screen voice call with Chitti,
// entirely inside the app
// ================================================================
// NEW (Sep 5 2026 — Nizam: "customer app-la irukka 'Call us' button
// ... app-kulla oru Chitti voice call aarambikanum. Full-screen call UI,
// ringtone, timer, mute — paakka call maadhirye irukkum, aana audio
// cellular path-ai thodave illa").
//
// WHY THIS AVOIDS THE PROBLEM A REAL CALL HAS
// A real cellular call cannot carry Chitti's voice to the far end
// without an acoustic bridge — see ChittiCallVoice.kt's header for why:
// Android has no API to inject audio into a call's uplink, and Android's
// own Acoustic Echo Cancellation kills the speaker-to-mic path any app
// tries to use as a workaround. This screen never touches a cellular
// call at all. It is ordinary in-app TTS played through the phone's
// normal speaker and ordinary in-app STT listening through the normal
// mic — for which AEC is not a wall, because there is no far end to
// cancel echo for. Same reason a video call app's own mute button works
// fine while a Bluetooth headset's mute button does not always reach it.
//
// WHY THIS REUSES ChittiConversationController RATHER THAN THE CHAT
// SCREEN'S OWN VOICE LOOP
// guru_chat_screen.dart's hands-free loop builds a live, word-by-word
// caption into a TextField as the customer speaks — necessary there
// because the customer can SEE that field. A call has no such field: it
// shows a face, not a transcript, so segment-by-segment preview text has
// nothing to write into and nothing to gain by existing. This screen
// therefore listens for one FINAL result per turn instead of an
// accumulating stream of partials — simpler, and there is nothing this
// screen needs from the added complexity that produced.
//
// What it does share, on purpose, is [ChittiConversationController] —
// no Flutter, no plugins, unit-tested (test/chitti_conversation_
// controller_test.dart) — for the actual turn-taking decisions: the
// echo guard, barge-in, and the stop-word list in four languages plus
// the Tanglish people actually speak. That logic is proven in
// production already; duplicating it here by hand, blind to how it
// behaves on a real device, is exactly the kind of "looked fine, wasn't"
// bug a voice feature is hardest to catch.
//
// ChittiConversationMode.call is used specifically because it was
// already built for this: "stays open like a phone call until the user
// stops it" — the mode existed before this screen did, and this is the
// first place that actually asks for it.
//
// WHAT CANNOT BE UNIT TESTED, AND WHY THAT IS SAID OUT LOUD HERE
// speech_to_text and flutter_tts are real hardware/OS integrations.
// Their timing, permission prompts, and failure modes (a TTS completion
// callback that "can simply never fire" on some platforms — see
// guru_chat_screen.dart's own comment on the identical pattern) cannot
// be exercised by a test run on a CI machine with no microphone. Every
// plugin call here is wrapped exactly as defensively as the chat
// screen's proven version — timeouts, mounted checks, try/catch — but
// the honest status of this screen is "needs an on-device call" before
// it ships, the same status the browser and alarm features shipped
// under.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../services/app_error_log_service.dart';
import '../services/chitti/chitti_call_service_log.dart';
import '../services/chitti/chitti_conversation_controller.dart';
import '../services/chitti/chitti_live_call_service.dart';
import '../services/chitti/chitti_local_answer_service.dart';
import '../services/chitti/chitti_voice_service.dart';
import '../services/guru_api_service.dart';
import '../services/localization_service.dart';
import '../services/theme_context_extensions.dart';
import '../widgets/ai_bot_avatar.dart';

/// Where the call ended up, for the caller to react to (e.g. show a
/// "call Chitti again?" prompt after a very short accidental call).
enum ChittiCallOutcome {
  /// The customer tapped "End call".
  endedByUser,

  /// The customer said a stop word ("bye", "podhum", ...).
  endedBySpeech,

  /// The mic or TTS engine could not be reached at all — reported
  /// rather than left as a silent, permanently "Connecting..." screen.
  failedToStart,

  /// Admin tapped "Talk Live" / "Take Over" in admin_incoming_call_
  /// dialog.dart and the call moved onto a real phone line. Chitti's
  /// side must go fully silent and close, not "end the call" the way
  /// the other outcomes do — the conversation is still live, just no
  /// longer Chitti's to run.
  handedOffToAdmin,
}

/// Opens the call screen and returns how it ended.
Future<ChittiCallOutcome?> openChittiCallScreen(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push<ChittiCallOutcome>(
    MaterialPageRoute(
      builder: (_) => const ChittiCallScreen(),
      fullscreenDialog: true,
    ),
  );
}

class ChittiCallScreen extends StatefulWidget {
  const ChittiCallScreen({super.key});

  // @visibleForTesting rather than const: a widget test that wants to
  // exercise the timeout path honestly (see chitti_call_screen_test.
  // dart) needs to let it actually fire within the test body, and
  // pumping 12 real seconds forward is the wrong way to buy that —
  // flutter_test's strict "no pending Timer at test end" check trips on
  // ANY unresolved Future.timeout() Timer regardless of whether the
  // widget was disposed, so the only clean way to test this path is to
  // let the real timeout elapse on a short duration, not skip the wait.
  @visibleForTesting
  static Duration initTimeout = const Duration(seconds: 12);

  @override
  State<ChittiCallScreen> createState() => _ChittiCallScreenState();
}

enum _CallPhase { connecting, listening, thinking, speaking, muted, failed }

class _ChittiCallScreenState extends State<ChittiCallScreen>
    with SingleTickerProviderStateMixin {
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  late final ChittiConversationController _conversation;

  bool _speechReady = false;
  bool _ttsReady = false;

  // NEW (Sep 21 2026 — self-audit of the barge-in fix above). Bumped by
  // every call to _speak() and by the interruption branch in
  // _handleFinalResult. _speak()'s own tail (afterSpeaking -> _listen())
  // checks this after its TTS await returns; if some OTHER event bumped
  // it in the meantime, this _speak() call was superseded — an
  // interruption stopped its TTS early precisely so a NEWER _speak()
  // call (for the reply to whatever interrupted it) can own the mic
  // next, and that newer call's own tail will call _listen() when IT
  // finishes. Without this guard, both the interrupted call's stale
  // tail and the new call's tail would each call _listen(), racing two
  // concurrent STT sessions — which would make "Chitti doesn't hear me"
  // worse, not better.
  int _speakGeneration = 0;
  bool _muted = false;
  bool _disposed = false;
  _CallPhase _phase = _CallPhase.connecting;

  /// The full exchange so far, sent as context on every turn — the same
  /// shape guru_chat_screen.dart builds, kept short because a call is a
  /// live conversation, not a document Chitti needs to re-read in full.
  final List<Map<String, String>> _history = [];

  /// Every tool call Chitti made during this call, in order. Handed to
  /// ChittiCallServiceLog when the call ends — see that file's header
  /// for why this is a pass-through of what extractAgentAction already
  /// decided, not a second classification pass.
  final List<ChittiCallIntent> _capturedIntents = [];

  /// The same strings pushed to RTDB via appendTranscript(), kept
  /// locally too so ChittiCallServiceLog.logCall() can write the
  /// permanent Firestore transcript straight from here — no need to
  /// read it back from RTDB right before deleting that very node.
  final List<String> _fullTranscript = [];

  Timer? _elapsedTimer;
  Duration _elapsed = Duration.zero;
  DateTime? _connectedAt;

  String? _activeCallSessionId;
  StreamSubscription<ChittiLiveCallState?>? _liveCallSub;
  bool _isHumanAdminConnected = false;

  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _conversation = ChittiConversationController(
      mode: ChittiConversationMode.call,
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    unawaited(_connect());
  }

  String get _languageCode {
    try {
      return context.read<LocalizationService>().languageCode;
    } catch (_) {
      return 'en';
    }
  }

  String get _ttsLocale {
    try {
      return context.read<LocalizationService>().languageCode == 'ta'
          ? 'ta-IN'
          : 'en-US';
    } catch (_) {
      return 'en-US';
    }
  }

  // FIX (Sep 2026 — "English um some time thappa purinjukutu type
  // pannuthu"): this used to hardcode 'ta_IN'/'en_US' — a guessed
  // string that can silently fail to match what a given phone actually
  // registers for Tamil (casing/format varies by OEM), and always
  // English recognition failing to handle the customer's own English/
  // Tanglish words with the Tamil-only model. guru_chat_screen.dart's
  // voice loop already solved this via ChittiVoiceService
  // .speechLocaleFor() — checks the phone's REAL available locales, and
  // for Tanglish deliberately prefers Indian English over Tamil-only
  // (Indian English recognises code-switched "book pannu" style speech
  // far better). This screen never got that fix; _resolveSttLocale()
  // below ports it over, resolved once in _connect() and cached here.
  String? _resolvedSttLocale;
  String get _sttLocale =>
      _resolvedSttLocale ?? (_languageCode == 'ta' ? 'ta-IN' : 'en-US');

  Future<void> _resolveSttLocale() async {
    try {
      final locales = await _speech.locales();
      _resolvedSttLocale = ChittiVoiceService.speechLocaleFor(
        _languageCode,
        locales.map((l) => l.localeId).toList(growable: false),
      );
    } catch (e) {
      debugPrint('[ChittiCall] Could not resolve speech locale: $e');
      _resolvedSttLocale =
          ChittiVoiceService.speechLocaleFor(_languageCode, const <String>[]);
    }
  }

  /// Both plugin calls below sit on top of real OS permission prompts
  /// and hardware. Neither has ever been observed to hang in this app's
  /// production use — but neither had a bounded worst case before this
  /// screen existed either, because guru_chat_screen.dart's own version
  /// of this init only ever runs after the mic permission is already
  /// granted (the FAB that opens it is gated behind PermissionService
  /// upstream). This screen can be reached directly, so it cannot make
  /// that assumption: a customer who denies (or is silently never asked
  /// for) the mic permission must land on the "failed" screen and its
  /// working End button, not an unbounded wait with a spinner-less
  /// "Connecting..." that never resolves either way.
  Future<void> _connect() async {
    try {
      _speechReady = await _speech
          .initialize(
            onStatus: (status) {
              // Mirrors guru_chat_screen.dart's own handling:
              // 'notListening'/'done' fire between turns constantly and
              // are not a real failure — only react to them by falling
              // through to the next listen, which _handleFinalResult
              // already schedules.
              if (status == 'notListening' || status == 'done') return;
            },
            onError: (error) {
              debugPrint('[ChittiCall] speech error: ${error.errorMsg}');
              // NEW (Sep 22 2026 reaudit — Nizam's "yella error ume
              // venum" request: every surface where Chitti mishears,
              // not just the text-chat screen). See guru_chat_screen
              // .dart's identical hook for the full rationale.
              unawaited(
                AppErrorLogService.logError(
                  message: 'Speech recognition: ${error.errorMsg}',
                  severity: 'WARNING',
                  category: 'chitti_communication',
                  screen: 'chitti_call_screen',
                ),
              );
            },
          )
          .timeout(ChittiCallScreen.initTimeout, onTimeout: () => false);
      if (_speechReady) await _resolveSttLocale();
    } catch (e) {
      debugPrint('[ChittiCall] speech init failed: $e');
      _speechReady = false;
    }

    try {
      await ChittiVoiceService.apply(_tts, _ttsLocale)
          .timeout(ChittiCallScreen.initTimeout);
      _ttsReady = true;
    } catch (e) {
      debugPrint('[ChittiCall] tts init failed: $e');
      _ttsReady = false;
    }

    if (!mounted) return;

    if (!_speechReady || !_ttsReady) {
      setState(() => _phase = _CallPhase.failed);
      return;
    }

    _conversation.start();
    _connectedAt = DateTime.now();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _connectedAt == null) return;
      setState(() => _elapsed = DateTime.now().difference(_connectedAt!));
    });

    final user = FirebaseAuth.instance.currentUser;
    try {
      _activeCallSessionId = await ChittiLiveCallService.instance.startOutgoingCall(
        callerId: user?.uid ?? 'guest',
        callerName: user?.displayName ?? 'Customer',
        callerPhone: user?.phoneNumber ?? '',
      );
      // Records that Chitti itself is actively handling the call —
      // purely informational for admin (whether a human ever also
      // joined is tracked separately via _isHumanAdminConnected and
      // logged at call-end). No customer-facing timer is tied to this
      // anymore — see ChittiCallServiceLog.adminSlaBreached for why
      // that moved to a post-hoc, admin-only computation instead.
      unawaited(ChittiLiveCallService.instance.markChittiAutoAnswered(_activeCallSessionId!));
      _liveCallSub = ChittiLiveCallService.instance.watchCall(_activeCallSessionId!).listen((callState) {
        if (!mounted) return;
        if (callState == null || callState.status == 'ended') {
          _endCall(ChittiCallOutcome.endedByUser);
        } else if (callState.status == 'connected' && callState.handlingMode == 'human' && !_isHumanAdminConnected) {
          setState(() => _isHumanAdminConnected = true);
          unawaited(_handleAdminTakeover());
        }
      });
    } catch (e) {
      debugPrint('[ChittiCall] could not start live session: $e');
    }

    final greeting = _languageCode == 'ta'
        ? 'வணக்கம் பாஸ், சொல்லுங்க, நான் கேட்டுக்கிட்டு இருக்கேன்.'
        : "Hi, I'm listening — go ahead.";
    await _speak(greeting);
  }

  Future<void> _listen() async {
    if (!mounted || !_conversation.isActive || _disposed) return;
    if (_muted) {
      setState(() => _phase = _CallPhase.muted);
      return;
    }
    setState(() => _phase = _CallPhase.listening);
    try {
      await _speech.listen(
        onResult: (result) {
          if (!result.finalResult) return;
          unawaited(_handleFinalResult(result.recognizedWords.trim()));
        },
        listenOptions: stt.SpeechListenOptions(
          localeId: _sttLocale,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      debugPrint('[ChittiCall] listen failed: $e');
      // A single failed listen attempt should not end the call — retry
      // once the current UI frame settles rather than looping tightly.
      if (mounted && _conversation.isActive) {
        Future.delayed(const Duration(seconds: 1), _listen);
      }
    }
  }

  Future<void> _handleFinalResult(String heard) async {
    if (!mounted || !_conversation.isActive) return;
    if (heard.isEmpty) {
      // FIX (Sep 21 2026 — same reaudit pass as _speakGeneration). A
      // stale _speech.listen() session from a previous turn can still
      // deliver an empty finalResult callback after Chitti has already
      // started speaking again (STT plugins don't guarantee a listen()
      // session stops delivering results the instant a new one starts).
      // Only relevant to the EMPTY case — a non-empty result while
      // speaking is exactly what the echo guard / barge-in block below
      // exists to handle, and must not be short-circuited here.
      // Without this, the empty branch would call _listen() itself — a
      // second concurrent STT session racing the one _speak()'s own
      // tail will start when it actually finishes. Silently drop it;
      // the in-flight _speak() call already owns re-opening the mic
      // next.
      if (_conversation.isSpeaking) return;
      // Nothing usable — let the controller's own empty-turn counter
      // decide whether that means "walked away" (it never does in call
      // mode, which is the point of call mode) and just listen again.
      final step = _conversation.onUserSaid(
        '',
        resolvedAnIntent: false,
        awaitingReply: false,
      );
      if (step == ChittiConversationStep.stop) {
        _endCall(ChittiCallOutcome.endedBySpeech);
      } else {
        unawaited(_listen());
      }
      return;
    }

    // ECHO GUARD / BARGE-IN — identical reasoning to guru_chat_screen.
    // dart's twin: the mic stays open while Chitti talks so the customer
    // can cut in, which means it also hears the TTS. Anything that
    // substantially overlaps what Chitti just said is discarded as
    // self-echo; a genuine interruption shares almost no words with it.
    if (_conversation.isSpeaking) {
      if (_conversation.isSelfEcho(heard)) {
        unawaited(_listen());
        return;
      }
      if (_conversation.isStopRequest(heard)) {
        await _tts.stop();
        _conversation.markSpokenDone();
        _endCall(ChittiCallOutcome.endedBySpeech);
        return;
      }
      // FIX (Sep 21 2026 — Nizam: "chitti pesurathu thaan kekkuthu, naan
      // pesuratha purinjukitu chitti answer pannala"). This branch used
      // to call queuePendingTopic(heard) and RETURN — meaning a genuine
      // interruption got silently swallowed for the entire turn the
      // customer actually spoke in. It only resurfaced later, smuggled
      // as plain history text on whatever turn happened to be processed
      // next, and never got its own spoken answer. From the customer's
      // side that looks exactly like "I said something and Chitti just
      // didn't react" — indistinguishable from a real mic failure, but
      // it isn't one: the words were heard and recognised correctly,
      // just never acted on. A real interruption should interrupt: stop
      // Chitti's current sentence and answer THIS utterance right now,
      // the same way a human call would.
      await _tts.stop();
      _conversation.markSpokenDone();
      // Invalidates the interrupted _speak() call's own tail (see
      // _speakGeneration's declaration) — that call's TTS await is about
      // to return now that we've stopped it, and without this it would
      // still run afterSpeaking() -> _listen() itself, racing the
      // _listen() this same turn's own eventual _speak(reply) call will
      // start once it actually has a reply.
      _speakGeneration++;
      // Falls through to the normal processing below — heard is neither
      // empty, echo, nor a stop word, so it is a real utterance worth a
      // real reply.
    }

    if (_conversation.isStopRequest(heard)) {
      _conversation.stop();
      _endCall(ChittiCallOutcome.endedBySpeech);
      return;
    }

    setState(() => _phase = _CallPhase.thinking);
    _history.add({'role': 'user', 'content': heard});
    _fullTranscript.add('Customer: $heard');
    if (_activeCallSessionId != null) {
      unawaited(ChittiLiveCallService.instance.appendTranscript(_activeCallSessionId!, 'Customer: $heard'));
    }

    // FIX (Sep 7 2026 — voice-call audit, "not like Gemini voice mode /
    // offline knowledge not proper" report): every OTHER Chitti entry
    // point — guru_chat_screen.dart, guru_overlay_service.dart (including
    // its own voice mode) — checks ChittiLocalAnswerService (the
    // instant, zero-network "what is this section/tool/screen" layer)
    // before ever reaching the model. This call screen skipped it
    // entirely and went straight to a full GuruApiService().sendMessage()
    // network round trip for EVERY single utterance — including simple
    // app questions the local layer already answers for free elsewhere.
    // That is a real, measurable chunk of the latency that makes this
    // feel slower/less responsive than a native voice model: a
    // cascaded STT-then-network-then-TTS pipeline pays for a round trip
    // it did not need to.
    //
    // Deliberately NOT wiring in ChittiLocalIntentEngine (the ACTION
    // layer) here too — that layer can navigate screens and execute
    // side effects (book a ride, add to cart), none of which has a
    // sensible outcome on an audio-only, full-screen call with no UI to
    // show a result on. Only the read-only, informational answer layer
    // belongs here.
    //
    // Unconditional (not gated behind "no API key", unlike the other
    // two callers) — the whole point in THIS screen is shaving latency
    // off a live conversation, not just covering for a missing key.
    final localAnswer = await ChittiLocalAnswerService.answerWithScreen(
      heard,
      languageCode: _languageCode,
    );
    if (localAnswer != null) {
      _fullTranscript.add('Chitti: ${localAnswer.text}');
      if (_activeCallSessionId != null) {
        unawaited(ChittiLiveCallService.instance
            .appendTranscript(_activeCallSessionId!, 'Chitti: ${localAnswer.text}'),);
      }
      _history.add({'role': 'assistant', 'content': localAnswer.text});
      // Same turn-bookkeeping the network path below always does before
      // speaking — an informational answer is still a real turn as far
      // as the conversation controller's own state is concerned.
      final localStep = _conversation.onUserSaid(
        heard,
        resolvedAnIntent: false,
        awaitingReply: false,
      );
      if (localStep == ChittiConversationStep.stop) {
        _endCall(ChittiCallOutcome.endedBySpeech);
        return;
      }
      await _speak(localAnswer.text);
      return;
    }

    // NEW (Sep 2026 — Nizam: "customer oru intent or avanga requirement
    // ah chitti kitta sonnangana apo chitti antha call ah namma
    // customer app pesi mudichathum namma admin app ku varanum").
    //
    // The SAME extraction the full chat screen uses to actually act on
    // a request — not a second opinion about what the customer meant.
    // Fire-and-forget on purpose: a slow or failed tool-call check must
    // never delay the spoken reply the customer is waiting for, and a
    // customer who only wanted to chat should never notice this ran at
    // all. Collected here; _endCall decides whether any of it is worth
    // writing down.
    unawaited(
      GuruApiService().extractAgentAction(message: heard).then((action) {
        if (action == null) return;
        final actionType = action['action'] as String?;
        if (actionType == null) return;
        final detail = Map<String, dynamic>.from(action)..remove('action');
        _capturedIntents.add(
          ChittiCallIntent(actionType: actionType, detail: detail),
        );
      }).catchError((Object e) {
        debugPrint('[ChittiCall] extractAgentAction failed: $e');
      }),
    );

    String reply;
    try {
      reply = await GuruApiService().sendMessage(
        message: heard,
        history: _history,
        languageLabel: _languageCode == 'ta' ? 'Tamil' : 'English',
      );
    } catch (e) {
      debugPrint('[ChittiCall] sendMessage failed: $e');
      reply = _languageCode == 'ta'
          ? 'மன்னிக்கணும், இப்போ கேக்கல. மறுபடி சொல்றீங்களா?'
          : "Sorry, I didn't catch that — could you say it again?";
    }
    // FIX (Sep 6 2026 security/correctness audit — "Chitti keeps
    // talking, and the customer can hear Chitti and the admin
    // simultaneously, after admin takeover"): sendMessage() above is a
    // network round trip. If the admin tapped "Take Over" while it was
    // in flight, _handleAdminTakeover() already ran, set _ended = true,
    // and placed a real phone call to this customer — but this
    // coroutine had no way to know that, and would otherwise sail on to
    // _speak(reply) and start talking over that live call. `mounted`
    // alone doesn't catch this: it only flips after Flutter's next
    // frame actually disposes the widget, not the instant
    // Navigator.pop() is called.
    if (!mounted || _disposed || _ended) return;
    _history.add({'role': 'assistant', 'content': reply});
    _fullTranscript.add('Chitti: $reply');
    if (_activeCallSessionId != null) {
      unawaited(ChittiLiveCallService.instance.appendTranscript(_activeCallSessionId!, 'Chitti: $reply'));
    }
    // A call is a live conversation, not a transcript Chitti has to
    // re-read in full on every turn — keep the last few exchanges only.
    if (_history.length > 12) {
      _history.removeRange(0, _history.length - 12);
    }

    if (_conversation.hasPendingTopic) {
      final pending = _conversation.popPendingTopic();
      if (pending != null) {
        _history.add({'role': 'user', 'content': pending.text});
      }
    }

    // onUserSaid's resolvedAnIntent/awaitingReply distinction barely
    // matters in call mode: onUserSaid only uses them to decide whether
    // to auto-stop, and call mode never auto-stops on its own — see the
    // controller's own header. Passing false/false here is therefore not
    // a shortcut, it is the correct input for a mode that keeps the line
    // open regardless.
    final step = _conversation.onUserSaid(
      heard,
      resolvedAnIntent: false,
      awaitingReply: false,
    );
    if (step == ChittiConversationStep.stop) {
      _endCall(ChittiCallOutcome.endedBySpeech);
      return;
    }
    await _speak(reply);
  }

  Future<void> _speak(String text) async {
    // Last line of defense (Sep 6 2026 audit) for the same admin-
    // takeover race described at _handleFinalResult's call site above —
    // any OTHER future caller of _speak() gets this protection too, not
    // just that one call path.
    if (!mounted || _disposed || _ended || text.trim().isEmpty) return;
    final myGeneration = ++_speakGeneration;
    setState(() => _phase = _CallPhase.speaking);
    _conversation.markSpeaking(text);
    try {
      await _tts.stop();
      // See guru_chat_screen.dart's identical comment: on some platforms
      // the completion callback can simply never fire. The timeout is
      // what keeps a stuck TTS engine from freezing the whole call.
      await _tts.awaitSpeakCompletion(true);
      try {
        await _tts.speak(text).timeout(const Duration(seconds: 20));
      } on TimeoutException {
        debugPrint('[ChittiCall] TTS completion never fired — continuing.');
        await _tts.stop();
      }
    } catch (e) {
      debugPrint('[ChittiCall] speak failed: $e');
    }
    // FIX (Sep 21 2026 — same reaudit pass as _speakGeneration). The
    // entry guard above only catches _ended/_disposed becoming true
    // BEFORE this call started — if admin takeover (_handleAdminTakeover)
    // or _endCall land WHILE the TTS await above is in flight, only
    // `mounted` was rechecked here, and mounted can still be true for a
    // widget that has already logically ended (Navigator.pop() hasn't
    // completed the frame yet). Without this, afterSpeaking()/_listen()
    // could reopen the mic after the call already handed off to a real
    // human phone line or was explicitly ended.
    if (!mounted || _disposed || _ended) return;
    if (myGeneration != _speakGeneration) {
      // Superseded — an interruption (or a newer _speak() call) already
      // moved the conversation on while this call's TTS was in flight.
      // That newer owner is responsible for its own afterSpeaking() /
      // _listen() call; this stale tail must not also make one.
      return;
    }
    final step = _conversation.afterSpeaking();
    if (step == ChittiConversationStep.listen) {
      unawaited(_listen());
    } else {
      _endCall(ChittiCallOutcome.endedBySpeech);
    }
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    if (_muted) {
      unawaited(_speech.stop());
      setState(() => _phase = _CallPhase.muted);
    } else if (_conversation.isActive && !_conversation.isSpeaking) {
      unawaited(_listen());
    }
  }

  /// Admin took the call onto a real phone line (see
  /// admin_incoming_call_dialog.dart's Talk Live / Take Over — both
  /// launch a real `tel:` call to the customer's number the instant
  /// they're tapped). From this exact moment Chitti must never speak or
  /// listen again: the mic and speaker need to be free for that
  /// incoming phone call, and this screen continuing its own STT/TTS
  /// loop would literally talk over Nizam.
  ///
  /// Deliberately does NOT reuse _speak()/_endCall():
  /// - _speak() ends by calling _conversation.afterSpeaking(), which
  ///   would schedule another _listen() — exactly the "Chitti keeps
  ///   talking after handoff" bug this exists to fix.
  /// - _endCall() calls ChittiLiveCallService.instance.endCall(), which
  ///   would mark the Firestore session 'ended' — wrong here, since the
  ///   conversation is still live, just no longer Chitti's; admin ends
  ///   it from their own side when the real phone call finishes.
  Future<void> _handleAdminTakeover() async {
    if (_disposed || _ended) return;
    _ended = true;
    // Stop listening and speaking immediately so the phone's microphone
    // and audio hardware are 100% free before the cellular call connects.
    _conversation.stop();
    unawaited(_speech.stop());
    unawaited(_tts.stop());
    _elapsedTimer?.cancel();
    _liveCallSub?.cancel();

    if (mounted) {
      final msg = _languageCode == 'ta'
          ? 'நிஜாம் சார் நேரடி அழைப்பில் இணைகிறார்...'
          : 'Connecting to Nizam on phone call...';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
        ),
      );
    }

    unawaited(_logCallAndCleanup(ChittiCallOutcome.handedOffToAdmin));
    if (mounted) Navigator.of(context).pop(ChittiCallOutcome.handedOffToAdmin);
  }

  bool _ended = false;

  void _endCall(ChittiCallOutcome outcome) {
    if (_disposed || _ended) return;
    _ended = true;
    _conversation.stop();
    unawaited(_speech.stop());
    unawaited(_tts.stop());
    _elapsedTimer?.cancel();
    _liveCallSub?.cancel();
    unawaited(_logCallAndCleanup(outcome));
    if (mounted) Navigator.of(context).pop(outcome);
  }

  /// Writes the PERMANENT Firestore record first, then deletes the
  /// ephemeral RTDB node — never the other way around, per Nizam's
  /// "100% reliably recorded before any temporary data is deleted"
  /// requirement. Sequenced with a plain `await` inside one async
  /// function (not two separate unawaited calls) specifically so a
  /// slow/failed logCall can never race a cleanupCall that runs first.
  ///
  /// Passes `adminJoined: _isHumanAdminConnected` so
  /// ChittiCallServiceLog can compute the admin-only SLA flag (a call
  /// that ran long and no human ever joined) — purely for admin's own
  /// after-the-fact visibility, per Nizam's decision to drop the
  /// customer-facing 45s timeout entirely rather than ever interrupt a
  /// call Chitti is successfully handling alone.
  Future<void> _logCallAndCleanup(ChittiCallOutcome outcome) async {
    final sessionId = _activeCallSessionId;
    final connectedAt = _connectedAt;
    if (connectedAt != null) {
      try {
        await ChittiCallServiceLog.logCall(
          intents: _capturedIntents,
          callStartedAt: connectedAt,
          callEndedAt: DateTime.now(),
          outcome: outcome.name,
          adminJoined: _isHumanAdminConnected,
          fullTranscript: List<String>.from(_fullTranscript),
        );
      } catch (e) {
        debugPrint('[ChittiCall] logCall failed: $e');
      }
    }
    if (sessionId != null) {
      await ChittiLiveCallService.instance.cleanupCall(sessionId);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _elapsedTimer?.cancel();
    _liveCallSub?.cancel();
    _pulse.dispose();
    unawaited(_speech.stop());
    unawaited(_tts.stop());
    super.dispose();
  }

  String get _statusText {
    final ta = _languageCode == 'ta';
    return switch (_phase) {
      _CallPhase.connecting => ta ? 'இணைக்கிறேன்...' : 'Connecting...',
      _CallPhase.listening => ta ? 'கேட்டுக்கிட்டு இருக்கேன்...' : 'Listening...',
      _CallPhase.thinking => ta ? 'யோசிக்கிறேன்...' : 'Thinking...',
      _CallPhase.speaking => ta ? 'பேசுறேன்...' : 'Speaking...',
      _CallPhase.muted => ta ? 'மியூட் ஆகியிருக்கு' : 'Muted',
      _CallPhase.failed => ta
          ? 'மைக் அல்லது குரல் இப்போ ரீச் ஆகல'
          : 'Could not reach the mic or voice engine',
    };
  }

  static String _formatElapsed(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _endCall(ChittiCallOutcome.endedByUser);
      },
      child: Scaffold(
        backgroundColor: context.colors.background,
        body: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 28),
              AnimatedBuilder(
                animation: _pulse,
                builder: (context, child) {
                  final scale = _phase == _CallPhase.listening ||
                          _phase == _CallPhase.speaking
                      ? 1.0 + (_pulse.value * 0.06)
                      : 1.0;
                  return Transform.scale(scale: scale, child: child);
                },
                child: AiBotAvatar(
                  size: 128,
                  fallbackColor: context.colors.accent,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                _isHumanAdminConnected ? 'Nizam (NJ Tech Admin)' : 'Chitti',
                style: GoogleFonts.outfit(
                  color: context.colors.text,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _isHumanAdminConnected
                    ? (_languageCode == 'ta' ? 'நிஜாம் சாருடன் லைவில் உள்ளீர்கள்' : 'Live with Admin')
                    : _statusText,
                style: GoogleFonts.outfit(
                  color: _isHumanAdminConnected ? const Color(0xFF4ADE80) : context.colors.mutedText,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (_phase != _CallPhase.connecting &&
                  _phase != _CallPhase.failed) ...[
                const SizedBox(height: 4),
                Text(
                  _formatElapsed(_elapsed),
                  style: GoogleFonts.outfit(
                    color: context.colors.mutedText,
                    fontSize: 12.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              const Spacer(),
              if (_phase == _CallPhase.failed)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    _languageCode == 'ta'
                        ? 'மைக் அல்லது ஸ்பீக்கர் அனுமதி வேணும். Settings-ல் சரி பண்ணிட்டு மறுபடி முயற்சி பண்ணுங்க.'
                        : 'Chitti needs microphone access to take this call. '
                            'Check your permission settings and try again.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      color: context.colors.mutedText,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ),
              const SizedBox(height: 36),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _CallActionButton(
                    icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    label: _muted ? 'Unmute' : 'Mute',
                    background: context.colors.surface,
                    iconColor: context.colors.text,
                    onTap: _phase == _CallPhase.failed ? null : _toggleMute,
                  ),
                  const SizedBox(width: 28),
                  _CallActionButton(
                    icon: Icons.call_end_rounded,
                    label: 'End',
                    background: const Color(0xFFE53935),
                    iconColor: Colors.white,
                    large: true,
                    onTap: () => _endCall(ChittiCallOutcome.endedByUser),
                  ),
                ],
              ),
              const SizedBox(height: 48),
            ],
          ),
        ),
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  const _CallActionButton({
    required this.icon,
    required this.label,
    required this.background,
    required this.iconColor,
    required this.onTap,
    this.large = false,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color iconColor;
  final VoidCallback? onTap;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final size = large ? 68.0 : 56.0;
    return Column(
      children: [
        Material(
          color: background,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(icon, color: iconColor, size: large ? 30 : 24),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: GoogleFonts.outfit(
            color: context.colors.mutedText,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
