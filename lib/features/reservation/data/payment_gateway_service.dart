import 'package:dio/dio.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/features/reservation/domain/models/payment_session.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';
import 'package:uuid/uuid.dart';

/// Abstraction for generating hosted WebView checkout sessions (QRIS/e-Wallet).
abstract interface class PaymentGatewayService {
  Future<PaymentSession> createCheckoutSession({
    required String reservationId,
    required PaymentMethod method,
    required int amount,
    required DateTime expiresAt,
  });
}

/// Production Xendit Payment Session client (`POST /reservations/:id/pay`).
class RemotePaymentGatewayService implements PaymentGatewayService {
  const new({required this._dio});

  final Dio _dio;

  @override
  Future<PaymentSession> createCheckoutSession({
    required String reservationId,
    required PaymentMethod method,
    required int amount,
    required DateTime expiresAt,
  }) async {
    final response = await _dio.post<dynamic>(
      ApiEndpoints.payReservation(reservationId),
    );
    final map = ApiResponseParser.unwrapMap(response.data);
    final rawUrl =
        map['paymentUrl'] ?? map['checkoutUrl'] ?? map['checkout_url'];
    if (rawUrl is! String || rawUrl.trim().isEmpty) {
      throw const FormatException('URL pembayaran Xendit tidak tersedia.');
    }
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException(
        'URL pembayaran tidak aman; wajib menggunakan HTTPS.',
      );
    }
    final rawExp = map['expiresAt'] ?? map['expires_at'];
    final parsedExp = rawExp is String
        ? DateTime.tryParse(rawExp)?.toUtc()
        : null;
    return PaymentSession(
      sessionId: (map['sessionId'] as String?) ?? 'xendit-$reservationId',
      checkoutUrl: uri,
      method: method,
      amount: amount,
      expiresAt: parsedExp ?? expiresAt.toUtc(),
    );
  }
}

/// Local/debug stub producing valid HTTPS checkout URLs for WebView testing.
class StubPaymentGatewayService implements PaymentGatewayService {
  const new({
    this._checkoutHost = 'pay.surplusshare.id',
    this._uuid = const Uuid(),
  });

  final String _checkoutHost;
  final Uuid _uuid;

  @override
  Future<PaymentSession> createCheckoutSession({
    required String reservationId,
    required PaymentMethod method,
    required int amount,
    required DateTime expiresAt,
  }) async {
    final sessionId = 'pay-${_uuid.v4()}';
    final checkoutUrl = Uri.https(
      _checkoutHost,
      '/checkout/$sessionId',
      <String, String>{
        'reservation_id': reservationId,
        'method': method.name,
        'amount': '$amount',
      },
    );

    return PaymentSession(
      sessionId: sessionId,
      checkoutUrl: checkoutUrl,
      method: method,
      amount: amount,
      expiresAt: expiresAt.toUtc(),
    );
  }
}
