/// Central permission policy shared by all four Android app flavors.
///
/// This is deliberately separate from the Android manifest. A manifest entry
/// only declares a capability; this policy controls when the app explains and
/// requests it, and what the app can still do when the user declines.
enum AppFlavor { customer, hero, seller, admin }

enum AppCapability {
  microphone,
  camera,
  foregroundLocation,
  notifications,
  contacts,
  phoneCalls,
  accessibility,
  overlay,
  exactAlarms,
}

class AppPermissionPolicyEntry {
  const AppPermissionPolicyEntry({
    required this.capability,
    required this.feature,
    required this.title,
    required this.rationale,
    required this.deniedFallback,
    this.playStoreRestricted = false,
  });

  final AppCapability capability;
  final String feature;
  final String title;
  final String rationale;
  final String deniedFallback;
  final bool playStoreRestricted;
}

class AppPermissionPolicy {
  AppPermissionPolicy._();

  static const Map<AppFlavor, List<AppPermissionPolicyEntry>> entries = {
    AppFlavor.customer: [
      _microphone,
      _camera,
      _location,
      _notifications,
    ],
    AppFlavor.hero: [
      _microphone,
      _camera,
      _location,
      _notifications,
    ],
    AppFlavor.seller: [
      _camera,
      _location,
      _notifications,
    ],
    AppFlavor.admin: [
      _microphone,
      _camera,
      _notifications,
      _contacts,
      _phoneCalls,
      _accessibility,
      _overlay,
      _exactAlarms,
    ],
  };

  static List<AppPermissionPolicyEntry> forFlavor(AppFlavor flavor) =>
      List.unmodifiable(entries[flavor] ?? const []);

  static const _microphone = AppPermissionPolicyEntry(
    capability: AppCapability.microphone,
    feature: 'Voice input',
    title: 'Allow microphone access?',
    rationale:
        'The microphone is used only while you are giving Chitti a voice command.',
    deniedFallback: 'You can continue using typed commands.',
  );
  static const _camera = AppPermissionPolicyEntry(
    capability: AppCapability.camera,
    feature: 'Scan and camera tools',
    title: 'Allow camera access?',
    rationale: 'The camera is used only for the scan or photo you start.',
    deniedFallback: 'You can continue without taking a photo.',
  );
  static const _location = AppPermissionPolicyEntry(
    capability: AppCapability.foregroundLocation,
    feature: 'Maps and nearby services',
    title: 'Allow location access?',
    rationale:
        'Location is used while this feature is active to show your position and nearby services.',
    deniedFallback: 'You can enter a location manually.',
  );
  static const _notifications = AppPermissionPolicyEntry(
    capability: AppCapability.notifications,
    feature: 'Alerts and reminders',
    title: 'Allow notifications?',
    rationale: 'Notifications show new requests, alerts, and reminders.',
    deniedFallback: 'You can check updates inside the app.',
  );
  static const _contacts = AppPermissionPolicyEntry(
    capability: AppCapability.contacts,
    feature: 'Contact lookup',
    title: 'Allow contacts access?',
    rationale: 'Contacts are used only to find a number you choose to call.',
    deniedFallback: 'You can type the phone number manually.',
    playStoreRestricted: true,
  );
  static const _phoneCalls = AppPermissionPolicyEntry(
    capability: AppCapability.phoneCalls,
    feature: 'Phone assistant',
    title: 'Allow phone access?',
    rationale:
        'Phone access is used only for calls you explicitly start or answer.',
    deniedFallback: 'You can use the system Phone app.',
    playStoreRestricted: true,
  );
  static const _accessibility = AppPermissionPolicyEntry(
    capability: AppCapability.accessibility,
    feature: 'Chitti screen control',
    title: 'Enable Chitti screen access?',
    rationale:
        'Chitti uses accessibility only to read the visible screen and perform actions after your command and confirmation.',
    deniedFallback: 'Chitti remains available for chat and typed commands.',
    playStoreRestricted: true,
  );
  static const _overlay = AppPermissionPolicyEntry(
    capability: AppCapability.overlay,
    feature: 'Floating Chitti bubble',
    title: 'Allow display over other apps?',
    rationale:
        'This keeps the Chitti bubble available while you use another app.',
    deniedFallback: 'Open Chitti from inside the app.',
  );
  static const _exactAlarms = AppPermissionPolicyEntry(
    capability: AppCapability.exactAlarms,
    feature: 'Exact reminders',
    title: 'Allow exact reminders?',
    rationale:
        'Exact alarms are used only for reminders you explicitly schedule.',
    deniedFallback: 'Reminders may be delivered later by the system.',
    playStoreRestricted: true,
  );
}
