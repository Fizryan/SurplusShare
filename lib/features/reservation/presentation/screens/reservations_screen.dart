import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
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
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  String _searchQuery = '';
  _ReservationView _view = _ReservationView.incoming;
  _VolunteerView _volunteerView = _VolunteerView.available;
  _ActivityStatusFilter _statusFilter = _ActivityStatusFilter.all;

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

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

    final outcome = await Navigator.of(context).push<XenditCheckoutOutcome>(
      MaterialPageRoute<XenditCheckoutOutcome>(
        builder: (_) => XenditCheckoutScreen(
          paymentUrl: session.checkoutUrl,
          returnUrlBase: returnUrlBase,
        ),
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
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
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
    ref.listen<({int branchIndex, int count})>(tabReselectProvider, (_, next) {
      if (next.branchIndex == 2) _scrollToTop();
    });

    final colorScheme = Theme.of(context).colorScheme;
    final permissions = ref.watch(currentPermissionProvider);
    final claims = ref.watch(currentClaimsProvider);
    final role = claims?.role ?? AppRole.consumer;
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
    var partnerNameByListingId = const <String, String>{};
    var totalForCurrentTab = 0;
    var activeForCurrentTab = 0;

    if (showDistribution) {
      final allTasks = ref.watch(
        distributionNotifierProvider.select((s) => s.tasks),
      );
      final roleTasks = _filterTasks(
        allTasks,
        role: role,
        userId: claims?.subject,
        volunteerView: _volunteerView,
      );
      totalForCurrentTab = roleTasks.length;
      activeForCurrentTab = roleTasks
          .where(
            (t) =>
                t.status == DistributionStatus.open ||
                t.status == DistributionStatus.accepted ||
                t.status == DistributionStatus.pickedUp,
          )
          .length;
      final statusFilteredTasks = switch (_statusFilter) {
        _ActivityStatusFilter.all => roleTasks,
        _ActivityStatusFilter.active =>
          roleTasks
              .where(
                (t) =>
                    t.status == DistributionStatus.open ||
                    t.status == DistributionStatus.accepted ||
                    t.status == DistributionStatus.pickedUp,
              )
              .toList(growable: false),
        _ActivityStatusFilter.history =>
          roleTasks
              .where(
                (t) =>
                    t.status == DistributionStatus.delivered ||
                    t.status == DistributionStatus.cancelled,
              )
              .toList(growable: false),
      };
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
        reservationNotifierProvider.select((s) => s.items),
      );
      final listings = ref.watch(
        listingNotifierProvider.select((s) => s.items),
      );
      partnerNameByListingId = {
        for (final item in listings) item.id: item.partnerName,
      };
      final now = ref.read(clockProvider)();
      totalForCurrentTab = items.length;
      activeForCurrentTab = items.where((r) {
        final st = r.effectiveStatus(now: now);
        return st == ReservationStatus.pendingPayment ||
            st == ReservationStatus.confirmed;
      }).length;
      final statusFilteredReservations = switch (_statusFilter) {
        _ActivityStatusFilter.all => items,
        _ActivityStatusFilter.active =>
          items
              .where((r) {
                final st = r.effectiveStatus(now: now);
                return st == ReservationStatus.pendingPayment ||
                    st == ReservationStatus.confirmed;
              })
              .toList(growable: false),
        _ActivityStatusFilter.history =>
          items
              .where((r) {
                final st = r.effectiveStatus(now: now);
                return st == ReservationStatus.completed ||
                    st == ReservationStatus.cancelled ||
                    st == ReservationStatus.expired;
              })
              .toList(growable: false),
      };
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
    final showSearchBar = totalForCurrentTab > 1 || query.isNotEmpty;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        title: Text(isVolunteer ? 'Distribusi Relawan' : 'Reservasi & PIN'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            children: [
              if (failureMessage != null)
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
              if (isVolunteer)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.xs,
                  ),
                  child: SegmentedButton<_VolunteerView>(
                    key: const Key('volunteer_view_segmented'),
                    segments: const [
                      ButtonSegment(
                        value: _VolunteerView.available,
                        label: Text('Tugas Tersedia'),
                        icon: Icon(Icons.local_shipping_outlined, size: 18),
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
                  ),
                )
              else if (isPartner)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.xs,
                  ),
                  child: SegmentedButton<_ReservationView>(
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
                        icon: Icon(Icons.local_shipping_outlined, size: 18),
                      ),
                      ButtonSegment(
                        value: _ReservationView.mine,
                        label: Text('Saya'),
                        icon: Icon(Icons.receipt_long_outlined, size: 18),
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
                )
              else if (isRecipient)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.xs,
                  ),
                  child: SegmentedButton<_ReservationView>(
                    key: const Key('recipient_view_segmented'),
                    segments: const [
                      ButtonSegment(
                        value: _ReservationView.mine,
                        label: Text('Reservasi Saya'),
                        icon: Icon(Icons.receipt_long_outlined, size: 18),
                      ),
                      ButtonSegment(
                        value: _ReservationView.distribution,
                        label: Text('Antar Relawan'),
                        icon: Icon(Icons.local_shipping_outlined, size: 18),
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
              if (totalForCurrentTab > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.xs,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        ChoiceChip(
                          key: const Key('reservations_filter_all'),
                          label: const Text('Semua'),
                          selected: _statusFilter == _ActivityStatusFilter.all,
                          onSelected: (_) => setState(
                            () => _statusFilter = _ActivityStatusFilter.all,
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('reservations_filter_active'),
                          label: Text('Aktif ($activeForCurrentTab)'),
                          selected:
                              _statusFilter == _ActivityStatusFilter.active,
                          onSelected: (_) => setState(
                            () => _statusFilter = _ActivityStatusFilter.active,
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('reservations_filter_history'),
                          label: const Text('Selesai'),
                          selected:
                              _statusFilter == _ActivityStatusFilter.history,
                          onSelected: (_) => setState(
                            () => _statusFilter = _ActivityStatusFilter.history,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (showSearchBar)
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
                        userId: claims?.subject,
                        permissions: permissions,
                        feedbackItems: feedbackItems,
                      )
                    : _buildReservationsBody(
                        items: visibleReservations,
                        isLoading: isLoading,
                        isPartner: isPartner,
                        activeView: activeView,
                        claimsUserId: claims?.subject,
                        role: role,
                        permissions: permissions,
                        feedbackItems: feedbackItems,
                        partnerNameByListingId: partnerNameByListingId,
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
          ? AppEmptyState(
              key: const ValueKey('distribution_empty'),
              icon: Icons.local_shipping_outlined,
              title: isVolunteer && _volunteerView == _VolunteerView.available
                  ? 'Belum Ada Tugas Distribusi'
                  : 'Belum Ada Pengantaran Relawan',
              subtitle: isVolunteer
                  ? 'Tugas distribusi dari mitra ke panti terverifikasi akan '
                        'muncul di sini.'
                  : 'Alokasikan porsi relawan saat unggah stok atau pada '
                        'listing aktif di Beranda.',
            )
          : RefreshIndicator(
              key: const ValueKey('distribution_list'),
              onRefresh: () =>
                  ref.read(distributionNotifierProvider.notifier).loadTasks(),
              child: ListView.separated(
                controller: _scrollController,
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
                  final isAdmin = role == AppRole.admin;
                  final hasRated =
                      userId != null &&
                      feedbackItems.any(
                        (f) => f.targetId == task.id && f.authorId == userId,
                      );

                  return DistributionTaskCard(
                    task: task,
                    isBusy: isLoading,
                    showPickupPin: isOwnerPartner || isAdmin,
                    showDeliveryPin: isRecipientOwner || isAdmin,
                    hasRated: hasRated,
                    onRate:
                        isRecipientOwner &&
                            task.status == DistributionStatus.delivered &&
                            !hasRated
                        ? () => showAppBottomSheet<void>(
                            context: context,
                            builder: (_) => SubmitFeedbackSheet(
                              targetId: task.id,
                              orderCode: task.orderCode,
                              partnerId: task.partnerId,
                              partnerName: task.partnerName,
                              itemTitle: task.listingTitle,
                            ),
                          )
                        : null,
                    onPinCopied: () => ref
                        .read(snackbarServiceProvider)
                        .showInfo('Kode PIN disalin.'),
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
                            'Tugas distribusi diambil. Minta PIN Pickup ke '
                            '${task.partnerName}.',
                          )
                        : null,
                    onClaimSelfPickup:
                        isRecipientOwner &&
                            task.status == DistributionStatus.open
                        ? () => _runDistributionAction(
                            () => notifier.claimSelfPickup(task.id),
                            'Diambil sendiri (#${task.orderCode}). Minta PIN '
                            'Pickup dari kasir ${task.partnerName}.',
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
    required Map<String, String> partnerNameByListingId,
  }) {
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
          ? AppEmptyState(
              key: const ValueKey('reservations_empty'),
              icon: Icons.receipt_long_outlined,
              title: isPartner && activeView == _ReservationView.incoming
                  ? 'Belum Ada Pesanan Masuk'
                  : 'Belum Ada Reservasi',
              subtitle: isPartner && activeView == _ReservationView.incoming
                  ? 'Pesanan pelanggan untuk gerai Anda akan muncul di sini '
                        'untuk validasi PIN.'
                  : 'Pesan paket diskon atau klaim donasi di Beranda untuk '
                        'mendapatkan kode PIN.',
            )
          : RefreshIndicator(
              key: const ValueKey('reservations_list'),
              onRefresh: () => _refresh(
                isPartner: isPartner,
                isVolunteer: false,
                activeView: activeView,
              ),
              child: ListView.separated(
                controller: _scrollController,
                padding: const EdgeInsets.all(AppSpacing.lg),
                itemCount: items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.md),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final now = ref.read(clockProvider)();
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
                      claimsUserId != null &&
                      feedbackItems.any(
                        (f) =>
                            f.targetId == item.id && f.authorId == claimsUserId,
                      );
                  final partnerName =
                      partnerNameByListingId[item.listingId] ??
                      item.listingTitle;

                  return ReservationCard(
                    reservation: item,
                    now: now,
                    isBusy: isLoading,
                    showPickupPin: item.customerId == claimsUserId,
                    hasRated: hasRated,
                    onRate:
                        item.customerId == claimsUserId &&
                            status == ReservationStatus.completed &&
                            !hasRated
                        ? () => showAppBottomSheet<void>(
                            context: context,
                            builder: (_) => SubmitFeedbackSheet(
                              targetId: item.id,
                              orderCode: item.orderCode,
                              partnerId: item.partnerId,
                              partnerName: partnerName,
                              itemTitle: item.listingTitle,
                            ),
                          )
                        : null,
                    onPinCopied: () => ref
                        .read(snackbarServiceProvider)
                        .showInfo('Kode PIN disalin.'),
                    onOrderCodeCopied: () => ref
                        .read(snackbarServiceProvider)
                        .showInfo('Kode #${item.orderCode} disalin.'),
                    onConfirmPayment: status == ReservationStatus.pendingPayment
                        ? () => _confirmPayment(item.id)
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
