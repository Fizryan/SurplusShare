import 'package:flutter/foundation.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';

@immutable
class PartnerRatingSummary {
  const new({required this.reviewCount, this.ratingAvg});

  factory fromJson(Map<String, dynamic> json) {
    return PartnerRatingSummary(
      ratingAvg: ((json['ratingAvg'] ?? json['rating_avg']) as num?)
          ?.toDouble(),
      reviewCount:
          ((json['reviewCount'] ?? json['review_count']) as num?)?.toInt() ?? 0,
    );
  }

  final double? ratingAvg;
  final int reviewCount;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PartnerRatingSummary &&
        other.ratingAvg == ratingAvg &&
        other.reviewCount == reviewCount;
  }

  @override
  int get hashCode => Object.hash(ratingAvg, reviewCount);
}

abstract interface class FeedbackRepository {
  Future<Either<String, List<FoodSafetyFeedback>>> fetchAll();

  Future<Either<String, List<FoodSafetyFeedback>>> fetchPartnerReviews();

  Future<Either<String, List<FoodSafetyFeedback>>> fetchListingReviews(
    String listingId,
  );

  Future<Either<String, PartnerRatingSummary>> fetchPartnerRating(
    String partnerId,
  );

  Future<Either<String, FoodSafetyFeedback>> submit(
    FoodSafetyFeedback feedback,
  );
}

final class InMemoryFeedbackRepository implements FeedbackRepository {
  final List<FoodSafetyFeedback> _items = [];

  @override
  Future<Either<String, List<FoodSafetyFeedback>>> fetchAll() async {
    return Right(List<FoodSafetyFeedback>.unmodifiable(_items));
  }

  @override
  Future<Either<String, List<FoodSafetyFeedback>>> fetchPartnerReviews() async {
    return Right(List<FoodSafetyFeedback>.unmodifiable(_items));
  }

  @override
  Future<Either<String, List<FoodSafetyFeedback>>> fetchListingReviews(
    String listingId,
  ) async {
    return const Right(<FoodSafetyFeedback>[]);
  }

  @override
  Future<Either<String, PartnerRatingSummary>> fetchPartnerRating(
    String partnerId,
  ) async {
    final matching = _items.where((f) => f.partnerId == partnerId).toList();
    if (matching.isEmpty) {
      return const Right(PartnerRatingSummary(reviewCount: 0));
    }
    final sum = matching.fold<int>(0, (acc, item) => acc + item.rating);
    return Right(
      PartnerRatingSummary(
        ratingAvg: sum / matching.length,
        reviewCount: matching.length,
      ),
    );
  }

  @override
  Future<Either<String, FoodSafetyFeedback>> submit(
    FoodSafetyFeedback feedback,
  ) async {
    final alreadyExists = _items.any(
      (f) => f.targetId == feedback.targetId && f.authorId == feedback.authorId,
    );
    if (alreadyExists) {
      return const Left('Penilaian untuk pesanan ini sudah pernah dikirim.');
    }
    _items.insert(0, feedback);
    return Right(feedback);
  }
}
