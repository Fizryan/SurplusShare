import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/constants/box_strings.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/listing/data/listing_photo_service.dart';
import 'package:surplus_share/features/listing/data/listing_repository.dart';
import 'package:surplus_share/features/listing/data/remote_listing_repository.dart';
import 'package:surplus_share/features/listing/domain/models/create_listing_input.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_filter.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/listing_failure.dart';
import 'package:surplus_share/features/listing/domain/models/listing_template.dart';
import 'package:surplus_share/features/listing/domain/models/pickup_window.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/listing/domain/models/update_listing_input.dart';
import 'package:surplus_share/features/listing/domain/policy/listing_access_policy.dart';
import 'package:surplus_share/features/location/presentation/provider/location_provider.dart';

@immutable
class ListingState {
  const new({
    this.items = const <SurplusListing>[],
    this.isLoading = false,
    this.failure,
  });

  final List<SurplusListing> items;
  final bool isLoading;
  final ListingFailure? failure;

  ListingState copyWith({
    List<SurplusListing>? items,
    bool? isLoading,
    ListingFailure? failure,
    bool clearFailure = false,
  }) {
    return ListingState(
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ListingState &&
        listEquals(other.items, items) &&
        other.isLoading == isLoading &&
        other.failure == failure;
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(items), isLoading, failure);
}

final listingRepositoryProvider = Provider<ListingRepository>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    final clock = ref.watch(clockProvider);
    return InMemoryListingRepository(clock: clock);
  }
  return RemoteListingRepository(dio: ref.watch(authenticatedDioProvider));
});

final listingPhotoServiceProvider = Provider<ListingPhotoService>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return DemoListingPhotoService();
  }
  return RemoteListingPhotoService(
    dio: ref.watch(authenticatedDioProvider),
    uploadDio: ref.watch(publicDioProvider),
  );
});

final listingTemplatesProvider =
    NotifierProvider<ListingTemplatesNotifier, List<ListingTemplate>>(
      ListingTemplatesNotifier.new,
    );

class ListingTemplatesNotifier extends Notifier<List<ListingTemplate>> {
  @override
  List<ListingTemplate> build() {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return const <ListingTemplate>[];
    final cached = ref
        .read(cacheStoreProvider)
        .readJson(CacheKeys.listingTemplatesFor(userId));
    if (cached == null) return const <ListingTemplate>[];
    final raw = cached['items'];
    if (raw is! List) return const <ListingTemplate>[];
    try {
      return List<ListingTemplate>.unmodifiable([
        for (final entry in raw.whereType<Map<dynamic, dynamic>>())
          ListingTemplate.fromJson(Map<String, dynamic>.from(entry)),
      ]);
    } on Object {
      return const <ListingTemplate>[];
    }
  }

  Future<void> saveTemplate(ListingTemplate template) async {
    final filtered = state.where((t) => t.id != template.id).toList();
    final next = List<ListingTemplate>.unmodifiable([template, ...filtered]);
    state = next;
    await _persist(next);
  }

  Future<void> deleteTemplate(String id) async {
    final next = List<ListingTemplate>.unmodifiable(
      state.where((t) => t.id != id),
    );
    state = next;
    await _persist(next);
  }

  Future<void> _persist(List<ListingTemplate> items) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    await ref.read(cacheStoreProvider).writeJson(
      CacheKeys.listingTemplatesFor(userId),
      {
        'items': [for (final item in items) item.toJson()],
      },
    );
  }
}

final listingChannelFilterProvider =
    NotifierProvider<ListingChannelFilterNotifier, ListingChannel?>(
      ListingChannelFilterNotifier.new,
    );

class ListingChannelFilterNotifier extends Notifier<ListingChannel?> {
  @override
  ListingChannel? build() {
    // Reset channel filter on logout / user switch so a consumer cannot stay
    // stuck on ListingChannel.donation after switching from a recipient.
    ref.watch(currentUserIdProvider);
    return null;
  }

  ListingChannel? get filter => state;

