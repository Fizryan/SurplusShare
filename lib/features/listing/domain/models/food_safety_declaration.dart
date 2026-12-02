import 'package:flutter/foundation.dart';
import 'package:surplus_share/features/listing/domain/models/pickup_window.dart';

enum HalalStatus {
  halalCertified('certified'),
  halalFriendly('friendly'),
  nonHalal('nonhalal');

  new(this.apiValue);

  final String apiValue;

  bool get isHalal => this != HalalStatus.nonHalal;

  static HalalStatus fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      'certified' ||
      'halalcertified' ||
      'halal_certified' => HalalStatus.halalCertified,
      'nonhalal' || 'non_halal' => HalalStatus.nonHalal,
      _ => HalalStatus.halalFriendly,
    };
  }
}

enum FoodCategory {
  readyToEat('prepared'),
  bakery('bakery'),
  rawIngredients('raw'),
  beverages('beverages');

  new(this.apiValue);

  final String apiValue;

  static FoodCategory fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      'bakery' => FoodCategory.bakery,
      'raw' ||
      'rawingredients' ||
      'raw_ingredients' => FoodCategory.rawIngredients,
      'beverages' => FoodCategory.beverages,
      _ => FoodCategory.readyToEat,
    };
  }
}

enum FoodAllergen {
  peanuts('peanut'),
  dairy('dairy'),
  seafood('seafood'),
  eggs('egg'),
  gluten('gluten'),
  soy('soy');

  new(this.apiValue);

  final String apiValue;

  static FoodAllergen? fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      'peanut' || 'peanuts' => FoodAllergen.peanuts,
      'dairy' => FoodAllergen.dairy,
      'seafood' => FoodAllergen.seafood,
      'egg' || 'eggs' => FoodAllergen.eggs,
      'gluten' => FoodAllergen.gluten,
      'soy' => FoodAllergen.soy,
      _ => null,
    };
  }
}

@immutable
class FoodSafetyDeclaration {
  const new({
    required this.halalStatus,
    required this.category,
    required this.safeUntil,
    required this.hygieneConfirmed,
    this.halalCertificateCode,
    this.allergens = const <FoodAllergen>{},
    this.storageNote,
  });

  factory fromJson(Map<String, dynamic> json) {
    final halalName = (json['halal'] ?? json['halal_status']) as String?;
    final rawCertCode =
        (json['halalCertificateCode'] ?? json['halal_certificate_code'])
            ?.toString()
            .trim();
    final categoryName = json['category'] as String?;
    final rawAllergens = json['allergens'];
    final parsedAllergens = <FoodAllergen>{};
    if (rawAllergens is List) {
      for (final name in rawAllergens.whereType<String>()) {
        final parsed = FoodAllergen.fromApiValue(name);
        if (parsed != null) parsedAllergens.add(parsed);
      }
    }

    final rawSafeUntil = (json['safeUntil'] ?? json['safe_until'])?.toString();
    final rawHygienist = json['hygienist'] ?? json['hygiene_confirmed'];
    final rawNote = (json['note'] ?? json['storage_note']) as String?;

    var resolvedCertCode = rawCertCode != null && rawCertCode.isNotEmpty
        ? rawCertCode
        : null;
    var resolvedNote = rawNote;
    if (resolvedCertCode == null && rawNote != null) {
      final trimmedLeft = rawNote.trimLeft();
      if (trimmedLeft.startsWith(_halalNotePrefix)) {
        final newlineIndex = trimmedLeft.indexOf('\n');
        final firstLine = newlineIndex == -1
            ? trimmedLeft
            : trimmedLeft.substring(0, newlineIndex);
        final extractedCode = firstLine
            .substring(_halalNotePrefix.length)
            .trim();
        if (extractedCode.isNotEmpty) {
          resolvedCertCode = extractedCode;
          final remainder = newlineIndex == -1
              ? ''
              : trimmedLeft.substring(newlineIndex + 1).trim();
          resolvedNote = remainder.isEmpty ? null : remainder;
        }
      }
    }

    return FoodSafetyDeclaration(
      halalStatus: HalalStatus.fromApiValue(halalName),
      halalCertificateCode: resolvedCertCode,
      category: FoodCategory.fromApiValue(categoryName),
      allergens: Set<FoodAllergen>.unmodifiable(parsedAllergens),
      safeUntil:
          (rawSafeUntil != null
              ? DateTime.tryParse(rawSafeUntil)?.toUtc()
              : null) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      hygieneConfirmed: rawHygienist == true || rawHygienist == 1,
      storageNote: resolvedNote,
    );
  }

