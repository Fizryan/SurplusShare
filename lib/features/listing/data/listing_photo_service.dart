import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:fpdart/fpdart.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/network/r2_presigned_uploader.dart';
import 'package:surplus_share/features/listing/domain/models/listing_failure.dart';

const int _maxPhotoBytes = R2PresignedUploader.defaultMaxBytes;
const Set<String> _allowedPhotoExt = {'.jpg', '.jpeg', '.png', '.webp'};

/// Result of picking and uploading a listing photo:
/// [previewPathOrUrl] is safe to pass to `ListingPhotoView` (local file path or
/// HTTPS URL), while [imageKey] carries the Cloudflare R2 object key for
/// `POST /listings` & `PATCH /listings/:id`.
@immutable
class UploadedPhotoResult {
  const new({required this.previewPathOrUrl, this.imageKey});

  final String previewPathOrUrl;
  final String? imageKey;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UploadedPhotoResult &&
        other.previewPathOrUrl == previewPathOrUrl &&
        other.imageKey == imageKey;
  }

  @override
  int get hashCode => Object.hash(previewPathOrUrl, imageKey);
}

abstract interface class ListingPhotoService {
  Future<Either<ListingFailure, UploadedPhotoResult?>> pickAndUpload({
    bool fromCamera = false,
  });
}

class RemoteListingPhotoService implements ListingPhotoService {
  new({required Dio dio, required Dio uploadDio, ImagePicker? picker})
    : _uploader = R2PresignedUploader(apiDio: dio, uploadDio: uploadDio),
      _picker = picker ?? ImagePicker();

  final R2PresignedUploader _uploader;
  final ImagePicker _picker;

  @override
  Future<Either<ListingFailure, UploadedPhotoResult?>> pickAndUpload({
    bool fromCamera = false,
  }) async {
    final picked = await _pickValidatedPhoto(_picker, fromCamera: fromCamera);
    if (picked == null) return right(null);
    return await picked
        .fold<Future<Either<ListingFailure, UploadedPhotoResult?>>>(
          (failure) async => left(failure),
          (file) async {
            try {
              final mimeType = _mimeTypeForFile(file);
              final bytes = await file.readAsBytes();
              final key = await _uploader.upload(
                presignEndpoint: ApiEndpoints.presignListingImage,
                mimeType: mimeType,
                bytes: bytes,
              );
              return right(
                UploadedPhotoResult(previewPathOrUrl: file.path, imageKey: key),
              );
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

  static String _mimeTypeForFile(XFile file) {
    final nameOrPath = file.name.isNotEmpty ? file.name : file.path;
    return switch (p.extension(nameOrPath).toLowerCase()) {
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      _ => 'image/jpeg',
    };
  }
}

class DemoListingPhotoService implements ListingPhotoService {
  new({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<Either<ListingFailure, UploadedPhotoResult?>> pickAndUpload({
    bool fromCamera = false,
  }) async {
    final picked = await _pickValidatedPhoto(_picker, fromCamera: fromCamera);
    if (picked == null) return right(null);
    return picked.map(
      (file) => UploadedPhotoResult(previewPathOrUrl: file.path),
    );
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
