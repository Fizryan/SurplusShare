import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:surplus_share/app/router/router_enum.dart';
import 'package:surplus_share/core/notification/fcm_notification_service.dart';
import 'package:surplus_share/features/location/data/device_push_token_service.dart';

class _MockDevicePushTokenService extends Mock
    implements DevicePushTokenService;

class _FakePushMessagingGateway implements PushMessagingGateway {
  new({this.isAvailable = true, this.initialMessage});

  @override
  final bool isAvailable;
  final IncomingPushMessage? initialMessage;

  final StreamController<String> registeredController =
      StreamController<String>.broadcast();
  final StreamController<IncomingPushMessage> foregroundController =
      StreamController<IncomingPushMessage>.broadcast();
  final StreamController<IncomingPushMessage> openedAppController =
      StreamController<IncomingPushMessage>.broadcast();

  void Function(String? payload)? onTapPayload;
  bool permissionRequested = false;
  bool failNextInit = false;
  int unregisterCalls = 0;
  final List<({int id, String title, String body, String? payload})>
  shownNotifications = [];

  @override
  Future<void> initializeLocalNotifications({
    required void Function(String? payload) onTapPayload,
  }) async {
    if (failNextInit) {
      failNextInit = false;
      throw StateError('Transient init failure');
    }
    this.onTapPayload = onTapPayload;
  }

  @override
  Future<void> requestPermission() async {
    permissionRequested = true;
  }

  @override
  Future<void> register() async {
    registeredController.add('fcm-token-initial');
  }

  @override
  Future<void> unregister() async {
    unregisterCalls++;
  }

  @override
  Stream<String> get onRegistered => registeredController.stream;

  @override
  Stream<IncomingPushMessage> get onForegroundMessage =>
      foregroundController.stream;

  @override
  Stream<IncomingPushMessage> get onMessageOpenedApp =>
      openedAppController.stream;

  @override
  Future<IncomingPushMessage?> getInitialMessage() async => initialMessage;

  @override
  Future<void> showForegroundNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    shownNotifications.add((
      id: id,
      title: title,
      body: body,
      payload: payload,
    ));
  }

  Future<void> close() async {
    await registeredController.close();
    await foregroundController.close();
    await openedAppController.close();
  }
}

