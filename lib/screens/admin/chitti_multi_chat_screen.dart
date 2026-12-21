// lib/screens/admin/chitti_multi_chat_screen.dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import '../../services/chitti/chitti_accessibility_bridge.dart';
import '../../services/chitti/chitti_action_executor.dart';
import '../../services/chitti/chitti_contact_resolver.dart';
import '../../services/chitti/chitti_local_intent_engine.dart';
import '../../services/chitti/chitti_memory_extractor.dart';
import '../../services/chitti/chitti_orchestrator_service.dart';
import '../../services/chitti/chitti_screen_loop.dart';
import '../../services/chitti/chitti_voice_dispatch_guard.dart';
import '../../services/chitti_neural_memory_service.dart';
import '../../services/guru_admin_api_service.dart';
import '../../services/guru_overlay_service.dart';
import 'admin_dialer_screen.dart';
import 'admin_whatsapp_multi_send_screen.dart';

/// Multi-tab Chitti AI workspace so the admin can open multiple independent
/// task/chat pages, persist their history in Hive, and run both offline
/// commands (call/WhatsApp) and real Chitti AI queries.
class ChittiMultiChatScreen extends StatefulWidget {
  const ChittiMultiChatScreen({super.key});

  @override
  State<ChittiMultiChatScreen> createState() => _ChittiMultiChatScreenState();
}

class _ChatMessage {
  final bool isUser;
  final String text;
  final DateTime at;
  final bool isError;

  _ChatMessage({
    required this.isUser,
    required this.text,
    required this.at,
    this.isError = false,
  });

  Map<String, dynamic> toMap() => {
        'isUser': isUser,
        'text': text,
        'at': at.toIso8601String(),
        'isError': isError,
      };

  factory _ChatMessage.fromMap(Map<dynamic, dynamic> map) => _ChatMessage(
        isUser: map['isUser'] == true,
        text: (map['text'] ?? '').toString(),
        at: DateTime.tryParse((map['at'] ?? '').toString()) ?? DateTime.now(),
        isError: map['isError'] == true,
      );
}

class _ChittiTaskTab {
  final String taskId;
  String title;
  String
      status; // draft, planning, awaiting_approval, pending, in_progress, review_ready, completed, failed
  String? bridgeTaskId;
  final List<_ChatMessage> messages;
  final TextEditingController inputCtrl = TextEditingController();
  bool isLoading = false;
  String? lastFailedPrompt;
  // Transient confirmation-gated local tool call. It is intentionally not
  // persisted: a sensitive action must be re-issued after an app restart.
  Map<String, dynamic>? pendingLocalAction;

  _ChittiTaskTab({
    required this.taskId,
    required this.title,
    required this.messages,
    this.status = 'draft',
    this.bridgeTaskId,
  });

  Map<String, dynamic> toMap() => {
        'taskId': taskId,
        'title': title,
        'status': status,
        'bridgeTaskId': bridgeTaskId,
        'messages': messages.map((m) => m.toMap()).toList(),
      };

  factory _ChittiTaskTab.fromMap(Map<dynamic, dynamic> map) => _ChittiTaskTab(
        taskId: (map['taskId'] ?? '').toString(),
        title: (map['title'] ?? 'Task').toString(),
        status: (map['status'] ?? 'draft').toString(),
        bridgeTaskId: map['bridgeTaskId']?.toString(),
        messages: ((map['messages'] as List?) ?? const [])
            .whereType<Map<dynamic, dynamic>>()
            .map(_ChatMessage.fromMap)
            .toList(),
      );
}

class _ChittiMultiChatScreenState extends State<ChittiMultiChatScreen> {
  static const String _hiveBoxName = 'chitti_multi_chat_tabs';
  final List<_ChittiTaskTab> _tabs = [];
  final Map<String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>
      _bridgeSubs = {};
  int _activeIndex = 0;
  bool _voiceModeEnabled = true;
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;
  bool _allowAutoRelisten = false;
  final ChittiVoiceDispatchGuard _voiceDispatchGuard =
      ChittiVoiceDispatchGuard();

  Future<void> _toggleVoiceMode() async {
    final next = !_voiceModeEnabled;
    setState(() => _voiceModeEnabled = next);
    await _box?.put('voiceModeEnabled', next);
    if (!next) {
      _allowAutoRelisten = false;
      unawaited(_speech.stop());
      unawaited(GuruOverlayService.instance.stopSpeaking());
    }
  }

