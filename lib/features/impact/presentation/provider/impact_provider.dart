import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/core/utils/pdf_file_storage_service.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/distribution/presentation/provider/distribution_provider.dart';
import 'package:surplus_share/features/impact/data/csr_pdf_report_generator.dart';
import 'package:surplus_share/features/impact/data/csr_report_repository.dart';
import 'package:surplus_share/features/impact/data/remote_leaderboard_repository.dart';
import 'package:surplus_share/features/impact/data/volunteer_certificate_pdf_generator.dart';
import 'package:surplus_share/features/impact/domain/models/csr_report_data.dart';
import 'package:surplus_share/features/impact/domain/models/impact_failure.dart';
import 'package:surplus_share/features/impact/domain/models/impact_summary.dart';
import 'package:surplus_share/features/impact/domain/models/volunteer_impact.dart';
import 'package:surplus_share/features/impact/domain/policy/impact_calculator.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/reservation/domain/models/handover_receipt.dart';
import 'package:surplus_share/features/reservation/presentation/provider/reservation_provider.dart';
import 'package:uuid/uuid.dart';

@immutable
class CsrReportState {
  const new({
    this.lastReportData,
    this.lastPdfBytes,
    this.lastSavedPath,
    this.isGenerating = false,
    this.failure,
  });

  final CsrReportData? lastReportData;
  final Uint8List? lastPdfBytes;
  final String? lastSavedPath;
  final bool isGenerating;
  final ImpactFailure? failure;

  CsrReportState copyWith({
    CsrReportData? lastReportData,
    Uint8List? lastPdfBytes,
    String? lastSavedPath,
    bool? isGenerating,
    ImpactFailure? failure,
    bool clearFailure = false,
    bool clearSavedPath = false,
  }) {
    return CsrReportState(
      lastReportData: lastReportData ?? this.lastReportData,
      lastPdfBytes: lastPdfBytes ?? this.lastPdfBytes,
      lastSavedPath: clearSavedPath
          ? null
          : (lastSavedPath ?? this.lastSavedPath),
      isGenerating: isGenerating ?? this.isGenerating,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CsrReportState &&
        other.lastReportData == lastReportData &&
        identical(other.lastPdfBytes, lastPdfBytes) &&
        other.lastSavedPath == lastSavedPath &&
        other.isGenerating == isGenerating &&
        other.failure == failure;
  }

  @override
  int get hashCode => Object.hash(
    lastReportData,
    lastPdfBytes?.length,
    lastSavedPath,
    isGenerating,
    failure,
  );
}

final csrReportGeneratorProvider = Provider<CsrReportGenerator>((ref) {
  return const PdfCsrReportGenerator();
});

typedef PdfFileSaver = Future<String> Function({
  required String fileName,
  required Uint8List bytes,
});

typedef PdfFileOpener = Future<bool> Function(String filePath);

final pdfFileSaverProvider = Provider<PdfFileSaver>((ref) {
  return PdfFileStorageService.savePdf;
});

final pdfFileOpenerProvider = Provider<PdfFileOpener>((ref) {
  return PdfFileStorageService.openPdfFile;
});

final leaderboardRepositoryProvider = Provider<RemoteLeaderboardRepository?>((
  ref,
) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) return null;
  return RemoteLeaderboardRepository(dio: ref.watch(authenticatedDioProvider));
});

final remoteLeaderboardProvider = FutureProvider<LeaderboardSnapshot?>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final repo = ref.watch(leaderboardRepositoryProvider);
  if (repo == null) return null;
  return await repo.fetchAll();
});

Map<String, FoodCategory> _listingCategories(Ref ref, {bool watch = true}) {
  final listings = watch
      ? ref.watch(listingNotifierProvider.select((state) => state.items))
      : ref.read(listingNotifierProvider).items;
  return {
    for (final item in listings)
      if (item.foodSafety != null) item.id: item.foodSafety!.category,
  };
}

/// Live personal impact summary for the currently authenticated user.
final myImpactSummaryProvider = Provider<ImpactSummary>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) {
    return ImpactCalculator.computeSummary(receipts: const []);
  }

  final reservations = ref.watch(
    reservationNotifierProvider.select((state) => state.items),
  );
  final receipts = [
    for (final r in reservations)
      if (r.receipt != null && r.customerId == userId) r.receipt!,
  ];

  return ImpactCalculator.computeSummary(
    receipts: receipts,
    categoryByListingId: _listingCategories(ref),
  );
});

