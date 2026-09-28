// Instant price range for a customer's used phone (sell or exchange).
//
// Runs entirely on the device from a small built-in catalog — no network,
// no Firestore read — so the customer sees a number the moment they pick a
// model and condition. It is an ESTIMATE: the shop still inspects the
// phone and confirms the final price, and the UI must always say so.
//
// Method: launch price (India, base storage) → storage tier → age
// depreciation → brand resale retention → condition grade → damage and
// accessory adjustments, then a ±band around the result.

class UsedPhoneModel {
  const UsedPhoneModel(
    this.name,
    this.launchYear,
    this.launchPrice,
    this.storages,
  );

  final String name;
  final int launchYear;

  /// Indian launch price in ₹ for the first (base) entry of [storages].
  final int launchPrice;

  /// Storage variants in GB, smallest first.
  final List<int> storages;
}

/// Damage the customer ticks. Values are multipliers on the estimate.
enum PhoneIssue {
  screenDamage('Screen cracked / lines / spots', 0.72),
  batteryWeak('Battery drains fast / health below 80%', 0.92),
  bodyDamage('Dents, scratches or back glass broken', 0.90),
  partsFaulty('Camera, speaker, mic or Face ID not working', 0.85),
  deadPhone('Phone does not switch on', 0.25);

  const PhoneIssue(this.label, this.factor);
  final String label;
  final double factor;
}

enum PhoneAccessory {
  bill('Original bill', 1.04),
  box('Original box', 1.02),
  charger('Original charger', 1.02);

  const PhoneAccessory(this.label, this.factor);
  final String label;
  final double factor;
}

class PhoneValuation {
  const PhoneValuation({
    required this.minPrice,
    required this.maxPrice,
    required this.exchangeMin,
    required this.exchangeMax,
  });

  final int minPrice;
  final int maxPrice;

  /// Range when traded against a phone bought from the Signature store.
  final int exchangeMin;
  final int exchangeMax;
}

/// Resale value left in a phone by age in whole years since launch.
// Tuned against Erode used-market prices (e.g. a 5-year-old iPhone 13 in
// Good condition trades around ₹20–25k).
const List<double> _kAgeRetention = [0.78, 0.64, 0.52, 0.43, 0.35, 0.28];
const double _kOldestRetention = 0.22;

/// Condition grades — keys match kUsedConditionGrades in mobile_models.dart.
const Map<String, double> kConditionFactor = {
  'Like New': 1.00,
  'Excellent': 0.93,
  'Good': 0.83,
  'Fair': 0.68,
};

const double _kExchangeBonus = 1.08;
const double _kBandLow = 0.88;
const double _kBandHigh = 1.04;
const int _kFloorPrice = 300;

double _brandRetention(String brand) {
  switch (brand) {
    case 'Apple':
      return 1.25;
    case 'Samsung':
      return 1.0;
    case 'OnePlus':
      return 0.97;
    case 'Google':
      return 0.95;
    case 'Nothing':
      return 0.92;
    default:
      return 0.88;
  }
}

int _roundDown(double v) {
  final step = v < 10000 ? 100 : 500;
  return (v / step).floor() * step;
}

int _roundUp(double v) {
  final step = v < 10000 ? 100 : 500;
  return (v / step).ceil() * step;
}

