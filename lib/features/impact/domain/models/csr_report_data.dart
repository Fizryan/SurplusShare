import 'package:flutter/foundation.dart';
import 'package:surplus_share/features/impact/domain/models/impact_summary.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/reservation/domain/models/handover_receipt.dart';

@immutable
class CsrCategoryBreakdown {
  const new({
    required this.category,
    required this.portions,
    required this.foodSavedKg,
  });

  final FoodCategory category;
  final int portions;
  final double foodSavedKg;
}

@immutable
class CsrReportData {
  const new({
    required this.reportId,
    required this.organizationName,
    required this.partnerId,
    required this.periodStart,
    required this.periodEnd,
    required this.generatedAt,
    required this.summary,
    required this.receipts,
    this.completedDistributions = 0,
    this.serverDonatedItems,
    this.categoryBreakdowns = const <CsrCategoryBreakdown>[],
    this.isServerSynced = false,
    this.methodologyNote =
        'Estimasi pengurangan emisi karbon menggunakan faktor standar FAO/WRAP '
        'sebesar 2.5 kg CO2e per 1 kg makanan yang diselamatkan dari TPA. '
        'Bobot porsi standar: Siap Saji 0.45 kg, Bakery 0.30 kg, Bahan Mentah '
        '0.50 kg, Minuman 0.35 kg. Seluruh transaksi telah diverifikasi '
        'melalui bukti serah terima PIN di lokasi.',
  });

  final String reportId;
  final String organizationName;
  final String partnerId;
  final DateTime periodStart;
  final DateTime periodEnd;
  final DateTime generatedAt;
  final ImpactSummary summary;
  final List<HandoverReceipt> receipts;
  final int completedDistributions;
  final int? serverDonatedItems;
  final List<CsrCategoryBreakdown> categoryBreakdowns;
  final bool isServerSynced;
  final String methodologyNote;
}