  set filter(ListingChannel? channel) {
    state = channel;
  }
}

final foodSafetyFilterProvider =
    NotifierProvider<FoodSafetyFilterNotifier, FoodSafetyFilter>(
      FoodSafetyFilterNotifier.new,
    );

class FoodSafetyFilterNotifier extends Notifier<FoodSafetyFilter> {
  @override
  FoodSafetyFilter build() {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return const FoodSafetyFilter();
    final cached = ref
        .read(cacheStoreProvider)
        .readJson(CacheKeys.foodSafetyFilterFor(userId));
    if (cached == null) return const FoodSafetyFilter();
    try {
      return FoodSafetyFilter.fromJson(cached);
    } on Object {
      return const FoodSafetyFilter();
    }
  }

  Future<void> setHalalOnly({required bool enabled}) async {
    await _update(
      state.copyWith(
        halalOnly: enabled,
        halalCertifiedOnly: enabled && state.halalCertifiedOnly,
      ),
    );
  }

  Future<void> setHalalCertifiedOnly({required bool enabled}) async {
    await _update(
      state.copyWith(
        halalCertifiedOnly: enabled,
        halalOnly: enabled || state.halalOnly,
      ),
    );
  }

  Future<void> toggleExcludedAllergen(FoodAllergen allergen) async {
    final next = Set<FoodAllergen>.of(state.excludedAllergens);
    if (!next.add(allergen)) {
      next.remove(allergen);
    }
    await _update(
      state.copyWith(excludedAllergens: Set<FoodAllergen>.unmodifiable(next)),
    );
  }

  Future<void> toggleCategory(FoodCategory category) async {
    final next = Set<FoodCategory>.of(state.categories);
    if (!next.add(category)) {
      next.remove(category);
    }
    await _update(
      state.copyWith(categories: Set<FoodCategory>.unmodifiable(next)),
    );
  }

  Future<void> reset() async {
    await _update(const FoodSafetyFilter());
  }

  Future<void> _update(FoodSafetyFilter next) async {
    state = next;
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    await ref
        .read(cacheStoreProvider)
        .writeJson(CacheKeys.foodSafetyFilterFor(userId), next.toJson());
  }
}

final listingNotifierProvider = NotifierProvider<ListingNotifier, ListingState>(
  ListingNotifier.new,
);

/// Automatically filters listings using [ListingAccessPolicy] and
/// [foodSafetyFilterProvider] so unverified accounts never receive
/// donation-only items and dietary/allergen filters apply everywhere.
final visibleListingsProvider = Provider<List<SurplusListing>>((ref) {
  final items = ref.watch(
    listingNotifierProvider.select((state) => state.items),
  );
  final permissions = ref.watch(currentPermissionProvider);
  final claims = ref.watch(currentClaimsProvider);
  final channelFilter = ref.watch(listingChannelFilterProvider);
  final safetyFilter = ref.watch(foodSafetyFilterProvider);

  return ListingAccessPolicy.filterVisible(
    items,
    permissions,
    channelFilter: channelFilter,
    currentUserId: claims?.subject,
    role: claims?.role,
  ).where(safetyFilter.matches).toList(growable: false);
});

DateTime _watchCurrentTick(Ref ref) {
  final clock = ref.watch(clockProvider);
  final ticker = ref.watch(countdownTickerProvider);
  return ticker.isLoading ? clock() : (ticker.asData?.value ?? clock());
}

/// Returns only visible listings that are currently active and not expired.
///
/// Intentionally does NOT subscribe to [countdownTickerProvider] so list views
/// and maps do not rebuild every second; individual countdown badges reconcile
/// expired items via [listingCountdownProvider] -> `syncExpiredStatuses()`.
final Provider<List<SurplusListing>> activeVisibleListingsProvider =
    Provider.autoDispose<List<SurplusListing>>((ref) {
      final visible = ref.watch(visibleListingsProvider);
      final now = ref.watch(clockProvider)();

      return visible
          .where((item) => item.isAvailable(now: now))
          .toList(growable: false);
    });

