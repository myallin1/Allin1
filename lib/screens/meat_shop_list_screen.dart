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

import '../services/cloudinary_upload_service.dart';
import '../services/meat_shop_service.dart';
import '../widgets/cached_cloud_image.dart';
import 'meat_shop_view_screen.dart';

const Color _kBg = Color(0xFFFFFFFF);
const Color _kText = Color(0xFF1A1A2E);
const Color _kMuted = Color(0xFF9999BB);
const Color _kPink = Color(0xFFFF4FA3);
const Color _kPinkDark = Color(0xFFBE2A7A);
const Color _kCard = Color(0xFFF7F7FC);

class MeatShopListScreen extends StatefulWidget {
  const MeatShopListScreen({super.key});

  @override
  State<MeatShopListScreen> createState() => _MeatShopListScreenState();
}

class _MeatShopListScreenState extends State<MeatShopListScreen> {
  final MeatShopService _service = MeatShopService();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kBg,
        elevation: 0,
        iconTheme: const IconThemeData(color: _kText),
        title: Text('Meat Shops', style: GoogleFonts.outfit(color: _kText, fontWeight: FontWeight.w800)),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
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
                    const Icon(Icons.set_meal_outlined, color: _kMuted, size: 40),
                    const SizedBox(height: 12),
                    Text('No meat shops open right now.',
                        style: GoogleFonts.outfit(color: _kText, fontSize: 14, fontWeight: FontWeight.w700),),
                    const SizedBox(height: 4),
                    Text('Please check back later.', style: GoogleFonts.outfit(color: _kMuted, fontSize: 12)),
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
                    decoration: BoxDecoration(color: _kCard, borderRadius: BorderRadius.circular(16)),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: logoUrl.isEmpty
                              ? Container(
                                  width: 56,
                                  height: 56,
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(colors: [_kPink, _kPinkDark]),
                                  ),
                                  child: const Icon(Icons.set_meal_rounded, color: Colors.white, size: 26),
                                )
                              : CachedCloudImage(
                                  CloudinaryUploadService.optimizedUrl(logoUrl, width: 112),
                                  width: 56,
                                  height: 56,
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(shopName, style: GoogleFonts.outfit(color: _kText, fontWeight: FontWeight.w800, fontSize: 14)),
                              const SizedBox(height: 2),
                              Text('Tap to view live menu', style: GoogleFonts.outfit(color: _kMuted, fontSize: 12)),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, color: _kMuted),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
