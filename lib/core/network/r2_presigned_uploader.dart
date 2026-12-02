import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';

/// Shared 2-step Cloudflare R2 presigned upload helper:
/// 1. `POST presignEndpoint` with `{ "mimeType": mimeType }` using [apiDio]
/// 2. `PUT uploadUrl` with raw `bytes` using [uploadDio] (no Bearer header)
class R2PresignedUploader {
  const new({required this.apiDio, required this.uploadDio});

  static const int defaultMaxBytes = 5 * 1024 * 1024;

  final Dio apiDio;
  final Dio uploadDio;

  Future<String> upload({
    required String presignEndpoint,
    required String mimeType,
    required Uint8List bytes,
    int maxBytes = defaultMaxBytes,
  }) async {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw FormatException(
        'Ukuran file tidak valid (maksimal '
        '${(maxBytes / (1024 * 1024)).toStringAsFixed(0)} MB).',
      );
    }

    final presignResponse = await apiDio.post<dynamic>(
      presignEndpoint,
      data: <String, dynamic>{'mimeType': mimeType},
    );
    final map = ApiResponseParser.unwrapMap(presignResponse.data);
    final rawKey = map['key'];
    final rawUploadUrl = map['uploadUrl'];
    final key = rawKey is String ? rawKey.trim() : null;
    final uploadUrl = rawUploadUrl is String ? rawUploadUrl.trim() : null;
    final uploadUri = uploadUrl == null ? null : Uri.tryParse(uploadUrl);
    if (key == null ||
        key.isEmpty ||
        uploadUri == null ||
        uploadUri.scheme.toLowerCase() != 'https' ||
        uploadUri.host.isEmpty) {
      throw const FormatException(
        'Respons presign R2 tidak valid atau bukan HTTPS.',
      );
    }

    await uploadDio.put<dynamic>(
      uploadUri.toString(),
      data: Stream.fromIterable(<List<int>>[bytes]),
      options: Options(
        sendTimeout: const Duration(seconds: 60),
        receiveTimeout: const Duration(seconds: 60),
        headers: <String, dynamic>{
          Headers.contentTypeHeader: mimeType,
          Headers.contentLengthHeader: bytes.length,
        },
      ),
    );
    return key;
  }
}
