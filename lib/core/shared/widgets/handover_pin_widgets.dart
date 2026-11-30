import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/shared/widgets/app_bottom_sheet_scaffold.dart';
import 'package:surplus_share/core/shared/widgets/handover_qr_sheet.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/handover_qr_codec.dart';
import 'package:surplus_share/features/auth/presentation/widgets/auth_submit_button.dart';
import 'package:surplus_share/features/reservation/domain/policy/reservation_policy.dart';

/// Shared banner displaying a 6-digit handover PIN with QR modal and copy CTA.
class HandoverPinBanner extends StatelessWidget {
  const new({
    required this.label,
    required this.orderCode,
    required this.pin,
    required this.qrTitle,
    this.subtitle,
    this.onPinCopied,
    this.onQrCopied,
    this.largePin = false,
    super.key,
  });

  final String label;
  final String orderCode;
  final String pin;
  final String qrTitle;
  final String? subtitle;
  final VoidCallback? onPinCopied;
  final VoidCallback? onQrCopied;
  final bool largePin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final pinStyle = (largePin ? textTheme.headlineSmall : textTheme.titleLarge)
        ?.copyWith(
          color: colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w700,
          letterSpacing: 4,
        );

    return Semantics(
      label: '$label $pin',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: largePin ? AppSpacing.lg : AppSpacing.md,
          vertical: largePin ? AppSpacing.md : AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer,
          borderRadius: AppRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: textTheme.labelSmall?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(pin, style: pinStyle),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Tampilkan QR Code',
              onPressed: () => showAppBottomSheet<void>(
                context: context,
                builder: (_) => HandoverQrSheet(
                  title: qrTitle,
                  orderCode: orderCode,
                  pin: pin,
                  subtitle: subtitle,
                  onCopied: onQrCopied ?? onPinCopied,
                ),
              ),
              icon: Icon(
                Icons.qr_code_2_rounded,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
            IconButton(
              tooltip: 'Salin PIN',
              onPressed: () {
                unawaited(HapticFeedback.lightImpact());
                unawaited(Clipboard.setData(ClipboardData(text: pin)));
                onPinCopied?.call();
              },
              icon: Icon(
                Icons.copy_rounded,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared 6-digit PIN input + QR clipboard paste quick-fill + submit button.
class HandoverPinFormSection extends StatelessWidget {
  const new({
    required this.controller,
    required this.fieldLabel,
    required this.buttonLabel,
    required this.isLoading,
    required this.onPasteQr,
    required this.onSubmit,
    this.inputKey,
    this.pasteKey,
    this.submitKey,
    super.key,
  });

  static final RegExp _pinRegex = RegExp(
    '^\\d{${ReservationPolicy.pinLength}}\$',
  );

  final TextEditingController controller;
  final String fieldLabel;
  final String buttonLabel;
  final bool isLoading;
  final VoidCallback onPasteQr;
  final VoidCallback onSubmit;
  final Key? inputKey;
  final Key? pasteKey;
  final Key? submitKey;

  /// Parses clipboard QR text (`ORDER_CODE|PIN`), validates optional
  /// [expectedOrderCode], and fills [controller] on success.
  /// Returns `(ok, message)` for user feedback.
  static Future<({bool ok, String message})> pasteQrFromClipboard({
    required TextEditingController controller,
    String? expectedOrderCode,
  }) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    final decoded = HandoverQrCodec.decode(raw);
    if (decoded == null) {
      return (ok: false, message: 'Clipboard bukan format Kode QR (KODE|PIN).');
    }
    if (expectedOrderCode != null &&
        decoded.orderCode != expectedOrderCode.toUpperCase()) {
      return (
        ok: false,
        message:
            'Kode pesanan QR (#${decoded.orderCode}) tidak cocok dengan '
            '#$expectedOrderCode.',
      );
    }
    controller.text = decoded.pin;
    return (
      ok: true,
      message: 'PIN diisi otomatis dari Kode QR #${decoded.orderCode}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: inputKey,
          controller: controller,
          enabled: !isLoading,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: ReservationPolicy.pinLength,
          decoration: InputDecoration(
            labelText: fieldLabel,
            prefixIcon: const Icon(Icons.pin_outlined),
          ),
          validator: (value) {
            final digits = value?.trim() ?? '';
            if (!_pinRegex.hasMatch(digits)) {
              return 'PIN harus terdiri dari '
                  '${ReservationPolicy.pinLength} digit angka.';
            }
            return null;
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: pasteKey,
            onPressed: isLoading ? null : onPasteQr,
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
            label: const Text('Tempel Kode QR (Kode + PIN)'),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AuthSubmitButton(
          key: submitKey,
          label: buttonLabel,
          isLoading: isLoading,
          onPressed: onSubmit,
        ),
      ],
    );
  }
}
