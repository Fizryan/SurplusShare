import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/shared/widgets/app_surface_card.dart';
import 'package:surplus_share/core/shared/widgets/handover_pin_widgets.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';

class ReservationCard extends StatelessWidget {
  const new({
    required this.reservation,
    this.now,
    this.isBusy = false,
    this.showPickupPin = true,
    this.onConfirmPayment,
    this.onCancel,
    this.onValidatePin,
    this.onPinCopied,
    this.onOrderCodeCopied,
    this.onRate,
    this.onPaymentExpired,
    this.hasRated = false,
    super.key,
  });

  final Reservation reservation;
  final DateTime? now;
  final bool isBusy;
  final bool showPickupPin;
  final VoidCallback? onConfirmPayment;
  final VoidCallback? onCancel;
  final VoidCallback? onValidatePin;
  final VoidCallback? onPinCopied;
  final VoidCallback? onOrderCodeCopied;
  final VoidCallback? onRate;
  final VoidCallback? onPaymentExpired;
  final bool hasRated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final status = reservation.effectiveStatus(now: now);

    final (statusLabel, statusTone) = switch (status) {
      ReservationStatus.pendingPayment => (
        'Menunggu Pembayaran',
        AppChipTone.secondary,
      ),
      ReservationStatus.confirmed => ('Siap Diambil', AppChipTone.primary),
      ReservationStatus.completed => ('Selesai', AppChipTone.tertiary),
      ReservationStatus.cancelled => ('Dibatalkan', AppChipTone.neutral),
      ReservationStatus.expired => ('Kedaluwarsa', AppChipTone.error),
    };

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              Tooltip(
                message: 'Ketuk untuk menyalin kode pesanan',
                child: InkWell(
                  borderRadius: AppRadius.circular(AppRadius.sm),
                  onTap: () {
                    unawaited(HapticFeedback.lightImpact());
                    unawaited(
                      Clipboard.setData(
                        ClipboardData(text: reservation.orderCode),
                      ),
                    );
                    onOrderCodeCopied?.call();
                  },
                  child: AppStatusChip(
                    label: '#${reservation.orderCode}',
                    icon: Icons.tag_rounded,
                    tone: AppChipTone.primary,
                  ),
                ),
              ),
              AppStatusChip(label: statusLabel, tone: statusTone),
              if (status == ReservationStatus.pendingPayment)
                _PaymentCountdownChip(
                  reservationId: reservation.id,
                  expiresAt: reservation.paymentExpiresAt,
                  initialNow: now,
                  onExpired: onPaymentExpired,
                ),
              AppStatusChip(
                label: reservation.channel == ListingChannel.donation
                    ? 'Donasi • ${reservation.quantity} porsi'
                    : '${AppFormatters.formatRupiah(reservation.totalAmount)} '
                          '• ${reservation.quantity} porsi',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            reservation.listingTitle,
            style: textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Jendela ambil: ${reservation.pickupWindow.formatWindowRange()}',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (status == ReservationStatus.pendingPayment &&
              reservation.paymentSession != null) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: AppRadius.circular(AppRadius.md),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Link Pembayaran '
                    '(${reservation.paymentSession!.method.name.toUpperCase()}'
                    ')',
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    reservation.paymentSession!.checkoutUrl.toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (showPickupPin &&
              status == ReservationStatus.confirmed &&
              reservation.pickupPin != null) ...[
            const SizedBox(height: AppSpacing.md),
            HandoverPinBanner(
              label: 'Kode PIN Serah Terima',
              orderCode: reservation.orderCode,
              pin: reservation.pickupPin!,
              qrTitle: 'QR Serah Terima',
              subtitle: reservation.listingTitle,
              largePin: true,
              onPinCopied: onPinCopied,
            ),
          ],
          if (status == ReservationStatus.completed &&
              (reservation.receipt != null || hasRated)) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                if (reservation.receipt != null)
                  AppStatusChip(
                    label: 'Bukti: ${reservation.receipt!.receiptId}',
                    icon: Icons.verified_rounded,
                    tone: AppChipTone.tertiary,
                  ),
                if (hasRated)
                  const AppStatusChip(
                    label: 'Sudah Dinilai',
                    icon: Icons.star_rounded,
                    tone: AppChipTone.primary,
                  ),
              ],
            ),
          ],
          if (onConfirmPayment != null ||
              onCancel != null ||
              onValidatePin != null ||
              onRate != null) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.end,
              children: [
                if (onRate != null)
                  OutlinedButton.icon(
                    onPressed: isBusy ? null : onRate,
                    icon: const Icon(Icons.star_outline_rounded, size: 18),
                    label: const Text('Beri Rating / Lapor'),
                  ),
                if (onCancel != null)
                  OutlinedButton(
                    onPressed: isBusy ? null : onCancel,
                    child: const Text('Batalkan'),
                  ),
                if (onConfirmPayment != null)
                  FilledButton(
                    onPressed: isBusy ? null : onConfirmPayment,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 40),
                    ),
                    child: const Text('Konfirmasi Bayar'),
                  ),
                if (onValidatePin != null)
                  FilledButton.icon(
                    onPressed: isBusy ? null : onValidatePin,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 40),
                    ),
                    icon: const Icon(Icons.pin_outlined, size: 18),
                    label: const Text('Validasi PIN'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentCountdownChip extends StatefulWidget {
  const new({
    required this.reservationId,
    required this.expiresAt,
    this.initialNow,
    this.onExpired,
  });

  final String reservationId;
  final DateTime expiresAt;
  final DateTime? initialNow;
  final VoidCallback? onExpired;

  @override
  State<_PaymentCountdownChip> createState() => _PaymentCountdownChipState();
}

class _PaymentCountdownChipState extends State<_PaymentCountdownChip> {
  Timer? _timer;
  late DateTime _now;
  bool _expiredFired = false;

  bool get _isTestEnv =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    _now = (widget.initialNow ?? DateTime.now()).toUtc();
    _checkExpired();
    _startTimerIfNeeded();
  }

  void _startTimerIfNeeded() {
    _timer?.cancel();
    if (_isTestEnv || _expiredFired) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (!TickerMode.valuesOf(context).enabled) return;
      setState(() => _now = DateTime.now().toUtc());
      _checkExpired();
    });
  }

  @override
  void didUpdateWidget(covariant _PaymentCountdownChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reservationId != widget.reservationId ||
        oldWidget.expiresAt != widget.expiresAt) {
      _now = (widget.initialNow ?? DateTime.now()).toUtc();
      _expiredFired = false;
      _checkExpired();
      _startTimerIfNeeded();
    }
  }

  void _checkExpired() {
    if (_expiredFired) return;
    if (!_now.isBefore(widget.expiresAt.toUtc())) {
      _expiredFired = true;
      _timer?.cancel();
      final callback = widget.onExpired;
      if (callback != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) callback();
        });
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.expiresAt.toUtc().difference(_now);
    final safeRemaining = remaining.isNegative ? Duration.zero : remaining;
    final mins = safeRemaining.inMinutes.toString().padLeft(2, '0');
    final secs = (safeRemaining.inSeconds % 60).toString().padLeft(2, '0');
    final isUrgent = safeRemaining.inMinutes < 3;

    return AppStatusChip(
      key: Key('reservation_payment_countdown_${widget.reservationId}'),
      label: 'Batas bayar: $mins:$secs',
      icon: Icons.timer_outlined,
      tone: isUrgent ? AppChipTone.error : AppChipTone.secondary,
    );
  }
}
