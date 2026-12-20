// ================================================================
// admin_diagnostic_report_card.dart — Admin Inspection Report View
// ================================================================
// Rendered on Admin phone when viewing a Smart Exchange request.
// Displays complete sensor pass/fail badges, 17 physical answers,
// device specs, approximate value, and one-tap dialer.
// ================================================================

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/device_diagnostic_model.dart';
import '../../services/used_phone_valuation.dart';
import '../diwali_decoration.dart';

const Color _kCardBg = Color(0xFF1E1E2E);
const Color _kText = Color(0xFFEEEEF5);
const Color _kMuted = Color(0xFF888EA2);
const Color _kGreen = Color(0xFF00C853);
const Color _kRed = Color(0xFFFF5252);
const Color _kPink = Color(0xFFFF4FA3);

class AdminDiagnosticReportCard extends StatelessWidget {
  final Map<String, dynamic> details;
  final String customerName;
  final String customerPhone;

  const AdminDiagnosticReportCard({
    required this.details,
    required this.customerName,
    required this.customerPhone,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final phoneModel = details['phoneModel'] as String? ?? 'Mobile Device';
    final storageGb = details['storageGb']?.toString() ?? '128';
    final token = details['certificateToken'] as String? ?? 'N/A';
    final score = details['passPercentage']?.toString() ?? '100';
    final grade = details['conditionGrade'] as String? ?? 'Good';

    final minPrice = (details['approximateMinPrice'] as num?)?.toInt() ?? 0;
    final maxPrice = (details['approximateMaxPrice'] as num?)?.toInt() ?? 0;
    final bonus = (details['diwaliBonus'] as num?)?.toInt() ?? 0;

    final conn = (details['connectivity'] as Map<String, dynamic>?) ?? {};
    final hw = (details['hardware'] as Map<String, dynamic>?) ?? {};
    final phys = (details['physicalAnswers'] as Map<String, dynamic>?) ?? {};

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _kCardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Badge
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: _kPink.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.phone_android_rounded, color: _kPink, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(phoneModel, style: GoogleFonts.outfit(color: _kText, fontWeight: FontWeight.bold, fontSize: 16)),
                      Text('$storageGb GB • Grade: $grade • Token: $token', style: GoogleFonts.outfit(color: _kMuted, fontSize: 11)),
                    ],
                  ),
                ],
              ),
              if (bonus > 0) Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: _kGreen.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(10)),
                child: Text('$score% Pass', style: GoogleFonts.outfit(color: _kGreen, fontWeight: FontWeight.bold, fontSize: 12)),
              ),
            ],
          ),

          const SizedBox(height: 16),
          const Divider(color: Colors.white12, height: 1),
          const SizedBox(height: 14),

          // Valuation Summary
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Approximate Customer Offer', style: GoogleFonts.outfit(color: _kMuted, fontSize: 11)),
                  Text(
                    '₹${formatRupees(minPrice + bonus)} – ₹${formatRupees(maxPrice + bonus)}',
                    style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
                child: Text('+₹$bonus ${diwaliIsActive ? 'Diwali' : 'Earlier'} Bonus', style: GoogleFonts.outfit(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 11)),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Hardware & Sensor Grid
          Text('Sensor & Hardware Results', style: GoogleFonts.outfit(color: _kText, fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildBadge('Wi-Fi', conn['wifi'] == true),
              _buildBadge('Bluetooth', conn['bluetooth'] == true),
              _buildBadge('GPS Fix', conn['gps'] == true),
              _buildBadge('Touch Digitizer', hw['touchScreen'] == true),
              _buildBadge('Display Pixels', hw['displayPixels'] == true),
              _buildBadge('Charging Port', hw['chargingPort'] == true),
              _buildBadge('Ear Receiver', hw['earReceiver'] == true),
              _buildBadge('Loudspeaker', hw['loudspeaker'] == true),
              _buildBadge('Microphone', hw['microphone'] == true),
              _buildBadge('Front Camera', hw['frontCamera'] == true),
              _buildBadge('Rear Camera', hw['rearCamera'] == true),
              _buildBadge('Battery: ${hw['batteryLevel'] ?? 50}%', hw['batteryHealthGood'] != false),
            ],
          ),

          const SizedBox(height: 16),

          // Physical 17 Questions Checklist
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('17-Point Physical Condition Check', style: GoogleFonts.outfit(color: _kText, fontWeight: FontWeight.bold, fontSize: 13)),
            subtitle: Text('Tap to expand questions answered by customer', style: GoogleFonts.outfit(color: _kMuted, fontSize: 11)),
            iconColor: _kPink,
            collapsedIconColor: _kMuted,
            children: kPhysicalCheckQuestions.map((q) {
              final key = q['key']!;
              final title = q['title']!;
              final passed = phys[key] == true;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(passed ? Icons.check_circle_rounded : Icons.cancel_rounded, color: passed ? _kGreen : _kRed, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(title, style: GoogleFonts.outfit(color: Colors.white70, fontSize: 12)),
                    ),
                    Text(passed ? 'Clean' : 'Issue', style: GoogleFonts.outfit(color: passed ? _kGreen : _kRed, fontSize: 11, fontWeight: FontWeight.bold)),
                  ],
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 16),

          // Admin One-Tap Actions
          Row(
            children: [
              if (customerPhone.isNotEmpty) ...[
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.call_rounded, size: 18),
                    label: Text('Call ($customerPhone)', style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13)),
                    onPressed: () => launchUrl(Uri.parse('tel:$customerPhone')),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    padding: const EdgeInsets.all(12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.chat_bubble_rounded, color: Colors.greenAccent, size: 20),
                  onPressed: () {
                    final cleanPhone = customerPhone.replaceAll(RegExp(r'\D'), '');
                    final msg = Uri.encodeComponent('Vanakkam $customerName! NJ Tech Erode-la irunthu call pandrom. Unga $phoneModel Smart Exchange report vandhuchu.');
                    launchUrl(Uri.parse('https://wa.me/91$cleanPhone?text=$msg'), mode: LaunchMode.externalApplication);
                  },
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBadge(String label, bool passed) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: passed ? _kGreen.withValues(alpha: 0.12) : _kRed.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: passed ? _kGreen.withValues(alpha: 0.3) : _kRed.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(passed ? Icons.check_circle_rounded : Icons.cancel_rounded, color: passed ? _kGreen : _kRed, size: 12),
          const SizedBox(width: 4),
          Text(label, style: GoogleFonts.outfit(color: passed ? _kGreen : _kRed, fontWeight: FontWeight.bold, fontSize: 11)),
        ],
      ),
    );
  }
}
