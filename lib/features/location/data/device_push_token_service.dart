import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';

/// Registers a device push notification token (FCM / APNs) with the backend
/// so real-time radius alerts, distribution assignments, and H-30 reminders
/// can be delivered when Firebase is configured.
abstract interface class DevicePushTokenService {
  Future<Either<String, void>> registerToken({
    required String token,
    required String platform,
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
        ApiEndpoints.devicePushToken,
        data: {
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
}

final devicePushTokenServiceProvider = Provider<DevicePushTokenService>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return const DemoDevicePushTokenService();
  }
  return RemoteDevicePushTokenService(ref.watch(authenticatedDioProvider));
});