/// Live partner business impact summary, optionally filtered by date period.
/// Auto-disposes so date-ranged queries never leak memory.
final ProviderFamily<ImpactSummary, ({DateTime? start, DateTime? end})>
partnerImpactSummaryProvider = Provider.autoDispose
    .family<ImpactSummary, ({DateTime? start, DateTime? end})>((ref, period) {
      final partnerId = ref.watch(currentUserIdProvider);
      if (partnerId == null) {
        return ImpactCalculator.computeSummary(receipts: const []);
      }

      final reservations = ref.watch(
        reservationNotifierProvider.select((state) => state.partnerItems),
      );
      final receipts = [
        for (final r in reservations)
          if (r.receipt != null && r.partnerId == partnerId) r.receipt!,
      ];

      return ImpactCalculator.computeSummary(
        receipts: receipts,
        categoryByListingId: _listingCategories(ref),
        periodStart: period.start,
        periodEnd: period.end,
      );
    });

final csrReportNotifierProvider =
    NotifierProvider<CsrReportNotifier, CsrReportState>(CsrReportNotifier.new);

class CsrReportNotifier extends Notifier<CsrReportState> {
  static const _uuid = Uuid();

  @override
  CsrReportState build() {
    // Watching currentUserIdProvider ensures a previous partner's exported PDF
    // never leaks to the next logged-in account.
    ref.watch(currentUserIdProvider);
    return const CsrReportState();
  }

