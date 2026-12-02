import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/impact/presentation/widgets/edit_display_name_dialog.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/kyc/presentation/widgets/kyc_document_preview_gallery.dart';
import 'package:surplus_share/features/kyc/presentation/widgets/select_kyc_role_sheet.dart';
import 'package:surplus_share/features/kyc/presentation/widgets/submit_kyc_sheet.dart';
import 'package:surplus_share/features/listing/presentation/provider/listing_provider.dart';
import 'package:surplus_share/features/listing/presentation/widgets/store_halal_certificate_dialog.dart';
import 'package:surplus_share/features/location/presentation/provider/pinned_location_provider.dart';
import 'package:surplus_share/features/location/presentation/widgets/pinned_location_picker_sheet.dart';

/// Dedicated one-time setup & preferences screen housing account data that
/// only needs to be configured once (display name, KYC verification, fixed
/// store/recipient location, store Halal MUI certificate code, and app theme).
class AccountSetupScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AccountSetupScreen> createState() => _AccountSetupScreenState();
}

class _AccountSetupScreenState extends ConsumerState<AccountSetupScreen> {
  Future<void> _editDisplayName(
    BuildContext context, {
    required String currentName,
    required bool hasCustomName,
  }) {
    return showEditDisplayNameDialog(
      context,
      ref,
      currentName: currentName,
      hasCustomName: hasCustomName,
    );
  }

