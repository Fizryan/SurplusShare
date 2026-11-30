import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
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

final class RemoteFeedbackRepository implements FeedbackRepository {
  const new(this._dio);

  final Dio _dio;

  @override
  Future<Either<String, List<FoodSafetyFeedback>>> fetchAll() async {
    try {
      final response = await _dio.get<dynamic>(ApiEndpoints.feedback);
      final rawList = ApiResponseParser.unwrapList(response.data);
      final items = rawList
          .whereType<Map<String, dynamic>>()
          .map(FoodSafetyFeedback.fromJson)
          .toList(growable: false);
      return Right(items);
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat penilaian keamanan pangan.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, FoodSafetyFeedback>> submit(
    FoodSafetyFeedback feedback,
  ) async {
    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.feedback,
        data: feedback.toJson(),
      );
      final map = ApiResponseParser.unwrapMap(response.data);
      return Right(map.isEmpty ? feedback : FoodSafetyFeedback.fromJson(map));
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(e, 'Gagal mengirim penilaian.'),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }
}
