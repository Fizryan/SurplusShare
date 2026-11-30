import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/handover_qr_codec.dart';

/// Displays a scannable QR code containing `ORDER_CODE|PIN` plus manual copy.
class HandoverQrSheet extends StatelessWidget {
  const new({
    required this.title,
    required this.orderCode,
    required this.pin,
    this.subtitle,
    this.onCopied,
    super.key,
  });

  final String title;
  final String orderCode;
  final String pin;
  final String? subtitle;
  final VoidCallback? onCopied;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final payload = HandoverQrCodec.encode(orderCode: orderCode, pin: pin);

    return AppBottomSheetScaffold(
      title: title,
      subtitle: subtitle ?? '#$orderCode',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: AppRadius.circular(AppRadius.lg),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: QrImageView(
              data: payload,
              size: 200,
              eyeStyle: const QrEyeStyle(color: Colors.black),
              dataModuleStyle: const QrDataModuleStyle(color: Colors.black),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            '#$orderCode • PIN $pin',
            textAlign: TextAlign.center,
            style: textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Tunjukkan QR Code atau sebutkan Kode Pesanan & 6 digit PIN di '
            'atas untuk verifikasi instan.',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: () {
              unawaited(HapticFeedback.lightImpact());
              unawaited(Clipboard.setData(ClipboardData(text: payload)));
              onCopied?.call();
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Salin Kode QR (Kode + PIN)'),
          ),
        ],
      ),
    );
  }
}
