// ================================================================
// economic_vision_banner.dart — the tappable campaign banner
// ================================================================
// NEW (Aug 13 2026 — Nizam: reuse the பொருளாதாரப் புரட்சி content in
// the Hero app too, on the sign-in page and the hero home page, exactly
// as it appears in the Customer app).
//
// ONE widget, used by every surface. All copy comes from
// EconomicVisionData, so editing a number there updates the customer
// home, the hero login page and the hero home page at the same time —
// which is the whole point of centralising it.
//
// Deliberately NOT a slide inside any auto-rotating carousel: the
// subtitle is two sentences, and a 4s rotation would sweep it away
// before anyone finished reading. A campaign message nobody can finish
// reading is worse than none.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../config/economic_vision_data.dart';
import '../screens/economic_vision_screen.dart';
import 'pulse_glow_text.dart';

class EconomicVisionBanner extends StatelessWidget {
  const EconomicVisionBanner({
    this.horizontalPadding = 16,
    this.compact = false,
    this.heroApp = false,
    this.customerHome = false,
    super.key,
  });

  /// Outer horizontal padding. Screens that already pad their content
  /// pass 0 so the banner does not get double-inset.
  final double horizontalPadding;

  /// Tighter type/spacing for dense surfaces (e.g. the hero login page,
  /// which already carries a logo, a title and a 3-step guide card).
  final bool compact;

  /// Hero app uses a "go back" CTA on the detail screen instead of
  /// "start ordering", since a delivery partner is not placing orders.
  final bool heroApp;

  /// Customer home keeps the campaign readable at a glance; the detail
  /// screen still contains the full explanation after the CTA is tapped.
  final bool customerHome;

  @override
  Widget build(BuildContext context) {
    final titleSize = compact ? 15.0 : 17.0;
    final subSize = compact ? 11.5 : 12.5;

    return _CampaignMotion(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => EconomicVisionScreen(heroApp: heroApp),
              ),
            ),
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(compact ? 15 : 18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2A1060), Color(0xFF8B124C)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFF2A1060),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFFF4FA3).withValues(alpha: 0.32),
                        blurRadius: 22,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              EconomicVisionData.bannerTag,
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (customerHome) ...[
                            const SizedBox(width: 8),
                            _CampaignCta(
                              label: 'மேலும் அறிய',
                              compact: true,
                            ),
                          ],
                          const Spacer(),
                          Icon(
                            Icons.trending_up_rounded,
                            color: Colors.white.withValues(alpha: 0.85),
                            size: 20,
                          ),
                        ],
                      ),
                      SizedBox(height: compact ? 10 : 12),
                      if (customerHome)
                        PulseGlowText(
                          text: EconomicVisionData.bannerTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: titleSize,
                            fontWeight: FontWeight.w900,
                            height: 1.28,
                          ),
                        )
                      else
                        PulseGlowText(
                          text: EconomicVisionData.bannerTitle,
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: titleSize,
                            fontWeight: FontWeight.w900,
                            height: 1.28,
                          ),
                        ),
                      if (!customerHome) ...[
                        const SizedBox(height: 8),
                        Text(
                          EconomicVisionData.bannerSubtitle,
                          maxLines: compact ? 3 : 4,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.outfit(
                            color: Colors.white.withValues(alpha: 0.93),
                            fontSize: subSize,
                            height: 1.5,
                          ),
                        ),
                      ],
                      if (!customerHome) ...[
                        SizedBox(height: compact ? 12 : 14),
                        _CampaignCta(label: EconomicVisionData.bannerCta),
                      ],
                    ],
                  ),
                ),
                if (customerHome)
                  Positioned(
                    right: -10,
                    top: 28,
                    bottom: 8,
                    width: 132,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 0.20,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.asset(
                            'assets/images/tamilnadu_growth_mosaic.webp',
                            fit: BoxFit.cover,
                            alignment: Alignment.center,
                          ),
                        ),
                      ),
                    ),
                  ),
                const Positioned.fill(
                  child: IgnorePointer(child: MagicFlowerLayer()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CampaignCta extends StatelessWidget {
  const _CampaignCta({required this.label, this.compact = false});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 11 : 14,
        vertical: compact ? 8 : 9,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.outfit(
              color: const Color(0xFF7B1E52),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            Icons.arrow_forward_rounded,
            color: Color(0xFF7B1E52),
            size: 15,
          ),
        ],
      ),
    );
  }
}

/// Paint-only entrance motion for the campaign card. It never changes the
/// layout footprint, so the service categories below remain fully visible.
class _CampaignMotion extends StatefulWidget {
  const _CampaignMotion({required this.child});

  final Widget child;

  @override
  State<_CampaignMotion> createState() => _CampaignMotionState();
}

class _CampaignMotionState extends State<_CampaignMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (_, child) {
        final eased = Curves.easeInOut.transform(_controller.value);
        // Preserve the widget's layout footprint while the campaign card
        // briefly fades away, so the service sections below never jump.
        final scale = 0.94 + eased * 0.06;
        final opacity = 0.08 + eased * 0.92;
        final drift = (eased - 0.5) * 4;
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, drift),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
    );
  }
}

/// Small, low-contrast flower blooms that drift through the campaign card.
/// This is decorative only: it has no timers, reads, writes, or tap handling.
class MagicFlowerLayer extends StatefulWidget {
  const MagicFlowerLayer({super.key});

  @override
  State<MagicFlowerLayer> createState() => _MagicFlowerFieldState();
}

class _MagicFlowerFieldState extends State<MagicFlowerLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => CustomPaint(
        painter: _MagicFlowerPainter(_controller.value),
      ),
    );
  }
}

class _MagicFlowerPainter extends CustomPainter {
  const _MagicFlowerPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const flowers = [
      (0.14, 0.20, 0.02),
      (0.84, 0.30, 0.44),
      (0.25, 0.84, 0.72),
      (0.76, 0.78, 0.26),
    ];
    for (final flower in flowers) {
      final phase = (progress + flower.$3) % 1.0;
      final bloom = math.sin(phase * math.pi * 2);
      final opacity = ((bloom + 1) / 2 * 0.42).clamp(0.0, 0.42);
      final scale = 0.55 + ((bloom + 1) / 2 * 0.45);
      final center = Offset(size.width * flower.$1, size.height * flower.$2);
      _paintFlower(canvas, center, 8 * scale, opacity);
    }
  }

  void _paintFlower(
      Canvas canvas, Offset center, double radius, double opacity) {
    final paint = Paint()
      ..color = const Color(0xFFFFD5EC).withValues(alpha: opacity);
    for (var i = 0; i < 5; i++) {
      final angle = -math.pi / 2 + i * math.pi * 2 / 5;
      final petalCenter =
          center + Offset(math.cos(angle), math.sin(angle)) * radius * 0.62;
      canvas.drawCircle(petalCenter, radius * 0.46, paint);
    }
    canvas.drawCircle(center, radius * 0.24,
        Paint()..color = Colors.white.withValues(alpha: opacity + 0.1));
  }

  @override
  bool shouldRepaint(covariant _MagicFlowerPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