  /// Generates an official CSR/ESG PDF report (`Uint8List`) for the active
  /// partner within `[periodStart, periodEnd]`.
  Future<Uint8List?> exportPartnerCsrPdf({
    required String organizationName,
    required DateTime periodStart,
    required DateTime periodEnd,
  }) async {
    if (state.isGenerating) return null;
    final permissions = ref.read(currentPermissionProvider);
    if (!ImpactCalculator.canExportCsrReport(permissions)) {
      state = state.copyWith(failure: const ImpactPermissionDeniedFailure());
      return null;
    }

    if (organizationName.trim().isEmpty) {
      state = state.copyWith(
        failure: const ImpactValidationFailure(
          'Nama organisasi/mitra wajib diisi.',
        ),
      );
      return null;
    }
    if (!periodEnd.isAfter(periodStart)) {
      state = state.copyWith(
        failure: const ImpactValidationFailure(
          'Tanggal akhir periode harus setelah tanggal mulai.',
        ),
      );
      return null;
    }

    final partnerId = ref.read(currentUserIdProvider);
    if (partnerId == null) {
      state = state.copyWith(failure: const ImpactPermissionDeniedFailure());
      return null;
    }

    state = state.copyWith(isGenerating: true, clearFailure: true);

    try {
      final startUtc = periodStart.toUtc();
      final endUtc = periodEnd.toUtc();
      final receiptById = <String, HandoverReceipt>{};
      final reservations = ref.read(reservationNotifierProvider).items;
      for (final r in reservations) {
        final rec = r.receipt;
        if (rec != null &&
            r.partnerId == partnerId &&
            !rec.handedOverAt.toUtc().isBefore(startUtc) &&
            !rec.handedOverAt.toUtc().isAfter(endUtc)) {
          receiptById[rec.receiptId] = rec;
        }
      }

      var serverCompletedDistributions = 0;
      int? serverDonatedItems;
      var isServerSynced = false;

      final remoteCsrRepo = ref.read(csrReportRepositoryProvider);
      if (remoteCsrRepo != null) {
        final reservationRepo = ref.read(reservationRepositoryProvider);
        final (remoteReportRes, remoteReceiptsRes) = await (
          remoteCsrRepo.getReport(from: periodStart, to: periodEnd),
          reservationRepo.getPartnerReceipts(),
        ).wait;
        if (!ref.mounted) return null;

        remoteReportRes.fold((_) {}, (backendSummary) {
          isServerSynced = true;
          serverDonatedItems = backendSummary.donatedItems;
          serverCompletedDistributions = backendSummary.completedDistributions;
        });

        remoteReceiptsRes.fold((_) {}, (remoteReceipts) {
          isServerSynced = true;
          for (final rec in remoteReceipts) {
            final handedAt = rec.handedOverAt.toUtc();
            if (!handedAt.isBefore(startUtc) && !handedAt.isAfter(endUtc)) {
              receiptById[rec.receiptId] = rec;
            }
          }
        });
      }

      final receipts = receiptById.values.toList()
        ..sort((a, b) => b.handedOverAt.compareTo(a.handedOverAt));
      final categoryByListingId = _listingCategories(ref, watch: false);

      final summary = ImpactCalculator.computeSummary(
        receipts: receipts,
        categoryByListingId: categoryByListingId,
        periodStart: periodStart,
        periodEnd: periodEnd,
      );

      final categoryPortions = <FoodCategory, int>{};
      final categoryKg = <FoodCategory, double>{};
      for (final rec in receipts) {
        final category =
            categoryByListingId[rec.listingId] ?? FoodCategory.readyToEat;
        categoryPortions[category] =
            (categoryPortions[category] ?? 0) + rec.quantity;
        final addedKg =
            rec.quantity * ImpactCalculator.weightPerPortionKg(category);
        categoryKg[category] = (categoryKg[category] ?? 0) + addedKg;
      }
      final categoryBreakdowns = [
        for (final entry in categoryPortions.entries)
          CsrCategoryBreakdown(
            category: entry.key,
            portions: entry.value,
            foodSavedKg: ((categoryKg[entry.key] ?? 0) * 100).round() / 100,
          ),
      ]..sort((a, b) => b.portions.compareTo(a.portions));

      final localDeliveredDistributions = ref
          .read(distributionNotifierProvider)
          .tasks
          .where((t) {
            if (t.partnerId != partnerId ||
                t.status != DistributionStatus.delivered) {
              return false;
            }
            final refTime = (t.deliveredAt ?? t.createdAt).toUtc();
            return !refTime.isBefore(startUtc) && !refTime.isAfter(endUtc);
          })
          .length;
      final completedDistributions =
          serverCompletedDistributions > localDeliveredDistributions
          ? serverCompletedDistributions
          : localDeliveredDistributions;

      final reportData = CsrReportData(
        reportId: 'CSR-${_uuid.v4().substring(0, 8).toUpperCase()}',
        organizationName: organizationName.trim(),
        partnerId: partnerId,
        periodStart: periodStart,
        periodEnd: periodEnd,
        generatedAt: ref.read(clockProvider)().toUtc(),
        summary: summary,
        receipts: List<HandoverReceipt>.unmodifiable(receipts),
        completedDistributions: completedDistributions,
        serverDonatedItems: serverDonatedItems,
        categoryBreakdowns: List<CsrCategoryBreakdown>.unmodifiable(
          categoryBreakdowns,
        ),
        isServerSynced: isServerSynced,
      );

      final bytes = await ref
          .read(csrReportGeneratorProvider)
          .generatePdf(reportData);
      if (!ref.mounted) return bytes;
      String? savedPath;
      try {
        savedPath = await ref.read(pdfFileSaverProvider)(
          fileName: '${reportData.reportId}.pdf',
          bytes: bytes,
        );
      } on Object {
        // Pure Dart/widget tests without platform path_provider binding
        // still succeed with in-memory PDF bytes.
      }
      if (!ref.mounted) return bytes;
      state = state.copyWith(
        isGenerating: false,
        lastReportData: reportData,
        lastPdfBytes: bytes,
        lastSavedPath: savedPath,
        clearSavedPath: savedPath == null,
      );
      if (savedPath != null) {
        await ref.read(pdfFileOpenerProvider)(savedPath);
      }
      return bytes;
    } on Object {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isGenerating: false,
        failure: const ImpactExportFailure(),
      );
      return null;
    }
  }

  Future<bool> openLastCsrPdf() async {
    final path = state.lastSavedPath;
    if (path == null || path.isEmpty) return false;
    return await ref.read(pdfFileOpenerProvider)(path);
  }

  Future<bool> shareLastCsrPdf() async {
    final path = state.lastSavedPath;
    if (path == null || path.isEmpty) return false;
    try {
      await PdfFileStorageService.sharePdfFile(
        filePath: path,
        subject:
            'Laporan CSR Surplus Share (${state.lastReportData?.reportId})',
      );
      return true;
    } on Object {
      return false;
    }
  }
}

/// Live monthly leaderboard of active volunteers ranked by delivered portions
/// in the current Jakarta WIB (UTC+7) calendar month.
final volunteerLeaderboardProvider = Provider<List<VolunteerLeaderboardEntry>>((
  ref,
) {
  final tasks = ref.watch(distributionNotifierProvider.select((s) => s.tasks));
  final wib = AppFormatters.toWib(ref.watch(clockProvider)());
  final monthStart = DateTime.utc(
    wib.year,
    wib.month,
  ).subtract(AppFormatters.wibOffset);
  final monthEnd = DateTime.utc(
    wib.year,
    wib.month + 1,
  ).subtract(AppFormatters.wibOffset);
  return VolunteerImpactCalculator.buildLeaderboard(
    tasks,
    periodStart: monthStart,
    periodEnd: monthEnd,
  );
});

