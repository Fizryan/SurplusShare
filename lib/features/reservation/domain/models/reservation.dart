import 'package:flutter/foundation.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/pickup_window.dart';
import 'package:surplus_share/features/reservation/domain/models/handover_receipt.dart';
import 'package:surplus_share/features/reservation/domain/models/payment_session.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';

@immutable
class Reservation {
  const new({
    required this.id,
    required this.listingId,
    required this.listingTitle,
    required this.partnerId,
    required this.customerId,
    required this.channel,
    required this.quantity,
    required this.totalAmount,
    required this.pickupWindow,
    required this.status,
    required this.createdAt,
    this._orderCode,
    this.paymentSession,
    this.pickupPin,
    this.failedPinAttempts = 0,
    this.receipt,
    this.reviewId,
    this.listingImageUrl,
    this.cancelledById,
  });

  factory fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    final rawOrderCode = (json['orderCode'] ?? json['order_code']) as String?;
    final orderCode = rawOrderCode != null && rawOrderCode.trim().isNotEmpty
        ? rawOrderCode.trim()
        : deriveOrderCode(id);

    final rawChannel =
        (json['listingChannel'] ?? json['listing_channel'] ?? json['channel'])
            as String?;
    final channel = rawChannel != null && rawChannel.trim().isNotEmpty
        ? ListingChannel.fromApiValue(rawChannel)
        : (orderCode.startsWith('DN-')
              ? ListingChannel.donation
              : ListingChannel.discount);

    final rawStatus = json['status'] as String?;
    final createdAt =
        DateTime.tryParse(
          (json['createdAt'] ?? json['created_at'])?.toString() ?? '',
        )?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    final rawWindow = json['pickupWindow'] ?? json['pickup_window'];
    final rawPickupBy = (json['pickupBy'] ?? json['pickup_by'])?.toString();
    final pickupWindow = rawWindow is Map
        ? PickupWindow.fromJson(Map<String, dynamic>.from(rawWindow))
        : PickupWindow(
            start: createdAt,
            end:
                (rawPickupBy != null
                    ? DateTime.tryParse(rawPickupBy)?.toUtc()
                    : null) ??
                createdAt.add(const Duration(hours: 2)),
          );

    final rawPayment = json['paymentSession'] ?? json['payment_session'];
    final rawReceipt = json['receipt'];

