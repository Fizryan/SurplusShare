import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:surplus_share/core/update/app_update_service.dart';

class _MockDio extends Mock implements Dio;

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
}
