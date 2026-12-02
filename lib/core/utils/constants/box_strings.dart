abstract final class HiveBoxes {
  static const settingsBox = 'settingsBox';
  static const cacheBox = 'cacheBox';
}

abstract final class HiveKeys {
  static const themeMode = 'themeMode';
}

abstract final class CacheKeys {
  // User-scoped keys prevent cross-account cache leakage.
  static String lastLocationFor(String userId) => 'cache_last_location_$userId';
  static String listingsSnapshotFor(String userId) =>
      'cache_listings_snapshot_$userId';
  static String favoritePartnersFor(String userId) =>
      'cache_favorite_partners_$userId';
  static String notificationRadiusFor(String userId) =>
      'cache_notification_radius_km_$userId';
  static String foodSafetyFilterFor(String userId) =>
      'cache_food_safety_filter_$userId';
  static String dailyQuotaFor(String userId) =>
      'cache_daily_quota_snapshot_$userId';
  static String pinnedLocationFor(String userId) =>
      'cache_pinned_location_$userId';
  static String listingTemplatesFor(String userId) =>
      'cache_listing_templates_$userId';
  static String displayNameOverrideFor(String userId) =>
      'cache_display_name_$userId';
  static String halalCertificateFor(String userId) =>
      'cache_halal_certificate_$userId';
}
