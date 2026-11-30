import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';

@immutable
class AuditLogEntry {
  const new({
    required this.id,
    required this.actorId,
    required this.action,
    required this.resource,
    required this.createdAt,
    this.resourceId,
    this.metadata,
  });

  factory fromJson(Map<String, dynamic> json) {
    final rawMeta = json['metadata'];
    final rawCreated = json['createdAt'] as String?;
    return AuditLogEntry(
      id: json['id'] as String? ?? '',
      actorId: json['actorId'] as String? ?? '',
      action: json['action'] as String? ?? '',
      resource: json['resource'] as String? ?? '',
      resourceId: json['resourceId'] as String?,
      metadata: rawMeta is Map
          ? Map<String, dynamic>.unmodifiable(rawMeta)
          : null,
      createdAt:
          DateTime.tryParse(rawCreated ?? '')?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  final String id;
  final String actorId;
  final String action;
  final String resource;
  final String? resourceId;
  final Map<String, dynamic>? metadata;
  final DateTime createdAt;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AuditLogEntry &&
        other.id == id &&
        other.actorId == actorId &&
        other.action == action &&
        other.resource == resource &&
        other.resourceId == resourceId &&
        mapEquals(other.metadata, metadata) &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    actorId,
    action,
    resource,
    resourceId,
    metadata == null
        ? null
        : Object.hashAllUnordered(
            metadata!.entries.map((e) => Object.hash(e.key, e.value)),
          ),
    createdAt,
  );
}

abstract interface class AuditLogRepository {
  Future<Either<String, PaginatedResponse<AuditLogEntry>>> getAuditLogs({
    String? actorId,
    String? action,
    String? resource,
    int? page,
    int? limit,
  });
}

final class InMemoryAuditLogRepository implements AuditLogRepository {
  const new();

  @override
  Future<Either<String, PaginatedResponse<AuditLogEntry>>> getAuditLogs({
    String? actorId,
    String? action,
    String? resource,
    int? page,
    int? limit,
  }) async {
    return Right(
      PaginatedResponse<AuditLogEntry>(
        items: const <AuditLogEntry>[],
        total: 0,
        page: page ?? 1,
        limit: limit ?? 20,
      ),
    );
  }
}

final class RemoteAuditLogRepository implements AuditLogRepository {
  const new(this._dio);

  final Dio _dio;

  @override
  Future<Either<String, PaginatedResponse<AuditLogEntry>>> getAuditLogs({
    String? actorId,
    String? action,
    String? resource,
    int? page,
    int? limit,
  }) async {
    try {
      final params = <String, dynamic>{
        if (actorId != null && actorId.trim().isNotEmpty)
          'actorId': actorId.trim(),
        if (action != null && action.trim().isNotEmpty) 'action': action.trim(),
        if (resource != null && resource.trim().isNotEmpty)
          'resource': resource.trim(),
        'page': ?page,
        'limit': ?limit,
      };
      final response = await _dio.get<dynamic>(
        ApiEndpoints.auditLog,
        queryParameters: params.isEmpty ? null : params,
      );
      return Right(
        ApiResponseParser.unwrapPaginated(
          response.data,
          AuditLogEntry.fromJson,
        ),
      );
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat log audit sistem.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }
}

final auditLogRepositoryProvider = Provider<AuditLogRepository>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return const InMemoryAuditLogRepository();
  }
  return RemoteAuditLogRepository(ref.watch(authenticatedDioProvider));
});
