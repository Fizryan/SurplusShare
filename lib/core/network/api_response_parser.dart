import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Paginated list response matching Backend SPEC
/// `{ items, total, page, limit }`.
@immutable
class PaginatedResponse<T> {
  const new({
    required this.items,
    required this.total,
    required this.page,
    required this.limit,
  });

  final List<T> items;
  final int total;
  final int page;
  final int limit;

  bool get hasMore => page * limit < total;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PaginatedResponse<T> &&
        listEquals(other.items, items) &&
        other.total == total &&
        other.page == page &&
        other.limit == limit;
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(items), total, page, limit);
}

/// Shared DRY utilities for parsing Backend SPEC envelopes
/// (`{ "items": [...], "total", "page", "limit" }`, flat JSON, and legacy
/// `{ "data": ... }`) and extracting backend error messages.
abstract final class ApiResponseParser {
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

  static PaginatedResponse<T> unwrapPaginated<T>(
    Object? raw,
    T Function(Map<String, dynamic> json) fromJson,
  ) {
    final rawItems = unwrapList(raw);
    final items = rawItems.map(fromJson).toList(growable: false);
    if (raw is Map) {
      final total = (raw['total'] as num?)?.toInt() ?? items.length;
      final page = (raw['page'] as num?)?.toInt() ?? 1;
      final limit = (raw['limit'] as num?)?.toInt() ?? items.length;
      return PaginatedResponse<T>(
        items: items,
        total: total,
        page: page,
        limit: limit,
      );
    }
    return PaginatedResponse<T>(
      items: items,
      total: items.length,
      page: 1,
      limit: items.length,
    );
  }

  static String extractErrorMessage(DioException e, String fallback) {
    final data = e.response?.data;
    if (data is Map) {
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
    final data = e.response?.data;
    if (data is Map && data['code'] is String) {
      return (data['code'] as String).trim();
    }
    return null;
  }
}
