import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';

/// Shared 2-step Cloudflare R2 presigned upload helper:
/// 1. `POST presignEndpoint` with `{ "mimeType": mimeType }` using [apiDio]
/// 2. `PUT uploadUrl` with raw `bytes` using [uploadDio] (no Bearer header)
class R2PresignedUploader {
  const new({required this.apiDio, required this.uploadDio});

  final Dio apiDio;
  final Dio uploadDio;

  Future<String> upload({
    required String presignEndpoint,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final presignResponse = await apiDio.post<dynamic>(
      presignEndpoint,
      data: <String, dynamic>{'mimeType': mimeType},
    );
    final map = ApiResponseParser.unwrapMap(presignResponse.data);
    final key = (map['key'] as String?)?.trim();
    final uploadUrl = (map['uploadUrl'] as String?)?.trim();
    if (key == null || key.isEmpty || uploadUrl == null || uploadUrl.isEmpty) {
      throw const FormatException(
        'Respons presign R2 tidak valid dari server.',
      );
    }

    await uploadDio.put<dynamic>(
      uploadUrl,
      data: Stream.fromIterable(<List<int>>[bytes]),
      options: Options(
        headers: <String, dynamic>{
          Headers.contentTypeHeader: mimeType,
          Headers.contentLengthHeader: bytes.length,
        },
      ),
    );
    return key;
  }
}
