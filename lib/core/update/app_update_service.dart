import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';

/// Parsed semantic version + optional build number for comparing installed
/// Android builds (`versionName+versionCode`) against GitHub Release tags
/// (`v0.2.1-build.42` or `v0.2.2`).
@immutable
class AppVersion implements Comparable<AppVersion> {
  const new({
    required this.major,
    required this.minor,
    required this.patch,
    this.build = 0,
  });

  static final RegExp _tagPattern = RegExp(
    r'^v?(\d+)\.(\d+)\.(\d+)(?:(?:\+|-build\.)(\d+))?$',
    caseSensitive: false,
  );

  static AppVersion? tryParse(String raw, {String? fallbackBuild}) {
    final match = _tagPattern.firstMatch(raw.trim());
    if (match == null) return null;
    final major = int.parse(match.group(1)!);
    final minor = int.parse(match.group(2)!);
    final patch = int.parse(match.group(3)!);
    final parsedBuild = match.group(4) != null
        ? int.tryParse(match.group(4)!) ?? 0
        : (int.tryParse(fallbackBuild?.trim() ?? '') ?? 0);
    return AppVersion(
      major: major,
      minor: minor,
      patch: patch,
      build: parsedBuild,
    );
  }

  final int major;
  final int minor;
  final int patch;
  final int build;

  bool isNewerThan(AppVersion other) => compareTo(other) > 0;

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    return build.compareTo(other.build);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppVersion &&
        other.major == major &&
        other.minor == minor &&
        other.patch == patch &&
        other.build == build;
  }

  @override
  int get hashCode => Object.hash(major, minor, patch, build);

  @override
  String toString() =>
      build > 0 ? '$major.$minor.$patch+$build' : '$major.$minor.$patch';
}

@immutable
class AppReleaseInfo {
  const new({
    required this.tagName,
    required this.version,
    required this.apkDownloadUrl,
    required this.apkFileName,
    this.changelog = '',
  });

  final String tagName;
  final AppVersion version;
  final Uri apkDownloadUrl;
  final String apkFileName;
  final String changelog;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppReleaseInfo &&
        other.tagName == tagName &&
        other.version == version &&
        other.apkDownloadUrl == apkDownloadUrl &&
        other.apkFileName == apkFileName &&
        other.changelog == changelog;
  }

  @override
  int get hashCode =>
      Object.hash(tagName, version, apkDownloadUrl, apkFileName, changelog);
}

typedef InstalledVersionLoader = Future<AppVersion?> Function();
typedef ApkInstaller = Future<bool> Function(String apkFilePath);

/// Shared base contract for in-app Android APK updaters.
///
/// Handles installed version lookup, atomic `.part` -> `.apk` downloads with
/// stale artifact cleanup, and Android package installer invocation.
abstract class AppUpdateService {
  const new({required this._dio, this._loadInstalledVersion, this._installApk});

  @protected
  final Dio _dio;
  final InstalledVersionLoader? _loadInstalledVersion;
  final ApkInstaller? _installApk;

  /// Checks the configured update source for a newer APK than the installed
  /// app. Returns `null` silently if already up to date, unconfigured, or
  /// offline.
  Future<AppReleaseInfo?> checkForUpdate();

