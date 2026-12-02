import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:logger/logger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_enum.dart';
import 'package:surplus_share/core/auth/dummy/dummy_auth_repository.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/logging/debug_log_buffer.dart';
import 'package:surplus_share/core/notification/fcm_notification_service.dart';
import 'package:surplus_share/core/theme/theme_service.dart';
import 'package:surplus_share/core/theme/theme_state.dart';
import 'package:surplus_share/features/admin/presentation/screens/debug_log_viewer_screen.dart';
import 'package:surplus_share/features/impact/presentation/screens/impact_profile_screen.dart';

class _FakeThemeService implements ThemeService {
  @override
  ThemeState getThemeState() => const ThemeState(mode: ThemeMode.system);

  @override
  Future<void> saveThemeMode(ThemeMode mode) async {}
}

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

void main() {
  group('DebugLogBuffer & DebugBufferLogOutput', () {
    test('evicts oldest entries past maxEntries and strips ANSI codes', () {
      final buffer = DebugLogBuffer(maxEntries: 2)
        ..record(level: DebugLogLevel.info, message: '\x1B[32mFirst\x1B[0m')
        ..record(level: DebugLogLevel.warning, message: 'Second')
        ..record(level: DebugLogLevel.error, message: 'Third');

      expect(buffer.length, 2);
      expect(buffer.entries.first.message, 'Third');
      expect(buffer.entries.last.message, 'Second');
      expect(buffer.countByLevel(DebugLogLevel.error), 1);
      expect(buffer.countByLevel(DebugLogLevel.warning), 1);
      expect(buffer.countByLevel(DebugLogLevel.info), 0);

      DebugBufferLogOutput(buffer).output(
        OutputEvent(LogEvent(Level.info, 'Hello'), const [
          '\x1B[34mInfo line\x1B[0m',
        ]),
      );
      expect(buffer.entries.first.message, 'Info line');
      expect(buffer.entries.first.level, DebugLogLevel.info);

      buffer.clear();
      expect(buffer.length, 0);
    });
  });

  group('DebugLogViewerScreen UI', () {
    testWidgets(
      'filters by Error, Warning, Info, Debug, searches, and clears',
      (tester) async {
        final buffer = DebugLogBuffer()
          ..record(
            level: DebugLogLevel.error,
            source: 'Network',
            message: 'HTTP 500 Internal Server Error',
          )
          ..record(
            level: DebugLogLevel.warning,
            source: 'Cache',
            message: 'Cache stale fallback used',
          )
          ..record(
            level: DebugLogLevel.info,
            source: 'Auth',
            message: 'Session restored successfully',
          )
          ..record(
            level: DebugLogLevel.debug,
            source: 'debugPrint',
            message: 'Debug payload trace',
          );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(home: DebugLogViewerScreen(buffer: buffer)),
          ),
        );
        await tester.pumpAndSettle();

        // All 4 entries visible initially.
        expect(find.text('HTTP 500 Internal Server Error'), findsOneWidget);
        expect(find.text('Cache stale fallback used'), findsOneWidget);
        expect(find.text('Session restored successfully'), findsOneWidget);
        expect(find.text('Debug payload trace'), findsOneWidget);

        // Filter Error only.
        await tester.tap(find.byKey(const Key('debug_log_filter_error')));
        await tester.pumpAndSettle();
        expect(find.text('HTTP 500 Internal Server Error'), findsOneWidget);
        expect(find.text('Cache stale fallback used'), findsNothing);
        expect(find.text('Session restored successfully'), findsNothing);

        // Filter Warning only.
        await tester.tap(find.byKey(const Key('debug_log_filter_warning')));
        await tester.pumpAndSettle();
        expect(find.text('Cache stale fallback used'), findsOneWidget);
        expect(find.text('HTTP 500 Internal Server Error'), findsNothing);

        // Filter Info only.
        await tester.tap(find.byKey(const Key('debug_log_filter_info')));
        await tester.pumpAndSettle();
        expect(find.text('Session restored successfully'), findsOneWidget);
        expect(find.text('Cache stale fallback used'), findsNothing);

        // Reset to All and search.
        await tester.tap(find.byKey(const Key('debug_log_filter_all')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('debug_log_search_field')),
          'payload',
        );
        await tester.pumpAndSettle();
        expect(find.text('Debug payload trace'), findsOneWidget);
        expect(find.text('HTTP 500 Internal Server Error'), findsNothing);

        // Clear all logs.
        await tester.tap(find.byKey(const Key('debug_log_clear_button')));
        await tester.pumpAndSettle();
        expect(find.text('Belum Ada Log'), findsOneWidget);
        expect(buffer.length, 0);
      },
    );

    testWidgets(
      'DebugLogBuffer.record defers notifications during build phase without '
      'throwing setState-during-build and computes single-pass levelCounts',
      (tester) async {
        final buffer = DebugLogBuffer();
        var loggedDuringBuild = false;

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: ListenableBuilder(
                listenable: buffer,
                builder: (context, _) {
                  if (!loggedDuringBuild) {
                    loggedDuringBuild = true;
                    buffer.record(
                      level: DebugLogLevel.error,
                      message: 'Logged safely during build',
                      source: 'BuildTest',
                    );
                  }
                  return Text('count:${buffer.length}');
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('count:1'), findsOneWidget);
        final counts = buffer.levelCounts();
        expect(counts[DebugLogLevel.error], 1);
        expect(counts[DebugLogLevel.warning], 0);
      },
    );
  });

  group('Admin RBAC & Security Guards for Debug Log Console', () {
    test('FcmNotificationService blocks /admin/debug-logs explicit route', () {
      expect(
        FcmNotificationService.resolveTargetRoute(const {
          'route': '/admin/debug-logs',
        }),
        RouteEnum.feed.path,
      );
    });

    testWidgets(
      'ImpactProfileScreen shows Debug Log Console card for Admin in debug '
      'and hides it for Consumer',
      (tester) async {
        final storage = _MemTokenStorage();
        final container = ProviderContainer(
          overrides: [
            themeServiceProvider.overrideWithValue(_FakeThemeService()),
            tokenStorageProvider.overrideWithValue(storage),
            cacheStoreProvider.overrideWithValue(InMemoryCacheStore()),
            authRepositoryProvider.overrideWith(
              (ref) => DummyAuthRepository(tokenStorage: storage),
            ),
          ],
        );
        addTearDown(container.dispose);

        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const ImpactProfileScreen()),
            GoRoute(
              path: RouteEnum.debugLogs.path,
              builder: (_, _) => const DebugLogViewerScreen(),
            ),
          ],
        );
        addTearDown(router.dispose);

        // Sign in as Consumer -> Debug Log Console menu must NOT exist.
        await container
            .read(authNotifierProvider.notifier)
            .signInWithGoogle(debugAccountId: DummyAuthAccounts.consumer.id);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('admin_debug_logs_menu_card')),
          findsNothing,
        );

        // Sign in as Admin -> Debug Log Console menu IS visible and navigates.
        await container
            .read(authNotifierProvider.notifier)
            .signInWithGoogle(debugAccountId: DummyAuthAccounts.admin.id);
        await tester.pumpAndSettle();

        final menuCard = find.byKey(const Key('admin_debug_logs_menu_card'));
        await tester.scrollUntilVisible(menuCard, 300);
        await tester.pumpAndSettle();
        expect(menuCard, findsOneWidget);

        await tester.tap(menuCard);
        await tester.pumpAndSettle();
        expect(find.text('Debug Log Console'), findsOneWidget);
      },
    );
  });
}
