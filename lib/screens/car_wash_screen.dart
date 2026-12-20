// ================================================================
// car_wash_screen.dart — Car Service & Water Wash
// Premium NJ Tech Pink Dark Theme — May 2026
// ================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/theme_context_extensions.dart';
import '../widgets/cached_cloud_image.dart';

// ── Brand constants (mirrors dashboard) ─────────────────────────
const Color _kPink     = Color(0xFFFF4FA3);
const Color _kGold     = Color(0xFFFFBB00);
const Color _kGreen    = Color(0xFF00C853);

// FIX (per Nizam/CTO's approved feature batch): Car Services direct
// contact number set to the CTO-provided number for Call + WhatsApp.
const String _telUri   = 'tel:+919092031090';
const String _waUri    = 'https://wa.me/919092031090';

// ── Service data ─────────────────────────────────────────────────
const _services = [
  _CarService(
    title: 'Exterior Wash',
    subtitle: 'Full body foam wash, tyre shine & streak-free glass polish',
    price: '₹299',
    badge: 'POPULAR',
    badgeColor: _kGold,
    imageUrl:
        'https://images.unsplash.com/photo-1520340356584-f9917d1eea6f?w=800&q=80',
    features: ['Foam Pre-Wash', 'Hand Rinse', 'Tyre Dressing', 'Glass Polish'],
  ),
  _CarService(
    title: 'Interior Cleaning',
    subtitle: 'Deep vacuum, dashboard wipe, seat shampoo & air freshener',
    price: '₹499',
    badge: 'BEST VALUE',
    badgeColor: _kGreen,
    imageUrl:
        'https://images.unsplash.com/photo-1558618666-fcd25c85cd64?w=800&q=80',
    features: ['Deep Vacuum', 'Dashboard Wipe', 'Seat Shampoo', 'Air Freshener'],
  ),
  _CarService(
    title: 'Full Detailing',
    subtitle: 'Complete exterior + interior + engine bay + ceramic coat finish',
    price: '₹1,299',
    badge: 'PREMIUM',
    badgeColor: _kPink,
    imageUrl:
        'https://images.unsplash.com/photo-1607860108855-64acf2078ed9?w=800&q=80',
    features: ['Engine Bay Clean', 'Ceramic Coat', 'Paint Correction', 'Interior Detail'],
  ),
];

// ── Data model ───────────────────────────────────────────────────
class _CarService {
  final String title, subtitle, price, badge, imageUrl;
  final Color badgeColor;
  final List<String> features;
  const _CarService({
    required this.title,
    required this.subtitle,
    required this.price,
    required this.badge,
    required this.badgeColor,
    required this.imageUrl,
    required this.features,
  });
}

// ================================================================
// SCREEN
// ================================================================
class CarWashScreen extends StatefulWidget {
  const CarWashScreen({super.key});

  @override
  State<CarWashScreen> createState() => _CarWashScreenState();
}

