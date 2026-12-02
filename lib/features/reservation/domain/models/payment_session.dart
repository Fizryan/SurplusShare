import 'package:flutter/foundation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';

@immutable
class PaymentSession {
  const new({
    required this.sessionId,
    required this.checkoutUrl,
    required this.method,
    required this.amount,
    required this.expiresAt,
  });

  factory fromJson(Map<String, dynamic> json) {
    final rawMethod = json['method'] as String? ?? '';
    final rawUrl =
        json['paymentUrl'] ?? json['checkout_url'] ?? json['checkoutUrl'];
    if (rawUrl is! String || rawUrl.trim().isEmpty) {
      throw const FormatException('URL pembayaran tidak tersedia.');
    }
    final checkoutUrl = Uri.tryParse(rawUrl.trim());
    if (checkoutUrl == null ||
        checkoutUrl.scheme != 'https' ||
        checkoutUrl.host.isEmpty) {
      throw const FormatException(
        'URL pembayaran tidak aman; wajib menggunakan HTTPS.',
      );
    }
    final rawExpires = json['expires_at'] ?? json['expiresAt'];
    final expiresAt = rawExpires is String
        ? DateTime.tryParse(rawExpires)?.toUtc()
        : null;
    if (expiresAt == null) {
      throw const FormatException('Waktu kedaluwarsa pembayaran tidak valid.');
    }
    return PaymentSession(
      sessionId:
          json['session_id'] as String? ?? json['sessionId'] as String? ?? '',
      checkoutUrl: checkoutUrl,
      method: PaymentMethod.values.firstWhere(
        (e) => e.name == rawMethod,
        orElse: () => PaymentMethod.qris,
      ),
      amount: (json['amount'] as num?)?.toInt() ?? 0,
      expiresAt: expiresAt,
    );
  }

  final String sessionId;
  final Uri checkoutUrl;
  final PaymentMethod method;
  final int amount;
  final DateTime expiresAt;

  bool get isSecureUrl =>
      checkoutUrl.scheme == 'https' && checkoutUrl.host.isNotEmpty;

  bool isExpired({DateTime? now}) {
    final reference = (now ?? DateTime.now()).toUtc();
    return !reference.isBefore(expiresAt.toUtc());
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PaymentSession &&
        other.sessionId == sessionId &&
        other.checkoutUrl == checkoutUrl &&
        other.method == method &&
        other.amount == amount &&
        other.expiresAt == expiresAt;
  }

  @override
  int get hashCode =>
      Object.hash(sessionId, checkoutUrl, method, amount, expiresAt);
}
