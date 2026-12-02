import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_enum.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/app/shell/app_shell.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/config/app_version_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/logging/debug_log_buffer.dart';
import 'package:surplus_share/core/notification/fcm_notification_service.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission.dart';
import 'package:surplus_share/core/permission/permission_gate.dart';
import 'package:surplus_share/core/shared/widgets/app_brand_logo.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/extensions/scroll_controller_extensions.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/admin/presentation/provider/admin_user_provider.dart';
import 'package:surplus_share/features/admin/presentation/widgets/admin_role_management_card.dart';
import 'package:surplus_share/features/distribution/presentation/provider/distribution_provider.dart';
import 'package:surplus_share/features/impact/presentation/provider/impact_provider.dart';
import 'package:surplus_share/features/impact/presentation/widgets/csr_report_section_card.dart';
import 'package:surplus_share/features/impact/presentation/widgets/edit_display_name_dialog.dart';
import 'package:surplus_share/features/impact/presentation/widgets/volunteer_leaderboard_card.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/location/presentation/provider/pinned_location_provider.dart';
import 'package:surplus_share/features/reservation/presentation/provider/reservation_provider.dart';

class ImpactProfileScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ImpactProfileScreen> createState() =>
      _ImpactProfileScreenState();
}

class _ImpactProfileScreenState extends ConsumerState<ImpactProfileScreen> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _refreshProfile({
    required bool isPartner,
    required bool canPinFixedLocation,
    required bool needsDistribution,
    required bool isAdmin,
  }) async {
    await Future.wait([
      ref.read(kycNotifierProvider.notifier).loadMyKyc(),
      if (canPinFixedLocation)
        ref.read(pinnedLocationNotifierProvider.notifier).loadMyLocation(),
      if (isPartner)
        ref.read(reservationNotifierProvider.notifier).loadPartnerReservations()
      else
        ref.read(reservationNotifierProvider.notifier).loadMyReservations(),
      if (needsDistribution)
        ref.read(distributionNotifierProvider.notifier).loadTasks(),
      if (isAdmin) ...[
        ref.read(kycNotifierProvider.notifier).loadPendingApplications(),
        ref.read(adminUserNotifierProvider.notifier).loadUsers(),
      ],
    ]);
    if (mounted) {
      ref.invalidate(remoteLeaderboardProvider);
    }
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar dari Akun?'),
        content: const Text(
          'Anda perlu masuk kembali dengan Google untuk mengakses aplikasi.',
        ),
        actions: [
          TextButton(
            onPressed: () => dialogContext.safePop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => dialogContext.safePop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(fcmNotificationServiceProvider).unregisterCurrentToken();
      if (!mounted) return;
      await ref.read(authNotifierProvider.notifier).logout();
    }
  }

  Future<void> _editDisplayNameDialog(
    BuildContext context,
    WidgetRef ref, {
    required String currentName,
    required bool hasCustomName,
  }) {
    return showEditDisplayNameDialog(
      context,
      ref,
      currentName: currentName,
      hasCustomName: hasCustomName,
      inputKey: const Key('profile_edit_name_input'),
      confirmKey: const Key('profile_edit_name_save'),
    );
  }

  Future<void> _showUnlockPinDialog(BuildContext context) async {
    final reservationId = await showDialog<String>(
      context: context,
      builder: (_) => const _TextInputDialog(
        title: 'Buka Kunci PIN Reservasi',
        labelText: 'ID Reservasi',
        hintText: 'Masukkan ID reservasi yang terkunci',
        confirmLabel: 'Buka Kunci',
        inputKey: Key('admin_unlock_pin_input'),
        confirmKey: Key('admin_unlock_pin_confirm'),
      ),
    );
    if (!mounted || reservationId == null) return;
    final ok = await ref
        .read(reservationNotifierProvider.notifier)
        .unlockPickupPin(reservationId);
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showSuccess('Kunci PIN reservasi berhasil dibuka.');
    } else {
      snack.showError(
        ref.read(reservationNotifierProvider).failure?.message ??
            'Gagal membuka kunci PIN reservasi.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<({int branchIndex, int count})>(tabReselectProvider, (_, next) {
      if (next.branchIndex == 3) _scrollController.scrollToTop();
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    final claims = ref.watch(currentClaimsProvider);
    final effectiveDisplayName = ref.watch(effectiveDisplayNameProvider);
    final hasCustomName = ref.watch(customDisplayNameProvider) != null;
    final isPartner = claims?.role == AppRole.donorPartner;
    final isVolunteer = claims?.role == AppRole.volunteer;
    final isAdmin = claims?.role == AppRole.admin;
    final needsDistribution =
        claims?.role != null && claims?.role != AppRole.consumer;
    final canPinFixedLocation =
        claims?.role == AppRole.donorPartner ||
        claims?.role == AppRole.verifiedRecipient;
    final pinnedLocation = canPinFixedLocation
        ? ref.watch(pinnedLocationNotifierProvider.select((s) => s.myLocation))
        : null;
    final impact = isPartner
        ? ref.watch(partnerImpactSummaryProvider((start: null, end: null)))
        : ref.watch(myImpactSummaryProvider);
    final kycApplication = ref.watch(
      kycNotifierProvider.select((s) => s.application),
    );
    final pendingKycCount = isAdmin
        ? ref.watch(
            kycNotifierProvider.select((s) => s.pendingApplications.length),
          )
        : 0;
    final storeHalalCode = isPartner
        ? ref.watch(partnerHalalCertificateProvider)
        : null;
    final appVersionAsync = ref.watch(appVersionInfoProvider);
    final isDemoMode = ref.watch(apiConfigProvider.select((c) => c.isDemoMode));
    final effectiveKycStatus =
        kycApplication?.status ?? claims?.kycStatus ?? KycStatus.unverified;
    final setupProgress = computeAccountSetupProgress(
      effectiveKycStatus: effectiveKycStatus,
      canPinFixedLocation: canPinFixedLocation,
      hasPinnedLocation: pinnedLocation != null,
      isPartner: isPartner,
      storeHalalCode: storeHalalCode,
    );
    final setupTotal = setupProgress.total;
    final setupDone = setupProgress.completed;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        title: const Text('Dampak & Profil'),
        actions: [
          IconButton(
            key: const Key('profile_refresh_button'),
            tooltip: 'Muat ulang profil & dampak',
            onPressed: () => _refreshProfile(
              isPartner: isPartner,
              canPinFixedLocation: canPinFixedLocation,
              needsDistribution: needsDistribution,
              isAdmin: isAdmin,
            ),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            key: const Key('profile_logout_button'),
            tooltip: 'Keluar',
            onPressed: () => _confirmLogout(context, ref),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: RefreshIndicator(
            key: const Key('profile_refresh_indicator'),
            onRefresh: () => _refreshProfile(
              isPartner: isPartner,
              canPinFixedLocation: canPinFixedLocation,
              needsDistribution: needsDistribution,
              isAdmin: isAdmin,
            ),
            child: ListView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                if (claims != null) ...[
                  AppSurfaceCard(
                    child: Row(
                      children: [
                        _ProfileAvatar(
                          photoUrl: claims.photoUrl,
                          initial: _avatarInitial(
                            effectiveDisplayName,
                            claims.email,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      effectiveDisplayName ??
                                          'Pengguna Surplus Share',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.titleSmall?.copyWith(
                                        color: colorScheme.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    key: const Key('profile_edit_name_button'),
                                    tooltip: 'Ubah nama tampilan',
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.only(left: 4),
                                    constraints: const BoxConstraints(
                                      minWidth: 28,
                                      minHeight: 28,
                                    ),
                                    onPressed: () => _editDisplayNameDialog(
                                      context,
                                      ref,
                                      currentName:
                                          effectiveDisplayName ??
                                          claims.displayName ??
                                          '',
                                      hasCustomName: hasCustomName,
                                    ),
                                    icon: Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                              if (claims.email != null)
                                Text(
                                  claims.email!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        AppStatusChip(
                          label: AppFormatters.roleLabel(claims.role),
                          tone: AppChipTone.primary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],

                AppSurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer,
                              borderRadius: AppRadius.circular(AppRadius.md),
                            ),
                            child: Icon(
                              Icons.eco_outlined,
                              color: colorScheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  impact.badgeLevel.label,
                                  style: textTheme.titleMedium?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  impact.nextBadge == null
                                      ? 'Tingkat tertinggi tercapai!'
                                      : '${impact.portionsToNextBadge} porsi '
                                            'lagi ke '
                                            '${impact.nextBadge!.label}',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      ClipRRect(
                        borderRadius: AppRadius.circular(AppRadius.sm),
                        child: LinearProgressIndicator(
                          value: impact.badgeProgress,
                          minHeight: 8,
                          semanticsLabel: 'Progres lencana dampak pangan',
                          backgroundColor: colorScheme.surfaceContainerHighest,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Row(
                        children: [
                          _MetricTile(
                            label: 'Diselamatkan',
                            value: '${impact.totalFoodSavedKg} kg',
                          ),
                          _MetricTile(
                            label: 'CO2e Dicegah',
                            value: '${impact.co2AvoidedKg} kg',
                          ),
                          _MetricTile(
                            label: 'Total Porsi',
                            value: '${impact.totalPortions}',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                PermissionGate(
                  requiredPermission: const {Permission.exportCsrReport},
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: CsrReportSectionCard(
                      organizationName:
                          effectiveDisplayName ?? 'Mitra Surplus Share',
                    ),
                  ),
                ),

                VolunteerLeaderboardCard(
                  canExportCertificate: isVolunteer || isAdmin,
                  volunteerDisplayName:
                      effectiveDisplayName ?? 'Relawan Surplus Share',
                ),

                AppSurfaceCard(
                  key: const Key('profile_account_setup_card'),
                  onTap: () => context.push(RouteEnum.accountSetup.path),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: AppRadius.circular(AppRadius.md),
                        ),
                        child: Icon(
                          Icons.tune_rounded,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pengaturan Toko & Verifikasi',
                              style: textTheme.titleSmall?.copyWith(
                                color: colorScheme.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isPartner
                                  ? 'Verifikasi, lokasi toko, sertifikasi '
                                        'Halal MUI & tema'
                                  : canPinFixedLocation
                                  ? 'Verifikasi lembaga, titik lokasi & tema'
                                  : 'Verifikasi akun, nama tampilan & tema',
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      AppStatusChip(
                        label: '$setupDone/$setupTotal',
                        tone: setupDone == setupTotal
                            ? AppChipTone.primary
                            : AppChipTone.neutral,
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),

                PermissionGate(
                  requiredPermission: const {Permission.reviewKyc},
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: AppSurfaceCard(
                      key: const Key('admin_kyc_queue_menu_card'),
                      onTap: () => context.push(RouteEnum.adminKycQueue.path),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer,
                              borderRadius: AppRadius.circular(AppRadius.md),
                            ),
                            child: Icon(
                              Icons.fact_check_outlined,
                              color: colorScheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Antrean Verifikasi Lembaga',
                                  style: textTheme.titleSmall?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  pendingKycCount == 0
                                      ? 'Semua pengajuan telah ditinjau'
                                      : '$pendingKycCount pengajuan menunggu '
                                            'tinjauan',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: pendingKycCount > 0
                                        ? colorScheme.primary
                                        : colorScheme.onSurfaceVariant,
                                    fontWeight: pendingKycCount > 0
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (pendingKycCount > 0) ...[
                            AppStatusChip(
                              label: '$pendingKycCount',
                              tone: AppChipTone.primary,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Icon(
                            Icons.chevron_right_rounded,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const PermissionGate(
                  requiredPermission: {Permission.manageUserRoles},
                  child: Padding(
                    padding: EdgeInsets.only(top: AppSpacing.md),
                    child: AdminRoleManagementCard(),
                  ),
                ),
                PermissionGate(
                  requiredPermission: const {Permission.manageUserRoles},
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: AppSurfaceCard(
                      key: const Key('admin_unlock_pin_menu_card'),
                      onTap: () => _showUnlockPinDialog(context),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: colorScheme.tertiaryContainer,
                              borderRadius: AppRadius.circular(AppRadius.md),
                            ),
                            child: Icon(
                              Icons.lock_open_rounded,
                              color: colorScheme.onTertiaryContainer,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Buka Kunci PIN Reservasi',
                                  style: textTheme.titleSmall?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Reset percobaan gagal & buka kunci PIN '
                                  'pengambilan pengguna',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (kDebugMode)
                  PermissionGate(
                    requiredPermission: const {Permission.manageUserRoles},
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: ListenableBuilder(
                        listenable: DebugLogBuffer.instance,
                        builder: (context, _) {
                          final buffer = DebugLogBuffer.instance;
                          final errCount = buffer.countByLevel(
                            DebugLogLevel.error,
                          );
                          final warnCount = buffer.countByLevel(
                            DebugLogLevel.warning,
                          );
                          return AppSurfaceCard(
                            key: const Key('admin_debug_logs_menu_card'),
                            onTap: () => context.push(RouteEnum.debugLogs.path),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: colorScheme.secondaryContainer,
                                    borderRadius: AppRadius.circular(
                                      AppRadius.md,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.bug_report_outlined,
                                    color: colorScheme.onSecondaryContainer,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Debug Log Console (Debug)',
                                        style: textTheme.titleSmall?.copyWith(
                                          color: colorScheme.onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${buffer.length} log • '
                                        '$errCount error • $warnCount warning',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: errCount > 0
                                              ? colorScheme.error
                                              : colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),

                AppSurfaceCard(
                  key: const Key('profile_app_version_card'),
                  child: Row(
                    children: [
                      const AppBrandLogo(),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Surplus Share',
                              style: textTheme.titleSmall?.copyWith(
                                color: colorScheme.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Versi ${appVersionAsync.value ?? 'Memuat...'}',
                              key: const Key('profile_app_version_text'),
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppStatusChip(
                        label: kDebugMode
                            ? (isDemoMode ? 'Debug • Demo' : 'Debug')
                            : 'Produksi',
                        tone: kDebugMode
                            ? AppChipTone.tertiary
                            : AppChipTone.primary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const new({required this.photoUrl, required this.initial});

  final String? photoUrl;
  final String initial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final trimmed = photoUrl?.trim();
    final hasValidUrl =
        trimmed != null &&
        trimmed.isNotEmpty &&
        (trimmed.startsWith('https://') || trimmed.startsWith('http://'));

    Widget fallback() => Text(
      initial,
      style: textTheme.titleMedium?.copyWith(
        color: colorScheme.onPrimaryContainer,
        fontWeight: FontWeight.w700,
      ),
    );

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = (44 * dpr).round().clamp(1, 256);

    return CircleAvatar(
      radius: 22,
      backgroundColor: colorScheme.primaryContainer,
      foregroundColor: colorScheme.onPrimaryContainer,
      child: hasValidUrl
          ? ClipOval(
              child: Image.network(
                trimmed,
                width: 44,
                height: 44,
                cacheWidth: cachePx,
                cacheHeight: cachePx,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback(),
              ),
            )
          : fallback(),
    );
  }
}

/// Dialog with its own [TextEditingController] lifecycle so the controller is
/// disposed strictly after the dialog exit animation completes (preventing
/// IME/focus freezes on Android).
class _TextInputDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.labelText,
    required this.hintText,
    required this.confirmLabel,
    this.inputKey,
    this.confirmKey,
  });

  final String title;
  final String labelText;
  final String hintText;
  final String confirmLabel;
  final Key? inputKey;
  final Key? confirmKey;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: widget.inputKey,
        controller: _controller,
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => context.safePop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: widget.confirmKey,
          onPressed: () => context.safePop(_controller.text.trim()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const new({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

String _avatarInitial(String? displayName, String? email) {
  final rawName = (displayName?.trim().isNotEmpty ?? false)
      ? displayName!.trim()
      : (email?.trim().isNotEmpty ?? false)
      ? email!.trim()
      : 'U';
  return rawName.characters.first.toUpperCase();
}
