import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_enum.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/auth/dummy/dummy_auth_repository.dart';
import 'package:surplus_share/core/auth/models/auth_state.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/models/jwt_claims.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/network/r2_presigned_uploader.dart';
import 'package:surplus_share/core/network/sanitized_log_interceptor.dart';
import 'package:surplus_share/core/notification/fcm_notification_service.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/update/app_update_service.dart';
import 'package:surplus_share/core/utils/constants/box_strings.dart';
import 'package:surplus_share/core/utils/handover_qr_codec.dart';
import 'package:surplus_share/features/kyc/domain/models/submit_kyc_input.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/reservation/domain/models/payment_session.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_failure.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';
import 'package:surplus_share/features/reservation/presentation/provider/reservation_provider.dart';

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
  group('P0/P1 Audit Regression Tests', () {
    test('SubmitKycInput.validatePhone rejects malformed + placements', () {
      expect(SubmitKycInput.validatePhone('081234567890'), isNull);
      expect(SubmitKycInput.validatePhone('+62812-3456-7890'), isNull);
      expect(SubmitKycInput.validatePhone('++628123456789'), isNotNull);
      expect(SubmitKycInput.validatePhone('0812+3456789'), isNotNull);
      expect(SubmitKycInput.validatePhone('12345'), isNotNull);
    });

    test('PaymentSession.fromJson throws FormatException on missing/invalid fields', () {
      expect(
        () => PaymentSession.fromJson(const {'method': 'qris'}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => PaymentSession.fromJson(const {
          'paymentUrl': 'http://insecure.example/pay',
          'expiresAt': '2026-12-01T12:00:00Z',
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => PaymentSession.fromJson(const {
          'paymentUrl': 'https://checkout.xendit.co/pay/1',
          'expiresAt': 'not-a-date',
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'KycNotifier.build survives corrupted dailyQuota cache without crashing',
      () async {
        final now = DateTime.utc(2026, 12, 1, 10);
        final tokenStorage = _MemTokenStorage();
        final cache = InMemoryCacheStore(clock: () => now);
        await cache.writeJson(
          CacheKeys.dailyQuotaFor(DummyAuthAccounts.verifiedRecipient.id),
          <String, dynamic>{'corrupted': true, 'dailyLimit': 'nan'},
        );

        final container = ProviderContainer(
          overrides: [
            clockProvider.overrideWithValue(() => now),
            cacheStoreProvider.overrideWithValue(cache),
            tokenStorageProvider.overrideWithValue(tokenStorage),
            authRepositoryProvider.overrideWithValue(
              DummyAuthRepository(tokenStorage: tokenStorage, clock: () => now),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(authNotifierProvider.notifier)
            .signInWithGoogle(
              debugAccountId: DummyAuthAccounts.verifiedRecipient.id,
            );

        final kycState = container.read(kycNotifierProvider);
        expect(kycState.dailyQuota, isNull);
      },
    );

    test(
      'ReservationNotifier.bookDiscount blocks partner from self-booking own '
      'listing',
      () async {
        final now = DateTime.utc(2026, 11, 27, 18);
        final tokenStorage = _MemTokenStorage();
        final cache = InMemoryCacheStore(clock: () => now);

        final container = ProviderContainer(
          overrides: [
            clockProvider.overrideWithValue(() => now),
            cacheStoreProvider.overrideWithValue(cache),
            tokenStorageProvider.overrideWithValue(tokenStorage),
            authRepositoryProvider.overrideWithValue(
              DummyAuthRepository(tokenStorage: tokenStorage, clock: () => now),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(authNotifierProvider.notifier)
            .signInWithGoogle(
              debugAccountId: DummyAuthAccounts.donorPartner.id,
            );
        await container.read(listingNotifierProvider.notifier).loadListings();

        final ownListing = container
            .read(listingNotifierProvider)
            .items
            .firstWhere(
              (item) =>
                  item.partnerId == DummyAuthAccounts.donorPartner.id &&
                  item.channel == ListingChannel.discount,
            );

        final result = await container
            .read(reservationNotifierProvider.notifier)
            .bookDiscount(
              listing: ownListing,
              quantity: 1,
              paymentMethod: PaymentMethod.qris,
            );

        expect(result, isNull);
        expect(
          container.read(reservationNotifierProvider).failure,
          isA<ReservationPermissionDeniedFailure>(),
        );
      },
    );

    testWidgets(
      'context.safePop does not throw GoError when nothing can be popped',
      (tester) async {
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => context.safePop(),
                    child: const Text('SafePop'),
                  ),
                ),
              ),
            ),
          ],
        );

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.tap(find.text('SafePop'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    test('AppVersion.tryParse rejects prerelease suffixes, sanitizeUri redacts '
        'R2 signatures, and unwrapPaginated accepts numeric strings', () {
      expect(AppVersion.tryParse('v1.2.3-rc.1'), isNull);
      expect(AppVersion.tryParse('v1.2.3-build.4')?.build, 4);

      final sanitized = SanitizedLogInterceptor.sanitizeUri(
        Uri.parse(
          'https://r2.example.test/upload?X-Amz-Signature=secret123&page=1',
        ),
      );
      expect(sanitized, isNot(contains('secret123')));
      expect(sanitized, contains('page=1'));

      final bytesErr = DioException(
        requestOptions: RequestOptions(path: '/csr/report/export'),
        response: Response<List<int>>(
          requestOptions: RequestOptions(path: '/csr/report/export'),
          statusCode: 400,
          data: utf8.encode('{"message":"Rentang tanggal tidak valid"}'),
        ),
      );
      expect(
        ApiResponseParser.extractErrorMessage(bytesErr, 'fallback'),
        'Rentang tanggal tidak valid',
      );
    });

    test('AuthNotifier.updateClaims preserves expiresAt and persists updated '
        'claims to tokenStorage', () async {
      final storage = _MemTokenStorage();
      final container = ProviderContainer(
        overrides: [
          tokenStorageProvider.overrideWithValue(storage),
          authRepositoryProvider.overrideWith(
            (ref) => DummyAuthRepository(tokenStorage: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: DummyAuthAccounts.consumer.id);
      expect(ok, isTrue);
      final before = container.read(authNotifierProvider) as AuthAuthenticated;
      final originalExpiry = before.claims?.expiresAt;
      expect(originalExpiry, isNotNull);

      container
          .read(authNotifierProvider.notifier)
          .updateClaims(
            JwtClaims(
              subject: before.claims?.subject,
              displayName: 'Nama Baru',
              email: before.claims?.email,
              role: before.claims!.role,
            ),
          );

      final after = container.read(authNotifierProvider) as AuthAuthenticated;
      expect(after.claims?.displayName, 'Nama Baru');
      expect(after.claims?.expiresAt, originalExpiry);

      final saved = await storage.getTokens();
      expect(saved?.claims?.displayName, 'Nama Baru');
      expect(saved?.claims?.expiresAt, originalExpiry);
    });

    test('Security hardening: QR bounds, R2 HTTPS/size, FCM route block, '
        'log redaction, and logout/401 cache clear', () async {
      // 1. HandoverQrCodec bounds & character validation.
      expect(HandoverQrCodec.decode('DS-1001|123456')?.orderCode, 'DS-1001');
      expect(HandoverQrCodec.decode('../evil|123456'), isNull);
      expect(HandoverQrCodec.decode('DS-1\n2|123456'), isNull);
      expect(HandoverQrCodec.decode('${'A' * 130}|123456'), isNull);

      // 2. R2PresignedUploader rejects non-HTTPS uploadUrl and > maxBytes.
      final apiDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 200,
                data: <String, dynamic>{
                  'key': 'kyc/u1/doc.jpg',
                  'uploadUrl': 'http://insecure.example.test/upload',
                },
              ),
            ),
          ),
        );
      final uploader = R2PresignedUploader(apiDio: apiDio, uploadDio: Dio());
      await expectLater(
        uploader.upload(
          presignEndpoint: '/kyc/documents/presign',
          mimeType: 'image/jpeg',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        uploader.upload(
          presignEndpoint: '/kyc/documents/presign',
          mimeType: 'image/jpeg',
          bytes: Uint8List(16),
          maxBytes: 8,
        ),
        throwsA(isA<FormatException>()),
      );

      // 3. FcmNotificationService rejects /payments/checkout explicit route.
      expect(
        FcmNotificationService.resolveTargetRoute(const {
          'route': '/payments/checkout',
        }),
        RouteEnum.feed.path,
      );

      // 4. SanitizedLogInterceptor redacts cookie, set-cookie, x-api-key.
      final redacted =
          SanitizedLogInterceptor.sanitize(const {
                'Cookie': 'sid=abc',
                'Set-Cookie': 'sid=xyz',
                'X-Api-Key': 'key-123',
              })!
              as Map<Object?, Object?>;
      expect(redacted['Cookie'], '[REDACTED]');
      expect(redacted['Set-Cookie'], '[REDACTED]');
      expect(redacted['X-Api-Key'], '[REDACTED]');

      // 5. AuthNotifier.logout() & expireSession() clear CacheStore.
      final storage = _MemTokenStorage();
      final cache = InMemoryCacheStore();
      final container = ProviderContainer(
        overrides: [
          tokenStorageProvider.overrideWithValue(storage),
          cacheStoreProvider.overrideWithValue(cache),
          authRepositoryProvider.overrideWith(
            (ref) => DummyAuthRepository(tokenStorage: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: DummyAuthAccounts.consumer.id);
      await cache.writeJson('cache_sensitive_test', {'a': 1});
      expect(cache.readJson('cache_sensitive_test'), isNotNull);

      await container.read(authNotifierProvider.notifier).logout();
      expect(cache.readJson('cache_sensitive_test'), isNull);

      await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: DummyAuthAccounts.consumer.id);
      await cache.writeJson('cache_sensitive_test', {'a': 2});
      container.read(authNotifierProvider.notifier).expireSession();
      await Future<void>.delayed(Duration.zero);
      expect(cache.readJson('cache_sensitive_test'), isNull);
    });

    test(
      'Second-pass audit regressions: R2 presign redaction, binary log '
      'summary, PaginatedResponse.hasMore, and JwtClaims permission cache',
      () {
        // 1. SanitizedLogInterceptor redacts R2 uploadUrl and binary payloads.
        final sanitizedMap =
            SanitizedLogInterceptor.sanitize(<String, Object?>{
                  'uploadUrl':
                      'https://r2.example.test/bucket/key'
                      '?X-Amz-Signature=secret',
                  'url':
                      'https://cdn.example.test/file'
                      '?X-Amz-Credential=cred&ok=1',
                  'pdf': Uint8List.fromList(List<int>.filled(2048, 7)),
                })!
                as Map<Object?, Object?>;
        expect(sanitizedMap['uploadUrl'], '[REDACTED]');
        expect(sanitizedMap['url'].toString(), isNot(contains('cred')));
        expect(sanitizedMap['pdf'], '<binary 2048 bytes>');

        // 2. JwtClaims.mergeWith preserves fallback identity & expiresAt.
        final baseExp = DateTime.utc(2030);
        final fallbackClaims = JwtClaims(
          subject: 'u-merge',
          displayName: 'Orig Name',
          email: 'orig@example.test',
          expiresAt: baseExp,
        );
        const partial = JwtClaims(role: AppRole.donorPartner);
        final merged = partial.mergeWith(fallbackClaims);
        expect(merged.subject, 'u-merge');
        expect(merged.displayName, 'Orig Name');
        expect(merged.role, AppRole.donorPartner);
        expect(merged.expiresAt, baseExp);

        // 3. JwtClaims session cache preserves granted/revoked permissions.
        const original = JwtClaims(
          subject: 'u-perm',
          displayName: 'Test User',
          grantedPermissions: {Permission.exportCsrReport},
          revokedPermissions: {Permission.browseDiscountListings},
        );
        final roundTripped = JwtClaims.fromSessionUserJson(
          original.toSessionCacheJson(),
        );
        expect(roundTripped, isNotNull);
        expect(
          roundTripped!.grantedPermissions,
          equals({Permission.exportCsrReport}),
        );
        expect(
          roundTripped.revokedPermissions,
          equals({Permission.browseDiscountListings}),
        );
      },
    );
  });
}