  /// Downloads the release `.apk` atomically (`.part` -> `.apk`) into a
  /// cleaned temporary directory and returns the final local file path.
  Future<String> downloadApk(
    AppReleaseInfo release, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final updatesDir = Directory(p.join(tempDir.path, 'updates'));
    await updatesDir.create(recursive: true);

    await for (final entity in updatesDir.list()) {
      if (entity is File &&
          (entity.path.endsWith('.apk') || entity.path.endsWith('.part'))) {
        try {
          await entity.delete();
        } on Object {
          // Best-effort stale APK cleanup.
        }
      }
    }

    final safeName = p.basename(release.apkFileName);
    final savePath = p.join(updatesDir.path, safeName);
    final partPath = '$savePath.part';

    try {
      await _dio.download(
        release.apkDownloadUrl.toString(),
        partPath,
        cancelToken: cancelToken,
        options: Options(
          receiveTimeout: const Duration(minutes: 5),
          sendTimeout: const Duration(seconds: 30),
        ),
        onReceiveProgress: (received, total) {
          if (total > 0 && onProgress != null) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        },
      );
      final finalized = await File(partPath).rename(savePath);
      return finalized.path;
    } on Object {
      final partial = File(partPath);
      try {
        await partial.delete();
      } on Object {
        // Ignore if file was not created yet.
      }
      rethrow;
    }
  }

  /// Launches the Android package installer for a previously downloaded APK.
  Future<bool> installApk(String apkFilePath) async {
    final installer = _installApk ?? _defaultInstallApk;
    return await installer(apkFilePath);
  }

  @protected
  Future<AppVersion?> getInstalledVersion() async {
    if (_loadInstalledVersion != null) {
      return await _loadInstalledVersion();
    }
    final info = await PackageInfo.fromPlatform();
    return AppVersion.tryParse(info.version, fallbackBuild: info.buildNumber);
  }

  static Future<bool> _defaultInstallApk(String apkFilePath) async {
    final result = await OpenFilex.open(
      apkFilePath,
      type: 'application/vnd.android.package-archive',
    );
    return result.type == ResultType.done;
  }
}

/// Release/profile updater backed by GitHub Releases (`/releases/latest`).
class GitHubReleaseUpdateService extends AppUpdateService {
  const new({
    required super.dio,
    this.repository = defaultRepository,
    super.loadInstalledVersion,
    super.installApk,
  });

  static const String defaultRepository = String.fromEnvironment(
    'GITHUB_RELEASE_REPO',
    defaultValue: 'Fizryan/SurplusShare',
  );

  static const Set<String> _allowedApkHosts = {
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };

  final String repository;

  @override
  Future<AppReleaseInfo?> checkForUpdate() async {
    try {
      final installed = await getInstalledVersion();
      if (installed == null) return null;

      final response = await _dio.get<Map<String, dynamic>>(
        'https://api.github.com/repos/$repository/releases/latest',
        options: Options(
          headers: const <String, dynamic>{
            'Accept': 'application/vnd.github+json',
          },
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
        ),
      );
      final data = response.data;
      if (data == null) return null;

      final release = parseReleaseJson(data);
      if (release == null) return null;
      return release.version.isNewerThan(installed) ? release : null;
    } on Object {
      // Fail-silent on startup so offline/rate-limit never disrupts app usage.
      return null;
    }
  }

  /// Parses a GitHub `/releases/latest` JSON payload and strictly validates
  /// that the APK asset URL uses HTTPS on an official GitHub host.
  static AppReleaseInfo? parseReleaseJson(Map<String, dynamic> json) {
    if (json['draft'] == true || json['prerelease'] == true) return null;
    final tagName = (json['tag_name'] as String?)?.trim();
    if (tagName == null || tagName.isEmpty) return null;

    final version = AppVersion.tryParse(tagName);
    if (version == null) return null;

    final rawAssets = json['assets'];
    if (rawAssets is! List) return null;

    for (final item in rawAssets.whereType<Map<dynamic, dynamic>>()) {
      final name = (item['name'] as String?)?.trim() ?? '';
      final rawUrl = (item['browser_download_url'] as String?)?.trim() ?? '';
      if (!name.toLowerCase().endsWith('.apk') || rawUrl.isEmpty) continue;
      final uri = Uri.tryParse(rawUrl);
      if (uri == null ||
          uri.scheme != 'https' ||
          !_allowedApkHosts.contains(uri.host.toLowerCase())) {
        continue;
      }
      return AppReleaseInfo(
        tagName: tagName,
        version: version,
        apkDownloadUrl: uri,
        apkFileName: name,
        changelog: (json['body'] as String?)?.trim() ?? '',
      );
    }
    return null;
  }
}

