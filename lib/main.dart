import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:logger/logger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/app.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/config/api_config.dart';
import 'package:surplus_share/core/config/logger_config.dart';
import 'package:surplus_share/core/logging/debug_log_buffer.dart';
import 'package:surplus_share/core/notification/fcm_notification_service.dart';
import 'package:surplus_share/core/utils/constants/box_strings.dart';

Future<void> main() async {
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  if (!kDebugMode) {
    try {
      const ApiConfig.fromEnvironment().validate();
    } on Object catch (e, stack) {
      FlutterNativeSplash.remove();
      LoggerConfig.logger.e(
        'Konfigurasi API rilis tidak valid saat startup.',
        error: e,
        stackTrace: stack,
      );
      runApp(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Konfigurasi server aplikasi tidak valid. '
                  'Hubungi tim dukungan untuk pembaruan aplikasi.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      );
      return;
    }
  }

  GoogleFonts.config.allowRuntimeFetching = true;

  final logger = LoggerConfig.logger;
  _setupGlobalErrorHandling(logger);
  _installDebugPrintCapture();

  if (!kIsWeb) {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } on Object catch (e) {
      logger.w(
        'Firebase belum terkonfigurasi (google-services.json tidak ditemukan '
        'atau belum valid); FCM dinonaktifkan: $e',
      );
    }
  }

  try {
    await Hive.initFlutter();
    await Future.wait<Box<dynamic>>([
      Hive.openBox<dynamic>(HiveBoxes.settingsBox),
      _openEncryptedCacheBox(),
    ]);
    FlutterNativeSplash.remove();

    const logProviders = bool.fromEnvironment('LOG_PROVIDERS');
    runApp(
      ProviderScope(
        observers: [if (kDebugMode && logProviders) _RiverpodObserver(logger)],
        child: const MainApp(),
      ),
    );
  } on Object catch (e, stack) {
    FlutterNativeSplash.remove();
    logger.e(
      '[${e.runtimeType}]: Gagal inisiasi database Hive saat startup.',
      error: e,
      stackTrace: stack,
    );

    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text(
              'Gagal memuat data aplikasi, silahkan coba restart aplikasi.',
            ),
          ),
        ),
      ),
    );
  }
}

Future<Box<dynamic>> _openEncryptedCacheBox() async {
  const keyName = 'hive_cache_aes_key_v1';
  List<int>? keyBytes;
  var keyPersisted = false;
  try {
    final encoded = await appSecureStorage.read(key: keyName);
    if (encoded != null && encoded.isNotEmpty) {
      final decoded = base64Url.decode(encoded);
      if (decoded.length == 32) {
        keyBytes = decoded;
        keyPersisted = true;
      }
    }
    if (keyBytes == null) {
      keyBytes = Hive.generateSecureKey();
      await appSecureStorage.write(
        key: keyName,
        value: base64UrlEncode(keyBytes),
      );
      keyPersisted = true;
    }
  } on Object {
    keyBytes = null;
    keyPersisted = false;
  }

  final cipher = keyBytes != null ? HiveAesCipher(keyBytes) : null;
  try {
    return await Hive.openBox<dynamic>(
      HiveBoxes.cacheBox,
      encryptionCipher: cipher,
      compactionStrategy: (entries, deletedEntries) =>
          deletedEntries > 20 && deletedEntries / entries > 0.2,
    );
  } on Object {
    if (!keyPersisted || cipher == null) rethrow;
    // One-time safe migration from legacy unencrypted cacheBox.
    await Hive.deleteBoxFromDisk(HiveBoxes.cacheBox);
    return await Hive.openBox<dynamic>(
      HiveBoxes.cacheBox,
      encryptionCipher: cipher,
      compactionStrategy: (entries, deletedEntries) =>
          deletedEntries > 20 && deletedEntries / entries > 0.2,
    );
  }
}

void _installDebugPrintCapture() {
  if (!kDebugMode) return;
  final originalDebugPrint = debugPrint;
  debugPrint = (message, {wrapWidth}) {
    originalDebugPrint(message, wrapWidth: wrapWidth);
    if (message == null || message.trim().isEmpty) return;
    final lower = message.toLowerCase();
    final level =
        lower.contains('exception') ||
            lower.contains('error') ||
            lower.contains('failed')
        ? DebugLogLevel.error
        : lower.contains('warn')
        ? DebugLogLevel.warning
        : DebugLogLevel.debug;
    DebugLogBuffer.instance.record(
      level: level,
      source: 'debugPrint',
      message: message,
    );
  };
}

void _setupGlobalErrorHandling(Logger logger) {
  FlutterError.onError = (details) {
    if (kDebugMode) {
      FlutterError.presentError(details);
      logger.e(
        '[${details.runtimeType}]: ${details.exception}',
        error: details.exception,
        stackTrace: details.stack,
      );
    } else {
      logger.e('[FlutterError]: ${details.exception.runtimeType}');
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    if (kDebugMode) {
      logger.e(
        '[${error.runtimeType}]: $error',
        error: error,
        stackTrace: stack,
      );
    } else {
      logger.e('[PlatformError]: ${error.runtimeType}');
    }
    return true;
  };
}

final class _RiverpodObserver extends ProviderObserver {
  new(this._logger);

  final Logger _logger;

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousState,
    Object? newValue,
  ) {
    final label = context.provider.name ?? '${context.provider.runtimeType}';
    if (label.contains('countdown') || label.contains('StreamProvider')) {
      return;
    }
    _logger.d('[_RiverpodObserver] updated $label');
  }

  @override
  void didDisposeProvider(ProviderObserverContext context) {
    _logger.d(
      '[_RiverpodObserver] disposed '
      '${context.provider.name ?? context.provider.runtimeType}',
    );
  }
}