@immutable
class VolunteerCertificateState {
  const new({
    this.lastPdfBytes,
    this.lastSavedPath,
    this.isGenerating = false,
    this.errorMessage,
  });

  final Uint8List? lastPdfBytes;
  final String? lastSavedPath;
  final bool isGenerating;
  final String? errorMessage;

  VolunteerCertificateState copyWith({
    Uint8List? lastPdfBytes,
    String? lastSavedPath,
    bool? isGenerating,
    String? errorMessage,
    bool clearError = false,
    bool clearSavedPath = false,
  }) {
    return VolunteerCertificateState(
      lastPdfBytes: lastPdfBytes ?? this.lastPdfBytes,
      lastSavedPath: clearSavedPath
          ? null
          : (lastSavedPath ?? this.lastSavedPath),
      isGenerating: isGenerating ?? this.isGenerating,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VolunteerCertificateState &&
        identical(other.lastPdfBytes, lastPdfBytes) &&
        other.lastSavedPath == lastSavedPath &&
        other.isGenerating == isGenerating &&
        other.errorMessage == errorMessage;
  }

  @override
  int get hashCode => Object.hash(
    lastPdfBytes?.length,
    lastSavedPath,
    isGenerating,
    errorMessage,
  );
}

final volunteerCertificateGeneratorProvider =
    Provider<PdfVolunteerCertificateGenerator>((ref) {
      return const PdfVolunteerCertificateGenerator();
    });

final volunteerCertificateNotifierProvider =
    NotifierProvider<VolunteerCertificateNotifier, VolunteerCertificateState>(
      VolunteerCertificateNotifier.new,
    );

class VolunteerCertificateNotifier extends Notifier<VolunteerCertificateState> {
  @override
  VolunteerCertificateState build() {
    ref.watch(currentUserIdProvider);
    return const VolunteerCertificateState();
  }

  Future<Uint8List?> exportMyCertificate({
    required String volunteerName,
  }) async {
    if (state.isGenerating) return null;
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return null;

    state = state.copyWith(isGenerating: true, clearError: true);
    try {
      final leaderboard = ref.read(volunteerLeaderboardProvider);
      final entry =
          leaderboard.where((e) => e.volunteerId == userId).firstOrNull ??
          VolunteerLeaderboardEntry(
            volunteerId: userId,
            volunteerName: volunteerName,
            deliveredTasks: 0,
            totalPortions: 0,
            foodSavedKg: 0,
            co2AvoidedKg: 0,
          );
      final now = ref.read(clockProvider)().toUtc();
      final wib = AppFormatters.toWib(now);
      final monthTag = '${wib.year}-${wib.month.toString().padLeft(2, '0')}';
      final uidSuffix = userId.length > 8 ? userId.substring(0, 8) : userId;
      final bytes = await ref
          .read(volunteerCertificateGeneratorProvider)
          .generatePdf(entry: entry, periodLabel: monthTag, issuedAt: now);
      if (!ref.mounted) return bytes;
      String? savedPath;
      try {
        savedPath = await ref.read(pdfFileSaverProvider)(
          fileName: 'SERTIFIKAT-RELAWAN-$monthTag-$uidSuffix.pdf',
          bytes: bytes,
        );
      } on Object {
        // Pure unit/widget tests without platform path_provider binding.
      }
      if (!ref.mounted) return bytes;
      state = state.copyWith(
        isGenerating: false,
        lastPdfBytes: bytes,
        lastSavedPath: savedPath,
        clearSavedPath: savedPath == null,
      );
      if (savedPath != null) {
        await ref.read(pdfFileOpenerProvider)(savedPath);
      }
      return bytes;
    } on Object {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isGenerating: false,
        errorMessage: 'Gagal membuat sertifikat relawan.',
      );
      return null;
    }
  }

  Future<bool> openLastCertificate() async {
    final path = state.lastSavedPath;
    if (path == null || path.isEmpty) return false;
    return await ref.read(pdfFileOpenerProvider)(path);
  }

  Future<bool> shareLastCertificate() async {
    final path = state.lastSavedPath;
    if (path == null || path.isEmpty) return false;
    try {
      await PdfFileStorageService.sharePdfFile(
        filePath: path,
        subject: 'Sertifikat Apresiasi Relawan Surplus Share',
      );
      return true;
    } on Object {
      return false;
    }
  }
}