/// Debug-only updater backed by a private JSON manifest supplied at build time
/// via `--dart-define=DEBUG_UPDATE_MANIFEST_URL=https://.../latest.json` (or
/// `--dart-define-from-file`). Never hardcodes the endpoint in source code.
class DebugManifestUpdateService extends AppUpdateService {
  const new({
    required super.dio,
    this.manifestUrl = defaultManifestUrl,
    super.loadInstalledVersion,
    super.installApk,
  });

  static const String defaultManifestUrl = String.fromEnvironment(
    'DEBUG_UPDATE_MANIFEST_URL',
  );

  final String manifestUrl;

  @override
  Future<AppReleaseInfo?> checkForUpdate() async {
    final manifestUri = Uri.tryParse(manifestUrl.trim());
    if (manifestUri == null ||
        manifestUri.scheme != 'https' ||
        manifestUri.host.isEmpty) {
      return null;
    }

    try {
      final installed = await getInstalledVersion();
      if (installed == null) return null;

      final response = await _dio.get<Map<String, dynamic>>(
        manifestUri.toString(),
        options: Options(
          headers: const <String, dynamic>{
            'Accept': 'application/json',
            'Cache-Control': 'no-cache',
          },
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
        ),
      );
      final data = response.data;
      if (data == null) return null;

      final release = parseManifestJson(data, allowedHost: manifestUri.host);
      if (release == null) return null;
      return release.version.isNewerThan(installed) ? release : null;
    } on Object {
      // Fail-silent on startup so offline/timeout never disrupts debug runs.
      return null;
    }
  }

  /// Parses a debug `latest.json` payload (`version`, `build_number`,
  /// `apk_url`, optional `updated_at`) and validates that `apk_url` uses HTTPS
  /// on [allowedHost] and points to a `.apk` file.
  static AppReleaseInfo? parseManifestJson(
    Map<String, dynamic> json, {
    required String allowedHost,
  }) {
    final rawVersion = (json['version'] as String?)?.trim();
    if (rawVersion == null || rawVersion.isEmpty) return null;

    final rawBuild = json['build_number'];
    final buildNumber = switch (rawBuild) {
      final int value when value > 0 => value,
      final String value => int.tryParse(value.trim()),
      _ => null,
    };
    if (buildNumber == null || buildNumber <= 0) return null;

    final version = AppVersion.tryParse(
      rawVersion,
      fallbackBuild: '$buildNumber',
    );
    if (version == null) return null;

    final rawApkUrl = (json['apk_url'] as String?)?.trim() ?? '';
    final apkUri = Uri.tryParse(rawApkUrl);
    final normalizedHost = allowedHost.trim().toLowerCase();
    if (apkUri == null ||
        normalizedHost.isEmpty ||
        apkUri.scheme != 'https' ||
        apkUri.host.toLowerCase() != normalizedHost ||
        !apkUri.path.toLowerCase().endsWith('.apk')) {
      return null;
    }

    final fileName = p.basename(apkUri.path);
    if (fileName.isEmpty || !fileName.toLowerCase().endsWith('.apk')) {
      return null;
    }

    final updatedAt = (json['updated_at'] as String?)?.trim() ?? '';
    final changelog = updatedAt.isNotEmpty
        ? 'Pembaruan debug tersedia ($updatedAt)'
        : '';

    return AppReleaseInfo(
      tagName: 'v$version (Debug)',
      version: version,
      apkDownloadUrl: apkUri,
      apkFileName: fileName,
      changelog: changelog,
    );
  }
}

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  final dio = ref.watch(publicDioProvider);
  if (kDebugMode) {
    return DebugManifestUpdateService(dio: dio);
  }
  return GitHubReleaseUpdateService(dio: dio);
});
