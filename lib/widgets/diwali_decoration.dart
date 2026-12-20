// ================================================================
// diwali_decoration.dart — festive skin for the customer app
// ================================================================
// SCOPE: purely decorative. This file reads NO database, calls NO service and
// writes NO state. It only paints. Dropping the two wiring lines in
// dashboard_screen.dart fully removes it again.
//
// WHY A SEPARATE PALETTE: the app's pink/white signature stays untouched. The
// festive golds live here and nowhere else, so the rest of the theme keeps
// the single-source-of-truth discipline established for the Mobiles section.
//
// COST: one AnimationController for the diya flame. The rangoli and sparkles
// are STATIC painted layers on purpose - an always-animating overlay is a
// battery tax on the budget phones most of our customers use.
//
// The decoration switches itself off outside the festive window, so nothing
// has to be un-wired after the season.
// ================================================================

import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';

// ── Festive palette (this file only) ────────────────────────────
const Color kDiwaliGold = Color(0xFFFFC44D);
const Color kDiwaliGoldDeep = Color(0xFFE08A1E);
const Color kDiwaliGlow = Color(0xFFFFF3D6);
const Color kDiwaliMaroon = Color(0xFF7A1338);
const Color kDiwaliPlum = Color(0xFF401024);

/// The decoration is shown only inside this window and then stops by itself.
/// Dates are local constants on purpose - nothing here talks to the backend.
// DateTime has no const constructor, hence final rather than const.
final DateTime kDiwaliStart = DateTime.utc(2026, 10, 8, 18, 30);
final DateTime kDiwaliEnd = DateTime.utc(2026, 11, 8, 18, 30);

bool isDiwaliActiveAt(DateTime now) {
  final utc = now.toUtc();
  return !utc.isBefore(kDiwaliStart) && utc.isBefore(kDiwaliEnd);
}

bool get diwaliIsActive => isDiwaliActiveAt(DateTime.now());

/// Rebuilds once at the end of Nov 8 IST, including while the app stays open.
class DiwaliVisibility extends StatefulWidget {
  const DiwaliVisibility({required this.child, super.key});
  final Widget child;

  @override
  State<DiwaliVisibility> createState() => _DiwaliVisibilityState();
}

class _DiwaliVisibilityState extends State<DiwaliVisibility> {
  Timer? _expiry;

  @override
  void initState() {
    super.initState();
    final remaining = kDiwaliEnd.difference(DateTime.now().toUtc());
    if (remaining > Duration.zero) {
      _expiry = Timer(remaining, () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      diwaliIsActive ? widget.child : const SizedBox.shrink();
}

/// A soft warm wash behind the app bar, with rangoli arcs in the corners.
///
/// Used as `AppBar.flexibleSpace`, so it sits *behind* the title and never
/// changes the bar's height - no overflow risk on small phones.
class DiwaliAppBarBackground extends StatelessWidget {
  const DiwaliAppBarBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return const DiwaliVisibility(
        child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [kDiwaliGlow, Color(0xFFFFFBF2), kDiwaliGlow],
          ),
        ),
        child: CustomPaint(painter: _RangoliPainter(), size: Size.infinite),
      ),
    ));
  }
}

/// A one-line festive greeting that hangs off the bottom of the app bar.
///
/// Deliberately kept to a single line at a fixed 34px: the app bar's own
/// toolbarHeight is already tuned for a three-line title, so this must not
/// add pressure to that column.
class DiwaliGreetingBar extends StatelessWidget implements PreferredSizeWidget {
  const DiwaliGreetingBar({super.key});

  @override
  Size get preferredSize => Size.fromHeight(diwaliIsActive ? 34 : 0);

  @override
  Widget build(BuildContext context) {
    return DiwaliVisibility(
        child: SizedBox(
      height: 34,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF2A1060), Color(0xFF8B124C)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFFFF4FA3).withValues(alpha: 0.55),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            _DiyaFlame(size: 18),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Happy Diwali  ·  இனிய தீபாவளி வாழ்த்துக்கள்',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ),
      ),
    ));
  }
}

