import 'package:flutter/foundation.dart';
import 'package:surplus_share/core/permission/app_role.dart';

/// User summary managed by an Admin in Role Management (`GET /users` and
/// `PATCH /users/:id/role`).
@immutable
class ManagedUser {
  const new({
    required this.id,
    required this.displayName,
    required this.email,
    required this.role,
    this.kycStatus = KycStatus.unverified,
  });

  factory fromJson(Map<String, dynamic> json) {
    final rawId = json['id'] ?? json['userId'] ?? json['user_id'] ?? '';
    final rawName =
        json['name'] ?? json['displayName'] ?? json['display_name'] ?? '';
    final rawEmail = json['email'] ?? '';
    final role = AppRole.fromBackendValue(json['role']);
    final rawKyc = json['kycStatus'] ?? json['kyc_status'];
    final kycStatus = rawKyc != null
        ? KycStatus.fromBackendValue(rawKyc)
        : (role == AppRole.consumer
              ? KycStatus.unverified
              : KycStatus.approved);

    return ManagedUser(
      id: rawId is String ? rawId.trim() : '$rawId',
      displayName: rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : (rawEmail is String ? rawEmail.trim() : 'Pengguna'),
      email: rawEmail is String ? rawEmail.trim() : '',
      role: role,
      kycStatus: kycStatus,
    );
  }

  final String id;
  final String displayName;
  final String email;
  final AppRole role;
  final KycStatus kycStatus;

  ManagedUser copyWith({
    String? displayName,
    String? email,
    AppRole? role,
    KycStatus? kycStatus,
  }) {
    return ManagedUser(
      id: id,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      role: role ?? this.role,
      kycStatus: kycStatus ?? this.kycStatus,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ManagedUser &&
        other.id == id &&
        other.displayName == displayName &&
        other.email == email &&
        other.role == role &&
        other.kycStatus == kycStatus;
  }

  @override
  int get hashCode => Object.hash(id, displayName, email, role, kycStatus);
}
