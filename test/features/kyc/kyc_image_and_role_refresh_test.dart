import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/auth/models/auth_failure.dart';
import 'package:surplus_share/core/auth/models/auth_state.dart';
import 'package:surplus_share/core/auth/models/auth_tokens.dart';
import 'package:surplus_share/core/auth/models/jwt_claims.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/auth/repository/auth_repository.dart';
import 'package:surplus_share/core/auth/storage/token_storage.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/features/kyc/data/kyc_repository.dart';
import 'package:surplus_share/features/kyc/domain/models/daily_donation_quota.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_application.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_failure.dart';
import 'package:surplus_share/features/kyc/domain/models/recipient_category.dart';
import 'package:surplus_share/features/kyc/domain/models/submit_kyc_input.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/kyc/presentation/widgets/kyc_document_preview_gallery.dart';
import 'package:surplus_share/features/listing/presentation/widgets/listing_photo_view.dart';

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

class _MutableAuthRepository implements AuthRepository {
  new({required this.initialTokens, this.refreshedTokens});

  final AuthTokens initialTokens;
  AuthTokens? refreshedTokens;
  int restoreCalls = 0;

  @override
  Future<Either<AuthFailure, AuthTokens>> signInWithGoogle({
    String? debugAccountId,
  }) async => right(initialTokens);

  @override
  Future<Either<AuthFailure, Unit>> logout() async => right(unit);

  @override
  Future<Either<AuthFailure, AuthTokens?>> restoreSession() async {
    restoreCalls++;
    return right(refreshedTokens ?? initialTokens);
  }
}

class _StubKycRepository implements KycRepository {
  new(this.application);

  final KycApplication application;

  @override
  Future<Either<KycFailure, KycApplication?>> getApplicationForUser(
    String userId,
  ) async => right(application);

  @override
  Future<Either<KycFailure, DailyDonationQuota>> getDailyQuota(
    String userId,
  ) async => right(
    DailyDonationQuota(
      userId: userId,
      dateKey: '2026-12-02',
      dailyLimit: 25,
      usedToday: 0,
    ),
  );

  @override
  Future<Either<KycFailure, KycApplication>> approveApplication({
    required String applicationId,
    required String reviewerId,
    required int dailyQuota,
  }) => throw UnimplementedError();

  @override
  Future<Either<KycFailure, DailyDonationQuota>> consumeDailyQuota({
    required String userId,
    required int quantity,
  }) => throw UnimplementedError();

  @override
  Future<Either<KycFailure, List<KycApplication>>> getPendingApplications() =>
      throw UnimplementedError();

  @override
  Future<Either<KycFailure, DailyDonationQuota>> refundDailyQuota({
    required String userId,
    required int quantity,
  }) => throw UnimplementedError();

  @override
  Future<Either<KycFailure, KycApplication>> rejectApplication({
    required String applicationId,
    required String reviewerId,
    required String reason,
  }) => throw UnimplementedError();

  @override
  Future<Either<KycFailure, KycApplication>> submitApplication(
    SubmitKycInput input,
  ) => throw UnimplementedError();
}

