// ================================================================
// MeatShopListScreen — customer-facing list of open Meat Shops.
// ================================================================
// NEW (Sep 2026 — Meat ordering flow). Reached from the dashboard's
// Meat mega card (dashboard_screen.dart). Unlike custom_hotels (whose
// global list was deliberately REMOVED per AGENTS.md §10, since every
// hotel already has its own seller_detail_screen entry point), Meat is
// its own standalone vertical with no existing seller-list screen to
// live inside — so this IS the entry point, mirroring what a global
// custom-hotels grid would have looked like, scoped to meat_shops only.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';


import '../services/meat_shop_service.dart';
import '../widgets/meat_image.dart';
import 'meat_shop_view_screen.dart';

const Color _kPink = Color(0xFFFF4FA3);

class MeatShopListScreen extends StatefulWidget {
  const MeatShopListScreen({super.key});

  @override
  State<MeatShopListScreen> createState() => _MeatShopListScreenState();
}

class _MeatShopListScreenState extends State<MeatShopListScreen> {
  final MeatShopService _service = MeatShopService();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = theme.scaffoldBackgroundColor;
    final text = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    final card = theme.colorScheme.surface;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        iconTheme: IconThemeData(color: text),
        title: Text('Meat Shops', style: GoogleFonts.outfit(color: text, fontWeight: FontWeight.w800)),
      ),
      body: Column(
        children: [
          // Decorative hero header (mirrors the pattern used by other
          // vertical hub screens — a branded gradient card above the
          // list, not a plain title-only page).
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFCB2D3E), Color(0xFFEF473A)],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFCB2D3E).withValues(alpha: 0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.set_meal_rounded, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Fresh Meat, Delivered',
                          style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17),),
                      const SizedBox(height: 3),
                      Text('Pick a trusted local shop and order fresh cuts',
                          style: GoogleFonts.outfit(color: Colors.white.withValues(alpha: 0.9), fontSize: 12.5),),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _service.openShopsStream(),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
                  return const Center(child: CircularProgressIndicator(color: _kPink));
                }
                final docs = snap.data?.docs ?? const [];
                if (docs.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.set_meal_outlined, color: muted, size: 40),
                          const SizedBox(height: 12),
                          Text('No meat shops open right now.',
                              style: GoogleFonts.outfit(color: text, fontSize: 14, fontWeight: FontWeight.w700),),
                          const SizedBox(height: 4),
                          Text('Please check back later.', style: GoogleFonts.outfit(color: muted, fontSize: 12)),
                        ],
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final data = docs[i].data();
                    final shopId = docs[i].id;
                    final shopName = (data['shopName'] as String?)?.trim() ?? 'Meat Shop';
                    final logoUrl = (data['logoUrl'] as String?)?.trim() ?? '';
                    final meatTypes = ((data['meatTypes'] as List?) ?? const []).whereType<String>().toList();
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => MeatShopViewScreen(shopId: shopId, shopName: shopName),
                          ),
                        ),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFCB2D3E).withValues(alpha: 0.1)),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: MeatImage(logoUrl, width: 64, height: 64, fallbackIcon: Icons.storefront_rounded),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(shopName, style: GoogleFonts.outfit(color: text, fontWeight: FontWeight.w800, fontSize: 14)),
                                    const SizedBox(height: 4),
                                    if (meatTypes.isEmpty)
                                      Text('Tap to view live menu', style: GoogleFonts.outfit(color: muted, fontSize: 12))
                                    else
                                      Wrap(
                                        spacing: 4,
                                        runSpacing: 4,
                                        children: meatTypes
                                            .map((t) => Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFCB2D3E).withValues(alpha: 0.1),
                                                    borderRadius: BorderRadius.circular(20),
                                                  ),
                                                  child: Text(t,
                                                      style: GoogleFonts.outfit(
                                                          color: const Color(0xFFCB2D3E), fontSize: 10.5, fontWeight: FontWeight.w700,),),
                                                ),)
                                            .toList(),
                                      ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, color: muted),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
