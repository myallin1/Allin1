// ================================================================
// on_screen.dart — "is this widget actually worth animating?"
// ================================================================
// WHY THIS EXISTS (Oct 10 2026 — Nizam: "app and mobile auto tester
// both app and pwa la semma speed ah work aganum").
//
// The dashboard home is a SingleChildScrollView that eagerly builds ~71
// AutoImageSlider / AutoWidgetSlider tiles, each carrying its own
// 3-second Timer.periodic. Every one of them kept ticking even when
// scrolled far off-screen, and even when the customer had switched to
// another tab — the home tab lives inside an IndexedStack with
// AutomaticKeepAliveClientMixin, so it is never disposed. That is
// roughly 24 setState calls per second, plus the 1.2 s AnimatedSwitcher
// cross-fade each one triggers, for pixels nobody can see.
//
// The fix is not to delete the animation — it is to stop feeding a
// widget that cannot be seen. Both checks below are needed and neither
// is redundant:
//
//   * [TickerMode.of] is false inside a subtree that has been
//     deliberately muted (see dashboard_screen.dart, which now wraps
//     each IndexedStack's INACTIVE children in TickerMode(enabled:
//     false)). An IndexedStack lays its hidden children out in the same
//     box, so the geometry test below CANNOT tell them apart — only
//     TickerMode can.
//
//   * The geometry test catches the far more common case: a tile that
//     is simply scrolled out of the viewport on the tab the customer is
//     actually looking at.
//
// Cost: one layout lookup per timer tick (every few seconds, per
// widget). Skipping the setState when it returns false costs nothing.
// ================================================================

import 'package:flutter/material.dart';

/// True when the widget owning [context] is inside the visible viewport,
/// is not muted by an inactive [TickerMode], and still has a laid-out box.
///
/// [margin] keeps a widget animating slightly beyond the screen edge, so
/// an element scrolling into view is already live rather than popping in
/// mid-transition.
bool widgetIsOnScreen(BuildContext context, {double margin = 100}) {
  if (!TickerMode.of(context)) return false;

  final ro = context.findRenderObject();
  if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
  if (ro.size.isEmpty) return false;

  final size = MediaQuery.maybeOf(context)?.size;
  // No MediaQuery (e.g. a widget outside a View) — do not suppress the
  // animation on a technicality.
  if (size == null) return true;

  final topLeft = ro.localToGlobal(Offset.zero);
  final bottomRight = topLeft + Offset(ro.size.width, ro.size.height);

  return bottomRight.dy >= -margin &&
      topLeft.dy <= size.height + margin &&
      bottomRight.dx >= -margin &&
      topLeft.dx <= size.width + margin;
}
