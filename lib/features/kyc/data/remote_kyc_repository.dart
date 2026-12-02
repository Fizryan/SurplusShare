import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/permission/app_role.dart';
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
      KycApplication? app;
      if (raw is Map && raw.containsKey('items')) {
        final list = ApiResponseParser.unwrapList(raw);
        if (list.isEmpty) return right(null);
        app = KycApplication.fromJson(list.first);
      } else {
        final map = ApiResponseParser.unwrapNullableMap(raw);
        app = map == null ? null : KycApplication.fromJson(map);
      }
      if (app == null) return right(null);
      return right(await _hydrateDocuments(app));
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return right(null);
      return left(_mapError(e));
    } on Object {
      return left(
        const KycValidationFailure(
          'Gagal memproses data verifikasi KYC. Silakan coba lagi.',
        ),
      );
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
      final parsed = [
        for (final json in rawList) KycApplication.fromJson(json),
      ];
      final hydrated = await Future.wait([
        for (final app in parsed) _hydrateDocuments(app),
      ]);
      return right(List<KycApplication>.unmodifiable(hydrated));
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const KycValidationFailure(
          'Gagal memproses data verifikasi KYC. Silakan coba lagi.',
        ),
      );
    }
  }

  @override
  Future<Either<KycFailure, KycApplication>> submitApplication(
    SubmitKycInput input,
  ) async {
    try {
      KycApplication created;
      try {
        final response = await _dio.post<dynamic>(
          ApiEndpoints.kyc,
          data: <String, dynamic>{
            'requestedRole': input.requestedRole.backendValue,
          },
        );
        created = KycApplication.fromJson(
          ApiResponseParser.unwrapMap(response.data),
        );
      } on DioException catch (e) {
        if (e.response?.statusCode != 409) rethrow;
        // Recover from partial submission where POST /kyc succeeded previously
        // but a document registration call failed.
        final existing = await getApplicationForUser(input.userId);
        final recovered = existing.fold((_) => null, (app) => app);
        if (recovered == null || recovered.status != KycStatus.pending) {
          rethrow;
        }
        created = recovered;
      }

      final existingKeys = <String>{
        for (final existingDoc in created.documents)
          (existingDoc.r2Key ?? existingDoc.filePath).trim(),
      };
      final pendingDocs = [
        for (final doc in input.documents)
          if ((doc.r2Key ?? doc.filePath).trim().startsWith('kyc/') &&
              !existingKeys.contains((doc.r2Key ?? doc.filePath).trim()))
            doc,
      ];
      final uploadedDocs = await Future.wait([
        for (final doc in pendingDocs)
          _dio
              .post<dynamic>(
                ApiEndpoints.kycDocuments(created.id),
                data: <String, dynamic>{
                  'docType': doc.type.apiValue,
                  'r2Key': (doc.r2Key ?? doc.filePath).trim(),
                  'mimeType': doc.mimeType,
                  'sizeBytes': doc.fileSizeBytes,
                },
              )
              .then(
                (resp) => KycDocument.fromJson(
                  ApiResponseParser.unwrapMap(resp.data),
                ),
              ),
      ]);
      final registeredDocs = <KycDocument>[
        ...created.documents,
        ...uploadedDocs,
      ];

      return right(
        registeredDocs.isEmpty
            ? created
            : created.copyWith(
                documents: List<KycDocument>.unmodifiable(registeredDocs),
              ),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const KycValidationFailure(
          'Gagal memproses data verifikasi KYC. Silakan coba lagi.',
        ),
      );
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
    } on Object {
      return left(
        const KycValidationFailure(
          'Gagal memproses data verifikasi KYC. Silakan coba lagi.',
        ),
      );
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
    } on Object {
      return left(
        const KycValidationFailure(
          'Gagal memproses data verifikasi KYC. Silakan coba lagi.',
        ),
      );
    }
  }

  Future<KycApplication> _hydrateDocuments(KycApplication app) async {
    if (app.id.trim().isEmpty) return app;
    try {
      final resp = await _dio.get<dynamic>(ApiEndpoints.kycDocuments(app.id));
      final docs = [
        for (final json in ApiResponseParser.unwrapList(resp.data))
          KycDocument.fromJson(json),
      ];
      if (docs.isEmpty) return app;
      return app.copyWith(documents: List<KycDocument>.unmodifiable(docs));
    } on Object {
      // Fail-soft so a single document fetch failure never blocks the queue.
      return app;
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
    } on Object {
      return left(
        const KycValidationFailure(
          'Gagal memproses data verifikasi KYC. Silakan coba lagi.',
        ),
      );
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
