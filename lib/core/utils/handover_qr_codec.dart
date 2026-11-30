import 'package:surplus_share/features/reservation/domain/policy/reservation_policy.dart';

/// Single Source of Truth codec for Handover QR payloads (`ORDER_CODE|PIN`).
abstract final class HandoverQrCodec {
  static const String _separator = '|';
  static final RegExp _pinRegex = RegExp(
    '^\\d{${ReservationPolicy.pinLength}}\$',
  );

  static String encode({required String orderCode, required String pin}) {
    return '${orderCode.trim().toUpperCase()}$_separator${pin.trim()}';
  }

  static ({String orderCode, String pin})? decode(String raw) {
    final normalized = raw.trim();
    if (normalized.isEmpty) return null;

    final parts = normalized.split(_separator);
    if (parts.length != 2) return null;

    final orderCode = parts[0].trim().toUpperCase();
    final pin = parts[1].trim();
    if (orderCode.isEmpty || !_pinRegex.hasMatch(pin)) {
      return null;
    }
    return (orderCode: orderCode, pin: pin);
  }
}
