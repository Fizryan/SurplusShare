import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';

abstract interface class FeedbackRepository {
  Future<Either<String, List<FoodSafetyFeedback>>> fetchAll();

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
