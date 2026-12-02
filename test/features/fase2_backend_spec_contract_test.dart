import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/features/listing/data/remote_listing_repository.dart';
import 'package:surplus_share/features/listing/domain/models/create_listing_input.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/location/data/pinned_location_repository.dart';
import 'package:surplus_share/features/location/domain/models/geo_point.dart';
import 'package:surplus_share/features/location/domain/models/pinned_location.dart';
import 'package:surplus_share/features/reservation/data/remote_reservation_repository.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_failure.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';

class _MockDio extends Mock implements Dio;

void main() {
  late _MockDio dio;

  setUp(() {
    dio = _MockDio();
  });

  group('Fase 2 Backend SPEC — RemoteListingRepository', () {
    test('GET /listings parses { items, total, page, limit } flat camelCase '
        'SPEC payload and enum wire values', () async {
      final repo = RemoteListingRepository(dio: dio);
      when(
        () => dio.get<dynamic>(
          ApiEndpoints.listings,
          queryParameters: {'channel': 'discount'},
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.listings),
          statusCode: 200,
          data: {
            'items': [
              {
                'id': 'lst-1',
                'partnerId': 'p-1',
                'partner': {'id': 'p-1', 'name': 'Bakery Jaya', 'image': null},
                'location': {
                  'lat': -6.2,
                  'lng': 106.8,
                  'address': 'Jl. Sudirman 10',
                },
                'name': 'Roti Sore',
                'title': 'Paket Roti Sore',
                'description': 'Masih hangat',
                'channel': 'discount',
                'promoFormat': 'surprisebag',
                'originalPrice': 50000,
                'discountedPrice': 20000,
                'remainingQty': 5,
                'safeUntil': '2030-01-01T15:00:00.000Z',
                'status': 'active',
                'halal': 'certified',
                'category': 'bakery',
                'allergens': ['peanut', 'egg'],
                'hygienist': true,
                'note': 'Simpan kulkas',
                'imageKey': 'listings/p-1/abc.jpg',
                'imageUrl': 'https://storage.example/listings/p-1/abc.jpg',
                'createdAt': '2030-01-01T10:00:00.000Z',
              },
            ],
            'total': 1,
            'page': 1,
            'limit': 20,
          },
        ),
      );

      final result = await repo.getListings(channel: ListingChannel.discount);
      expect(result.isRight(), isTrue);
      final items = result.getOrElse((_) => []);
      expect(items, hasLength(1));
      final item = items.first;
      expect(item.partnerId, 'p-1');
      expect(item.partnerName, 'Bakery Jaya');
      expect(item.discountFormat, DiscountFormat.surpriseBag);
      expect(item.remainingQuantity, 5);
      expect(item.imageKey, 'listings/p-1/abc.jpg');
      expect(item.imageUrl, 'https://storage.example/listings/p-1/abc.jpg');
      expect(item.address, 'Jl. Sudirman 10');
      expect(item.location?.latitude, -6.2);
      expect(item.foodSafety?.halalStatus, HalalStatus.halalCertified);
      expect(item.foodSafety?.category, FoodCategory.bakery);
      expect(
        item.foodSafety?.allergens,
        equals({FoodAllergen.peanuts, FoodAllergen.eggs}),
      );
    });

    test('POST /listings sends strict flat camelCase SPEC body for donation '
        '(omitting discount-only fields)', () async {
      final repo = RemoteListingRepository(dio: dio);
      Map<String, dynamic>? sentBody;
      when(
        () =>
            dio.post<dynamic>(ApiEndpoints.listings, data: any(named: 'data')),
      ).thenAnswer((invocation) async {
        sentBody = invocation.namedArguments[#data] as Map<String, dynamic>?;
        return Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.listings),
          statusCode: 201,
          data: {
            'id': 'lst-don-1',
            'partnerId': 'p-1',
            'name': 'Nasi Box',
            'title': 'Nasi Box Donasi',
            'description': 'Siap santap',
            'channel': 'donation',
            'remainingQty': 10,
            'safeUntil': '2030-01-01T15:00:00.000Z',
            'status': 'active',
            'halal': 'friendly',
            'category': 'prepared',
            'allergens': <String>[],
            'hygienist': true,
            'imageKey': 'listings/p-1/don.jpg',
            'createdAt': '2030-01-01T10:00:00.000Z',
          },
        );
      });

      final input = CreateListingInput(
        partnerId: 'p-1',
        partnerName: 'Resto',
        title: 'Nasi Box Donasi',
        description: 'Siap santap',
        channel: ListingChannel.donation,
        originalPrice: 0,
        discountedPrice: 0,
        quantity: 10,
        pickupStart: DateTime.utc(2030, 1, 1, 10),
        pickupEnd: DateTime.utc(2030, 1, 1, 15),
        imageKey: 'listings/p-1/don.jpg',
        foodSafety: FoodSafetyDeclaration(
          halalStatus: HalalStatus.halalFriendly,
          category: FoodCategory.readyToEat,
          safeUntil: DateTime.utc(2030, 1, 1, 15),
          hygieneConfirmed: true,
        ),
      );

      final result = await repo.createListing(input);
      expect(result.isRight(), isTrue);
      expect(sentBody?['channel'], 'donation');
      expect(sentBody?['remainingQty'], 10);
      expect(sentBody?['halal'], 'friendly');
      expect(sentBody?['category'], 'prepared');
      expect(sentBody?['hygienist'], isTrue);
      expect(sentBody?['imageKey'], 'listings/p-1/don.jpg');
      expect(sentBody?.containsKey('promoFormat'), isFalse);
      expect(sentBody?.containsKey('discountedPrice'), isFalse);
      expect(sentBody?.containsKey('partner_id'), isFalse);
    });
  });

  group('Fase 2 Backend SPEC — RemotePinnedLocationRepository', () {
    test('GET/PUT /me/location parses flat JSON & sends strict body', () async {
      final repo = RemotePinnedLocationRepository(dio: dio);
      when(() => dio.get<dynamic>(ApiEndpoints.myPinnedLocation)).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.myPinnedLocation),
          statusCode: 200,
          data: {
            'id': 'loc-1',
            'userId': 'u-partner',
            'label': 'Toko Utama',
            'address': 'Jl. Sudirman No. 10, Jakarta',
            'lat': -6.2088,
            'lng': 106.8456,
            'createdAt': '2030-01-01T10:00:00.000Z',
          },
        ),
      );

      final loaded = await repo.getPinnedLocation('u-partner');
      expect(loaded.isRight(), isTrue);
      final pin = loaded.getOrElse((_) => null);
      expect(pin, isNotNull);
      expect(pin!.ownerId, 'u-partner');
      expect(pin.placeName, 'Toko Utama');
      expect(pin.point, const GeoPoint(latitude: -6.2088, longitude: 106.8456));

      Map<String, dynamic>? putBody;
      when(
        () => dio.put<dynamic>(
          ApiEndpoints.myPinnedLocation,
          data: any(named: 'data'),
        ),
      ).thenAnswer((invocation) async {
        putBody = invocation.namedArguments[#data] as Map<String, dynamic>?;
        return Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.myPinnedLocation),
          statusCode: 200,
          data: {
            'id': 'loc-1',
            'userId': 'u-partner',
            'label': 'Toko Utama',
            'address': 'Jl. Sudirman No. 10, Jakarta',
            'lat': -6.2088,
            'lng': 106.8456,
            'createdAt': '2030-01-01T10:00:00.000Z',
          },
        );
      });

      final saved = await repo.savePinnedLocation(
        PinnedLocation(
          ownerId: 'u-partner',
          ownerRole: AppRole.donorPartner,
          placeName: 'Toko Utama',
          address: 'Jl. Sudirman No. 10, Jakarta',
          point: const GeoPoint(latitude: -6.2088, longitude: 106.8456),
          updatedAt: DateTime.utc(2030),
        ),
      );
      expect(saved.isRight(), isTrue);
      expect(
        putBody,
        equals({
          'label': 'Toko Utama',
          'address': 'Jl. Sudirman No. 10, Jakarta',
          'lat': -6.2088,
          'lng': 106.8456,
        }),
      );
    });
  });

  group('Fase 2 Backend SPEC — RemoteReservationRepository', () {
    test('POST /reservations unified, POST /pin reveal, validate 409/423, and '
        'GET /receipts', () async {
      final repo = RemoteReservationRepository(dio: dio);
      final listing = SurplusListing.fromJson(const {
        'id': 'lst-1',
        'partnerId': 'p-1',
        'name': 'Roti',
        'title': 'Roti Sore',
        'description': 'Enak',
        'channel': 'donation',
        'remainingQty': 5,
        'safeUntil': '2030-01-01T15:00:00.000Z',
        'status': 'active',
        'createdAt': '2030-01-01T10:00:00.000Z',
      });

      when(
        () => dio.post<dynamic>(
          ApiEndpoints.reservations,
          data: {'listingId': 'lst-1', 'qty': 2},
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.reservations),
          statusCode: 201,
          data: {
            'id': 'res-1',
            'orderCode': 'DN-0001',
            'listingId': 'lst-1',
            'partnerId': 'p-1',
            'consumerId': 'u-1',
            'qty': 2,
            'totalPrice': 0,
            'pickupBy': '2030-01-01T15:00:00.000Z',
            'status': 'confirmed',
            'pin': '654321',
            'pinAttempts': 0,
            'createdAt': '2030-01-01T10:05:00.000Z',
          },
        ),
      );

      final created = await repo.createDonationReservation(
        listing: listing,
        customerId: 'u-1',
        quantity: 2,
      );
      expect(created.isRight(), isTrue);
      final res = created.getOrElse((_) => throw StateError('unexpected'));
      expect(res.orderCode, 'DN-0001');
      expect(res.channel, ListingChannel.donation);
      expect(res.quantity, 2);
      expect(res.pickupPin, '654321');
      expect(res.status, ReservationStatus.confirmed);

      when(() => dio.post<dynamic>(ApiEndpoints.reservationPin('res-1')))
          .thenAnswer(
            (_) async => Response<Map<String, dynamic>>(
              requestOptions: RequestOptions(
                path: ApiEndpoints.reservationPin('res-1'),
              ),
              statusCode: 200,
              data: {'pin': '987654'},
            ),
          );
      final pinResult = await repo.revealPickupPin(reservationId: 'res-1');
      expect(pinResult.getOrElse((_) => ''), '987654');

      when(
        () => dio.post<dynamic>(
          ApiEndpoints.validateReservationPin('res-1'),
          data: {'pin': '000000'},
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(
            path: ApiEndpoints.validateReservationPin('res-1'),
          ),
          response: Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(
              path: ApiEndpoints.validateReservationPin('res-1'),
            ),
            statusCode: 409,
            data: {'error': 'Wrong PIN', 'attempts': 2},
          ),
          type: DioExceptionType.badResponse,
        ),
      );
      final wrongPin = await repo.validatePickupPin(
        reservationId: 'res-1',
        pin: '000000',
        staffId: 'p-1',
      );
      expect(wrongPin.isLeft(), isTrue);
      wrongPin.fold(
        (f) => expect(
          f,
          isA<InvalidPinFailure>().having(
            (e) => e.remainingAttempts,
            'remainingAttempts',
            3,
          ),
        ),
        (_) => fail('Expected InvalidPinFailure'),
      );

      when(() => dio.get<dynamic>(ApiEndpoints.partnerReceipts)).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.partnerReceipts),
          statusCode: 200,
          data: {
            'items': [
              {
                'id': 'rcp-1',
                'reservationId': 'res-1',
                'partnerId': 'p-1',
                'consumerId': 'u-1',
                'orderCode': 'DN-0001',
                'title': 'Roti Sore',
                'qty': 2,
                'totalAmount': 0,
                'issuedAt': '2030-01-01T11:00:00.000Z',
              },
            ],
            'total': 1,
            'page': 1,
            'limit': 20,
          },
        ),
      );
      final receipts = await repo.getPartnerReceipts();
      expect(receipts.isRight(), isTrue);
      final receipt = receipts.getOrElse((_) => []).first;
      expect(receipt.receiptId, 'rcp-1');
      expect(receipt.channel, ListingChannel.donation);
      expect(receipt.quantity, 2);
    });
  });
}
