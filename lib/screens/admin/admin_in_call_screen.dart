// ================================================================
// admin_in_call_screen.dart — the screen you see while a call is
// actually happening.
// ================================================================
// NEW (Sep 1 2026 — Nizam: "notification la mattum than call atten
// option irukku but atha thottu ulla pona curren calling screene ila...
// anga call recording on,off option, whatsapp button atha thotta nera
// avanga whatsapp chat ku poganum, then end button irukanum").
//
// Once this app took the device's Phone role, Android stopped drawing
// its own in-call UI for these calls — so the only controls were the
// two notification buttons, and tapping the notification led nowhere.
// This is that missing screen.
//
// Deliberately minimize-able rather than modal: an admin mid-call
// frequently needs to look something up in the rest of the app (an
// order, a price), which is exactly what the stock dialer allows. The
// call keeps running because the call lives in Telecom, not in this
// widget — backing out never hangs up.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/chitti/chitti_accessibility_bridge.dart';
import '../../services/chitti/chitti_call_screening_service.dart';

const Color _purple = Color(0xFFB21FFF);
const Color _green = Color(0xFF25D366);
const Color _red = Color(0xFFE05555);

class AdminInCallScreen extends StatefulWidget {
  const AdminInCallScreen({super.key});

  @override
  State<AdminInCallScreen> createState() => _AdminInCallScreenState();
}

class _AdminInCallScreenState extends State<AdminInCallScreen> {
  Timer? _poll;
  String _number = '';
  String _state = 'connecting';
  bool _speakerOn = false;
  bool _recording = false;
  int? _connectedAt;
  bool _callGone = false;

  Color get _bg => Theme.of(context).scaffoldBackgroundColor;
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _muted => Theme.of(context).colorScheme.onSurfaceVariant;

  @override
  void initState() {
    super.initState();
    _refresh();
    // Telecom pushes no per-second updates, so the duration and the
    // speaker/recording state are polled. One second is enough for a
    // call timer and cheap enough not to matter.
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final info = await ChittiAccessibilityBridge.instance.getActiveCallInfo();
    if (!mounted) return;
    // AUDIT FIX (Sep 2026 — Nizam: "call cut anathukapramum athe screen
    // katitu apdiye nikkuthu ... auto close agala").
    //
    // ROOT CAUSE: PhoneCallService.activeCallInfo() (native side) maps
    // Call.STATE_DISCONNECTED to the string "ended" -- a non-null
    // result. This screen only ever treated a null info map (meaning
    // Telecom's onCallRemoved had already fired and cleared
    // activeTelecomCall) as "the call is over". Android does not clear
    // a Call from Telecom the instant it disconnects -- there is a real
    // window, sometimes brief and sometimes not on slower networks or
    // certain OEM Telecom stacks, where the call sits at
    // STATE_DISCONNECTED before onCallRemoved actually fires. During
    // that whole window this screen kept polling a non-null "ended"
    // state, never matched it to anything, and just sat there --
    // exactly the "stays open no matter who ended the call" symptom,
    // and exactly why it was intermittent rather than constant.
    //
    // "ended" is now treated identically to a null info map: the call
    // is over the moment Telecom SAYS it is disconnected, not only once
    // the framework has finished tearing the Call object down.
    final state = info?['state'] as String?;
    if (info == null || state == 'ended') {
      // The call ended (by either side). Keep the screen open in post-call
      // mode (Samsung Dialer style) so the admin can Redial, SMS, or WhatsApp.
      if (!_callGone) setState(() => _callGone = true);
      _poll?.cancel();
      return;
    }
    setState(() {
      _number = (info['number'] as String?)?.trim() ?? '';
      _state = state ?? 'active';
      _speakerOn = info['speakerOn'] == true;
      _recording = info['recording'] == true;
      _connectedAt = (info['connectedAt'] as num?)?.toInt();
    });
  }

  String get _durationLabel {
    final startedAt = _connectedAt;
    if (startedAt == null) return _state;
    final secs = (DateTime.now().millisecondsSinceEpoch - startedAt) ~/ 1000;
    if (secs < 0) return _state;
    String two(int n) => n.toString().padLeft(2, '0');
    final m = secs ~/ 60;
    final s = secs % 60;
    return '${two(m)}:${two(s)}';
  }

