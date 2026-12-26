// admin_laptop_host_screen.dart — Windows Admin Remote Control Host
//
// Publishes the laptop's screen over WebRTC via `laptop_screen_share/nizam_laptop`
// and opens a `control` DataChannel to execute mouse/keyboard events from the
// Admin Android app using the native Win32 MethodChannel
// (`com.allin1.admin/remote_input` in windows/runner/flutter_window.cpp).
//
// Security:
// - Screen sharing starts ONLY when the admin taps "Start Sharing".
// - Remote input defaults to OFF and requires the explicit toggle + 4-digit PIN
//   verification before any mouse/keyboard event is executed.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/chitti/chitti_screen_loop.dart';
import '../../services/chitti/windows_uia_bridge.dart';

const String _sessionId = 'nizam_laptop';
const Color _green = Color(0xFF4ADE80);
const Color _amber = Color(0xFFFFB020);
const Color _red = Color(0xFFF87171);

class AdminLaptopHostScreen extends StatefulWidget {
  const AdminLaptopHostScreen({super.key});

  @override
  State<AdminLaptopHostScreen> createState() => _AdminLaptopHostScreenState();
}

class _AdminLaptopHostScreenState extends State<AdminLaptopHostScreen> {
  static const MethodChannel _inputChannel =
      MethodChannel('com.allin1.admin/remote_input');

