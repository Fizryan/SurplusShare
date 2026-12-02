import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/reservation/data/reservation_repository.dart';
import 'package:surplus_share/features/reservation/domain/models/handover_receipt.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_failure.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';
import 'package:surplus_share/features/reservation/domain/policy/reservation_policy.dart';

class RemoteReservationRepository implements ReservationRepository {
  const new({required this._dio});

  final Dio _dio;

  @override
  Future<Either<ReservationFailure, Reservation>> createDiscountReservation({
    required SurplusListing listing,
    required String customerId,
    required int quantity,
    required PaymentMethod paymentMethod,
  }) {
    return _postSingle(
      ApiEndpoints.reservations,
      data: <String, dynamic>{'listingId': listing.id, 'qty': quantity},
    );
  }

  @override
  Future<Either<ReservationFailure, Reservation>> createDonationReservation({
    required SurplusListing listing,
    required String customerId,
    required int quantity,
    bool bypassQuota = false,
  }) {
    return _postSingle(
      ApiEndpoints.reservations,
      data: <String, dynamic>{'listingId': listing.id, 'qty': quantity},
    );
  }

  @override
  Future<Either<ReservationFailure, Reservation>> confirmPayment({
    required String reservationId,
  }) {
    // Payment confirmation arrives asynchronously via Xendit webhook;
    // client polls GET /reservations/:id per Backend SPEC 2.4.3.
    return getReservationById(reservationId);
  }

  @override
  Future<Either<ReservationFailure, Reservation>> cancelReservation({
    required String reservationId,
  }) {
    return _postSingle(ApiEndpoints.cancelReservation(reservationId));
  }

  @override
  Future<Either<ReservationFailure, Reservation>> validatePickupPin({
    required String reservationId,
    required String pin,
    required String staffId,
  }) {
    return _postSingle(
      ApiEndpoints.validateReservationPin(reservationId),
      data: <String, dynamic>{'pin': pin},
    );
  }

  @override
  Future<Either<ReservationFailure, List<Reservation>>> getReservationsForUser(
    String userId,
  ) {
    return _getList(ApiEndpoints.reservations);
  }

  @override
  Future<Either<ReservationFailure, List<Reservation>>>
  getReservationsForPartner(String partnerId) {
    return _getList(ApiEndpoints.partnerReservations);
  }

  @override
  Future<Either<ReservationFailure, Reservation>> getReservationById(
    String reservationId,
  ) async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.reservationById(reservationId),
      );
      return right(
        Reservation.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const ReservationValidationFailure(
          'Gagal memproses data reservasi. Silakan coba lagi.',
        ),
      );
    }
  }

  @override
  Future<Either<ReservationFailure, String>> revealPickupPin({
    required String reservationId,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.reservationPin(reservationId),
      );
      final map = ApiResponseParser.unwrapMap(response.data);
      final pin = map['pin']?.toString().trim();
      if (pin == null || pin.isEmpty) {
        return left(
          const ReservationValidationFailure('PIN tidak ditemukan di respons.'),
        );
      }
      return right(pin);
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const ReservationValidationFailure(
          'Gagal memproses data reservasi. Silakan coba lagi.',
        ),
      );
    }
  }

  @override
  Future<Either<ReservationFailure, List<HandoverReceipt>>>
  getPartnerReceipts() {
    return _getReceipts(ApiEndpoints.partnerReceipts);
  }

  @override
  Future<void> reconcileExpired() async {
    // Backend SPEC 2.3 performs lazy expiry automatically on every read/write.
  }

  Future<Either<ReservationFailure, Reservation>> _postSingle(
    String path, {
    Map<String, dynamic>? data,
  }) async {
    try {
      final response = await _dio.post<dynamic>(path, data: data);
      return right(
        Reservation.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const ReservationValidationFailure(
          'Gagal memproses data reservasi. Silakan coba lagi.',
        ),
      );
    }
  }

  Future<Either<ReservationFailure, List<Reservation>>> _getList(
    String path,
  ) async {
    try {
      final response = await _dio.get<dynamic>(path);
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<Reservation>.unmodifiable([
          for (final json in rawList) Reservation.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const ReservationValidationFailure(
          'Gagal memproses data reservasi. Silakan coba lagi.',
        ),
      );
    }
  }

  Future<Either<ReservationFailure, List<HandoverReceipt>>> _getReceipts(
    String path,
  ) async {
    try {
      final response = await _dio.get<dynamic>(path);
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<HandoverReceipt>.unmodifiable([
          for (final json in rawList) HandoverReceipt.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const ReservationValidationFailure(
          'Gagal memproses data reservasi. Silakan coba lagi.',
        ),
      );
    }
  }

  @override
  Future<Either<ReservationFailure, Unit>> unlockPickupPin({
    required String reservationId,
  }) async {
    try {
      await _dio.post<dynamic>(
        ApiEndpoints.unlockReservationPin(reservationId),
      );
      return right(unit);
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object {
      return left(
        const ReservationValidationFailure(
          'Gagal membuka kunci PIN reservasi. Silakan coba lagi.',
        ),
      );
    }
  }

  ReservationFailure _mapError(DioException e) {
    final status = e.response?.statusCode;
    final code = ApiResponseParser.extractErrorCode(e);
    final message = ApiResponseParser.extractErrorMessage(
      e,
      'Gagal memproses reservasi.',
    );

    if (status == 401 || status == 403) {
      return ReservationPermissionDeniedFailure(message);
    }
    if (status == 404) return ReservationNotFoundFailure(message);
    if (code == 'PIN_LOCKED' || status == 423) {
      return PinLockedFailure(message);
    }
    final data = e.response?.data;
    if (status == 409 && data is Map && data['attempts'] is num) {
      final attempts = (data['attempts'] as num).toInt();
      final remaining = (ReservationPolicy.maxPinAttempts - attempts).clamp(
        0,
        ReservationPolicy.maxPinAttempts,
      );
      return InvalidPinFailure(remainingAttempts: remaining);
    }
    if (code == 'INVALID_PIN') {
      final remaining = data is Map && data['remaining_attempts'] is num
          ? (data['remaining_attempts'] as num).toInt()
          : 0;
      return InvalidPinFailure(remainingAttempts: remaining);
    }
    if (code == 'PAYMENT_EXPIRED' || code == 'RESERVATION_EXPIRED') {
      return PaymentExpiredFailure(message);
    }
    return ReservationValidationFailure(message);
  }
}
