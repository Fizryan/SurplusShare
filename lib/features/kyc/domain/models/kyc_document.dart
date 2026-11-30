import 'package:flutter/foundation.dart';

enum KycDocumentType {
  legalCertificate('businessLegality'),
  officialRecommendationLetter('businessLegality'),
  representativeIdCard('holderId'),
  operationalPhoto('businessLegality');

  new(this.apiValue);

  final String apiValue;

  static KycDocumentType fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      'holderid' ||
      'holder_id' ||
      'representativeidcard' => KycDocumentType.representativeIdCard,
      'officialrecommendationletter' =>
        KycDocumentType.officialRecommendationLetter,
      'operationalphoto' => KycDocumentType.operationalPhoto,
      _ => KycDocumentType.legalCertificate,
    };
  }
}

@immutable
class KycDocument {
  const new({
    required this.type,
    required this.fileName,
    required this.filePath,
    required this.mimeType,
    required this.fileSizeBytes,
    this.id,
    this.r2Key,
    this.url,
  });

  factory fromJson(Map<String, dynamic> json) {
    final rawType = (json['docType'] ?? json['type']) as String?;
    final r2Key = (json['r2Key'] ?? json['r2_key']) as String?;
    final filePath =
        (json['filePath'] ?? json['file_path'] ?? r2Key) as String? ?? '';
    final fileName =
        (json['fileName'] ?? json['file_name'] ?? r2Key) as String? ?? '';
    return KycDocument(
      id: json['id'] as String?,
      r2Key: r2Key,
      url: json['url'] as String?,
      type: KycDocumentType.fromApiValue(rawType),
      fileName: fileName,
      filePath: filePath,
      mimeType: (json['mimeType'] ?? json['mime_type']) as String? ?? '',
      fileSizeBytes:
          ((json['sizeBytes'] ??
                      json['fileSizeBytes'] ??
                      json['file_size_bytes'])
                  as num?)
              ?.toInt() ??
          0,
    );
  }

  static const int maxFileSizeBytes = 5 * 1024 * 1024;
  static const Set<String> allowedMimeTypes = {
    'application/pdf',
    'image/jpeg',
    'image/png',
    'image/webp',
  };

  final String? id;
  final String? r2Key;
  final String? url;
  final KycDocumentType type;
  final String fileName;
  final String filePath;
  final String mimeType;
  final int fileSizeBytes;

  Map<String, dynamic> toJson() => {
    if (id != null) 'id': id,
    'type': type.name,
    'docType': type.apiValue,
    'file_name': fileName,
    'file_path': filePath,
    if (r2Key != null) 'r2Key': r2Key,
    if (url != null) 'url': url,
    'mime_type': mimeType,
    'file_size_bytes': fileSizeBytes,
  };

  /// Validates document metadata (non-empty name/path, MIME type, <= 5 MB).
  String? validate() {
    if (fileName.trim().isEmpty || filePath.trim().isEmpty) {
      return 'File dokumen tidak valid.';
    }
    final normalizedMime = mimeType.trim().toLowerCase();
    if (!allowedMimeTypes.contains(normalizedMime)) {
      return 'Format dokumen harus PDF, JPG, PNG, atau WebP.';
    }
    if (fileSizeBytes <= 0) {
      return 'File dokumen tidak boleh kosong.';
    }
    if (fileSizeBytes > maxFileSizeBytes) {
      return 'Ukuran dokumen maksimal 5 MB.';
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is KycDocument &&
        other.id == id &&
        other.r2Key == r2Key &&
        other.url == url &&
        other.type == type &&
        other.fileName == fileName &&
        other.filePath == filePath &&
        other.mimeType == mimeType &&
        other.fileSizeBytes == fileSizeBytes;
  }

  @override
  int get hashCode => Object.hash(
    id,
    r2Key,
    url,
    type,
    fileName,
    filePath,
    mimeType,
    fileSizeBytes,
  );
}
