enum AppRole {
  consumer,
  verifiedRecipient,
  donorPartner,
  volunteer,
  admin;

  /// Wire value expected by the backend (`consumer` maps to `'user'`).
  String get backendValue => this == AppRole.consumer ? 'user' : name;

  /// Parses a backend role string (`'user'`, `'donorPartner'`,
  /// `'donor_partner'`, etc.) into [AppRole], defaulting to
  /// [AppRole.consumer].
  static AppRole fromBackendValue(Object? raw) {
    if (raw is! String) return AppRole.consumer;
    final normalized = raw.trim().replaceAll(RegExp('[_-]'), '').toLowerCase();
    if (normalized == 'user') return AppRole.consumer;
    for (final role in AppRole.values) {
      if (role.name.toLowerCase() == normalized) return role;
    }
    return AppRole.consumer;
  }
}

enum KycStatus {
  unverified,
  pending,
  approved,
  rejected;

  static KycStatus fromBackendValue(Object? raw) {
    if (raw is! String) return KycStatus.unverified;
    final normalized = raw.trim().replaceAll(RegExp('[_-]'), '').toLowerCase();
    for (final status in KycStatus.values) {
      if (status.name.toLowerCase() == normalized) return status;
    }
    return KycStatus.unverified;
  }
}
