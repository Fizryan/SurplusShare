import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/shared/widgets/handover_pin_widgets.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/distribution/presentation/widgets/distribution_route_map_sheet.dart';

class DistributionTaskCard extends StatelessWidget {
  const new({
    required this.task,
    required this.isBusy,
    this.showPickupPin = false,
    this.showDeliveryPin = false,
    this.onPinCopied,
    this.onOrderCodeCopied,
    this.onAddressCopied,
    this.onAccept,
    this.onMarkPickedUp,
    this.onMarkDelivered,
    this.onClaimSelfPickup,
    this.onCompleteSelfPickup,
    this.onCancel,
    this.onRate,
    this.hasRated = false,
    super.key,
  });

  final DistributionTask task;
  final bool isBusy;
  final bool showPickupPin;
  final bool showDeliveryPin;
  final VoidCallback? onPinCopied;
  final VoidCallback? onOrderCodeCopied;
  final ValueChanged<String>? onAddressCopied;
  final VoidCallback? onAccept;
  final VoidCallback? onMarkPickedUp;
  final VoidCallback? onMarkDelivered;
  final VoidCallback? onClaimSelfPickup;
  final VoidCallback? onCompleteSelfPickup;
  final VoidCallback? onCancel;
  final VoidCallback? onRate;
  final bool hasRated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final distanceKm = task.storeLocation.distanceInKmTo(
      task.recipientLocation,
    );

