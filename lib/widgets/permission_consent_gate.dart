import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_permission_policy.dart';
import '../services/daily_greeting_notification_service.dart';

/// Presents the app's plain-language rationale before Android's native prompt.
/// Only baseline permissions are requested here; feature-specific permissions
/// continue to use PermissionService at the point of use.
class PermissionConsentGate extends StatefulWidget {
  const PermissionConsentGate({
    required this.flavor,
    required this.child,
    super.key,
  });

  final AppFlavor flavor;
  final Widget child;

  @override
  State<PermissionConsentGate> createState() => _PermissionConsentGateState();
}

class _PermissionConsentGateState extends State<PermissionConsentGate> {
  bool _started = false;

  List<AppCapability> get _capabilities => switch (widget.flavor) {
        AppFlavor.customer => const [
            AppCapability.foregroundLocation,
            AppCapability.notifications,
          ],
        AppFlavor.seller => const [
            AppCapability.foregroundLocation,
            AppCapability.notifications,
          ],
        AppFlavor.admin => const [AppCapability.notifications],
        _ => const <AppCapability>[],
      };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _runConsentFlow();
    });
  }

  Future<void> _runConsentFlow() async {
    final prefs = await SharedPreferences.getInstance();
    final entries = AppPermissionPolicy.forFlavor(widget.flavor);

    for (final capability in _capabilities) {
      if (!mounted) return;
      final entry = entries.firstWhere((item) => item.capability == capability);
      final key =
          'permission_explained_${widget.flavor.name}_${capability.name}';
      if (prefs.getBool(key) ?? false) continue;

      final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(entry.title),
          content: Text('${entry.rationale}\n\n${entry.deniedFallback}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Allow'),
            ),
          ],
        ),
      );
      if (accepted != true) continue;

      var granted = false;
      switch (capability) {
        case AppCapability.foregroundLocation:
          granted = (await Permission.location.request()).isGranted;
        case AppCapability.notifications:
          granted = (await Permission.notification.request()).isGranted;
          if (granted && widget.flavor == AppFlavor.customer) {
            await DailyGreetingNotificationService.instance.scheduleNext();
          }
        default:
          break;
      }

      // Do not permanently suppress our explanation when Android rejected the
      // native prompt. The user must be able to retry from a later launch (or
      // after changing the setting), while an accepted/granted capability is
      // only explained once per flavor and device.
      if (granted) await prefs.setBool(key, true);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
