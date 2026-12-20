// lib/config/city_config.dart
// ================================================================
// Multi-city expansion — Plan 3 (locked): single shared Firebase
// project, single Firestore/RTDB database, city partitioned via a
// plain `city` field on every hero/store/ride/service_request doc.
// No per-city Firebase projects (rejected: breaks cross-city travel,
// 10x infra to maintain). No backend migration to Supabase/Mongo
// (rejected: full rewrite risk for zero proven cost problem yet).
//
// `city` values are lowercase slugs (e.g. 'erode', 'coimbatore') so
// they compare cleanly regardless of display casing. Every existing
// document created before this field existed has NO `city` key —
// treat that as kDefaultCity everywhere you read it, so the current
// single-city (Erode) operation keeps working exactly as before.
// ================================================================

const String kDefaultCity = 'erode';

class CityOption {
  final String slug; // stored in Firestore/RTDB, lowercase
  final String label; // shown in UI
  const CityOption(this.slug, this.label);
}

// Start with Erode (live) + placeholders for the next rollout wave.
// Add a new city here the day its franchise/local admin is ready to
// onboard heroes/sellers — no other code change needed, every
// query/filter in the app reads from this list.
const List<CityOption> kSupportedCities = [
  CityOption('erode', 'Erode'),
  CityOption('coimbatore', 'Coimbatore'),
  CityOption('salem', 'Salem'),
  CityOption('tiruppur', 'Tiruppur'),
  CityOption('tiruchy', 'Tiruchy'),
];

String cityLabelFor(String slug) {
  final normalized = slug.trim().toLowerCase();
  for (final c in kSupportedCities) {
    if (c.slug == normalized) return c.label;
  }
  return normalized.isEmpty ? cityLabelFor(kDefaultCity) : slug;
}

/// Converts a stored/display city value to the one canonical Firestore slug.
/// Keeping this in one place prevents `Erode`, `erode` and geocoder variants
/// from becoming three different data partitions.
String? citySlugFromName(String? raw) {
  final normalized = raw?.trim().toLowerCase() ?? '';
  if (normalized.isEmpty) return null;
  final words = normalized.split(RegExp('[^a-z]+'));
  for (final city in kSupportedCities) {
    if (words.contains(city.slug) || normalized == city.label.toLowerCase()) {
      return city.slug;
    }
  }
  // Common geocoder spellings which do not contain the product-facing slug.
  if (words.contains('tiruchirappalli') || words.contains('trichy')) {
    return 'tiruchy';
  }
  return null;
}

(double lat, double lng) cityCenterCoordinates(String slug) {
  switch (slug.toLowerCase()) {
    case 'coimbatore':
      return (11.0168, 76.9558);
    case 'salem':
      return (11.6643, 78.1460);
    case 'tiruppur':
      return (11.1085, 77.3411);
    case 'tiruchy':
      return (10.7905, 78.7047);
    case 'erode':
    default:
      return (11.3410, 77.7172);
  }
}
