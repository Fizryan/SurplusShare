import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/shared/widgets/pdf_export_actions_row.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/impact/presentation/provider/impact_provider.dart';

enum _CsrPeriodPreset { last7Days, last30Days, thisMonth, custom }

/// Cohesive CSR & ESG PDF report card for Partner and Admin accounts.
/// Manages its own period selection, live summary preview, and PDF export
/// actions so period changes only rebuild this section.
class CsrReportSectionCard extends ConsumerStatefulWidget {
  const new({required this.organizationName, super.key});

  final String organizationName;

  @override
  ConsumerState<CsrReportSectionCard> createState() =>
      _CsrReportSectionCardState();
}

class _CsrReportSectionCardState extends ConsumerState<CsrReportSectionCard> {
  _CsrPeriodPreset _csrPeriod = _CsrPeriodPreset.last30Days;
  DateTimeRange? _customCsrRange;

  Future<void> _pickCustomCsrDateRange(
    BuildContext context,
    DateTime nowUtc,
  ) async {
    final nowWib = AppFormatters.toWib(nowUtc);
    final today = DateTime(nowWib.year, nowWib.month, nowWib.day);
    final initialRange =
        _customCsrRange ??
        DateTimeRange(
          start: today.subtract(const Duration(days: 29)),
          end: today,
        );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: today,
      initialDateRange: initialRange,
      helpText: 'Pilih Periode Laporan CSR',
      saveText: 'Terapkan',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _customCsrRange = picked;
      _csrPeriod = _CsrPeriodPreset.custom;
    });
  }

  ({DateTime start, DateTime end}) _resolveCsrPeriod(DateTime nowUtc) {
    if (_csrPeriod == _CsrPeriodPreset.custom && _customCsrRange != null) {
      final range = _customCsrRange!;
      final startUtc = DateTime.utc(
        range.start.year,
        range.start.month,
        range.start.day,
      ).subtract(AppFormatters.wibOffset);
      final endUtc = DateTime.utc(
        range.end.year,
        range.end.month,
        range.end.day,
        23,
        59,
        59,
      ).subtract(AppFormatters.wibOffset);
      return (start: startUtc, end: endUtc);
    }
    return (start: _resolveCsrStart(nowUtc, _csrPeriod), end: nowUtc);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final csrState = ref.watch(csrReportNotifierProvider);
    final rawNowUtc = ref.read(clockProvider)().toUtc();
    final stableNowUtc = DateTime.utc(
      rawNowUtc.year,
      rawNowUtc.month,
      rawNowUtc.day,
      rawNowUtc.hour,
      rawNowUtc.minute,
    );
    final csrPeriodRange = _resolveCsrPeriod(stableNowUtc);
    final csrPeriodLabel =
        '${AppFormatters.formatWibDate(csrPeriodRange.start)} s/d '
        '${AppFormatters.formatWibDate(csrPeriodRange.end)}';
    final csrPreviewSummary = ref.watch(
      partnerImpactSummaryProvider((
        start: csrPeriodRange.start,
        end: csrPeriodRange.end,
      )),
    );

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Laporan CSR & ESG Otomatis (PDF)',
            style: textTheme.titleSmall?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Unduh ringkasan resmi penyelamatan pangan dan '
            'estimasi pengurangan karbon untuk pelaporan ESG.',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final preset in _CsrPeriodPreset.values)
                ChoiceChip(
                  key: Key('impact_csr_period_${preset.name}'),
                  label: Text(_csrPeriodLabel(preset)),
                  selected: _csrPeriod == preset,
                  onSelected: csrState.isGenerating
                      ? null
                      : (_) {
                          if (preset == _CsrPeriodPreset.custom) {
                            unawaited(
                              _pickCustomCsrDateRange(context, rawNowUtc),
                            );
                          } else {
                            setState(() => _csrPeriod = preset);
                          }
                        },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Periode aktif: $csrPeriodLabel',
            key: const Key('impact_csr_active_period_label'),
            style: textTheme.labelSmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Container(
            key: const Key('impact_csr_preview_box'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: AppRadius.circular(AppRadius.md),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                Text(
                  'Pangan: ${csrPreviewSummary.totalFoodSavedKg} kg',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'CO2e: ${csrPreviewSummary.co2AvoidedKg} kg',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Porsi: ${csrPreviewSummary.totalPortions}',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Serah Terima: ${csrPreviewSummary.completedHandovers}',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (csrState.lastReportData != null &&
              csrState.lastPdfBytes != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppStatusChip(
              label: _formatReportBadge(
                csrState.lastReportData!.reportId,
                csrState.lastPdfBytes!.length,
              ),
              icon: Icons.picture_as_pdf_outlined,
              tone: AppChipTone.primary,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.icon(
                key: const Key('impact_export_csr_button'),
                onPressed: csrState.isGenerating
                    ? null
                    : () async {
                        final now = ref.read(clockProvider)().toUtc();
                        final range = _resolveCsrPeriod(now);
                        final bytes = await ref
                            .read(csrReportNotifierProvider.notifier)
                            .exportPartnerCsrPdf(
                              organizationName: widget.organizationName,
                              periodStart: range.start,
                              periodEnd: range.end,
                            );
                        if (!mounted) return;
                        final snack = ref.read(snackbarServiceProvider);
                        if (bytes != null) {
                          final kb = (bytes.length / 1024).toStringAsFixed(1);
                          snack.showSuccess(
                            'Laporan CSR PDF ($kb KB) siap dibuka.',
                          );
                        } else {
                          snack.showError(
                            ref
                                    .read(csrReportNotifierProvider)
                                    .failure
                                    ?.message ??
                                'Gagal membuat PDF.',
                          );
                        }
                      },
                icon: csrState.isGenerating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Buat & Buka CSR (PDF)'),
              ),
              if (csrState.lastSavedPath != null)
                PdfExportActionsRow(
                  openButtonKey: const Key('impact_open_csr_button'),
                  shareButtonKey: const Key('impact_share_csr_button'),
                  onOpen: () async {
                    final opened = await ref
                        .read(csrReportNotifierProvider.notifier)
                        .openLastCsrPdf();
                    if (!mounted) return;
                    if (!opened) {
                      ref
                          .read(snackbarServiceProvider)
                          .showError(
                            'Tidak ada aplikasi pembuka PDF di perangkat ini.',
                          );
                    }
                  },
                  onShare: () async {
                    final shared = await ref
                        .read(csrReportNotifierProvider.notifier)
                        .shareLastCsrPdf();
                    if (!mounted) return;
                    if (!shared) {
                      ref
                          .read(snackbarServiceProvider)
                          .showError('Gagal membagikan file PDF.');
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

String _formatReportBadge(String reportId, int byteLength) {
  final sizeKb = (byteLength / 1024).toStringAsFixed(1);
  return '$reportId • $sizeKb KB';
}

String _csrPeriodLabel(_CsrPeriodPreset preset) => switch (preset) {
  _CsrPeriodPreset.last7Days => '7 Hari',
  _CsrPeriodPreset.last30Days => '30 Hari',
  _CsrPeriodPreset.thisMonth => 'Bulan Ini',
  _CsrPeriodPreset.custom => 'Pilih Tanggal',
};

DateTime _resolveCsrStart(DateTime nowUtc, _CsrPeriodPreset preset) {
  return switch (preset) {
    _CsrPeriodPreset.last7Days => nowUtc.subtract(const Duration(days: 7)),
    _CsrPeriodPreset.last30Days ||
    _CsrPeriodPreset.custom => nowUtc.subtract(const Duration(days: 30)),
    _CsrPeriodPreset.thisMonth => () {
      final wib = AppFormatters.toWib(nowUtc);
      return DateTime.utc(
        wib.year,
        wib.month,
      ).subtract(AppFormatters.wibOffset);
    }(),
  };
}
