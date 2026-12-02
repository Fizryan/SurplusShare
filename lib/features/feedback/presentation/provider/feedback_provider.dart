import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/features/distribution/presentation/provider/distribution_provider.dart';
import 'package:surplus_share/features/feedback/data/feedback_repository.dart';
import 'package:surplus_share/features/feedback/data/remote_feedback_repository.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/reservation/presentation/provider/reservation_provider.dart';
import 'package:uuid/uuid.dart';

@immutable
class FeedbackState {
  const new({
    this.items = const [],
    this.isSubmitting = false,
    this.errorMessage,
  });

  final List<FoodSafetyFeedback> items;
  final bool isSubmitting;
  final String? errorMessage;

  bool hasSubmittedFor({required String targetId, required String authorId}) {
    return items.any((f) => f.targetId == targetId && f.authorId == authorId);
  }

  FeedbackState copyWith({
    List<FoodSafetyFeedback>? items,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FeedbackState(
      items: items ?? this.items,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FeedbackState &&
        listEquals(other.items, items) &&
        other.isSubmitting == isSubmitting &&
        other.errorMessage == errorMessage;
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(items), isSubmitting, errorMessage);
}

final feedbackRepositoryProvider = Provider<FeedbackRepository>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return InMemoryFeedbackRepository();
  }
  return RemoteFeedbackRepository(dio: ref.watch(authenticatedDioProvider));
});

final feedbackNotifierProvider =
    NotifierProvider<FeedbackNotifier, FeedbackState>(FeedbackNotifier.new);

final FutureProviderFamily<List<FoodSafetyFeedback>, String>
listingReviewsProvider =
    FutureProvider.family<List<FoodSafetyFeedback>, String>((
      ref,
      listingId,
    ) async {
      final res = await ref
          .watch(feedbackRepositoryProvider)
          .fetchListingReviews(listingId);
      return res.fold<List<FoodSafetyFeedback>>(
        (_) => const <FoodSafetyFeedback>[],
        (items) => items,
      );
    });

final FutureProviderFamily<PartnerRatingSummary?, String>
partnerRatingProvider = FutureProvider.family<PartnerRatingSummary?, String>((
  ref,
  partnerId,
) async {
  final res = await ref
      .watch(feedbackRepositoryProvider)
      .fetchPartnerRating(partnerId);
  return res.fold<PartnerRatingSummary?>((_) => null, (summary) => summary);
});

final partnerReviewsProvider = FutureProvider<List<FoodSafetyFeedback>>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const <FoodSafetyFeedback>[];
  final res = await ref.watch(feedbackRepositoryProvider).fetchPartnerReviews();
  return res.fold<List<FoodSafetyFeedback>>(
    (_) => const <FoodSafetyFeedback>[],
    (items) => items,
  );
});

class FeedbackNotifier extends Notifier<FeedbackState> {
  static const _uuid = Uuid();

  @override
  FeedbackState build() {
    final userId = ref.watch(currentUserIdProvider);
    if (userId != null) {
      unawaited(
        Future.microtask(() {
          if (ref.mounted) unawaited(refresh());
        }),
      );
    }
    return const FeedbackState();
  }

  Future<void> refresh() async {
    if (!ref.mounted) return;
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) {
      state = const FeedbackState();
      return;
    }
    final res = await ref.read(feedbackRepositoryProvider).fetchAll();
    if (!ref.mounted || ref.read(currentUserIdProvider) != userId) return;
    res.fold(
      (message) => state = state.copyWith(errorMessage: message),
      (items) => state = state.copyWith(
        items: items.where((item) => item.authorId == userId).toList(),
        clearError: true,
      ),
    );
  }

  Future<bool> submit({
    required String targetId,
    required String orderCode,
    required String partnerId,
    required String partnerName,
    required int rating,
    required bool isFoodSafe,
    ReviewSource source = ReviewSource.reservation,
    String? comment,
  }) async {
    if (state.isSubmitting) return false;
    final authorId = ref.read(currentUserIdProvider);
    if (authorId == null) {
      state = state.copyWith(errorMessage: 'Silakan masuk terlebih dahulu.');
      return false;
    }

    final feedback = FoodSafetyFeedback(
      id: 'fb-${_uuid.v4().substring(0, 8)}',
      targetId: targetId,
      orderCode: orderCode,
      partnerId: partnerId,
      partnerName: partnerName,
      authorId: authorId,
      rating: rating,
      isFoodSafe: isFoodSafe,
      source: source,
      comment: comment?.trim().isEmpty ?? true ? null : comment!.trim(),
      createdAt: ref.read(clockProvider)().toUtc(),
    );

    final validationError = feedback.validate();
    if (validationError != null) {
      state = state.copyWith(errorMessage: validationError);
      return false;
    }

    state = state.copyWith(isSubmitting: true, clearError: true);
    final res = await ref.read(feedbackRepositoryProvider).submit(feedback);
    if (!ref.mounted) return false;
    final ok = res.fold(
      (message) {
        state = state.copyWith(isSubmitting: false, errorMessage: message);
        return false;
      },
      (saved) {
        state = state.copyWith(
          isSubmitting: false,
          items: [saved, ...state.items],
          clearError: true,
        );
        if (source == ReviewSource.distribution) {
          ref
              .read(distributionNotifierProvider.notifier)
              .markReviewed(taskId: targetId, reviewId: saved.id);
        } else {
          ref
              .read(reservationNotifierProvider.notifier)
              .markReviewed(reservationId: targetId, reviewId: saved.id);
        }
        unawaited(ref.read(listingNotifierProvider.notifier).loadListings());
        return true;
      },
    );
    return ok;
  }
}
