import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:surplus_share/app/router/app_router.dart';
import 'package:surplus_share/app/router/router_enum.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/features/location/data/device_push_token_service.dart';

/// Top-level background handler registered in `main.dart` for FCM messages
/// received while the app is backgrounded or terminated.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } on Object {
    // Graceful no-op if Firebase config is unavailable in this environment.
  }
}

/// Immutable, platform-agnostic representation of an incoming push message
/// so [FcmNotificationService] can be unit-tested without platform channels.
@immutable
class IncomingPushMessage {
  const new({this.title, this.body, this.data = const <String, dynamic>{}});

  factory fromRemoteMessage(RemoteMessage message) {
    final title =
        message.notification?.title ?? message.data['title']?.toString();
    final body = message.notification?.body ?? message.data['body']?.toString();
    return IncomingPushMessage(
      title: title?.trim(),
      body: body?.trim(),
      data: Map<String, dynamic>.unmodifiable(message.data),
    );
  }

  final String? title;
  final String? body;
  final Map<String, dynamic> data;
}

/// Thin gateway around [FirebaseMessaging] & [FlutterLocalNotificationsPlugin]
/// for testability and clean separation of platform plugins.
abstract interface class PushMessagingGateway {
  bool get isAvailable;

  Future<void> initializeLocalNotifications({
    required void Function(String? payload) onTapPayload,
  });

  Future<void> requestPermission();

  Future<void> register();

  Future<void> unregister();

  Stream<String> get onRegistered;

  Stream<IncomingPushMessage> get onForegroundMessage;

  Stream<IncomingPushMessage> get onMessageOpenedApp;

  Future<IncomingPushMessage?> getInitialMessage();

  Future<void> showForegroundNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  });
}

/// Production [PushMessagingGateway] backed by Firebase Messaging and
/// `flutter_local_notifications`.
class FirebasePushMessagingGateway implements PushMessagingGateway {
  new({FlutterLocalNotificationsPlugin? localNotifications})
    : _localNotifications =
          localNotifications ?? FlutterLocalNotificationsPlugin();

  static const String androidChannelId = 'surplus_share_alerts';
  static const String androidChannelName = 'Notifikasi Surplus Share';
  static const String androidChannelDescription =
      'Pemberitahuan listing surplus, reservasi, distribusi, dan verifikasi.';

  static const AndroidNotificationChannel _androidChannel =
      AndroidNotificationChannel(
        androidChannelId,
        androidChannelName,
        description: androidChannelDescription,
        importance: Importance.high,
      );

  final FlutterLocalNotificationsPlugin _localNotifications;

  @override
  bool get isAvailable {
    if (kIsWeb) return false;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
    return Firebase.apps.isNotEmpty;
  }

  @override
  Future<void> initializeLocalNotifications({
    required void Function(String? payload) onTapPayload,
  }) async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _localNotifications.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        onTapPayload(response.payload);
      },
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_androidChannel);
  }

  @override
  Future<void> requestPermission() async {
    await FirebaseMessaging.instance.requestPermission();
  }

  @override
  Future<void> register() async {
    await FirebaseMessaging.instance.register();
  }

  @override
  Future<void> unregister() async {
    await FirebaseMessaging.instance.unregister();
  }

  @override
  Stream<String> get onRegistered => FirebaseMessaging.instance.onRegistered;

  @override
  Stream<IncomingPushMessage> get onForegroundMessage =>
      FirebaseMessaging.onMessage.map(IncomingPushMessage.fromRemoteMessage);

  @override
  Stream<IncomingPushMessage> get onMessageOpenedApp => FirebaseMessaging
      .onMessageOpenedApp
      .map(IncomingPushMessage.fromRemoteMessage);

  @override
  Future<IncomingPushMessage?> getInitialMessage() async {
    final msg = await FirebaseMessaging.instance.getInitialMessage();
    return msg != null ? IncomingPushMessage.fromRemoteMessage(msg) : null;
  }

  @override
  Future<void> showForegroundNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      androidChannelId,
      androidChannelName,
      channelDescription: androidChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );
    await _localNotifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(android: androidDetails),
      payload: payload,
    );
  }
}

typedef RouteNavigator = void Function(String path);

/// Coordinates FCM initialization, foreground heads-up notifications, device
/// token registration/refresh via [DevicePushTokenService], logout cleanup,
/// and tap-to-navigate routing via `GoRouter`.
class FcmNotificationService {
  new({
    required this._gateway,
    required this._tokenService,
    required this._navigateTo,
  });

  final PushMessagingGateway _gateway;
  final DevicePushTokenService _tokenService;
  final RouteNavigator _navigateTo;

  bool _initialized = false;
  bool _disposed = false;
  int _nextNotificationId = 0;
  String? _currentToken;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<IncomingPushMessage>? _foregroundSub;
  StreamSubscription<IncomingPushMessage>? _openedAppSub;

  String? get currentToken => _currentToken;

