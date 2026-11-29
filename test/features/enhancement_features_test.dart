import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:surplus_share/core/utils/external_map_launcher.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/core/utils/handover_qr_codec.dart';
import 'package:surplus_share/core/utils/pdf_file_storage_service.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/feedback/data/feedback_repository.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';
import 'package:surplus_share/features/feedback/presentation/provider/feedback_provider.dart';
import 'package:surplus_share/features/impact/data/volunteer_certificate_pdf_generator.dart';
import 'package:surplus_share/features/impact/domain/models/volunteer_impact.dart';
import 'package:surplus_share/features/impact/presentation/provider/impact_provider.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/listing_template.dart';
import 'package:surplus_share/features/listing/domain/models/pickup_window.dart';
import 'package:surplus_share/features/location/data/device_push_token_service.dart';
import 'package:surplus_share/features/location/domain/models/geo_point.dart';
import 'package:surplus_share/features/location/domain/policy/pickup_reminder_policy.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';

void main() {
  group('HandoverQrCodec', () {
    test('encodes and decodes orderCode + 6-digit PIN round-trip', () {
      final encoded = HandoverQrCodec.encode(
        orderCode: 'ss-ab12',
        pin: '482910',
      );
      expect(encoded, 'SS-AB12|482910');

      final decoded = HandoverQrCodec.decode(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.orderCode, 'SS-AB12');
      expect(decoded.pin, '482910');
    });

    test('rejects malformed payloads or non-6-digit PINs', () {
      expect(HandoverQrCodec.decode(''), isNull);
      expect(HandoverQrCodec.decode('SS-AB12'), isNull);
      expect(HandoverQrCodec.decode('SS-AB12|12345'), isNull);
      expect(HandoverQrCodec.decode('SS-AB12|abcdef'), isNull);
      expect(HandoverQrCodec.decode('|123456'), isNull);
    });
  });

  group('ExternalMapLauncher', () {
    const origin = GeoPoint(latitude: -6.2000, longitude: 106.8166);
    const dest = GeoPoint(latitude: -6.2100, longitude: 106.8300);

    test('builds valid HTTPS Google Maps pin and directions URIs', () {
      final pinUri = ExternalMapLauncher.buildPinUri(origin);
      expect(pinUri.scheme, 'https');
      expect(pinUri.host, 'www.google.com');
      expect(pinUri.queryParameters['query'], '-6.2,106.8166');

      final dirUri = ExternalMapLauncher.buildDirectionsUri(
        origin: origin,
        destination: dest,
      );
      expect(dirUri.scheme, 'https');
      expect(dirUri.queryParameters['origin'], '-6.2,106.8166');
      expect(dirUri.queryParameters['destination'], '-6.21,106.83');
    });
  });

  group('PdfFileStorageService', () {
    test(
      'saves PDF bytes into surplus_share_reports and returns path',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('ss_pdf_test_');
        try {
          final bytes = Uint8List.fromList([0x25, 0x50, 0x44, 0x46]);
          final savedPath = await PdfFileStorageService.savePdf(
            fileName: 'CSR-TEST-01',
            bytes: bytes,
            baseDirectory: tempDir,
          );

          expect(savedPath, contains(PdfFileStorageService.reportsFolderName));
          expect(savedPath, endsWith('CSR-TEST-01.pdf'));
          final file = File(savedPath);
          expect(file.existsSync(), isTrue);
          expect(await file.readAsBytes(), bytes);
        } finally {
          await tempDir.delete(recursive: true);
        }
      },
    );

    test('sanitizes illegal chars, blank names, and case-insensitive .PDF', () {
      expect(
        PdfFileStorageService.sanitizeFileName('REPORT:2026?.PDF'),
        'REPORT_2026_.PDF',
      );
      expect(
        PdfFileStorageService.sanitizeFileName('   '),
        'surplus_share_report.pdf',
      );
    });
  });

  group('ListingTemplate', () {
    test('round-trips JSON cleanly with value equality', () {
      const tpl = ListingTemplate(
        id: 'tpl-1',
        title: 'Roti Artisan Sore',
        description: 'Campuran roti panggang harian.',
        channel: ListingChannel.discount,
        discountFormat: DiscountFormat.flashSale,
        originalPrice: 60000,
        discountedPrice: 25000,
        defaultQuantity: 8,
        pickupDurationHours: 2,
        halalStatus: HalalStatus.halalCertified,
        category: FoodCategory.bakery,
        imageUrl: 'https://example.com/roti.jpg',
      );

      final restored = ListingTemplate.fromJson(tpl.toJson());
      expect(restored, tpl);
      expect(restored.hashCode, tpl.hashCode);
    });
  });

  group('FoodSafetyFeedback & InMemoryFeedbackRepository', () {
    test('requires detailed comment when food is reported unsafe', () {
      final unsafeNoComment = FoodSafetyFeedback(
        id: 'fb-1',
        targetId: 'res-1',
        orderCode: 'SS-0001',
        partnerId: 'partner-1',
        partnerName: 'Roti',
        authorId: 'user-1',
        rating: 2,
        isFoodSafe: false,
        comment: 'basi',
        createdAt: DateTime.utc(2026, 6),
      );
      expect(unsafeNoComment.validate(), isNotNull);

      final safeValid = FoodSafetyFeedback(
        id: 'fb-2',
        targetId: 'res-1',
        orderCode: 'SS-0001',
        partnerId: 'partner-1',
        partnerName: 'Roti',
        authorId: 'user-1',
        rating: 5,
        isFoodSafe: true,
        createdAt: DateTime.utc(2026, 6),
      );
      expect(safeValid.validate(), isNull);
    });

    test(
      'prevents duplicate feedback submission for the same target',
      () async {
        final repo = InMemoryFeedbackRepository();
        final fb = FoodSafetyFeedback(
          id: 'fb-1',
          targetId: 'res-1',
          orderCode: 'SS-0001',
          partnerId: 'partner-1',
          partnerName: 'Roti',
          authorId: 'user-1',
          rating: 5,
          isFoodSafe: true,
          createdAt: DateTime.utc(2026, 6),
        );

        final first = await repo.submit(fb);
        expect(first.isRight(), isTrue);

        final duplicate = await repo.submit(fb);
        expect(duplicate.isLeft(), isTrue);
      },
    );
  });

  group('PickupReminderPolicy', () {
    test('flags confirmed reservations ending within 30 minutes once', () {
      final now = DateTime.utc(2026, 6, 1, 18, 40);
      final dueReservation = Reservation(
        id: 'res-due',
        orderCode: 'SS-1111',
        listingId: 'lst-1',
        listingTitle: 'Roti Sore',
        partnerId: 'partner-1',
        customerId: 'user-1',
        channel: ListingChannel.discount,
        quantity: 1,
        totalAmount: 20000,
        status: ReservationStatus.confirmed,
        pickupWindow: PickupWindow(
          start: DateTime.utc(2026, 6, 1, 18),
          end: DateTime.utc(2026, 6, 1, 19),
        ),
        createdAt: DateTime.utc(2026, 6, 1, 17),
        pickupPin: '123456',
      );
      final farReservation = Reservation(
        id: 'res-far',
        orderCode: 'SS-2222',
        listingId: 'lst-2',
        listingTitle: 'Nasi Box',
        partnerId: 'partner-1',
        customerId: 'user-1',
        channel: ListingChannel.discount,
        quantity: 1,
        totalAmount: 15000,
        status: ReservationStatus.confirmed,
        pickupWindow: PickupWindow(
          start: DateTime.utc(2026, 6, 1, 19),
          end: DateTime.utc(2026, 6, 1, 21),
        ),
        createdAt: DateTime.utc(2026, 6, 1, 17),
        pickupPin: '654321',
      );

      final due = PickupReminderPolicy.findDueReminders(
        reservations: [dueReservation, farReservation],
        currentUserId: 'user-1',
        now: now,
      );
      expect(due, hasLength(1));
      expect(due.first.reservationId, 'res-due');
      expect(due.first.minutesRemaining, 20);

      final deduped = PickupReminderPolicy.findDueReminders(
        reservations: [dueReservation],
        currentUserId: 'user-1',
        now: now,
        alreadyRemindedIds: {'res-due'},
      );
      expect(deduped, isEmpty);

      final subMinuteLead = PickupReminderPolicy.findDueReminders(
        reservations: [dueReservation],
        currentUserId: 'user-1',
        now: DateTime.utc(2026, 6, 1, 18, 59, 30),
        leadTime: const Duration(seconds: 45),
      );
      expect(subMinuteLead, hasLength(1));
      expect(subMinuteLead.first.minutesRemaining, 1);
    });
  });

  group('VolunteerImpactCalculator & PdfVolunteerCertificateGenerator', () {
    const store = GeoPoint(latitude: -6.2, longitude: 106.8);
    const panti = GeoPoint(latitude: -6.22, longitude: 106.82);

    DistributionTask makeTask({
      required String id,
      required DistributionStatus status,
      required int portions,
      String? volunteerId,
      String? volunteerName,
      bool isSelfPickup = false,
    }) {
      return DistributionTask(
        id: id,
        orderCode: 'DIST-$id',
        listingId: 'lst-1',
        listingTitle: 'Donasi Roti',
        partnerId: 'p-1',
        partnerName: 'Bakery A',
        storeAddress: 'Jl. A',
        storeLocation: store,
        recipientId: 'r-1',
        recipientName: 'Panti B',
        recipientAddress: 'Jl. B',
        recipientLocation: panti,
        portions: portions,
        status: status,
        createdAt: DateTime.utc(2026, 6),
        volunteerId: volunteerId,
        volunteerName: volunteerName,
        isSelfPickup: isSelfPickup,
      );
    }

    test('ranks volunteers by delivered portions and excludes self-pickup', () {
      final board = VolunteerImpactCalculator.buildLeaderboard([
        makeTask(
          id: '1',
          status: DistributionStatus.delivered,
          portions: 10,
          volunteerId: 'v-1',
          volunteerName: 'Budi',
        ),
        makeTask(
          id: '2',
          status: DistributionStatus.delivered,
          portions: 20,
          volunteerId: 'v-2',
          volunteerName: 'Siti',
        ),
        makeTask(
          id: '3',
          status: DistributionStatus.delivered,
          portions: 50,
          volunteerId: 'r-1',
          volunteerName: 'Self Pickup',
          isSelfPickup: true,
        ),
        makeTask(
          id: '4',
          status: DistributionStatus.accepted,
          portions: 40,
          volunteerId: 'v-1',
          volunteerName: 'Budi',
        ),
      ]);

      expect(board, hasLength(2));
      expect(board.first.volunteerId, 'v-2');
      expect(board.first.totalPortions, 20);
      // SSOT ImpactCalculator: 20 * 0.40 = 8.0 kg food, 8.0 * 2.5 = 20.0 kg CO2
      expect(board.first.foodSavedKg, 8.0);
      expect(board.first.co2AvoidedKg, 20.0);
      expect(board.last.volunteerId, 'v-1');

      final filteredOut = VolunteerImpactCalculator.buildLeaderboard(
        [
          makeTask(
            id: '1',
            status: DistributionStatus.delivered,
            portions: 10,
            volunteerId: 'v-1',
            volunteerName: 'Budi',
          ),
        ],
        periodStart: DateTime.utc(2026, 7),
        periodEnd: DateTime.utc(2026, 8),
      );
      expect(filteredOut, isEmpty);
    });

    test(
      'generates non-empty valid PDF bytes for volunteer certificate',
      () async {
        const entry = VolunteerLeaderboardEntry(
          volunteerId: 'v-1',
          volunteerName: 'Siti Relawan',
          deliveredTasks: 5,
          totalPortions: 40,
          foodSavedKg: 18,
          co2AvoidedKg: 45,
        );
        final bytes = await const PdfVolunteerCertificateGenerator()
            .generatePdf(
              entry: entry,
              periodLabel: '2026-06',
              issuedAt: DateTime.utc(2026, 6, 30),
            );
        expect(bytes, isNotEmpty);
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      },
    );
  });

  group('DemoDevicePushTokenService & State Value Equality', () {
    test('rejects empty token or platform and accepts valid inputs', () async {
      const svc = DemoDevicePushTokenService();
      expect(
        (await svc.registerToken(token: '  ', platform: 'android')).isLeft(),
        isTrue,
      );
      expect(
        (await svc.registerToken(token: 'fcm-123', platform: ' ')).isLeft(),
        isTrue,
      );
      expect(
        (await svc.registerToken(
          token: 'fcm-123',
          platform: 'android',
        )).isRight(),
        isTrue,
      );
    });

    test('FeedbackState and VolunteerCertificateState implement ==', () {
      const s1 = FeedbackState(isSubmitting: true);
      const s2 = FeedbackState(isSubmitting: true);
      expect(s1, s2);
      expect(s1.hashCode, s2.hashCode);

      const c1 = VolunteerCertificateState(lastSavedPath: '/a.pdf');
      const c2 = VolunteerCertificateState(lastSavedPath: '/a.pdf');
      expect(c1, c2);
      expect(c1.copyWith(clearSavedPath: true).lastSavedPath, isNull);
    });
  });

  group('Jakarta WIB (UTC+7) Formatting', () {
    test('formats UTC timestamps to Jakarta WIB (+7 hours)', () {
      final utc = DateTime.utc(2026, 6, 1, 11, 30);
      expect(AppFormatters.formatWibDate(utc), '2026-06-01');
      expect(AppFormatters.formatWibTime(utc), '18:30 WIB');
      expect(AppFormatters.formatWibDateTime(utc), '2026-06-01 18:30 WIB');

      final window = PickupWindow(
        start: DateTime.utc(2026, 6, 1, 11),
        end: DateTime.utc(2026, 6, 1, 13),
      );
      expect(window.formatWindowRange(), '18:00 - 20:00 WIB');
    });
  });
}
