import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surplus_share/core/auth/models/jwt_claims.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/features/admin/data/admin_user_repository.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/feedback/data/remote_feedback_repository.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';
import 'package:surplus_share/features/impact/data/remote_leaderboard_repository.dart';
import 'package:surplus_share/features/kyc/data/remote_kyc_repository.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_application.dart';
import 'package:surplus_share/features/listing/data/remote_listing_template_repository.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/listing_template.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/location/data/pinned_location_repository.dart';
import 'package:surplus_share/features/reservation/data/remote_reservation_repository.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation.dart';

typedef _StubHandler = Response<dynamic> Function(RequestOptions options);

Dio _stubDio(_StubHandler handler) {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/api/v1'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, interceptorHandler) {
        interceptorHandler.resolve(handler(options));
      },
    ),
  );
  return dio;
}

void main() {
  group('OpenAPI 3.1.0 Contract Compliance', () {
    test(
      'AdminUserRepository uses /admin/users and /admin/users/:id/role',
      () async {
        final paths = <String>[];
        final dio = _stubDio((options) {
          paths.add('${options.method} ${options.path}');
          if (options.path == ApiEndpoints.users) {
            return Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'items': [
                  {
                    'id': 'u-1',
                    'name': 'Admin Test',
                    'email': 'admin@example.com',
                    'role': 'donorPartner',
                  },
                ],
              },
            );
          }
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'id': 'u-1',
              'name': 'Admin Test',
              'email': 'admin@example.com',
              'role': 'volunteer',
            },
          );
        });

        final repo = RemoteAdminUserRepository(dio: dio);
        final listRes = await repo.listUsers();
        final updateRes = await repo.updateUserRole(
          userId: 'u-1',
          role: AppRole.volunteer,
        );

        expect(listRes.isRight(), isTrue);
        expect(updateRes.isRight(), isTrue);
        expect(paths, ['GET /admin/users', 'PATCH /admin/users/u-1/role']);
      },
    );

    test('RemoteKycRepository hydrates presigned documents via GET /kyc/:id/documents', () async {
      final paths = <String>[];
      final dio = _stubDio((options) {
        paths.add('${options.method} ${options.path}');
        if (options.path == ApiEndpoints.myKyc) {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'items': [
                {
                  'id': 'kyc-1',
                  'userId': 'u-1',
                  'requestedRole': 'donorPartner',
                  'status': 'pending',
                  'createdAt': '2026-12-02T00:00:00.000Z',
                },
              ],
            },
          );
        }
        if (options.path == ApiEndpoints.kycDocuments('kyc-1')) {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'items': [
                {
                  'id': 'doc-1',
                  'kycId': 'kyc-1',
                  'docType': 'holderId',
                  'r2Key': 'kyc/u-1/ktp.jpg',
                  'mimeType': 'image/jpeg',
                  'sizeBytes': 1024,
                  'createdAt': '2026-12-02T00:00:00.000Z',
                  'url': 'https://r2.example.test/presigned/ktp.jpg',
                },
              ],
            },
          );
        }
        throw StateError('Unexpected path: ${options.path}');
      });

      final repo = RemoteKycRepository(dio: dio);
      final res = await repo.getApplicationForUser('u-1');
      final app = res.fold((_) => null, (a) => a);

      expect(app, isNotNull);
      expect(app!.documents, hasLength(1));
      expect(
        app.previewImageUrls,
        contains('https://r2.example.test/presigned/ktp.jpg'),
      );
      expect(paths, ['GET /kyc/mine', 'GET /kyc/kyc-1/documents']);
    });

    test('Reservation, DistributionTask, SurplusListing, JwtClaims parse new '
        'OpenAPI 3.1.0 fields', () {
      final reservation = Reservation.fromJson(const <String, dynamic>{
        'id': 'res-1',
        'orderCode': 'SS-0001',
        'listingId': 'lst-1',
        'partnerId': 'p-1',
        'consumerId': 'c-1',
        'qty': 2,
        'totalPrice': 20000,
        'pickupBy': '2026-12-02T12:00:00.000Z',
        'locationId': 'loc-1',
        'status': 'cancelled',
        'cancelledById': 'p-1',
        'reviewId': 'rev-1',
        'pinAttempts': 0,
        'createdAt': '2026-12-02T08:00:00.000Z',
        'listingTitle': 'Roti Surplus',
        'listingImageKey': 'listings/p-1/a.jpg',
        'listingChannel': 'donation',
        'listingImageUrl': 'https://cdn.example.test/a.jpg',
      });

      expect(reservation.channel, ListingChannel.donation);
      expect(reservation.reviewId, 'rev-1');
      expect(reservation.cancelledById, 'p-1');
      expect(reservation.listingImageUrl, 'https://cdn.example.test/a.jpg');

      final dist = DistributionTask.fromJson(const <String, dynamic>{
        'id': 'dist-1',
        'listingId': 'lst-1',
        'partnerId': 'p-1',
        'recipientId': 'r-1',
        'qty': 5,
        'status': 'delivered',
        'reviewId': 'rev-dist-1',
        'createdAt': '2026-12-02T08:00:00.000Z',
      });
      expect(dist.reviewId, 'rev-dist-1');

      final listing = SurplusListing.fromJson(const <String, dynamic>{
        'id': 'lst-1',
        'partnerId': 'p-1',
        'title': 'Paket Roti',
        'description': 'Fresh',
        'channel': 'discount',
        'originalPrice': 20000,
        'discountedPrice': 10000,
        'remainingQty': 5,
        'safeUntil': '2026-12-02T14:00:00.000Z',
        'status': 'active',
        'ratingAvg': 4.8,
        'reviewCount': 12,
        'createdAt': '2026-12-02T08:00:00.000Z',
      });
      expect(listing.ratingAvg, 4.8);
      expect(listing.reviewCount, 12);

      final claims = JwtClaims.fromSessionUserJson(const <String, dynamic>{
        'user': <String, dynamic>{
          'id': 'p-1',
          'name': 'Toko A',
          'email': 'toko@example.com',
          'role': 'donorPartner',
          'halalCertNumber': 'ID3111000123456',
        },
      });
      expect(claims?.halalCertNumber, 'ID3111000123456');
    });

    test('RemoteListingTemplateRepository sends strict '
        'CreateListingTemplateRequest', () async {
      Map<String, dynamic>? sentBody;
      final dio = _stubDio((options) {
        if (options.method == 'POST') {
          sentBody = Map<String, dynamic>.from(options.data as Map);
          return Response(
            requestOptions: options,
            statusCode: 201,
            data: {
              'id': 'tpl-server-1',
              'partnerId': 'p-1',
              'name': 'Paket Donasi',
              'title': 'Paket Donasi',
              'description': 'Untuk panti',
              'channel': 'donation',
              'promoFormat': null,
              'originalPrice': null,
              'discountedPrice': null,
              'halal': 'certified',
              'category': 'prepared',
              'allergens': ['peanut'],
              'hygienist': true,
              'note': null,
              'imageKey': 'listings/p-1/img.jpg',
              'imageUrl': 'https://cdn.example.test/img.jpg',
            },
          );
        }
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: const <String, dynamic>{},
        );
      });

      final repo = RemoteListingTemplateRepository(dio: dio);
      const template = ListingTemplate(
        id: 'tpl_local',
        title: 'Paket Donasi',
        description: 'Untuk panti',
        channel: ListingChannel.donation,
        originalPrice: 0,
        discountedPrice: 0,
        defaultQuantity: 5,
        pickupDurationHours: 2,
        halalStatus: HalalStatus.halalCertified,
        category: FoodCategory.readyToEat,
        allergens: {FoodAllergen.peanuts},
        imageKey: 'listings/p-1/img.jpg',
      );

      final res = await repo.createTemplate(template);
      expect(res.isRight(), isTrue);
      expect(sentBody, isNotNull);
      expect(sentBody!.containsKey('promoFormat'), isFalse);
      expect(sentBody!.containsKey('originalPrice'), isFalse);
      expect(sentBody!.containsKey('discountedPrice'), isFalse);
      expect(sentBody!['imageKey'], 'listings/p-1/img.jpg');
    });

    test('RemoteFeedbackRepository routes reservation vs distribution reviews '
        'with strict body', () async {
      final calls = <(String, Map<String, dynamic>)>[];
      final dio = _stubDio((options) {
        if (options.method == 'POST') {
          calls.add((
            options.path,
            Map<String, dynamic>.from(options.data as Map),
          ));
          return Response(
            requestOptions: options,
            statusCode: 201,
            data: {
              'id': 'rev-1',
              'reservationId': options.path.contains('reservations')
                  ? 't-1'
                  : null,
              'distributionId': options.path.contains('distributions')
                  ? 't-2'
                  : null,
              'partnerId': 'p-1',
              'authorId': 'u-1',
              'rating': 5,
              'comment': 'Enak sekali',
              'source': options.path.contains('distributions')
                  ? 'distribution'
                  : 'reservation',
              'createdAt': '2026-12-02T09:00:00.000Z',
            },
          );
        }
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {'items': <dynamic>[]},
        );
      });

      final repo = RemoteFeedbackRepository(dio: dio);
      await repo.submit(
        FoodSafetyFeedback(
          id: 'fb-1',
          targetId: 't-1',
          orderCode: 'SS-1',
          partnerId: 'p-1',
          partnerName: 'Mitra',
          authorId: 'u-1',
          rating: 5,
          isFoodSafe: true,
          comment: 'Enak sekali',
          createdAt: DateTime.utc(2026, 12, 2),
        ),
      );
      await repo.submit(
        FoodSafetyFeedback(
          id: 'fb-2',
          targetId: 't-2',
          orderCode: 'DIST-2',
          partnerId: 'p-1',
          partnerName: 'Mitra',
          authorId: 'u-1',
          rating: 4,
          isFoodSafe: true,
          source: ReviewSource.distribution,
          createdAt: DateTime.utc(2026, 12, 2),
        ),
      );

      expect(calls[0].$1, '/reservations/t-1/review');
      expect(calls[0].$2, {'rating': 5, 'comment': 'Enak sekali'});
      expect(calls[1].$1, '/distributions/t-2/review');
      expect(calls[1].$2, {'rating': 4});
    });

    test('RemoteLeaderboardRepository fetches all 3 leaderboards', () async {
      final dio = _stubDio((options) {
        if (options.path == ApiEndpoints.leaderboardVolunteers) {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'items': [
                {
                  'rank': 1,
                  'volunteerId': 'v-1',
                  'name': 'Budi',
                  'imageUrl': null,
                  'deliveredItems': 24,
                },
              ],
            },
          );
        }
        if (options.path == ApiEndpoints.leaderboardPartners) {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'items': [
                {
                  'rank': 1,
                  'partnerId': 'p-1',
                  'name': 'Bakery A',
                  'imageUrl': null,
                  'soldItems': 30,
                  'donatedItems': 15,
                  'totalItems': 45,
                },
              ],
            },
          );
        }
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'items': [
              {
                'rank': 1,
                'consumerId': 'c-1',
                'name': 'Siti',
                'imageUrl': null,
                'boughtItems': 18,
              },
            ],
          },
        );
      });

      final repo = RemoteLeaderboardRepository(dio: dio);
      final snapshot = await repo.fetchAll();

      expect(snapshot.volunteers.single.deliveredItems, 24);
      expect(snapshot.partners.single.totalItems, 45);
      expect(snapshot.consumers.single.boughtItems, 18);
    });

    test('RemoteReservationRepository unlockPickupPin posts to /reservations/:id/unlock', () async {
      String? called;
      final dio = _stubDio((options) {
        called = '${options.method} ${options.path}';
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: const <String, dynamic>{},
        );
      });

      final repo = RemoteReservationRepository(dio: dio);
      final res = await repo.unlockPickupPin(reservationId: 'res-99');

      expect(res.isRight(), isTrue);
      expect(called, 'POST /reservations/res-99/unlock');
    });

    test(
      'JwtClaims.mergeWith respects explicit null halalCertNumber from /me',
      () {
        const cached = JwtClaims(
          subject: 'p-1',
          halalCertNumber: 'ID3111000123456',
          role: AppRole.donorPartner,
        );
        final refreshed = JwtClaims.fromSessionUserJson(const <String, dynamic>{
          'user': <String, dynamic>{
            'id': 'p-1',
            'role': 'donorPartner',
            'halalCertNumber': null,
          },
        });
        expect(refreshed, isNotNull);
        final merged = refreshed!.mergeWith(cached);
        expect(merged.halalCertNumber, isNull);
      },
    );

    test('Domain fromJson factories survive malformed or empty timestamps', () {
      final res = Reservation.fromJson(const <String, dynamic>{
        'id': 'r-bad',
        'createdAt': '',
        'pickupBy': 'not-a-date',
      });
      expect(res.id, 'r-bad');

      final dist = DistributionTask.fromJson(const <String, dynamic>{
        'id': 'd-bad',
        'createdAt': 'invalid',
        'deliveredAt': 'invalid',
      });
      expect(dist.id, 'd-bad');
      expect(dist.deliveredAt, isNull);

      final listing = SurplusListing.fromJson(const <String, dynamic>{
        'createdAt': 'invalid',
        'safeUntil': 'invalid',
        'convertedAt': 'invalid',
      });
      expect(listing.id, '');
      expect(listing.convertedToDonationAt, isNull);

      final kyc = KycApplication.fromJson(const <String, dynamic>{
        'id': 'k-bad',
        'createdAt': 'invalid',
        'reviewedAt': 'invalid',
      });
      expect(kyc.id, 'k-bad');
      expect(kyc.reviewedAt, isNull);
    });

    test('Remaining 4 OpenAPI 3.1.0 endpoints (listingReviews, partnerReviews, '
        'partnerRating, partnerLocations) work end-to-end', () async {
      final paths = <String>[];
      final dio = _stubDio((options) {
        paths.add('${options.method} ${options.path}');
        if (options.path == ApiEndpoints.partnerRating('p-1')) {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: const <String, dynamic>{'ratingAvg': 4.7, 'reviewCount': 9},
          );
        }
        if (options.path == ApiEndpoints.partnerLocations) {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: const <String, dynamic>{
              'items': <Map<String, dynamic>>[
                <String, dynamic>{
                  'ownerId': 'p-1',
                  'placeName': 'Toko A',
                  'address': 'Jl. Merdeka 1',
                  'lat': -6.2,
                  'lng': 106.8,
                },
              ],
            },
          );
        }
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: const <String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'rev-1',
                'reservationId': 'res-1',
                'partnerId': 'p-1',
                'authorId': 'u-1',
                'rating': 5,
                'comment': 'Mantap',
                'source': 'reservation',
                'createdAt': '2026-12-02T09:00:00.000Z',
              },
            ],
          },
        );
      });

      final feedbackRepo = RemoteFeedbackRepository(dio: dio);
      final listingReviews = await feedbackRepo.fetchListingReviews('lst-1');
      final partnerReviews = await feedbackRepo.fetchPartnerReviews();
      final partnerRating = await feedbackRepo.fetchPartnerRating('p-1');

      final locRepo = RemotePinnedLocationRepository(dio: dio);
      final partnerLocs = await locRepo.getPartnerLocations();

      expect(listingReviews.getOrElse((_) => []).single.rating, 5);
      expect(partnerReviews.getOrElse((_) => []).single.comment, 'Mantap');
      expect(partnerRating.fold((_) => null, (r) => r.ratingAvg), 4.7);
      expect(partnerLocs.getOrElse((_) => []).single.placeName, 'Toko A');
      expect(paths, [
        'GET /listings/lst-1/reviews',
        'GET /reviews/partner',
        'GET /partners/p-1/rating',
        'GET /partners/locations',
      ]);
    });

    test(
      'JwtClaims.mergeWith respects explicit null halalCertNumber from /me',
      () {
        const cached = JwtClaims(
          subject: 'p-1',
          halalCertNumber: 'ID3111000123456',
          role: AppRole.donorPartner,
        );
        final refreshed = JwtClaims.fromSessionUserJson(const <String, dynamic>{
          'user': <String, dynamic>{
            'id': 'p-1',
            'role': 'donorPartner',
            'halalCertNumber': null,
          },
        });
        expect(refreshed, isNotNull);
        final merged = refreshed!.mergeWith(cached);
        expect(merged.halalCertNumber, isNull);
      },
    );

    test('Domain fromJson factories survive malformed or empty timestamps', () {
      final res = Reservation.fromJson(const <String, dynamic>{
        'id': 'r-bad',
        'createdAt': '',
        'pickupBy': 'not-a-date',
      });
      expect(res.id, 'r-bad');

      final dist = DistributionTask.fromJson(const <String, dynamic>{
        'id': 'd-bad',
        'createdAt': 'invalid',
        'deliveredAt': 'invalid',
      });
      expect(dist.id, 'd-bad');
      expect(dist.deliveredAt, isNull);

      final listing = SurplusListing.fromJson(const <String, dynamic>{
        'createdAt': 'invalid',
        'safeUntil': 'invalid',
        'convertedAt': 'invalid',
      });
      expect(listing.id, '');
      expect(listing.convertedToDonationAt, isNull);

      final kyc = KycApplication.fromJson(const <String, dynamic>{
        'id': 'k-bad',
        'createdAt': 'invalid',
        'reviewedAt': 'invalid',
      });
      expect(kyc.id, 'k-bad');
      expect(kyc.reviewedAt, isNull);
    });

    test('Remaining 4 OpenAPI 3.1.0 endpoints (listingReviews, partnerReviews, '
        'partnerRating, partnerLocations) work end-to-end', () async {
      final paths = <String>[];
      final dio = _stubDio((options) {
        paths.add('${options.method} ${options.path}');
        if (options.path == ApiEndpoints.partnerRating('p-1')) {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: const <String, dynamic>{'ratingAvg': 4.7, 'reviewCount': 9},
          );
        }
        if (options.path == ApiEndpoints.partnerLocations) {
          return Response(
            requestOptions: options,
            statusCode: 200,
            data: const <String, dynamic>{
              'items': <Map<String, dynamic>>[
                <String, dynamic>{
                  'ownerId': 'p-1',
                  'placeName': 'Toko A',
                  'address': 'Jl. Merdeka 1',
                  'lat': -6.2,
                  'lng': 106.8,
                },
              ],
            },
          );
        }
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: const <String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'rev-1',
                'reservationId': 'res-1',
                'partnerId': 'p-1',
                'authorId': 'u-1',
                'rating': 5,
                'comment': 'Mantap',
                'source': 'reservation',
                'createdAt': '2026-12-02T09:00:00.000Z',
              },
            ],
          },
        );
      });

      final feedbackRepo = RemoteFeedbackRepository(dio: dio);
      final listingReviews = await feedbackRepo.fetchListingReviews('lst-1');
      final partnerReviews = await feedbackRepo.fetchPartnerReviews();
      final partnerRating = await feedbackRepo.fetchPartnerRating('p-1');

      final locRepo = RemotePinnedLocationRepository(dio: dio);
      final partnerLocs = await locRepo.getPartnerLocations();

      expect(listingReviews.getOrElse((_) => []).single.rating, 5);
      expect(partnerReviews.getOrElse((_) => []).single.comment, 'Mantap');
      expect(partnerRating.fold((_) => null, (r) => r.ratingAvg), 4.7);
      expect(partnerLocs.getOrElse((_) => []).single.placeName, 'Toko A');
      expect(paths, [
        'GET /listings/lst-1/reviews',
        'GET /reviews/partner',
        'GET /partners/p-1/rating',
        'GET /partners/locations',
      ]);
    });
  });
}
