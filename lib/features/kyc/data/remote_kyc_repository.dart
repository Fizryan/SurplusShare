import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/features/kyc/data/kyc_repository.dart';
import 'package:surplus_share/features/kyc/domain/models/daily_donation_quota.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_application.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_document.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_failure.dart';
import 'package:surplus_share/features/kyc/domain/models/submit_kyc_input.dart';

class RemoteKycRepository implements KycRepository {
  const new({required this._dio});

  final Dio _dio;

  @override
  Future<Either<KycFailure, KycApplication?>> getApplicationForUser(
    String userId,
  ) async {
    try {
      final response = await _dio.get<dynamic>(ApiEndpoints.myKyc);
      final raw = response.data;
      if (raw is Map && raw.containsKey('items')) {
        final list = ApiResponseParser.unwrapList(raw);
        if (list.isEmpty) return right(null);
        return right(KycApplication.fromJson(list.first));
      }
      final map = ApiResponseParser.unwrapNullableMap(raw);
      return right(map == null ? null : KycApplication.fromJson(map));
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return right(null);
      return left(_mapError(e));
    } on Object catch (e) {
      return left(KycValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<KycFailure, List<KycApplication>>>
  getPendingApplications() async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.kyc,
        queryParameters: const <String, dynamic>{'status': 'pending'},
      );
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<KycApplication>.unmodifiable([
          for (final json in rawList) KycApplication.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(KycValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<KycFailure, KycApplication>> submitApplication(
    SubmitKycInput input,
  ) async {
    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.kyc,
        data: <String, dynamic>{'requestedRole': input.requestedRole.name},
      );
      final created = KycApplication.fromJson(
        ApiResponseParser.unwrapMap(response.data),
      );

      final registeredDocs = <KycDocument>[];
      for (final doc in input.documents) {
        final r2Key = (doc.r2Key ?? doc.filePath).trim();
        if (r2Key.startsWith('kyc/')) {
          final docResp = await _dio.post<dynamic>(
            ApiEndpoints.kycDocuments(created.id),
            data: <String, dynamic>{
              'docType': doc.type.apiValue,
              'r2Key': r2Key,
              'mimeType': doc.mimeType,
              'sizeBytes': doc.fileSizeBytes,
            },
          );
          registeredDocs.add(
            KycDocument.fromJson(ApiResponseParser.unwrapMap(docResp.data)),
          );
        }
      }

      return right(
        registeredDocs.isEmpty
            ? created
            : created.copyWith(
                documents: List<KycDocument>.unmodifiable(registeredDocs),
              ),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(KycValidationFailure(e.toString()));
    }
  }

  Future<Either<KycFailure, List<KycDocument>>> getDocuments(
    String applicationId,
  ) async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.kycDocuments(applicationId),
      );
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<KycDocument>.unmodifiable([
          for (final json in rawList) KycDocument.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(KycValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<KycFailure, KycApplication>> approveApplication({
    required String applicationId,
    required String reviewerId,
    required int dailyQuota,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.approveKyc(applicationId),
      );
      return right(
        KycApplication.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(KycValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<KycFailure, KycApplication>> rejectApplication({
    required String applicationId,
    required String reviewerId,
    required String reason,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.rejectKyc(applicationId),
        data: <String, dynamic>{'reason': reason},
      );
      return right(
        KycApplication.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(KycValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<KycFailure, DailyDonationQuota>> getDailyQuota(
    String userId,
  ) async {
    try {
      final response = await _dio.get<dynamic>(ApiEndpoints.myDailyQuota);
      return right(
        DailyDonationQuota.fromJson(
          ApiResponseParser.unwrapMap(response.data),
          fallbackUserId: userId,
        ),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(KycValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<KycFailure, DailyDonationQuota>> consumeDailyQuota({
    required String userId,
    required int quantity,
  }) async {
    // Quota consumption is performed atomically by POST /reservations.
    return left(
      const KycValidationFailure(
        'Pengurangan kuota dilakukan otomatis saat reservasi donasi.',
      ),
    );
  }

  @override
  Future<Either<KycFailure, DailyDonationQuota>> refundDailyQuota({
    required String userId,
    required int quantity,
  }) async {
    // Quota refund is performed atomically on reservation cancel/expiry.
    return left(
      const KycValidationFailure(
        'Pengembalian kuota dilakukan otomatis saat pembatalan donasi.',
      ),
    );
  }

  KycFailure _mapError(DioException e) {
    final status = e.response?.statusCode;
    final code = ApiResponseParser.extractErrorCode(e);
    final message = ApiResponseParser.extractErrorMessage(
      e,
      'Gagal memproses permintaan KYC.',
    );

    if (status == 401 || status == 403) {
      return KycPermissionDeniedFailure(message);
    }
    if (status == 404) return KycNotFoundFailure(message);
    if (status == 409 || code == 'KYC_ALREADY_SUBMITTED') {
      return KycAlreadySubmittedFailure(message);
    }
    return KycValidationFailure(message);
  }
}
