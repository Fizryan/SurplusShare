import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/shell/app_shell.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/app_empty_state.dart';
import 'package:surplus_share/core/shared/widgets/app_error_banner.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/extensions/scroll_controller_extensions.dart';
import 'package:surplus_share/features/listing/domain/policy/listing_access_policy.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/listing/presentation/widgets/listing_card.dart';
import 'package:surplus_share/features/location/domain/models/location_failure.dart';
import 'package:surplus_share/features/location/domain/policy/radius_notification_policy.dart';
import 'package:surplus_share/features/location/presentation/provider/location_provider.dart';
import 'package:surplus_share/features/location/presentation/widgets/nearby_map_card.dart';
import 'package:surplus_share/features/reservation/presentation/helpers/reservation_action_helper.dart';

class ExploreScreen extends ConsumerStatefulWidget {
  const new({this.enableNetworkTiles = true, super.key});

  final bool enableNetworkTiles;

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final _scrollController = ScrollController();
  double? _draggingRadiusKm;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<({int branchIndex, int count})>(tabReselectProvider, (_, next) {
      if (next.branchIndex == 1) _scrollController.scrollToTop();
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final currentLocation = ref.watch(
      locationNotifierProvider.select((s) => s.currentLocation),
    );
    final radiusKm = ref.watch(
      locationNotifierProvider.select((s) => s.radiusKm),
    );
    final isLocating = ref.watch(
      locationNotifierProvider.select((s) => s.isLocating),
    );
    final failure = ref.watch(
      locationNotifierProvider.select((s) => s.failure),
    );
    final notificationCount = ref.watch(
      locationNotifierProvider.select((s) => s.recentNotifications.length),
    );
    final nearby = ref.watch(nearbyListingsProvider);
    final permissions = ref.watch(currentPermissionProvider);
    final currentUserId = ref.watch(currentUserIdProvider);
    final locNotifier = ref.read(locationNotifierProvider.notifier);

    final effectiveRadiusKm = _draggingRadiusKm ?? radiusKm;
    final radiusLabel = '${effectiveRadiusKm.toStringAsFixed(1)} km';

    final isLoadingListings = ref.watch(
      listingNotifierProvider.select((s) => s.isLoading),
    );
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        title: const Text('Sekitar Anda'),
        actions: [
          IconButton(
            key: const Key('explore_refresh_button'),
            tooltip: 'Muat ulang sekitar',
            onPressed: isLoadingListings
                ? null
                : () =>
                      ref.read(listingNotifierProvider.notifier).loadListings(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            key: const Key('explore_notifications_button'),
            tooltip: 'Notifikasi Radius Real-Time',
            onPressed: () => _showNotificationsSheet(context),
            icon: Badge(
              isLabelVisible: notificationCount > 0,
              label: Text('$notificationCount'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          IconButton(
            key: const Key('explore_refresh_gps_button'),
            tooltip: 'Perbarui GPS',
            onPressed: isLocating ? null : locNotifier.refreshLocation,
            icon: isLocating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: RefreshIndicator(
            key: const Key('explore_refresh_indicator'),
            onRefresh: () =>
                ref.read(listingNotifierProvider.notifier).loadListings(),
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.lg,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (failure != null) ...[
                          AppErrorBanner(
                            message: failure.message,
                            onRetry: switch (failure) {
                              LocationServiceDisabledFailure() =>
                                locNotifier.openLocationSettings,
                              LocationPermissionDeniedForeverFailure() =>
                                locNotifier.openAppSettings,
                              _ =>
                                isLocating ? null : locNotifier.refreshLocation,
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        if (currentLocation != null) ...[
                          NearbyMapCard(
                            userLocation: currentLocation,
                            radiusKm: effectiveRadiusKm,
                            nearbyListings: nearby,
                            enableNetworkTiles: widget.enableNetworkTiles,
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ] else
                          AppSurfaceCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.location_off_outlined,
                                      color: colorScheme.primary,
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Expanded(
                                      child: Text(
                                        'Aktifkan GPS untuk melihat peta dan '
                                        'stok surplus terdekat dalam radius '
                                        '1–3 km.',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.md),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: FilledButton.icon(
                                    onPressed: isLocating
                                        ? null
                                        : locNotifier.refreshLocation,
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size(0, 40),
                                    ),
                                    icon: const Icon(
                                      Icons.my_location_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Cari GPS'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: AppSpacing.md),
                        AppSurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg,
                            vertical: AppSpacing.md,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Radius Pencarian & Notifikasi',
                                      style: textTheme.labelLarge?.copyWith(
                                        color: colorScheme.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    radiusLabel,
                                    style: textTheme.labelLarge?.copyWith(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              Slider(
                                key: const Key('explore_radius_slider'),
                                value: effectiveRadiusKm,
                                min: RadiusNotificationPolicy.minRadiusKm,
                                max: RadiusNotificationPolicy.maxRadiusKm,
                                divisions: 4,
                                label: radiusLabel,
                                onChanged: (v) =>
                                    setState(() => _draggingRadiusKm = v),
                                onChangeEnd: (v) {
                                  setState(() => _draggingRadiusKm = null);
                                  unawaited(
                                    locNotifier.setNotificationRadius(v),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                      ],
                    ),
                  ),
                ),
                if (nearby.isEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: AppEmptyState(
                        icon: Icons.explore_outlined,
                        title: 'Belum Ada Toko di Radius Ini',
                        subtitle:
                            'Perbesar radius hingga 3 km atau perbarui GPS '
                            'untuk mendeteksi toko surplus di sekitar Anda.',
                        action: OutlinedButton.icon(
                          onPressed: isLocating
                              ? null
                              : locNotifier.refreshLocation,
                          icon: const Icon(Icons.my_location_rounded, size: 18),
                          label: const Text('Perbarui GPS'),
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    sliver: SliverList.separated(
                      itemCount: nearby.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, index) {
                        final entry = nearby[index];
                        return ListingCard(
                          listing: entry.listing,
                          distanceLabel: entry.formattedDistance,
                          isFavoritePartner: entry.isFavoritePartner,
                          onToggleFavorite: () => locNotifier
                              .toggleFavoritePartner(entry.listing.partnerId),
                          onAction:
                              ListingAccessPolicy.canClaimChannel(
                                entry.listing,
                                permissions,
                                currentUserId: currentUserId,
                              )
                              ? () =>
                                    showBookListingSheet(context, entry.listing)
                              : null,
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showNotificationsSheet(BuildContext context) {
    final events = ref.read(locationNotifierProvider).recentNotifications;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    unawaited(
      showAppBottomSheet<void>(
        context: context,
        builder: (_) => AppBottomSheetScaffold(
          title: 'Notifikasi Stok Surplus Terdekat',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (events.isEmpty)
                Text(
                  'Belum ada notifikasi baru. Notifikasi otomatis muncul saat '
                  'mitra favorit atau mitra dalam radius mengunggah stok.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                )
              else
                for (final e in events.take(5))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.notifications_active_outlined,
                      color: colorScheme.primary,
                    ),
                    title: Text(e.title),
                    subtitle: Text(e.body),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
