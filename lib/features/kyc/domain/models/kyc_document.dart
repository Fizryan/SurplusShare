import 'package:flutter/foundation.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/network/r2_presigned_uploader.dart';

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
    final r2Key = ApiResponseParser.nonEmptyString(
      json['r2Key'] ?? json['r2_key'],
    );
    final resolvedUrl = ApiResponseParser.nonEmptyString(
      json['imageUrl'] ?? json['image_url'] ?? json['url'],
    );
    final filePath =
        ApiResponseParser.nonEmptyString(
          json['filePath'] ?? json['file_path'],
        ) ??
        r2Key ??
        '';
    final fileName =
        ApiResponseParser.nonEmptyString(
          json['fileName'] ?? json['file_name'],
        ) ??
        r2Key ??
        '';
    return KycDocument(
      id: json['id'] as String?,
      r2Key: r2Key,
      url: resolvedUrl,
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

  static final RegExp _windowsDrivePathRegex = RegExp(r'^[A-Za-z]:[\\/]');
  static const int maxFileSizeBytes = R2PresignedUploader.defaultMaxBytes;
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

  bool get isPdf {
    final normalizedMime = mimeType.trim().toLowerCase();
    if (normalizedMime == 'application/pdf') return true;
    final candidate = (url ?? fileName).trim().toLowerCase();
    return candidate.endsWith('.pdf');
  }

  /// Resolves a renderable image URL or local image path for preview, or `null`
  /// for non-image documents (e.g. PDF) or bare R2 object keys without URL.
  String? get previewImageUrl {
    if (isPdf) return null;
    final remote = url?.trim();
    if (remote != null && remote.isNotEmpty) return remote;
    final local = filePath.trim();
    if (local.isEmpty) return null;
    final lower = local.toLowerCase();
    final looksLikeHttpOrLocalFile =
        lower.startsWith('https://') ||
        lower.startsWith('http://') ||
        local.startsWith('/') ||
        _windowsDrivePathRegex.hasMatch(local);
    return looksLikeHttpOrLocalFile ? local : null;
  }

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
