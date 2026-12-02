import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/auth/dummy/dummy_auth_repository.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/shared/service/snackbar_service.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/pickup_window.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/reservation/data/payment_gateway_service.dart';
import 'package:surplus_share/features/reservation/domain/models/payment_session.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';
import 'package:surplus_share/features/reservation/presentation/provider/reservation_provider.dart';
import 'package:surplus_share/features/reservation/presentation/widgets/reservation_card.dart';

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

class _Rejecting502PaymentGateway implements PaymentGatewayService {
  @override
  Future<PaymentSession> createCheckoutSession({
    required String reservationId,
    required PaymentMethod method,
    required int amount,
    required DateTime expiresAt,
  }) {
    final req = RequestOptions(path: '/reservations/$reservationId/pay');
    throw DioException(
      requestOptions: req,
      response: Response<Map<String, dynamic>>(
        requestOptions: req,
        statusCode: 502,
        data: const {'message': 'Payment gateway rejected the session'},
      ),
      type: DioExceptionType.badResponse,
    );
  }
}

void main() {
  group('15-Minute Payment Timer, Auto-Cancel, 502 & Snackbar SSOT', () {
    test(
      'Reservation.paymentExpiresAt enforces 15-minute deadline even without '
      'paymentSession',
      () {
        final createdAt = DateTime.utc(2026, 12, 2, 10);
        final res = Reservation(
          id: 'res-1',
          listingId: 'lst-1',
          listingTitle: 'Paket Nasi',
          partnerId: 'p-1',
          customerId: 'u-1',
          channel: ListingChannel.discount,
          quantity: 1,
          totalAmount: 15000,
          pickupWindow: PickupWindow(
            start: createdAt,
            end: createdAt.add(const Duration(hours: 2)),
          ),
          status: ReservationStatus.pendingPayment,
          createdAt: createdAt,
        );

        expect(
          res.paymentExpiresAt,
          createdAt.add(const Duration(minutes: 15)),
        );
        expect(
          res.effectiveStatus(now: createdAt.add(const Duration(minutes: 14))),
          ReservationStatus.pendingPayment,
        );
        expect(
          res.effectiveStatus(now: createdAt.add(const Duration(minutes: 15))),
          ReservationStatus.expired,
        );
      },
    );

    test('ReservationNotifier.cancelExpiredPendingPayments auto-cancels unpaid '
        'reservations after 15 minutes and releases stock', () async {
      var currentNow = DateTime.utc(2026, 12, 2, 10);
      final tokenStorage = _MemTokenStorage();
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => currentNow),
          cacheStoreProvider.overrideWithValue(
            InMemoryCacheStore(clock: () => currentNow),
          ),
          tokenStorageProvider.overrideWithValue(tokenStorage),
          authRepositoryProvider.overrideWithValue(
            DummyAuthRepository(
              tokenStorage: tokenStorage,
              clock: () => currentNow,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: DummyAuthAccounts.consumer.id);
      await container.read(listingNotifierProvider.notifier).loadListings();
      final listing = container
          .read(listingNotifierProvider)
          .items
          .firstWhere((e) => e.id == 'lst-flash-1');
      final stockBefore = listing.remainingQuantity;

      final created = await container
          .read(reservationNotifierProvider.notifier)
          .bookDiscount(
            listing: listing,
            quantity: 2,
            paymentMethod: PaymentMethod.qris,
          );
      expect(created, isNotNull);
      expect(
        container
            .read(listingNotifierProvider)
            .items
            .firstWhere((e) => e.id == 'lst-flash-1')
            .remainingQuantity,
        stockBefore - 2,
      );

      // Advance clock by 16 minutes -> unpaid reservation expires.
      currentNow = currentNow.add(const Duration(minutes: 16));
      final cancelledCount = await container
          .read(reservationNotifierProvider.notifier)
          .cancelExpiredPendingPayments();

      expect(cancelledCount, 1);
      final updatedRes = container
          .read(reservationNotifierProvider)
          .myItems
          .firstWhere((r) => r.id == created!.id);
      expect(
        updatedRes.status,
        anyOf(ReservationStatus.cancelled, ReservationStatus.expired),
      );
      expect(
        container
            .read(listingNotifierProvider)
            .items
            .firstWhere((e) => e.id == 'lst-flash-1')
            .remainingQuantity,
        stockBefore,
      );
    });

    test('createPaymentSession maps 502 gateway rejection to clear actionable '
        'message', () async {
      final now = DateTime.utc(2026, 12, 2, 10);
      final tokenStorage = _MemTokenStorage();
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          cacheStoreProvider.overrideWithValue(
            InMemoryCacheStore(clock: () => now),
          ),
          tokenStorageProvider.overrideWithValue(tokenStorage),
          authRepositoryProvider.overrideWithValue(
            DummyAuthRepository(tokenStorage: tokenStorage, clock: () => now),
          ),
          paymentGatewayServiceProvider.overrideWithValue(
            _Rejecting502PaymentGateway(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: DummyAuthAccounts.consumer.id);

      final session = await container
          .read(reservationNotifierProvider.notifier)
          .createPaymentSession('res-502');
      expect(session, isNull);
      expect(
        container.read(reservationNotifierProvider).failure?.message,
        contains('502'),
      );
    });

    testWidgets('ReservationCard renders 15-minute payment countdown chip for '
        'pendingPayment', (tester) async {
      final createdAt = DateTime.utc(2026, 12, 2, 10);
      final res = Reservation(
        id: 'res-timer-1',
        listingId: 'lst-1',
        listingTitle: 'Paket Roti Sore',
        partnerId: 'p-1',
        customerId: 'u-1',
        channel: ListingChannel.discount,
        quantity: 1,
        totalAmount: 15000,
        pickupWindow: PickupWindow(
          start: createdAt,
          end: createdAt.add(const Duration(hours: 2)),
        ),
        status: ReservationStatus.pendingPayment,
        createdAt: createdAt,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReservationCard(
              reservation: res,
              now: createdAt.add(const Duration(minutes: 5)),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('reservation_payment_countdown_res-timer-1')),
        findsOneWidget,
      );
      expect(find.text('Batas bayar: 10:00'), findsOneWidget);
    });

    testWidgets('SnackbarService deduplicates identical rapid messages', (
      tester,
    ) async {
      final service = SnackbarService();
      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: service.scaffoldKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );
      await tester.pump();

      service
        ..showError('Gagal memproses pembayaran')
        ..showError('Gagal memproses pembayaran');
      await tester.pump();

      expect(find.text('Gagal memproses pembayaran'), findsOneWidget);
    });
  });
}
