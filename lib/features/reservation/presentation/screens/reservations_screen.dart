import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_enum.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/app/shell/app_shell.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission.dart';
import 'package:surplus_share/core/permission/permission_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/app_empty_state.dart';
import 'package:surplus_share/core/shared/widgets/app_error_banner.dart';
import 'package:surplus_share/core/shared/widgets/app_skeleton_card.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/extensions/scroll_controller_extensions.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/distribution/presentation/provider/distribution_provider.dart';
import 'package:surplus_share/features/distribution/presentation/widgets/distribution_pin_sheet.dart';
import 'package:surplus_share/features/distribution/presentation/widgets/distribution_task_card.dart';
import 'package:surplus_share/features/feedback/domain/models/food_safety_feedback.dart';
import 'package:surplus_share/features/feedback/presentation/provider/feedback_provider.dart';
import 'package:surplus_share/features/feedback/presentation/widgets/submit_feedback_sheet.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';
import 'package:surplus_share/features/reservation/domain/policy/reservation_policy.dart';
import 'package:surplus_share/features/reservation/presentation/provider/reservation_provider.dart';
import 'package:surplus_share/features/reservation/presentation/screens/xendit_checkout_screen.dart';
import 'package:surplus_share/features/reservation/presentation/widgets/pin_validation_sheet.dart';
import 'package:surplus_share/features/reservation/presentation/widgets/reservation_card.dart';

enum _ReservationView { incoming, mine, distribution }

enum _VolunteerView { available, mine }

enum _ActivityStatusFilter { all, active, history }

class ReservationsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends ConsumerState<ReservationsScreen> {
  final _distributionScrollController = ScrollController();
  final _reservationScrollController = ScrollController();
  final _searchController = TextEditingController();
  bool _showSearch = false;
  String _searchQuery = '';
  _ReservationView _view = _ReservationView.incoming;
  _VolunteerView _volunteerView = _VolunteerView.available;
  _ActivityStatusFilter _statusFilter = _ActivityStatusFilter.all;

