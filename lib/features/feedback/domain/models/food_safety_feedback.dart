import 'package:flutter/foundation.dart';

/// Identifies whether a review targets a reservation or a volunteer
/// distribution.
enum ReviewSource {
  reservation('reservation'),
  distribution('distribution');

  new(this.apiValue);

  final String apiValue;

  static ReviewSource fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return normalized == 'distribution'
        ? ReviewSource.distribution
        : ReviewSource.reservation;
  }
}

/// Post-handover rating (1–5) and food-safety report submitted by a customer
/// or verified recipient after a reservation or distribution is completed.
@immutable
class FoodSafetyFeedback {
  const new({
    required this.id,
    required this.targetId,
    required this.orderCode,
    required this.partnerId,
    required this.partnerName,
    required this.authorId,
    required this.rating,
    required this.isFoodSafe,
    required this.createdAt,
    this.source = ReviewSource.reservation,
    this.comment,
  });

  factory fromJson(Map<String, dynamic> json) {
    final rawRating = json['rating'];
    final parsedRating = rawRating is num
        ? rawRating.toInt()
        : (int.tryParse(rawRating?.toString() ?? '') ?? 5);
    final rawSafe = json['is_food_safe'];
    final source = ReviewSource.fromApiValue(json['source'] as String?);
    final targetId =
        (json['target_id'] ??
                (source == ReviewSource.distribution
                    ? json['distributionId']
                    : json['reservationId']) ??
                json['reservationId'] ??
                json['distributionId'])
            ?.toString() ??
        '';
    return FoodSafetyFeedback(
      id: json['id']?.toString() ?? '',
      targetId: targetId,
      orderCode: (json['orderCode'] ?? json['order_code'])?.toString() ?? '',
      partnerId: (json['partnerId'] ?? json['partner_id'])?.toString() ?? '',
      partnerName:
          (json['partnerName'] ?? json['partner_name'] ?? json['listingTitle'])
              ?.toString() ??
          '',
      authorId: (json['authorId'] ?? json['author_id'])?.toString() ?? '',
      rating: parsedRating.clamp(1, 5),
      isFoodSafe: rawSafe is! bool || rawSafe,
      source: source,
      comment: json['comment']?.toString(),
      createdAt:
          DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'])?.toString() ?? '',
          )?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  final String id;
  final String targetId;
  final String orderCode;
  final String partnerId;
  final String partnerName;
  final String authorId;
  final int rating;
  final bool isFoodSafe;
  final ReviewSource source;
  final String? comment;
  final DateTime createdAt;

  String? validate() {
    if (rating < 1 || rating > 5) {
      return 'Rating harus antara 1 sampai 5 bintang.';
    }
    if (!isFoodSafe && (comment == null || comment!.trim().length < 8)) {
      return 'Mohon jelaskan kondisi makanan minimal 8 karakter untuk laporan '
          'keamanan pangan.';
    }
    return null;
  }

  /// Strict payload for `POST /reservations/{id}/review` and
  /// `POST /distributions/{id}/review` (`additionalProperties: false`).
  Map<String, dynamic> toCreateReviewJson() {
    final trimmed = comment?.trim();
    return <String, dynamic>{
      'rating': rating,
      if (trimmed != null && trimmed.isNotEmpty) 'comment': trimmed,
    };
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'target_id': targetId,
    'order_code': orderCode,
    'partner_id': partnerId,
    'partner_name': partnerName,
    'author_id': authorId,
    'rating': rating,
    'is_food_safe': isFoodSafe,
    'source': source.apiValue,
    if (comment != null && comment!.trim().isNotEmpty)
      'comment': comment!.trim(),
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FoodSafetyFeedback &&
        other.id == id &&
        other.targetId == targetId &&
        other.orderCode == orderCode &&
        other.partnerId == partnerId &&
        other.partnerName == partnerName &&
        other.authorId == authorId &&
        other.rating == rating &&
        other.isFoodSafe == isFoodSafe &&
        other.source == source &&
        other.comment == comment &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    targetId,
    orderCode,
    partnerId,
    partnerName,
    authorId,
    rating,
    isFoodSafe,
    source,
    comment,
    createdAt,
  );
}
