import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/features/listing/domain/models/listing_failure.dart';

const int _maxPhotoBytes = 5 * 1024 * 1024;
const Set<String> _allowedPhotoExt = {'.jpg', '.jpeg', '.png', '.webp'};

abstract interface class ListingPhotoService {
  Future<Either<ListingFailure, String?>> pickAndUpload({
    bool fromCamera = false,
  });
}

class RemoteListingPhotoService implements ListingPhotoService {
  new({required this._dio, ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final Dio _dio;
  final ImagePicker _picker;

  @override
  Future<Either<ListingFailure, String?>> pickAndUpload({
    bool fromCamera = false,
  }) async {
    final picked = await _pickValidatedPhoto(_picker, fromCamera: fromCamera);
    if (picked == null) return right(null);
    return await picked.fold<Future<Either<ListingFailure, String?>>>(
      (failure) async => left(failure),
      (file) async {
        try {
          final safeName = p.basename(file.path);
          final formData = FormData.fromMap(<String, dynamic>{
            'file': await MultipartFile.fromFile(file.path, filename: safeName),
          });
          final response = await _dio.post<dynamic>(
            ApiEndpoints.uploadListingPhoto,
            data: formData,
            options: Options(contentType: Headers.multipartFormDataContentType),
          );
          final data = ApiResponseParser.unwrapMap(response.data);
          final url = (data['image_url'] ?? data['url']) as String?;
          if (url == null || url.trim().isEmpty) {
            return left(
              const ListingValidationFailure('URL foto tidak valid.'),
            );
          }
          return right(url.trim());
        } on DioException catch (e) {
          return left(
            ListingValidationFailure(
              ApiResponseParser.extractErrorMessage(
                e,
                'Gagal mengunggah foto makanan.',
              ),
            ),
          );
        } on Object catch (e) {
          return left(ListingValidationFailure(e.toString()));
        }
      },
    );
  }
}

class DemoListingPhotoService implements ListingPhotoService {
  new({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<Either<ListingFailure, String?>> pickAndUpload({
    bool fromCamera = false,
  }) async {
    final picked = await _pickValidatedPhoto(_picker, fromCamera: fromCamera);
    if (picked == null) return right(null);
    return picked.map((file) => file.path);
  }
}

Future<Either<ListingFailure, XFile>?> _pickValidatedPhoto(
  ImagePicker picker, {
  required bool fromCamera,
}) async {
  try {
    final file = await picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 82,
      maxWidth: 1600,
    );
    if (file == null) return null;

    final nameOrPath = file.name.isNotEmpty ? file.name : file.path;
    final ext = p.extension(nameOrPath).toLowerCase();
    if (!_allowedPhotoExt.contains(ext)) {
      return left(
        const ListingValidationFailure(
          'Format foto harus JPG, PNG, atau WEBP.',
        ),
      );
    }
    final size = await file.length();
    if (size > _maxPhotoBytes) {
      return left(const ListingValidationFailure('Ukuran foto maksimal 5 MB.'));
    }
    return right(file);
  } on Object catch (e) {
    return left(ListingValidationFailure('Gagal memilih foto: $e'));
  }
}
