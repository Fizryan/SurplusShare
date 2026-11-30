import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';

@immutable
class BackendCsrSummary {
  const new({
    required this.donatedItems,
    required this.completedDistributions,
    this.from,
    this.to,
  });

  factory fromJson(Map<String, dynamic> json) {
    return BackendCsrSummary(
      from: json['from'] as String?,
      to: json['to'] as String?,
      donatedItems: (json['donatedItems'] as num?)?.toInt() ?? 0,
      completedDistributions:
          (json['completedDistributions'] as num?)?.toInt() ?? 0,
    );
  }

  final String? from;
  final String? to;
  final int donatedItems;
  final int completedDistributions;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BackendCsrSummary &&
        other.from == from &&
        other.to == to &&
        other.donatedItems == donatedItems &&
        other.completedDistributions == completedDistributions;
  }

  @override
  int get hashCode =>
      Object.hash(from, to, donatedItems, completedDistributions);
}

abstract interface class CsrReportRepository {
  Future<Either<String, BackendCsrSummary>> getReport({
    DateTime? from,
    DateTime? to,
  });

  Future<Either<String, Uint8List>> exportReportPdf({
    DateTime? from,
    DateTime? to,
  });
}

final class RemoteCsrReportRepository implements CsrReportRepository {
  const new(this._dio);

  final Dio _dio;

  @override
  Future<Either<String, BackendCsrSummary>> getReport({
    DateTime? from,
    DateTime? to,
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.csrReport,
        queryParameters: _buildQuery(from: from, to: to),
      );
      return Right(
        BackendCsrSummary.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat ringkasan laporan CSR.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, Uint8List>> exportReportPdf({
    DateTime? from,
    DateTime? to,
  }) async {
    try {
      final response = await _dio.get<List<int>>(
        ApiEndpoints.csrReportExport,
        queryParameters: _buildQuery(from: from, to: to),
        options: Options(responseType: ResponseType.bytes),
      );
      final data = response.data;
      if (data == null || data.isEmpty) {
        return const Left('File PDF laporan CSR kosong dari server.');
      }
      return Right(Uint8List.fromList(data));
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal mengunduh PDF laporan CSR.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  static Map<String, dynamic>? _buildQuery({DateTime? from, DateTime? to}) {
    final params = <String, dynamic>{
      if (from != null) 'from': AppFormatters.formatUtcIsoDate(from),
      if (to != null) 'to': AppFormatters.formatUtcIsoDate(to),
    };
    return params.isEmpty ? null : params;
  }
}

final csrReportRepositoryProvider = Provider<CsrReportRepository?>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) return null;
  return RemoteCsrReportRepository(ref.watch(authenticatedDioProvider));
});
