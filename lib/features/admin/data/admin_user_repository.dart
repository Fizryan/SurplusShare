import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/dummy/dummy_auth_repository.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/features/admin/domain/models/admin_user_failure.dart';
import 'package:surplus_share/features/admin/domain/models/managed_user.dart';

abstract interface class AdminUserRepository {
  Future<Either<AdminUserFailure, List<ManagedUser>>> listUsers({
    String? query,
  });

  Future<Either<AdminUserFailure, ManagedUser>> updateUserRole({
    required String userId,
    required AppRole role,
  });
}

/// Production admin user-role client (`GET /users` and `PATCH /users/:id/role`).
class RemoteAdminUserRepository implements AdminUserRepository {
  const new({required this._dio});

  final Dio _dio;

  @override
  Future<Either<AdminUserFailure, List<ManagedUser>>> listUsers({
    String? query,
  }) async {
    try {
      final trimmed = query?.trim();
      final response = await _dio.get<dynamic>(
        ApiEndpoints.users,
        queryParameters: trimmed != null && trimmed.isNotEmpty
            ? <String, dynamic>{'q': trimmed}
            : null,
      );
      final items = ApiResponseParser.unwrapList(response.data)
          .map(ManagedUser.fromJson)
          .toList(growable: false);
      return right(items);
    } on DioException catch (e) {
      return left(_mapDioError(e, 'Gagal memuat daftar pengguna.'));
    } on Object {
      return left(
        const AdminUserNetworkFailure('Gagal memuat daftar pengguna.'),
      );
    }
  }

  @override
  Future<Either<AdminUserFailure, ManagedUser>> updateUserRole({
    required String userId,
    required AppRole role,
  }) async {
    try {
      final response = await _dio.patch<dynamic>(
        ApiEndpoints.userRole(userId),
        data: <String, dynamic>{'role': role.backendValue},
      );
      final map = ApiResponseParser.unwrapMap(response.data);
      final userMap = map['user'] is Map<String, dynamic>
          ? map['user'] as Map<String, dynamic>
          : map;
      return right(ManagedUser.fromJson(userMap));
    } on DioException catch (e) {
      return left(_mapDioError(e, 'Gagal mengubah peran pengguna.'));
    } on Object {
      return left(const AdminUserNetworkFailure());
    }
  }

  AdminUserFailure _mapDioError(DioException e, String fallback) {
    final code = e.response?.statusCode;
    final message = ApiResponseParser.extractErrorMessage(e, fallback);
    if (code == 401 || code == 403) {
      return AdminUserPermissionDeniedFailure(message);
    }
    if (code == 404) {
      return AdminUserNotFoundFailure(message);
    }
    return AdminUserNetworkFailure(message);
  }
}

/// In-memory demo fallback seeded from [DummyAuthAccounts.all].
class InMemoryAdminUserRepository implements AdminUserRepository {
  new({List<ManagedUser>? seed})
    : _users = List<ManagedUser>.of(
        seed ??
            DummyAuthAccounts.all
                .map(
                  (account) => ManagedUser(
                    id: account.id,
                    displayName: account.displayName,
                    email: account.email,
                    role: account.role,
                    kycStatus: account.kycStatus,
                  ),
                )
                .toList(growable: false),
      );

  final List<ManagedUser> _users;

  @override
  Future<Either<AdminUserFailure, List<ManagedUser>>> listUsers({
    String? query,
  }) async {
    final q = query?.trim().toLowerCase() ?? '';
    if (q.isEmpty) {
      return right(List<ManagedUser>.unmodifiable(_users));
    }
    final filtered = _users
        .where(
          (u) =>
              u.displayName.toLowerCase().contains(q) ||
              u.email.toLowerCase().contains(q),
        )
        .toList(growable: false);
    return right(List<ManagedUser>.unmodifiable(filtered));
  }

  @override
  Future<Either<AdminUserFailure, ManagedUser>> updateUserRole({
    required String userId,
    required AppRole role,
  }) async {
    final index = _users.indexWhere((u) => u.id == userId);
    if (index < 0) {
      return left(const AdminUserNotFoundFailure());
    }
    final updated = _users[index].copyWith(
      role: role,
      kycStatus: role == AppRole.consumer
          ? KycStatus.unverified
          : KycStatus.approved,
    );
    _users[index] = updated;
    return right(updated);
  }
}