    final (statusLabel, statusTone) = switch (task.status) {
      DistributionStatus.open => ('Menunggu Relawan', AppChipTone.secondary),
      DistributionStatus.accepted => (
        task.isSelfPickup ? 'Diambil Penerima' : 'Diambil Relawan',
        AppChipTone.primary,
      ),
      DistributionStatus.pickedUp => ('Sedang Diantar', AppChipTone.tertiary),
      DistributionStatus.delivered => ('Terkirim', AppChipTone.primary),
      DistributionStatus.cancelled => ('Dibatalkan', AppChipTone.error),
    };

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tooltip(
                message: 'Ketuk untuk menyalin kode distribusi',
                child: InkWell(
                  borderRadius: AppRadius.circular(AppRadius.sm),
                  onTap: () {
                    unawaited(HapticFeedback.lightImpact());
                    unawaited(
                      Clipboard.setData(ClipboardData(text: task.orderCode)),
                    );
                    onOrderCodeCopied?.call();
                  },
                  child: AppStatusChip(
                    label: '#${task.orderCode}',
                    icon: Icons.tag_rounded,
                    tone: AppChipTone.primary,
                  ),
                ),
              ),
              AppStatusChip(
                label: statusLabel,
                icon: Icons.local_shipping_outlined,
                tone: statusTone,
              ),
              if (task.isSelfPickup)
                const AppStatusChip(
                  label: 'Ambil Sendiri',
                  icon: Icons.directions_walk_rounded,
                  tone: AppChipTone.tertiary,
                ),
              AppStatusChip(
                label:
                    '${task.portions} porsi • '
                    '${distanceKm.toStringAsFixed(1)} km',
                icon: Icons.inventory_2_outlined,
              ),
              if (hasRated)
                const AppStatusChip(
                  label: 'Sudah Dinilai',
                  icon: Icons.star_rounded,
                  tone: AppChipTone.primary,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            task.listingTitle,
            style: textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _RouteLine(
            icon: Icons.storefront_outlined,
            color: colorScheme.primary,
            prefix: 'Pickup',
            place: task.partnerName,
            address: task.storeAddress,
            onCopy: onAddressCopied == null
                ? null
                : () => onAddressCopied!(task.storeAddress),
          ),
          const SizedBox(height: AppSpacing.xs),
          _RouteLine(
            icon: Icons.volunteer_activism_outlined,
            color: colorScheme.tertiary,
            prefix: 'Drop-off',
            place: task.recipientName,
            address: task.recipientAddress,
            onCopy: onAddressCopied == null
                ? null
                : () => onAddressCopied!(task.recipientAddress),
          ),
          if (task.volunteerName != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Relawan: ${task.volunteerName}',
              style: textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (showPickupPin &&
              task.status == DistributionStatus.accepted &&
              task.pickupPin != null) ...[
            const SizedBox(height: AppSpacing.sm),
            HandoverPinBanner(
              label: task.isSelfPickup
                  ? 'PIN Pickup untuk Penerima (Berikan saat ambil di toko)'
                  : 'PIN Pickup untuk Relawan (Berikan saat ambil di toko)',
              orderCode: task.orderCode,
              qrTitle: 'QR Distribusi',
              subtitle: task.listingTitle,
              pin: task.pickupPin!,
              onPinCopied: onPinCopied,
            ),
          ],
          if (showDeliveryPin &&
              task.status == DistributionStatus.pickedUp &&
              task.deliveryPin != null) ...[
            const SizedBox(height: AppSpacing.sm),
            HandoverPinBanner(
              label: 'PIN Terima Paket (Berikan saat relawan tiba)',
              orderCode: task.orderCode,
              qrTitle: 'QR Distribusi',
              subtitle: task.listingTitle,
              pin: task.deliveryPin!,
              onPinCopied: onPinCopied,
            ),
          ],
          if (onMarkPickedUp != null || onCompleteSelfPickup != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Sebutkan #${task.orderCode} & minta 6 digit PIN Pickup dari '
              'kasir ${task.partnerName} saat mengambil paket.',
              style: textTheme.bodySmall?.copyWith(color: colorScheme.primary),
            ),
          ] else if (onMarkDelivered != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Sebutkan #${task.orderCode} & minta 6 digit PIN Terima dari '
              'pengurus ${task.recipientName} saat paket diserahkan.',
              style: textTheme.bodySmall?.copyWith(color: colorScheme.tertiary),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: () => showAppBottomSheet<void>(
                  context: context,
                  builder: (_) => DistributionRouteMapSheet(task: task),
                ),
                icon: const Icon(Icons.map_outlined, size: 16),
                label: const Text('Lihat Peta'),
              ),
              if (onRate != null)
                OutlinedButton.icon(
                  onPressed: isBusy ? null : onRate,
                  icon: const Icon(Icons.star_outline_rounded, size: 16),
                  label: const Text('Beri Rating / Lapor'),
                ),
              if (onCancel != null)
                OutlinedButton(
                  onPressed: isBusy ? null : onCancel,
                  child: const Text('Batalkan'),
                ),
              if (onClaimSelfPickup != null)
                FilledButton.tonalIcon(
                  onPressed: isBusy ? null : onClaimSelfPickup,
                  icon: const Icon(Icons.storefront_outlined, size: 16),
                  label: const Text('Ambil Sendiri ke Toko'),
                ),
              if (onCompleteSelfPickup != null)
                FilledButton.icon(
                  onPressed: isBusy ? null : onCompleteSelfPickup,
                  icon: const Icon(Icons.pin_outlined, size: 16),
                  label: const Text('Konfirmasi Ambil di Toko'),
                ),
              if (onAccept != null)
                FilledButton(
                  onPressed: isBusy ? null : onAccept,
                  child: const Text('Ambil Tugas'),
                ),
              if (onMarkPickedUp != null)
                FilledButton.icon(
                  onPressed: isBusy ? null : onMarkPickedUp,
                  icon: const Icon(Icons.pin_outlined, size: 16),
                  label: const Text('Konfirmasi Pickup'),
                ),
              if (onMarkDelivered != null)
                FilledButton.icon(
                  onPressed: isBusy ? null : onMarkDelivered,
                  icon: const Icon(Icons.pin_outlined, size: 16),
                  label: const Text('Selesai Diantar'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RouteLine extends StatelessWidget {
  const new({
    required this.icon,
    required this.color,
    required this.prefix,
    required this.place,
    required this.address,
    this.onCopy,
  });

  final IconData icon;
  final Color color;
  final String prefix;
  final String place;
  final String address;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return InkWell(
      borderRadius: AppRadius.circular(AppRadius.sm),
      onTap: onCopy == null
          ? null
          : () {
              unawaited(HapticFeedback.lightImpact());
              unawaited(Clipboard.setData(ClipboardData(text: address)));
              onCopy!();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                '$prefix: $place — $address',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (onCopy != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.copy_rounded,
                size: 14,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
