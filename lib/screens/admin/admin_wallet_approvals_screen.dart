// ================================================================
// AdminWalletApprovalsScreen — Admin Panel
// Post-verify pending Hero Wallet recharge requests (Revenue Master
// Plan, per Nizam's approved architecture: Auto-Credit + Post-Verify /
// Claw-back). Heroes are auto-credited the moment they submit a
// recharge -- this screen is where admin reviews the UPI reference +
// screenshot afterward. Approve just marks it verified (balance was
// already credited). Reject claws back the exact amount via
// HeroWalletService.rejectRechargeRequest(), which is a client-side
// Firestore transaction (no Cloud Functions -- Spark plan constraint).
//
// Deliberately mirrors admin_sos_kyc_approvals_screen.dart's structure
// and dark theme (same review pattern already proven in production).
// ================================================================

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/hero_wallet_model.dart';
import '../../services/hero_wallet_service.dart';
import '../../widgets/cached_cloud_image.dart';

const Color _green = Color(0xFF00C853);
const Color _red = Color(0xFFFF5252);

class AdminWalletApprovalsScreen extends StatefulWidget {
  const AdminWalletApprovalsScreen({super.key});

  @override
  State<AdminWalletApprovalsScreen> createState() =>
      _AdminWalletApprovalsScreenState();
}

class _AdminWalletApprovalsScreenState
    extends State<AdminWalletApprovalsScreen> {
  final Set<String> _processing = {};

  Color get _surface => Theme.of(context).colorScheme.surface;
  Color get _card => Theme.of(context).cardColor;
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _muted => Theme.of(context).colorScheme.onSurfaceVariant;
  Color get _border => Theme.of(context).dividerColor;
  Color get _accent => Theme.of(context).colorScheme.secondary;

  Future<void> _approve(WalletRechargeRequestModel request) async {
    final adminId = FirebaseAuth.instance.currentUser?.uid ?? 'unknown_admin';
    setState(() => _processing.add(request.id));
    try {
      await HeroWalletService().approveRechargeRequest(
        requestId: request.id,
        adminId: adminId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Verified ₹${request.amount.toStringAsFixed(0)} recharge'),
            backgroundColor: _green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Approve failed: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _processing.remove(request.id));
    }
  }

  Future<void> _reject(WalletRechargeRequestModel request) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).cardColor,
        title: Text(
          'Reject & Claw Back',
          style: GoogleFonts.outfit(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This will remove ₹${request.amount.toStringAsFixed(0)} from '
              "${request.heroName ?? request.heroId}'s wallet and flag them for review.",
              style: GoogleFonts.outfit(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              style: GoogleFonts.outfit(
                color: Theme.of(context).colorScheme.onSurface,
              ),
              decoration: InputDecoration(
                hintText: 'Reason (optional)',
                hintStyle: GoogleFonts.outfit(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: Theme.of(context).dividerColor,
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.outfit(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Reject & Claw Back',
                style: GoogleFonts.outfit(color: _red, fontWeight: FontWeight.w800),),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final adminId = FirebaseAuth.instance.currentUser?.uid ?? 'unknown_admin';
    setState(() => _processing.add(request.id));
    try {
      await HeroWalletService().rejectRechargeRequest(
        requestId: request.id,
        adminId: adminId,
        reason: reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rejected — balance clawed back'), backgroundColor: _red),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reject failed: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _processing.remove(request.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: _surface,
        elevation: 0,
        title: Row(
          children: [
            const Text('💰', style: TextStyle(fontSize: 18)),
            const SizedBox(width: 8),
            Text(
              'Wallet Recharge Approvals',
              style: GoogleFonts.outfit(color: _text, fontWeight: FontWeight.w800, fontSize: 18), // FIX (UI standardization, Aug 11 2026): app-bar titles are 18sp app-wide
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: _border),
        ),
      ),
      body: StreamBuilder<List<WalletRechargeRequestModel>>(
        stream: HeroWalletService().watchPendingRechargeRequests(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Text(
                'Error: ${snap.error}',
                style: GoogleFonts.outfit(color: _red),
              ),
            );
          }
          if (!snap.hasData) {
             return Center(
               child: CircularProgressIndicator(color: _accent),
             );
          }
          final requests = snap.data!;
          if (requests.isEmpty) {
            return Center(
              child: Text(
                'No pending recharge requests',
                style: GoogleFonts.outfit(color: _muted, fontSize: 14),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: requests.length,
            itemBuilder: (context, index) => _buildRequestCard(requests[index]),
          );
        },
      ),
    );
  }

  Widget _buildRequestCard(WalletRechargeRequestModel request) {
    final isProcessing = _processing.contains(request.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  request.heroName?.isNotEmpty ?? false
                      ? request.heroName!
                      : 'Hero ${request.heroId.substring(0, 6)}',
                  style: GoogleFonts.outfit(
                    color: _text,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                // FIX (UI standardization, Aug 11 2026): shrunk from 18
                // to match the hero-name field's 15sp on the same row —
                // this repeats on every card in the list, not a one-off
                // KPI, so it shouldn't dominate the row.
                '₹${request.amount.toStringAsFixed(0)}',
                style: GoogleFonts.outfit(
                  color: _green,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'UPI Ref: ${request.upiRefNumber}',
            style: GoogleFonts.outfit(color: _muted, fontSize: 12.5),
          ),
          if (request.requestedAt != null)
            Text(
              'Submitted: ${request.requestedAt}',
              style: GoogleFonts.outfit(color: _muted, fontSize: 11),
            ),
          const SizedBox(height: 10),
          if (request.screenshotUrl.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CachedCloudImage(
                request.screenshotUrl,
                height: 160,
                width: double.infinity,
                errorBuilder: (_, __, ___) => Container(
                  height: 100,
                  alignment: Alignment.center,
                  color: _surface,
                  child: Text(
                    'Screenshot unavailable',
                    style: GoogleFonts.outfit(color: _muted),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: isProcessing ? null : () => _reject(request),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _red,
                    side: const BorderSide(color: _red),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: Text('Reject', style: GoogleFonts.outfit(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: isProcessing ? null : () => _approve(request),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: isProcessing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: Text('Approve', style: GoogleFonts.outfit(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