class _CarWashScreenState extends State<CarWashScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToServices() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      body: CustomScrollView(
        controller: _scrollController,
        physics: const BouncingScrollPhysics(),
        slivers: [
          _buildAppBar(context),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                // FIX (per Nizam's request — "1st irukka call and whatsapp
                // button mattum vitru athuku keela irukuratha remove
                // panniru"): only the first service card keeps its own
                // Call/WhatsApp row now; cards below it no longer repeat
                // it. The pinned bottom bar still has Call, so contact is
                // always reachable — this just removes the redundant
                // duplicate per-card buttons.
                (_, i) => _ServiceCard(service: _services[i], showActions: i == 0),
                childCount: _services.length,
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _BottomActionBar(onServiceTap: _scrollToServices),
    );
  }

  SliverAppBar _buildAppBar(BuildContext context) {
    return SliverAppBar(
      expandedHeight: 200,
      pinned: true,
      backgroundColor: context.colors.background,
      leading: IconButton(
        icon: Icon(Icons.arrow_back_ios_new_rounded,
            color: context.colors.appBarForeground, size: 20,),
        onPressed: () => Navigator.pop(context),
      ),
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsets.fromLTRB(56, 0, 16, 16),
        title: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Car Service &',
                style: GoogleFonts.outfit(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: context.colors.appBarForeground,),),
            Text('Water Wash 🚗',
                style: GoogleFonts.outfit(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: context.colors.accent,),),
          ],
        ),
        background: Stack(
          fit: StackFit.expand,
          children: [
            CachedCloudImage(
              'https://images.unsplash.com/photo-1520340356584-f9917d1eea6f?w=800&q=80',
              errorBuilder: (_, __, ___) => Container(color: context.colors.surface),
            ),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    context.colors.background.withValues(alpha: 0.95),
                  ],
                ),
              ),
            ),
            // Pink glow accent
            Positioned(
              top: 20, right: 20,
              child: Container(
                width: 80, height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.colors.accent.withValues(alpha: 0.15),
                  boxShadow: [
                    BoxShadow(
                      color: context.colors.accent.withValues(alpha: 0.3),
                      blurRadius: 40, spreadRadius: 10,),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ================================================================
// SERVICE CARD
// ================================================================
class _ServiceCard extends StatelessWidget {
  final _CarService service;
  final bool showActions;
  const _ServiceCard({required this.service, this.showActions = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.accent.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
              color: context.colors.accent.withValues(alpha: 0.08),
              blurRadius: 20, offset: const Offset(0, 6),),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Image with badge overlay ──────────────────────────
          Stack(
            children: [
              ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
                child: CachedCloudImage(
                  service.imageUrl,
                  height: 190,
                  width: double.infinity,
                  loadingBuilder: (_, child, progress) => progress == null
                      ? child
                      : Container(
                          height: 190,
                          color: context.colors.surface,
                          child: Center(
                              child: CircularProgressIndicator(
                                  color: context.colors.accent, strokeWidth: 2,),),),
                  errorBuilder: (_, __, ___) => Container(
                    height: 190, color: context.colors.surface,
                    child: Center(
                        child: Icon(Icons.local_car_wash_rounded,
                            color: context.colors.accent, size: 48,),),),
                ),
              ),
              // Badge
              Positioned(
                top: 12, left: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 5,),
                  decoration: BoxDecoration(
                    color: service.badgeColor,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(color: service.badgeColor.withValues(alpha: 0.4),
                          blurRadius: 8,),
                    ],
                  ),
                  child: Text(service.badge,
                      style: GoogleFonts.outfit(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,),),
                ),
              ),
              // Price tag
              Positioned(
                top: 12, right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 6,),
                  decoration: BoxDecoration(
                    color: context.colors.background.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: context.colors.accent.withValues(alpha: 0.5),),
                  ),
                  child: Text(service.price,
                      style: GoogleFonts.outfit(
                          color: context.colors.accent,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,),),
                ),
              ),
              // Bottom image gradient
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(20)),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        context.colors.surface.withValues(alpha: 0.7),
                      ],
                      stops: const [0.55, 1.0],
                    ),
                  ),
                ),
              ),
            ],
          ),
          // ── Content ───────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(service.title,
                    style: GoogleFonts.outfit(
                        color: context.colors.text,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,),),
                const SizedBox(height: 4),
                Text(service.subtitle,
                    style: TextStyle(
                        color: context.colors.mutedText,
                        fontSize: 12,
                        height: 1.4,),),
                const SizedBox(height: 12),
                // Feature chips
                Wrap(
                  spacing: 6, runSpacing: 6,
                  children: service.features.map((f) => Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4,),
                    decoration: BoxDecoration(
                      color: context.colors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: context.colors.accent.withValues(alpha: 0.3),),
                    ),
                    child: Text(f,
                        style: TextStyle(
                            color: context.colors.accent,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,),),
                  ),).toList(),
                ),
                if (showActions) ...[
                  const SizedBox(height: 16),
                  // ── Action buttons ────────────────────────────
                  Row(children: [
                    Expanded(
                      child: _ActionButton(
                        label: '📞  Call Now',
                        color: context.colors.accent,
                        onTap: () => _launch(_telUri),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ActionButton(
                        label: '💬  WhatsApp',
                        color: const Color(0xFF25D366),
                        onTap: () => _launch(_waUri),
                      ),
                    ),
                  ],),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<_CarService>('service', service));
    properties.add(DiagnosticsProperty<bool>('showActions', showActions));
  }
}

// ================================================================
// SHARED WIDGETS & HELPERS
// ================================================================
class _ActionButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _ActionButton(
      {required this.label, required this.color, required this.onTap,});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
                color: color.withValues(alpha: 0.35),
                blurRadius: 12, offset: const Offset(0, 4),),
          ],
        ),
        child: Center(
          child: Text(label,
              style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,),),
        ),
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('label', label));
    properties.add(ColorProperty('color', color));
    properties.add(ObjectFlagProperty<VoidCallback>.has('onTap', onTap));
  }
}

// FIX (CTO checklist Item 14): 4 rigidly-pinned bottom buttons —
// Service / Old Spares / Appointment / Call. No dedicated spare-parts
// marketplace or in-app appointment scheduler exists yet in this repo
// (confirmed via repo search), so "Old Spares" and "Appointment" open a
// pre-filled WhatsApp enquiry to the same CTO-provided number the old
// contact bar used — functional today without waiting on new backend
// screens, and easy to repoint at real screens later without touching
// this bar's layout.
class _BottomActionBar extends StatelessWidget {
  final VoidCallback onServiceTap;
  const _BottomActionBar({required this.onServiceTap});

  static Future<void> _whatsAppEnquiry(String text) =>
      _launch('https://wa.me/919092031090?text=${Uri.encodeComponent(text)}');

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          10, 10, 10, 10 + MediaQuery.paddingOf(context).bottom,),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(top: BorderSide(color: context.colors.accent.withValues(alpha: 0.2))),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 20, offset: const Offset(0, -4),),
        ],
      ),
      child: Row(children: [
        Expanded(
          child: _BottomBarButton(
            icon: Icons.build_rounded,
            label: 'Service',
            color: context.colors.accent,
            onTap: onServiceTap,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _BottomBarButton(
            icon: Icons.settings_suggest_rounded,
            label: 'Old Spares',
            color: _kGold,
            onTap: () => _whatsAppEnquiry(
                "Hi, I'm looking for old/spare car parts. Please share availability.",),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _BottomBarButton(
            icon: Icons.event_available_rounded,
            label: 'Appointment',
            color: _kGreen,
            onTap: () => _whatsAppEnquiry(
                "Hi, I'd like to book a car service appointment.",),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _BottomBarButton(
            icon: Icons.call_rounded,
            label: 'Call',
            color: const Color(0xFF25D366),
            onTap: () => _launch(_telUri),
          ),
        ),
      ],),
    );
  }
}

class _BottomBarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _BottomBarButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _launch(String uriStr) async {
  final uri = Uri.parse(uriStr);
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
