import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:surplus_share/core/auth/dummy/dummy_auth_repository.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/shared/service/snackbar_service.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/features/admin/data/admin_user_repository.dart';
import 'package:surplus_share/features/admin/domain/models/admin_user_failure.dart';
import 'package:surplus_share/features/admin/presentation/provider/admin_user_provider.dart';
import 'package:surplus_share/features/admin/presentation/widgets/admin_role_management_card.dart';

class _MockDio extends Mock implements Dio;

class _MemTokenStorage implements TokenStorage {
  AuthTokens? _tokens;

  @override
  Future<void> clearTokens() async => _tokens = null;

  @override
  Future<String?> getAccessToken() async => _tokens?.accessToken;

  @override
  Future<AuthTokens?> getTokens() async => _tokens;

  @override
  Future<void> saveTokens(AuthTokens tokens) async => _tokens = tokens;
}

ProviderContainer _makeContainer(DateTime now) {
  final tokenStorage = _MemTokenStorage();
  return ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      cacheStoreProvider.overrideWithValue(
        InMemoryCacheStore(clock: () => now),
      ),
      tokenStorageProvider.overrideWithValue(tokenStorage),
      authRepositoryProvider.overrideWithValue(
        DummyAuthRepository(tokenStorage: tokenStorage, clock: () => now),
      ),
      snackbarServiceProvider.overrideWithValue(SnackbarService()),
    ],
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 1, 14);

  group('AdminRoleManagement — Repository & Provider', () {
    test('RemoteAdminUserRepository sends GET /users and PATCH /users/:id/role '
        'with backend role values', () async {
      final dio = _MockDio();
      final repo = RemoteAdminUserRepository(dio: dio);

      when(
        () => dio.get<dynamic>(
          ApiEndpoints.users,
          queryParameters: const {'q': 'budi'},
        ),
      ).thenAnswer(
        (_) async => Response<dynamic>(
          requestOptions: RequestOptions(path: ApiEndpoints.users),
          statusCode: 200,
          data: const {
            'items': [
              {
                'id': 'u-1',
                'name': 'Budi',
                'email': 'budi@example.com',
                'role': 'user',
              },
            ],
          },
        ),
      );

      final listed = await repo.listUsers(query: 'budi');
      expect(listed.isRight(), isTrue);
      final users = listed.getOrElse((_) => const []);
      expect(users, hasLength(1));
      expect(users.first.role, AppRole.consumer);

      when(
        () => dio.patch<dynamic>(
          ApiEndpoints.userRole('u-1'),
          data: const {'role': 'donorPartner'},
        ),
      ).thenAnswer(
        (_) async => Response<dynamic>(
          requestOptions: RequestOptions(path: ApiEndpoints.userRole('u-1')),
          statusCode: 200,
          data: const {
            'id': 'u-1',
            'name': 'Budi',
            'email': 'budi@example.com',
            'role': 'donorPartner',
          },
        ),
      );

      final updated = await repo.updateUserRole(
        userId: 'u-1',
        role: AppRole.donorPartner,
      );
      expect(updated.isRight(), isTrue);
      expect(updated.toOption().toNullable()?.role, AppRole.donorPartner);
    });

    test('non-admin is blocked by RBAC and admin cannot self-demote', () async {
      final container = _makeContainer(now);
      addTearDown(container.dispose);

      // Consumer cannot load or change roles.
      await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: DummyAuthAccounts.consumer.id);
      await container.read(adminUserNotifierProvider.notifier).loadUsers();
      expect(
        container.read(adminUserNotifierProvider).failure,
        isA<AdminUserPermissionDeniedFailure>(),
      );

      // Admin can load users and update another user's role.
      await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: DummyAuthAccounts.admin.id);
      await container.read(adminUserNotifierProvider.notifier).loadUsers();
      expect(container.read(adminUserNotifierProvider).users, isNotEmpty);

      // Admin cannot demote their own account.
      final selfDemoteOk = await container
          .read(adminUserNotifierProvider.notifier)
          .changeUserRole(
            targetUserId: DummyAuthAccounts.admin.id,
            newRole: AppRole.consumer,
          );
      expect(selfDemoteOk, isFalse);
      expect(
        container.read(adminUserNotifierProvider).failure,
        isA<AdminUserSelfDemotionFailure>(),
      );

      // Admin can promote consumer -> volunteer.
      final ok = await container
          .read(adminUserNotifierProvider.notifier)
          .changeUserRole(
            targetUserId: DummyAuthAccounts.consumer.id,
            newRole: AppRole.volunteer,
          );
      expect(ok, isTrue);
      final updatedUser = container
          .read(adminUserNotifierProvider)
          .users
          .firstWhere((u) => u.id == DummyAuthAccounts.consumer.id);
      expect(updatedUser.role, AppRole.volunteer);
    });
  });

  group('AdminRoleManagementCard UI', () {
    testWidgets('loads users, opens ChangeUserRoleSheet, and updates role via '
        'GoRouter safePop', (tester) async {
      final container = _makeContainer(now);
      addTearDown(container.dispose);

      await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: DummyAuthAccounts.admin.id);

      final snackbar = container.read(snackbarServiceProvider);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(
              body: SingleChildScrollView(child: AdminRoleManagementCard()),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            scaffoldMessengerKey: snackbar.scaffoldKey,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('admin_load_users_button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(Key('admin_change_role_${DummyAuthAccounts.consumer.id}')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(Key('admin_change_role_${DummyAuthAccounts.consumer.id}')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ubah Peran Pengguna'), findsOneWidget);

      await tester.tap(find.byKey(const Key('admin_role_option_donorPartner')));
      await tester.pumpAndSettle();

      final consumerAfter = container
          .read(adminUserNotifierProvider)
          .users
          .firstWhere((u) => u.id == DummyAuthAccounts.consumer.id);
      expect(consumerAfter.role, AppRole.donorPartner);
    });
  });
}
