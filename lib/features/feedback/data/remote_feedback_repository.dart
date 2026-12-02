import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/features/feedback/data/feedback_repository.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';

/// Remote implementation of [FeedbackRepository] backed by `/api/v1/reviews`,
/// `/api/v1/reviews/partner`, `/api/v1/listings/{id}/reviews`,
/// `/api/v1/partners/{id}/rating`, `/api/v1/reservations/{id}/review`, and
/// `/api/v1/distributions/{id}/review`.
final class RemoteFeedbackRepository implements FeedbackRepository {
  const new({required this._dio});

  final Dio _dio;

  @override
  Future<Either<String, List<FoodSafetyFeedback>>> fetchAll() {
    return _fetchReviewList(
      ApiEndpoints.myReviews,
      fallbackError: 'Gagal memuat riwayat ulasan.',
    );
  }

  @override
  Future<Either<String, List<FoodSafetyFeedback>>> fetchPartnerReviews() {
    return _fetchReviewList(
      ApiEndpoints.partnerReviews,
      fallbackError: 'Gagal memuat ulasan toko.',
    );
  }

  @override
  Future<Either<String, List<FoodSafetyFeedback>>> fetchListingReviews(
    String listingId,
  ) {
    return _fetchReviewList(
      ApiEndpoints.listingReviews(listingId),
      fallbackError: 'Gagal memuat ulasan paket.',
    );
  }

  @override
  Future<Either<String, PartnerRatingSummary>> fetchPartnerRating(
    String partnerId,
  ) async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.partnerRating(partnerId),
      );
      return right(
        PartnerRatingSummary.fromJson(
          ApiResponseParser.unwrapMap(response.data),
        ),
      );
    } on DioException catch (e) {
      return left(
        ApiResponseParser.extractErrorMessage(e, 'Gagal memuat rating mitra.'),
      );
    } on Object {
      return left('Gagal memproses rating mitra.');
    }
  }

  Future<Either<String, List<FoodSafetyFeedback>>> _fetchReviewList(
    String endpoint, {
    required String fallbackError,
  }) async {
    try {
      final response = await _dio.get<dynamic>(endpoint);
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<FoodSafetyFeedback>.unmodifiable([
          for (final json in rawList) FoodSafetyFeedback.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(ApiResponseParser.extractErrorMessage(e, fallbackError));
    } on Object {
      return left('Gagal memproses daftar ulasan.');
    }
  }

  @override
  Future<Either<String, FoodSafetyFeedback>> submit(
    FoodSafetyFeedback feedback,
  ) async {
    try {
      final endpoint = feedback.source == ReviewSource.distribution
          ? ApiEndpoints.distributionReview(feedback.targetId)
          : ApiEndpoints.reservationReview(feedback.targetId);
      final response = await _dio.post<dynamic>(
        endpoint,
        data: feedback.toCreateReviewJson(),
      );
      final parsed = FoodSafetyFeedback.fromJson(
        ApiResponseParser.unwrapMap(response.data),
      );
      return right(
        FoodSafetyFeedback(
          id: parsed.id.isNotEmpty ? parsed.id : feedback.id,
          targetId: parsed.targetId.isNotEmpty
              ? parsed.targetId
              : feedback.targetId,
          orderCode: parsed.orderCode.isNotEmpty
              ? parsed.orderCode
              : feedback.orderCode,
          partnerId: parsed.partnerId.isNotEmpty
              ? parsed.partnerId
              : feedback.partnerId,
          partnerName: feedback.partnerName,
          authorId: parsed.authorId.isNotEmpty
              ? parsed.authorId
              : feedback.authorId,
          rating: parsed.rating,
          isFoodSafe: feedback.isFoodSafe,
          source: feedback.source,
          comment: parsed.comment ?? feedback.comment,
          createdAt: parsed.createdAt,
        ),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 409) {
        return left('Penilaian untuk pesanan ini sudah pernah dikirim.');
      }
      return left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal mengirim penilaian ke server.',
        ),
      );
    } on Object {
      return left('Gagal memproses respons penilaian.');
    }
  }
}