/// Returns null when [storageGb] is not one of the model's variants or
/// [grade] is unknown — the caller should then ask for a manual quote.
PhoneValuation? estimateUsedPhone({
  required String brand,
  required UsedPhoneModel model,
  required int storageGb,
  required String grade,
  Set<PhoneIssue> issues = const {},
  Set<PhoneAccessory> accessories = const {},
  DateTime? now,
}) {
  final tier = model.storages.indexOf(storageGb);
  final condition = kConditionFactor[grade];
  if (tier < 0 || condition == null) return null;

  final age = ((now ?? DateTime.now()).year - model.launchYear).clamp(0, 99);
  final retention =
      age < _kAgeRetention.length ? _kAgeRetention[age] : _kOldestRetention;

  var value = model.launchPrice.toDouble();
  for (var i = 0; i < tier; i++) {
    value *= 1.10;
  }
  value *= retention * _brandRetention(brand) * condition;
  for (final issue in issues) {
    value *= issue.factor;
  }
  for (final extra in accessories) {
    value *= extra.factor;
  }

  int low(double v) => _roundDown(v * _kBandLow).clamp(_kFloorPrice, 1 << 30);
  int high(double v) {
    final h = _roundUp(v * _kBandHigh);
    return h < low(v) ? low(v) : h;
  }

  final exchange = value * _kExchangeBonus;
  return PhoneValuation(
    minPrice: low(value),
    maxPrice: high(value),
    exchangeMin: low(exchange),
    exchangeMax: high(exchange),
  );
}

