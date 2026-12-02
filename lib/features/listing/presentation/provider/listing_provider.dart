import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/cache/local_cache_service.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/constants/box_strings.dart';
import 'package:surplus_share/features/listing/data/listing_photo_service.dart';
import 'package:surplus_share/features/listing/data/listing_repository.dart';
import 'package:surplus_share/features/listing/data/remote_listing_repository.dart';
import 'package:surplus_share/features/listing/data/remote_listing_template_repository.dart';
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

final listingTemplateRepositoryProvider =
    Provider<RemoteListingTemplateRepository?>((ref) {
      final config = ref.watch(apiConfigProvider);
      if (config.isDemoMode) return null;
      return RemoteListingTemplateRepository(
        dio: ref.watch(authenticatedDioProvider),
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
    var initial = const <ListingTemplate>[];
    if (cached != null) {
      final raw = cached['items'];
      if (raw is List) {
        try {
          initial = List<ListingTemplate>.unmodifiable([
            for (final entry in raw.whereType<Map<dynamic, dynamic>>())
              ListingTemplate.fromJson(Map<String, dynamic>.from(entry)),
          ]);
        } on Object {
          initial = const <ListingTemplate>[];
        }
      }
    }
    final remoteRepo = ref.read(listingTemplateRepositoryProvider);
    if (remoteRepo != null) {
      unawaited(_syncFromServer(remoteRepo, userId));
    }
    return initial;
  }

  Future<void> _syncFromServer(
    RemoteListingTemplateRepository repo,
    String expectedUserId,
  ) async {
    final result = await repo.fetchTemplates();
    if (!ref.mounted || ref.read(currentUserIdProvider) != expectedUserId) {
      return;
    }
    result.fold((_) {}, (remoteItems) {
      state = remoteItems;
      unawaited(_persist(remoteItems));
    });
  }

  /// Saves a template locally and syncs to `/listing-templates` when an
  /// uploaded `imageKey` is available. Returns an error message on failure.
  Future<String?> saveTemplate(ListingTemplate template) async {
    var saved = template;
    final remoteRepo = ref.read(listingTemplateRepositoryProvider);
    final hasRemoteImageKey =
        template.imageKey != null && template.imageKey!.trim().isNotEmpty;
    if (remoteRepo != null && hasRemoteImageKey) {
      final result = await remoteRepo.createTemplate(template);
      if (!ref.mounted) return null;
      final error = result.fold<String?>((err) => err, (created) {
        saved = created;
        return null;
      });
      if (error != null) return error;
    }
    final filtered = state.where((t) => t.id != saved.id).toList();
    final next = List<ListingTemplate>.unmodifiable([saved, ...filtered]);
    state = next;
    await _persist(next);
    return null;
  }

  /// Deletes a template locally and from `/listing-templates/{id}`.
  /// Returns an error message on failure.
  Future<String?> deleteTemplate(String id) async {
    final remoteRepo = ref.read(listingTemplateRepositoryProvider);
    if (remoteRepo != null && !id.startsWith('tpl_')) {
      final result = await remoteRepo.deleteTemplate(id);
      if (!ref.mounted) return null;
      final error = result.fold<String?>((err) => err, (_) => null);
      if (error != null) return error;
    }
    final next = List<ListingTemplate>.unmodifiable(
      state.where((t) => t.id != id),
    );
    state = next;
    await _persist(next);
    return null;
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

/// Sort modes for the Beranda (`FeedScreen`) listing feed.
enum FeedSortOption { newest, expiringSoon, lowestPrice, biggestDiscount }

final feedSortProvider = NotifierProvider<FeedSortNotifier, FeedSortOption>(
  FeedSortNotifier.new,
);

class FeedSortNotifier extends Notifier<FeedSortOption> {
  @override
  FeedSortOption build() {
    ref.watch(currentUserIdProvider);
    return FeedSortOption.newest;
  }

  FeedSortOption get sort => state;

  set sort(FeedSortOption value) => state = value;

  void reset() => state = FeedSortOption.newest;
}

/// Stores the partner store's Halal MUI certificate code once per account so
/// partners do not need to re-type it on every surplus stock upload.
final partnerHalalCertificateProvider =
    NotifierProvider<PartnerHalalCertificateNotifier, String?>(
      PartnerHalalCertificateNotifier.new,
    );

class PartnerHalalCertificateNotifier extends Notifier<String?> {
  @override
  String? build() {
    final claims = ref.watch(currentClaimsProvider);
    final userId = claims?.subject;
    if (userId == null) return null;
    final fromServer = claims?.halalCertNumber?.trim();
    if (fromServer != null && fromServer.isNotEmpty) return fromServer;
    final cached = ref
        .read(cacheStoreProvider)
        .readJson(CacheKeys.halalCertificateFor(userId));
    final raw = cached?['code']?.toString().trim();
    return raw != null && raw.isNotEmpty ? raw : null;
  }

  /// Validates and saves the store's Halal MUI certificate code.
  /// Returns `null` on success, or an error message if invalid.
  Future<String?> saveCode(String rawCode) async {
    final error = FoodSafetyDeclaration.validateHalalCertificateCode(rawCode);
    if (error != null) return error;
    final trimmed = rawCode.trim();
    final config = ref.read(apiConfigProvider);
    if (!config.isDemoMode) {
      try {
        await ref
            .read(authenticatedDioProvider)
            .put<dynamic>(
              ApiEndpoints.halalCertificate,
              data: <String, dynamic>{'number': trimmed},
            );
      } on DioException catch (e) {
        return ApiResponseParser.extractErrorMessage(
          e,
          'Gagal menyimpan nomor sertifikat halal ke server.',
        );
      } on Object {
        return 'Gagal menyimpan nomor sertifikat halal ke server.';
      }
      if (!ref.mounted) return null;
    }
    final userId = ref.read(currentUserIdProvider);
    if (userId != null) {
      await ref.read(cacheStoreProvider).writeJson(
        CacheKeys.halalCertificateFor(userId),
        <String, dynamic>{'code': trimmed},
      );
      if (!ref.mounted) return null;
    }
    ref.read(authNotifierProvider.notifier).updateHalalCertNumber(trimmed);
    state = trimmed;
    return null;
  }

  Future<void> clearCode() async {
    final config = ref.read(apiConfigProvider);
    if (!config.isDemoMode) {
      try {
        await ref
            .read(authenticatedDioProvider)
            .put<dynamic>(
              ApiEndpoints.halalCertificate,
              data: const <String, dynamic>{'number': null},
            );
      } on Object {
        // Best-effort clear; keep local state in sync on next /me refresh.
      }
      if (!ref.mounted) return;
    }
    final userId = ref.read(currentUserIdProvider);
    if (userId != null) {
      await ref
          .read(cacheStoreProvider)
          .delete(CacheKeys.halalCertificateFor(userId));
      if (!ref.mounted) return;
    }
    ref.read(authNotifierProvider.notifier).updateHalalCertNumber(null);
    state = null;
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

/// O(1) index of all currently loaded listings keyed by [SurplusListing.id].
final listingByIdProvider = Provider<Map<String, SurplusListing>>((ref) {
  final items = ref.watch(
    listingNotifierProvider.select((state) => state.items),
  );
  return {for (final item in items) item.id: item};
});

/// Real-time countdown snapshot for a single listing driven by the single
/// shared [countdownTickerProvider]. Automatically reconciles expired status.
final ProviderFamily<PickupCountdownSnapshot?, String>
listingCountdownProvider = Provider.autoDispose
    .family<PickupCountdownSnapshot?, String>((ref, listingId) {
      final entry = ref.watch(
        listingByIdProvider.select((byId) {
          final item = byId[listingId];
          if (item == null) return null;
          return (window: item.pickupWindow, status: item.status);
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
        .readJson(CacheKeys.listingsSnapshotFor(userId));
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
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    try {
      await ref.read(cacheStoreProvider).writeJson(
        CacheKeys.listingsSnapshotFor(userId),
        {
          'items': [
            for (final item in items.take(_maxCachedListings)) item.toJson(),
          ],
        },
        ttl: _cacheTtl,
      );
    } on Object {
      // Best-effort cache write.
    }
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
