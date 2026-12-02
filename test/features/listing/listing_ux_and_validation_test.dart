import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/auth/dummy/dummy_auth_repository.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/service/snackbar_service.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/features/listing/data/remote_listing_repository.dart';
import 'package:surplus_share/features/listing/domain/models/create_listing_input.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/listing_failure.dart';
import 'package:surplus_share/features/listing/domain/models/pickup_window.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/listing/presentation/widgets/create_listing_sheet.dart';
import 'package:surplus_share/features/listing/presentation/widgets/listing_card.dart';
import 'package:surplus_share/features/location/domain/models/geo_point.dart';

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

Widget _wrapRouter(ProviderContainer container, Widget child) {
  final snackbar = container.read(snackbarServiceProvider);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(body: child),
      ),
    ],
  );
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      scaffoldMessengerKey: snackbar.scaffoldKey,
      routerConfig: router,
    ),
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 1, 9);

  ProviderContainer makeContainer() {
    final tokenStorage = _MemTokenStorage();
    return ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(() => now),
        cacheStoreProvider.overrideWithValue(
          InMemoryCacheStore(clock: () => now),
        ),
        tokenStorageProvider.overrideWithValue(tokenStorage),
        authRepositoryProvider.overrideWithValue(
          DummyAuthRepository(tokenStorage: tokenStorage, clock: () => now),
        ),
        snackbarServiceProvider.overrideWithValue(SnackbarService()),
      ],
    );
  }

  group('Listing UX, Validation & Detail Sheet', () {
    test('FoodSafetyDeclaration validates and serializes Halal MUI code', () {
      expect(FoodSafetyDeclaration.validateHalalCertificateCode(''), isNotNull);
      expect(
        FoodSafetyDeclaration.validateHalalCertificateCode('123'),
        isNotNull,
      );
      expect(
        FoodSafetyDeclaration.validateHalalCertificateCode(
          'ID31110000123450123',
        ),
        isNull,
      );

      final safety = FoodSafetyDeclaration(
        halalStatus: HalalStatus.halalCertified,
        halalCertificateCode: 'ID31110000123450123',
        category: FoodCategory.bakery,
        safeUntil: now.add(const Duration(hours: 6)),
        hygieneConfirmed: true,
      );
      final parsed = FoodSafetyDeclaration.fromJson(safety.toJson());
      expect(parsed.halalCertificateCode, 'ID31110000123450123');
      expect(parsed, safety);
    });

    testWidgets(
      'CreateListingSheet enforces mandatory photo, Halal MUI code, and '
      'flexible timer presets/steppers',
      (tester) async {
        final container = makeContainer();
        addTearDown(container.dispose);

        await container
            .read(authNotifierProvider.notifier)
            .signInWithGoogle(
              debugAccountId: DummyAuthAccounts.donorPartner.id,
            );

        await tester.pumpWidget(
          _wrapRouter(container, const CreateListingSheet()),
        );
        await tester.pumpAndSettle();

        // Halal MUI is default, so store Halal MUI banner must be visible
        // (and no per-listing text input is repeated).
        expect(
          find.byKey(const Key('create_listing_store_halal_banner')),
          findsOneWidget,
        );

        // Switching to Ramah Halal hides the store MUI banner.
        await tester.ensureVisible(
          find.byKey(const Key('halal_status_halalFriendly')),
        );
        await tester.tap(find.byKey(const Key('halal_status_halalFriendly')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('create_listing_store_halal_banner')),
          findsNothing,
        );

        // Switching back to Halal MUI shows the missing-code warning banner,
        // and once the store Halal MUI code is configured in Account Setup,
        // the warning banner disappears to keep the upload form clean.
        await tester.tap(find.byKey(const Key('halal_status_halalCertified')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('create_listing_store_halal_banner')),
          findsOneWidget,
        );

        await container
            .read(partnerHalalCertificateProvider.notifier)
            .saveCode('ID31110000123450123');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('create_listing_store_halal_banner')),
          findsNothing,
        );

        // Simplified timer presets: 1 jam, 2 jam, 4 jam, 6 jam + Atur Jam.
        await tester.ensureVisible(find.byKey(const Key('timer_preset_60')));
        await tester.tap(find.byKey(const Key('timer_preset_60')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Durasi: 1 jam'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('timer_preset_240')));
        await tester.tap(find.byKey(const Key('timer_preset_240')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Durasi: 4 jam'), findsOneWidget);
        expect(find.byKey(const Key('timer_pick_end_time')), findsOneWidget);

        // Submitting without photo must show inline photo error and block.
        final submitFinder = find.text('Publikasikan Stok');
        await tester.ensureVisible(submitFinder);
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('create_listing_photo_error')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'ListingCard opens modern detail bottom sheet with price, stock, '
      'Halal MUI code, Google Maps, and action CTA',
      (tester) async {
        final container = makeContainer();
        addTearDown(container.dispose);

        final listing = SurplusListing(
          id: 'lst-detail-1',
          partnerId: 'partner-1',
          partnerName: 'Bakery Nusantara',
          title: 'Paket Roti Sore',
          description: 'Aneka roti manis dan croissant segar.',
          channel: ListingChannel.discount,
          discountFormat: DiscountFormat.flashSale,
          originalPrice: 50000,
          discountedPrice: 15000,
          totalQuantity: 10,
          remainingQuantity: 5,
          status: ListingStatus.active,
          pickupWindow: PickupWindow(
            start: now,
            end: now.add(const Duration(hours: 3)),
          ),
          address: 'Jl. Sudirman No. 12, Jakarta',
          location: const GeoPoint(latitude: -6.2088, longitude: 106.8456),
          foodSafety: FoodSafetyDeclaration(
            halalStatus: HalalStatus.halalCertified,
            halalCertificateCode: 'ID31110000123450123',
            category: FoodCategory.bakery,
            safeUntil: now.add(const Duration(hours: 7)),
            hygieneConfirmed: true,
          ),
          createdAt: now,
        );

        var actionTapped = false;
        await tester.pumpWidget(
          _wrapRouter(
            container,
            SingleChildScrollView(
              child: ListingCard(
                listing: listing,
                onAction: () => actionTapped = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap card title to open detail bottom sheet.
        await tester.tap(find.text('Paket Roti Sore'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('listing_detail_close_button')),
          findsOneWidget,
        );
        expect(find.text('Halal MUI • ID31110000123450123'), findsOneWidget);
        expect(
          find.byKey(const Key('listing_detail_maps_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('listing_detail_action_button')),
          findsOneWidget,
        );
        expect(find.text('Pesan Sekarang'), findsOneWidget);

        await tester.tap(find.byKey(const Key('listing_detail_action_button')));
        await tester.pumpAndSettle();
        expect(actionTapped, isTrue);
      },
    );

    test(
      'RemoteListingRepository.createListing complies with OpenAPI 3.1.0 '
      '(encodes Halal MUI code in note, rejects missing/local imageKey)',
      () async {
        Map<String, dynamic>? capturedPayload;
        final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/api/v1'))
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                capturedPayload = Map<String, dynamic>.from(
                  options.data as Map,
                );
                handler.resolve(
                  Response<Map<String, dynamic>>(
                    requestOptions: options,
                    statusCode: 201,
                    data: <String, dynamic>{
                      'id': 'lst-created',
                      'partnerId': 'partner-1',
                      'name': capturedPayload!['name'],
                      'title': capturedPayload!['title'],
                      'description': capturedPayload!['description'],
                      'channel': capturedPayload!['channel'],
                      'promoFormat': capturedPayload!['promoFormat'],
                      'originalPrice': capturedPayload!['originalPrice'],
                      'discountedPrice': capturedPayload!['discountedPrice'],
                      'remainingQty': capturedPayload!['remainingQty'],
                      'safeUntil': capturedPayload!['safeUntil'],
                      'status': 'active',
                      'halal': capturedPayload!['halal'],
                      'category': capturedPayload!['category'],
                      'allergens': capturedPayload!['allergens'],
                      'hygienist': capturedPayload!['hygienist'],
                      'note': capturedPayload!['note'],
                      'imageKey': capturedPayload!['imageKey'],
                      'createdAt': '2026-12-01T10:00:00.000Z',
                    },
                  ),
                );
              },
            ),
          );

        final repo = RemoteListingRepository(dio: dio);
        final now = DateTime.utc(2026, 12, 1, 10);

        // Fails fast when imageKey is missing or a local filesystem path.
        final missingKeyRes = await repo.createListing(
          CreateListingInput(
            partnerId: 'partner-1',
            partnerName: 'Bakery',
            title: 'Roti Sore',
            description: 'Segar dipanggang hari ini',
            channel: ListingChannel.discount,
            discountFormat: DiscountFormat.flashSale,
            originalPrice: 30000,
            discountedPrice: 15000,
            quantity: 4,
            pickupStart: now,
            pickupEnd: now.add(const Duration(hours: 2)),
            address: 'Jl. Sudirman',
            location: const GeoPoint(latitude: -6.2, longitude: 106.8),
            imageUrl: '/data/user/0/app/cache/photo.jpg',
          ),
        );
        expect(missingKeyRes.isLeft(), isTrue);
        expect(
          missingKeyRes.getLeft().toNullable(),
          isA<ListingValidationFailure>(),
        );
        expect(capturedPayload, isNull);

        // Succeeds with valid R2 imageKey and encodes Halal MUI code into note.
        final okRes = await repo.createListing(
          CreateListingInput(
            partnerId: 'partner-1',
            partnerName: 'Bakery',
            title: 'Roti Sore',
            description: 'Segar dipanggang hari ini',
            channel: ListingChannel.discount,
            discountFormat: DiscountFormat.flashSale,
            originalPrice: 30000,
            discountedPrice: 15000,
            quantity: 4,
            pickupStart: now,
            pickupEnd: now.add(const Duration(hours: 2)),
            address: 'Jl. Sudirman',
            location: const GeoPoint(latitude: -6.2, longitude: 106.8),
            imageKey: 'listings/partner-1/photo.jpg',
            foodSafety: FoodSafetyDeclaration(
              halalStatus: HalalStatus.halalCertified,
              halalCertificateCode: 'ID31110000123450123',
              category: FoodCategory.bakery,
              safeUntil: now.add(const Duration(hours: 5)),
              hygieneConfirmed: true,
              storageNote: 'Simpan di suhu ruang',
            ),
          ),
        );
        expect(okRes.isRight(), isTrue);
        expect(capturedPayload!.containsKey('halalCertificateCode'), isFalse);
        expect(
          capturedPayload!['note'],
          'Sertifikat Halal MUI: ID31110000123450123\nSimpan di suhu ruang',
        );
        expect(capturedPayload!['imageKey'], 'listings/partner-1/photo.jpg');

        final parsed = okRes.getRight().toNullable()!;
        expect(parsed.foodSafety?.halalCertificateCode, 'ID31110000123450123');
        expect(parsed.foodSafety?.storageNote, 'Simpan di suhu ruang');
      },
    );

    testWidgets('CreateListingSheet disables channel selector in edit mode', (
      tester,
    ) async {
      final now = DateTime.utc(2026, 12, 1, 9);
      final storage = _MemTokenStorage();
      final container = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          tokenStorageProvider.overrideWithValue(storage),
          cacheStoreProvider.overrideWithValue(InMemoryCacheStore()),
          authRepositoryProvider.overrideWith(
            (ref) => DummyAuthRepository(tokenStorage: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(authNotifierProvider.notifier)
          .signInWithGoogle(debugAccountId: 'partner-001');

      final existing = SurplusListing(
        id: 'lst-edit-1',
        partnerId: 'partner-001',
        partnerName: 'Bakery',
        title: 'Roti Lama',
        description: 'Masih segar dan layak',
        channel: ListingChannel.discount,
        discountFormat: DiscountFormat.flashSale,
        originalPrice: 40000,
        discountedPrice: 20000,
        totalQuantity: 5,
        remainingQuantity: 3,
        status: ListingStatus.active,
        pickupWindow: PickupWindow(
          start: now,
          end: now.add(const Duration(hours: 2)),
        ),
        address: 'Jl. Merdeka',
        location: const GeoPoint(latitude: -6.2, longitude: 106.8),
        imageUrl: 'https://cdn.example.test/roti.jpg',
        createdAt: now,
      );

      await tester.pumpWidget(
        _wrapRouter(container, CreateListingSheet(existingListing: existing)),
      );
      await tester.pumpAndSettle();

      final selector = tester.widget<SegmentedButton<ListingChannel>>(
        find.byKey(const Key('create_listing_channel_selector')),
      );
      expect(selector.onSelectionChanged, isNull);
    });
  });
}
