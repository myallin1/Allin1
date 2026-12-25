import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

/// Gemini Live Interactions WebRTC transport.
/// User voice remains the action goal. Gemini events are observations or
/// tool proposals and must be approved by Chitti's existing executor gates.
class ChittiLiveWebRtc {
  ChittiLiveWebRtc({required this.onEvent, required this.onFailure});

  final void Function(Map<String, dynamic> event) onEvent;
  final VoidCallback onFailure;
  RTCPeerConnection? _pc;
  RTCDataChannel? _events;
  bool _closed = false;

  Future<void> connect(MediaStream media, {bool duplex = false}) async {
    final token = await FirebaseFunctions.instance
        .httpsCallable('createGeminiLiveInteraction')
        .call<Map<String, dynamic>>({
      'model': duplex ? 'gemini-live-duplex-1' : 'gemini-live-1',
    }).timeout(const Duration(seconds: 20));
    final data = token.data;
    final interactionId = data['interactionId'] as String?;
    final authToken = data['authToken'] as String?;
    if (interactionId == null || authToken == null) {
      debugPrint(
        '[ChittiWebRTC] connect failed: missing interactionId/authToken',
      );
      throw StateError('Gemini session token missing');
    }

    final pc = _pc = await createPeerConnection({});
    for (final track in media.getTracks()) {
      await pc.addTrack(track, media);
    }
    final dc = _events = await pc.createDataChannel(
      'events',
      RTCDataChannelInit()..ordered = true,
    );
    dc.onMessage = (message) {
      if (_closed || message.isBinary) return;
      try {
        final event = jsonDecode(message.text);
        if (event is Map) {
          final map = Map<String, dynamic>.from(event);
          if (map['event_type'] == 'function_call') {
            final call = map['function_call'];
            final toolName = call is Map ? call['name']?.toString() : null;
            debugPrint(
              '[ChittiWebRTC] event=function_call tool=${toolName ?? 'malformed'}',
            );
          }
          onEvent(map);
        }
      } catch (e) {
        debugPrint(
          '[ChittiWebRTC] dataChannel decode failed: ${e.runtimeType}',
        );
        onFailure();
      }
    };
    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        debugPrint(
          '[ChittiWebRTC] connection_state=${state.name} -> triggering failure/reconnect',
        );
        onFailure();
      }
    };

    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final local = await pc.getLocalDescription();
    final response = await http.post(
      Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/interactions/'
        '$interactionId:webrtc?auth_token=${Uri.encodeQueryComponent(authToken)}',
      ),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'offer_sdp': local?.sdp}),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint(
        '[ChittiWebRTC] negotiation failed status=${response.statusCode}',
      );
      throw StateError('Gemini WebRTC negotiation failed');
    }
    final answer = jsonDecode(response.body) as Map<String, dynamic>;
    final sdp = answer['answer_sdp'] as String?;
    if (sdp == null) {
      debugPrint('[ChittiWebRTC] negotiation failed: missing answer_sdp');
      throw StateError('Gemini returned no SDP answer');
    }
    await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
  }

  void send(Map<String, dynamic> event) {
    final dc = _events;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) {
      debugPrint('[ChittiWebRTC] send skipped: dataChannel not open');
      return;
    }
    dc.send(RTCDataChannelMessage(jsonEncode(event)));
  }

  /// Sends a two-way function execution result back to Gemini Live over WebRTC.
  void sendFunctionResponse({
    required String name,
    required bool success,
    required String message,
    String? callId,
  }) {
    debugPrint(
      '[ChittiWebRTC] sendFunctionResponse tool=$name success=$success',
    );
    send({
      'event_type': 'function_response',
      'function_response': {
        if (callId != null && callId.isNotEmpty) 'id': callId,
        'name': name,
        'response': {
          'success': success,
          'message': message,
        },
      },
    });
  }

  void close() {
    if (_closed) return;
    _closed = true;
    unawaited(_events?.close());
    unawaited(_pc?.close());
    _events = null;
    _pc = null;
  }
}
