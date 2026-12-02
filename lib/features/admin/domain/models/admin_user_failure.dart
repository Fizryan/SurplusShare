import 'package:flutter/foundation.dart';

@immutable
sealed class AdminUserFailure {
  const new(this.message);
  final String message;
}

final class AdminUserPermissionDeniedFailure extends AdminUserFailure {
  const new([
    super.message = 'Hanya Admin yang dapat mengelola peran pengguna.',
  ]);
}

final class AdminUserSelfDemotionFailure extends AdminUserFailure {
  const new([super.message = 'Admin tidak dapat menurunkan perannya sendiri.']);
}

final class AdminUserNotFoundFailure extends AdminUserFailure {
  const new([super.message = 'Pengguna tidak ditemukan.']);
}

final class AdminUserNetworkFailure extends AdminUserFailure {
  const new([super.message = 'Gagal memproses perubahan peran pengguna.']);
}
