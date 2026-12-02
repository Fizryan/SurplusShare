import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/app/shell/app_shell.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission.dart';
import 'package:surplus_share/core/permission/permission_gate.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/app_brand_logo.dart';
import 'package:surplus_share/core/shared/widgets/app_empty_state.dart';
import 'package:surplus_share/core/shared/widgets/app_error_banner.dart';
import 'package:surplus_share/core/shared/widgets/app_skeleton_card.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/extensions/scroll_controller_extensions.dart';
import 'package:surplus_share/features/distribution/presentation/widgets/allocate_volunteer_sheet.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/listing/domain/policy/listing_access_policy.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/listing/presentation/widgets/create_listing_sheet.dart';
import 'package:surplus_share/features/listing/presentation/widgets/food_safety_filter_sheet.dart';
import 'package:surplus_share/features/listing/presentation/widgets/listing_card.dart';
import 'package:surplus_share/features/reservation/presentation/helpers/reservation_action_helper.dart';

class FeedScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  bool _showSearch = false;
  String _searchQuery = '';
  List<SurplusListing>? _lastRawListings;
  String? _lastFilterQuery;
  FeedSortOption? _lastFilterSort;
  List<SurplusListing> _cachedListings = const <SurplusListing>[];

  List<SurplusListing> _getFilteredListings(
    List<SurplusListing> raw,
    FeedSortOption sort,
  ) {
    if (identical(raw, _lastRawListings) &&
        _searchQuery == _lastFilterQuery &&
        sort == _lastFilterSort) {
      return _cachedListings;
    }
    _lastRawListings = raw;
    _lastFilterQuery = _searchQuery;
    _lastFilterSort = sort;
    return _cachedListings = _filterAndSort(
      raw,
      query: _searchQuery,
      sort: sort,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _scrollToTop() => _scrollController.scrollToTop();

  Future<void> _resetFiltersAndSearch() async {
    await ref.read(foodSafetyFilterProvider.notifier).reset();
    if (!mounted) return;
    ref.read(listingChannelFilterProvider.notifier).filter = null;
    if (_searchQuery.isNotEmpty) {
      _searchController.clear();
      setState(() => _searchQuery = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<({int branchIndex, int count})>(tabReselectProvider, (_, next) {
      if (next.branchIndex != 0) return;
      _scrollToTop();
      if (ref.read(listingChannelFilterProvider) != null) {
        ref.read(listingChannelFilterProvider.notifier).filter = null;
      }
      if (ref.read(feedSortProvider) != FeedSortOption.newest) {
        ref.read(feedSortProvider.notifier).reset();
      }
      if (_showSearch || _searchQuery.isNotEmpty) {
        _searchController.clear();
        setState(() {
          _showSearch = false;
          _searchQuery = '';
        });
      }
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final rawListings = ref.watch(activeVisibleListingsProvider);
    final sortOption = ref.watch(feedSortProvider);
    final listings = _getFilteredListings(rawListings, sortOption);
    final isLoading = ref.watch(
      listingNotifierProvider.select((state) => state.isLoading),
    );
    final failure = ref.watch(
      listingNotifierProvider.select((state) => state.failure),
    );
    final channelFilter = ref.watch(listingChannelFilterProvider);
    final isSafetyFilterActive = ref.watch(
      foodSafetyFilterProvider.select((filter) => filter.isActive),
    );
    final permissions = ref.watch(currentPermissionProvider);
    final claimsInfo = ref.watch(
      currentClaimsProvider.select((c) => (subject: c?.subject, role: c?.role)),
    );
    final canFilterChannel =
        permissions.contains(Permission.browseDonationListings) ||
        permissions.contains(Permission.createListing);
    final activeFilterCount =
        (sortOption != FeedSortOption.newest ? 1 : 0) +
        (isSafetyFilterActive ? 1 : 0);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBrandLogo(size: 28),
            SizedBox(width: AppSpacing.sm),
            Text('Surplus Share'),
          ],
        ),
        centerTitle: false,
        actions: [
          IconButton(
            key: const Key('feed_refresh_button'),
            tooltip: 'Muat ulang stok',
            onPressed: isLoading
                ? null
                : () =>
                      ref.read(listingNotifierProvider.notifier).loadListings(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            key: const Key('feed_search_toggle_button'),
            tooltip: _showSearch ? 'Tutup pencarian' : 'Cari stok makanan',
            onPressed: () {
              setState(() {
                _showSearch = !_showSearch;
                if (!_showSearch) {
                  _searchController.clear();
                  _searchQuery = '';
                }
              });
            },
            icon: Icon(
              _showSearch ? Icons.search_off_rounded : Icons.search_rounded,
            ),
          ),
          IconButton(
            key: const Key('feed_safety_filter_button'),
            tooltip: 'Filter & Urutkan',
            onPressed: () => showAppBottomSheet<void>(
              context: context,
              builder: (_) => const FoodSafetyFilterSheet(),
            ),
            icon: Badge(
              isLabelVisible: activeFilterCount > 0,
              label: Text('$activeFilterCount'),
              child: const Icon(Icons.tune_rounded),
            ),
          ),
        ],
      ),
      floatingActionButton: PermissionGate(
        requiredPermission: const {Permission.createListing},
        child: FloatingActionButton.extended(
          key: const Key('feed_create_listing_fab'),
          onPressed: () => showAppBottomSheet<void>(
            context: context,
            builder: (_) => const CreateListingSheet(),
          ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Unggah Stok'),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            children: [
              if (failure != null && listings.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    0,
                  ),
                  child: AppErrorBanner(
                    message: failure.message,
                    onRetry: () => ref
                        .read(listingNotifierProvider.notifier)
                        .loadListings(),
                  ),
                ),
              if (_showSearch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.xs,
                    AppSpacing.lg,
                    0,
                  ),
                  child: TextField(
                    key: const Key('feed_search_field'),
                    controller: _searchController,
                    autofocus: true,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Cari nama paket, toko, atau alamat...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: 'Bersihkan pencarian',
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                ),
              if (canFilterChannel)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.xs,
                    AppSpacing.lg,
                    0,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ListingChannel?>(
                      key: const Key('feed_channel_segmented'),
                      segments: const [
                        ButtonSegment(value: null, label: Text('Semua')),
                        ButtonSegment(
                          value: ListingChannel.discount,
                          label: Text('Diskon'),
                        ),
                        ButtonSegment(
                          value: ListingChannel.donation,
                          label: Text('Donasi'),
                        ),
                      ],
                      selected: {channelFilter},
                      onSelectionChanged: (selected) {
                        ref.read(listingChannelFilterProvider.notifier).filter =
                            selected.first;
                      },
                    ),
                  ),
                ),
              if (activeFilterCount > 0)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.xs,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Row(
                    children: [
                      if (sortOption != FeedSortOption.newest) ...[
                        InputChip(
                          key: const Key('feed_active_sort_chip'),
                          label: Text(
                            FoodSafetyFilterSheet.sortLabel(sortOption),
                          ),
                          onDeleted: () =>
                              ref.read(feedSortProvider.notifier).reset(),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                      if (isSafetyFilterActive)
                        InputChip(
                          key: const Key('feed_active_safety_chip'),
                          avatar: const Icon(Icons.tune_rounded, size: 16),
                          label: const Text('Halal/Alergen'),
                          onDeleted: () => ref
                              .read(foodSafetyFilterProvider.notifier)
                              .reset(),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: isLoading && listings.isEmpty
                      ? ListView.separated(
                          key: const ValueKey('feed_skeleton'),
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          itemCount: 3,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.md),
                          itemBuilder: (_, _) => const AppSkeletonCard(),
                        )
                      : listings.isEmpty
                      ? RefreshIndicator(
                          key: const ValueKey('feed_empty_refresh'),
                          onRefresh: () => ref
                              .read(listingNotifierProvider.notifier)
                              .loadListings(),
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SizedBox(
                                height: 420,
                                child: AppEmptyState(
                                  key: const ValueKey('feed_empty'),
                                  icon: Icons.eco_outlined,
                                  title: 'Belum Ada Stok Tersedia',
                                  subtitle:
                                      (isSafetyFilterActive ||
                                          channelFilter != null ||
                                          _searchQuery.trim().isNotEmpty)
                                      ? 'Filter atau pencarian Anda tidak '
                                            'menemukan stok yang cocok '
                                            'saat ini.'
                                      : 'Cek kembali saat mitra mengunggah '
                                            'makanan surplus terbaru.',
                                  action:
                                      (isSafetyFilterActive ||
                                          channelFilter != null ||
                                          _searchQuery.trim().isNotEmpty)
                                      ? FilledButton.tonal(
                                          key: const Key(
                                            'feed_empty_reset_button',
                                          ),
                                          onPressed: _resetFiltersAndSearch,
                                          child: const Text('Reset Filter'),
                                        )
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          key: const ValueKey('feed_list'),
                          onRefresh: () => ref
                              .read(listingNotifierProvider.notifier)
                              .loadListings(),
                          child: ListView.separated(
                            controller: _scrollController,
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(AppSpacing.lg),
                            itemCount: listings.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: AppSpacing.md),
                            itemBuilder: (context, index) {
                              final item = listings[index];
                              final canManage = ListingAccessPolicy.canManage(
                                item,
                                currentUserId: claimsInfo.subject,
                                role: claimsInfo.role ?? AppRole.consumer,
                                permissions: permissions,
                              );
                              final canClaim =
                                  ListingAccessPolicy.canClaimChannel(
                                    item,
                                    permissions,
                                    currentUserId: claimsInfo.subject,
                                  );
                              final canConvert =
                                  item.canConvertToDonation() && canManage;

                              return ListingCard(
                                listing: item,
                                canConvertToDonation: canConvert,
                                onConvertToDonation: () =>
                                    _convertToDonation(item),
                                onAllocateVolunteer:
                                    canManage && item.remainingQuantity > 0
                                    ? () => showAppBottomSheet<void>(
                                        context: context,
                                        builder: (_) => AllocateVolunteerSheet(
                                          listing: item,
                                        ),
                                      )
                                    : null,
                                onEdit: canManage
                                    ? () => showAppBottomSheet<void>(
                                        context: context,
                                        builder: (_) => CreateListingSheet(
                                          existingListing: item,
                                        ),
                                      )
                                    : null,
                                onDelete: canManage
                                    ? () => _confirmAndDelete(context, item)
                                    : null,
                                onAction: canClaim
                                    ? () => showBookListingSheet(context, item)
                                    : null,
                              );
                            },
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _convertToDonation(SurplusListing item) async {
    final ok = await ref
        .read(listingNotifierProvider.notifier)
        .convertToDonation(item.id);
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showSuccess('${item.title} dialihkan ke Donasi Gratis.');
    } else {
      final err = ref.read(listingNotifierProvider).failure;
      if (err != null) snack.showError(err.message);
    }
  }

  Future<void> _confirmAndDelete(
    BuildContext context,
    SurplusListing item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus Stok Ini?'),
        content: Text(
          '"${item.title}" akan dihapus dari daftar stok aktif. Reservasi '
          'yang sudah masuk tetap berlaku dan dapat diselesaikan dengan PIN.',
        ),
        actions: [
          TextButton(
            onPressed: () => dialogContext.safePop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => dialogContext.safePop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final ok = await ref
        .read(listingNotifierProvider.notifier)
        .deleteListing(item.id);
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showInfo('Stok "${item.title}" dihapus.');
    } else {
      final err = ref.read(listingNotifierProvider).failure;
      if (err != null) snack.showError(err.message);
    }
  }
}

List<SurplusListing> _filterAndSort(
  List<SurplusListing> source, {
  required String query,
  required FeedSortOption sort,
}) {
  final q = query.trim().toLowerCase();
  final filtered = q.isEmpty
      ? List<SurplusListing>.of(source)
      : source
            .where(
              (item) =>
                  item.title.toLowerCase().contains(q) ||
                  item.partnerName.toLowerCase().contains(q) ||
                  (item.address?.toLowerCase().contains(q) ?? false),
            )
            .toList();

  switch (sort) {
    case FeedSortOption.newest:
      break;
    case FeedSortOption.expiringSoon:
      filtered.sort((a, b) => a.pickupWindow.end.compareTo(b.pickupWindow.end));
    case FeedSortOption.lowestPrice:
      filtered.sort((a, b) => a.discountedPrice.compareTo(b.discountedPrice));
    case FeedSortOption.biggestDiscount:
      filtered.sort((a, b) => b.discountPercent.compareTo(a.discountPercent));
  }
  return filtered;
}