  /// Resolves an FCM `data` payload into a valid internal shell `RouteEnum`
  /// path (excluding parameter-bearing routes such as checkout).
  static String resolveTargetRoute(Map<String, dynamic> data) {
    final explicitRoute = data['route']?.toString().trim() ?? '';
    if (_isAllowedNotificationRoute(explicitRoute)) {
      return explicitRoute;
    }
    final type = data['type']?.toString().trim().toLowerCase() ?? '';
    return switch (type) {
      'reservation' ||
      'payment' ||
      'pin' ||
      'distribution' => RouteEnum.reservations.path,
      'kyc' || 'role' || 'impact' => RouteEnum.impact.path,
      'nearby' || 'explore' => RouteEnum.explore.path,
      _ => RouteEnum.feed.path,
    };
  }

  static bool _isAllowedNotificationRoute(String path) {
    for (final route in RouteEnum.values) {
      if (route.path == path &&
          route.group == GroupCategory.shell &&
          route != RouteEnum.xenditCheckout &&
          route != RouteEnum.debugLogs) {
        return true;
      }
    }
    return false;
  }

  Future<void>? _initFuture;

  /// Initializes notification channels/listeners once and syncs the current
  /// FCM device token to the backend (`POST /me/notification-devices`).
  Future<void> initializeAndSyncToken() async {
    if (!_gateway.isAvailable || _disposed) return;

    try {
      if (!_initialized) {
        _initFuture ??= _initializeOnce();
        await _initFuture;
      }

      if (_disposed) return;
      await _gateway.register();
    } on Object {
      // Fail-silent so notification setup never blocks app startup.
    }
  }

  Future<void> _initializeOnce() async {
    try {
      await _gateway.initializeLocalNotifications(
        onTapPayload: (payload) {
          if (payload != null && _isAllowedNotificationRoute(payload)) {
            _navigateTo(payload);
          }
        },
      );
      if (_disposed) return;
      await _gateway.requestPermission();
      if (_disposed) return;

      _foregroundSub = _gateway.onForegroundMessage.listen(
        _handleForegroundMessage,
        onError: (_, _) {},
      );
      _openedAppSub = _gateway.onMessageOpenedApp.listen(
        _handleOpenedApp,
        onError: (_, _) {},
      );
      _tokenRefreshSub = _gateway.onRegistered.listen(
        (token) => unawaited(_registerToken(token)),
        onError: (_, _) {},
      );
      _initialized = true;

      final initialMessage = await _gateway.getInitialMessage();
      if (_disposed) return;
      if (initialMessage != null) {
        _handleOpenedApp(initialMessage);
      }
    } finally {
      if (!_initialized) _initFuture = null;
    }
  }

  /// Best-effort removal of this device's FCM token from the backend and
  /// local FCM unregistration on logout so another account can re-register.
  Future<void> unregisterCurrentToken() async {
    final token = _currentToken;
    _currentToken = null;
    try {
      if (token != null && token.isNotEmpty) {
        final devicesResult = await _tokenService.listDevices();
        final devices = devicesResult.getOrElse((_) => const []);
        for (final device in devices) {
          if (device.token == token && device.id.isNotEmpty) {
            await _tokenService.unregisterDevice(device.id);
          }
        }
      }
      if (_gateway.isAvailable) {
        await _gateway.unregister();
      }
    } on Object {
      // Best-effort cleanup; logout must always proceed.
    } finally {
      await dispose();
    }
  }

  Future<void> _registerToken(String rawToken) async {
    final token = rawToken.trim();
    if (token.isEmpty) return;
    _currentToken = token;
    await _tokenService.registerToken(token: token, platform: 'android');
  }

  Future<void> _handleForegroundMessage(IncomingPushMessage message) async {
    try {
      final title = message.title;
      final body = message.body;
      if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
        return;
      }
      final targetRoute = resolveTargetRoute(message.data);
      _nextNotificationId = (_nextNotificationId + 1) & 0x7fffffff;
      await _gateway.showForegroundNotification(
        id: _nextNotificationId,
        title: title?.isNotEmpty == true ? title! : 'Surplus Share',
        body: body ?? '',
        payload: targetRoute,
      );
    } on Object {
      // Never allow notification display failures to escape as unhandled
      // Zone errors on the stream listener.
    }
  }

  void _handleOpenedApp(IncomingPushMessage message) {
    final targetRoute = resolveTargetRoute(message.data);
    _navigateTo(targetRoute);
  }

  Future<void> dispose() async {
    _disposed = true;
    _initialized = false;
    await _tokenRefreshSub?.cancel();
    await _foregroundSub?.cancel();
    await _openedAppSub?.cancel();
    _tokenRefreshSub = null;
    _foregroundSub = null;
    _openedAppSub = null;
  }
}

final pushMessagingGatewayProvider = Provider<PushMessagingGateway>((ref) {
  return FirebasePushMessagingGateway();
});

final fcmNotificationServiceProvider = Provider<FcmNotificationService>((ref) {
  // Scope service lifecycle to the active authenticated user so logout or
  // session expiration immediately disposes stream subscriptions.
  ref.watch(currentUserIdProvider);
  final service = FcmNotificationService(
    gateway: ref.watch(pushMessagingGatewayProvider),
    tokenService: ref.watch(devicePushTokenServiceProvider),
    navigateTo: (path) => ref.read(appRouterProvider).go(path),
  );
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});
