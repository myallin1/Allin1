// admin_laptop_screen_view_screen.dart — Allin1 Laptop Live Screen View
//
// WebRTC VIEWER side. Reads the SDP offer Nizam's laptop published via
// backend-admin/screen_share/host.html (opened manually on the laptop -
// this app never starts screen capture, only requests to VIEW it), answers
// it, exchanges ICE candidates, and renders the resulting peer-to-peer
// video track. Video never touches Firestore or any server - only the
// connection setup (SDP/ICE) does, via `laptop_screen_share/{SESSION_ID}`
// (see firestore.rules for the admin-only gate on that collection).
//
// This mirrors backend-admin/screen_share/viewer_test.html's EXACT
// Firestore contract (field names, subcollection names, session id) - keep
// both in sync if either changes.
import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:google_fonts/google_fonts.dart';

const Color _green = Color(0xFF4ADE80);
const Color _amber = Color(0xFFFFB020);

const String _sessionId = 'nizam_laptop';

class AdminLaptopScreenViewScreen extends StatefulWidget {
  const AdminLaptopScreenViewScreen({super.key});

  @override
  State<AdminLaptopScreenViewScreen> createState() =>
      _AdminLaptopScreenViewScreenState();
}

class _AdminLaptopScreenViewScreenState
    extends State<AdminLaptopScreenViewScreen> {
  Color get _surface => Theme.of(context).colorScheme.surface;
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _muted => Theme.of(context).textTheme.bodyMedium?.color ??
      Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);
  Color get _border => Theme.of(context).dividerColor;
  Color get _accent => Theme.of(context).colorScheme.secondary;

  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _textController = TextEditingController();
  RTCPeerConnection? _pc;
  RTCDataChannel? _controlChannel;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _offerIceSub;
  String _status = 'Not connected.';
  bool _connecting = false;
  bool _connected = false;
  bool _hostAllowsControl = false;
  bool _pinAuthorized = false;
  bool _lockScrollForMouse = false;
  String? _authError;

  DocumentReference<Map<String, dynamic>> get _sessionRef => FirebaseFirestore
      .instance
      .collection('laptop_screen_share')
      .doc(_sessionId);

  @override
  void initState() {
    super.initState();
    _remoteRenderer.initialize();
  }

  @override
  void dispose() {
    _pinController.dispose();
    _textController.dispose();
    unawaited(_teardown());
    _remoteRenderer.dispose();
    super.dispose();
  }

  Future<void> _teardown() async {
    await _offerIceSub?.cancel();
    _offerIceSub = null;
    await _controlChannel?.close();
    _controlChannel = null;
    await _pc?.close();
    _pc = null;
  }

  void _sendControl(Map<String, dynamic> payload) {
    final dc = _controlChannel;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) {
      return;
    }
    unawaited(dc.send(RTCDataChannelMessage(jsonEncode(payload))));
  }

  void _attachControlChannel(RTCDataChannel dc) {
    _controlChannel = dc;
    dc.onMessage = (msg) {
      if (msg.isBinary) return;
      try {
        final data = jsonDecode(msg.text) as Map<String, dynamic>;
        if (data['type'] == 'status' && mounted) {
          setState(() {
            _hostAllowsControl = data['controlEnabled'] == true;
            _pinAuthorized = data['pinAuthorized'] == true;
            if (_pinAuthorized) {
              _authError = null;
            } else if (data['pinRotated'] == true) {
              _authError = 'Too many wrong attempts — host rotated PIN. Enter the new PIN.';
            } else if (data['authRejected'] == true) {
              _authError = 'Wrong PIN. Check the Windows Host screen and try again.';
            }
          });
        }
      } catch (_) {}
    };
    dc.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelClosed && mounted) {
        setState(() {
          _hostAllowsControl = false;
          _pinAuthorized = false;
        });
      }
    };
  }

  bool get _controlReady => _hostAllowsControl && _pinAuthorized;

  void _handlePointerClick(
    Offset localPos,
    Size boxSize,
    String button,
  ) {
    if (!_controlReady || boxSize.width <= 0 || boxSize.height <= 0) return;
    final nx = (localPos.dx / boxSize.width).clamp(0.0, 1.0);
    final ny = (localPos.dy / boxSize.height).clamp(0.0, 1.0);
    _sendControl({'type': 'click', 'x': nx, 'y': ny, 'button': button});
  }

  void _handlePointerMove(Offset localPos, Size boxSize) {
    if (!_controlReady || boxSize.width <= 0 || boxSize.height <= 0) return;
    final nx = (localPos.dx / boxSize.width).clamp(0.0, 1.0);
    final ny = (localPos.dy / boxSize.height).clamp(0.0, 1.0);
    _sendControl({'type': 'move', 'x': nx, 'y': ny});
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _status = 'Checking if the laptop is sharing...';
    });

    try {
      final snap = await _sessionRef.get();
      final data = snap.data();
      final offer = data?['offer'] as Map<String, dynamic>?;
      if (offer == null) {
        setState(() {
          _connecting = false;
          _status = 'Laptop is not sharing right now.\n'
              'Open Windows Admin App → Laptop Control → Host this Windows desktop first.';
        });
        return;
      }

      await _teardown();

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

      pc.onDataChannel = (dc) {
        if (dc.label == 'control') {
          _attachControlChannel(dc);
        }
      };

      pc.onTrack = (event) {
        if (event.streams.isNotEmpty) {
          _remoteRenderer.srcObject = event.streams.first;
          if (mounted) setState(() => _connected = true);
        }
      };

      pc.onConnectionState = (state) {
        if (!mounted) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          setState(() {
            _connected = true;
            _status = 'Connected live to Windows Admin desktop.';
          });
        } else if (state ==
                RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
          setState(() {
            _connected = false;
            _hostAllowsControl = false;
            _pinAuthorized = false;
            _lockScrollForMouse = false;
            _status = 'Connection lost. Tap Connect once the host is sharing.';
          });
        }
      };

      final answerCandidates = _sessionRef.collection('answerCandidates');
      final offerCandidates = _sessionRef.collection('offerCandidates');

      pc.onIceCandidate = (candidate) {
        unawaited(
          answerCandidates.add(Map<String, dynamic>.from(candidate.toMap() as Map)),
        );
      };

      await pc.setRemoteDescription(
        RTCSessionDescription(offer['sdp'] as String, offer['type'] as String),
      );
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);

      await _sessionRef.update({
        'answer': {'type': answer.type, 'sdp': answer.sdp},
      });

      _offerIceSub = offerCandidates.snapshots().listen((snapshot) {
        for (final change in snapshot.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final c = change.doc.data();
            if (c == null) continue;
            unawaited(
              pc.addCandidate(
                RTCIceCandidate(
                  c['candidate'] as String?,
                  c['sdpMid'] as String?,
                  c['sdpMLineIndex'] as int?,
                ),
              ),
            );
          }
        }
      });

      setState(() {
        _connecting = false;
        _status = 'Answer sent - waiting for the video track...';
      });
    } catch (e) {
      setState(() {
        _connecting = false;
        _status = 'Connection failed: $e';
      });
    }
  }

  Future<void> _disconnect() async {
    await _teardown();
    setState(() {
      _connected = false;
      _hostAllowsControl = false;
      _pinAuthorized = false;
      _status = 'Disconnected.';
    });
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
          'Laptop Remote Control',
          style: GoogleFonts.outfit(color: _text, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_connected)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (_controlReady ? _green : _amber).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _controlReady ? _green : _amber,
                    ),
                  ),
                  child: Text(
                    _controlReady ? 'Control ON' : 'View Only',
                    style: GoogleFonts.outfit(
                      color: _controlReady ? _green : _amber,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        physics: _lockScrollForMouse
            ? const NeverScrollableScrollPhysics()
            : null,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final boxSize = Size(constraints.maxWidth, constraints.maxHeight);
                  return Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _connected
                        ? GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (d) => _handlePointerClick(
                              d.localPosition,
                              boxSize,
                              'left',
                            ),
                            onDoubleTapDown: (d) => _handlePointerClick(
                              d.localPosition,
                              boxSize,
                              'double',
                            ),
                            onLongPressStart: (d) => _handlePointerClick(
                              d.localPosition,
                              boxSize,
                              'right',
                            ),
                            onPanUpdate: (d) => _handlePointerMove(
                              d.localPosition,
                              boxSize,
                            ),
                            child: RTCVideoView(_remoteRenderer),
                          )
                        : Center(
                            child: Icon(
                              Icons.laptop_mac_outlined,
                              color: _muted.withValues(alpha: 0.4),
                              size: 48,
                            ),
                          ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _border),
              ),
              child: Text(
                _status,
                style: GoogleFonts.outfit(color: _muted, fontSize: 12),
              ),
            ),
            const SizedBox(height: 12),
            if (!_connected)
              ElevatedButton.icon(
                onPressed: _connecting ? null : _connect,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: theme.colorScheme.onSecondary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: _connecting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.wifi_tethering),
                label: Text(_connecting ? 'Connecting...' : 'Connect'),
              )
            else ...[
              if (!_pinAuthorized) ...[
                if (_authError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _authError!,
                      style: GoogleFonts.outfit(
                        color: const Color(0xFFF87171),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _pinController,
                        keyboardType: TextInputType.number,
                        maxLength: 4,
                        style: GoogleFonts.outfit(color: _text),
                        decoration: InputDecoration(
                          counterText: '',
                          labelText: '4-digit Host PIN',
                          labelStyle: GoogleFonts.outfit(color: _muted, fontSize: 12),
                          filled: true,
                          fillColor: _surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: () {
                        final pin = _pinController.text.trim();
                        if (pin.length != 4) return;
                        _sendControl({'type': 'auth', 'pin': pin});
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                      icon: const Icon(Icons.lock_open_rounded, size: 18),
                      label: const Text('Unlock'),
                    ),
                  ],
                ),
              ],
              if (_controlReady) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _textController,
                        style: GoogleFonts.outfit(color: _text, fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Type text to send to laptop...',
                          hintStyle: GoogleFonts.outfit(color: _muted, fontSize: 12),
                          filled: true,
                          fillColor: _surface,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () {
                        final txt = _textController.text;
                        if (txt.isEmpty) return;
                        _sendControl({'type': 'text', 'text': txt});
                        _textController.clear();
                      },
                      icon: const Icon(Icons.send_rounded, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in const <String, String>{
                      'Enter': 'enter',
                      'Backspace': 'backspace',
                      'Esc': 'escape',
                      'Tab': 'tab',
                      '↑': 'up',
                      '↓': 'down',
                      '←': 'left',
                      '→': 'right',
                      'Ctrl+C': 'ctrl_c',
                      'Ctrl+V': 'ctrl_v',
                      'Alt+Tab': 'alt_tab',
                    }.entries)
                      ActionChip(
                        label: Text(
                          entry.key,
                          style: GoogleFonts.outfit(color: _text, fontSize: 11.5),
                        ),
                        onPressed: () =>
                            _sendControl({'type': 'key', 'code': entry.value}),
                      ),
                    FilterChip(
                      label: Text(
                        _lockScrollForMouse ? 'Drag: Mouse' : 'Drag: Page',
                        style: GoogleFonts.outfit(color: _text, fontSize: 11.5),
                      ),
                      selected: _lockScrollForMouse,
                      onSelected: (v) => setState(() => _lockScrollForMouse = v),
                    ),
                    ActionChip(
                      label: Text('Scroll ↑', style: GoogleFonts.outfit(color: _text, fontSize: 11.5)),
                      onPressed: () => _sendControl({'type': 'scroll', 'dy': 240}),
                    ),
                    ActionChip(
                      label: Text('Scroll ↓', style: GoogleFonts.outfit(color: _text, fontSize: 11.5)),
                      onPressed: () => _sendControl({'type': 'scroll', 'dy': -240}),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _disconnect,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _amber,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.close),
                label: const Text('Disconnect'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
