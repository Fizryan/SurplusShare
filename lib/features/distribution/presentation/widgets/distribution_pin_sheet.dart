import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/features/distribution/presentation/provider/distribution_provider.dart';

enum DistributionPinMode { pickup, delivery, selfPickup }

/// Unified 1-tap distribution handover confirmation sheet aligned with
/// OpenAPI 3.1.0 across both Demo and Production modes (distribution pickup
/// and delivery endpoints do not require a separate PIN).
class DistributionPinSheet extends ConsumerStatefulWidget {
  const new({
    required this.taskId,
    required this.listingTitle,
    required this.counterpartyName,
    required this.mode,
    this.orderCode,
    super.key,
  });

  final String taskId;
  final String listingTitle;
  final String counterpartyName;
  final DistributionPinMode mode;
  final String? orderCode;

  @override
  ConsumerState<DistributionPinSheet> createState() =>
      _DistributionPinSheetState();
}

class _DistributionPinSheetState extends ConsumerState<DistributionPinSheet> {
  Future<void> _submit() async {
    final notifier = ref.read(distributionNotifierProvider.notifier);

    final ok = switch (widget.mode) {
      DistributionPinMode.pickup => await notifier.markPickedUp(
        taskId: widget.taskId,
        pin: '',
      ),
      DistributionPinMode.delivery => await notifier.markDelivered(
        taskId: widget.taskId,
        pin: '',
      ),
      DistributionPinMode.selfPickup => await notifier.completeSelfPickup(
        taskId: widget.taskId,
        pin: '',
      ),
    };
    if (!mounted) return;

    final snack = ref.read(snackbarServiceProvider);
    if (ok) {
      final successText = switch (widget.mode) {
        DistributionPinMode.pickup =>
          'Pickup dikonfirmasi! Silakan antar paket ke penerima.',
        DistributionPinMode.delivery =>
          'Pengantaran selesai! Paket telah diterima lembaga tujuan.',
        DistributionPinMode.selfPickup =>
          'Pengambilan selesai! Paket berhasil diambil langsung dari toko.',
      };
      snack.showSuccess(successText);
      context.safePop(true);
    } else {
      snack.showError(
        ref.read(distributionNotifierProvider).failure?.message ??
            'Konfirmasi serah terima distribusi gagal.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isLoading = ref.watch(
      distributionNotifierProvider.select((s) => s.isLoading),
    );
    final title = switch (widget.mode) {
      DistributionPinMode.pickup => 'Konfirmasi Pickup dari Toko',
      DistributionPinMode.delivery => 'Konfirmasi Paket Diterima',
      DistributionPinMode.selfPickup => 'Konfirmasi Ambil Sendiri',
    };
    final description = switch (widget.mode) {
      DistributionPinMode.pickup =>
        'Pastikan paket makanan sudah Anda terima dari '
            '${widget.counterpartyName} dalam kondisi baik sebelum diantar.',
      DistributionPinMode.delivery =>
        'Pastikan seluruh porsi sudah diserahkan langsung kepada '
            '${widget.counterpartyName}.',
      DistributionPinMode.selfPickup =>
        'Pastikan seluruh porsi telah diterima langsung dari '
            '${widget.counterpartyName}.',
    };
    final buttonLabel = switch (widget.mode) {
      DistributionPinMode.pickup => 'Konfirmasi Pickup Paket',
      DistributionPinMode.delivery => 'Selesaikan Pengantaran',
      DistributionPinMode.selfPickup => 'Konfirmasi Ambil di Toko',
    };
    final codePrefix = widget.orderCode != null
        ? '#${widget.orderCode} • '
        : '';

    return AppBottomSheetScaffold(
      title: title,
      subtitle:
          '$codePrefix${widget.listingTitle} • ${widget.counterpartyName}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: AppRadius.circular(AppRadius.md),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.verified_outlined,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    description,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: isLoading ? null : () => context.safePop(false),
                  child: const Text('Batal'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  key: const Key('distribution_pin_submit'),
                  onPressed: isLoading ? null : _submit,
                  icon: isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.check_circle_outline_rounded,
                          size: 18,
                        ),
                  label: Text(buttonLabel),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
