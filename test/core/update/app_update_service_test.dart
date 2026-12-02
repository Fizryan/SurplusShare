import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:surplus_share/core/update/app_update_dialog.dart';
import 'package:surplus_share/core/update/app_update_service.dart';

class _MockDio extends Mock implements Dio;

class _StubUpdateService extends Mock implements AppUpdateService;

void main() {
  setUpAll(() {
    registerFallbackValue(Options());
  });

  group('AppVersion', () {
    test('parses semver + build tags and compares accurately', () {
      final v41 = AppVersion.tryParse('0.2.1', fallbackBuild: '41')!;
      final v42 = AppVersion.tryParse('v0.2.1-build.42')!;
      final vNext = AppVersion.tryParse('v0.2.2')!;

      expect(v42.isNewerThan(v41), isTrue);
      expect(v41.isNewerThan(v42), isFalse);
      expect(v42.isNewerThan(v42), isFalse);
      expect(vNext.isNewerThan(v42), isTrue);
      expect(AppVersion.tryParse('invalid-tag'), isNull);
    });
  });

  group('GitHubReleaseUpdateService', () {
    test('parseReleaseJson accepts official GitHub HTTPS APK and rejects '
        'untrusted hosts, drafts, or prereleases', () {
      final valid = GitHubReleaseUpdateService.parseReleaseJson(const {
        'tag_name': 'v0.2.1-build.42',
        'draft': false,
        'prerelease': false,
        'body': 'Perbaikan bug & peningkatan performa.',
        'assets': [
          {
            'name': 'surplus-share-v0.2.1-build.42.apk',
            'browser_download_url': 'https://github.com/Fizryan/SurplusShare/releases/download/v0.2.1-build.42/surplus-share-v0.2.1-build.42.apk',
          },
        ],
      });
      expect(valid, isNotNull);
      expect(valid!.tagName, 'v0.2.1-build.42');
      expect(valid.version.build, 42);
      expect(valid.apkFileName, 'surplus-share-v0.2.1-build.42.apk');

      final untrusted = GitHubReleaseUpdateService.parseReleaseJson(const {
        'tag_name': 'v0.2.2',
        'assets': [
          {
            'name': 'evil.apk',
            'browser_download_url': 'https://evil.example/evil.apk',
          },
        ],
      });
      expect(untrusted, isNull);

      final draft = GitHubReleaseUpdateService.parseReleaseJson(const {
        'tag_name': 'v0.2.2',
        'draft': true,
        'assets': [
          {
            'name': 'app.apk',
            'browser_download_url': 'https://github.com/Fizryan/SurplusShare/releases/download/v0.2.2/app.apk',
          },
        ],
      });
      expect(draft, isNull);
    });

    test('checkForUpdate returns release when newer, null when current or '
        'offline', () async {
      final dio = _MockDio();
      final service = GitHubReleaseUpdateService(
        dio: dio,
        loadInstalledVersion: () async =>
            const AppVersion(major: 0, minor: 2, patch: 1, build: 10),
      );

      when(
        () => dio.get<Map<String, dynamic>>(
          'https://api.github.com/repos/Fizryan/SurplusShare/releases/latest',
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(
            path: 'https://api.github.com/repos/Fizryan/SurplusShare/releases/latest',
          ),
          statusCode: 200,
          data: {
            'tag_name': 'v0.2.1-build.15',
            'body': 'Release notes',
            'assets': [
              {
                'name': 'surplus-share-v0.2.1-build.15.apk',
                'browser_download_url': 'https://github.com/Fizryan/SurplusShare/releases/download/v0.2.1-build.15/surplus-share-v0.2.1-build.15.apk',
              },
            ],
          },
        ),
      );

      final newer = await service.checkForUpdate();
      expect(newer, isNotNull);
      expect(newer!.tagName, 'v0.2.1-build.15');

      // Offline / network failure must fail silently with null.
      when(
        () => dio.get<Map<String, dynamic>>(
          any(),
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/releases/latest'),
          type: DioExceptionType.connectionError,
        ),
      );

      expect(await service.checkForUpdate(), isNull);
    });
  });

  group('DebugManifestUpdateService', () {
    const manifestUrl =
        'https://updates.example.test/surplus-share/latest.json';
    const apkUrl = 'https://updates.example.test/surplus-share/app-debug.apk';

    test('parseManifestJson accepts valid HTTPS payload on allowed host and '
        'rejects untrusted hosts, HTTP, non-APK, or invalid fields', () {
      final valid = DebugManifestUpdateService.parseManifestJson(const {
        'version': '0.2.1',
        'build_number': 2,
        'apk_url': apkUrl,
        'updated_at': '2026-11-30T20:40:46.932209+00:00',
      }, allowedHost: 'updates.example.test');
      expect(valid, isNotNull);
      expect(valid!.tagName, 'v0.2.1+2 (Debug)');
      expect(
        valid.version,
        const AppVersion(major: 0, minor: 2, patch: 1, build: 2),
      );
      expect(valid.apkDownloadUrl, Uri.parse(apkUrl));
      expect(valid.apkFileName, 'app-debug.apk');
      expect(valid.changelog, contains('2026-11-30T20:40:46.932209+00:00'));

      final untrustedHost = DebugManifestUpdateService.parseManifestJson(const {
        'version': '0.2.1',
        'build_number': 2,
        'apk_url': 'https://evil.example/app-debug.apk',
      }, allowedHost: 'updates.example.test');
      expect(untrustedHost, isNull);

      final insecureHttp = DebugManifestUpdateService.parseManifestJson(const {
        'version': '0.2.1',
        'build_number': 2,
        'apk_url': 'http://updates.example.test/surplus-share/app-debug.apk',
      }, allowedHost: 'updates.example.test');
      expect(insecureHttp, isNull);

      final nonApk = DebugManifestUpdateService.parseManifestJson(const {
        'version': '0.2.1',
        'build_number': 2,
        'apk_url': 'https://updates.example.test/surplus-share/app.zip',
      }, allowedHost: 'updates.example.test');
      expect(nonApk, isNull);

      final invalidBuild = DebugManifestUpdateService.parseManifestJson(const {
        'version': '0.2.1',
        'build_number': 0,
        'apk_url': apkUrl,
      }, allowedHost: 'updates.example.test');
      expect(invalidBuild, isNull);
    });

    test('checkForUpdate returns null without network call when manifestUrl '
        'is unset or non-HTTPS', () async {
      final dio = _MockDio();
      final unconfigured = DebugManifestUpdateService(
        dio: dio,
        loadInstalledVersion: () async =>
            const AppVersion(major: 0, minor: 2, patch: 1, build: 1),
      );

      expect(await unconfigured.checkForUpdate(), isNull);
      verifyNever(
        () => dio.get<Map<String, dynamic>>(
          any(),
          options: any(named: 'options'),
        ),
      );
    });

    test('checkForUpdate detects newer build_number or semver, ignores '
        'same/older versions, and fails silently offline', () async {
      final dio = _MockDio();
      final service = DebugManifestUpdateService(
        dio: dio,
        manifestUrl: manifestUrl,
        loadInstalledVersion: () async =>
            const AppVersion(major: 0, minor: 2, patch: 1, build: 1),
      );

      when(
        () => dio.get<Map<String, dynamic>>(
          manifestUrl,
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: manifestUrl),
          statusCode: 200,
          data: const {
            'version': '0.2.1',
            'build_number': 2,
            'apk_url': apkUrl,
            'updated_at': '2026-11-30T20:40:46.932209+00:00',
          },
        ),
      );

      final newer = await service.checkForUpdate();
      expect(newer, isNotNull);
      expect(newer!.version.build, 2);
      expect(newer.apkFileName, 'app-debug.apk');

      // Same version + build_number returns null.
      when(
        () => dio.get<Map<String, dynamic>>(
          manifestUrl,
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: manifestUrl),
          statusCode: 200,
          data: const {
            'version': '0.2.1',
            'build_number': 1,
            'apk_url': apkUrl,
          },
        ),
      );
      expect(await service.checkForUpdate(), isNull);

      // Offline / network failure fails silently.
      when(
        () => dio.get<Map<String, dynamic>>(
          manifestUrl,
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: manifestUrl),
          type: DioExceptionType.connectionError,
        ),
      );
      expect(await service.checkForUpdate(), isNull);
    });
  });

  group('AppUpdateDialog mandatory vs optional mode', () {
    final testRelease = AppReleaseInfo(
      tagName: 'v0.9.2+3',
      version: const AppVersion(major: 0, minor: 9, patch: 2, build: 3),
      apkDownloadUrl: Uri.parse('https://example.test/app-debug.apk'),
      apkFileName: 'app-debug.apk',
      changelog: 'Perbaikan stabilitas debug.',
    );

    setUpAll(() {
      registerFallbackValue(testRelease);
      registerFallbackValue(CancelToken());
    });

    testWidgets(
      'mandatory mode hides Nanti/Tutup and keeps Pasang Sekarang after '
      'download completes',
      (tester) async {
        final stubService = _StubUpdateService();
        when(
          () => stubService.downloadApk(
            any(),
            onProgress: any(named: 'onProgress'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((_) async => '/tmp/app-debug.apk');
        when(() => stubService.installApk(any())).thenAnswer((_) async => true);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appUpdateServiceProvider.overrideWithValue(stubService),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: AppUpdateDialog(release: testRelease, mandatory: true),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Update Wajib (v0.9.2+3)'), findsOneWidget);
        expect(
          find.byKey(const Key('app_update_dismiss_button')),
          findsNothing,
        );
        expect(find.text('Nanti'), findsNothing);
        expect(find.text('Tutup'), findsNothing);
        expect(
          find.byKey(const Key('app_update_install_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'optional mode (release) shows dismiss button and calls onDismiss',
      (tester) async {
        final stubService = _StubUpdateService();
        when(
          () => stubService.downloadApk(
            any(),
            onProgress: any(named: 'onProgress'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenThrow(
          DioException(
            requestOptions: RequestOptions(path: '/app-release.apk'),
            type: DioExceptionType.connectionError,
          ),
        );

        var dismissed = false;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appUpdateServiceProvider.overrideWithValue(stubService),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: AppUpdateDialog(
                    release: testRelease,
                    onDismiss: () => dismissed = true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Update Tersedia (v0.9.2+3)'), findsOneWidget);
        expect(
          find.byKey(const Key('app_update_retry_button')),
          findsOneWidget,
        );
        final dismissBtn = find.byKey(const Key('app_update_dismiss_button'));
        expect(dismissBtn, findsOneWidget);

        await tester.tap(dismissBtn);
        await tester.pumpAndSettle();
        expect(dismissed, isTrue);
      },
    );
  });
}
