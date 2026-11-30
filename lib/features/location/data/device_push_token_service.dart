import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';

@immutable
class NotificationDevice {
  const new({
    required this.id,
    required this.token,
    required this.platform,
    this.createdAt,
  });

  factory fromJson(Map<String, dynamic> json) {
    final rawCreated = json['createdAt'] as String?;
    return NotificationDevice(
      id: json['id'] as String? ?? '',
      token: json['token'] as String? ?? '',
      platform: json['platform'] as String? ?? 'android',
      createdAt: rawCreated != null
          ? DateTime.tryParse(rawCreated)?.toUtc()
          : null,
    );
  }

  final String id;
  final String token;
  final String platform;
  final DateTime? createdAt;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NotificationDevice &&
        other.id == id &&
        other.token == token &&
        other.platform == platform &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(id, token, platform, createdAt);
}

/// Manages push notification device tokens, notification preferences, and
/// last-known location per Backend SPEC 2.4.10.
abstract interface class DevicePushTokenService {
  Future<Either<String, void>> registerToken({
    required String token,
    required String platform,
  });

  Future<Either<String, List<NotificationDevice>>> listDevices();

  Future<Either<String, void>> unregisterDevice(String deviceId);

  Future<Either<String, bool>> getPreference();

  Future<Either<String, bool>> updatePreference({required bool enabled});

  Future<Either<String, void>> updateLastKnownLocation({
    required double lat,
    required double lng,
  });
}

final class DemoDevicePushTokenService implements DevicePushTokenService {
  const new();

  @override
  Future<Either<String, void>> registerToken({
    required String token,
    required String platform,
  }) async {
    if (token.trim().isEmpty) {
      return const Left('Token perangkat tidak boleh kosong.');
    }
    if (platform.trim().isEmpty) {
      return const Left('Platform perangkat wajib diisi.');
    }
    return const Right(null);
  }

  @override
  Future<Either<String, List<NotificationDevice>>> listDevices() async {
    return const Right(<NotificationDevice>[]);
  }

  @override
  Future<Either<String, void>> unregisterDevice(String deviceId) async {
    return const Right(null);
  }

  @override
  Future<Either<String, bool>> getPreference() async {
    return const Right(true);
  }

  @override
  Future<Either<String, bool>> updatePreference({required bool enabled}) async {
    return Right(enabled);
  }

  @override
  Future<Either<String, void>> updateLastKnownLocation({
    required double lat,
    required double lng,
  }) async {
    return const Right(null);
  }
}

final class RemoteDevicePushTokenService implements DevicePushTokenService {
  const new(this._dio);

  final Dio _dio;

  @override
  Future<Either<String, void>> registerToken({
    required String token,
    required String platform,
  }) async {
    if (token.trim().isEmpty) {
      return const Left('Token perangkat tidak boleh kosong.');
    }
    if (platform.trim().isEmpty) {
      return const Left('Platform perangkat wajib diisi.');
    }
    try {
      await _dio.post<dynamic>(
        ApiEndpoints.notificationDevices,
        data: <String, dynamic>{
          'token': token.trim(),
          'platform': platform.trim().toLowerCase(),
        },
      );
      return const Right(null);
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal mendaftarkan token notifikasi.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, List<NotificationDevice>>> listDevices() async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.notificationDevices,
      );
      final rawList = ApiResponseParser.unwrapList(response.data);
      return Right(
        List<NotificationDevice>.unmodifiable([
          for (final item in rawList) NotificationDevice.fromJson(item),
        ]),
      );
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat daftar perangkat notifikasi.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, void>> unregisterDevice(String deviceId) async {
    try {
      await _dio.delete<dynamic>(ApiEndpoints.notificationDeviceById(deviceId));
      return const Right(null);
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal menghapus perangkat notifikasi.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, bool>> getPreference() async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.notificationPreference,
      );
      final map = ApiResponseParser.unwrapMap(response.data);
      return Right(map['enabled'] != false);
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat preferensi notifikasi.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, bool>> updatePreference({required bool enabled}) async {
    try {
      final response = await _dio.put<dynamic>(
        ApiEndpoints.notificationPreference,
        data: <String, dynamic>{'enabled': enabled},
      );
      final map = ApiResponseParser.unwrapMap(response.data);
      return Right(map['enabled'] == true);
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memperbarui preferensi notifikasi.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, void>> updateLastKnownLocation({
    required double lat,
    required double lng,
  }) async {
    try {
      await _dio.put<dynamic>(
        ApiEndpoints.lastKnownLocation,
        data: <String, dynamic>{'lat': lat, 'lng': lng},
      );
      return const Right(null);
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memperbarui lokasi terakhir.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }
}

final devicePushTokenServiceProvider = Provider<DevicePushTokenService>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return const DemoDevicePushTokenService();
  }
  return RemoteDevicePushTokenService(ref.watch(authenticatedDioProvider));
});
