enum MobileHubTab {
  newMobiles,
  usedMobiles,
  accessories,
  service,
  status;

  // Existing deep links use the original four-tab numbering.
  static MobileHubTab fromLegacyIndex(int index) => switch (index) {
        1 => usedMobiles,
        2 => service,
        3 => status,
        _ => newMobiles,
      };
}
