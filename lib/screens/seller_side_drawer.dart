// ================================================================
// seller_side_drawer.dart — Seller app's Side Tray
// ================================================================
// NEW (CTO mandate — Universal Side Tray Banner). The Seller app had
// no side drawer before this. Minimal, additive: a header, a
// Settings shortcut (existing SellerSettingsScreen, already reachable
// from the AppBar — not duplicated logic, just a second entry point),
// and the shared DownloadAppBanner for brand/PWA-promotion consistency
// with the other 3 apps. Adding `drawer:` to SellerDashboardScreen's
// Scaffold makes Flutter auto-show the hamburger icon in its AppBar.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/food_models.dart';
import '../services/session_service.dart';
import '../widgets/download_app_banner.dart';
import 'seller_settings_screen.dart';

class SellerSideDrawer extends StatelessWidget {
  final SellerModel? seller;

  const SellerSideDrawer({super.key, this.seller});

  static const Color _teal = Color(0xFF11998E);
  static const Color _tealLight = Color(0xFF38EF7D);

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final text = Theme.of(context).colorScheme.onSurface;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.62);
    return Drawer(
      backgroundColor: bg,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [_teal, _tealLight],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CircleAvatar(
                    radius: 28,
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.storefront_rounded,
                        color: Colors.white, size: 28),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    user?.displayName?.trim().isNotEmpty ?? false
                        ? user!.displayName!
                        : 'Seller',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800),
                  ),
                  if (user?.email != null)
                    Text(
                      user!.email!,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (seller != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.1)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _teal.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.account_balance_wallet_rounded,
                          color: _tealLight, size: 20),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Usage Fee Wallet',
                              style: TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(
                            '₹${seller!.walletBalance.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: seller!.walletBalance < 0
                                  ? Colors.redAccent
                                  : Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (seller?.role != 'staff')
              ListTile(
                leading: const Icon(Icons.settings_rounded, color: _teal),
                title: Text('Settings',
                    style: TextStyle(color: text, fontWeight: FontWeight.w600)),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      settings: const RouteSettings(
                          name: '/seller/SellerSettingsScreen'),
                      builder: (_) => const SellerSettingsScreen(),
                    ),
                  );
                },
              ),
            // FIX (food-seller re-audit, Sep 2026 — real, confirmed gap):
            // the Hotel/food dashboard (this drawer) was the ONLY seller
            // vertical with no way to sign out in-app — grocery/
            // electronics/mobile dashboards all call
            // FirebaseAuth.instance.signOut() from their own AppBar. A
            // Hotel seller switching accounts/devices had no path except
            // clearing app storage. Mirrors that exact same pattern here
            // so every vertical behaves consistently.
            ListTile(
              leading:
                  const Icon(Icons.logout_rounded, color: Colors.redAccent),
              title: Text('Logout',
                  style: TextStyle(color: text, fontWeight: FontWeight.w600)),
              onTap: () async {
                Navigator.pop(context);
                await SessionService().clearSession();
                if (context.mounted) {
                  Navigator.of(context)
                      .pushNamedAndRemoveUntil('/', (route) => false);
                }
              },
            ),
            const Spacer(),
            const DownloadAppBanner(appVariant: 'seller'),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'v1.0.0',
                style: TextStyle(
                    color: muted.withValues(alpha: 0.6),
                    fontSize: 12,
                    letterSpacing: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