  Color get _surface => Theme.of(context).colorScheme.surface;
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _muted =>
      Theme.of(context).textTheme.bodyMedium?.color ??
      Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);
  Color get _border => Theme.of(context).dividerColor;
  Color get _accent => Theme.of(context).colorScheme.secondary;

  DocumentReference<Map<String, dynamic>> get _sessionRef => FirebaseFirestore
      .instance
      .collection('laptop_screen_share')
      .doc(_sessionId);

  RTCPeerConnection? _pc;
  RTCDataChannel? _controlChannel;
  MediaStream? _localStream;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sessionSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _answerIceSub;

  bool _starting = false;
  bool _sharing = false;
  bool _remoteDescSet = false;
  bool _allowControl = false;
  bool _pinAuthorized = false;
  int _failedPinAttempts = 0;
  String _sessionPin = '';
  String _status = 'Ready to share this Windows desktop to Admin Mobile.';
  String _lastEvent = '—';
  bool _uiaBusy = false;
  String _uiaOutput = '';
  bool? _uiaProofPassed;
  Completer<bool>? _pendingPhoneConfirmation;

  bool get _isWindowsDesktop =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    _sessionPin = _generatePin();
  }

  @override
  void dispose() {
    unawaited(_stopSharing(updateUi: false));
    super.dispose();
  }

  String _generatePin() {
    final rng = Random.secure();
    return (1000 + rng.nextInt(9000)).toString();
  }

  Future<void> _readWindowsScreen() async {
    if (_uiaBusy) return;
    setState(() {
      _uiaBusy = true;
      _uiaOutput = 'Reading active Windows UIA tree...';
    });
    final snap = await WindowsUiaBridge.instance.readWindow();
    if (!mounted) return;
    setState(() {
      _uiaBusy = false;
      if (!snap.found) {
        _uiaOutput = snap.error.isNotEmpty
            ? 'Read failed: ${snap.error}'
            : 'No readable window found.';
      } else {
        final notes = <String>[
          'Window: ${snap.title} (${snap.processName}, pid=${snap.pid}, elevated=${snap.elevated})',
          'Elements: ${snap.elements.length} | sparseTree=${snap.isTreeSparse}',
          '---',
          snap.plainTextSummary().trim(),
        ];
        _uiaOutput = notes.join('\n');
      }
    });
  }

  Future<void> _runPhaseZeroCalculatorProof() async {
    if (_uiaBusy) return;
    setState(() {
      _uiaBusy = true;
      _uiaProofPassed = null;
      _uiaOutput = 'Running Phase-0 Calculator UIA proof (2 + 2 = 4)...';
    });
    final res = await WindowsUiaBridge.instance.runCalculatorTwoPlusTwoProof();
    if (!mounted) return;
    setState(() {
      _uiaBusy = false;
      _uiaProofPassed = res.passed;
      final lines = <String>[
        'Phase-0 Proof: ${res.passed ? "PASSED" : "FAILED"} (${res.elapsedMs}ms)',
        if (res.resultDisplay.isNotEmpty) 'Result UIA Element: ${res.resultDisplay}',
        if (res.error.isNotEmpty) 'Error: ${res.error}',
        '--- Steps ---',
        ...res.steps,
      ];
      _uiaOutput = lines.join('\n');
    });
  }

  Future<void> _clearSubcollection(String name) async {
    final snap = await _sessionRef.collection(name).get();
    if (snap.docs.isEmpty) return;
    final batch = FirebaseFirestore.instance.batch();
    for (final doc in snap.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  Future<void> _startSharing() async {
    if (!_isWindowsDesktop) {
      setState(() {
        _status = 'Host mode is only supported on the Windows Admin desktop app.';
      });
      return;
    }

    setState(() {
      _starting = true;
      _remoteDescSet = false;
      _pinAuthorized = false;
      _sessionPin = _generatePin();
      _status = 'Requesting Windows desktop capture...';
    });

    try {
      final stream = await navigator.mediaDevices.getDisplayMedia({
        'video': {
          'frameRate': {'ideal': 15, 'max': 24},
        },
        'audio': false,
      });
      _localStream = stream;

      for (final track in stream.getVideoTracks()) {
        track.onEnded = () {
          if (mounted) unawaited(_stopSharing());
        };
      }

      await _clearSubcollection('offerCandidates');
      await _clearSubcollection('answerCandidates');

      final pc = await createPeerConnection({
        'iceServers': [
          {
            'urls': [
              'stun:stun.l.google.com:19302',
              'stun:stun1.l.google.com:19302',
            ],
          },
        ],
      });
      _pc = pc;

      for (final track in stream.getTracks()) {
        await pc.addTrack(track, stream);
      }

      final dcInit = RTCDataChannelInit()..ordered = true;
      final dc = await pc.createDataChannel('control', dcInit);
      _controlChannel = dc;
      _attachDataChannel(dc);

      final offerCandidates = _sessionRef.collection('offerCandidates');
      pc.onIceCandidate = (candidate) {
        unawaited(
          offerCandidates.add(Map<String, dynamic>.from(candidate.toMap() as Map)),
        );
      };

      pc.onConnectionState = (state) {
        if (!mounted) return;
        setState(() {
          if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
            _status = 'Connected — Admin Mobile is viewing this desktop.';
          } else if (state ==
              RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
            _pinAuthorized = false;
            _remoteDescSet = false;
            _failedPinAttempts = 0;
            _sessionPin = _generatePin();
            _status = 'Viewer disconnected — PIN rotated, ready for reconnect.';
          } else if (state ==
              RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
            _pinAuthorized = false;
            _remoteDescSet = false;
            _failedPinAttempts = 0;
            _sessionPin = _generatePin();
            _status = 'Connection failed — PIN rotated. Restart sharing to retry.';
          }
        });
      };

      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);

      await _sessionRef.set({
        'offer': {'type': offer.type, 'sdp': offer.sdp},
        'answer': FieldValue.delete(),
        'controlEnabled': _allowControl,
        'updatedAt': FieldValue.serverTimestamp(),
        'hostPlatform': 'windows',
      }, SetOptions(merge: true),);

      _sessionSub = _sessionRef.snapshots().listen((snap) async {
        final data = snap.data();
        final answer = data?['answer'] as Map<String, dynamic>?;
        if (answer != null && !_remoteDescSet && _pc != null) {
          _remoteDescSet = true;
          try {
            await _pc!.setRemoteDescription(
              RTCSessionDescription(
                answer['sdp'] as String,
                answer['type'] as String,
              ),
            );
            if (mounted) {
              setState(() => _status = 'Answer received — connecting stream...');
            }
          } catch (e) {
            if (mounted) {
              setState(() => _status = 'Failed to apply answer: $e');
            }
          }
        }
      });

      _answerIceSub =
          _sessionRef.collection('answerCandidates').snapshots().listen((snap) {
        for (final change in snap.docChanges) {
          if (change.type != DocumentChangeType.added) continue;
          final c = change.doc.data();
          if (c == null || _pc == null) continue;
          unawaited(
            _pc!.addCandidate(
              RTCIceCandidate(
                c['candidate'] as String?,
                c['sdpMid'] as String?,
                c['sdpMLineIndex'] as int?,
              ),
            ),
          );
        }
      });

      if (mounted) {
        setState(() {
          _starting = false;
          _sharing = true;
          _status = 'Sharing live — open Admin Mobile → Laptop Control → View.';
        });
      }
    } catch (e) {
      await _stopSharing(updateUi: false);
      if (mounted) {
        setState(() {
          _starting = false;
          _sharing = false;
          _status = 'Could not start sharing: $e';
        });
      }
    }
  }

  void _attachDataChannel(RTCDataChannel dc) {
    dc.onDataChannelState = (state) {
      if (!mounted) return;
      if (state == RTCDataChannelState.RTCDataChannelOpen) {
        unawaited(
          dc.send(
            RTCDataChannelMessage(
              jsonEncode({
                'type': 'status',
                'controlEnabled': _allowControl,
                'pinAuthorized': _pinAuthorized,
              }),
            ),
          ),
        );
      }
    };

    dc.onMessage = (msg) {
      if (msg.isBinary) return;
      unawaited(_handleRemoteCommand(msg.text));
    };
  }

  Future<void> _sendStatusToViewer({
    bool authRejected = false,
    bool pinRotated = false,
    String? needsConfirmation,
    String? screenSummary,
    String? actionReport,
    bool? actionChanged,
  }) async {
    final dc = _controlChannel;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) return;
    await dc.send(
      RTCDataChannelMessage(
        jsonEncode({
          'type': 'status',
          'controlEnabled': _allowControl,
          'pinAuthorized': _pinAuthorized,
          if (authRejected) 'authRejected': true,
          if (pinRotated) 'pinRotated': true,
          if (needsConfirmation != null) 'needsConfirmation': needsConfirmation,
          if (screenSummary != null) 'screenSummary': screenSummary,
          if (actionReport != null) 'actionReport': actionReport,
          if (actionChanged != null) 'actionChanged': actionChanged,
        }),
      ),
    );
  }

  Future<bool> _waitForPhoneApproval(String reason) async {
    final prev = _pendingPhoneConfirmation;
    if (prev != null && !prev.isCompleted) {
      prev.complete(false);
    }
    final completer = Completer<bool>();
    _pendingPhoneConfirmation = completer;
    await _sendStatusToViewer(needsConfirmation: reason);
    final approved = await completer.future
        .timeout(const Duration(seconds: 30), onTimeout: () => false);
    if (identical(_pendingPhoneConfirmation, completer)) {
      _pendingPhoneConfirmation = null;
    }
    return approved;
  }

  Future<void> _handleRemoteCommand(String raw) async {
    Map<String, dynamic> cmd;
    try {
      cmd = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final type = cmd['type'] as String? ?? '';
    if (type == 'auth') {
      final pin = (cmd['pin'] as String? ?? '').trim();
      final ok = pin.isNotEmpty && pin == _sessionPin;
      var rotated = false;
      if (ok) {
        _failedPinAttempts = 0;
      } else {
        _failedPinAttempts++;
        if (_failedPinAttempts >= 5) {
          _failedPinAttempts = 0;
          _sessionPin = _generatePin();
          rotated = true;
        }
      }
      if (mounted) {
        setState(() {
          _pinAuthorized = ok;
          _lastEvent = ok
              ? 'PIN verified'
              : (rotated
                  ? '5 wrong PINs — PIN auto-rotated'
                  : 'Invalid PIN attempt ($_failedPinAttempts/5)');
        });
      }
      await _sendStatusToViewer(authRejected: !ok, pinRotated: rotated);
      return;
    }

    if (!_allowControl || !_pinAuthorized) {
      if (mounted) {
        setState(() {
          _lastEvent = 'Blocked "$type" (enable control & verify PIN)';
        });
      }
      return;
    }

    try {
      switch (type) {
        case 'confirm_response':
          final pending = _pendingPhoneConfirmation;
          if (pending != null && !pending.isCompleted) {
            pending.complete(cmd['approved'] == true);
          }
          break;
        case 'read_screen':
          final windowFilter = (cmd['window'] as String? ?? '').trim();
          final snap = await WindowsUiaBridge.instance
              .readWindow(titleContains: windowFilter);
          final summary = snap.found
              ? snap.plainTextSummary().trim()
              : (snap.error.isNotEmpty ? snap.error : 'Window not found.');
          await _sendStatusToViewer(
            screenSummary: summary,
            actionReport: snap.found
                ? 'UIA read "${snap.title}" (${snap.elements.length} controls)'
                : summary,
          );
          break;
        case 'smart_click':
          final smartRes =
              await WindowsUiaBridge.instance.smartClickWithFeedback(
            label: (cmd['label'] as String? ?? '').trim(),
            automationId: (cmd['automationId'] as String? ?? '').trim(),
            titleContains: (cmd['window'] as String? ?? '').trim(),
            mappedToolName: cmd['tool'] as String?,
            onConfirmationRequired: _waitForPhoneApproval,
          );
          await _sendStatusToViewer(
            screenSummary: smartRes.afterSummary,
            actionReport: smartRes.actionResult.message,
            actionChanged: smartRes.screenChanged,
          );
          break;
        case 'launch_app':
          final appKey = (cmd['app'] as String? ?? '').trim().toLowerCase();
          final launched =
              await WindowsUiaBridge.instance.launchAllowlistedApp(appKey);
          WindowsUiaWindowSnapshot? launchedSnap;
          final expectedTitle = switch (appKey) {
            'calculator' => 'Calculator',
            'notepad' => 'Notepad',
            'chrome' => 'Chrome',
            'edge' => 'Edge',
            'explorer' => 'File Explorer',
            'settings' => 'Settings',
            _ => '',
          };
          for (var i = 0; launched && i < 12; i++) {
            final snap = await WindowsUiaBridge.instance
                .readWindow(titleContains: expectedTitle);
            if (snap.found && snap.elements.isNotEmpty) {
              launchedSnap = snap;
              if (!snap.elevated) {
                await WindowsUiaBridge.instance.focusWindow(snap.hwnd);
              }
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 220));
          }
          await _sendStatusToViewer(
            screenSummary: launchedSnap?.plainTextSummary().trim() ?? '',
            actionReport: launched
                ? 'Launched $appKey (${launchedSnap?.elements.length ?? 0} controls)'
                : 'Could not launch allowlisted app "$appKey".',
            actionChanged: launchedSnap?.found ?? false,
          );
          break;
        case 'uia_goal':
          final goal = (cmd['goal'] as String? ?? '').trim();
          if (goal.isEmpty) break;
          final beforeSnap = await WindowsUiaBridge.instance.readWindow();
          var loopRes = await ChittiScreenLoop.run(goal);
          if (loopRes.ending == ChittiLoopEnding.awaitingConfirmation &&
              loopRes.pendingStep != null) {
            final approved = await _waitForPhoneApproval(loopRes.pendingReason);
            if (approved) {
              final step = loopRes.pendingStep!;
              var stepOk = false;
              final nextTranscript = <String>[...loopRes.transcript];
              if (step.action == 'click') {
                final clickRes = await WindowsUiaBridge.instance.clickByLabel(
                  label: step.target,
                  exact: false,
                  onConfirmationRequired: (_) async => true,
                );
                stepOk = clickRes.success;
                nextTranscript.add(clickRes.message);
              } else {
                stepOk = await ChittiScreenLoop.performApproved(
                  step,
                  approvedScreen: loopRes.pendingScreen,
                );
                if (stepOk) {
                  nextTranscript.add('Approved ${step.action} ${step.target}');
                }
              }
              if (stepOk) {
                loopRes = await ChittiScreenLoop.run(
                  goal,
                  previousSteps: nextTranscript,
                );
              } else {
                loopRes = ChittiLoopResult(
                  ending: ChittiLoopEnding.actionFailed,
                  stepsTaken: loopRes.stepsTaken + 1,
                  transcript: nextTranscript,
                );
              }
            }
          }
          final afterSnap = await WindowsUiaBridge.instance.readWindow();
          final afterSummary =
              afterSnap.found ? afterSnap.plainTextSummary().trim() : '';
          await _sendStatusToViewer(
            screenSummary: afterSummary,
            actionReport: loopRes.summaryFor(),
            actionChanged: afterSnap.found &&
                afterSummary != beforeSnap.plainTextSummary().trim(),
          );
          break;
        case 'move':
          await _inputChannel.invokeMethod('move', {
            'x': (cmd['x'] as num?)?.toDouble() ?? 0.0,
            'y': (cmd['y'] as num?)?.toDouble() ?? 0.0,
          });
          break;
        case 'click':
          await _inputChannel.invokeMethod('click', {
            'x': (cmd['x'] as num?)?.toDouble() ?? 0.0,
            'y': (cmd['y'] as num?)?.toDouble() ?? 0.0,
            'button': cmd['button'] as String? ?? 'left',
          });
          break;
        case 'scroll':
        case 'text':
        case 'key':
          String beforeSummary = '';
          if (cmd['verifyUia'] == true) {
            final beforeSnap = await WindowsUiaBridge.instance.readWindow();
            if (beforeSnap.found) {
              beforeSummary = beforeSnap.plainTextSummary().trim();
            }
          }
          if (type == 'scroll') {
            await _inputChannel.invokeMethod('scroll', {
              'dy': (cmd['dy'] as num?)?.toDouble() ?? 0.0,
            });
          } else if (type == 'text') {
            await _inputChannel.invokeMethod('typeText', {
              'text': cmd['text'] as String? ?? '',
            });
          } else {
            await _inputChannel.invokeMethod('key', {
              'code': cmd['code'] as String? ?? '',
            });
          }
          if (cmd['verifyUia'] == true) {
            await Future<void>.delayed(const Duration(milliseconds: 120));
            final afterSnap = await WindowsUiaBridge.instance.readWindow();
            if (afterSnap.found) {
              final afterSummary = afterSnap.plainTextSummary().trim();
              await _sendStatusToViewer(
                screenSummary: afterSummary,
                actionChanged:
                    beforeSummary.isNotEmpty && afterSummary != beforeSummary,
              );
            }
          }
          break;
      }
      if (mounted) {
        setState(() => _lastEvent = type);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _lastEvent = 'Error ($type): $e');
      }
    }
  }

  Future<void> _stopSharing({bool updateUi = true}) async {
    // Revoke input and fail-close any waiting remote confirmation before teardown.
    _pinAuthorized = false;
    final pendingConfirm = _pendingPhoneConfirmation;
    _pendingPhoneConfirmation = null;
    if (pendingConfirm != null && !pendingConfirm.isCompleted) {
      pendingConfirm.complete(false);
    }
    _sessionPin = _generatePin();
    await _sessionSub?.cancel();
    _sessionSub = null;
    await _answerIceSub?.cancel();
    _answerIceSub = null;

    await _controlChannel?.close();
    _controlChannel = null;
    await _pc?.close();
    _pc = null;

    final stream = _localStream;
    _localStream = null;
    if (stream != null) {
      for (final track in stream.getTracks()) {
        await track.stop();
      }
      await stream.dispose();
    }

    try {
      await _sessionRef.set({
        'offer': FieldValue.delete(),
        'answer': FieldValue.delete(),
        'controlEnabled': false,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true),);
      await _clearSubcollection('offerCandidates');
      await _clearSubcollection('answerCandidates');
    } catch (_) {}

    if (updateUi && mounted) {
      setState(() {
        _sharing = false;
        _starting = false;
        _remoteDescSet = false;
        _pinAuthorized = false;
        _status = 'Sharing stopped.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        iconTheme: IconThemeData(color: _text),
        title: Text(
          'Windows Remote Host',
          style: GoogleFonts.outfit(color: _text, fontWeight: FontWeight.w700),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: _sharing ? _green : _muted,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _sharing ? 'Hosting Live' : 'Not Sharing',
                        style: GoogleFonts.outfit(
                          color: _sharing ? _green : _text,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _status,
                    style: GoogleFonts.outfit(color: _muted, fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        'Session PIN: ',
                        style: GoogleFonts.outfit(color: _muted, fontSize: 13),
                      ),
                      SelectableText(
                        _sessionPin,
                        style: GoogleFonts.outfit(
                          color: _accent,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Regenerate PIN',
                        onPressed: () {
                          setState(() {
                            _sessionPin = _generatePin();
                            _pinAuthorized = false;
                          });
                          unawaited(_sendStatusToViewer());
                        },
                        icon: Icon(Icons.refresh, color: _muted),
                      ),
                    ],
                  ),
                  Text(
                    'Last remote event: $_lastEvent',
                    style: GoogleFonts.outfit(color: _muted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _border),
              ),
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Allow Remote Mouse & Keyboard',
                  style: GoogleFonts.outfit(
                    color: _text,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  _allowControl
                      ? (_pinAuthorized
                          ? 'Mobile viewer PIN verified — control ACTIVE'
                          : 'Waiting for mobile viewer to enter PIN')
                      : 'View-only mode (safe default)',
                  style: GoogleFonts.outfit(
                    color: _allowControl ? _amber : _muted,
                    fontSize: 11.5,
                  ),
                ),
                value: _allowControl,
                onChanged: (v) async {
                  setState(() => _allowControl = v);
                  await _sessionRef.set(
                    {'controlEnabled': v},
                    SetOptions(merge: true),
                  );
                  await _sendStatusToViewer();
                },
              ),
            ),
            const SizedBox(height: 16),
            if (!_sharing)
              ElevatedButton.icon(
                onPressed: _starting ? null : _startSharing,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _starting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.cast_rounded),
                label: Text(_starting ? 'Starting...' : 'Start Sharing Desktop'),
              )
            else
              ElevatedButton.icon(
                onPressed: _stopSharing,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _red,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Stop Sharing'),
              ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.visibility_rounded, color: _accent, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Windows UIA Eyes (Phase-0 Proof)',
                          style: GoogleFonts.outfit(
                            color: _text,
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                          ),
                        ),
                      ),
                      if (_uiaProofPassed != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: (_uiaProofPassed! ? _green : _red)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _uiaProofPassed! ? 'PASSED' : 'FAILED',
                            style: GoogleFonts.outfit(
                              color: _uiaProofPassed! ? _green : _red,
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Reads native Windows controls via UI Automation and tests label-based Calculator 2 + 2 = 4 (dual safety gated, no hardcoded coordinates).',
                    style: GoogleFonts.outfit(color: _muted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed:
                            (!_isWindowsDesktop || _uiaBusy)
                                ? null
                                : _readWindowsScreen,
                        icon: const Icon(Icons.document_scanner_outlined, size: 17),
                        label: const Text('Read Screen'),
                      ),
                      ElevatedButton.icon(
                        onPressed:
                            (!_isWindowsDesktop || _uiaBusy)
                                ? null
                                : _runPhaseZeroCalculatorProof,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accent,
                          foregroundColor: Colors.white,
                        ),
                        icon: _uiaBusy
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.calculate_outlined, size: 17),
                        label: const Text('Run Phase-0 Proof'),
                      ),
                    ],
                  ),
                  if (_uiaOutput.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.scaffoldBackgroundColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: SelectableText(
                        _uiaOutput,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