/// A small animated diya. One controller, disposed with the widget.
class _DiyaFlame extends StatefulWidget {
  const _DiyaFlame({required this.size});

  final double size;

  @override
  State<_DiyaFlame> createState() => _DiyaFlameState();
}

class _DiyaFlameState extends State<_DiyaFlame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return CustomPaint(
            painter: _DiyaPainter(flame: t),
            size: Size(widget.size, widget.size),
          );
        },
      ),
    );
  }
}

/// Static festive speckles. Painted once, never animated.
///
/// Wrap the screen body in this; it is wrapped in IgnorePointer internally so
/// it can never swallow a tap meant for a tile underneath.
class DiwaliSparkleLayer extends StatelessWidget {
  const DiwaliSparkleLayer({super.key});

  @override
  Widget build(BuildContext context) {
    return const DiwaliVisibility(
        child: IgnorePointer(
      child: CustomPaint(painter: _SparklePainter(), size: Size.infinite),
    ));
  }
}

/// Lightweight fireworks and rocket trails for the home screen only.
/// Decorative, pointer-transparent and disabled automatically outside Diwali.
class DiwaliFireworksLayer extends StatefulWidget {
  const DiwaliFireworksLayer({super.key});

  @override
  State<DiwaliFireworksLayer> createState() => _DiwaliFireworksLayerState();
}

/// Looping Chitti welcome: a rocket arrives and opens a small gift box.
/// It is visual-only and never starts voice input or any service work.
class ChittiFestivalEntrance extends StatefulWidget {
  const ChittiFestivalEntrance({super.key});

  @override
  State<ChittiFestivalEntrance> createState() => _ChittiFestivalEntranceState();
}

