import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/features/listing/domain/models/listing_template.dart';

/// Remote repository for `/api/v1/listing-templates`.
class RemoteListingTemplateRepository {
  const new({required this._dio});

  final Dio _dio;

  Future<Either<String, List<ListingTemplate>>> fetchTemplates() async {
    try {
      final response = await _dio.get<dynamic>(ApiEndpoints.listingTemplates);
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<ListingTemplate>.unmodifiable([
          for (final json in rawList) ListingTemplate.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat template stok dari server.',
        ),
      );
    } on Object {
      return left('Gagal memproses daftar template stok.');
    }
  }

  Future<Either<String, ListingTemplate>> createTemplate(
    ListingTemplate template,
  ) async {
    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.listingTemplates,
        data: template.toCreateRequestJson(),
      );
      return right(
        ListingTemplate.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal menyimpan template stok ke server.',
        ),
      );
    } on Object {
      return left('Gagal memproses respons penyimpanan template.');
    }
  }

  Future<Either<String, Unit>> deleteTemplate(String id) async {
    try {
      await _dio.delete<dynamic>(ApiEndpoints.listingTemplateById(id));
      return right(unit);
    } on DioException catch (e) {
      return left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal menghapus template stok di server.',
        ),
      );
    } on Object {
      return left('Gagal memproses penghapusan template stok.');
    }
  }
}