  static const String _halalNotePrefix = 'Sertifikat Halal MUI: ';

  static final RegExp _halalCertRegex = RegExp(r'^[A-Za-z0-9\-/.\s]{6,40}$');

  /// Single source of truth for Halal MUI certificate code validation.
  static String? validateHalalCertificateCode(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Kode sertifikasi Halal MUI wajib diisi.';
    }
    if (!_halalCertRegex.hasMatch(trimmed)) {
      return 'Masukkan kode sertifikat valid (6–40 karakter alfanumerik).';
    }
    return null;
  }

  static const Duration maxSafeAfterPickup = Duration(hours: 72);

  final HalalStatus halalStatus;
  final String? halalCertificateCode;
  final FoodCategory category;
  final Set<FoodAllergen> allergens;
  final DateTime safeUntil;
  final bool hygieneConfirmed;
  final String? storageNote;

  bool isSafeToConsume({DateTime? now}) {
    final reference = (now ?? DateTime.now()).toUtc();
    return reference.isBefore(safeUntil.toUtc());
  }

  bool containsAnyAllergen(Set<FoodAllergen> excluded) {
    return allergens.any(excluded.contains);
  }

  /// Validates partner hygiene declaration and safe consumption window.
  String? validate({required PickupWindow pickupWindow, DateTime? now}) {
    if (!hygieneConfirmed) {
      return 'Mitra wajib mengonfirmasi keamanan dan higienitas makanan.';
    }

    final safeUtc = safeUntil.toUtc();
    final pickupEndUtc = pickupWindow.end.toUtc();
    final reference = (now ?? DateTime.now()).toUtc();

    if (!safeUtc.isAfter(reference)) {
      return 'Estimasi waktu aman konsumsi tidak boleh di masa lalu.';
    }
    if (safeUtc.isBefore(pickupEndUtc)) {
      return 'Estimasi waktu aman konsumsi tidak boleh lebih awal dari '
          'batas waktu pengambilan.';
    }
    if (safeUtc.difference(pickupEndUtc) > maxSafeAfterPickup) {
      return 'Estimasi waktu aman konsumsi maksimal '
          '${maxSafeAfterPickup.inHours} jam setelah batas pengambilan.';
    }

    return null;
  }

  /// Encodes [halalCertificateCode] (when [halalStatus] is
  /// [HalalStatus.halalCertified]) together with [storageNote] into the
  /// OpenAPI `note` field so listing mutations comply with
  /// `additionalProperties: false`.
  String? encodeApiNote() {
    final trimmedNote = storageNote?.trim();
    final trimmedCert = halalStatus == HalalStatus.halalCertified
        ? halalCertificateCode?.trim()
        : null;
    if (trimmedCert == null || trimmedCert.isEmpty) {
      return trimmedNote == null || trimmedNote.isEmpty ? null : trimmedNote;
    }
    final certLine = '$_halalNotePrefix$trimmedCert';
    if (trimmedNote == null || trimmedNote.isEmpty) return certLine;
    return '$certLine\n$trimmedNote';
  }

  Map<String, dynamic> toJson() => {
    'halal_status': halalStatus.name,
    if (halalCertificateCode != null && halalCertificateCode!.trim().isNotEmpty)
      'halal_certificate_code': halalCertificateCode!.trim(),
    'category': category.name,
    'allergens': [for (final a in allergens) a.name],
    'safe_until': safeUntil.toUtc().toIso8601String(),
    'hygiene_confirmed': hygieneConfirmed,
    'storage_note': storageNote,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FoodSafetyDeclaration &&
        other.halalStatus == halalStatus &&
        other.halalCertificateCode == halalCertificateCode &&
        other.category == category &&
        setEquals(other.allergens, allergens) &&
        other.safeUntil.toUtc() == safeUntil.toUtc() &&
        other.hygieneConfirmed == hygieneConfirmed &&
        other.storageNote == storageNote;
  }

  @override
  int get hashCode => Object.hash(
    halalStatus,
    halalCertificateCode,
    category,
    Object.hashAllUnordered(allergens),
    safeUntil.toUtc(),
    hygieneConfirmed,
    storageNote,
  );
}