class _ChittiFestivalEntranceState extends State<ChittiFestivalEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DiwaliVisibility(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(_controller.value);
            final rocketT = (t / .62).clamp(0.0, 1.0);
            final giftT = ((t - .48) / .28).clamp(0.0, 1.0);
            final fade = t < .72 ? 1.0 : (1 - (t - .72) / .28).clamp(0.0, 1.0);
            return Opacity(
              opacity: fade,
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment(-.55, 1.0 - rocketT * 2.2),
                    child: Opacity(
                      opacity: 1 - giftT,
                      child: Transform.rotate(
                        angle: -.18,
                        child: const Icon(
                          Icons.rocket_launch_rounded,
                          color: Color(0xFFFF4FA3),
                          size: 42,
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: const Alignment(-.55, .05),
                    child: Transform.scale(
                      scale: .75 + giftT * .25,
                      child: Opacity(
                        opacity: giftT,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Image.asset(
                              'assets/ai/ai_robot.webp',
                              width: 58,
                              height: 58,
                              cacheWidth: 174,
                              fit: BoxFit.contain,
                            ),
                            const Icon(
                              Icons.card_giftcard_rounded,
                              color: Color(0xFFFFC857),
                              size: 54,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DiwaliFireworksLayerState extends State<DiwaliFireworksLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DiwaliVisibility(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, __) => CustomPaint(
            painter: _FireworksPainter(_controller.value),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _FireworksPainter extends CustomPainter {
  const _FireworksPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    _rocket(canvas, size, (progress * 1.4) % 1, size.width * .22);
    _burst(canvas, Offset(size.width * .78, size.height * .24),
        (progress + .18) % 1, kDiwaliGold);
    _burst(canvas, Offset(size.width * .42, size.height * .58),
        (progress + .58) % 1, const Color(0xFFFF4FA3));
  }

  void _rocket(Canvas canvas, Size size, double t, double x) {
    if (t > .76) return;
    final y = size.height * (.82 - t * .60);
    final glow = Paint()..color = const Color(0xFFFF4FA3).withValues(alpha: .55);
    canvas.drawCircle(Offset(x, y), 3.0 + t * 3, glow);
    final trail = Paint()
      ..color = kDiwaliGold.withValues(alpha: .45 * (1 - t))
      ..strokeWidth = 2;
    canvas.drawLine(Offset(x, y + 5), Offset(x, y + 28), trail);
  }

  void _burst(Canvas canvas, Offset center, double t, Color color) {
    if (t > .86) return;
    final radius = 8 + t * 34;
    final opacity = (1 - t).clamp(0.0, 1.0) * .55;
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..strokeWidth = 1.6;
    for (var i = 0; i < 10; i++) {
      final angle = i * math.pi * 2 / 10;
      final end = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      canvas.drawLine(center, end, paint);
      canvas.drawCircle(end, 2.2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FireworksPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

// ── Painters ────────────────────────────────────────────────────

/// Rangoli arcs in the two top corners plus a thin gold hairline along the
/// bottom edge of the app bar. Deterministic geometry, so it costs nothing.
class _RangoliPainter extends CustomPainter {
  const _RangoliPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = kDiwaliGold.withValues(alpha: 0.55);
    final faint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = kDiwaliGoldDeep.withValues(alpha: 0.28);

    // concentric arcs, right corner
    final r = size.height * 1.15;
    for (var i = 0; i < 4; i++) {
      canvas.drawArc(
        Rect.fromCircle(
          center: Offset(size.width + 6, -size.height * 0.35),
          radius: r - i * 11,
        ),
        math.pi * 0.62,
        math.pi * 0.76,
        false,
        i.isEven ? stroke : faint,
      );
    }
    // mirror, left corner
    for (var i = 0; i < 3; i++) {
      canvas.drawArc(
        Rect.fromCircle(
          center: Offset(-6, -size.height * 0.35),
          radius: r * 0.86 - i * 11,
        ),
        math.pi * 0.62,
        math.pi * 0.76,
        false,
        i.isEven ? faint : stroke,
      );
    }

    // gold hairline at the base of the bar
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()
        ..strokeWidth = 1.0
        ..color = kDiwaliGold.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(covariant _RangoliPainter oldDelegate) => false;
}

/// Diya: a shallow clay bowl with a flame that breathes with [flame].
class _DiyaPainter extends CustomPainter {
  const _DiyaPainter({required this.flame});

  final double flame;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;

    canvas.drawArc(
      Rect.fromLTWH(w * 0.10, h * 0.55, w * 0.80, h * 0.55),
      0,
      math.pi,
      true,
      Paint()..color = kDiwaliGoldDeep,
    );

    final fh = h * (0.30 + 0.10 * flame);
    final fw = w * 0.24;
    final flamePath = Path()
      ..moveTo(w / 2, h * 0.52 - fh)
      ..quadraticBezierTo(w / 2 + fw, h * 0.52 - fh * 0.35, w / 2, h * 0.56)
      ..quadraticBezierTo(
          w / 2 - fw, h * 0.52 - fh * 0.35, w / 2, h * 0.52 - fh);

    canvas.drawPath(
      flamePath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, kDiwaliGold, kDiwaliGoldDeep],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
  }

  @override
  bool shouldRepaint(covariant _DiyaPainter oldDelegate) =>
      oldDelegate.flame != flame;
}

/// Very sparse static speckles so the page reads as celebratory without an
/// animation budget. Positions are derived from a fixed seed, not random per
/// frame, so the layer never triggers a repaint.
class _SparklePainter extends CustomPainter {
  const _SparklePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(20261108); // Diwali date as the seed
    final dot = Paint()..color = kDiwaliGold.withValues(alpha: 0.22);
    for (var i = 0; i < 22; i++) {
      final dx = rnd.nextDouble() * size.width;
      final dy = rnd.nextDouble() * size.height;
      final r = 1.2 + rnd.nextDouble() * 2.0;
      canvas.drawCircle(Offset(dx, dy), r, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _SparklePainter oldDelegate) => false;
}
