import 'package:flutter/foundation.dart';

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
    this.comment,
  });

  factory fromJson(Map<String, dynamic> json) {
    return FoodSafetyFeedback(
      id: (json['id'] as String?) ?? '',
      targetId: (json['target_id'] as String?) ?? '',
      orderCode: (json['order_code'] as String?) ?? '',
      partnerId: (json['partner_id'] as String?) ?? '',
      partnerName: (json['partner_name'] as String?) ?? '',
      authorId: (json['author_id'] as String?) ?? '',
      rating: ((json['rating'] as num?)?.toInt() ?? 5).clamp(1, 5),
      isFoodSafe: (json['is_food_safe'] as bool?) ?? true,
      comment: json['comment'] as String?,
      createdAt:
          DateTime.tryParse((json['created_at'] as String?) ?? '') ??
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

  Map<String, dynamic> toJson() => {
    'id': id,
    'target_id': targetId,
    'order_code': orderCode,
    'partner_id': partnerId,
    'partner_name': partnerName,
    'author_id': authorId,
    'rating': rating,
    'is_food_safe': isFoodSafe,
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
    comment,
    createdAt,
  );
}
