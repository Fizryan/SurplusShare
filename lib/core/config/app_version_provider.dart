import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Reads the installed app version and build number from platform metadata
/// (`pubspec.yaml`), cached for the lifetime of the app.
final appVersionInfoProvider = FutureProvider<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    final version = info.version.trim();
    final build = info.buildNumber.trim();
    if (version.isEmpty) return '—';
    return build.isEmpty ? 'v$version' : 'v$version (build $build)';
  } on Object {
    return '—';
  }
});
