import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/features/distribution/data/distribution_repository.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_failure.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';

class RemoteDistributionRepository implements DistributionRepository {
  const new({required this._dio});

  final Dio _dio;

  @override
  Future<Either<DistributionFailure, List<DistributionTask>>> getTasks({
    AppRole? role,
  }) async {
    final endpoint = switch (role) {
      AppRole.donorPartner => ApiEndpoints.ownDistributions,
      AppRole.verifiedRecipient => ApiEndpoints.incomingDistributions,
      AppRole.volunteer ||
      AppRole.admin ||
      AppRole.consumer ||
      null => ApiEndpoints.myDistributions,
    };
    try {
      final response = await _dio.get<dynamic>(endpoint);
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<DistributionTask>.unmodifiable([
          for (final item in rawList) DistributionTask.fromJson(item),
        ]),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const DistributionValidationFailure(
          'Gagal memproses data distribusi. Silakan coba lagi.',
        ),
      );
    }
  }

  @override
  Future<Either<DistributionFailure, DistributionTask>> createTask(
    CreateDistributionInput input,
  ) {
    return _postSingle(
      ApiEndpoints.distributions,
      data: <String, dynamic>{
        'listingId': input.listingId,
        'recipientId': input.recipientId,
        'qty': input.portions,
      },
    );
  }

  @override
  Future<Either<DistributionFailure, DistributionTask>> acceptTask({
    required String taskId,
    required String volunteerId,
    required String volunteerName,
  }) {
    return _postSingle(ApiEndpoints.acceptDistribution(taskId));
  }

  @override
  Future<Either<DistributionFailure, DistributionTask>> markPickedUp({
    required String taskId,
    required String volunteerId,
    required String pin,
  }) {
    return _postSingle(ApiEndpoints.pickupDistribution(taskId));
  }

  @override
  Future<Either<DistributionFailure, DistributionTask>> markDelivered({
    required String taskId,
    required String volunteerId,
    required String pin,
  }) {
    return _postSingle(ApiEndpoints.deliverDistribution(taskId));
  }

  @override
  Future<Either<DistributionFailure, DistributionTask>> claimSelfPickup({
    required String taskId,
    required String recipientId,
    required String recipientName,
  }) async {
    // Self-pickup donations run through POST /reservations per Backend SPEC.
    return left(
      const DistributionValidationFailure(
        'Pengambilan sendiri donasi diproses melalui menu Reservasi.',
      ),
    );
  }

  @override
  Future<Either<DistributionFailure, DistributionTask>> completeSelfPickup({
    required String taskId,
    required String recipientId,
    required String pin,
  }) async {
    return left(
      const DistributionValidationFailure(
        'Pengambilan sendiri donasi diproses melalui menu Reservasi.',
      ),
    );
  }

  @override
  Future<Either<DistributionFailure, DistributionTask>> cancelTask({
    required String taskId,
  }) {
    return _postSingle(ApiEndpoints.cancelDistribution(taskId));
  }

  Future<Either<DistributionFailure, DistributionTask>> _postSingle(
    String path, {
    Map<String, dynamic>? data,
  }) async {
    try {
      final response = await _dio.post<dynamic>(path, data: data);
      return right(
        DistributionTask.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const DistributionValidationFailure(
          'Gagal memproses data distribusi. Silakan coba lagi.',
        ),
      );
    }
  }

  DistributionFailure _mapError(DioException e) {
    final status = e.response?.statusCode;
    final code = ApiResponseParser.extractErrorCode(e);
    final message = ApiResponseParser.extractErrorMessage(
      e,
      'Gagal memproses permintaan distribusi.',
    );

    if (status == 401 || status == 403) {
      return DistributionPermissionDeniedFailure(message);
    }
    if (status == 404 || code == 'DISTRIBUTION_NOT_FOUND') {
      return DistributionNotFoundFailure(message);
    }
    if (status == 423 || code == 'PIN_LOCKED') {
      return DistributionPinLockedFailure(message);
    }
    if (code == 'INVALID_PIN') {
      final raw = e.response?.data;
      final remaining = raw is Map && raw['remaining_attempts'] is num
          ? (raw['remaining_attempts'] as num).toInt()
          : 0;
      return InvalidDistributionPinFailure(
        remainingAttempts: remaining,
        message: message,
      );
    }
    if (status == 409 || code == 'INVALID_DISTRIBUTION_TRANSITION') {
      return InvalidDistributionTransitionFailure(message);
    }
    return DistributionValidationFailure(message);
  }
}