    return Reservation(
      id: id,
      orderCode: orderCode,
      listingId: (json['listingId'] ?? json['listing_id']) as String? ?? '',
      listingTitle:
          (json['listingTitle'] ?? json['listing_title'] ?? json['title'])
              as String? ??
          '',
      partnerId: (json['partnerId'] ?? json['partner_id']) as String? ?? '',
      customerId:
          (json['consumerId'] ?? json['customerId'] ?? json['customer_id'])
              as String? ??
          '',
      channel: channel,
      quantity: ((json['qty'] ?? json['quantity']) as num?)?.toInt() ?? 0,
      totalAmount:
          ((json['totalPrice'] ?? json['totalAmount'] ?? json['total_amount'])
                  as num?)
              ?.toInt() ??
          0,
      pickupWindow: pickupWindow,
      status: ReservationStatus.fromApiValue(rawStatus),
      createdAt: createdAt,
      paymentSession: rawPayment is Map
          ? PaymentSession.fromJson(Map<String, dynamic>.from(rawPayment))
          : null,
      pickupPin:
          (json['pin'] ?? json['pickupPin'] ?? json['pickup_pin']) as String?,
      failedPinAttempts:
          ((json['pinAttempts'] ??
                      json['failedPinAttempts'] ??
                      json['failed_pin_attempts'])
                  as num?)
              ?.toInt() ??
          0,
      receipt: rawReceipt is Map
          ? HandoverReceipt.fromJson(Map<String, dynamic>.from(rawReceipt))
          : null,
      reviewId: (json['reviewId'] ?? json['review_id']) as String?,
      listingImageUrl:
          (json['listingImageUrl'] ?? json['listing_image_url']) as String?,
      cancelledById:
          (json['cancelledById'] ?? json['cancelled_by_id']) as String?,
    );
  }

  static const Duration defaultPaymentTimeout = Duration(minutes: 15);

  final String id;
  final String? _orderCode;
  final String listingId;

  String get orderCode => _orderCode ?? deriveOrderCode(id);
  final String listingTitle;
  final String partnerId;
  final String customerId;
  final ListingChannel channel;
  final int quantity;
  final int totalAmount;
  final PickupWindow pickupWindow;
  final ReservationStatus status;
  final DateTime createdAt;
  final PaymentSession? paymentSession;
  final String? pickupPin;
  final int failedPinAttempts;
  final HandoverReceipt? receipt;
  final String? reviewId;
  final String? listingImageUrl;
  final String? cancelledById;

  /// Deadline by which a `pendingPayment` reservation must be paid before it
  /// expires and is automatically cancelled to release held stock.
  DateTime get paymentExpiresAt {
    final sessionExpiry = paymentSession?.expiresAt.toUtc();
    if (sessionExpiry != null) return sessionExpiry;
    final defaultExpiry = createdAt.toUtc().add(defaultPaymentTimeout);
    final pickupEnd = pickupWindow.end.toUtc();
    return defaultExpiry.isBefore(pickupEnd) ? defaultExpiry : pickupEnd;
  }

  ReservationStatus effectiveStatus({DateTime? now}) {
    final reference = (now ?? DateTime.now()).toUtc();
    if (status == ReservationStatus.pendingPayment &&
        !reference.isBefore(paymentExpiresAt)) {
      return ReservationStatus.expired;
    }
    if ((status == ReservationStatus.pendingPayment ||
            status == ReservationStatus.confirmed) &&
        pickupWindow.isExpired(now: reference)) {
      return ReservationStatus.expired;
    }
    return status;
  }

  bool canCancel({DateTime? now}) {
    final current = effectiveStatus(now: now);
    return current == ReservationStatus.pendingPayment ||
        current == ReservationStatus.confirmed;
  }

  static String deriveOrderCode(String id) {
    final cleaned = id.replaceAll(RegExp('[^a-zA-Z0-9]'), '').toUpperCase();
    final suffix = cleaned.length >= 4
        ? cleaned.substring(cleaned.length - 4)
        : cleaned.padLeft(4, '0');
    return 'SS-$suffix';
  }

  Reservation copyWith({
    ReservationStatus? status,
    String? pickupPin,
    bool clearPickupPin = false,
    int? failedPinAttempts,
    HandoverReceipt? receipt,
    String? reviewId,
    String? listingImageUrl,
    String? cancelledById,
  }) {
    return Reservation(
      id: id,
      orderCode: orderCode,
      listingId: listingId,
      listingTitle: listingTitle,
      partnerId: partnerId,
      customerId: customerId,
      channel: channel,
      quantity: quantity,
      totalAmount: totalAmount,
      pickupWindow: pickupWindow,
      status: status ?? this.status,
      createdAt: createdAt,
      paymentSession: paymentSession,
      pickupPin: clearPickupPin ? null : (pickupPin ?? this.pickupPin),
      failedPinAttempts: failedPinAttempts ?? this.failedPinAttempts,
      receipt: receipt ?? this.receipt,
      reviewId: reviewId ?? this.reviewId,
      listingImageUrl: listingImageUrl ?? this.listingImageUrl,
      cancelledById: cancelledById ?? this.cancelledById,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Reservation &&
        other.id == id &&
        other.orderCode == orderCode &&
        other.listingId == listingId &&
        other.listingTitle == listingTitle &&
        other.partnerId == partnerId &&
        other.customerId == customerId &&
        other.channel == channel &&
        other.quantity == quantity &&
        other.totalAmount == totalAmount &&
        other.pickupWindow == pickupWindow &&
        other.status == status &&
        other.createdAt == createdAt &&
        other.paymentSession == paymentSession &&
        other.pickupPin == pickupPin &&
        other.failedPinAttempts == failedPinAttempts &&
        other.receipt == receipt &&
        other.reviewId == reviewId &&
        other.listingImageUrl == listingImageUrl &&
        other.cancelledById == cancelledById;
  }

  @override
  int get hashCode => Object.hash(
    id,
    orderCode,
    listingId,
    listingTitle,
    partnerId,
    customerId,
    channel,
    quantity,
    totalAmount,
    pickupWindow,
    status,
    createdAt,
    paymentSession,
    pickupPin,
    failedPinAttempts,
    receipt,
    reviewId,
    listingImageUrl,
    cancelledById,
  );

  @override
  String toString() =>
      'Reservation(id: $id, status: ${status.name}, pickupPin: [REDACTED])';
}
