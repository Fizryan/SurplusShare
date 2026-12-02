import 'dart:convert';

import 'package:dio/dio.dart';

/// Shared DRY utilities for parsing Backend SPEC envelopes
/// (`{ "items": [...], "total", "page", "limit" }`, flat JSON, and legacy
/// `{ "data": ... }`) and extracting backend error messages.
abstract final class ApiResponseParser {
  static String? nonEmptyString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static Map<String, dynamic> unwrapMap(Object? raw) {
    if (raw is! Map) {
      throw const FormatException('Respons server tidak berformat JSON objek.');
    }
    final map = Map<String, dynamic>.from(raw);
    final inner = map['data'];
    if (inner is Map) {
      return Map<String, dynamic>.from(inner);
    }
    return map;
  }

  static Map<String, dynamic>? unwrapNullableMap(Object? raw) {
    if (raw == null) return null;
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    if (map.containsKey('data')) {
      final inner = map['data'];
      if (inner == null) return null;
      if (inner is Map) return Map<String, dynamic>.from(inner);
      return null;
    }
    return map;
  }

  static List<Map<String, dynamic>> unwrapList(Object? raw) {
    final Object? source = raw is Map ? (raw['items'] ?? raw['data']) : raw;
    if (source is! List) return const <Map<String, dynamic>>[];
    return [
      for (final item in source.whereType<Map<dynamic, dynamic>>())
        Map<String, dynamic>.from(item),
    ];
  }

  static Map<dynamic, dynamic>? _asErrorMap(Object? raw) {
    if (raw is Map) return raw;
    if (raw is List<int> && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(utf8.decode(raw, allowMalformed: true));
        if (decoded is Map) return decoded;
      } on Object {
        return null;
      }
    }
    return null;
  }

  static String extractErrorMessage(DioException e, String fallback) {
    final data = _asErrorMap(e.response?.data);
    if (data != null) {
      final msg = data['message'] ?? data['error'];
      if (msg is String && msg.trim().isNotEmpty) {
        final base = msg.trim();
        final details = data['details'];
        if (details is List && details.isNotEmpty) {
          final first = details.first;
          if (first is Map) {
            final path = first['path']?.toString().trim() ?? '';
            final detailMsg = first['message']?.toString().trim() ?? '';
            if (detailMsg.isNotEmpty) {
              return path.isNotEmpty
                  ? '$base ($path: $detailMsg)'
                  : '$base ($detailMsg)';
            }
          }
        }
        return base;
      }
    }
    return fallback;
  }

  static String? extractErrorCode(DioException e) {
    final data = _asErrorMap(e.response?.data);
    if (data != null && data['code'] is String) {
      return (data['code'] as String).trim();
    }
    return null;
  }
}
