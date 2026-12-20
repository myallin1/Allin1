import 'package:flutter/material.dart';

import '../../services/chitti/chitti_accessibility_bridge.dart';
import 'admin_call_services_screen.dart';
import 'admin_dialer_screen.dart';
import 'admin_laptop_control_screen.dart';
import 'chitti_conversations_screen.dart';
import 'chitti_debug_logs_screen.dart';

/// Organised entry point for the admin call-testing workflow.
///
/// This screen is intentionally navigation-only. It does not replace or
/// duplicate any call service, model, Telecom, Firestore, or Chitti logic.
/// The existing screens remain the source of truth for those workflows.
class AdminCallTestingHubScreen extends StatelessWidget {
  const AdminCallTestingHubScreen({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _pinDialerShortcut(BuildContext context) async {
    final res = await ChittiAccessibilityBridge.instance.pinDialerShortcut();
    if (!context.mounted) return;
    final msg = res == 'requested'
        ? 'Tap "Add" on the Home Screen popup to pin Allin1 Dialer!'
        : res;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Call Testing'),
            Text(
              'Organised Chitti call workflow',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.route_rounded,
                      color: theme.colorScheme.primary, size: 30),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Test in this order',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                        SizedBox(height: 6),
                        Text('1. Device & call control  →  2. Live call  →  '
                            '3. Conversation  →  4. Logs & service history'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _Section(
            title: '1. Device and call control',
            subtitle: 'Main Phone Dialer, T9 search, Bluetooth & active call',
            icon: Icons.phone_in_talk_rounded,
            color: Colors.green,
            onTap: () => _open(context, const AdminDialerScreen()),
          ),
          _Section(
            title: 'Pin Dialer Shortcut to Home Screen',
            subtitle:
                'Create a 1-tap Dialer icon directly on your phone home screen',
            icon: Icons.add_to_home_screen_rounded,
            color: Colors.teal,
            onTap: () => _pinDialerShortcut(context),
          ),
          _Section(
            title: '2. Laptop Control & Screen',
            subtitle: 'Check laptop online/sleep status & remote screen share',
            icon: Icons.laptop_mac_rounded,
            color: Colors.blue,
            onTap: () => _open(context, const AdminLaptopControlScreen()),
          ),
          _Section(
            title: '3. Conversation review',
            subtitle: 'Caller intent, transcript and response summary',
            icon: Icons.forum_rounded,
            color: Colors.deepPurple,
            onTap: () => _open(context, const ChittiConversationsScreen()),
          ),
          _Section(
            title: '4. Service history',
            subtitle: 'Requests raised by callers and their status',
            icon: Icons.assignment_rounded,
            color: Colors.orange,
            onTap: () => _open(context, const AdminCallServicesScreen()),
          ),
          _Section(
            title: '5. Phone Logs & Diagnostics',
            subtitle: 'Phone call history and step-by-step Chitti diagnostics',
            icon: Icons.bug_report_rounded,
            color: Colors.red,
            onTap: () => _open(context, const ChittiDebugLogsScreen()),
          ),
          const SizedBox(height: 12),
          Text(
            'No backend was removed. These are shortcuts to the existing call '
            'screens and services.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: .12),
          foregroundColor: color,
          child: Icon(icon),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(subtitle),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}
