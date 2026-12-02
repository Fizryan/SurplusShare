import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/core/utils/pdf_file_storage_service.dart';
import 'package:surplus_share/features/impact/domain/models/csr_report_data.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';

abstract interface class CsrReportGenerator {
  Future<Uint8List> generatePdf(CsrReportData data);
}

/// Generates an official CSR/ESG PDF impact report using `package:pdf`.
class PdfCsrReportGenerator implements CsrReportGenerator {
  const new({this.useIsolate = true});

  final bool useIsolate;

  @override
  Future<Uint8List> generatePdf(CsrReportData data) async {
    final logoBytes = await PdfFileStorageService.loadBrandLogoBytes();
    if (!useIsolate) {
      return await _buildCsrPdfBytes(data, logoBytes);
    }
    return await Isolate.run(() => _buildCsrPdfBytes(data, logoBytes));
  }
}

Future<Uint8List> _buildCsrPdfBytes(
  CsrReportData data,
  Uint8List? logoBytes,
) async {
  final logoImage = logoBytes != null ? pw.MemoryImage(logoBytes) : null;

  final doc = pw.Document(
    title: 'Laporan CSR & ESG - ${data.organizationName}',
    author: 'Surplus Share',
  );
  final summary = data.summary;
  final effectiveDonationPortions =
      data.serverDonatedItems != null &&
          data.serverDonatedItems! > summary.donationPortions
      ? data.serverDonatedItems!
      : summary.donationPortions;
  final totalVerifiedActivities =
      summary.completedHandovers + data.completedDistributions;
  final equivalentTrees = summary.co2AvoidedKg / 21.0;
  final equivalentCarKm = summary.co2AvoidedKg / 0.21;

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 32),
      footer: (context) => pw.Container(
        padding: const pw.EdgeInsets.only(top: 8),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(color: PdfColors.grey300, width: 0.6),
          ),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Surplus Share CSR & ESG Report - ${data.reportId}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
            pw.Text(
              'Halaman ${context.pageNumber} dari ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
          ],
        ),
      ),
      build: (context) => [
        // 1. Official Branded Header
        pw.Row(
          children: [
            if (logoImage != null) ...[
              pw.Image(logoImage, width: 44, height: 44),
              pw.SizedBox(width: 12),
            ],
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'LAPORAN DAMPAK CSR & ESG',
                    style: const pw.TextStyle(
                      fontSize: 17,
                      color: PdfColors.teal900,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Surplus Share - Food Rescue & Zero Hunger Program',
                    style: const pw.TextStyle(
                      fontSize: 9.5,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 4,
              ),
              decoration: pw.BoxDecoration(
                color: PdfColors.teal50,
                border: pw.Border.all(color: PdfColors.teal700, width: 0.7),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              ),
              child: pw.Text(
                data.isServerSynced
                    ? 'TERVERIFIKASI SERVER'
                    : 'TERVERIFIKASI PIN',
                style: const pw.TextStyle(
                  fontSize: 7.5,
                  color: PdfColors.teal900,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 12),
        pw.Container(height: 2, color: PdfColors.teal800),
        pw.SizedBox(height: 14),

        // 2. Partner & Document Metadata Box
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: PdfColors.grey100,
            border: pw.Border.all(color: PdfColors.grey300, width: 0.7),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'MITRA DONATUR / ORGANISASI',
                      style: const pw.TextStyle(
                        fontSize: 7.5,
                        color: PdfColors.grey600,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      data.organizationName,
                      style: const pw.TextStyle(
                        fontSize: 13,
                        color: PdfColors.grey900,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Partner ID: ${data.partnerId}',
                      style: const pw.TextStyle(
                        fontSize: 8.5,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'Periode: ${AppFormatters.formatWibDate(data.periodStart)} '
                    's/d ${AppFormatters.formatWibDate(data.periodEnd)}',
                    style: const pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey900,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'ID Laporan: ${data.reportId}',
                    style: const pw.TextStyle(
                      fontSize: 8.5,
                      color: PdfColors.grey700,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Dicetak: '
                    '${AppFormatters.formatWibDateTime(data.generatedAt)}',
                    style: const pw.TextStyle(
                      fontSize: 8.5,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 16),

        // 3. 4 KPI Highlight Cards
        pw.Row(
          children: [
            _kpiCard(
              label: 'Pangan Diselamatkan',
              value: '${summary.totalFoodSavedKg.toStringAsFixed(2)} kg',
              accent: PdfColors.teal800,
            ),
            pw.SizedBox(width: 8),
            _kpiCard(
              label: 'Emisi CO2e Ditekan',
              value: '${summary.co2AvoidedKg.toStringAsFixed(2)} kg',
              accent: PdfColors.green800,
            ),
            pw.SizedBox(width: 8),
            _kpiCard(
              label: 'Total Porsi',
              value: '${summary.totalPortions} porsi',
              accent: PdfColors.blueGrey800,
            ),
            pw.SizedBox(width: 8),
            _kpiCard(
              label: 'Aktivitas Terverifikasi',
              value: '$totalVerifiedActivities transaksi',
              accent: PdfColors.teal900,
            ),
          ],
        ),
        pw.SizedBox(height: 18),

        // 4. Detailed Environmental & Social Impact Table
        pw.Text(
          'Ringkasan Dampak Lingkungan & Sosial',
          style: const pw.TextStyle(
            fontSize: 11.5,
            color: PdfColors.teal900,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 8),
        pw.TableHelper.fromTextArray(
          headerStyle: const pw.TextStyle(
            fontSize: 9.5,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.teal900,
          ),
          cellStyle: const pw.TextStyle(fontSize: 9.5),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.teal50),
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
          cellPadding: const pw.EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 6,
          ),
          columnWidths: const {
            0: pw.FlexColumnWidth(2.6),
            1: pw.FlexColumnWidth(1.4),
          },
          headers: const ['Metrik Dampak', 'Nilai Terverifikasi'],
          data: [
            [
              'Total Makanan Diselamatkan',
              '${summary.totalFoodSavedKg.toStringAsFixed(2)} kg',
            ],
            [
              'Estimasi Pengurangan Emisi Karbon',
              '${summary.co2AvoidedKg.toStringAsFixed(2)} kg CO2e',
            ],
            [
              '  - Kesetaraan Serapan Pohon Dewasa',
              '${equivalentTrees.toStringAsFixed(2)} pohon / tahun',
            ],
            [
              '  - Kesetaraan Emisi Perjalanan Mobil',
              '${equivalentCarKm.toStringAsFixed(1)} km dihindari',
            ],
            ['Total Porsi Tersalurkan', '${summary.totalPortions} porsi'],
            [
              '  - Mode Flash Sale / Diskon',
              '${summary.discountPortions} porsi',
            ],
            ['  - Mode Donasi Gratis', '$effectiveDonationPortions porsi'],
            [
              'Total Serah Terima Terverifikasi PIN',
              '${summary.completedHandovers} transaksi',
            ],
            [
              'Distribusi Relawan Selesai ke Panti',
              '${data.completedDistributions} pengantaran',
            ],
            [
              'Estimasi Nilai Ekonomi Terselamatkan',
              AppFormatters.formatRupiah(summary.totalDiscountValueIdr),
            ],
          ],
        ),

        // 5. Food Category Breakdown Table (when available)
        if (data.categoryBreakdowns.isNotEmpty) ...[
          pw.SizedBox(height: 18),
          pw.Text(
            'Rincian Penyelamatan Per Kategori Pangan',
            style: const pw.TextStyle(
              fontSize: 11.5,
              color: PdfColors.teal900,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: const pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.teal900,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal50),
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 5,
            ),
            headers: const [
              'Kategori Pangan',
              'Jumlah Porsi',
              'Estimasi Berat',
            ],
            data: [
              for (final item in data.categoryBreakdowns)
                [
                  AppFormatters.foodCategoryLabel(item.category),
                  '${item.portions} porsi',
                  '${item.foodSavedKg.toStringAsFixed(2)} kg',
                ],
            ],
          ),
        ],

        // 6. Verified Handover Receipt Log
        pw.SizedBox(height: 18),
        pw.Text(
          'Log Bukti Serah Terima Terverifikasi',
          style: const pw.TextStyle(
            fontSize: 11.5,
            color: PdfColors.teal900,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 8),
        if (data.receipts.isEmpty)
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Text(
              'Belum ada transaksi serah terima terverifikasi PIN pada '
              'periode ini.',
              style: const pw.TextStyle(
                fontSize: 9.5,
                color: PdfColors.grey700,
              ),
            ),
          )
        else
          pw.TableHelper.fromTextArray(
            headerStyle: const pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.teal900,
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal50),
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 5,
            ),
            headers: const [
              'Tanggal (WIB)',
              'Nama Paket',
              'Channel',
              'Porsi',
              'Nilai',
              'ID Bukti',
            ],
            data: [
              for (final r in data.receipts)
                [
                  AppFormatters.formatWibDateTime(r.handedOverAt),
                  r.listingTitle,
                  if (r.channel == ListingChannel.donation)
                    'Donasi'
                  else
                    'Diskon',
                  '${r.quantity}',
                  if (r.channel == ListingChannel.donation)
                    'Gratis'
                  else
                    AppFormatters.formatRupiah(r.totalAmount),
                  r.receiptId,
                ],
            ],
          ),

        // 7. Methodology & Digital Attestation
        pw.SizedBox(height: 18),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: PdfColors.grey50,
            border: pw.Border.all(color: PdfColors.grey400, width: 0.7),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Metodologi & Pernyataan Verifikasi',
                style: const pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.grey900,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                data.methodologyNote,
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey800,
                  lineSpacing: 1.5,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Dokumen ini diterbitkan secara otomatis oleh platform '
                'Surplus Share dan sah digunakan sebagai lampiran laporan '
                'CSR/ESG tanpa memerlukan tanda tangan basah.',
                style: const pw.TextStyle(
                  fontSize: 7.5,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  return await doc.save();
}

pw.Widget _kpiCard({
  required String label,
  required String value,
  required PdfColor accent,
}) {
  return pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(9),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        border: pw.Border.all(color: PdfColors.grey300, width: 0.7),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 11,
              color: accent,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    ),
  );
}
