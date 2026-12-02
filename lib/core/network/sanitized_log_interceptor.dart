import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:logger/logger.dart';

/// Debug-only HTTP logger that redacts Authorization headers, tokens, PINs,
/// and sensitive PII from JSON and multipart payloads.
class SanitizedLogInterceptor extends Interceptor {
  new(this._logger);

  static const _redacted = '[REDACTED]';
  static const Set<String> _sensitiveKeys = {
    'authorization',
    'cookie',
    'set-cookie',
    'x-api-key',
    'password',
    'access_token',
    'refresh_token',
    'accesstoken',
    'refreshtoken',
    'session_token',
    'sessiontoken',
    'id_token',
    'idtoken',
    'google_id',
    'googleid',
    'pickup_pin',
    'pickuppin',
    'delivery_pin',
    'deliverypin',
    'contact_phone',
    'contactphone',
    'registration_number',
    'registrationnumber',
    'pin',
    'token',
    'secret',
    'signature',
    'sig',
    'uploadurl',
    'upload_url',
    'downloadurl',
    'download_url',
    'x-amz-signature',
    'x-amz-credential',
    'x-amz-security-token',
  };

  final Logger _logger;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final safeHeaders = sanitize(options.headers);
    final safeBody = sanitize(options.data);
    _logger.d(
      '[HTTP -->] ${options.method} ${sanitizeUri(options.uri)}\n'
      'Headers: $safeHeaders\n'
      'Body: $safeBody',
    );
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final safeBody = sanitize(response.data);
    _logger.d(
      '[HTTP <--] ${response.statusCode} '
      '${sanitizeUri(response.requestOptions.uri)}\n'
      'Body: $safeBody',
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final safeBody = sanitize(err.response?.data);
    _logger.w(
      '[HTTP ERR] ${err.response?.statusCode ?? err.type.name} '
      '${sanitizeUri(err.requestOptions.uri)}\n'
      'Body: $safeBody',
    );
    handler.next(err);
  }

  /// Redacts sensitive query parameters (such as R2 presigned URL signatures)
  /// before printing a request URI in debug logs.
  static String sanitizeUri(Uri uri) {
    if (uri.queryParameters.isEmpty) return uri.toString();
    final safeParams = <String, String>{
      for (final entry in uri.queryParameters.entries)
        entry.key: _sensitiveKeys.contains(entry.key.toLowerCase())
            ? _redacted
            : entry.value,
    };
    return uri.replace(queryParameters: safeParams).toString();
  }

  /// Recursively redacts sensitive keys from maps, lists, and multipart data.
  static Object? sanitize(Object? value) {
    if (value is FormData) {
      return <String, Object?>{
        'fields': <String, Object?>{
          for (final entry in value.fields)
            entry.key: _sensitiveKeys.contains(entry.key.toLowerCase())
                ? _redacted
                : entry.value,
        },
        'files': [for (final f in value.files) '${f.key}:[BINARY]'],
      };
    }
    if (value is Map) {
      return value.map<Object?, Object?>((key, val) {
        final keyStr = key?.toString().toLowerCase() ?? '';
        if (_sensitiveKeys.contains(keyStr)) {
          return MapEntry(key, _redacted);
        }
        return MapEntry(key, sanitize(val));
      });
    }
    if (value is Uint8List) {
      return '<binary ${value.length} bytes>';
    }
    if (value is List<int> && value.length > 64) {
      return '<binary ${value.length} bytes>';
    }
    if (value is String &&
        (value.startsWith('https://') || value.startsWith('http://')) &&
        value.contains('?')) {
      final parsed = Uri.tryParse(value);
      if (parsed != null && parsed.queryParameters.isNotEmpty) {
        return sanitizeUri(parsed);
      }
    }
    if (value is List) {
      return value.map<Object?>(sanitize).toList(growable: false);
    }
    return value;
  }
}