  Future<void> _toggleTabMic(_ChittiTaskTab tab, {bool fromAutoRelisten = false}) async {
    if (_isListening) {
      _allowAutoRelisten = false;
      await _speech.stop();
      if (mounted) setState(() => _isListening = false);
      return;
    }
    if (!fromAutoRelisten) {
      _allowAutoRelisten = _voiceModeEnabled;
    }
    // Barge-in: stop any active TTS before opening the microphone.
    unawaited(GuruOverlayService.instance.stopSpeaking());
    final ok = await _speech.initialize(
      onError: (_) {
        _allowAutoRelisten = false;
        unawaited(_speech.stop());
        if (mounted) setState(() => _isListening = false);
      },
      onStatus: (status) {
        if ((status == 'done' || status == 'notListening') && mounted) {
          setState(() => _isListening = false);
        }
      },
    );
    if (!ok || !mounted) return;
    setState(() => _isListening = true);
    final sessionId = _voiceDispatchGuard.beginSession();
    await _speech.listen(
      onResult: (result) {
        final words = result.recognizedWords.trim();
        if (words.isEmpty || !mounted) return;
        tab.inputCtrl.text = words;
        if (result.finalResult) {
          // Per-listen guard: ignore duplicate finalResult callbacks for the
          // same listening session so a command is never dispatched twice.
          if (!_voiceDispatchGuard.claimFinal(sessionId)) return;
          final sw = Stopwatch()..start();
          unawaited(_speech.stop());
          setState(() => _isListening = false);
          unawaited(
            _handleSend(tab).whenComplete(() {
              sw.stop();
              debugPrint(
                '[ChittiPipeline] intent="$words" -> tool=multi_chat_send -> result=done -> ${sw.elapsedMilliseconds}ms',
              );
              if (mounted &&
                  _voiceModeEnabled &&
                  _allowAutoRelisten &&
                  !_isListening) {
                unawaited(_toggleTabMic(tab, fromAutoRelisten: true));
              }
            }),
          );
        }
      },
    );
  }

