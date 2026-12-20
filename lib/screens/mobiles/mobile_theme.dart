// ================================================================
// mobile_theme.dart — the ONE palette for the Mobiles / Exchange section
// ================================================================
// WHY THIS FILE EXISTS: the Mobiles section grew two different palettes
// side by side — the older screens hard-coded pinks like #E92879 / greens
// like #10B981 / five near-identical dark greys, while the newer
// signature_* screens used a tighter set. The result was 130+ raw
// Color(0x...) literals in lib/screens/mobiles and a section that did
// not read as one product.
//
// The values below were NOT invented — they were sampled pixel-by-pixel
// from the reference design build the team was given (com.myallin1.app,
// "MyAllin1-debug.apk"), so the section now matches that look: one pink,
// one plum text, one warm muted, one soft border, one tile fill.
//
// Rule: a screen in this folder must use these tokens, not raw hex.
// Gradients and status colours are the only exceptions — see below.
//
// NOTE: mobile_hub_screen.dart re-exports this file, so existing imports
// of that screen keep resolving kMob* unchanged.
// ================================================================

import 'package:flutter/material.dart';

/// Screen background — the reference build's 1% pink-tinted white.
const Color kMobBg = Color(0xFFFFF8FC);

/// Cards and sheets.
const Color kMobSurface = Color(0xFFFFFFFF);

/// Primary brand pink for the Mobiles section.
const Color kMobPink = Color(0xFF8B124C);

/// Second shade of the brand pink. The section used to paint its headers,
/// badges and buttons as `[kMobPink, kMobPink]` — a "gradient" with two
/// identical stops, which reads as flat plain pink. Two real shades is
/// what gives the depth the Diwali banner already has.
const Color kMobPinkDeep = Color(0xFF2A1060);

/// The section's brand gradient — use this instead of a flat pink fill.
const List<Color> kMobPinkGradient = [kMobPinkDeep, kMobPink];

/// Soft version for surfaces that were previously a single light-pink fill.
/// Keeps the same dual-shade brand treatment without reducing text contrast.
const LinearGradient kMobSoftPinkGradient = LinearGradient(
  colors: [Color(0xFFFFF4F8), Color(0xFFFCE8F0)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

/// Primary text — deep plum, deliberately NOT a blue-black.
const Color kMobText = Color(0xFF401024);

/// Secondary / supporting text — warm plum-grey.
const Color kMobMuted = Color(0xFF785060);

/// Hairline borders and dividers.
const Color kMobBorder = Color(0xFFF0D4E0);

/// Soft fill behind category / service icons.
const Color kMobTile = Color(0xFFFCE8F0);

/// Lighter tint for chips, banners and empty-state panels.
const Color kMobTint = Color(0xFFFFF4F8);

/// Standard card rounding for the Mobiles section.
const double kMobRadius = 16;

/// Slightly larger rounding for hero/storefront surfaces.
const double kMobHeroRadius = 20;

/// Soft, low-cost elevation for important cards only.
const List<BoxShadow> kMobCardShadow = [
  BoxShadow(
    color: Color(0x14000000),
    blurRadius: 14,
    offset: Offset(0, 6),
  ),
];

/// Warmer brand-tinted shadow used under hero/CTA surfaces.
const List<BoxShadow> kMobBrandShadow = [
  BoxShadow(
    color: Color(0x298B124C),
    blurRadius: 16,
    offset: Offset(0, 7),
  ),
];

// ── Status colours (kept semantic, one each) ────────────────────
const Color kMobGreen = Color(0xFF00C853);
const Color kMobGold = Color(0xFFFFBB00);
const Color kMobRed = Color(0xFFFF5252);
const Color kMobBlue = Color(0xFF1565C0);