  @override
  void dispose() {
    _distributionScrollController.dispose();
    _reservationScrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _scrollToTop({required bool showDistribution}) {
    (showDistribution
            ? _distributionScrollController
            : _reservationScrollController)
        .scrollToTop();
  }

  static bool _isActiveDistribution(DistributionStatus status) =>
      status == DistributionStatus.open ||
      status == DistributionStatus.accepted ||
      status == DistributionStatus.pickedUp;

  static bool _isActiveReservation(ReservationStatus status) =>
      status == ReservationStatus.pendingPayment ||
      status == ReservationStatus.confirmed;

  Future<void> _refresh({
    required bool isPartner,
    required bool isVolunteer,
    required _ReservationView activeView,
  }) {
    if (isVolunteer || activeView == _ReservationView.distribution) {
      return ref.read(distributionNotifierProvider.notifier).loadTasks();
    }
    final notifier = ref.read(reservationNotifierProvider.notifier);
    if (isPartner && activeView == _ReservationView.incoming) {
      return notifier.loadPartnerReservations();
    }
    return notifier.loadMyReservations();
  }

  Future<void> _showFilterSheet({
    required BuildContext context,
    required bool isVolunteer,
    required _ReservationView activeView,
    required AppRole role,
    required String? userId,
  }) async {
    await showAppBottomSheet<void>(
      context: context,
      builder: (_) => _ReservationsFilterSheet(
        isVolunteer: isVolunteer,
        activeView: activeView,
        volunteerView: _volunteerView,
        role: role,
        userId: userId,
        initialStatusFilter: _statusFilter,
        onStatusFilterChanged: (next) => setState(() => _statusFilter = next),
        onReset: () =>
            setState(() => _statusFilter = _ActivityStatusFilter.all),
      ),
    );
  }

  Future<void> _confirmPayment(String reservationId) async {
    final config = ref.read(apiConfigProvider);
    final notifier = ref.read(reservationNotifierProvider.notifier);
    final snack = ref.read(snackbarServiceProvider);

    if (config.isDemoMode) {
      final ok = await notifier.confirmPayment(reservationId);
      if (!mounted) return;
      if (ok) {
        snack.showSuccess('Pembayaran dikonfirmasi! PIN siap digunakan.');
      } else {
        final err = ref.read(reservationNotifierProvider).failure;
        snack.showError(err?.message ?? 'Gagal mengonfirmasi pembayaran.');
      }
      return;
    }

    final session = await notifier.createPaymentSession(reservationId);
    if (!mounted) return;
    if (session == null) {
      final err = ref.read(reservationNotifierProvider).failure;
      snack.showError(err?.message ?? 'Gagal membuat sesi pembayaran Xendit.');
      return;
    }

    final baseUri = Uri.tryParse(config.baseUrl.trim());
    final returnUrlBase = baseUri != null && baseUri.hasAuthority
        ? '${baseUri.scheme}://${baseUri.authority}/payments'
        : '';

    final outcome = await context.push<XenditCheckoutOutcome>(
      RouteEnum.xenditCheckout.path,
      extra: XenditCheckoutArgs(
        paymentUrl: session.checkoutUrl,
        returnUrlBase: returnUrlBase,
      ),
    );
    if (!mounted) return;

    if (outcome == XenditCheckoutOutcome.returnedCancel) {
      snack.showInfo('Pembayaran dibatalkan.');
      return;
    }

    final attempts = outcome == XenditCheckoutOutcome.returnedSuccess ? 10 : 1;
    final confirmed = await notifier.pollUntilConfirmed(
      reservationId,
      maxAttempts: attempts,
    );
    if (!mounted) return;
    if (confirmed) {
      snack.showSuccess('Pembayaran berhasil! PIN pengambilan siap digunakan.');
    } else if (outcome == XenditCheckoutOutcome.returnedSuccess) {
      final err = ref.read(reservationNotifierProvider).failure;
      snack.showInfo(
        err?.message ??
            'Menunggu konfirmasi pembayaran dari Xendit. Tarik untuk refresh.',
      );
    }
  }

  Future<void> _handlePaymentTimeout(String orderCode) async {
    final cancelled = await ref
        .read(reservationNotifierProvider.notifier)
        .cancelExpiredPendingPayments();
    if (!mounted || cancelled <= 0) return;
    ref
        .read(snackbarServiceProvider)
        .showInfo(
          'Reservasi #$orderCode otomatis dibatalkan karena melewati batas '
          'pembayaran 15 menit.',
        );
  }

  Future<void> _confirmAndCancel(String reservationId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Batalkan Reservasi?'),
        content: const Text(
          'Stok makanan akan dilepas kembali untuk pengguna lain.',
        ),
        actions: [
          TextButton(
            onPressed: () => dialogContext.safePop(false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => dialogContext.safePop(true),
            child: const Text('Ya, Batalkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final ok = await ref
        .read(reservationNotifierProvider.notifier)
        .cancelReservation(reservationId);
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showInfo('Reservasi dibatalkan.');
    } else {
      snack.showError(
        ref.read(reservationNotifierProvider).failure?.message ??
            'Gagal membatalkan reservasi.',
      );
    }
  }

  Future<void> _runDistributionAction(
    Future<bool> Function() action,
    String successMessage,
  ) async {
    final ok = await action();
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showSuccess(successMessage);
    } else {
      snack.showError(
        ref.read(distributionNotifierProvider).failure?.message ??
            'Gagal memperbarui status distribusi.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final permissions = ref.watch(currentPermissionProvider);
    final claimsInfo = ref.watch(
      currentClaimsProvider.select((c) => (subject: c?.subject, role: c?.role)),
    );
    final role = claimsInfo.role ?? AppRole.consumer;
    final isVolunteer = role == AppRole.volunteer;
    final isPartner = permissions.contains(Permission.validatePickupPin);
    final isRecipient = role == AppRole.verifiedRecipient;

    final activeView = isPartner
        ? _view
        : (isRecipient && _view == _ReservationView.distribution)
        ? _ReservationView.distribution
        : _ReservationView.mine;

    final showDistribution =
        isVolunteer || activeView == _ReservationView.distribution;

    ref.listen<({int branchIndex, int count})>(tabReselectProvider, (_, next) {
      if (next.branchIndex == 2) {
        _scrollToTop(showDistribution: showDistribution);
      }
    });

    final isLoading = showDistribution
        ? ref.watch(distributionNotifierProvider.select((s) => s.isLoading))
        : ref.watch(reservationNotifierProvider.select((s) => s.isLoading));
    final failureMessage = showDistribution
        ? ref.watch(
            distributionNotifierProvider.select((s) => s.failure?.message),
          )
        : ref.watch(
            reservationNotifierProvider.select((s) => s.failure?.message),
          );
    final feedbackItems = ref.watch(
      feedbackNotifierProvider.select((s) => s.items),
    );
    final query = _searchQuery.trim().toLowerCase();

    var visibleTasks = const <DistributionTask>[];
    var visibleReservations = const <Reservation>[];

    if (showDistribution) {
      final allTasks = ref.watch(
        distributionNotifierProvider.select((s) => s.tasks),
      );
      final roleTasks = _filterTasks(
        allTasks,
        role: role,
        userId: claimsInfo.subject,
        volunteerView: _volunteerView,
      );
      final statusFilteredTasks = <DistributionTask>[];
      for (final task in roleTasks) {
        final isActive = _isActiveDistribution(task.status);
        final matchesFilter = switch (_statusFilter) {
          _ActivityStatusFilter.all => true,
          _ActivityStatusFilter.active => isActive,
          _ActivityStatusFilter.history => !isActive,
        };
        if (matchesFilter) statusFilteredTasks.add(task);
      }
      visibleTasks = query.isEmpty
          ? statusFilteredTasks
          : statusFilteredTasks
                .where(
                  (t) =>
                      t.orderCode.toLowerCase().contains(query) ||
                      t.listingTitle.toLowerCase().contains(query) ||
                      t.partnerName.toLowerCase().contains(query) ||
                      t.recipientName.toLowerCase().contains(query),
                )
                .toList(growable: false);
    } else {
      final items = ref.watch(
        reservationNotifierProvider.select(
          (s) => activeView == _ReservationView.incoming
              ? s.partnerItems
              : s.myItems,
        ),
      );
      final now = ref.watch(clockProvider)();
      final statusFilteredReservations = <Reservation>[];
      for (final item in items) {
        final isActive = _isActiveReservation(item.effectiveStatus(now: now));
        final matchesFilter = switch (_statusFilter) {
          _ActivityStatusFilter.all => true,
          _ActivityStatusFilter.active => isActive,
          _ActivityStatusFilter.history => !isActive,
        };
        if (matchesFilter) statusFilteredReservations.add(item);
      }
      visibleReservations = query.isEmpty
          ? statusFilteredReservations
          : statusFilteredReservations
                .where(
                  (r) =>
                      r.orderCode.toLowerCase().contains(query) ||
                      r.listingTitle.toLowerCase().contains(query),
                )
                .toList(growable: false);
    }
    final activeFilterCount = _statusFilter != _ActivityStatusFilter.all
        ? 1
        : 0;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        title: Text(isVolunteer ? 'Distribusi Relawan' : 'Reservasi & PIN'),
        actions: [
          IconButton(
            key: const Key('reservations_refresh_button'),
            tooltip: 'Muat ulang',
            onPressed: isLoading
                ? null
                : () => _refresh(
                    isPartner: isPartner,
                    isVolunteer: isVolunteer,
                    activeView: activeView,
                  ),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            key: const Key('reservations_search_toggle_button'),
            tooltip: _showSearch ? 'Tutup pencarian' : 'Cari reservasi',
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
            key: const Key('reservations_filter_button'),
            tooltip: 'Filter Status',
            onPressed: () => _showFilterSheet(
              context: context,
              isVolunteer: isVolunteer,
              activeView: activeView,
              role: role,
              userId: claimsInfo.subject,
            ),
            icon: Badge(
              isLabelVisible: activeFilterCount > 0,
              label: Text('$activeFilterCount'),
              child: const Icon(Icons.tune_rounded),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            children: [
              if (failureMessage != null &&
                  (showDistribution
                      ? visibleTasks.isEmpty
                      : visibleReservations.isEmpty))
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    0,
                  ),
                  child: AppErrorBanner(
                    message: failureMessage,
                    onRetry: () => _refresh(
                      isPartner: isPartner,
                      isVolunteer: isVolunteer,
                      activeView: activeView,
                    ),
                  ),
                ),
              if (isVolunteer || isPartner || isRecipient)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.xs,
                    AppSpacing.lg,
                    0,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: isVolunteer
                        ? SegmentedButton<_VolunteerView>(
                            key: const Key('volunteer_view_segmented'),
                            segments: const [
                              ButtonSegment(
                                value: _VolunteerView.available,
                                label: Text('Tugas Tersedia'),
                                icon: Icon(
                                  Icons.local_shipping_outlined,
                                  size: 18,
                                ),
                              ),
                              ButtonSegment(
                                value: _VolunteerView.mine,
                                label: Text('Tugas Saya'),
                                icon: Icon(
                                  Icons.assignment_turned_in_outlined,
                                  size: 18,
                                ),
                              ),
                            ],
                            selected: {_volunteerView},
                            onSelectionChanged: (selected) {
                              setState(() => _volunteerView = selected.first);
                              unawaited(
                                ref
                                    .read(distributionNotifierProvider.notifier)
                                    .loadTasks(),
                              );
                            },
                          )
                        : isPartner
                        ? SegmentedButton<_ReservationView>(
                            key: const Key('reservations_view_segmented'),
                            segments: const [
                              ButtonSegment(
                                value: _ReservationView.incoming,
                                label: Text('Masuk'),
                                icon: Icon(Icons.storefront_outlined, size: 18),
                              ),
                              ButtonSegment(
                                value: _ReservationView.distribution,
                                label: Text('Distribusi'),
                                icon: Icon(
                                  Icons.local_shipping_outlined,
                                  size: 18,
                                ),
                              ),
                              ButtonSegment(
                                value: _ReservationView.mine,
                                label: Text('Saya'),
                                icon: Icon(
                                  Icons.receipt_long_outlined,
                                  size: 18,
                                ),
                              ),
                            ],
                            selected: {activeView},
                            onSelectionChanged: (selected) {
                              final next = selected.first;
                              setState(() => _view = next);
                              unawaited(
                                _refresh(
                                  isPartner: isPartner,
                                  isVolunteer: isVolunteer,
                                  activeView: next,
                                ),
                              );
                            },
                          )
                        : SegmentedButton<_ReservationView>(
                            key: const Key('recipient_view_segmented'),
                            segments: const [
                              ButtonSegment(
                                value: _ReservationView.mine,
                                label: Text('Reservasi Saya'),
                                icon: Icon(
                                  Icons.receipt_long_outlined,
                                  size: 18,
                                ),
                              ),
                              ButtonSegment(
                                value: _ReservationView.distribution,
                                label: Text('Antar Relawan'),
                                icon: Icon(
                                  Icons.local_shipping_outlined,
                                  size: 18,
                                ),
                              ),
                            ],
                            selected: {activeView},
                            onSelectionChanged: (selected) {
                              final next = selected.first;
                              setState(() => _view = next);
                              unawaited(
                                _refresh(
                                  isPartner: isPartner,
                                  isVolunteer: isVolunteer,
                                  activeView: next,
                                ),
                              );
                            },
                          ),
                  ),
                ),
              if (_statusFilter != _ActivityStatusFilter.all)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.xs,
                      AppSpacing.lg,
                      0,
                    ),
                    child: InputChip(
                      key: const Key('reservations_active_status_chip'),
                      label: Text(
                        _statusFilter == _ActivityStatusFilter.active
                            ? 'Status: Aktif'
                            : 'Status: Selesai',
                      ),
                      onDeleted: () => setState(
                        () => _statusFilter = _ActivityStatusFilter.all,
                      ),
                    ),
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
                    key: const Key('reservations_search_field'),
                    controller: _searchController,
                    autofocus: true,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: showDistribution
                          ? 'Cari kode #DIST / nama paket / toko...'
                          : 'Cari kode #SS / nama paket...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: query.isNotEmpty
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
              Expanded(
                child: showDistribution
                    ? _buildDistributionBody(
                        tasks: visibleTasks,
                        isLoading: isLoading,
                        isVolunteer: isVolunteer,
                        isPartner: isPartner,
                        role: role,
                        userId: claimsInfo.subject,
                        permissions: permissions,
                        feedbackItems: feedbackItems,
                      )
                    : _buildReservationsBody(
                        items: visibleReservations,
                        isLoading: isLoading,
                        isPartner: isPartner,
                        activeView: activeView,
                        claimsUserId: claimsInfo.subject,
                        role: role,
                        permissions: permissions,
                        feedbackItems: feedbackItems,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDistributionBody({
    required List<DistributionTask> tasks,
    required bool isLoading,
    required bool isVolunteer,
    required bool isPartner,
    required AppRole role,
    required String? userId,
    required Set<Permission> permissions,
    required List<FoodSafetyFeedback> feedbackItems,
  }) {
    final canActAsVolunteer = permissions.contains(
      Permission.manageDistribution,
    );
    final ratedTargetIds = userId == null
        ? const <String>{}
        : <String>{
            for (final f in feedbackItems)
              if (f.authorId == userId) f.targetId,
          };

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: isLoading && tasks.isEmpty
          ? ListView.separated(
              key: const ValueKey('distribution_skeleton'),
              padding: const EdgeInsets.all(AppSpacing.lg),
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
              itemBuilder: (_, _) => const AppSkeletonCard(),
            )
          : tasks.isEmpty
          ? RefreshIndicator(
              key: const ValueKey('distribution_empty_refresh'),
              onRefresh: () =>
                  ref.read(distributionNotifierProvider.notifier).loadTasks(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: 420,
                    child: AppEmptyState(
                      key: const ValueKey('distribution_empty'),
                      icon: Icons.local_shipping_outlined,
                      title:
                          isVolunteer &&
                              _volunteerView == _VolunteerView.available
                          ? 'Belum Ada Tugas Distribusi'
                          : 'Belum Ada Pengantaran Relawan',
                      subtitle: isVolunteer
                          ? 'Tugas distribusi dari mitra ke panti '
                                'terverifikasi akan muncul di sini.'
                          : 'Alokasikan porsi relawan saat unggah stok atau '
                                'pada listing aktif di Beranda.',
                    ),
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              key: const ValueKey('distribution_list'),
              onRefresh: () =>
                  ref.read(distributionNotifierProvider.notifier).loadTasks(),
              child: ListView.separated(
                controller: _distributionScrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppSpacing.lg),
                itemCount: tasks.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.md),
                itemBuilder: (context, index) {
                  final task = tasks[index];
                  final notifier = ref.read(
                    distributionNotifierProvider.notifier,
                  );
                  final isAssignedToMe =
                      userId != null && task.volunteerId == userId;
                  final isOwnerPartner =
                      isPartner && userId != null && task.partnerId == userId;
                  final isRecipientOwner =
                      userId != null && task.recipientId == userId;
                  final hasRated =
                      task.reviewId != null || ratedTargetIds.contains(task.id);

                  return DistributionTaskCard(
                    task: task,
                    isBusy: isLoading,
                    hasRated: hasRated,
                    onRate:
                        isRecipientOwner &&
                            (task.status == DistributionStatus.delivered ||
                                task.status == DistributionStatus.cancelled) &&
                            !hasRated
                        ? () => showAppBottomSheet<void>(
                            context: context,
                            builder: (_) => SubmitFeedbackSheet(
                              targetId: task.id,
                              orderCode: task.orderCode,
                              partnerId: task.partnerId,
                              partnerName: task.partnerName,
                              itemTitle: task.listingTitle,
                              source: ReviewSource.distribution,
                            ),
                          )
                        : null,
                    onOrderCodeCopied: () => ref
                        .read(snackbarServiceProvider)
                        .showInfo('Kode #${task.orderCode} disalin.'),
                    onAddressCopied: (_) => ref
                        .read(snackbarServiceProvider)
                        .showInfo('Alamat disalin ke clipboard.'),
                    onAccept:
                        canActAsVolunteer &&
                            task.status == DistributionStatus.open
                        ? () => _runDistributionAction(
                            () => notifier.acceptTask(task.id),
                            'Tugas distribusi #${task.orderCode} diambil. '
                            'Tunjukkan kode pesanan saat jemput di '
                            '${task.partnerName}.',
                          )
                        : null,
                    onClaimSelfPickup:
                        isRecipientOwner &&
                            task.status == DistributionStatus.open
                        ? () => _runDistributionAction(
                            () => notifier.claimSelfPickup(task.id),
                            'Diambil sendiri (#${task.orderCode}). Tunjukkan '
                            'kode pesanan ke kasir ${task.partnerName}.',
                          )
                        : null,
                    onCompleteSelfPickup:
                        isRecipientOwner &&
                            task.isSelfPickup &&
                            task.status == DistributionStatus.accepted
                        ? () => showAppBottomSheet<void>(
                            context: context,
                            builder: (_) => DistributionPinSheet(
                              taskId: task.id,
                              orderCode: task.orderCode,
                              listingTitle: task.listingTitle,
                              counterpartyName: task.partnerName,
                              mode: DistributionPinMode.selfPickup,
                            ),
                          )
                        : null,
                    onMarkPickedUp:
                        canActAsVolunteer &&
                            !task.isSelfPickup &&
                            isAssignedToMe &&
                            task.status == DistributionStatus.accepted
                        ? () => showAppBottomSheet<void>(
                            context: context,
                            builder: (_) => DistributionPinSheet(
                              taskId: task.id,
                              orderCode: task.orderCode,
                              listingTitle: task.listingTitle,
                              counterpartyName: task.partnerName,
                              mode: DistributionPinMode.pickup,
                            ),
                          )
                        : null,
                    onMarkDelivered:
                        canActAsVolunteer &&
                            !task.isSelfPickup &&
                            isAssignedToMe &&
                            task.status == DistributionStatus.pickedUp
                        ? () => showAppBottomSheet<void>(
                            context: context,
                            builder: (_) => DistributionPinSheet(
                              taskId: task.id,
                              orderCode: task.orderCode,
                              listingTitle: task.listingTitle,
                              counterpartyName: task.recipientName,
                              mode: DistributionPinMode.delivery,
                            ),
                          )
                        : null,
                    onCancel: isOwnerPartner && task.canCancel
                        ? () => _runDistributionAction(
                            () => notifier.cancelTask(task.id),
                            'Tugas distribusi dibatalkan & porsi dikembalikan.',
                          )
                        : null,
                  );
                },
              ),
            ),
    );
  }

  Widget _buildReservationsBody({
    required List<Reservation> items,
    required bool isLoading,
    required bool isPartner,
    required _ReservationView activeView,
    required String? claimsUserId,
    required AppRole role,
    required Set<Permission> permissions,
    required List<FoodSafetyFeedback> feedbackItems,
  }) {
    final ratedTargetIds = claimsUserId == null
        ? const <String>{}
        : <String>{
            for (final f in feedbackItems)
              if (f.authorId == claimsUserId) f.targetId,
          };
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: isLoading && items.isEmpty
          ? ListView.separated(
              key: const ValueKey('reservations_skeleton'),
              padding: const EdgeInsets.all(AppSpacing.lg),
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
              itemBuilder: (_, _) => const AppSkeletonCard(),
            )
          : items.isEmpty
          ? RefreshIndicator(
              key: const ValueKey('reservations_empty_refresh'),
              onRefresh: () => _refresh(
                isPartner: isPartner,
                isVolunteer: false,
                activeView: activeView,
              ),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: 420,
                    child: AppEmptyState(
                      key: const ValueKey('reservations_empty'),
                      icon: Icons.receipt_long_outlined,
                      title:
                          isPartner && activeView == _ReservationView.incoming
                          ? 'Belum Ada Pesanan Masuk'
                          : 'Belum Ada Reservasi',
                      subtitle:
                          isPartner && activeView == _ReservationView.incoming
                          ? 'Pesanan pelanggan untuk gerai Anda akan muncul '
                                'di sini untuk validasi PIN.'
                          : 'Pesan paket diskon atau klaim donasi di Beranda '
                                'untuk mendapatkan kode PIN.',
                    ),
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              key: const ValueKey('reservations_list'),
              onRefresh: () => _refresh(
                isPartner: isPartner,
                isVolunteer: false,
                activeView: activeView,
              ),
              child: ListView.separated(
                controller: _reservationScrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppSpacing.lg),
                itemCount: items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.md),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final now = ref.watch(clockProvider)();
                  final status = item.effectiveStatus(now: now);
                  final canValidate =
                      status == ReservationStatus.confirmed &&
                      ReservationPolicy.canValidateHandover(
                        item,
                        actorUserId: claimsUserId,
                        role: role,
                        permissions: permissions,
                      );

                  final hasRated =
                      item.reviewId != null || ratedTargetIds.contains(item.id);
                  final isCustomerOwner = item.customerId == claimsUserId;
                  final cancelledByPartner =
                      status == ReservationStatus.cancelled &&
                      item.cancelledById != null &&
                      item.cancelledById == item.partnerId;

                  return ReservationCard(
                    reservation: item,
                    now: now,
                    isBusy: isLoading,
                    showPickupPin: isCustomerOwner,
                    hasRated: hasRated,
                    onRate:
                        isCustomerOwner &&
                            (status == ReservationStatus.completed ||
                                cancelledByPartner) &&
                            !hasRated
                        ? () {
                            final listings = ref
                                .read(listingNotifierProvider)
                                .items;
                            var partnerName = 'Mitra Surplus Share';
                            for (final listing in listings) {
                              if (listing.id == item.listingId) {
                                partnerName = listing.partnerName;
                                break;
                              }
                            }
                            unawaited(
                              showAppBottomSheet<void>(
                                context: context,
                                builder: (_) => SubmitFeedbackSheet(
                                  targetId: item.id,
                                  orderCode: item.orderCode,
                                  partnerId: item.partnerId,
                                  partnerName: partnerName,
                                  itemTitle: item.listingTitle,
                                ),
                              ),
                            );
                          }
                        : null,
                    onPinCopied: () => ref
                        .read(snackbarServiceProvider)
                        .showInfo('Kode PIN disalin.'),
                    onOrderCodeCopied: () => ref
                        .read(snackbarServiceProvider)
                        .showInfo('Kode #${item.orderCode} disalin.'),
                    onConfirmPayment:
                        isCustomerOwner &&
                            status == ReservationStatus.pendingPayment
                        ? () => _confirmPayment(item.id)
                        : null,
                    onPaymentExpired:
                        isCustomerOwner &&
                            status == ReservationStatus.pendingPayment
                        ? () => unawaited(_handlePaymentTimeout(item.orderCode))
                        : null,
                    onCancel: item.canCancel(now: now)
                        ? () => _confirmAndCancel(item.id)
                        : null,
                    onValidatePin: canValidate
                        ? () => showAppBottomSheet<void>(
                            context: context,
                            builder: (_) => PinValidationSheet(
                              reservationId: item.id,
                              orderCode: item.orderCode,
                              listingTitle: item.listingTitle,
                            ),
                          )
                        : null,
                  );
                },
              ),
            ),
    );
  }
}

List<DistributionTask> _filterTasks(
  List<DistributionTask> tasks, {
  required AppRole role,
  required String? userId,
  required _VolunteerView volunteerView,
}) {
  if (role == AppRole.volunteer) {
    if (volunteerView == _VolunteerView.available) {
      return tasks
          .where((t) => t.status == DistributionStatus.open)
          .toList(growable: false);
    }
    return tasks
        .where((t) => userId != null && t.volunteerId == userId)
        .toList(growable: false);
  }
  if (role == AppRole.donorPartner) {
    return tasks
        .where((t) => userId != null && t.partnerId == userId)
        .toList(growable: false);
  }
  if (role == AppRole.verifiedRecipient) {
    return tasks
        .where((t) => userId != null && t.recipientId == userId)
        .toList(growable: false);
  }
  return tasks;
}

/// Reactive status filter bottom sheet for [ReservationsScreen].
/// Watches live reservation/distribution state so the `Aktif (N)` badge
/// stays accurate in real time.
class _ReservationsFilterSheet extends ConsumerStatefulWidget {
  const new({
    required this.isVolunteer,
    required this.activeView,
    required this.volunteerView,
    required this.role,
    required this.userId,
    required this.initialStatusFilter,
    required this.onStatusFilterChanged,
    required this.onReset,
  });

