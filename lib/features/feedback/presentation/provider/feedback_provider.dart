import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/features/feedback/data/feedback_repository.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';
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
  return RemoteFeedbackRepository(ref.watch(authenticatedDioProvider));
});

final feedbackNotifierProvider =
    NotifierProvider<FeedbackNotifier, FeedbackState>(FeedbackNotifier.new);

class FeedbackNotifier extends Notifier<FeedbackState> {
  static const _uuid = Uuid();

  @override
  FeedbackState build() {
    final userId = ref.watch(currentUserIdProvider);
    if (userId != null) {
      unawaited(Future.microtask(refresh));
    }
    return const FeedbackState();
  }

  Future<void> refresh() async {
    final res = await ref.read(feedbackRepositoryProvider).fetchAll();
    if (!ref.mounted) return;
    res.fold(
      (message) => state = state.copyWith(errorMessage: message),
      (items) => state = state.copyWith(items: items, clearError: true),
    );
  }

  Future<bool> submit({
    required String targetId,
    required String orderCode,
    required String partnerId,
    required String partnerName,
    required int rating,
    required bool isFoodSafe,
    String? comment,
  }) async {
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
        return true;
      },
    );
    return ok;
  }
}
