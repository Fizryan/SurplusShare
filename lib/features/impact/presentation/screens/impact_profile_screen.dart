import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/shell/app_shell.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/permission/permission.dart';
import 'package:surplus_share/core/permission/permission_gate.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/time/clock_provider.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/impact/presentation/provider/impact_provider.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_application.dart';
import 'package:surplus_share/features/kyc/domain/policy/kyc_quota_policy.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/kyc/presentation/widgets/submit_kyc_sheet.dart';
import 'package:surplus_share/features/location/presentation/provider/pinned_location_provider.dart';
import 'package:surplus_share/features/location/presentation/widgets/pinned_location_picker_sheet.dart';

enum _CsrPeriodPreset { last7Days, last30Days, thisMonth }

class ImpactProfileScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ImpactProfileScreen> createState() =>
      _ImpactProfileScreenState();
}

class _ImpactProfileScreenState extends ConsumerState<ImpactProfileScreen> {
  final _scrollController = ScrollController();
  _CsrPeriodPreset _csrPeriod = _CsrPeriodPreset.last30Days;

  @override
  void dispose() {
    _scrollController.dispose();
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
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(authNotifierProvider.notifier).logout();
    }
  }

  Future<void> _editDisplayNameDialog(
    BuildContext context,
    WidgetRef ref, {
    required String currentName,
    required bool hasCustomName,
  }) async {
    final action = await showDialog<String>(
      context: context,
      builder: (_) => _TextInputDialog(
        title: 'Ubah Nama Akun',
        labelText: 'Nama Tampilan',
        hintText: 'Mis. Warung Berkah / Budi Santoso',
        initialValue: currentName,
        confirmLabel: 'Simpan',
        maxLength: CustomDisplayNameNotifier.maxLength,
        inputKey: const Key('profile_edit_name_input'),
        confirmKey: const Key('profile_edit_name_save'),
        secondaryActionLabel: hasCustomName ? 'Pakai Nama Google' : null,
        secondaryActionResult: '__RESET__',
      ),
    );
    if (!mounted || action == null) return;

    final notifier = ref.read(customDisplayNameProvider.notifier);
    final snack = ref.read(snackbarServiceProvider);
    if (action == '__RESET__') {
      await notifier.resetToGoogleName();
      if (!mounted) return;
      snack.showInfo('Nama dikembalikan ke nama akun Google.');
      return;
    }

    final error = await notifier.updateName(action);
    if (!mounted) return;
    if (error != null) {
      snack.showError(error);
    } else {
      snack.showSuccess('Nama tampilan berhasil diperbarui.');
    }
  }

  Future<void> _approveKyc(WidgetRef ref, KycApplication app) async {
    final recommendedQuota = KycQuotaPolicy.recommendedDailyQuota(
      category: app.category,
      beneficiaryCount: app.beneficiaryCount,
    );
    final ok = await ref
        .read(kycNotifierProvider.notifier)
        .approveKyc(applicationId: app.id, dailyQuota: recommendedQuota);
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showSuccess(
        'Verifikasi ${app.organizationName} disetujui '
        '($recommendedQuota porsi/hari).',
      );
    } else {
      final err = ref.read(kycNotifierProvider).failure;
      snack.showError(err?.message ?? 'Gagal menyetujui verifikasi.');
    }
  }

  Future<void> _exportVolunteerCert(WidgetRef ref, String volunteerName) async {
    final notifier = ref.read(volunteerCertificateNotifierProvider.notifier);
    final bytes = await notifier.exportMyCertificate(
      volunteerName: volunteerName,
    );
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    final cert = ref.read(volunteerCertificateNotifierProvider);
    if (bytes != null) {
      snack.showSuccess('Sertifikat relawan PDF siap dibuka.');
    } else {
      snack.showError(cert.errorMessage ?? 'Gagal membuat sertifikat.');
    }
  }

  Future<void> _rejectKycDialog(
    BuildContext context,
    WidgetRef ref,
    String applicationId,
  ) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _TextInputDialog(
        title: 'Tolak Pengajuan Verifikasi',
        labelText: 'Alasan Penolakan',
        hintText: 'Mis. Dokumen legalitas belum jelas',
        confirmLabel: 'Tolak',
      ),
    );
    if (!mounted || reason == null || reason.isEmpty) return;

    final ok = await ref
        .read(kycNotifierProvider.notifier)
        .rejectKyc(applicationId: applicationId, reason: reason);
    if (!mounted) return;
    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      snack.showInfo('Pengajuan verifikasi ditolak.');
    } else {
      snack.showError(
        ref.read(kycNotifierProvider).failure?.message ??
            'Gagal menolak pengajuan verifikasi.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<({int branchIndex, int count})>(tabReselectProvider, (_, next) {
      if (next.branchIndex == 3) _scrollToTop();
    });

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    final claims = ref.watch(currentClaimsProvider);
    final effectiveDisplayName = ref.watch(effectiveDisplayNameProvider);
    final hasCustomName = ref.watch(customDisplayNameProvider) != null;
    final isPartner = claims?.role == AppRole.donorPartner;
    final isVolunteer = claims?.role == AppRole.volunteer;
    final leaderboard = ref.watch(volunteerLeaderboardProvider);
    final certState = ref.watch(volunteerCertificateNotifierProvider);
    final canPinFixedLocation =
        claims?.role == AppRole.donorPartner ||
        claims?.role == AppRole.verifiedRecipient;
    final pinnedLocation = ref.watch(
      pinnedLocationNotifierProvider.select((s) => s.myLocation),
    );
    final impact = isPartner
        ? ref.watch(partnerImpactSummaryProvider((start: null, end: null)))
        : ref.watch(myImpactSummaryProvider);
    final csrState = ref.watch(csrReportNotifierProvider);
    final kycState = ref.watch(kycNotifierProvider);
    final themeMode = ref.watch(
      themeNotifierProvider.select((state) => state.mode),
    );
    final effectiveKycStatus =
        kycState.application?.status ??
        claims?.kycStatus ??
        KycStatus.unverified;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        title: const Text('Dampak & Profil'),
        actions: [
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
          child: ListView(
            controller: _scrollController,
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
                                    : '${impact.portionsToNextBadge} porsi lagi'
                                          ' ke ${impact.nextBadge!.label}',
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

              if (canPinFixedLocation) ...[
                AppSurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            isPartner
                                ? 'Lokasi Toko Tetap'
                                : 'Lokasi Panti / Penerima Tetap',
                            style: textTheme.titleSmall?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          AppStatusChip(
                            label: pinnedLocation != null
                                ? 'Terkunci'
                                : 'Belum Diatur',
                            icon: Icons.location_pin,
                            tone: pinnedLocation != null
                                ? AppChipTone.primary
                                : AppChipTone.error,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        pinnedLocation != null
                            ? '${pinnedLocation.placeName} — '
                                  '${pinnedLocation.address}'
                            : isPartner
                            ? 'Wajib tentukan titik peta toko agar lokasi '
                                  'stok tidak mengikuti GPS perangkat Anda.'
                            : 'Tentukan titik peta panti/komunitas agar '
                                  'relawan mengetahui lokasi drop-off.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (pinnedLocation != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          _formatCoordinates(
                            pinnedLocation.point.latitude,
                            pinnedLocation.point.longitude,
                          ),
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      OutlinedButton.icon(
                        key: const Key('impact_pinned_location_button'),
                        onPressed: () => showAppBottomSheet<void>(
                          context: context,
                          builder: (_) => const PinnedLocationPickerSheet(),
                        ),
                        icon: const Icon(Icons.edit_location_alt_outlined),
                        label: Text(
                          pinnedLocation != null
                              ? 'Ubah Titik Lokasi di Peta'
                              : 'Atur Titik Lokasi di Peta',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],

              PermissionGate(
                requiredPermission: const {Permission.exportCsrReport},
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: AppSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Laporan CSR & ESG Otomatis (PDF)',
                          style: textTheme.titleSmall?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Unduh ringkasan resmi penyelamatan pangan dan '
                          'estimasi pengurangan karbon untuk pelaporan ESG.',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            for (final preset in _CsrPeriodPreset.values)
                              ChoiceChip(
                                key: Key('impact_csr_period_${preset.name}'),
                                label: Text(_csrPeriodLabel(preset)),
                                selected: _csrPeriod == preset,
                                onSelected: csrState.isGenerating
                                    ? null
                                    : (_) =>
                                          setState(() => _csrPeriod = preset),
                              ),
                          ],
                        ),
                        if (csrState.lastReportData != null &&
                            csrState.lastPdfBytes != null) ...[
                          const SizedBox(height: AppSpacing.sm),
                          AppStatusChip(
                            label: _formatReportBadge(
                              csrState.lastReportData!.reportId,
                              csrState.lastPdfBytes!.length,
                            ),
                            icon: Icons.picture_as_pdf_outlined,
                            tone: AppChipTone.primary,
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            FilledButton.icon(
                              key: const Key('impact_export_csr_button'),
                              onPressed: csrState.isGenerating
                                  ? null
                                  : () async {
                                      final now = ref
                                          .read(clockProvider)()
                                          .toUtc();
                                      final periodStart = _resolveCsrStart(
                                        now,
                                        _csrPeriod,
                                      );
                                      final bytes = await ref
                                          .read(
                                            csrReportNotifierProvider.notifier,
                                          )
                                          .exportPartnerCsrPdf(
                                            organizationName:
                                                effectiveDisplayName ??
                                                'Mitra Surplus Share',
                                            periodStart: periodStart,
                                            periodEnd: now,
                                          );
                                      if (!mounted) return;
                                      final snack = ref.read(
                                        snackbarServiceProvider,
                                      );
                                      if (bytes != null) {
                                        final kb = (bytes.length / 1024)
                                            .toStringAsFixed(1);
                                        snack.showSuccess(
                                          'Laporan CSR PDF ($kb KB) siap '
                                          'dibuka.',
                                        );
                                      } else {
                                        snack.showError(
                                          ref
                                                  .read(
                                                    csrReportNotifierProvider,
                                                  )
                                                  .failure
                                                  ?.message ??
                                              'Gagal membuat PDF.',
                                        );
                                      }
                                    },
                              icon: csrState.isGenerating
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.picture_as_pdf_outlined,
                                      size: 18,
                                    ),
                              label: const Text('Buat & Buka CSR (PDF)'),
                            ),
                            if (csrState.lastSavedPath != null) ...[
                              OutlinedButton.icon(
                                key: const Key('impact_open_csr_button'),
                                onPressed: () async {
                                  final opened = await ref
                                      .read(csrReportNotifierProvider.notifier)
                                      .openLastCsrPdf();
                                  if (!mounted) return;
                                  if (!opened) {
                                    ref
                                        .read(snackbarServiceProvider)
                                        .showError(
                                          'Tidak ada aplikasi pembuka PDF di '
                                          'perangkat ini.',
                                        );
                                  }
                                },
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 18,
                                ),
                                label: const Text('Buka PDF'),
                              ),
                              OutlinedButton.icon(
                                key: const Key('impact_share_csr_button'),
                                onPressed: () async {
                                  final shared = await ref
                                      .read(csrReportNotifierProvider.notifier)
                                      .shareLastCsrPdf();
                                  if (!mounted) return;
                                  if (!shared) {
                                    ref
                                        .read(snackbarServiceProvider)
                                        .showError(
                                          'Gagal membagikan file PDF.',
                                        );
                                  }
                                },
                                icon: const Icon(
                                  Icons.share_outlined,
                                  size: 18,
                                ),
                                label: const Text('Bagikan PDF'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              if (isVolunteer ||
                  claims?.role == AppRole.admin ||
                  leaderboard.isNotEmpty) ...[
                AppSurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Leaderboard & Apresiasi Relawan',
                            style: textTheme.titleSmall?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const AppStatusChip(
                            label: 'Top Relawan',
                            icon: Icons.emoji_events_outlined,
                            tone: AppChipTone.primary,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (leaderboard.isEmpty)
                        Text(
                          'Belum ada pengantaran selesai bulan ini. Ambil '
                          'tugas distribusi untuk naik ke papan peringkat!',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        for (
                          var i = 0;
                          i < leaderboard.length && i < 5;
                          i++
                        ) ...[
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.xs,
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: i == 0
                                      ? colorScheme.primaryContainer
                                      : colorScheme.surfaceContainerHighest,
                                  child: Text(
                                    '${i + 1}',
                                    style: textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: i == 0
                                          ? colorScheme.onPrimaryContainer
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    leaderboard[i].volunteerName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${leaderboard[i].totalPortions} porsi • '
                                  '${leaderboard[i].co2AvoidedKg} kg CO2e',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      if (isVolunteer || claims?.role == AppRole.admin) ...[
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            FilledButton.tonalIcon(
                              key: const Key(
                                'impact_export_volunteer_cert_button',
                              ),
                              onPressed: certState.isGenerating
                                  ? null
                                  : () => _exportVolunteerCert(
                                      ref,
                                      effectiveDisplayName ??
                                          'Relawan Surplus Share',
                                    ),
                              icon: certState.isGenerating
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.workspace_premium_outlined,
                                      size: 18,
                                    ),
                              label: const Text('Sertifikat Bulanan (PDF)'),
                            ),
                            if (certState.lastSavedPath != null) ...[
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final ok = await ref
                                      .read(
                                        volunteerCertificateNotifierProvider
                                            .notifier,
                                      )
                                      .openLastCertificate();
                                  if (!mounted) return;
                                  if (!ok) {
                                    ref
                                        .read(snackbarServiceProvider)
                                        .showError(
                                          'Tidak ada aplikasi pembuka PDF di '
                                          'perangkat ini.',
                                        );
                                  }
                                },
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 18,
                                ),
                                label: const Text('Buka PDF'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final ok = await ref
                                      .read(
                                        volunteerCertificateNotifierProvider
                                            .notifier,
                                      )
                                      .shareLastCertificate();
                                  if (!mounted) return;
                                  if (!ok) {
                                    ref
                                        .read(snackbarServiceProvider)
                                        .showError(
                                          'Gagal membagikan sertifikat.',
                                        );
                                  }
                                },
                                icon: const Icon(
                                  Icons.share_outlined,
                                  size: 18,
                                ),
                                label: const Text('Bagikan PDF'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],

              AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Verifikasi Akun & Lembaga',
                          style: textTheme.titleSmall?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        AppStatusChip(
                          label: AppFormatters.kycStatusLabel(
                            effectiveKycStatus,
                          ),
                          tone: effectiveKycStatus == KycStatus.approved
                              ? AppChipTone.primary
                              : effectiveKycStatus == KycStatus.rejected
                              ? AppChipTone.error
                              : AppChipTone.neutral,
                        ),
                      ],
                    ),
                    if (kycState.dailyQuota != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Kuota Donasi Hari Ini: '
                        '${kycState.dailyQuota!.remaining} / '
                        '${kycState.dailyQuota!.dailyLimit} porsi tersisa',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      ClipRRect(
                        borderRadius: AppRadius.circular(AppRadius.sm),
                        child: LinearProgressIndicator(
                          value: kycState.dailyQuota!.dailyLimit == 0
                              ? 0
                              : kycState.dailyQuota!.remaining /
                                    kycState.dailyQuota!.dailyLimit,
                          minHeight: 6,
                          semanticsLabel: 'Sisa kuota donasi harian',
                        ),
                      ),
                    ],
                    if (kycState.application == null ||
                        kycState.application!.canResubmit) ...[
                      const SizedBox(height: AppSpacing.md),
                      OutlinedButton.icon(
                        key: const Key('impact_submit_kyc_button'),
                        onPressed: () => showAppBottomSheet<void>(
                          context: context,
                          builder: (_) => const SubmitKycSheet(),
                        ),
                        icon: const Icon(
                          Icons.verified_user_outlined,
                          size: 18,
                        ),
                        label: const Text('Ajukan Verifikasi Lembaga'),
                      ),
                    ],
                  ],
                ),
              ),

              PermissionGate(
                requiredPermission: const {Permission.reviewKyc},
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: AppSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Antrean Verifikasi Lembaga (Admin)',
                                style: textTheme.titleSmall?.copyWith(
                                  color: colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: kycState.isLoading
                                  ? null
                                  : () => ref
                                        .read(kycNotifierProvider.notifier)
                                        .loadPendingApplications(),
                              child: const Text('Muat'),
                            ),
                          ],
                        ),
                        if (kycState.pendingApplications.isEmpty)
                          Text(
                            'Tidak ada pengajuan verifikasi yang menunggu '
                            'tinjauan.',
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          )
                        else
                          for (final app in kycState.pendingApplications)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.sm,
                              ),
                              child: Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.xs,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        app.organizationName,
                                        style: textTheme.bodyMedium?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        _kycApplicantSubtitle(app),
                                        style: textTheme.bodySmall?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: AppSpacing.xs,
                                    children: [
                                      OutlinedButton(
                                        onPressed: kycState.isLoading
                                            ? null
                                            : () => _rejectKycDialog(
                                                context,
                                                ref,
                                                app.id,
                                              ),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 34),
                                        ),
                                        child: const Text('Tolak'),
                                      ),
                                      FilledButton(
                                        onPressed: kycState.isLoading
                                            ? null
                                            : () => _approveKyc(ref, app),
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size(0, 34),
                                        ),
                                        child: const Text('Setujui'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              AppSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Tampilan Tema',
                      style: textTheme.titleSmall?.copyWith(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('Sistem'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('Terang'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('Gelap'),
                        ),
                      ],
                      selected: {themeMode},
                      onSelectionChanged: (s) => ref
                          .read(themeNotifierProvider.notifier)
                          .setThemeMode(s.first),
                    ),
                  ],
                ),
              ),
            ],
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
    this.initialValue = '',
    this.maxLength,
    this.inputKey,
    this.confirmKey,
    this.secondaryActionLabel,
    this.secondaryActionResult,
  });

  final String title;
  final String labelText;
  final String hintText;
  final String confirmLabel;
  final String initialValue;
  final int? maxLength;
  final Key? inputKey;
  final Key? confirmKey;
  final String? secondaryActionLabel;
  final String? secondaryActionResult;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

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
        maxLength: widget.maxLength,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText,
        ),
      ),
      actions: [
        if (widget.secondaryActionLabel != null &&
            widget.secondaryActionResult != null)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(widget.secondaryActionResult),
            child: Text(widget.secondaryActionLabel!),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: widget.confirmKey,
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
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

String _kycApplicantSubtitle(KycApplication app) {
  final category = AppFormatters.recipientCategoryLabel(app.category);
  return '$category • ${app.beneficiaryCount} penerima';
}

String _formatReportBadge(String reportId, int byteLength) {
  final sizeKb = (byteLength / 1024).toStringAsFixed(1);
  return '$reportId • $sizeKb KB';
}

String _formatCoordinates(double lat, double lng) {
  return 'Koordinat: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
}

String _avatarInitial(String? displayName, String? email) {
  final rawName = (displayName?.trim().isNotEmpty ?? false)
      ? displayName!.trim()
      : (email?.trim().isNotEmpty ?? false)
      ? email!.trim()
      : 'U';
  return rawName.characters.first.toUpperCase();
}

String _csrPeriodLabel(_CsrPeriodPreset preset) => switch (preset) {
  _CsrPeriodPreset.last7Days => '7 Hari',
  _CsrPeriodPreset.last30Days => '30 Hari',
  _CsrPeriodPreset.thisMonth => 'Bulan Ini',
};

DateTime _resolveCsrStart(DateTime nowUtc, _CsrPeriodPreset preset) {
  return switch (preset) {
    _CsrPeriodPreset.last7Days => nowUtc.subtract(const Duration(days: 7)),
    _CsrPeriodPreset.last30Days => nowUtc.subtract(const Duration(days: 30)),
    _CsrPeriodPreset.thisMonth => () {
      final wib = AppFormatters.toWib(nowUtc);
      return DateTime.utc(
        wib.year,
        wib.month,
      ).subtract(AppFormatters.wibOffset);
    }(),
  };
}