/// Popular models in the Erode market. Launch prices are Indian MRP at
/// launch for the base storage; update this list as new models arrive.
const Map<String, List<UsedPhoneModel>> kUsedPhoneCatalog = {
  'Apple': [
    UsedPhoneModel('iPhone 16', 2024, 79900, [128, 256, 512]),
    UsedPhoneModel('iPhone 15 Pro', 2023, 134900, [128, 256, 512]),
    UsedPhoneModel('iPhone 15', 2023, 79900, [128, 256, 512]),
    UsedPhoneModel('iPhone 14 Pro', 2022, 129900, [128, 256, 512]),
    UsedPhoneModel('iPhone 14', 2022, 79900, [128, 256, 512]),
    UsedPhoneModel('iPhone 13 Pro', 2021, 119900, [128, 256, 512]),
    UsedPhoneModel('iPhone 13', 2021, 79900, [128, 256, 512]),
    UsedPhoneModel('iPhone SE (2022)', 2022, 43900, [64, 128, 256]),
    UsedPhoneModel('iPhone 12 Pro', 2020, 119900, [128, 256, 512]),
    UsedPhoneModel('iPhone 12', 2020, 79900, [64, 128, 256]),
    UsedPhoneModel('iPhone 11', 2019, 64900, [64, 128, 256]),
  ],
  'Samsung': [
    UsedPhoneModel('Galaxy S24', 2024, 79999, [128, 256, 512]),
    UsedPhoneModel('Galaxy S23', 2023, 74999, [128, 256]),
    UsedPhoneModel('Galaxy S23 FE', 2023, 59999, [128, 256]),
    UsedPhoneModel('Galaxy S22', 2022, 72999, [128, 256]),
    UsedPhoneModel('Galaxy S21 FE', 2022, 54999, [128, 256]),
    UsedPhoneModel('Galaxy A55 5G', 2024, 39999, [128, 256]),
    UsedPhoneModel('Galaxy A35 5G', 2024, 30999, [128, 256]),
    UsedPhoneModel('Galaxy A15 5G', 2024, 19499, [128, 256]),
    UsedPhoneModel('Galaxy A54 5G', 2023, 38999, [128, 256]),
    UsedPhoneModel('Galaxy A34 5G', 2023, 30999, [128, 256]),
    UsedPhoneModel('Galaxy A14 5G', 2023, 16499, [64, 128]),
    UsedPhoneModel('Galaxy M34 5G', 2023, 18999, [128]),
    UsedPhoneModel('Galaxy M14 5G', 2023, 13490, [64, 128]),
  ],
  'OnePlus': [
    UsedPhoneModel('OnePlus 12', 2024, 64999, [256, 512]),
    UsedPhoneModel('OnePlus 11', 2023, 56999, [128, 256]),
    UsedPhoneModel('OnePlus 10R', 2022, 38999, [128, 256]),
    UsedPhoneModel('OnePlus 9', 2021, 49999, [128, 256]),
    UsedPhoneModel('Nord CE 4', 2024, 24999, [128, 256]),
    UsedPhoneModel('Nord 3', 2023, 33999, [128, 256]),
    UsedPhoneModel('Nord CE 3', 2023, 26999, [128, 256]),
    UsedPhoneModel('Nord CE 3 Lite', 2023, 19999, [128, 256]),
    UsedPhoneModel('Nord CE 2', 2022, 23999, [128]),
  ],
  'Redmi / Xiaomi / Poco': [
    UsedPhoneModel('Redmi Note 13 Pro', 2024, 25999, [128, 256]),
    UsedPhoneModel('Redmi Note 13 5G', 2024, 17999, [128, 256]),
    UsedPhoneModel('Poco X6', 2024, 21999, [256, 512]),
    UsedPhoneModel('Redmi Note 12 Pro', 2023, 24999, [128, 256]),
    UsedPhoneModel('Redmi Note 12', 2023, 14999, [64, 128]),
    UsedPhoneModel('Redmi 12 5G', 2023, 11999, [64, 128, 256]),
    UsedPhoneModel('Redmi 13C', 2023, 7999, [64, 128]),
    UsedPhoneModel('Poco X5 Pro', 2023, 22999, [128, 256]),
    UsedPhoneModel('Redmi Note 11', 2022, 13499, [64, 128]),
  ],
  'Vivo / iQOO': [
    UsedPhoneModel('Vivo Y28', 2024, 13999, [128]),
    UsedPhoneModel('iQOO Z9', 2024, 19999, [128, 256]),
    UsedPhoneModel('Vivo V29', 2023, 32999, [128, 256]),
    UsedPhoneModel('Vivo V27', 2023, 32999, [128, 256]),
    UsedPhoneModel('Vivo T2', 2023, 18999, [128]),
    UsedPhoneModel('Vivo Y56', 2023, 19999, [128]),
    UsedPhoneModel('iQOO Neo 7', 2023, 29999, [128, 256]),
    UsedPhoneModel('iQOO Z7', 2023, 18999, [128]),
  ],
  'Oppo / Realme': [
    UsedPhoneModel('Oppo Reno 11', 2024, 29999, [128, 256]),
    UsedPhoneModel('Oppo F25 Pro', 2024, 23999, [128, 256]),
    UsedPhoneModel('Realme 12 Pro', 2024, 25999, [128, 256]),
    UsedPhoneModel('Oppo Reno 10', 2023, 32999, [256]),
    UsedPhoneModel('Oppo A78', 2023, 18999, [128]),
    UsedPhoneModel('Realme 11 Pro', 2023, 23999, [128, 256]),
    UsedPhoneModel('Realme Narzo 60', 2023, 17999, [128, 256]),
    UsedPhoneModel('Realme C55', 2023, 10999, [64, 128]),
    UsedPhoneModel('Oppo Reno 8', 2022, 29999, [128, 256]),
    UsedPhoneModel('Realme 10 Pro', 2022, 18999, [128, 256]),
  ],
  'Google': [
    UsedPhoneModel('Pixel 8', 2023, 75999, [128, 256]),
    UsedPhoneModel('Pixel 7a', 2023, 43999, [128]),
    UsedPhoneModel('Pixel 7', 2022, 59999, [128]),
    UsedPhoneModel('Pixel 6a', 2022, 43999, [128]),
  ],
  'Nothing': [
    UsedPhoneModel('Phone (2a)', 2024, 23999, [128, 256]),
    UsedPhoneModel('Phone (2)', 2023, 44999, [128, 256, 512]),
    UsedPhoneModel('Phone (1)', 2022, 32999, [128, 256]),
  ],
  'Motorola': [
    UsedPhoneModel('Edge 50 Fusion', 2024, 22999, [128, 256]),
    UsedPhoneModel('Edge 40', 2023, 29999, [256]),
    UsedPhoneModel('Moto G54 5G', 2023, 15999, [128, 256]),
  ],
};

String formatRupees(int v) {
  final s = v.toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}
