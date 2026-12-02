import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/core/shared/widgets/app_empty_state.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/kyc/domain/models/kyc_application.dart';
import 'package:surplus_share/features/kyc/domain/policy/kyc_quota_policy.dart';
import 'package:surplus_share/features/kyc/presentation/provider/kyc_provider.dart';
import 'package:surplus_share/features/kyc/presentation/widgets/kyc_document_preview_gallery.dart';

/// Dedicated full-screen Admin KYC verification queue with search, role
/// filter chips, pull-to-refresh, and approve/reject actions so large queues
/// never crowd the Impact & Profile tab.
class AdminKycQueueScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AdminKycQueueScreen> createState() =>
      _AdminKycQueueScreenState();
}

class _AdminKycQueueScreenState extends ConsumerState<AdminKycQueueScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  AppRole? _roleFilter;

  @override
  void initState() {
    super.initState();
    unawaited(
      Future.microtask(() async {
        if (!mounted) return;
        final state = ref.read(kycNotifierProvider);
        if (state.pendingApplications.isEmpty && !state.isLoading) {
          await ref
              .read(kycNotifierProvider.notifier)
              .loadPendingApplications();
        }
      }),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _approveKyc(KycApplication app) async {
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

  Future<void> _rejectKycDialog(String applicationId) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _RejectKycReasonDialog(),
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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final pendingApplications = ref.watch(
      kycNotifierProvider.select((s) => s.pendingApplications),
    );
    final isLoading = ref.watch(kycNotifierProvider.select((s) => s.isLoading));
    final normalizedQuery = _query.trim().toLowerCase();

    final filtered = [
      for (final app in pendingApplications)
        if ((_roleFilter == null ||
                (app.requestedRole ?? AppRole.verifiedRecipient) ==
                    _roleFilter) &&
            (normalizedQuery.isEmpty ||
                app.organizationName.toLowerCase().contains(normalizedQuery) ||
                app.address.toLowerCase().contains(normalizedQuery)))
          app,
    ];

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Antrean Verifikasi Lembaga'),
            Text(
              pendingApplications.isEmpty
                  ? 'Semua pengajuan telah ditinjau'
                  : '${pendingApplications.length} pengajuan menunggu',
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('admin_kyc_reload_button'),
            tooltip: 'Muat ulang antrean verifikasi',
            onPressed: isLoading
                ? null
                : () => ref
                      .read(kycNotifierProvider.notifier)
                      .loadPendingApplications(),
            icon: isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xs,
                ),
                child: TextField(
                  key: const Key('admin_kyc_search_field'),
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Cari nama lembaga atau alamat...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            tooltip: 'Bersihkan pencarian',
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          )
                        : null,
                  ),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    ChoiceChip(
                      key: const Key('admin_kyc_filter_all'),
                      label: Text('Semua (${pendingApplications.length})'),
                      selected: _roleFilter == null,
                      onSelected: (_) => setState(() => _roleFilter = null),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    for (final role in const [
                      AppRole.donorPartner,
                      AppRole.verifiedRecipient,
                      AppRole.volunteer,
                    ]) ...[
                      ChoiceChip(
                        key: Key('admin_kyc_filter_${role.name}'),
                        label: Text(AppFormatters.roleLabel(role)),
                        selected: _roleFilter == role,
                        onSelected: (_) => setState(() => _roleFilter = role),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => ref
                      .read(kycNotifierProvider.notifier)
                      .loadPendingApplications(),
                  child: filtered.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            SizedBox(
                              height: 360,
                              child: AppEmptyState(
                                icon: Icons.fact_check_outlined,
                                title: pendingApplications.isEmpty
                                    ? 'Antrean Verifikasi Kosong'
                                    : 'Tidak Ada Pengajuan Cocok',
                                subtitle: pendingApplications.isEmpty
                                    ? 'Semua pengajuan verifikasi lembaga '
                                          'telah ditinjau.'
                                    : 'Coba ubah kata kunci pencarian atau '
                                          'filter peran.',
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.md),
                          itemBuilder: (_, index) {
                            final app = filtered[index];
                            final category =
                                AppFormatters.recipientCategoryLabel(
                                  app.category,
                                );
                            return AppSurfaceCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      AppStatusChip(
                                        label: AppFormatters.roleLabel(
                                          app.requestedRole ??
                                              AppRole.verifiedRecipient,
                                        ),
                                        tone: AppChipTone.primary,
                                      ),
                                      const Spacer(),
                                      Text(
                                        AppFormatters.formatWibDate(
                                          app.submittedAt,
                                        ),
                                        style: textTheme.labelSmall?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    app.organizationName,
                                    style: textTheme.titleSmall?.copyWith(
                                      color: colorScheme.onSurface,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$category • '
                                    '${app.beneficiaryCount} penerima',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (app.address.trim().isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      app.address,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                  if (app.previewImageUrls.isNotEmpty) ...[
                                    const SizedBox(height: AppSpacing.sm),
                                    KycDocumentPreviewGallery(
                                      imageUrls: app.previewImageUrls,
                                    ),
                                  ],
                                  if (app.documents.isNotEmpty) ...[
                                    const SizedBox(height: AppSpacing.xs),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.attach_file_rounded,
                                          size: 14,
                                          color: colorScheme.primary,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${app.documents.length} dokumen '
                                          'verifikasi terlampir',
                                          style: textTheme.labelSmall?.copyWith(
                                            color: colorScheme.primary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: AppSpacing.md),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: isLoading
                                              ? null
                                              : () => _rejectKycDialog(app.id),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: colorScheme.error,
                                          ),
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Tolak'),
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                      Expanded(
                                        child: FilledButton.icon(
                                          onPressed: isLoading
                                              ? null
                                              : () => _approveKyc(app),
                                          icon: const Icon(
                                            Icons.check_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Setujui'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RejectKycReasonDialog extends StatefulWidget {
  const new();

  @override
  State<_RejectKycReasonDialog> createState() => _RejectKycReasonDialogState();
}

class _RejectKycReasonDialogState extends State<_RejectKycReasonDialog> {
  final _controller = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Alasan penolakan wajib diisi.');
      return;
    }
    context.safePop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tolak Pengajuan Verifikasi'),
      content: TextField(
        controller: _controller,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) {
          if (_errorText != null) setState(() => _errorText = null);
        },
        decoration: InputDecoration(
          labelText: 'Alasan Penolakan',
          hintText: 'Mis. Dokumen legalitas belum jelas',
          errorText: _errorText,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => context.safePop(),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Tolak')),
      ],
    );
  }
}