  Future<void> _editStoreHalalCert(
    BuildContext context,
    String? currentCode,
  ) async {
    final saved = await showStoreHalalCertificateDialog(
      context,
      currentCode: currentCode,
    );
    if (saved == true && mounted) {
      ref
          .read(snackbarServiceProvider)
          .showSuccess('Kode Sertifikasi Halal MUI toko diperbarui.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    final claims = ref.watch(currentClaimsProvider);
    final effectiveDisplayName = ref.watch(effectiveDisplayNameProvider);
    final hasCustomName = ref.watch(customDisplayNameProvider) != null;
    final isPartner = claims?.role == AppRole.donorPartner;
    final canPinFixedLocation =
        claims?.role == AppRole.donorPartner ||
        claims?.role == AppRole.verifiedRecipient;
    final pinnedLocation = canPinFixedLocation
        ? ref.watch(pinnedLocationNotifierProvider.select((s) => s.myLocation))
        : null;
    final kycApplication = ref.watch(
      kycNotifierProvider.select((s) => s.application),
    );
    final kycDailyQuota = ref.watch(
      kycNotifierProvider.select((s) => s.dailyQuota),
    );
    final storeHalalCode = isPartner
        ? ref.watch(partnerHalalCertificateProvider)
        : null;
    final themeMode = ref.watch(
      themeNotifierProvider.select((state) => state.mode),
    );
    final effectiveKycStatus =
        kycApplication?.status ?? claims?.kycStatus ?? KycStatus.unverified;

    final setupProgress = computeAccountSetupProgress(
      effectiveKycStatus: effectiveKycStatus,
      canPinFixedLocation: canPinFixedLocation,
      hasPinnedLocation: pinnedLocation != null,
      isPartner: isPartner,
      storeHalalCode: storeHalalCode,
    );
    final totalChecklist = setupProgress.total;
    final completedChecklist = setupProgress.completed;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        title: const Text('Pengaturan Toko & Verifikasi'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: RefreshIndicator(
            onRefresh: () async {
              await ref.read(kycNotifierProvider.notifier).loadMyKyc();
              if (!context.mounted) return;
              await ref.read(authNotifierProvider.notifier).refreshSession();
              if (!context.mounted) return;
              final refreshedRole = ref.read(currentClaimsProvider)?.role;
              final canPinAfterRefresh =
                  refreshedRole == AppRole.donorPartner ||
                  refreshedRole == AppRole.verifiedRecipient;
              if (canPinAfterRefresh) {
                await ref
                    .read(pinnedLocationNotifierProvider.notifier)
                    .loadMyLocation();
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                AppSurfaceCard(
                  key: const Key('account_setup_summary_card'),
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
                          size: 20,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Data Awal & Preferensi Akun',
                              style: textTheme.titleSmall?.copyWith(
                                color: colorScheme.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Data di halaman ini cukup diatur sekali dan '
                              'otomatis dipakai saat transaksi & unggah stok.',
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      AppStatusChip(
                        label: '$completedChecklist/$totalChecklist Lengkap',
                        tone: completedChecklist == totalChecklist
                            ? AppChipTone.primary
                            : AppChipTone.neutral,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // 1. Nama Tampilan Profil
                AppSurfaceCard(
                  key: const Key('setup_display_name_card'),
                  child: Row(
                    children: [
                      Icon(
                        Icons.badge_outlined,
                        size: 22,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Nama Tampilan',
                              style: textTheme.titleSmall?.copyWith(
                                color: colorScheme.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              effectiveDisplayName ?? 'Belum diatur',
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        key: const Key('profile_edit_name_button'),
                        onPressed: () => _editDisplayName(
                          context,
                          currentName: effectiveDisplayName ?? '',
                          hasCustomName: hasCustomName,
                        ),
                        child: const Text('Ubah'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // 2. Verifikasi Akun & Lembaga (KYC)
                AppSurfaceCard(
                  key: const Key('setup_kyc_card'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.verified_user_outlined,
                                size: 20,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              Text(
                                'Verifikasi Akun & Lembaga',
                                style: textTheme.titleSmall?.copyWith(
                                  color: colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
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
                      if (kycDailyQuota != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Kuota Donasi Hari Ini: '
                          '${kycDailyQuota.remaining} / '
                          '${kycDailyQuota.dailyLimit} porsi tersisa',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        ClipRRect(
                          borderRadius: AppRadius.circular(AppRadius.sm),
                          child: LinearProgressIndicator(
                            value: kycDailyQuota.dailyLimit == 0
                                ? 0
                                : kycDailyQuota.remaining /
                                      kycDailyQuota.dailyLimit,
                            minHeight: 6,
                            semanticsLabel: 'Sisa kuota donasi harian',
                          ),
                        ),
                      ],
                      if (kycApplication != null &&
                          kycApplication.previewImageUrls.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        KycDocumentPreviewGallery(
                          imageUrls: kycApplication.previewImageUrls,
                          itemHeight: 112,
                        ),
                      ],
                      if (kycApplication == null ||
                          kycApplication.canResubmit) ...[
                        const SizedBox(height: AppSpacing.md),
                        OutlinedButton.icon(
                          key: const Key('impact_submit_kyc_button'),
                          onPressed: () async {
                            final selectedRole =
                                await showAppBottomSheet<AppRole>(
                                  context: context,
                                  builder: (_) => const SelectKycRoleSheet(),
                                );
                            if (!context.mounted || selectedRole == null) {
                              return;
                            }
                            await showAppBottomSheet<void>(
                              context: context,
                              builder: (_) =>
                                  SubmitKycSheet(requestedRole: selectedRole),
                            );
                          },
                          icon: const Icon(
                            Icons.verified_user_outlined,
                            size: 18,
                          ),
                          label: const Text('Ajukan Verifikasi'),
                        ),
                      ],
                    ],
                  ),
                ),

                // 3. Titik Lokasi Tetap (Mitra & Penerima Terverifikasi)
                if (canPinFixedLocation) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppSurfaceCard(
                    key: const Key('setup_pinned_location_card'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.location_on_outlined,
                                  size: 20,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Text(
                                  isPartner
                                      ? 'Titik Lokasi Toko Tetap'
                                      : 'Titik Lokasi Panti / Lembaga',
                                  style: textTheme.titleSmall?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            AppStatusChip(
                              label: pinnedLocation != null
                                  ? 'Terpasang'
                                  : 'Belum Diatur',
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
                        if (pinnedLocation case final loc?) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Koordinat: '
                            '${loc.point.latitude.toStringAsFixed(5)}, '
                            '${loc.point.longitude.toStringAsFixed(5)}',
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
                ],

                // 4. Sertifikasi Halal MUI Toko (Khusus Mitra)
                if (isPartner) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppSurfaceCard(
                    key: const Key('profile_store_halal_card'),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer,
                            borderRadius: AppRadius.circular(AppRadius.md),
                          ),
                          child: Icon(
                            Icons.verified_outlined,
                            size: 20,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Sertifikasi Halal MUI Toko',
                                style: textTheme.titleSmall?.copyWith(
                                  color: colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                storeHalalCode != null &&
                                        storeHalalCode.isNotEmpty
                                    ? 'Kode aktif: $storeHalalCode'
                                    : 'Belum dipasang (cukup 1x pasang '
                                          'untuk semua unggahan stok).',
                                style: textTheme.bodySmall?.copyWith(
                                  color:
                                      storeHalalCode != null &&
                                          storeHalalCode.isNotEmpty
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                  fontWeight:
                                      storeHalalCode != null &&
                                          storeHalalCode.isNotEmpty
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton(
                          key: const Key('profile_edit_halal_cert_button'),
                          onPressed: () =>
                              _editStoreHalalCert(context, storeHalalCode),
                          child: Text(
                            storeHalalCode != null && storeHalalCode.isNotEmpty
                                ? 'Ubah'
                                : 'Pasang',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // 5. Tema Aplikasi
                const SizedBox(height: AppSpacing.md),
                AppSurfaceCard(
                  key: const Key('setup_theme_card'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Tema Aplikasi',
                        style: textTheme.titleSmall?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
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
      ),
    );
  }
}
