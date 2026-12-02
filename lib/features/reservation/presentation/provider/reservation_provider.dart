import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/listing/domain/models/create_listing_input.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/listing/domain/policy/listing_access_policy.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/reservation/data/payment_gateway_service.dart';
import 'package:surplus_share/features/reservation/data/remote_reservation_repository.dart';
import 'package:surplus_share/features/reservation/data/reservation_repository.dart';
import 'package:surplus_share/features/reservation/domain/models/payment_session.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_failure.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';
import 'package:surplus_share/features/reservation/domain/policy/reservation_policy.dart';

@immutable
class ReservationState {
  const new({
    this.myItems = const <Reservation>[],
    this.partnerItems = const <Reservation>[],
    this.isLoading = false,
    this.failure,
  });

  final List<Reservation> myItems;
  final List<Reservation> partnerItems;
  final bool isLoading;
  final ReservationFailure? failure;

  /// Deduplicated union of [partnerItems] and [myItems] for callers that need
  /// all loaded reservations (e.g. pickup reminders).
  List<Reservation> get items {
    if (partnerItems.isEmpty) return myItems;
    if (myItems.isEmpty) return partnerItems;
    final byId = <String, Reservation>{
      for (final item in partnerItems) item.id: item,
      for (final item in myItems) item.id: item,
    };
    return List<Reservation>.unmodifiable(byId.values);
  }

  ReservationState copyWith({
    List<Reservation>? myItems,
    List<Reservation>? partnerItems,
    bool? isLoading,
    ReservationFailure? failure,
    bool clearFailure = false,
  }) {
    return ReservationState(
      myItems: myItems ?? this.myItems,
      partnerItems: partnerItems ?? this.partnerItems,
      isLoading: isLoading ?? this.isLoading,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReservationState &&
        listEquals(other.myItems, myItems) &&
        listEquals(other.partnerItems, partnerItems) &&
        other.isLoading == isLoading &&
        other.failure == failure;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(myItems),
    Object.hashAll(partnerItems),
    isLoading,
    failure,
  );
}

final paymentGatewayServiceProvider = Provider<PaymentGatewayService>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return const StubPaymentGatewayService();
  }
  return RemotePaymentGatewayService(dio: ref.watch(authenticatedDioProvider));
});

final reservationRepositoryProvider = Provider<ReservationRepository>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return InMemoryReservationRepository(
      listingRepository: ref.watch(listingRepositoryProvider),
      kycRepository: ref.watch(kycRepositoryProvider),
      paymentGatewayService: ref.watch(paymentGatewayServiceProvider),
      clock: ref.watch(clockProvider),
    );
  }
  return RemoteReservationRepository(dio: ref.watch(authenticatedDioProvider));
});

final reservationNotifierProvider =
    NotifierProvider<ReservationNotifier, ReservationState>(
      ReservationNotifier.new,
    );

class ReservationNotifier extends Notifier<ReservationState> {
  final Set<String> _autoCancellingIds = {};

  @override
  ReservationState build() {
    // Watching currentUserIdProvider ensures previous user's reservations and
    // pickup PINs are cleared immediately upon logout or account switch.
    ref.watch(currentUserIdProvider);
    _autoCancellingIds.clear();
    return const ReservationState();
  }

