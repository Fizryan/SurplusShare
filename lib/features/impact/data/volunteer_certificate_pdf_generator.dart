import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/core/utils/pdf_file_storage_service.dart';
import 'package:surplus_share/features/impact/domain/models/volunteer_impact.dart';

/// Generates an official monthly appreciation certificate PDF for a volunteer.
class PdfVolunteerCertificateGenerator {
  const new();

  Future<Uint8List> generatePdf({
    required VolunteerLeaderboardEntry entry,
    required String periodLabel,
    required DateTime issuedAt,
  }) async {
    final logoBytes = await PdfFileStorageService.loadBrandLogoBytes();
    return await Isolate.run(
      () => _buildVolunteerCertBytes(
        entry: entry,
        periodLabel: periodLabel,
        issuedAt: issuedAt,
        logoBytes: logoBytes,
      ),
    );
  }
}

Future<Uint8List> _buildVolunteerCertBytes({
  required VolunteerLeaderboardEntry entry,
  required String periodLabel,
  required DateTime issuedAt,
  required Uint8List? logoBytes,
}) async {
  final doc = pw.Document(
    title: 'Sertifikat Apresiasi Relawan - ${entry.volunteerName}',
    author: 'Surplus Share',
  );

  final logoImage = logoBytes != null ? pw.MemoryImage(logoBytes) : null;

  final issuedStr = AppFormatters.formatWibDateTime(issuedAt);

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(36),
      build: (_) => pw.Container(
        padding: const pw.EdgeInsets.all(28),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColor.fromHex('#1B5E20'), width: 3),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(12)),
        ),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                if (logoImage != null) ...[
                  pw.Image(logoImage, width: 44, height: 44),
                  pw.SizedBox(width: 12),
                ],
                pw.Text(
                  'SURPLUS SHARE',
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#1B5E20'),
                  ),
                ),
              ],
            ),
            pw.Column(
              children: [
                pw.Text(
                  'SERTIFIKAT APRESIASI RELAWAN',
                  style: const pw.TextStyle(
                    fontSize: 26,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.grey900,
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  'Diberikan dengan penuh rasa terima kasih kepada:',
                  style: const pw.TextStyle(
                    fontSize: 13,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.SizedBox(height: 12),
                pw.Text(
                  entry.volunteerName,
                  style: pw.TextStyle(
                    fontSize: 28,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#1B5E20'),
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Text(
                  'Atas kontribusi distribusi pangan surplus periode '
                  '$periodLabel',
                  style: const pw.TextStyle(
                    fontSize: 13,
                    color: PdfColors.grey800,
                  ),
                ),
              ],
            ),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
              children: [
                _statBox('Pengantaran Selesai', '${entry.deliveredTasks}x'),
                _statBox('Porsi Tersalurkan', '${entry.totalPortions} porsi'),
                _statBox('Pangan Diselamatkan', '${entry.foodSavedKg} kg'),
                _statBox('CO2e Dicegah', '${entry.co2AvoidedKg} kg'),
              ],
            ),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Diterbitkan: $issuedStr',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey600,
                  ),
                ),
                pw.Text(
                  'Surplus Share - Gerakan Penyelamatan Pangan',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey600,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  return await doc.save();
}

pw.Widget _statBox(String label, String value) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: pw.BoxDecoration(
      color: PdfColor.fromHex('#F1F8E9'),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
    ),
    child: pw.Column(
      children: [
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 16,
            fontWeight: pw.FontWeight.bold,
            color: PdfColor.fromHex('#1B5E20'),
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
      ],
    ),
  );
}