  final bool isVolunteer;
  final _ReservationView activeView;
  final _VolunteerView volunteerView;
  final AppRole role;
  final String? userId;
  final _ActivityStatusFilter initialStatusFilter;
  final ValueChanged<_ActivityStatusFilter> onStatusFilterChanged;
  final VoidCallback onReset;

  @override
  ConsumerState<_ReservationsFilterSheet> createState() =>
      _ReservationsFilterSheetState();
}

class _ReservationsFilterSheetState
    extends ConsumerState<_ReservationsFilterSheet> {
  late _ActivityStatusFilter _statusFilter = widget.initialStatusFilter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final hasCustomFilter = _statusFilter != _ActivityStatusFilter.all;

    final showDistribution =
        widget.isVolunteer ||
        widget.activeView == _ReservationView.distribution;
    final int activeCount;
    if (showDistribution) {
      final allTasks = ref.watch(
        distributionNotifierProvider.select((s) => s.tasks),
      );
      final roleTasks = _filterTasks(
        allTasks,
        role: widget.role,
        userId: widget.userId,
        volunteerView: widget.volunteerView,
      );
      activeCount = roleTasks
          .where(
            (t) => _ReservationsScreenState._isActiveDistribution(t.status),
          )
          .length;
    } else {
      final items = ref.watch(
        reservationNotifierProvider.select(
          (s) => widget.activeView == _ReservationView.incoming
              ? s.partnerItems
              : s.myItems,
        ),
      );
      final now = ref.watch(clockProvider)();
      activeCount = items
          .where(
            (r) => _ReservationsScreenState._isActiveReservation(
              r.effectiveStatus(now: now),
            ),
          )
          .length;
    }

    return AppBottomSheetScaffold(
      title: 'Filter Status',
      trailing: TextButton(
        key: const Key('reservations_filter_reset'),
        onPressed: hasCustomFilter
            ? () {
                setState(() => _statusFilter = _ActivityStatusFilter.all);
                widget.onReset();
              }
            : null,
        child: const Text('Reset'),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Status',
            style: textTheme.labelLarge?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              ChoiceChip(
                key: const Key('reservations_filter_all'),
                label: const Text('Semua'),
                selected: _statusFilter == _ActivityStatusFilter.all,
                onSelected: (_) {
                  setState(() => _statusFilter = _ActivityStatusFilter.all);
                  widget.onStatusFilterChanged(_ActivityStatusFilter.all);
                },
              ),
              ChoiceChip(
                key: const Key('reservations_filter_active'),
                label: Text('Aktif ($activeCount)'),
                selected: _statusFilter == _ActivityStatusFilter.active,
                onSelected: (_) {
                  setState(() => _statusFilter = _ActivityStatusFilter.active);
                  widget.onStatusFilterChanged(_ActivityStatusFilter.active);
                },
              ),
              ChoiceChip(
                key: const Key('reservations_filter_history'),
                label: const Text('Selesai'),
                selected: _statusFilter == _ActivityStatusFilter.history,
                onSelected: (_) {
                  setState(() => _statusFilter = _ActivityStatusFilter.history);
                  widget.onStatusFilterChanged(_ActivityStatusFilter.history);
                },
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          FilledButton(
            key: const Key('reservations_filter_apply'),
            onPressed: () => context.safePop(),
            child: const Text('Terapkan Filter'),
          ),
        ],
      ),
    );
  }
}
