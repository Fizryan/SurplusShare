enum ReservationStatus {
  pendingPayment('pending'),
  confirmed('confirmed'),
  completed('completed'),
  cancelled('cancelled'),
  expired('expired');

  new(this.apiValue);

  final String apiValue;

  static ReservationStatus fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      'confirmed' => ReservationStatus.confirmed,
      'completed' => ReservationStatus.completed,
      'cancelled' => ReservationStatus.cancelled,
      'expired' => ReservationStatus.expired,
      _ => ReservationStatus.pendingPayment,
    };
  }
}

enum PaymentMethod { qris, eWallet }
