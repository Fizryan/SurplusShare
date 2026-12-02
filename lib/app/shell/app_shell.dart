import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/notification/fcm_notification_service.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_brand_logo.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/admin/presentation/provider/admin_user_provider.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/distribution/presentation/provider/distribution_provider.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/location/domain/policy/pickup_reminder_policy.dart';
import 'package:surplus_share/features/location/presentation/provider/location_provider.dart';
import 'package:surplus_share/features/location/presentation/provider/pinned_location_provider.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';
import 'package:surplus_share/features/reservation/presentation/provider/reservation_provider.dart';

final tabReselectProvider =
    NotifierProvider<TabReselectNotifier, ({int branchIndex, int count})>(
      TabReselectNotifier.new,
    );

class TabReselectNotifier extends Notifier<({int branchIndex, int count})> {
  @override
  ({int branchIndex, int count}) build() => (branchIndex: -1, count: 0);

  void reselect(int branchIndex) {
    state = (branchIndex: branchIndex, count: state.count + 1);
  }
}

class AppShell extends ConsumerStatefulWidget {
  const new({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  static const Duration _autoRefreshInterval = Duration(seconds: 25);

  final Set<String> _remindedReservationIds = {};
  Timer? _reminderTimer;
  Timer? _autoRefreshTimer;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  bool _isAutoRefreshing = false;

  bool get _isTestEnv =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      Future.microtask(() async {
        if (!mounted) return;
        final permissions = ref.read(currentPermissionProvider);
        final role = ref.read(currentClaimsProvider)?.role;
        final isPartner = permissions.contains(Permission.validatePickupPin);
        final needsFixedLocation =
            role == AppRole.donorPartner ||
            role == AppRole.verifiedRecipient ||
            role == AppRole.admin;
        final needsDistribution =
            role == AppRole.volunteer ||
            role == AppRole.donorPartner ||
            role == AppRole.verifiedRecipient ||
            role == AppRole.admin;
        await Future.wait([
          ref.read(fcmNotificationServiceProvider).initializeAndSyncToken(),
          ref.read(listingNotifierProvider.notifier).loadListings(),
          ref.read(kycNotifierProvider.notifier).loadMyKyc(),
          ref.read(locationNotifierProvider.notifier).syncFavoritesFromServer(),
          if (needsFixedLocation)
            ref.read(pinnedLocationNotifierProvider.notifier).loadMyLocation(),
          if (isPartner || role == AppRole.admin)
            ref
                .read(pinnedLocationNotifierProvider.notifier)
                .loadVerifiedRecipients(),
          if (role == AppRole.admin) ...[
            ref.read(kycNotifierProvider.notifier).loadPendingApplications(),
            ref.read(adminUserNotifierProvider.notifier).loadUsers(),
          ],
          if (needsDistribution)
            ref.read(distributionNotifierProvider.notifier).loadTasks(),
          if (isPartner)
            ref
                .read(reservationNotifierProvider.notifier)
                .loadPartnerReservations()
          else
            ref.read(reservationNotifierProvider.notifier).loadMyReservations(),
        ]);
        if (!mounted) return;
        _checkPickupReminders();
        _reminderTimer = Timer.periodic(
          const Duration(minutes: 1),
          (_) => _checkPickupReminders(),
        );
        if (!_isTestEnv) {
          _autoRefreshTimer = Timer.periodic(
            _autoRefreshInterval,
            (_) => unawaited(_runAutoRefresh()),
          );
        }
      }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasBackground = _lifecycleState != AppLifecycleState.resumed;
    _lifecycleState = state;
    if (wasBackground && state == AppLifecycleState.resumed && !_isTestEnv) {
      unawaited(_runAutoRefresh());
    }
  }

  Future<void> _runAutoRefresh() async {
    if (!mounted ||
        _isAutoRefreshing ||
        _lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (ref.read(currentUserIdProvider) == null) return;
    _isAutoRefreshing = true;
    try {
      final permissions = ref.read(currentPermissionProvider);
      final role = ref.read(currentClaimsProvider)?.role;
      final isPartner = permissions.contains(Permission.validatePickupPin);
      final needsDistribution =
          role == AppRole.volunteer ||
          role == AppRole.donorPartner ||
          role == AppRole.verifiedRecipient ||
          role == AppRole.admin;
      await Future.wait([
        if (!ref.read(listingNotifierProvider).isLoading)
          ref.read(listingNotifierProvider.notifier).loadListings(),
        if (needsDistribution &&
            !ref.read(distributionNotifierProvider).isLoading)
          ref.read(distributionNotifierProvider.notifier).loadTasks(),
        if (!ref.read(reservationNotifierProvider).isLoading && isPartner) ...[
          ref
              .read(reservationNotifierProvider.notifier)
              .loadPartnerReservations(),
          ref
              .read(reservationNotifierProvider.notifier)
              .cancelExpiredPendingPayments(),
        ],
        if (!ref.read(reservationNotifierProvider).isLoading && !isPartner)
          ref.read(reservationNotifierProvider.notifier).loadMyReservations(),
        if (role == AppRole.admin && !ref.read(kycNotifierProvider).isLoading)
          ref.read(kycNotifierProvider.notifier).loadPendingApplications(),
        if (role != AppRole.admin &&
            !ref.read(kycNotifierProvider).isLoading &&
            (role == AppRole.consumer ||
                (ref.read(kycNotifierProvider).application?.isPending ??
                    false)))
          ref.read(kycNotifierProvider.notifier).loadMyKyc(silent: true),
      ]);
      if (mounted) _checkPickupReminders();
    } on Object {
      // Background auto-refresh must fail silently without disrupting UX.
    } finally {
      _isAutoRefreshing = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reminderTimer?.cancel();
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  void _checkPickupReminders() {
    if (!mounted) return;
    final userId = ref.read(currentUserIdProvider);
    final reservations = ref.read(reservationNotifierProvider).items;
    final now = ref.read(clockProvider)();
    final due = PickupReminderPolicy.findDueReminders(
      reservations: reservations,
      currentUserId: userId,
      now: now,
      alreadyRemindedIds: _remindedReservationIds,
    );
    if (due.isEmpty) return;
    for (final event in due) {
      _remindedReservationIds.add(event.reservationId);
    }
    final extra = due.length > 1 ? ' (+${due.length - 1} lainnya)' : '';
    ref
        .read(snackbarServiceProvider)
        .showInfo('${due.first.title}$extra: ${due.first.body}');
  }

  void _onSelect(int index) {
    final isReselect = index == widget.navigationShell.currentIndex;
    widget.navigationShell.goBranch(index, initialLocation: isReselect);
    if (isReselect) {
      ref.read(tabReselectProvider.notifier).reselect(index);
    }
  }

  Future<void> _hydrateRoleData(AppRole nextRole) async {
    if (!mounted) return;
    final isPartner =
        nextRole == AppRole.donorPartner || nextRole == AppRole.admin;
    final needsFixedLocation =
        nextRole == AppRole.donorPartner ||
        nextRole == AppRole.verifiedRecipient ||
        nextRole == AppRole.admin;
    final needsDistribution =
        nextRole == AppRole.volunteer ||
        nextRole == AppRole.donorPartner ||
        nextRole == AppRole.verifiedRecipient ||
        nextRole == AppRole.admin;
    await Future.wait([
      ref.read(listingNotifierProvider.notifier).loadListings(),
      if (needsFixedLocation)
        ref.read(pinnedLocationNotifierProvider.notifier).loadMyLocation(),
      if (isPartner)
        ref
            .read(pinnedLocationNotifierProvider.notifier)
            .loadVerifiedRecipients(),
      if (nextRole == AppRole.admin) ...[
        ref.read(kycNotifierProvider.notifier).loadPendingApplications(),
        ref.read(adminUserNotifierProvider.notifier).loadUsers(),
      ],
      if (needsDistribution)
        ref.read(distributionNotifierProvider.notifier).loadTasks(),
      if (isPartner)
        ref.read(reservationNotifierProvider.notifier).loadPartnerReservations()
      else
        ref.read(reservationNotifierProvider.notifier).loadMyReservations(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen<String?>(currentUserIdProvider, (_, _) {
        _remindedReservationIds.clear();
      })
      ..listen<AppRole?>(currentClaimsProvider.select((c) => c?.role), (
        prev,
        next,
      ) {
        if (prev == null || next == null || prev == next) return;
        unawaited(_hydrateRoleData(next));
        final snack = ref.read(snackbarServiceProvider);
        if (next == AppRole.consumer) {
          snack.showInfo(
            'Peran akun Anda diperbarui menjadi '
            '${AppFormatters.roleLabel(next)}.',
          );
        } else {
          snack.showSuccess(
            'Selamat! Verifikasi disetujui. Akun Anda kini aktif sebagai '
            '${AppFormatters.roleLabel(next)}.',
          );
        }
      });

    final colorScheme = Theme.of(context).colorScheme;
    final currentIndex = widget.navigationShell.currentIndex;
    final role = ref.watch(currentClaimsProvider.select((c) => c?.role));
    final isVolunteer = role == AppRole.volunteer;
    final now = ref.watch(clockProvider)();

    final activityBadgeCount = isVolunteer
        ? ref.watch(
            distributionNotifierProvider.select(
              (s) => s.tasks
                  .where((t) => t.status == DistributionStatus.open)
                  .length,
            ),
          )
        : ref.watch(
            reservationNotifierProvider.select(
              (s) => s.items.where((r) {
                final effective = r.effectiveStatus(now: now);
                return effective == ReservationStatus.pendingPayment ||
                    effective == ReservationStatus.confirmed;
              }).length,
            ),
          );

    final thirdTabLabel = isVolunteer ? 'Distribusi' : 'Reservasi';
    final thirdTabIcon = Badge(
      isLabelVisible: activityBadgeCount > 0,
      label: Text('$activityBadgeCount'),
      child: Icon(
        isVolunteer
            ? Icons.local_shipping_outlined
            : Icons.receipt_long_outlined,
      ),
    );
    final thirdTabSelectedIcon = Badge(
      isLabelVisible: activityBadgeCount > 0,
      label: Text('$activityBadgeCount'),
      child: Icon(
        isVolunteer ? Icons.local_shipping_rounded : Icons.receipt_long_rounded,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= AppBreakpoints.tabletMax;

        if (useRail) {
          return Scaffold(
            backgroundColor: colorScheme.surface,
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: currentIndex,
                  onDestinationSelected: _onSelect,
                  labelType: NavigationRailLabelType.all,
                  backgroundColor: colorScheme.surfaceContainerLow,
                  leading: const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: AppBrandLogo(size: 36),
                  ),
                  destinations: [
                    const NavigationRailDestination(
                      icon: Icon(Icons.storefront_outlined),
                      selectedIcon: Icon(Icons.storefront_rounded),
                      label: Text('Beranda'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.explore_outlined),
                      selectedIcon: Icon(Icons.explore_rounded),
                      label: Text('Sekitar'),
                    ),
                    NavigationRailDestination(
                      icon: thirdTabIcon,
                      selectedIcon: thirdTabSelectedIcon,
                      label: Text(thirdTabLabel),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.eco_outlined),
                      selectedIcon: Icon(Icons.eco_rounded),
                      label: Text('Dampak'),
                    ),
                  ],
                ),
                VerticalDivider(
                  width: 1,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
                Expanded(child: widget.navigationShell),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: colorScheme.surface,
          body: widget.navigationShell,
          bottomNavigationBar: NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: _onSelect,
            backgroundColor: colorScheme.surfaceContainerLow,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.storefront_outlined),
                selectedIcon: Icon(Icons.storefront_rounded),
                label: 'Beranda',
              ),
              const NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore_rounded),
                label: 'Sekitar',
              ),
              NavigationDestination(
                icon: thirdTabIcon,
                selectedIcon: thirdTabSelectedIcon,
                label: thirdTabLabel,
              ),
              const NavigationDestination(
                icon: Icon(Icons.eco_outlined),
                selectedIcon: Icon(Icons.eco_rounded),
                label: 'Dampak',
              ),
            ],
          ),
        );
      },
    );
  }
}
