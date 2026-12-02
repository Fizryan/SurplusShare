/// Single Source of Truth codec for Handover QR payloads (`ORDER_CODE|PIN`).
abstract final class HandoverQrCodec {
  static const int pinLength = 6;
  static const String _separator = '|';
  static const int maxPayloadLength = 128;
  static final RegExp orderCodeRegex = RegExp(r'^[A-Z0-9_-]{3,32}$');
  static final RegExp pinRegex = RegExp('^\\d{$pinLength}\$');

  static String encode({required String orderCode, required String pin}) {
    return '${orderCode.trim().toUpperCase()}$_separator${pin.trim()}';
  }

  static ({String orderCode, String pin})? decode(String raw) {
    if (raw.length > maxPayloadLength) return null;
    final normalized = raw.trim();
    if (normalized.isEmpty || normalized.length > maxPayloadLength) return null;

    final parts = normalized.split(_separator);
    if (parts.length != 2) return null;

    final orderCode = parts[0].trim().toUpperCase();
    final pin = parts[1].trim();
    if (!orderCodeRegex.hasMatch(orderCode) || !pinRegex.hasMatch(pin)) {
      return null;
    }
    return (orderCode: orderCode, pin: pin);
  }
}