  /// Keep the conversation alive when a command launches an external app.
  /// The tab-local SpeechToText session is tied to this route and is stopped
  /// by Android when Chrome/WhatsApp/the dialer comes to the foreground. The
  /// global Guru overlay is the only voice surface that can continue across
  /// that app boundary.
  void _handoffVoiceAcrossAppBoundary() {
    if (!mounted || !_voiceModeEnabled) return;
    _allowAutoRelisten = false;
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (mounted && _voiceModeEnabled) {
          GuruOverlayService.instance.show(autoStartMic: true);
        }
      }),
    );
  }

  Box<dynamic>? _box;

  @override
  void initState() {
    super.initState();
    unawaited(ChittiOrchestratorService.instance.init());
    _initHive();
  }

  Future<void> _initHive() async {
    try {
      _box = await Hive.openBox<dynamic>(_hiveBoxName);
      final savedVoiceMode = _box?.get('voiceModeEnabled');
      if (savedVoiceMode is bool && mounted) {
        _voiceModeEnabled = savedVoiceMode;
      }
      final saved = _box?.get('tabs');
      if (saved is List && saved.isNotEmpty) {
        final loaded = saved
            .whereType<Map<dynamic, dynamic>>()
            .map(_ChittiTaskTab.fromMap)
            .toList();
        if (loaded.isNotEmpty && mounted) {
          setState(() {
            _tabs.addAll(loaded);
            _activeIndex = 0;
          });
          for (final t in loaded) {
            if (t.bridgeTaskId != null &&
                t.status != 'completed' &&
                t.status != 'failed') {
              _listenBridgeTask(t, t.bridgeTaskId!);
            }
          }
          return;
        }
      }
    } catch (_) {
      // Fallback to in-memory tab if Hive fails.
    }
    if (mounted && _tabs.isEmpty) {
      _addNewTab(initialTitle: 'Task 1');
    }
  }

  Future<void> _persistTabs() async {
    try {
      _box ??= await Hive.openBox<dynamic>(_hiveBoxName);
      await _box?.put('tabs', _tabs.map((t) => t.toMap()).toList());
    } catch (_) {}
  }

  @override
  void dispose() {
    unawaited(_speech.stop());
    _isListening = false;
    for (final sub in _bridgeSubs.values) {
      sub.cancel();
    }
    for (final t in _tabs) {
      t.inputCtrl.dispose();
    }
    super.dispose();
  }

  void _addNewTab({String? initialTitle}) {
    final idx = _tabs.length + 1;
    setState(() {
      _tabs.add(
        _ChittiTaskTab(
          taskId: 'task_${DateTime.now().microsecondsSinceEpoch}',
          title: initialTitle ?? 'Task $idx',
          messages: [
            _ChatMessage(
              isUser: false,
              text:
                  'Chitti AI ready! Ask anything, or use offline commands:\n• "call <name or number>"\n• "whatsapp <message>"',
              at: DateTime.now(),
            ),
          ],
        ),
      );
      _activeIndex = _tabs.length - 1;
    });
    _persistTabs();
  }

  Future<void> _handleSend(_ChittiTaskTab tab, {String? overridePrompt}) async {
    final raw = (overridePrompt ?? tab.inputCtrl.text).trim();
    if (raw.isEmpty || tab.isLoading) return;
    if (overridePrompt == null) tab.inputCtrl.clear();

    setState(() {
      tab.lastFailedPrompt = null;
      tab.messages
          .add(_ChatMessage(isUser: true, text: raw, at: DateTime.now()));
    });
    await _persistTabs();

    final lower = raw.toLowerCase();

    // 0. Instant Follow-up Navigation (Back / Next)
    // 0. Instant Follow-up Navigation (Back / Next) & Sub-Agent Controls
    if (lower == 'status' ||
        lower == 'agents' ||
        lower == 'agent status' ||
        lower.contains('என்ன நடக்குது')) {
      final summary = ChittiOrchestratorService.instance.statusSummary();
      if (!mounted) return;
      setState(() {
        tab.messages.add(
          _ChatMessage(isUser: false, text: summary, at: DateTime.now()),
        );
      });
      await _persistTabs();
      return;
    }
    final stopMatch = RegExp(r'^stop\s+agent\s+([1-4])$').firstMatch(lower);
    if (stopMatch != null) {
      final slot = int.parse(stopMatch.group(1)!);
      final ok = ChittiOrchestratorService.instance.stopAgent(slot);
      if (!mounted) return;
      setState(() {
        tab.messages.add(
          _ChatMessage(
            isUser: false,
            text: ok
                ? 'Agent $slot stopped.'
                : 'Agent $slot is not currently active.',
            at: DateTime.now(),
          ),
        );
      });
      await _persistTabs();
      return;
    }
    final approveMatch =
        RegExp(r'^approve\s+agent\s+([1-4])$').firstMatch(lower);
    if (approveMatch != null) {
      final slot = int.parse(approveMatch.group(1)!);
      final ok = await ChittiOrchestratorService.instance.approveAgent(slot);
      if (!mounted) return;
      setState(() {
        tab.messages.add(
          _ChatMessage(
            isUser: false,
            text: ok
                ? 'Agent $slot approved.'
                : 'Agent $slot is not waiting for approval.',
            at: DateTime.now(),
          ),
        );
      });
      await _persistTabs();
      return;
    }
    if (lower == 'back' || lower == 'go back' || lower == 'பேக்') {
      final popped = await Navigator.maybePop(context);
      if (!popped) {
        await ChittiAccessibilityBridge.instance.clickElement('Back');
      }
      return;
    }
    if (lower == 'next' || lower == 'நெக்ஸ்ட்') {
      await ChittiAccessibilityBridge.instance.clickElement('Next');
      return;
    }

    // 1. Offline Call by Name or Number (English, Tamil & Tanglish)
    if (ChittiContactResolver.isCallIntent(raw)) {
      final target = raw
          .replaceAll(
            RegExp(
              r'\b(call|pannu|panna|ku|to|please|கால்|பண்ணு)\b',
              caseSensitive: false,
            ),
            ' ',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (target.isNotEmpty) {
        await _tryOfflineCall(tab, target);
        return;
      }
    }

    // 2. WhatsApp Multi-Send by Name
    if (lower.startsWith('whatsapp ') || lower.startsWith('wa ')) {
      final msg = raw
          .replaceFirst(RegExp(r'^(whatsapp|wa)\s+', caseSensitive: false), '')
          .trim();
      if (!mounted) return;
      setState(() {
        tab.messages.add(
          _ChatMessage(
            isUser: false,
            text: 'Opening WhatsApp Multi-Send with message: "$msg"',
            at: DateTime.now(),
          ),
        );
      });
      await _persistTabs();
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => AdminWhatsappMultiSendScreen(initialMessage: msg),
        ),
      );
      return;
    }

    // 2.5 Deterministic local intent engine check (before LLM/ScreenLoop)
    final localIntent = ChittiLocalIntentEngine.resolve(raw);
    if (localIntent != null &&
        localIntent.action != null &&
        localIntent.confidence >= ChittiLocalIntentEngine.confidenceThreshold) {
      final localSw = Stopwatch()..start();
      debugPrint(
        '[ChittiPipeline] intent="$raw" -> tool=${localIntent.action} -> result=dispatching',
      );
      setState(() {
        tab.isLoading = true;
        tab.status = 'running';
      });
      try {
        final result = await ChittiActionExecutor.execute(
          localIntent.args,
          context: context,
        );
        if (!mounted) return;
        localSw.stop();
        final reply = result.text.isEmpty
            ? (result.success ? 'Done.' : 'That action did not complete.')
            : result.text;
        setState(() {
          tab.isLoading = false;
          tab.pendingLocalAction = result.pendingConfirmAction;
          tab.status = result.pendingConfirmAction == null
              ? (result.success ? 'completed' : 'failed')
              : 'awaiting_approval';
          tab.messages.add(
            _ChatMessage(
              isUser: false,
              text: reply,
              at: DateTime.now(),
              isError: !result.success,
            ),
          );
        });
        debugPrint(
          '[ChittiPipeline] intent="$raw" -> tool=${localIntent.action} -> '
          'result=${result.success ? 'ok' : 'failed'} -> ${localSw.elapsedMilliseconds}ms',
        );
        if (_voiceModeEnabled && reply.isNotEmpty) {
          await GuruOverlayService.instance.speakAssistantMessage(reply);
        }
        if (localIntent.action == 'open_external_app') {
          _handoffVoiceAcrossAppBoundary();
        }
        await _persistTabs();
        return;
      } catch (e) {
        localSw.stop();
        debugPrint(
          '[ChittiPipeline] intent="$raw" -> tool=${localIntent.action} -> '
          'result=error -> ${localSw.elapsedMilliseconds}ms: $e',
        );
        if (mounted) {
          setState(() {
            tab.isLoading = false;
            tab.status = 'failed';
          });
        }
        return;
      }
    }

    // 3. Zero-Touch Accessibility Automation (ChittiScreenLoop)
    // 3. Zero-Touch Accessibility Automation dispatched to 4-Agent Orchestrator
    //    so the chat box never blocks while the agent works in the background.
    if (lower.startsWith('auto ') ||
        lower.startsWith('do ') ||
        lower.startsWith('open ') ||
        lower.startsWith('tap ') ||
        lower.startsWith('scroll ') ||
        lower.startsWith('browser ')) {
      final goal = raw
          .replaceFirst(RegExp(r'^(auto|do)\s+', caseSensitive: false), '')
          .trim();
      final orchestrator = ChittiOrchestratorService.instance;
      late final int assignedSlot;
      assignedSlot = await orchestrator.dispatch(
        goal: goal,
        kind: ChittiSubAgentKind.uiAutomation,
        needsScreenLock: true,
        runner: (isCancelled, reportProgress) async {
          reportProgress('Reading screen for "$goal"...');
          final res = await ChittiScreenLoop.run(goal);
          if (isCancelled()) return 'Cancelled';
          final summaryText = res.transcript.isNotEmpty
              ? res.transcript.join('\n')
              : 'Completed ${res.stepsTaken} steps (${res.ending.name}).';
          if (res.ending == ChittiLoopEnding.awaitingConfirmation &&
              res.pendingStep != null &&
              assignedSlot > 0) {
            final pendingStep = res.pendingStep!;
            final pendingScreen = res.pendingScreen;
            orchestrator.markWaitingApproval(
              slot: assignedSlot,
              reason: res.pendingReason.isNotEmpty
                  ? res.pendingReason
                  : 'Waiting for approval to perform next step',
              onApprove: () async {
                final ok = await ChittiScreenLoop.performApproved(
                  pendingStep,
                  approvedScreen: pendingScreen,
                );
                return ok
                    ? 'Approved step executed.'
                    : 'Screen changed or action failed before approval ran.';
              },
            );
          }
          if (mounted) {
            setState(() {
              tab.isLoading = false;
              tab.status = res.ending == ChittiLoopEnding.awaitingConfirmation
                  ? 'awaiting_approval'
                  : (res.ending == ChittiLoopEnding.actionFailed ||
                          res.ending == ChittiLoopEnding.unreadableStep)
                      ? 'failed'
                      : 'completed';
              tab.messages.add(
                _ChatMessage(
                  isUser: false,
                  text: '[Agent $assignedSlot] $summaryText',
                  at: DateTime.now(),
                  isError: res.ending == ChittiLoopEnding.actionFailed ||
                      res.ending == ChittiLoopEnding.unreadableStep,
                ),
              );
            });
            await _persistTabs();
          }
          if (RegExp(
            r'\b(open|chrome|browser|whatsapp|maps|dialer|call)\b',
            caseSensitive: false,
          ).hasMatch(goal)) {
            _handoffVoiceAcrossAppBoundary();
          }
          return summaryText;
        },
      );
      if (!mounted) return;
      setState(() {
        tab.isLoading = true;
        tab.status = 'running';
        tab.messages.add(
          _ChatMessage(
            isUser: false,
            text: assignedSlot > 0
                ? 'Assigned to Agent $assignedSlot (running in background). You can keep chatting or type "status".'
                : 'All 4 agents are busy — queued behind active tasks. Type "status" anytime.',
            at: DateTime.now(),
          ),
        );
      });
      await _persistTabs();
      return;
    }

    // 4. Real Chitti AI Pipeline (GuruAdminApiService)
    setState(() {
      tab.isLoading = true;
      tab.status = 'planning';
    });
    try {
      final nonError = tab.messages.where((m) => !m.isError).toList();
      final recent = nonError.length > 16
          ? nonError.sublist(nonError.length - 16)
          : nonError;
      final history = recent
          .map(
            (m) => <String, String>{
              'role': m.isUser ? 'user' : 'assistant',
              'content': m.text,
            },
          )
          .toList();

      final reply = await GuruAdminApiService().sendMessage(
        message: raw,
        history: history,
      );
      if (!mounted) return;
      final isDevTask = RegExp(
        r'\b(fix|build|implement|refactor|deploy|commit|bug|issue|pr|bridge|codex|antigravity|code)\b',
        caseSensitive: false,
      ).hasMatch(raw);
      setState(() {
        tab.isLoading = false;
        tab.status = isDevTask ? 'awaiting_approval' : 'completed';
        tab.messages.add(
          _ChatMessage(isUser: false, text: reply, at: DateTime.now()),
        );
      });
      // Multi-Chat owns the transcript widget, but Chitti's voice must stay
      // centralized so queueing, barge-in, chunking and stop all behave the
      // same as the global overlay.
      if (_voiceModeEnabled) {
        unawaited(GuruOverlayService.instance.speakAssistantMessage(reply));
      }
      // Only explicit preferences/corrections are extracted here. A
      // workflow must be recorded by the action-completion path with a real
      // verifiedAction, never merely because the prompt sounds like a task.
      final candidates = ChittiMemoryExtractor.extractFromTurn(userText: raw);
      if (candidates.isNotEmpty) {
        final tenantId = FirebaseAuth.instance.currentUser?.uid ?? 'admin';
        for (final c in candidates) {
          unawaited(
            ChittiNeuralMemoryService.instance.record(
              dimension: c.kind.name,
              insight: c.value,
              tenantId: tenantId,
              confidence: c.confidence,
              expiresAt: c.expiresAt,
            ),
          );
        }
      }
      await _persistTabs();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        tab.isLoading = false;
        tab.status = 'failed';
        tab.lastFailedPrompt = raw;
        tab.messages.add(
          _ChatMessage(
            isUser: false,
            text: 'AI request failed: $e',
            at: DateTime.now(),
            isError: true,
          ),
        );
      });
      await _persistTabs();
    }
  }

  Future<void> _tryOfflineCall(_ChittiTaskTab tab, String target) async {
    final digitsOnly = target.replaceAll(RegExp('[^0-9+]'), '');
    if (digitsOnly.length >= 6 &&
        RegExp(r'^[0-9+]+$').hasMatch(target.replaceAll(' ', ''))) {
      final uri = Uri(scheme: 'tel', path: digitsOnly);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        await _logOfflineCall(digitsOnly, digitsOnly);
        if (mounted) {
          setState(() {
            tab.messages.add(
              _ChatMessage(
                isUser: false,
                text: 'Offline dialing $digitsOnly [Logged]...',
                at: DateTime.now(),
              ),
            );
          });
          await _persistTabs();
        }
        return;
      }
    }

    try {
      final granted = await FlutterContacts.requestPermission(readonly: true);
      if (!granted) {
        if (mounted) {
          setState(() {
            tab.messages.add(
              _ChatMessage(
                isUser: false,
                text: 'Contacts permission needed to call "$target" offline.',
                at: DateTime.now(),
              ),
            );
          });
          await _persistTabs();
        }
        return;
      }
      final contacts = await FlutterContacts.getContacts(withProperties: true);
      final q = target.toLowerCase();
      final match = contacts.where((c) {
        return c.phones.isNotEmpty && c.displayName.toLowerCase().contains(q);
      }).toList();

      if (match.isEmpty) {
        if (mounted) {
          setState(() {
            tab.messages.add(
              _ChatMessage(
                isUser: false,
                text: 'No contact found matching "$target".',
                at: DateTime.now(),
              ),
            );
          });
          await _persistTabs();
        }
        return;
      }

      Contact chosen = match.first;
      if (match.length > 1 && mounted) {
        final picked = await showDialog<Contact>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text('Multiple contacts for "$target"'),
            children: match
                .map(
                  (c) => SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, c),
                    child: Text('${c.displayName} (${c.phones.first.number})'),
                  ),
                )
                .toList(),
          ),
        );
        if (picked == null) return;
        chosen = picked;
      }
      final phone =
          chosen.phones.first.number.replaceAll(RegExp('[^0-9+]'), '');
      final uri = Uri(scheme: 'tel', path: phone);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        await _logOfflineCall(chosen.displayName, phone);
        if (mounted) {
          setState(() {
            tab.messages.add(
              _ChatMessage(
                isUser: false,
                text:
                    'Offline calling ${chosen.displayName} ($phone) [Logged]...',
                at: DateTime.now(),
              ),
            );
          });
          await _persistTabs();
        }
      } else if (mounted) {
        setState(() {
          tab.messages.add(
            _ChatMessage(
              isUser: false,
              text: 'Cannot launch dialer for $phone.',
              at: DateTime.now(),
              isError: true,
            ),
          );
        });
        await _persistTabs();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          tab.messages.add(
            _ChatMessage(
              isUser: false,
              text: 'Offline call failed: $e',
              at: DateTime.now(),
              isError: true,
            ),
          );
        });
        await _persistTabs();
      }
    }
  }

  Widget _buildAgentStrip() {
    final orchestrator = ChittiOrchestratorService.instance;
    return ListenableBuilder(
      listenable: orchestrator,
      builder: (context, _) {
        final slots = orchestrator.slots;
        return SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: slots.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, i) {
              final s = slots[i];
              final Color dotColor;
              switch (s.status) {
                case ChittiSubAgentStatus.running:
                case ChittiSubAgentStatus.queued:
                  dotColor = Colors.blue;
                case ChittiSubAgentStatus.waitingApproval:
                  dotColor = Colors.orange;
                case ChittiSubAgentStatus.completed:
                  dotColor = Colors.green;
                case ChittiSubAgentStatus.failed:
                  dotColor = Colors.red;
                case ChittiSubAgentStatus.cancelled:
                  dotColor = Colors.grey;
                case ChittiSubAgentStatus.idle:
                  dotColor = Colors.grey.withValues(alpha: 0.5);
              }
              return ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(Icons.circle, size: 10, color: dotColor),
                label: Text(
                  'A${s.slot}: ${s.status.name}',
                  style: const TextStyle(fontSize: 11),
                ),
                onPressed: () => _showAgentDetailsDialog(s),
              );
            },
          ),
        );
      },
    );
  }

  void _showAgentDetailsDialog(ChittiSubAgentTask task) {
    final orchestrator = ChittiOrchestratorService.instance;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Agent ${task.slot} — ${task.status.name}'),
        content: Text(
          task.status == ChittiSubAgentStatus.idle
              ? 'This slot is idle and ready for background work.'
              : 'Goal: ${task.goal}\n'
                  'Type: ${task.kind.name}\n'
                  '${task.lastUpdate.isNotEmpty ? 'Update: ${task.lastUpdate}\n' : ''}'
                  '${task.error.isNotEmpty ? 'Error: ${task.error}' : ''}',
        ),
        actions: [
          if (task.status == ChittiSubAgentStatus.waitingApproval)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                unawaited(orchestrator.approveAgent(task.slot));
              },
              child: const Text('Approve'),
            ),
          if (task.isActive)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                orchestrator.stopAgent(task.slot);
              },
              child: const Text('Stop'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _executeApprovedTask(_ChittiTaskTab tab) async {
    if (tab.isLoading) return;
    final pendingLocalAction = tab.pendingLocalAction;
    if (pendingLocalAction != null) {
      setState(() => tab.isLoading = true);
      try {
        final result = await ChittiActionExecutor.execute(
          pendingLocalAction,
          context: context,
        );
        if (!mounted) return;
        setState(() {
          tab.isLoading = false;
          tab.pendingLocalAction = result.pendingConfirmAction;
          tab.status = result.pendingConfirmAction == null
              ? (result.success ? 'completed' : 'failed')
              : 'awaiting_approval';
          tab.messages.add(
            _ChatMessage(
              isUser: false,
              text: result.text.isEmpty
                  ? (result.success ? 'Done.' : 'That action did not complete.')
                  : result.text,
              at: DateTime.now(),
              isError: !result.success,
            ),
          );
        });
        await _persistTabs();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          tab.isLoading = false;
          tab.status = 'failed';
          tab.messages.add(
            _ChatMessage(
              isUser: false,
              text: 'Action failed: $e',
              at: DateTime.now(),
              isError: true,
            ),
          );
        });
      }
      return;
    }
    if (tab.bridgeTaskId != null && tab.status != 'failed') {
      return;
    }

    final lastUserPrompt = tab.messages.lastWhere(
      (m) => m.isUser,
      orElse: () => _ChatMessage(
        isUser: true,
        text: tab.title,
        at: DateTime.now(),
      ),
    );
    final lastPlan = tab.messages.lastWhere(
      (m) => !m.isUser && !m.isError,
      orElse: () => _ChatMessage(
        isUser: false,
        text: '',
        at: DateTime.now(),
      ),
    );

    setState(() {
      tab.status = 'pending';
      tab.isLoading = true;
    });
    await _persistTabs();

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? 'admin';
      final docRef = await FirebaseFirestore.instance
          .collection('antigravity_bridge_tasks')
          .add(<String, dynamic>{
        'prompt': lastUserPrompt.text,
        'plan': lastPlan.text,
        'tabTaskId': tab.taskId,
        'tabTitle': tab.title,
        if (tab.bridgeTaskId != null) 'retryOfTaskId': tab.bridgeTaskId,
        'status': 'pending',
        'source': 'chitti_multi_chat',
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      setState(() {
        tab.isLoading = false;
        tab.bridgeTaskId = docRef.id;
        tab.status = 'pending';
        tab.messages.add(
          _ChatMessage(
            isUser: false,
            text:
                'Queued to Antigravity Bridge (Task ID: ${docRef.id}). Listening for live worker status...',
            at: DateTime.now(),
          ),
        );
      });
      await _persistTabs();
      _listenBridgeTask(tab, docRef.id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        tab.isLoading = false;
        tab.status = 'failed';
        tab.messages.add(
          _ChatMessage(
            isUser: false,
            text: 'Execution queue failed: $e',
            at: DateTime.now(),
            isError: true,
          ),
        );
      });
      await _persistTabs();
    }
  }

  void _listenBridgeTask(_ChittiTaskTab tab, String docId) {
    _bridgeSubs[tab.taskId]?.cancel();
    _bridgeSubs[tab.taskId] = FirebaseFirestore.instance
        .collection('antigravity_bridge_tasks')
        .doc(docId)
        .snapshots()
        .listen((snap) {
      final data = snap.data();
      if (data == null || !mounted) return;
      final remoteStatus = (data['status'] ?? 'pending').toString();
      if (remoteStatus == tab.status) return;
      setState(() {
        tab.status = remoteStatus;
        if (remoteStatus == 'review_ready' ||
            remoteStatus == 'completed' ||
            remoteStatus == 'failed') {
          tab.messages.add(
            _ChatMessage(
              isUser: false,
              text: 'Bridge Worker Status → $remoteStatus',
              at: DateTime.now(),
              isError: remoteStatus == 'failed',
            ),
          );
        }
      });
      _persistTabs();
    });
  }

  Future<void> _logOfflineCall(String name, String phone) async {
    try {
      final box = await Hive.openBox<dynamic>('chitti_offline_call_logs');
      final logs = (box.get('logs') as List?)?.toList() ?? <dynamic>[];
      logs.insert(0, <String, dynamic>{
        'name': name,
        'phone': phone,
        'at': DateTime.now().toIso8601String(),
      });
      if (logs.length > 100) logs.removeRange(100, logs.length);
      await box.put('logs', logs);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_tabs.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final activeTab = _tabs[_activeIndex];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chitti Multi-Chat'),
        actions: [
          IconButton(
            tooltip: _voiceModeEnabled ? 'Voice Mode ON' : 'Voice Mode OFF',
            icon: Icon(
              _voiceModeEnabled
                  ? Icons.volume_up_rounded
                  : Icons.volume_off_rounded,
              color: _voiceModeEnabled ? Colors.greenAccent : null,
            ),
            onPressed: () => unawaited(_toggleVoiceMode()),
          ),
          IconButton(
            tooltip: 'Admin Dialer',
            icon: const Icon(Icons.dialpad),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const AdminDialerScreen(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'WhatsApp Multi-Send',
            icon: const Icon(Icons.chat),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const AdminWhatsappMultiSendScreen(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'New Task Chat',
            icon: const Icon(Icons.add_comment),
            onPressed: _addNewTab,
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              itemCount: _tabs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final t = _tabs[i];
                final selected = i == _activeIndex;
                return InputChip(
                  label: Text(t.title),
                  selected: selected,
                  onPressed: () => setState(() => _activeIndex = i),
                  onDeleted: _tabs.length > 1
                      ? () {
                          final removed = _tabs.removeAt(i);
                          _bridgeSubs.remove(removed.taskId)?.cancel();
                          removed.inputCtrl.dispose();
                          setState(() {
                            if (i < _activeIndex) {
                              _activeIndex--;
                            } else if (_activeIndex >= _tabs.length) {
                              _activeIndex = _tabs.length - 1;
                            }
                          });
                          _persistTabs();
                        }
                      : null,
                );
              },
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('Status: ${activeTab.status}'),
                ),
                const Spacer(),
                if (activeTab.status == 'awaiting_approval' ||
                    activeTab.status == 'failed')
                  TextButton.icon(
                    onPressed: activeTab.isLoading
                        ? null
                        : () => _executeApprovedTask(activeTab),
                    icon: const Icon(Icons.check_circle_outline, size: 16),
                    label: Text(
                      activeTab.status == 'failed'
                          ? 'Retry Execution'
                          : 'Approve & Execute',
                    ),
                  ),
                if (activeTab.status == 'review_ready')
                  TextButton.icon(
                    onPressed: () {
                      setState(() => activeTab.status = 'reviewed');
                      _persistTabs();
                    },
                    icon: const Icon(Icons.done_all, size: 16),
                    label: const Text('Mark Reviewed'),
                  ),
              ],
            ),
          ),
          _buildAgentStrip(),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: activeTab.messages.length,
              itemBuilder: (_, i) {
                final m = activeTab.messages[i];
                return Align(
                  alignment:
                      m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    constraints: const BoxConstraints(maxWidth: 300),
                    decoration: BoxDecoration(
                      color: m.isError
                          ? Colors.red.withValues(alpha: 0.16)
                          : m.isUser
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      m.text,
                      style: TextStyle(
                        color: m.isUser ? Colors.white : null,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (activeTab.isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: LinearProgressIndicator(),
            ),
          if (activeTab.lastFailedPrompt != null && !activeTab.isLoading)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: TextButton.icon(
                onPressed: () => _handleSend(
                  activeTab,
                  overridePrompt: activeTab.lastFailedPrompt,
                ),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Retry Last Prompt'),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: activeTab.inputCtrl,
                      onSubmitted: (_) => _handleSend(activeTab),
                      decoration: InputDecoration(
                        hintText:
                            'Ask Chitti AI, or "call Ravi" / "whatsapp Hi"...',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: _isListening ? 'Stop Listening' : 'Voice Input',
                    onPressed: activeTab.isLoading
                        ? null
                        : () => unawaited(_toggleTabMic(activeTab)),
                    icon: Icon(
                      _isListening ? Icons.stop_rounded : Icons.mic_rounded,
                      color: _isListening ? Colors.redAccent : null,
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    onPressed: activeTab.isLoading
                        ? null
                        : () => _handleSend(activeTab),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
