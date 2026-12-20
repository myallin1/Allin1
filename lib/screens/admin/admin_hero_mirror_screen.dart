import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const Color _gold = Color(0xFFFFBB00);
const Color _green = Color(0xFF00C853);
const Color _red = Color(0xFFFF5252);

class AdminHeroMirrorScreen extends StatelessWidget {
  const AdminHeroMirrorScreen({
    required this.heroUid,
    required this.heroData,
    super.key,
  });

  final String heroUid;
  final Map<String, dynamic> heroData;

  String _valueFor(List<String> keys, {String fallback = 'N/A'}) {
    for (final key in keys) {
      final value = heroData[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString().trim();
      }
    }
    return fallback;
  }

  String _timestampLabel(List<String> keys) {
    for (final key in keys) {
      final value = heroData[key];
      if (value is Timestamp) {
        final dt = value.toDate();
        return '${dt.day}/${dt.month}/${dt.year} '
            '${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
      }
    }
    return 'N/A';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = colors.onSurface;
    final muted = theme.textTheme.bodyMedium?.color ??
        text.withValues(alpha: 0.7);
    final surface = colors.surface;
    final border = theme.dividerColor;
    final name = _valueFor(['name', 'displayName'], fallback: 'Hero');
    final phone = _valueFor(['phone', 'phoneNumber', 'mobile']);
    final email = _valueFor(['email']);
    final vehicleType = _valueFor(['vehicleType', 'heroCategory']);
    final vehicleNumber = _valueFor(['vehicleNumber', 'vehicleNo', 'regNo']);
    final licenseNumber = _valueFor(['licenseNumber', 'licenseNo']);
    final onboardingMethod = _valueFor(['onboardingMethod']);
    final approvalStatus = _valueFor(
      ['approvalStatus', 'status'],
      fallback: 'approved',
    );
    final createdAt = _timestampLabel(['createdAt', 'approvedAt', 'lastUpdated']);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: surface,
        foregroundColor: text,
        elevation: 0,
        title: Text(
          'Hero Mirror',
          // FIX (UI standardization, Aug 11 2026): explicit 18sp,
          // matching the app-bar title convention app-wide.
          style: GoogleFonts.outfit(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: _gold.withValues(alpha: 0.18),
                  child: const Icon(Icons.person, color: _gold, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // FIX (UI standardization, Aug 11 2026): matches
                      // the 15sp name-field convention used elsewhere
                      // (e.g. admin_wallet_approvals_screen.dart) instead
                      // of standing out at 20.
                      Text(
                        name,
                        style: GoogleFonts.outfit(
                          color: text,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        phone,
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    approvalStatus,
                    style: const TextStyle(
                      color: _green,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _MirrorSection(
            title: 'Hero Details',
            children: [
              _MirrorRow(label: 'Email', value: email),
              _MirrorRow(label: 'Vehicle Type', value: vehicleType),
              _MirrorRow(label: 'Vehicle No.', value: vehicleNumber),
              _MirrorRow(label: 'License', value: licenseNumber),
              _MirrorRow(label: 'Onboarding', value: onboardingMethod),
              _MirrorRow(label: 'Created', value: createdAt),
              _MirrorRow(label: 'UID', value: heroUid, mono: true),
            ],
          ),
          const SizedBox(height: 16),
          _MirrorSection(
            title: 'Raw Snapshot',
            children: [
              SelectableText(
                heroData.entries
                    .map((entry) => '${entry.key}: ${entry.value}')
                    .join('\n'),
                style: TextStyle(
                  color: muted,
                  fontSize: 12,
                  height: 1.4,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('heroUid', heroUid));
    properties.add(DiagnosticsProperty<Map<String, dynamic>>('heroData', heroData));
  }
}

class _MirrorSection extends StatelessWidget {
  const _MirrorSection({
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.outfit(
              color: text,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('title', title));
  }
}

class _MirrorRow extends StatelessWidget {
  const _MirrorRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.colorScheme.onSurface;
    final muted = theme.textTheme.bodyMedium?.color ??
        text.withValues(alpha: 0.7);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: TextStyle(
                color: muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                color: mono ? _red : text,
                fontSize: 12,
                fontFamily: mono ? 'monospace' : null,
                fontWeight: mono ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('label', label));
    properties.add(StringProperty('value', value));
    properties.add(DiagnosticsProperty<bool>('mono', mono));
  }
}
