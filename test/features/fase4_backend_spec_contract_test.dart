import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:surplus_share/core/auth/google/google_auth_client.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/models/jwt_claims.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/auth/repository/auth_repository.dart';
import 'package:surplus_share/core/config/api_config.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/r2_presigned_uploader.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/features/feedback/data/feedback_repository.dart';
import 'package:surplus_share/features/feedback/presentation/provider/feedback_provider.dart';
import 'package:surplus_share/features/impact/data/audit_log_repository.dart';
import 'package:surplus_share/features/impact/data/csr_report_repository.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_application.dart';
import 'package:surplus_share/features/kyc/domain/models/recipient_category.dart';
import 'package:surplus_share/features/listing/data/remote_listing_repository.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/update_listing_input.dart';
import 'package:surplus_share/features/location/data/device_push_token_service.dart';
import 'package:surplus_share/features/location/data/favorite_repository.dart';

import '../helpers/in_memory_token_storage.dart';

class _MockDio extends Mock implements Dio;

class _MockGoogleAuthClient extends Mock implements GoogleAuthClient;

void main() {
  late _MockDio dio;

  setUpAll(() {
    registerFallbackValue(Options());
  });

  setUp(() {
    dio = _MockDio();
  });

  group('Fase 4 Backend SPEC — Notifications & Last-Known Location', () {
    test(
      'registers/lists/deletes devices, updates preference & location',
      () async {
        final service = RemoteDevicePushTokenService(dio);

        when(
          () => dio.post<dynamic>(
            ApiEndpoints.notificationDevices,
            data: {'token': 'fcm-tok-1', 'platform': 'android'},
          ),
        ).thenAnswer(
          (_) async => Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(
              path: ApiEndpoints.notificationDevices,
            ),
            statusCode: 200,
            data: {'id': 'dev-1', 'token': 'fcm-tok-1', 'platform': 'android'},
          ),
        );
        expect(
          (await service.registerToken(
            token: 'fcm-tok-1',
            platform: 'android',
          )).isRight(),
          isTrue,
        );

        when(
          () => dio.get<dynamic>(ApiEndpoints.notificationDevices),
        ).thenAnswer(
          (_) async => Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(
              path: ApiEndpoints.notificationDevices,
            ),
            statusCode: 200,
            data: {
              'items': [
                {'id': 'dev-1', 'token': 'fcm-tok-1', 'platform': 'android'},
              ],
            },
          ),
        );
        final devices = await service.listDevices();
        expect(devices.getOrElse((_) => []).single.id, 'dev-1');

        when(
          () =>
              dio.delete<dynamic>(ApiEndpoints.notificationDeviceById('dev-1')),
        ).thenAnswer(
          (_) async => Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(
              path: ApiEndpoints.notificationDeviceById('dev-1'),
            ),
            statusCode: 200,
            data: {'id': 'dev-1'},
          ),
        );
        expect((await service.unregisterDevice('dev-1')).isRight(), isTrue);

        when(
          () => dio.put<dynamic>(
            ApiEndpoints.notificationPreference,
            data: {'enabled': false},
          ),
        ).thenAnswer(
          (_) async => Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(
              path: ApiEndpoints.notificationPreference,
            ),
            statusCode: 200,
            data: {'enabled': false},
          ),
        );
        final pref = await service.updatePreference(enabled: false);
        expect(pref.getOrElse((_) => true), isFalse);

        when(
          () => dio.put<dynamic>(
            ApiEndpoints.lastKnownLocation,
            data: {'lat': -6.2, 'lng': 106.8},
          ),
        ).thenAnswer(
          (_) async => Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(
              path: ApiEndpoints.lastKnownLocation,
            ),
            statusCode: 200,
            data: {
              'lastKnownLat': -6.2,
              'lastKnownLng': 106.8,
              'lastKnownAt': '2030-01-01T10:00:00.000Z',
            },
          ),
        );
        expect(
          (await service.updateLastKnownLocation(
            lat: -6.2,
            lng: 106.8,
          )).isRight(),
          isTrue,
        );
      },
    );
  });

  group('Fase 4 Backend SPEC — Favorites', () {
    test('GET/POST /favorites and DELETE /favorites/:partnerId', () async {
      final repo = RemoteFavoriteRepository(dio);

      when(() => dio.get<dynamic>(ApiEndpoints.favorites)).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.favorites),
          statusCode: 200,
          data: {
            'items': [
              {
                'id': 'fav-1',
                'partnerId': 'p-1',
                'partnerName': 'Bakery Jaya',
                'locationLat': -6.2,
                'locationLng': 106.8,
                'locationAddress': 'Jl. Sudirman 10',
              },
            ],
            'total': 1,
            'page': 1,
            'limit': 20,
          },
        ),
      );
      final list = await repo.getFavorites();
      expect(list.getOrElse((_) => []).single.partnerName, 'Bakery Jaya');

      when(
        () => dio.post<dynamic>(
          ApiEndpoints.favorites,
          data: {'partnerId': 'p-2'},
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.favorites),
          statusCode: 201,
          data: {'id': 'fav-2', 'partnerId': 'p-2'},
        ),
      );
      expect((await repo.addFavorite('p-2')).isRight(), isTrue);

      when(() => dio.delete<dynamic>(ApiEndpoints.favoriteByPartnerId('p-2')))
          .thenAnswer(
            (_) async => Response<Map<String, dynamic>>(
              requestOptions: RequestOptions(
                path: ApiEndpoints.favoriteByPartnerId('p-2'),
              ),
              statusCode: 200,
              data: {'id': 'fav-2', 'partnerId': 'p-2'},
            ),
          );
      expect((await repo.removeFavorite('p-2')).isRight(), isTrue);
    });
  });

  group('Fase 4 Backend SPEC — CSR Report & Audit Log & Local Feedback', () {
    test('GET /csr/report and GET /csr/report/export binary PDF', () async {
      final repo = RemoteCsrReportRepository(dio);

      when(
        () => dio.get<dynamic>(
          ApiEndpoints.csrReport,
          queryParameters: {'from': '2030-01-01', 'to': '2030-01-31'},
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.csrReport),
          statusCode: 200,
          data: {
            'from': '2030-01-01',
            'to': '2030-01-31',
            'donatedItems': 42,
            'completedDistributions': 7,
          },
        ),
      );

      final summary = await repo.getReport(
        from: DateTime.utc(2030),
        to: DateTime.utc(2030, 1, 31),
      );
      final data = summary.getOrElse((_) => throw StateError(''));
      expect(data.donatedItems, 42);
      expect(data.completedDistributions, 7);

      when(
        () => dio.get<List<int>>(
          ApiEndpoints.csrReportExport,
          queryParameters: {'from': '2030-01-01', 'to': '2030-01-31'},
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<List<int>>(
          requestOptions: RequestOptions(path: ApiEndpoints.csrReportExport),
          statusCode: 200,
          data: [0x25, 0x50, 0x44, 0x46],
        ),
      );

      final pdf = await repo.exportReportPdf(
        from: DateTime.utc(2030),
        to: DateTime.utc(2030, 1, 31),
      );
      expect(pdf.getOrElse((_) => throw StateError('')), [
        0x25,
        0x50,
        0x44,
        0x46,
      ]);
    });

    test('GET /audit parses PaginatedResponse<AuditLogEntry>', () async {
      final repo = RemoteAuditLogRepository(dio);
      when(
        () => dio.get<dynamic>(
          ApiEndpoints.auditLog,
          queryParameters: {'action': 'kyc.approve', 'page': 1, 'limit': 20},
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.auditLog),
          statusCode: 200,
          data: {
            'items': [
              {
                'id': 'aud-1',
                'actorId': 'admin-1',
                'action': 'kyc.approve',
                'resource': 'kyc',
                'resourceId': 'kyc-1',
                'metadata': {'role': 'donorPartner'},
                'createdAt': '2030-01-01T12:00:00.000Z',
              },
            ],
            'total': 1,
            'page': 1,
            'limit': 20,
          },
        ),
      );

      final page = await repo.getAuditLogs(
        action: 'kyc.approve',
        page: 1,
        limit: 20,
      );
      final res = page.getOrElse((_) => throw StateError(''));
      expect(res.total, 1);
      expect(res.items.single.action, 'kyc.approve');
      expect(res.items.single.metadata?['role'], 'donorPartner');
    });

    test(
      'feedbackRepositoryProvider stays local-only even with API_BASE_URL',
      () {
        final container = ProviderContainer(
          overrides: [
            apiConfigProvider.overrideWithValue(
              const ApiConfig(
                baseUrl: 'https://staging-surplus-api.hyourei.com',
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        expect(
          container.read(feedbackRepositoryProvider),
          isA<InMemoryFeedbackRepository>(),
        );
      },
    );
  });

  group('Staff Audit Regression Tests (P0–P2)', () {
    test(
      'R2PresignedUploader calls presign on apiDio and PUT on uploadDio',
      () async {
        final apiDio = _MockDio();
        final uploadDio = _MockDio();
        final uploader = R2PresignedUploader(
          apiDio: apiDio,
          uploadDio: uploadDio,
        );

        when(
          () => apiDio.post<dynamic>(
            ApiEndpoints.presignListingImage,
            data: {'mimeType': 'image/jpeg'},
          ),
        ).thenAnswer(
          (_) async => Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(
              path: ApiEndpoints.presignListingImage,
            ),
            statusCode: 200,
            data: {
              'key': 'listings/p-1/img.jpg',
              'uploadUrl': 'https://r2.example/put-signed',
            },
          ),
        );
        when(
          () => uploadDio.put<dynamic>(
            'https://r2.example/put-signed',
            data: any(named: 'data'),
            options: any(named: 'options'),
          ),
        ).thenAnswer(
          (_) async => Response<dynamic>(
            requestOptions: RequestOptions(
              path: 'https://r2.example/put-signed',
            ),
            statusCode: 200,
          ),
        );

        final key = await uploader.upload(
          presignEndpoint: ApiEndpoints.presignListingImage,
          mimeType: 'image/jpeg',
          bytes: Uint8List.fromList([1, 2, 3, 4]),
        );
        expect(key, 'listings/p-1/img.jpg');
      },
    );

    test(
      'RemoteListingRepository.updateListing never sends HTTPS URL as imageKey',
      () async {
        final repo = RemoteListingRepository(dio: dio);
        Map<String, dynamic>? sentBody;
        when(
          () => dio.patch<dynamic>(
            ApiEndpoints.listingById('lst-1'),
            data: any(named: 'data'),
          ),
        ).thenAnswer((invocation) async {
          sentBody = invocation.namedArguments[#data] as Map<String, dynamic>?;
          return Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(
              path: ApiEndpoints.listingById('lst-1'),
            ),
            statusCode: 200,
            data: {
              'id': 'lst-1',
              'partnerId': 'p-1',
              'title': 'Updated',
              'description': 'Desc',
              'channel': 'discount',
              'remainingQty': 3,
              'safeUntil': '2030-01-01T15:00:00.000Z',
              'status': 'active',
              'createdAt': '2030-01-01T10:00:00.000Z',
            },
          );
        });

        await repo.updateListing(
          listingId: 'lst-1',
          input: UpdateListingInput(
            title: 'Updated',
            description: 'Desc',
            channel: ListingChannel.discount,
            discountFormat: DiscountFormat.flashSale,
            originalPrice: 30000,
            discountedPrice: 15000,
            remainingQuantity: 3,
            pickupStart: DateTime.utc(2030, 1, 1, 10),
            pickupEnd: DateTime.utc(2030, 1, 1, 15),
            imageUrl: 'https://cdn.example/listings/p-1/old.jpg',
          ),
        );

        expect(sentBody?.containsKey('imageKey'), isFalse);
      },
    );

    test('AuthRepositoryImpl.restoreSession keeps valid cached session on '
        'offline connectionError', () async {
      final storage = InMemoryTokenStorage();
      final cachedClaims = JwtClaims(
        subject: 'usr-offline',
        displayName: 'Astro',
        email: 'astro@gmail.com',
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
      );
      await storage.saveTokens(
        AuthTokens(accessToken: 'opaque-tok', claims: cachedClaims),
      );

      when(
        () => dio.get<Map<String, dynamic>>(
          ApiEndpoints.me,
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: ApiEndpoints.me),
          type: DioExceptionType.connectionError,
        ),
      );

      final repo = AuthRepositoryImpl(
        dio: dio,
        tokenStorage: storage,
        googleAuthClient: _MockGoogleAuthClient(),
      );
      final restored = await repo.restoreSession();
      expect(restored.isRight(), isTrue);
      expect(restored.getOrElse((_) => null)?.claims?.subject, 'usr-offline');
    });

    test('KycApplication.copyWith preserves requestedRole', () {
      final app = KycApplication(
        id: 'kyc-1',
        userId: 'u-1',
        requestedRole: AppRole.donorPartner,
        organizationName: 'Resto',
        category: RecipientCategory.orphanage,
        address: 'Jl. 1',
        contactPhone: '081234567890',
        beneficiaryCount: 10,
        documents: const [],
        status: KycStatus.pending,
        submittedAt: DateTime.utc(2030),
      );
      final approved = app.copyWith(status: KycStatus.approved);
      expect(approved.requestedRole, AppRole.donorPartner);
    });
  });
}
