import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/features/admin/data/admin_user_repository.dart';
import 'package:surplus_share/features/admin/domain/models/admin_user_failure.dart';
import 'package:surplus_share/features/admin/domain/models/managed_user.dart';

@immutable
class AdminUserState {
  const new({
    this.users = const [],
    this.isLoading = false,
    this.isUpdating = false,
    this.updatingUserId,
    this.failure,
  });

  final List<ManagedUser> users;
  final bool isLoading;
  final bool isUpdating;
  final String? updatingUserId;
  final AdminUserFailure? failure;

  AdminUserState copyWith({
    List<ManagedUser>? users,
    bool? isLoading,
    bool? isUpdating,
    String? updatingUserId,
    bool clearUpdatingUserId = false,
    AdminUserFailure? failure,
    bool clearFailure = false,
  }) {
    return AdminUserState(
      users: users ?? this.users,
      isLoading: isLoading ?? this.isLoading,
      isUpdating: isUpdating ?? this.isUpdating,
      updatingUserId: clearUpdatingUserId
          ? null
          : (updatingUserId ?? this.updatingUserId),
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AdminUserState &&
        listEquals(other.users, users) &&
        other.isLoading == isLoading &&
        other.isUpdating == isUpdating &&
        other.updatingUserId == updatingUserId &&
        other.failure == failure;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(users),
    isLoading,
    isUpdating,
    updatingUserId,
    failure,
  );
}

final adminUserRepositoryProvider = Provider<AdminUserRepository>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return InMemoryAdminUserRepository();
  }
  return RemoteAdminUserRepository(dio: ref.watch(authenticatedDioProvider));
});

final adminUserNotifierProvider =
    NotifierProvider<AdminUserNotifier, AdminUserState>(AdminUserNotifier.new);

class AdminUserNotifier extends Notifier<AdminUserState> {
  @override
  AdminUserState build() {
    ref.watch(currentUserIdProvider);
    return const AdminUserState();
  }

  Future<void> loadUsers({String? query}) async {
    if (state.isLoading) return;
    final permissions = ref.read(currentPermissionProvider);
    if (!permissions.contains(Permission.manageUserRoles)) {
      state = state.copyWith(failure: const AdminUserPermissionDeniedFailure());
      return;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(adminUserRepositoryProvider)
        .listUsers(query: query);
    if (!ref.mounted) return;
    state = result.fold(
      (failure) => state.copyWith(isLoading: false, failure: failure),
      (users) => state.copyWith(isLoading: false, users: users),
    );
  }

  Future<bool> changeUserRole({
    required String targetUserId,
    required AppRole newRole,
  }) async {
    if (state.isUpdating) return false;
    final permissions = ref.read(currentPermissionProvider);
    if (!permissions.contains(Permission.manageUserRoles)) {
      state = state.copyWith(failure: const AdminUserPermissionDeniedFailure());
      return false;
    }

    final currentUserId = ref.read(currentUserIdProvider);
    if (currentUserId != null &&
        targetUserId == currentUserId &&
        newRole != AppRole.admin) {
      state = state.copyWith(failure: const AdminUserSelfDemotionFailure());
      return false;
    }

    state = state.copyWith(
      isUpdating: true,
      updatingUserId: targetUserId,
      clearFailure: true,
    );
    final result = await ref
        .read(adminUserRepositoryProvider)
        .updateUserRole(userId: targetUserId, role: newRole);
    if (!ref.mounted) return false;
    return result.fold<bool>(
      (failure) {
        state = state.copyWith(
          isUpdating: false,
          clearUpdatingUserId: true,
          failure: failure,
        );
        return false;
      },
      (updated) {
        final nextUsers = [
          for (final u in state.users)
            if (u.id == updated.id) updated else u,
        ];
        state = state.copyWith(
          isUpdating: false,
          clearUpdatingUserId: true,
          users: nextUsers,
        );
        return true;
      },
    );
  }
}