  Future<void> _openWhatsApp() async {
    // WhatsApp needs a country-coded number with no punctuation. Indian
    // local numbers are the common case here, so a bare 10-digit number
    // gets +91 rather than silently failing to open a chat.
    var digits = _number.replaceAll(RegExp('[^0-9]'), '');
    if (digits.length == 10) digits = '91$digits';
    if (digits.isEmpty) {
      _snack('No number available for this call');
      return;
    }
    final uri = Uri.parse('https://wa.me/$digits');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) _snack('Could not open WhatsApp');
    } catch (e) {
      _snack('Could not open WhatsApp: $e');
    }
  }

  Future<void> _openSms() async {
    final clean = _number.trim();
    if (clean.isEmpty) {
      _snack('No number available for this call');
      return;
    }
    final uri = Uri(scheme: 'sms', path: clean);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) _snack('Could not open Messages');
    } catch (e) {
      _snack('Could not open Messages: $e');
    }
  }

  Future<void> _redial() async {
    final clean = _number.trim();
    if (clean.isEmpty) {
      _snack('No number available to redial');
      return;
    }
    setState(() {
      _callGone = false;
      _state = 'dialing';
      _connectedAt = null;
    });
    final res = await ChittiAccessibilityBridge.instance.placeCall(clean);
    if (!mounted) return;
    _snack(res);
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            // Minimize: pops this screen but leaves the call running,
            // matching what every stock dialer does.
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                icon: Icon(Icons.keyboard_arrow_down_rounded, color: _text, size: 30),
                tooltip: 'Minimize (call keeps running)',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            const Spacer(),
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: _purple.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(color: _purple.withValues(alpha: 0.4), width: 2),
              ),
              child: const Icon(Icons.person_rounded, color: _purple, size: 48),
            ),
            const SizedBox(height: 20),
            Text(
              _number.isEmpty ? 'Unknown caller' : _number,
              style: GoogleFonts.outfit(color: _text, fontSize: 24, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              _callGone ? 'Call ended' : _durationLabel,
              style: GoogleFonts.outfit(
                color: _callGone ? _red : _muted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (_recording && !_callGone)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(color: _red, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      'Recording',
                      style: GoogleFonts.outfit(color: _red, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 30),
              child: _callGone
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _RoundAction(
                          icon: Icons.call_rounded,
                          label: 'Redial',
                          active: false,
                          activeColor: _green,
                          iconColor: _green,
                          onTap: _redial,
                        ),
                        _RoundAction(
                          icon: Icons.message_rounded,
                          label: 'Message',
                          active: false,
                          activeColor: _purple,
                          iconColor: _purple,
                          onTap: _openSms,
                        ),
                        _RoundAction(
                          icon: Icons.chat_rounded,
                          label: 'WhatsApp',
                          active: false,
                          activeColor: _green,
                          iconColor: _green,
                          onTap: _openWhatsApp,
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                  _RoundAction(
                    icon: _recording ? Icons.fiber_manual_record_rounded : Icons.radio_button_unchecked_rounded,
                    label: _recording ? 'Recording' : 'Record',
                    active: _recording,
                    activeColor: _red,
                    onTap: _callGone
                        ? null
                        : () async {
                            final turningOn = !_recording;
                            // FIX (Sep 2 2026 — Nizam: pressing Record made
                            // Chitti stop hearing the customer). Android
                            // only grants the mic to one recorder at a
                            // time, so manual recording and Chitti's own
                            // listening can't run together — instead of
                            // letting them silently fight over it, pause
                            // Chitti's STT for as long as recording is on,
                            // and hand the mic straight back once it's off.
                            if (turningOn && ChittiCallScreeningService.instance.isScreening) {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                 builder: (dialogContext) => AlertDialog(
                                   backgroundColor: Theme.of(dialogContext).cardColor,
                                   title: Text('Chitti is talking to this caller',
                                      style: TextStyle(color: _text),),
                                   content: Text(
                                    'Chitti is currently listening to this customer. '
                                    'Starting manual recording will pause Chitti — it '
                                    'will not hear anything the customer says until you '
                                    'stop recording. Continue?',
                                     style: TextStyle(color: _muted),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.of(dialogContext).pop(false),
                                      child: const Text('Cancel'),
                                    ),
                                    TextButton(
                                      onPressed: () => Navigator.of(dialogContext).pop(true),
                                      child: const Text('Pause Chitti & Record', style: TextStyle(color: _red)),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed != true) return;
                            }
                            if (turningOn) {
                              ChittiCallScreeningService.instance.pauseForManualRecording();
                            }
                            final now = await ChittiAccessibilityBridge.instance
                                .setCallRecording(enabled: turningOn);
                            if (!mounted) return;
                            setState(() => _recording = now);
                            if (turningOn && !now) {
                              ChittiCallScreeningService.instance.resumeAfterManualRecording();
                              _snack('Recording could not start — the mic may be '
                                  'in use by Chitti conversation mode');
                            } else if (!turningOn) {
                              ChittiCallScreeningService.instance.resumeAfterManualRecording();
                              _snack('Recording stopped — Chitti is listening again');
                            } else {
                              _snack('Recording — Chitti will not hear the customer until you stop this');
                            }
                          },
                  ),
                  _RoundAction(
                    icon: _speakerOn ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                    label: 'Speaker',
                    active: _speakerOn,
                    activeColor: _purple,
                    onTap: _callGone
                        ? null
                        : () async {
                            await ChittiAccessibilityBridge.instance.toggleSpeaker();
                            await _refresh();
                          },
                  ),
                  _RoundAction(
                    icon: Icons.chat_rounded,
                    label: 'WhatsApp',
                    active: false,
                    activeColor: _green,
                    iconColor: _green,
                    onTap: _openWhatsApp,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 34),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: SizedBox(
                width: double.infinity,
                height: 60,
                child: _callGone
                    ? OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close_rounded, size: 22),
                        label: Text(
                          'Close',
                          style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _text,
                          side: BorderSide(color: _muted.withValues(alpha: 0.4)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                        ),
                      )
                    : ElevatedButton.icon(
                        onPressed: () async {
                          await ChittiAccessibilityBridge.instance.hangUpCall();
                          if (!mounted) return;
                          await _refresh();
                        },
                        icon: const Icon(Icons.call_end_rounded, size: 26),
                        label: Text(
                          'End Call',
                          style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _red,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final Color? iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final text = Theme.of(context).colorScheme.onSurface;
    final enabled = onTap != null;
    final fg = !enabled
        ? muted.withValues(alpha: 0.4)
        : active
            ? Colors.white
            : (iconColor ?? text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(36),
          child: Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              color: active ? activeColor : Colors.white.withValues(alpha: 0.07),
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? activeColor : Colors.white.withValues(alpha: 0.15),
              ),
            ),
            child: Icon(icon, color: fg, size: 26),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: GoogleFonts.outfit(
             color: enabled ? muted : muted.withValues(alpha: 0.4),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
