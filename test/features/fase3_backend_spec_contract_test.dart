import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/features/distribution/data/remote_distribution_repository.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/kyc/data/remote_kyc_repository.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_document.dart';
import 'package:surplus_share/features/kyc/domain/models/recipient_category.dart';
import 'package:surplus_share/features/kyc/domain/models/submit_kyc_input.dart';
import 'package:surplus_share/features/location/domain/models/geo_point.dart';
import 'package:surplus_share/features/reservation/data/payment_gateway_service.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';

class _MockDio extends Mock implements Dio;

void main() {
  late _MockDio dio;

  setUp(() {
    dio = _MockDio();
  });

  group('Fase 3 Backend SPEC — RemotePaymentGatewayService (Xendit)', () {
    test(
      'POST /reservations/:id/pay parses { paymentUrl, expiresAt }',
      () async {
        final service = RemotePaymentGatewayService(dio: dio);
        when(() => dio.post<dynamic>(ApiEndpoints.payReservation('res-1')))
            .thenAnswer(
              (_) async => Response<Map<String, dynamic>>(
                requestOptions: RequestOptions(
                  path: ApiEndpoints.payReservation('res-1'),
                ),
                statusCode: 200,
                data: {
                  'paymentUrl': 'https://checkout.xendit.co/web/session-abc',
                  'expiresAt': '2030-01-01T12:30:00.000Z',
                },
              ),
            );

        final session = await service.createCheckoutSession(
          reservationId: 'res-1',
          method: PaymentMethod.qris,
          amount: 25000,
          expiresAt: DateTime.utc(2030, 1, 1, 12),
        );

        expect(
          session.checkoutUrl.toString(),
          'https://checkout.xendit.co/web/session-abc',
        );
        expect(session.expiresAt, DateTime.utc(2030, 1, 1, 12, 30));
      },
    );
  });

  group('Fase 3 Backend SPEC — RemoteDistributionRepository', () {
    test(
      'routes getTasks by role and sends strict POST /distributions',
      () async {
        final repo = RemoteDistributionRepository(dio: dio);
        when(() => dio.get<dynamic>(ApiEndpoints.ownDistributions)).thenAnswer(
          (_) async => Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(path: ApiEndpoints.ownDistributions),
            statusCode: 200,
            data: {
              'items': [
                {
                  'id': 'dist-1',
                  'listingId': 'lst-1',
                  'partnerId': 'p-1',
                  'recipientId': 'rec-1',
                  'volunteerId': 'vol-1',
                  'qty': 4,
                  'status': 'pickedup',
                  'createdAt': '2030-01-01T10:00:00.000Z',
                  'pickedUpAt': '2030-01-01T10:30:00.000Z',
                },
              ],
              'total': 1,
              'page': 1,
              'limit': 20,
            },
          ),
        );

        final loaded = await repo.getTasks(role: AppRole.donorPartner);
        expect(loaded.isRight(), isTrue);
        final task = loaded.getOrElse((_) => []).single;
        expect(task.id, 'dist-1');
        expect(task.portions, 4);
        expect(task.status, DistributionStatus.pickedUp);

        Map<String, dynamic>? createBody;
        when(
          () => dio.post<dynamic>(
            ApiEndpoints.distributions,
            data: any(named: 'data'),
          ),
        ).thenAnswer((invocation) async {
          createBody =
              invocation.namedArguments[#data] as Map<String, dynamic>?;
          return Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(path: ApiEndpoints.distributions),
            statusCode: 201,
            data: {
              'id': 'dist-2',
              'listingId': 'lst-1',
              'partnerId': 'p-1',
              'recipientId': 'rec-1',
              'qty': 5,
              'status': 'open',
              'createdAt': '2030-01-01T11:00:00.000Z',
            },
          );
        });

        final created = await repo.createTask(
          const CreateDistributionInput(
            listingId: 'lst-1',
            listingTitle: 'Nasi Box',
            partnerId: 'p-1',
            partnerName: 'Resto',
            storeAddress: 'Jl. Sudirman 10',
            storeLocation: GeoPoint(latitude: -6.2, longitude: 106.8),
            recipientId: 'rec-1',
            recipientName: 'Panti Harapan',
            recipientAddress: 'Jl. Tebet 18',
            recipientLocation: GeoPoint(latitude: -6.23, longitude: 106.85),
            portions: 5,
          ),
        );
        expect(created.isRight(), isTrue);
        expect(
          createBody,
          equals({'listingId': 'lst-1', 'recipientId': 'rec-1', 'qty': 5}),
        );

        when(() => dio.post<dynamic>(ApiEndpoints.pickupDistribution('dist-2')))
            .thenAnswer(
              (_) async => Response<Map<String, dynamic>>(
                requestOptions: RequestOptions(
                  path: ApiEndpoints.pickupDistribution('dist-2'),
                ),
                statusCode: 200,
                data: {
                  'id': 'dist-2',
                  'listingId': 'lst-1',
                  'partnerId': 'p-1',
                  'recipientId': 'rec-1',
                  'volunteerId': 'vol-1',
                  'qty': 5,
                  'status': 'pickedup',
                  'createdAt': '2030-01-01T11:00:00.000Z',
                },
              ),
            );
        final pickedUp = await repo.markPickedUp(
          taskId: 'dist-2',
          volunteerId: 'vol-1',
          pin: 'ignored',
        );
        expect(pickedUp.isRight(), isTrue);
        expect(
          pickedUp.getOrElse((_) => throw StateError('')).status,
          DistributionStatus.pickedUp,
        );
      },
    );
  });

  group('Fase 3 Backend SPEC — RemoteKycRepository & Quota', () {
    test('POST /kyc + register documents, GET /kyc/mine { items }, '
        'POST /approve (no body), GET /me/donation-quota', () async {
      final repo = RemoteKycRepository(dio: dio);

      when(
        () => dio.post<dynamic>(
          ApiEndpoints.kyc,
          data: {'requestedRole': 'donorPartner'},
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.kyc),
          statusCode: 201,
          data: {
            'id': 'kyc-1',
            'userId': 'u-1',
            'requestedRole': 'donorPartner',
            'status': 'pending',
            'createdAt': '2030-01-01T10:00:00.000Z',
          },
        ),
      );

      when(
        () => dio.post<dynamic>(
          ApiEndpoints.kycDocuments('kyc-1'),
          data: {
            'docType': 'holderId',
            'r2Key': 'kyc/u-1/id.jpg',
            'mimeType': 'image/jpeg',
            'sizeBytes': 1024,
          },
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(
            path: ApiEndpoints.kycDocuments('kyc-1'),
          ),
          statusCode: 201,
          data: {
            'id': 'doc-1',
            'kycId': 'kyc-1',
            'docType': 'holderId',
            'r2Key': 'kyc/u-1/id.jpg',
            'mimeType': 'image/jpeg',
            'sizeBytes': 1024,
            'url': 'https://r2.signed/kyc/u-1/id.jpg',
          },
        ),
      );

      final submitted = await repo.submitApplication(
        const SubmitKycInput(
          userId: 'u-1',
          requestedRole: AppRole.donorPartner,
          organizationName: 'Resto Jaya',
          category: RecipientCategory.orphanage,
          address: 'Jl. Merdeka 1',
          contactPhone: '081234567890',
          beneficiaryCount: 20,
          documents: [
            KycDocument(
              type: KycDocumentType.representativeIdCard,
              fileName: 'ktp.jpg',
              filePath: 'kyc/u-1/id.jpg',
              r2Key: 'kyc/u-1/id.jpg',
              mimeType: 'image/jpeg',
              fileSizeBytes: 1024,
            ),
          ],
        ),
      );
      expect(submitted.isRight(), isTrue);
      expect(
        submitted.getOrElse((_) => throw StateError('')).requestedRole,
        AppRole.donorPartner,
      );

      when(() => dio.get<dynamic>(ApiEndpoints.myKyc)).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.myKyc),
          statusCode: 200,
          data: {
            'items': [
              {
                'id': 'kyc-1',
                'userId': 'u-1',
                'requestedRole': 'donorPartner',
                'status': 'approved',
                'createdAt': '2030-01-01T10:00:00.000Z',
              },
            ],
            'total': 1,
            'page': 1,
            'limit': 20,
          },
        ),
      );
      final mine = await repo.getApplicationForUser('u-1');
      expect(mine.getOrElse((_) => null)?.status, KycStatus.approved);

      when(() => dio.post<dynamic>(ApiEndpoints.approveKyc('kyc-1')))
          .thenAnswer(
            (_) async => Response<Map<String, dynamic>>(
              requestOptions: RequestOptions(
                path: ApiEndpoints.approveKyc('kyc-1'),
              ),
              statusCode: 200,
              data: {
                'id': 'kyc-1',
                'userId': 'u-1',
                'requestedRole': 'donorPartner',
                'status': 'approved',
                'createdAt': '2030-01-01T10:00:00.000Z',
              },
            ),
          );
      final approved = await repo.approveApplication(
        applicationId: 'kyc-1',
        reviewerId: 'admin-1',
        dailyQuota: 30,
      );
      expect(approved.isRight(), isTrue);

      when(() => dio.get<dynamic>(ApiEndpoints.myDailyQuota)).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: ApiEndpoints.myDailyQuota),
          statusCode: 200,
          data: {'day': '2030-01-01', 'used': 7, 'remaining': 23},
        ),
      );
      final quota = await repo.getDailyQuota('u-1');
      final q = quota.getOrElse((_) => throw StateError(''));
      expect(q.dateKey, '2030-01-01');
      expect(q.usedToday, 7);
      expect(q.dailyLimit, 30);
      expect(q.remaining, 23);
    });
  });
}