  Future<void> loadMyReservations() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) {
      state = const ReservationState();
      return;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(reservationRepositoryProvider)
        .getReservationsForUser(userId);
    if (!ref.mounted) return;
    state = result.fold(
      (failure) => state.copyWith(isLoading: false, failure: failure),
      (items) => state.copyWith(isLoading: false, myItems: items),
    );
    if (result.isRight()) {
      unawaited(cancelExpiredPendingPayments());
    }
  }

  Future<void> loadPartnerReservations() async {
    final partnerId = ref.read(currentUserIdProvider);
    if (partnerId == null) {
      state = const ReservationState();
      return;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(reservationRepositoryProvider)
        .getReservationsForPartner(partnerId);
    if (!ref.mounted) return;
    state = result.fold(
      (failure) => state.copyWith(isLoading: false, failure: failure),
      (items) => state.copyWith(isLoading: false, partnerItems: items),
    );
  }

  Future<Reservation?> bookDiscount({
    required SurplusListing listing,
    required int quantity,
    required PaymentMethod paymentMethod,
  }) async {
    if (state.isLoading) return null;
    final claims = ref.read(currentClaimsProvider);
    final userId = claims?.subject;
    final permissions = ref.read(currentPermissionProvider);
    final now = ref.read(clockProvider)();

    if (userId == null ||
        !ListingAccessPolicy.canClaim(
          listing,
          permissions,
          now: now,
          currentUserId: userId,
        )) {
      state = state.copyWith(
        failure: const ReservationPermissionDeniedFailure(),
      );
      return null;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(reservationRepositoryProvider)
        .createDiscountReservation(
          listing: listing,
          customerId: userId,
          quantity: quantity,
          paymentMethod: paymentMethod,
        );
    if (!ref.mounted) return null;
    return await result.fold<Future<Reservation?>>(
      (failure) async {
        state = state.copyWith(isLoading: false, failure: failure);
        return null;
      },
      (created) async {
        await ref.read(listingNotifierProvider.notifier).loadListings();
        if (!ref.mounted) return created;
        state = _stateWithUpserted(created, isLoading: false);
        return created;
      },
    );
  }

  Future<Reservation?> bookDonation({
    required SurplusListing listing,
    required int quantity,
  }) async {
    if (state.isLoading) return null;
    final claims = ref.read(currentClaimsProvider);
    final userId = claims?.subject;
    final permissions = ref.read(currentPermissionProvider);
    final now = ref.read(clockProvider)();

    if (userId == null ||
        !ListingAccessPolicy.canClaim(
          listing,
          permissions,
          now: now,
          currentUserId: userId,
        )) {
      state = state.copyWith(
        failure: const ReservationPermissionDeniedFailure(
          'Donasi Gratis hanya dapat diklaim oleh panti asuhan atau '
          'komunitas terverifikasi.',
        ),
      );
      return null;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(reservationRepositoryProvider)
        .createDonationReservation(
          listing: listing,
          customerId: userId,
          quantity: quantity,
          bypassQuota: claims?.role == AppRole.admin,
        );
    if (!ref.mounted) return null;
    return await result.fold<Future<Reservation?>>(
      (failure) async {
        state = state.copyWith(isLoading: false, failure: failure);
        return null;
      },
      (created) async {
        await ref.read(listingNotifierProvider.notifier).loadListings();
        if (!ref.mounted) return created;
        await ref.read(kycNotifierProvider.notifier).loadMyKyc(silent: true);
        if (!ref.mounted) return created;
        state = _stateWithUpserted(created, isLoading: false);
        return created;
      },
    );
  }

  Future<PaymentSession?> createPaymentSession(String reservationId) async {
    if (state.isLoading) return null;
    final target = _findById(reservationId);
    if (target != null && target.status != ReservationStatus.pendingPayment) {
      return null;
    }
    final now = ref.read(clockProvider)().toUtc();
    if (target != null && !now.isBefore(target.paymentExpiresAt)) {
      unawaited(cancelExpiredPendingPayments());
      state = state.copyWith(
        failure: const PaymentExpiredFailure(
          'Batas waktu pembayaran 15 menit telah habis. Reservasi dibatalkan '
          'otomatis.',
        ),
      );
      return null;
    }
    if (target != null &&
        target.totalAmount < CreateListingInput.minDiscountedPrice) {
      state = state.copyWith(
        failure: const ReservationValidationFailure(
          'Total pembayaran minimal Rp 2.000 untuk diproses oleh Xendit. '
          'Batalkan reservasi ini dan pesan ulang dengan total minimal '
          'Rp 2.000.',
        ),
      );
      return null;
    }
    state = state.copyWith(isLoading: true, clearFailure: true);
    try {
      final session = await ref
          .read(paymentGatewayServiceProvider)
          .createCheckoutSession(
            reservationId: reservationId,
            method: PaymentMethod.qris,
            amount: target?.totalAmount ?? 0,
            expiresAt: now.add(ReservationPolicy.paymentTimeout),
          );
      if (!ref.mounted) return null;
      state = state.copyWith(isLoading: false);
      return session;
    } on DioException catch (e) {
      if (!ref.mounted) return null;
      final statusCode = e.response?.statusCode;
      final message = statusCode == 502
          ? 'Payment gateway (Xendit) menolak sesi pembayaran (502). '
                'Pastikan total pembayaran minimal Rp 2.000 atau coba '
                'beberapa saat lagi.'
          : ApiResponseParser.extractErrorMessage(
              e,
              'Gagal membuat sesi pembayaran Xendit.',
            );
      state = state.copyWith(
        isLoading: false,
        failure: ReservationValidationFailure(message),
      );
      return null;
    } on FormatException catch (e) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isLoading: false,
        failure: ReservationValidationFailure(e.message),
      );
      return null;
    } on Object {
      if (!ref.mounted) return null;
      state = state.copyWith(
        isLoading: false,
        failure: const ReservationValidationFailure(
          'Gagal membuat sesi pembayaran Xendit.',
        ),
      );
      return null;
    }
  }

  /// Polls `GET /reservations/:id` after Xendit WebView return until confirmed,
  /// then fetches the 6-digit PIN via `POST /reservations/:id/pin`.
  Future<bool> pollUntilConfirmed(
    String reservationId, {
    int maxAttempts = 10,
    Duration interval = const Duration(milliseconds: 1500),
  }) async {
    if (state.isLoading) return false;
    state = state.copyWith(isLoading: true, clearFailure: true);
    final repo = ref.read(reservationRepositoryProvider);
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final result = await repo.getReservationById(reservationId);
      if (!ref.mounted) return false;
      final confirmed = await result.fold<Future<bool>>(
        (failure) async {
          state = state.copyWith(isLoading: false, failure: failure);
          return false;
        },
        (reservation) async {
          if (reservation.status == ReservationStatus.confirmed ||
              reservation.status == ReservationStatus.completed) {
            var hydrated = reservation;
            if (hydrated.status == ReservationStatus.confirmed &&
                hydrated.pickupPin == null) {
              final pinRes = await repo.revealPickupPin(
                reservationId: reservationId,
              );
              pinRes.fold((_) {}, (pin) {
                hydrated = hydrated.copyWith(pickupPin: pin);
              });
            }
            if (!ref.mounted) return false;
            state = _stateWithUpserted(hydrated, isLoading: false);
            return true;
          }
          if (reservation.status == ReservationStatus.cancelled ||
              reservation.status == ReservationStatus.expired) {
            state = _stateWithUpserted(
              reservation,
              isLoading: false,
              failure: const PaymentExpiredFailure(),
            );
            return false;
          }
          return false;
        },
      );
      if (confirmed) return true;
      if (state.failure != null) return false;
      if (attempt + 1 < maxAttempts) {
        await Future<void>.delayed(interval);
        if (!ref.mounted) return false;
      }
    }
    if (!ref.mounted) return false;
    state = state.copyWith(isLoading: false);
    return false;
  }

  Future<bool> confirmPayment(String reservationId) async {
    if (state.isLoading) return false;
    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(reservationRepositoryProvider)
        .confirmPayment(reservationId: reservationId);
    if (!ref.mounted) return false;
    return await result.fold<Future<bool>>(
      (failure) async {
        await ref.read(listingNotifierProvider.notifier).loadListings();
        if (!ref.mounted) return false;
        state = state.copyWith(isLoading: false, failure: failure);
        return false;
      },
      (updated) async {
        state = _stateWithUpserted(updated, isLoading: false);
        return true;
      },
    );
  }

  /// Automatically cancels any `pendingPayment` reservation belonging to the
  /// current user that has exceeded its 15-minute payment window, releasing
  /// held stock back to the listing.
  Future<int> cancelExpiredPendingPayments() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return 0;
    final now = ref.read(clockProvider)().toUtc();
    final expired = [
      for (final item in state.myItems)
        if (item.status == ReservationStatus.pendingPayment &&
            item.customerId == userId &&
            !now.isBefore(item.paymentExpiresAt) &&
            !_autoCancellingIds.contains(item.id))
          item,
    ];
    if (expired.isEmpty) return 0;

    final repo = ref.read(reservationRepositoryProvider);
    var resolvedCount = 0;
    for (final item in expired) {
      _autoCancellingIds.add(item.id);
      try {
        final result = await repo.cancelReservation(reservationId: item.id);
        if (!ref.mounted) return resolvedCount;
        await result.fold(
          (_) async {
            // If backend or demo reconcileExpired() already marked the
            // reservation expired/cancelled and released stock, sync latest.
            final latest = await repo.getReservationById(item.id);
            if (!ref.mounted) return;
            latest.fold((_) {}, (refreshed) {
              if (refreshed.status == ReservationStatus.cancelled ||
                  refreshed.status == ReservationStatus.expired) {
                resolvedCount++;
                state = _stateWithUpserted(
                  refreshed,
                  isLoading: state.isLoading,
                );
              }
            });
          },
          (updated) async {
            resolvedCount++;
            state = _stateWithUpserted(updated, isLoading: state.isLoading);
          },
        );
      } finally {
        _autoCancellingIds.remove(item.id);
      }
    }
    if (resolvedCount > 0 && ref.mounted) {
      await ref.read(listingNotifierProvider.notifier).loadListings();
    }
    return resolvedCount;
  }

  Future<bool> cancelReservation(String reservationId) async {
    if (state.isLoading) return false;
    final claims = ref.read(currentClaimsProvider);
    final actorId = claims?.subject;
    final target = _findById(reservationId);
    if (actorId == null ||
        (target != null &&
            target.customerId != actorId &&
            target.partnerId != actorId &&
            claims?.role != AppRole.admin)) {
      state = state.copyWith(
        failure: const ReservationPermissionDeniedFailure(),
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(reservationRepositoryProvider)
        .cancelReservation(reservationId: reservationId);
    if (!ref.mounted) return false;
    return await result.fold<Future<bool>>(
      (failure) async {
        state = state.copyWith(isLoading: false, failure: failure);
        return false;
      },
      (updated) async {
        await ref.read(listingNotifierProvider.notifier).loadListings();
        if (!ref.mounted) return true;
        if (updated.channel == ListingChannel.donation) {
          await ref.read(kycNotifierProvider.notifier).loadMyKyc(silent: true);
          if (!ref.mounted) return true;
        }
        state = _stateWithUpserted(updated, isLoading: false);
        return true;
      },
    );
  }

  Future<bool> validatePickupPin({
    required String reservationId,
    required String pin,
  }) async {
    if (state.isLoading) return false;
    final claims = ref.read(currentClaimsProvider);
    final staffId = claims?.subject;
    final target = _findById(reservationId);
    if (staffId == null || target == null) {
      state = state.copyWith(
        failure: target == null
            ? const ReservationNotFoundFailure()
            : const ReservationPermissionDeniedFailure(),
      );
      return false;
    }

    final permissions = ref.read(currentPermissionProvider);
    final canValidate = ReservationPolicy.canValidateHandover(
      target,
      actorUserId: staffId,
      role: claims!.role,
      permissions: permissions,
    );
    if (!canValidate) {
      state = state.copyWith(
        failure: const ReservationPermissionDeniedFailure(
          'Hanya staf mitra pemilik listing yang dapat memvalidasi PIN ini.',
        ),
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(reservationRepositoryProvider)
        .validatePickupPin(
          reservationId: reservationId,
          pin: pin,
          staffId: staffId,
        );
    if (!ref.mounted) return false;
    return result.fold<bool>(
      (failure) {
        if (failure is InvalidPinFailure) {
          state = _stateWithUpserted(
            target.copyWith(failedPinAttempts: target.failedPinAttempts + 1),
            isLoading: false,
            failure: failure,
          );
        } else if (failure is PinLockedFailure) {
          state = _stateWithUpserted(
            target.copyWith(
              failedPinAttempts: ReservationPolicy.maxPinAttempts,
            ),
            isLoading: false,
            failure: failure,
          );
        } else {
          state = state.copyWith(isLoading: false, failure: failure);
        }
        return false;
      },
      (completed) {
        state = _stateWithUpserted(completed, isLoading: false);
        return true;
      },
    );
  }

  Future<bool> unlockPickupPin(String reservationId) async {
    final trimmed = reservationId.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        failure: const ReservationValidationFailure(
          'ID reservasi tidak boleh kosong.',
        ),
      );
      return false;
    }
    if (state.isLoading) return false;
    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(reservationRepositoryProvider)
        .unlockPickupPin(reservationId: trimmed);
    if (!ref.mounted) return false;
    return result.fold<bool>(
      (failure) {
        state = state.copyWith(isLoading: false, failure: failure);
        return false;
      },
      (_) {
        final existing = _findById(trimmed);
        if (existing != null) {
          state = _stateWithUpserted(
            existing.copyWith(failedPinAttempts: 0),
            isLoading: false,
          );
        } else {
          state = state.copyWith(isLoading: false);
        }
        return true;
      },
    );
  }

  void markReviewed({required String reservationId, required String reviewId}) {
    final existing = _findById(reservationId);
    if (existing == null) return;
    state = _stateWithUpserted(
      existing.copyWith(reviewId: reviewId),
      isLoading: state.isLoading,
    );
  }

  Reservation? _findById(String id) {
    for (final item in state.partnerItems) {
      if (item.id == id) return item;
    }
    for (final item in state.myItems) {
      if (item.id == id) return item;
    }
    return null;
  }

  ReservationState _stateWithUpserted(
    Reservation updated, {
    required bool isLoading,
    ReservationFailure? failure,
  }) {
    final userId = ref.read(currentUserIdProvider);
    final inMine = state.myItems.any((item) => item.id == updated.id);
    final inPartner = state.partnerItems.any((item) => item.id == updated.id);

    final nextMyItems = inMine || updated.customerId == userId
        ? _upsertInList(state.myItems, updated)
        : state.myItems;
    final nextPartnerItems = inPartner || updated.partnerId == userId
        ? _upsertInList(state.partnerItems, updated)
        : state.partnerItems;

    return state.copyWith(
      isLoading: isLoading,
      myItems: nextMyItems,
      partnerItems: nextPartnerItems,
      failure: failure,
    );
  }

  List<Reservation> _upsertInList(List<Reservation> list, Reservation updated) {
    final exists = list.any((item) => item.id == updated.id);
    if (!exists) return [updated, ...list];
    return [
      for (final item in list)
        if (item.id == updated.id) updated else item,
    ];
  }
}
