import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/admin/domain/models/managed_user.dart';
import 'package:surplus_share/features/admin/presentation/provider/admin_user_provider.dart';

/// Admin-only card for listing users, searching by name/email, and changing
/// another user's [AppRole]. Kept as a standalone widget so non-admin roles
/// never subscribe to [adminUserNotifierProvider].
class AdminRoleManagementCard extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AdminRoleManagementCard> createState() =>
      _AdminRoleManagementCardState();
}

class _AdminRoleManagementCardState
    extends ConsumerState<AdminRoleManagementCard> {
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    await ref
        .read(adminUserNotifierProvider.notifier)
        .loadUsers(query: _searchQuery);
  }

  Future<void> _openChangeRoleSheet(ManagedUser user) async {
    final selectedRole = await showAppBottomSheet<AppRole>(
      context: context,
      builder: (_) => ChangeUserRoleSheet(user: user),
    );
    if (selectedRole == null || selectedRole == user.role || !mounted) return;

    final ok = await ref
        .read(adminUserNotifierProvider.notifier)
        .changeUserRole(targetUserId: user.id, newRole: selectedRole);
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showSuccess(
        'Peran ${user.displayName} berhasil diubah ke '
        '${AppFormatters.roleLabel(selectedRole)}.',
      );
    } else {
      snack.showError(
        ref.read(adminUserNotifierProvider).failure?.message ??
            'Gagal mengubah peran pengguna.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final adminState = ref.watch(adminUserNotifierProvider);
    final currentUserId = ref.watch(currentUserIdProvider);

    final queryLower = _searchQuery.trim().toLowerCase();
    final visibleUsers = queryLower.isEmpty
        ? adminState.users
        : adminState.users
              .where(
                (u) =>
                    u.displayName.toLowerCase().contains(queryLower) ||
                    u.email.toLowerCase().contains(queryLower),
              )
              .toList(growable: false);

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Manajemen Peran Pengguna (Admin)',
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                key: const Key('admin_load_users_button'),
                onPressed: adminState.isLoading ? null : _loadUsers,
                child: const Text('Muat'),
              ),
            ],
          ),
          if (adminState.users.isNotEmpty || _searchQuery.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            TextField(
              key: const Key('admin_users_search_field'),
              controller: _searchController,
              onChanged: (value) {
                final wasNonEmpty = _searchQuery.trim().isNotEmpty;
                setState(() => _searchQuery = value);
                if (wasNonEmpty && value.trim().isEmpty) {
                  unawaited(_loadUsers());
                }
              },
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Cari nama atau email pengguna...',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Hapus pencarian',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                          unawaited(_loadUsers());
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : null,
              ),
            ),
          ],
          if (adminState.isLoading) ...[
            const SizedBox(height: AppSpacing.sm),
            const LinearProgressIndicator(minHeight: 3),
          ] else if (adminState.failure != null &&
              adminState.users.isEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              adminState.failure!.message,
              style: textTheme.bodySmall?.copyWith(color: colorScheme.error),
            ),
          ] else if (adminState.users.isEmpty) ...[
            Text(
              'Ketuk "Muat" untuk menampilkan daftar pengguna dan mengubah '
              'peran mereka.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ] else if (visibleUsers.isEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Tidak ada pengguna yang cocok dengan pencarian.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ] else ...[
            for (final user in visibleUsers)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: _ManagedUserRow(
                  user: user,
                  isCurrentUser: user.id == currentUserId,
                  isUpdating:
                      adminState.isUpdating &&
                      adminState.updatingUserId == user.id,
                  disableAction:
                      adminState.isUpdating || user.id == currentUserId,
                  onChangeRole: () => _openChangeRoleSheet(user),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ManagedUserRow extends StatelessWidget {
  const new({
    required this.user,
    required this.isCurrentUser,
    required this.isUpdating,
    required this.disableAction,
    required this.onChangeRole,
  });

  final ManagedUser user;
  final bool isCurrentUser;
  final bool isUpdating;
  final bool disableAction;
  final VoidCallback onChangeRole;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: AppRadius.circular(AppRadius.md),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isCurrentUser
                      ? '${user.displayName} (Anda)'
                      : user.displayName,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (user.email.isNotEmpty)
                  Text(
                    user.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: AppSpacing.xs),
                AppStatusChip(
                  label: AppFormatters.roleLabel(user.role),
                  tone: user.role == AppRole.admin
                      ? AppChipTone.primary
                      : AppChipTone.neutral,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (isUpdating)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            OutlinedButton(
              key: Key('admin_change_role_${user.id}'),
              onPressed: disableAction ? null : onChangeRole,
              child: const Text('Ubah Peran'),
            ),
        ],
      ),
    );
  }
}

/// Bottom sheet allowing Admin to select a new [AppRole] for [user].
class ChangeUserRoleSheet extends StatelessWidget {
  const new({required this.user, super.key});

  final ManagedUser user;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return AppBottomSheetScaffold(
      title: 'Ubah Peran Pengguna',
      subtitle: user.email.isNotEmpty
          ? '${user.displayName} (${user.email})'
          : user.displayName,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final role in AppRole.values)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Material(
                color: role == user.role
                    ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                    : colorScheme.surfaceContainerLow,
                borderRadius: AppRadius.circular(AppRadius.md),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: Key('admin_role_option_${role.name}'),
                  dense: true,
                  title: Text(
                    AppFormatters.roleLabel(role),
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: role == user.role
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                  trailing: role == user.role
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: colorScheme.primary,
                          size: 20,
                        )
                      : Icon(
                          Icons.chevron_right_rounded,
                          color: colorScheme.onSurfaceVariant,
                          size: 20,
                        ),
                  onTap: () => context.safePop(role),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