/// Real-time countdown snapshot for a single listing driven by the single
/// shared [countdownTickerProvider]. Automatically reconciles expired status.
final ProviderFamily<PickupCountdownSnapshot?, String>
listingCountdownProvider = Provider.autoDispose
    .family<PickupCountdownSnapshot?, String>((ref, listingId) {
      final entry = ref.watch(
        listingNotifierProvider.select((state) {
          for (final item in state.items) {
            if (item.id == listingId) {
              return (window: item.pickupWindow, status: item.status);
            }
          }
          return null;
        }),
      );
      if (entry == null) return null;

      final now = _watchCurrentTick(ref);
      final snapshot = entry.window.snapshot(now: now);

      if (entry.status == ListingStatus.active && snapshot.isExpired) {
        ref.read(listingNotifierProvider.notifier).scheduleExpireSync();
      }

      return snapshot;
    });

class ListingNotifier extends Notifier<ListingState> {
  static const Duration _cacheTtl = Duration(minutes: 5);
  static const int _maxCachedListings = 50;
  bool _expireSyncScheduled = false;

  void scheduleExpireSync() {
    if (_expireSyncScheduled) return;
    _expireSyncScheduled = true;
    unawaited(
      Future.microtask(() {
        _expireSyncScheduled = false;
        if (ref.mounted) {
          syncExpiredStatuses();
        }
      }),
    );
  }

  @override
  ListingState build() {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return const ListingState();
    final cached = ref
        .read(cacheStoreProvider)
        .readJson(CacheKeys.listingsSnapshot);
    if (cached == null) return const ListingState();
    final rawItems = cached['items'];
    if (rawItems is! List) return const ListingState();
    try {
      final items = [
        for (final entry in rawItems.whereType<Map<dynamic, dynamic>>())
          SurplusListing.fromJson(Map<String, dynamic>.from(entry)),
      ];
      return ListingState(items: items);
    } on Object {
      return const ListingState();
    }
  }

  Future<void> loadListings() async {
    if (state.isLoading) return;
    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref.read(listingRepositoryProvider).getListings();
    if (!ref.mounted) return;
    await result.fold<Future<void>>(
      (failure) async {
        state = state.copyWith(isLoading: false, failure: failure);
      },
      (items) async {
        state = state.copyWith(isLoading: false, items: items);
        await _persistCache(items);
      },
    );
  }

  Future<void> _persistCache(List<SurplusListing> items) async {
    await ref.read(cacheStoreProvider).writeJson(CacheKeys.listingsSnapshot, {
      'items': [
        for (final item in items.take(_maxCachedListings)) item.toJson(),
      ],
    }, ttl: _cacheTtl);
  }

  /// Reconciles any active listings whose pickup window has elapsed into
  /// [ListingStatus.expired] without triggering unnecessary rebuilds.
  void syncExpiredStatuses() {
    final now = ref.read(clockProvider)().toUtc();
    var changed = false;
    final updated = [
      for (final item in state.items)
        if (item.status == ListingStatus.active &&
            item.pickupWindow.isExpired(now: now)) ...[
          (() {
            changed = true;
            return item.copyWith(status: ListingStatus.expired);
          })(),
        ] else
          item,
    ];

    if (changed) {
      state = state.copyWith(items: updated);
      unawaited(_persistCache(updated));
    }
  }