void main() {
  group('KYC imageUrl & Silent Role Refresh', () {
    test('KycDocument and KycApplication parse imageUrl and exclude PDFs from '
        'previewImageUrls', () {
      final app = KycApplication.fromJson(const <String, dynamic>{
        'id': 'kyc-1',
        'userId': 'u-1',
        'requestedRole': 'donor_partner',
        'organizationName': 'Bakery Harapan',
        'status': 'pending',
        'imageUrl': 'https://cdn.example.test/kyc/top.jpg',
        'submittedAt': '2026-12-02T03:00:00.000Z',
        'documents': [
          {
            'id': 'doc-1',
            'docType': 'holderId',
            'r2Key': 'kyc/u-1/ktp.jpg',
            'imageUrl': 'https://cdn.example.test/kyc/ktp.jpg',
            'mimeType': 'image/jpeg',
            'sizeBytes': 12000,
          },
          {
            'id': 'doc-2',
            'docType': 'businessLegality',
            'r2Key': 'kyc/u-1/akta.pdf',
            'imageUrl': 'https://cdn.example.test/kyc/akta.pdf',
            'mimeType': 'application/pdf',
            'sizeBytes': 24000,
          },
        ],
      });

      expect(app.imageUrl, 'https://cdn.example.test/kyc/top.jpg');
      expect(app.documents.first.url, 'https://cdn.example.test/kyc/ktp.jpg');
      expect(app.documents.last.isPdf, isTrue);
      expect(app.previewImageUrls, const [
        'https://cdn.example.test/kyc/top.jpg',
        'https://cdn.example.test/kyc/ktp.jpg',
      ]);
    });

    testWidgets(
      'KycDocumentPreviewGallery renders ListingPhotoView for each imageUrl',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: KycDocumentPreviewGallery(
                imageUrls: [
                  'https://cdn.example.test/kyc/ktp.jpg',
                  'https://cdn.example.test/kyc/siup.jpg',
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(ListingPhotoView), findsNWidgets(2));
        expect(find.text('Perbesar'), findsNWidgets(2));
      },
    );

    test(
      'KycNotifier.loadMyKyc silently refreshes AuthNotifier role when KYC is '
      'approved without entering AuthLoading',
      () async {
        final now = DateTime.utc(2026, 12, 2, 10);
        final initialTokens = AuthTokens(
          accessToken: 'tok-1',
          claims: JwtClaims(
            subject: 'u-1',
            displayName: 'Budi',
            email: 'budi@example.test',
            kycStatus: KycStatus.pending,
            expiresAt: now.add(const Duration(hours: 2)),
          ),
        );
        final promotedTokens = AuthTokens(
          accessToken: 'tok-1',
          claims: JwtClaims(
            subject: 'u-1',
            displayName: 'Budi',
            email: 'budi@example.test',
            role: AppRole.donorPartner,
            kycStatus: KycStatus.approved,
            expiresAt: now.add(const Duration(hours: 2)),
          ),
        );
        final authRepo = _MutableAuthRepository(
          initialTokens: initialTokens,
          refreshedTokens: promotedTokens,
        );
        final approvedKyc = KycApplication(
          id: 'kyc-1',
          userId: 'u-1',
          requestedRole: AppRole.donorPartner,
          organizationName: 'Bakery Harapan',
          category: RecipientCategory.orphanage,
          address: 'Jl. Merdeka',
          contactPhone: '08123456789',
          beneficiaryCount: 20,
          documents: const [],
          status: KycStatus.approved,
          submittedAt: now,
        );

        final container = ProviderContainer(
          overrides: [
            clockProvider.overrideWithValue(() => now),
            cacheStoreProvider.overrideWithValue(
              InMemoryCacheStore(clock: () => now),
            ),
            tokenStorageProvider.overrideWithValue(_MemTokenStorage()),
            authRepositoryProvider.overrideWithValue(authRepo),
            kycRepositoryProvider.overrideWithValue(
              _StubKycRepository(approvedKyc),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authNotifierProvider.notifier).signInWithGoogle();
        expect(container.read(currentClaimsProvider)?.role, AppRole.consumer);

        final seenStates = <AuthState>[];
        container.listen<AuthState>(
          authNotifierProvider,
          (_, next) => seenStates.add(next),
        );

        await container
            .read(kycNotifierProvider.notifier)
            .loadMyKyc(silent: true);

        expect(authRepo.restoreCalls, 1);
        expect(
          container.read(currentClaimsProvider)?.role,
          AppRole.donorPartner,
        );
        expect(
          container.read(currentClaimsProvider)?.kycStatus,
          KycStatus.approved,
        );
        // Must never emit AuthLoading during silent role refresh.
        expect(seenStates.whereType<AuthLoading>(), isEmpty);
      },
    );
  });
}
