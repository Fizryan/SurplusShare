import 'dart:io';

import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:surplus_share/core/shared/widgets/app_brand_logo.dart';

/// Saves generated PDF reports/certificates to app documents storage,
/// exposes the exact saved file path for sharing/inspection, and loads
/// the shared brand logo bytes for PDF headers.
abstract final class PdfFileStorageService {
  static const String reportsFolderName = 'surplus_share_reports';
  static final RegExp _illegalFileChars = RegExp(r'[<>:"/\\|?*\x00-\x1F]');

  static Future<Uint8List?> loadBrandLogoBytes() async {
    try {
      final raw = await rootBundle.load(AppBrandLogo.assetPath);
      return raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes);
    } on Object {
      return null;
    }
  }

  static String sanitizeFileName(String fileName) {
    final base = p.basename(fileName).replaceAll(_illegalFileChars, '_').trim();
    final effective = base.isEmpty ? 'surplus_share_report' : base;
    return effective.toLowerCase().endsWith('.pdf')
        ? effective
        : '$effective.pdf';
  }

  static Future<String> savePdf({
    required String fileName,
    required Uint8List bytes,
    Directory? baseDirectory,
  }) async {
    final safeName = sanitizeFileName(fileName);
    final root = baseDirectory ?? await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(root.path, reportsFolderName));
    if (!folder.existsSync()) {
      await folder.create(recursive: true);
    }
    final file = File(p.join(folder.path, safeName));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static Future<bool> openPdfFile(String filePath) async {
    try {
      final result = await OpenFilex.open(filePath, type: 'application/pdf');
      return result.type == ResultType.done;
    } on Object {
      return false;
    }
  }

  static Future<void> sharePdfFile({
    required String filePath,
    required String subject,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(filePath, mimeType: 'application/pdf')],
        subject: subject,
      ),
    );
  }
}