void main() {
  group('FcmNotificationService', () {
    test('resolveTargetRoute maps explicit routes and notification types', () {
      expect(
        FcmNotificationService.resolveTargetRoute(const {'route': '/impact'}),
        RouteEnum.impact.path,
      );
      expect(
        FcmNotificationService.resolveTargetRoute(const {'route': '/login'}),
        RouteEnum.feed.path,
      );
      expect(
        FcmNotificationService.resolveTargetRoute(const {
          'type': 'reservation',
        }),
        RouteEnum.reservations.path,
      );
      expect(
        FcmNotificationService.resolveTargetRoute(const {'type': 'kyc'}),
        RouteEnum.impact.path,
      );
      expect(
        FcmNotificationService.resolveTargetRoute(const {'type': 'nearby'}),
        RouteEnum.explore.path,
      );
      expect(
        FcmNotificationService.resolveTargetRoute(const <String, dynamic>{}),
        RouteEnum.feed.path,
      );
    });

    test('initializes, registers token, refreshes token, shows foreground '
        'notification, navigates on tap, and unregisters on logout', () async {
      final gateway = _FakePushMessagingGateway(
        initialMessage: const IncomingPushMessage(
          title: 'Reservasi Baru',
          body: 'Ada pesanan baru.',
          data: {'type': 'reservation'},
        ),
      );
      addTearDown(gateway.close);

      final tokenService = _MockDevicePushTokenService();
      when(
        () => tokenService.registerToken(
          token: any(named: 'token'),
          platform: any(named: 'platform'),
        ),
      ).thenAnswer((_) async => const Right(null));
      when(tokenService.listDevices).thenAnswer(
        (_) async => const Right([
          NotificationDevice(
            id: 'dev-99',
            token: 'fcm-token-refreshed',
            platform: 'android',
          ),
        ]),
      );
      when(() => tokenService.unregisterDevice('dev-99'))
          .thenAnswer((_) async => const Right(null));

      final navigatedRoutes = <String>[];
      final service = FcmNotificationService(
        gateway: gateway,
        tokenService: tokenService,
        navigateTo: navigatedRoutes.add,
      );
      addTearDown(service.dispose);

      await service.initializeAndSyncToken();
      await Future<void>.delayed(Duration.zero);

      expect(gateway.permissionRequested, isTrue);
      expect(navigatedRoutes, [RouteEnum.reservations.path]);
      verify(
        () => tokenService.registerToken(
          token: 'fcm-token-initial',
          platform: 'android',
        ),
      ).called(1);

      // Foreground message shows local heads-up notification.
      gateway.foregroundController.add(
        const IncomingPushMessage(
          title: 'Donasi Tersedia',
          body: '10 porsi roti di dekat Anda',
          data: {'type': 'nearby'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(gateway.shownNotifications, hasLength(1));
      expect(gateway.shownNotifications.first.title, 'Donasi Tersedia');
      expect(gateway.shownNotifications.first.payload, RouteEnum.explore.path);

      // Tapping local notification navigates via GoRouter callback.
      gateway.onTapPayload?.call(RouteEnum.explore.path);
      expect(navigatedRoutes.last, RouteEnum.explore.path);

      // Token refresh re-registers with backend.
      gateway.registeredController.add('fcm-token-refreshed');
      await Future<void>.delayed(Duration.zero);
      verify(
        () => tokenService.registerToken(
          token: 'fcm-token-refreshed',
          platform: 'android',
        ),
      ).called(1);

      // Logout unregisters token, unregisters FCM, and cancels listeners.
      await service.unregisterCurrentToken();
      verify(() => tokenService.unregisterDevice('dev-99')).called(1);
      expect(gateway.unregisterCalls, 1);
      expect(service.currentToken, isNull);

      // Token refresh while logged out must NOT call registerToken.
      gateway.registeredController.add('fcm-token-while-logged-out');
      await Future<void>.delayed(Duration.zero);
      verifyNever(
        () => tokenService.registerToken(
          token: 'fcm-token-while-logged-out',
          platform: any(named: 'platform'),
        ),
      );
    });

    test(
      'retries initialization cleanly after a transient startup failure',
      () async {
        final gateway = _FakePushMessagingGateway()..failNextInit = true;
        addTearDown(gateway.close);
        final tokenService = _MockDevicePushTokenService();
        when(
          () => tokenService.registerToken(
            token: any(named: 'token'),
            platform: any(named: 'platform'),
          ),
        ).thenAnswer((_) async => const Right(null));

        final service = FcmNotificationService(
          gateway: gateway,
          tokenService: tokenService,
          navigateTo: (_) {},
        );
        addTearDown(service.dispose);

        // First attempt fails transiently — must not latch _initialized.
        await service.initializeAndSyncToken();
        expect(gateway.permissionRequested, isFalse);

        // Second attempt succeeds and registers token.
        await service.initializeAndSyncToken();
        await Future<void>.delayed(Duration.zero);
        expect(gateway.permissionRequested, isTrue);
        verify(
          () => tokenService.registerToken(
            token: 'fcm-token-initial',
            platform: 'android',
          ),
        ).called(1);
      },
    );

    test('gracefully no-ops when Firebase is unavailable', () async {
      final gateway = _FakePushMessagingGateway(isAvailable: false);
      addTearDown(gateway.close);
      final tokenService = _MockDevicePushTokenService();
      final service = FcmNotificationService(
        gateway: gateway,
        tokenService: tokenService,
        navigateTo: (_) {},
      );
      addTearDown(service.dispose);

      await service.initializeAndSyncToken();

      expect(gateway.permissionRequested, isFalse);
      verifyNever(
        () => tokenService.registerToken(
          token: any(named: 'token'),
          platform: any(named: 'platform'),
        ),
      );
    });
  });
}