  Future<SurplusListing?> createListing(CreateListingInput input) async {
    if (state.isLoading) return null;
    final permissions = ref.read(currentPermissionProvider);
    if (!ListingAccessPolicy.canCreate(permissions)) {
      state = state.copyWith(
        failure: const ListingPermissionDeniedFailure(
          'Hanya mitra terverifikasi yang dapat mengunggah stok makanan.',
        ),
      );
      return null;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(listingRepositoryProvider)
        .createListing(input);
    if (!ref.mounted) return null;
    return await result.fold<Future<SurplusListing?>>(
      (failure) async {
        state = state.copyWith(isLoading: false, failure: failure);
        return null;
      },
      (created) async {
        final nextItems = [created, ...state.items];
        state = state.copyWith(isLoading: false, items: nextItems);
        await _persistCache(nextItems);
        if (!ref.mounted) return created;
        await ref
            .read(locationNotifierProvider.notifier)
            .notifyIfRelevant(created);
        return created;
      },
    );
  }

  Future<bool> convertToDonation(String listingId) {
    return _runManagedAction(
      listingId: listingId,
      deniedMessage:
          'Anda tidak memiliki izin mengalihkan listing ini ke Donasi Gratis.',
      action: () => ref
          .read(listingRepositoryProvider)
          .convertToDonation(listingId: listingId),
    );
  }

  Future<bool> closeListing(String listingId) {
    return _runManagedAction(
      listingId: listingId,
      deniedMessage: 'Anda tidak memiliki izin menutup listing ini.',
      action: () => ref
          .read(listingRepositoryProvider)
          .closeListing(listingId: listingId),
    );
  }

  Future<bool> allocateVolunteerPortions({
    required String listingId,
    required int portions,
  }) {
    return _runManagedAction(
      listingId: listingId,
      deniedMessage:
          'Anda tidak memiliki izin mengalokasikan porsi relawan untuk '
          'listing ini.',
      action: () => ref
          .read(listingRepositoryProvider)
          .allocateVolunteerPortions(listingId: listingId, portions: portions),
    );
  }

  Future<bool> updateListing({
    required String listingId,
    required UpdateListingInput input,
  }) {
    return _runManagedAction(
      listingId: listingId,
      deniedMessage: 'Anda tidak memiliki izin mengubah stok ini.',
      action: () => ref
          .read(listingRepositoryProvider)
          .updateListing(listingId: listingId, input: input),
    );
  }

  Future<bool> deleteListing(String listingId) async {
    if (state.isLoading) return false;
    final target = _findById(listingId);
    if (target == null) {
      state = state.copyWith(failure: const ListingNotFoundFailure());
      return false;
    }
    if (!_canManage(target)) {
      state = state.copyWith(
        failure: const ListingPermissionDeniedFailure(
          'Anda tidak memiliki izin menghapus stok ini.',
        ),
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(listingRepositoryProvider)
        .deleteListing(listingId: listingId);
    if (!ref.mounted) return false;
    return result.fold<bool>(
      (failure) {
        state = state.copyWith(isLoading: false, failure: failure);
        return false;
      },
      (_) {
        final nextItems = state.items
            .where((item) => item.id != listingId)
            .toList(growable: false);
        state = state.copyWith(isLoading: false, items: nextItems);
        unawaited(_persistCache(nextItems));
        return true;
      },
    );
  }

  Future<bool> claimStock({
    required String listingId,
    required int quantity,
  }) async {
    if (state.isLoading) return false;
    final target = _findById(listingId);
    if (target == null) {
      state = state.copyWith(failure: const ListingNotFoundFailure());
      return false;
    }

    final now = ref.read(clockProvider)().toUtc();
    final effectiveStatus = target.effectiveStatus(now: now);
    if (effectiveStatus == ListingStatus.expired) {
      syncExpiredStatuses();
      state = state.copyWith(failure: const ListingExpiredFailure());
      return false;
    }
    if (effectiveStatus != ListingStatus.active ||
        target.remainingQuantity <= 0) {
      state = state.copyWith(
        failure: const InsufficientStockFailure(
          'Listing sudah tidak tersedia.',
        ),
      );
      return false;
    }

    final permissions = ref.read(currentPermissionProvider);
    final currentUserId = ref.read(currentClaimsProvider)?.subject;
    if (!ListingAccessPolicy.canClaim(
      target,
      permissions,
      now: now,
      currentUserId: currentUserId,
    )) {
      final message = currentUserId != null && target.partnerId == currentUserId
          ? 'Anda tidak dapat memesan stok milik gerai Anda sendiri.'
          : target.channel == ListingChannel.donation
          ? 'Donasi Gratis hanya dapat diklaim oleh panti asuhan atau '
                'komunitas terverifikasi.'
          : 'Anda tidak memiliki izin untuk mengklaim listing ini.';
      state = state.copyWith(failure: ListingPermissionDeniedFailure(message));
      return false;
    }

    String? quotaUserId;
    if (target.channel == ListingChannel.donation) {
      final claims = ref.read(currentClaimsProvider);
      if (claims != null && claims.role != AppRole.admin) {
        final userId = claims.subject;
        if (userId == null) {
          state = state.copyWith(
            failure: const ListingPermissionDeniedFailure(
              'Identitas penerima donasi tidak valid.',
            ),
          );
          return false;
        }

        final quotaResult = await ref
            .read(kycRepositoryProvider)
            .getDailyQuota(userId);
        if (!ref.mounted) return false;
        final quotaError = quotaResult.fold<ListingFailure?>(
          (failure) => ListingPermissionDeniedFailure(failure.message),
          (quota) => quota.canClaim(quantity)
              ? null
              : ListingQuotaExceededFailure(
                  remaining: quota.remaining,
                  dailyLimit: quota.dailyLimit,
                ),
        );
        if (quotaError != null) {
          state = state.copyWith(failure: quotaError);
          return false;
        }
        quotaUserId = userId;
      }
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await ref
        .read(listingRepositoryProvider)
        .claimStock(listingId: listingId, quantity: quantity);
    if (!ref.mounted) return false;
    return await result.fold<Future<bool>>(
      (failure) async {
        state = state.copyWith(isLoading: false, failure: failure);
        return false;
      },
      (updated) async {
        ListingFailure? quotaSyncFailure;
        if (quotaUserId != null) {
          final consumed = await ref
              .read(kycRepositoryProvider)
              .consumeDailyQuota(userId: quotaUserId, quantity: quantity);
          if (!ref.mounted) return true;
          consumed.fold(
            (failure) => quotaSyncFailure = ListingPermissionDeniedFailure(
              failure.message,
            ),
            (quota) =>
                ref.read(kycNotifierProvider.notifier).syncDailyQuota(quota),
          );
        }
        final nextItems = _replaceItem(updated);
        state = state.copyWith(
          isLoading: false,
          items: nextItems,
          failure: quotaSyncFailure,
        );
        await _persistCache(nextItems);
        // Stock was already mutated on the server; return true to avoid
        // duplicate claim retries even if local quota sync lagged.
        return true;
      },
    );
  }

  Future<bool> _runManagedAction({
    required String listingId,
    required String deniedMessage,
    required Future<Either<ListingFailure, SurplusListing>> Function() action,
  }) async {
    if (state.isLoading) return false;
    final target = _findById(listingId);
    if (target == null) {
      state = state.copyWith(failure: const ListingNotFoundFailure());
      return false;
    }

    if (!_canManage(target)) {
      state = state.copyWith(
        failure: ListingPermissionDeniedFailure(deniedMessage),
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearFailure: true);
    final result = await action();
    if (!ref.mounted) return false;
    return result.fold<bool>(
      (failure) {
        state = state.copyWith(isLoading: false, failure: failure);
        return false;
      },
      (updated) {
        final nextItems = _replaceItem(updated);
        state = state.copyWith(isLoading: false, items: nextItems);
        unawaited(_persistCache(nextItems));
        return true;
      },
    );
  }

  bool _canManage(SurplusListing listing) {
    final claims = ref.read(currentClaimsProvider);
    if (claims == null) return false;
    final permissions = ref.read(currentPermissionProvider);

    return ListingAccessPolicy.canManage(
      listing,
      currentUserId: claims.subject,
      role: claims.role,
      permissions: permissions,
    );
  }

  SurplusListing? _findById(String id) {
    for (final item in state.items) {
      if (item.id == id) return item;
    }
    return null;
  }

  List<SurplusListing> _replaceItem(SurplusListing updated) {
    return [
      for (final item in state.items)
        if (item.id == updated.id) updated else item,
    ];
  }
}
